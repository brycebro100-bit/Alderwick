extends RefCounted
## A resident's file tools: list, read, write, edit and search inside their own work folder (files/).
## Static functions on the NativeTools object, like account_tools.gd.
const Documents = preload("res://doc_reader.gd")
const Analysis = preload("res://image_analysis.gd")
const MAX_READ = 65536
const MAX_WRITE = 262144
# Searching runs on the game's own thread, so it is bounded by what it reads as well as by what it returns.
const SEARCH_FILES = 500
const SEARCH_BYTES = 4194304
const SEARCH_DEPTH = 8
const SEARCH_HITS = 50

static func run(tools,name,args):
	match name:
		"list_files":
			var dir = tools.safe_path(args.get("path","."))
			if dir=="": return "That path is outside your work folder."
			var d = DirAccess.open(dir)
			if d==null: return "No folder called '%s'." % args.get("path",".")
			var out = []
			for sub in d.get_directories(): out.append(sub+"/")
			for f in d.get_files():
				if d.is_link(f): continue
				var file = FileAccess.open(dir.path_join(f),FileAccess.READ)
				out.append("%s  (%d bytes)" % [f,file.get_length()] if file else f+"  (unreadable)")
			return "\n".join(out) if not out.is_empty() else "The folder is empty."
		"read_file":
			var p = tools.path_arg(args)
			if p=="": return "That path is outside your work folder."
			if not FileAccess.file_exists(p): return "No file called '%s'." % args.get("path","")
			var document = Documents.kind(p)
			if document!="":
				var read = Documents.read(p,document,MAX_READ)
				if read.has("error"): return read.error
				return "Text of files/%s. Formatting, pictures and formulas are left out.\n\n%s%s" % [args.path,read.text.left(MAX_READ),"\n[... truncated]" if read.text.length()>MAX_READ else ""]
			var file = FileAccess.open(p,FileAccess.READ)
			if file==null: return "Could not read that file."
			var text = file.get_buffer(mini(file.get_length(),MAX_READ)).get_string_from_utf8()
			return text+("\n[... truncated at 64 KB]" if file.get_length()>MAX_READ else "")
		"analyze_image":
			var p = tools.path_arg(args)
			if p=="": return "That path is outside your work folder."
			var question = str(args.get("question","")).strip_edges().left(1000)
			if question=="": return "Ask a question about the picture."
			var picture = Analysis.prepare(p)
			if picture.has("error"): return picture.error
			return Analysis.new(tools.model_cfg,question,picture)
		"write_file":
			var p = tools.path_arg(args)
			var content = str(args.get("content",""))
			if p=="": return "That path is outside your work folder."
			if content.length()>MAX_WRITE: return "That is too large (limit 256 KB)."
			DirAccess.make_dir_recursive_absolute(p.get_base_dir())
			var existing = FileAccess.get_file_as_string(p) if args.get("append",false) and FileAccess.file_exists(p) else ""
			var problem = tools.save_output(p,(existing+content).to_utf8_buffer())
			if problem!="": return problem
			return "Saved files/%s (%d characters)." % [args.get("path",""),(existing+content).length()]
		"edit_file":
			var claim = tools.take_approved()
			var plan = plan_edit(tools,args)
			if plan.has("error"): return plan.error
			if plan!=claim: return "Nothing was changed: the file or the edit differs from what was approved."
			var problem = tools.save_output(plan.path,plan.after)
			if problem!="": return problem
			return "Edited files/%s (%d place%s)." % [args.path,plan.count,"" if plan.count==1 else "s"]
	return ""

## What an edit would do: {path,before,after,count}, or {error}.
static func plan_edit(tools,args):
	var path = tools.path_arg(args)
	if path=="": return {"error":"That path is outside your work folder."}
	var find = args.get("find")
	var replace = args.get("replace")
	if not find is String or find=="" or not replace is String: return {"error":"Give the exact text to find and the text to put in its place."}
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null: return {"error":"No such file in your work folder."}
	if file.get_length()>MAX_WRITE: return {"error":"That file is too large to edit (limit 256 KB)."}
	var before = file.get_buffer(file.get_length())
	# Anything that does not survive a round trip as text would be damaged by a text replacement.
	if before.has(0): return {"error":"That is not a plain text file."}
	var text = before.get_string_from_utf8()
	if text.to_utf8_buffer()!=before: return {"error":"That is not a plain UTF-8 text file."}
	var count = text.count(find)
	var loose = false
	if count==0:
		var found = loose_match(text,find)
		if found=="" or args.get("replace_all")==true: return {"error":"That text is not in the file. Read it and match it exactly."}
		find = found
		# The matched lines keep their own line ending.
		replace = replace.replace("\r\n","\n").trim_suffix("\n")
		if "\r\n" in found: replace = replace.replace("\n","\r\n")
		if found.ends_with("\n"): replace += "\r\n" if found.ends_with("\r\n") else "\n"
		count = text.count(find)
		loose = true
	if count>1 and args.get("replace_all")!=true: return {"error":"That text appears %d times. Include more of the surrounding text, or set replace_all." % count}
	var after = text.replace(find,replace).to_utf8_buffer()
	if after.size()>MAX_WRITE: return {"error":"The result would be too large (limit 256 KB)."}
	return {"path":path,"before":before,"after":after,"count":count,"loose":loose}

## The one run of whole lines that equals find when spaces at line ends and starts are ignored, else "".
static func loose_match(text,find):
	var wanted = Array(find.strip_edges().split("\n")).map(func(row): return row.strip_edges())
	if wanted.size()<2 and str(wanted[0]).length()<8: return ""
	var rows = text.split("\n")
	var hits = []
	for i in rows.size()-wanted.size()+1:
		var matches = true
		for j in wanted.size():
			if rows[i+j].strip_edges()!=wanted[j]:
				matches = false
				break
		if matches: hits.append(i)
	if hits.size()!=1: return ""
	var found = "\n".join(rows.slice(hits[0],hits[0]+wanted.size()))
	if hits[0]+wanted.size()<rows.size(): found += "\n"
	return found if text.count(found)==1 else ""

static func search(tools,args):
	var query = str(args.get("query",""))
	var pattern = args.get("pattern","")
	var content = args.get("content_pattern","")
	var fold = args.get("ignore_case")==true
	var parts = PackedStringArray()
	if args.has("content_pattern"):
		if not content is String or content.length()>128 or "\n" in content or "\r" in content:
			return "Give a single-line content_pattern of up to 128 characters."
		parts = (content.to_lower() if fold else content).split("*",false)
		if parts.is_empty(): return "Include at least one literal character in content_pattern."
		if query!="": return "Choose either query or content_pattern."
	var regex = null
	if args.has("regex"):
		var source = args.regex
		if not source is String or source=="" or source.length()>128: return "Give a regular expression of up to 128 characters."
		if query!="" or not parts.is_empty(): return "Choose only one of query, content_pattern and regex."
		regex = RegEx.new()
		if regex.compile(("(?i)" if fold else "")+source,false)!=OK: return "That regular expression is not valid."
	if not pattern is String or pattern.length()>128: return "Give a filename pattern of up to 128 characters."
	if (query=="" and pattern=="" and parts.is_empty() and regex==null) or query.length()>200: return "Give a filename pattern, a content_pattern or up to 200 characters to look for."
	var start = tools.safe_path(args.get("path","."))
	if start=="": return "That path is outside your work folder."
	var base = tools.safe_path(".")
	if fold: query = query.to_lower()
	var folders = [[start,0]]
	var hits = []
	var files = 0
	var read = 0
	var partial = false
	# An expensive expression must not freeze the game.
	var deadline = Time.get_ticks_msec()+1500
	var visited = 0
	while not folders.is_empty():
		if files>=SEARCH_FILES or hits.size()>=SEARCH_HITS or Time.get_ticks_msec()>deadline:
			partial = true
			break
		visited += 1
		var next = folders.pop_front()
		var directory = DirAccess.open(next[0])
		if directory==null: continue
		for sub in directory.get_directories():
			if directory.is_link(sub): continue
			if next[1]>=SEARCH_DEPTH or visited+folders.size()>=SEARCH_FILES:
				partial = true
				break
			folders.append([next[0].path_join(sub),next[1]+1])
		for name in directory.get_files():
			files += 1
			if files>SEARCH_FILES or hits.size()>=SEARCH_HITS:
				partial = true
				break
			var path = next[0].path_join(name)
			var shown = "files/"+path.trim_prefix(base+"/")
			if directory.is_link(path): continue
			if pattern!="" and not (name.matchn(pattern) if fold else name.match(pattern)): continue
			if query=="" and parts.is_empty() and regex==null:
				hits.append(shown)
				continue
			if query!="" and (shown.to_lower() if fold else shown).contains(query): hits.append(shown+" (name)")
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null: continue
			var size = file.get_length()
			if size>MAX_WRITE or read+size>SEARCH_BYTES:
				partial = true
				continue
			read += size
			var bytes = file.get_buffer(size)
			if bytes.has(0): continue
			var lines = bytes.get_string_from_utf8().split("\n")
			for i in lines.size():
				var line = lines[i].to_lower() if fold else lines[i]
				if regex:
					if Time.get_ticks_msec()>deadline:
						partial = true
						break
					# shortcut: only the first 2000 characters of a line are matched, to bound each search.
					if regex.search(lines[i].left(2000).trim_suffix("\r"))==null: continue
				elif parts.is_empty():
					if not line.contains(query): continue
				elif not matches_content(line,parts): continue
				if hits.size()>=SEARCH_HITS:
					partial = true
					break
				hits.append("%s:%d: %s" % [shown,i+1,lines[i].strip_edges().left(200)])
	var text = "\n".join(PackedStringArray(hits)) if not hits.is_empty() else "Nothing found."
	if text.length()>tools.MAX_WEB_TEXT:
		text = text.left(tools.MAX_WEB_TEXT)
		partial = true
	return text+("\n[The search stopped at a limit; narrow the path or the text.]" if partial else "")

# Earliest non-overlapping occurrences leave the most room for every later literal.
# Each search resumes after its match, so repeated wildcards never cause backtracking.
static func matches_content(line,parts):
	var offset = 0
	for part in parts:
		var found = line.find(part,offset)
		if found<0: return false
		offset = found+part.length()
	return true

