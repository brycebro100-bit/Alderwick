extends "res://modules/screens/screen.gd"
## Read and open files from the crew's isolated workspaces.

const Memory = preload("res://native_memory.gd")
const Documents = preload("res://doc_reader.gd")
const TEXT_EXTENSIONS = ["txt","md","csv","json","yaml","yml","xml","log","gd","py","js","ts","html","css","toml"]
const OPEN_EXTENSIONS = TEXT_EXTENSIONS + ["png","jpg","jpeg","webp","gif","pdf","docx","xlsx","ipynb"]
const MAX_PREVIEW_BYTES = 65536
const MAX_PREVIEW = 12000
const MAX_HANDOFF_BYTES = 16777216

var resident = -2 # -2 chooses a resident; -1 is the Orchestrator.
var index = 0
var relative_dir = ""
var items = []
var workspace_error = ""
var handoff_review = {}

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_BACKSPACE,KEY_V,KEY_S,KEY_A,KEY_C]

func open(_text=""):
	resident = -2
	index = 0
	relative_dir = ""
	workspace_error = ""
	items = []
	handoff_review = {}
	return super()

func list_entries():
	if resident==-2:
		var rows = ["Orchestrator"]
		for agent in town.w.agents: rows.append(town.w.NAMES[int(agent.id)])
		return rows
	return items.map(func(item): return ("📁 " if item.dir else "   ")+item.name+("/" if item.dir else "   · %s" % byte_label(item.size)))

func list_index(): return index

func list_select(value):
	index = clampi(value,0,maxi(0,list_entries().size()-1))

func byte_label(value):
	if value<1024: return "%d B" % value
	if value<1048576: return "%.1f KB" % (float(value)/1024.0)
	return "%.1f MB" % (float(value)/1048576.0)

func workspace_root(owner=resident,create=false):
	var who = "" if owner<0 else str(town.w.NAMES[owner])
	var root = OS.get_user_data_dir()
	var key = Memory.resident_key(who)
	var user_dir = DirAccess.open(root)
	if user_dir==null or user_dir.is_link("core-native"): return ""
	var native_path = root.path_join("core-native")
	if not DirAccess.dir_exists_absolute(native_path) and create and DirAccess.make_dir_absolute(native_path)!=OK: return ""
	var native_dir = DirAccess.open(native_path)
	if native_dir==null: return ""
	if native_dir.is_link(key): return ""
	var resident_path = native_path.path_join(key)
	if not DirAccess.dir_exists_absolute(resident_path) and create and DirAccess.make_dir_absolute(resident_path)!=OK: return ""
	var resident_dir = DirAccess.open(resident_path)
	if resident_dir==null or resident_dir.is_link("files"): return ""
	if not DirAccess.dir_exists_absolute(resident_path.path_join("files")):
		if not create or DirAccess.make_dir_absolute(resident_path.path_join("files"))!=OK: return ""
	return resident_path.path_join("files")

func expected_workspace_root(owner):
	var who = "" if owner<0 else str(town.w.NAMES[owner])
	var user_path = OS.get_user_data_dir()
	var user_dir = DirAccess.open(user_path)
	if user_dir==null or user_dir.is_link("core-native"): return ""
	var native_path = user_path.path_join("core-native")
	if not DirAccess.dir_exists_absolute(native_path): return native_path.path_join(Memory.resident_key(who)).path_join("files")
	var native = DirAccess.open(native_path)
	if native==null: return ""
	var key = Memory.resident_key(who)
	if native.is_link(key): return ""
	var resident_path = native_path.path_join(key)
	if not DirAccess.dir_exists_absolute(resident_path):
		return "" if FileAccess.file_exists(resident_path) else resident_path.path_join("files")
	var resident_dir = DirAccess.open(resident_path)
	if resident_dir==null or resident_dir.is_link("files"): return ""
	var files_path = resident_path.path_join("files")
	if not DirAccess.dir_exists_absolute(files_path) and FileAccess.file_exists(files_path): return ""
	return files_path

func current_path():
	var root = workspace_root()
	if root=="": return ""
	var path = root
	for component in relative_dir.split("/",false):
		var parent = DirAccess.open(path)
		if component in [".",".."] or parent==null or parent.is_link(component): return ""
		path = path.path_join(component)
	return path

func refresh():
	items = []
	var path = current_path()
	if path=="":
		workspace_error = "This workspace folder is not available or its path is unsafe."
		return
	var dir = DirAccess.open(path)
	if dir==null:
		workspace_error = "This workspace folder is not available."
		return
	workspace_error = ""
	for name in dir.get_directories():
		if not dir.is_link(name): items.append({"name":name,"path":relative_dir.path_join(name).trim_prefix("/"),"dir":true,"size":0})
	for name in dir.get_files():
		if dir.is_link(name): continue
		var file = FileAccess.open(path.path_join(name),FileAccess.READ)
		items.append({"name":name,"path":relative_dir.path_join(name).trim_prefix("/"),"dir":false,"size":file.get_length() if file else 0})
	items.sort_custom(func(a,b): return a.dir and not b.dir if a.dir!=b.dir else str(a.name).to_lower()<str(b.name).to_lower())
	index = clampi(index,0,maxi(0,items.size()-1))

func open_selected():
	if resident==-2:
		resident = -1 if index==0 else int(town.w.agents[index-1].id)
		index = 0
		relative_dir = ""
		refresh()
		return
	if items.is_empty(): return
	var item = items[index]
	if item.dir:
		relative_dir = item.path
		index = 0
		refresh()
		return
	open_file(item)

func safe_file_path(item):
	if item.dir or item.name in [".",".."] or item.path.contains(":") or "\\" in item.path: return ""
	var root = workspace_root()
	if root=="": return ""
	var parent = root
	var components = str(item.path).split("/",false)
	if components.is_empty() or components.any(func(part): return part in [".",".."] or part==""): return ""
	for component in components:
		var dir = DirAccess.open(parent)
		if dir==null or dir.is_link(component): return ""
		parent = parent.path_join(component)
	return parent if FileAccess.file_exists(parent) else ""

func preview(item):
	var path = safe_file_path(item)
	if path=="": return "This file path is no longer available or is unsafe."
	if item.size>Documents.MAX_FILE and item.name.get_extension().to_lower() in Documents.KINDS: return "This document is larger than the preview limit."
	var kind = Documents.kind(path)
	if kind!="":
		var read = Documents.read(path,kind,MAX_PREVIEW)
		return str(read.get("text",read.get("error","Could not preview this document."))).left(MAX_PREVIEW)
	if item.name.get_extension().to_lower() not in TEXT_EXTENSIONS: return "Preview is available for text and supported office documents. Use V to open this file."
	if item.size>MAX_PREVIEW_BYTES: return "This text file is larger than the 64 KB preview limit. Use V to open it."
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null: return "This file could not be read."
	var bytes = file.get_buffer(file.get_length())
	if bytes.has(0): return "This file is not plain text. Use V to open it."
	var text = bytes.get_string_from_utf8()
	if text.to_utf8_buffer()!=bytes: return "This file is not UTF-8 text. Use V to open it."
	return text.left(MAX_PREVIEW)+("\n[… preview shortened …]" if text.length()>MAX_PREVIEW else "")

func open_file(item):
	var path = safe_file_path(item)
	if path=="":
		note = "This file path is no longer available or is unsafe."
	elif item.name.get_extension().to_lower() not in OPEN_EXTENSIONS:
		note = "Opening this file type is not supported."
	elif OS.shell_open(path)!=OK:
		note = "Could not open this file."
	else:
		note = "Opened %s." % item.name

func digest_bytes(bytes):
	var hashing = HashingContext.new()
	if hashing.start(HashingContext.HASH_SHA256)!=OK or hashing.update(bytes)!=OK: return ""
	return hashing.finish().hex_encode()

func file_digest(path):
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()>MAX_HANDOFF_BYTES: return ""
	return digest_bytes(file.get_buffer(file.get_length()))

func destination_path(owner,relative,create_directories=false,allow_missing=false):
	var root = workspace_root(owner,create_directories)
	if root=="" and allow_missing: root = expected_workspace_root(owner)
	if root=="": return ""
	var components = str(relative).replace("\\","/").split("/",false)
	if components.is_empty(): return ""
	for part in components:
		if part in [".",".."] or part=="" or part.contains(":"): return ""
	var current = root
	for i in components.size()-1:
		var parent = DirAccess.open(current)
		var component = components[i]
		if parent==null:
			if allow_missing: current = current.path_join(component); continue
			return ""
		if parent.is_link(component): return ""
		var next = current.path_join(component)
		if not DirAccess.dir_exists_absolute(next):
			if create_directories:
				if DirAccess.make_dir_absolute(next)!=OK: return ""
			elif allow_missing:
				current = next
				continue
			else: return ""
		parent = DirAccess.open(current)
		if parent==null or parent.is_link(component): return ""
		current = next
	var parent = DirAccess.open(current)
	var filename = components.back()
	if parent==null and allow_missing: return current.path_join(filename)
	if parent==null or parent.is_link(filename): return ""
	var target = current.path_join(filename)
	return "" if DirAccess.dir_exists_absolute(target) else target

func request_handoff(item):
	if item.dir: return
	if item.size>MAX_HANDOFF_BYTES:
		note = "This file is larger than the 16 MB handoff limit."
		return
	var choices = []
	if resident!=-1: choices.append("Orchestrator")
	for agent in town.w.agents:
		var id = int(agent.id)
		if id!=resident: choices.append(str(town.w.NAMES[id]))
	if choices.is_empty():
		note = "There is no other resident to receive this file."
		return
	ask("Resident who should receive %s" % item.name.left(80),", ".join(PackedStringArray(choices)),"file_handoff")

func prepare_handoff(item,target_name):
	var target_id = -1
	if target_name.strip_edges().to_lower()!="orchestrator":
		var found = town.w.agents.find_custom(func(agent): return str(town.w.NAMES[int(agent.id)]).to_lower()==target_name.strip_edges().to_lower())
		if found<0:
			note = "Choose a crew member by name."
			return
		target_id = int(town.w.agents[found].id)
	if target_id==resident:
		note = "Choose a different resident."
		return
	var source = safe_file_path(item)
	if source=="":
		note = "This source file is no longer available or its path is unsafe."
		return
	if item.size>MAX_HANDOFF_BYTES:
		note = "This file is larger than the 16 MB handoff limit."
		return
	var source_digest = file_digest(source)
	if source_digest=="":
		note = "The source file could not be verified for a handoff."
		return
	var relative = str(item.path)
	var target = destination_path(target_id,relative,false,true)
	if target=="":
		note = "The destination folder path is unavailable or unsafe."
		return
	var exists = FileAccess.file_exists(target)
	var target_size = 0
	var target_digest = ""
	if exists:
		var destination = FileAccess.open(target,FileAccess.READ)
		if destination==null:
			note = "The existing destination cannot be read safely."
			return
		target_size = destination.get_length()
		if target_size>MAX_HANDOFF_BYTES:
			note = "The existing destination is larger than 16 MB and cannot be replaced safely."
			return
		target_digest = file_digest(target)
		if target_digest=="":
			note = "The existing destination could not be verified safely."
			return
	handoff_review = {"source":relative,"target_id":target_id,"target_name":"Orchestrator" if target_id<0 else str(town.w.NAMES[target_id]),
		"size":item.size,"mtime":FileAccess.get_modified_time(source),"source_hash":source_digest,"overwrite":exists,"target_size":target_size,
		"target_mtime":FileAccess.get_modified_time(target) if exists else 0,"target_hash":target_digest}
	note = ""

func confirm_handoff():
	if handoff_review.is_empty(): return
	var review = handoff_review.duplicate()
	var item = items.filter(func(row): return str(row.path)==str(review.source) and not row.dir)
	if item.is_empty():
		note = "The source file is no longer in this folder."
		handoff_review = {}
		return
	var source = safe_file_path(item[0])
	if source=="" or item[0].size!=int(review.size) or FileAccess.get_modified_time(source)!=int(review.mtime) or file_digest(source)!=str(review.source_hash):
		note = "The source file changed. Review the copy again before sending it."
		handoff_review = {}
		return
	var target = destination_path(int(review.target_id),str(review.source),false,true)
	if target=="":
		note = "The destination folder is unavailable or its path is unsafe."
		handoff_review = {}
		return
	var exists = FileAccess.file_exists(target)
	if exists!=bool(review.overwrite):
		note = "The destination changed. Review the copy again before replacing anything."
		handoff_review = {}
		return
	if exists:
		var existing = FileAccess.open(target,FileAccess.READ)
		if existing==null or existing.get_length()!=int(review.target_size) or FileAccess.get_modified_time(target)!=int(review.target_mtime) or file_digest(target)!=str(review.target_hash):
			note = "The destination file changed. Review the handoff again before replacing it."
			handoff_review = {}
			return
	var input = FileAccess.open(source,FileAccess.READ)
	if input==null or input.get_length()>MAX_HANDOFF_BYTES:
		note = "The source could not be read within the handoff limit."
		handoff_review = {}
		return
	var bytes = input.get_buffer(input.get_length())
	if bytes.size()!=int(review.size) or digest_bytes(bytes)!=str(review.source_hash):
		note = "The source file changed while it was being copied."
		handoff_review = {}
		return
	var writable_target = destination_path(int(review.target_id),str(review.source),true)
	if writable_target=="" or writable_target!=target:
		note = "The destination folder is unavailable or its path is unsafe."
		handoff_review = {}
		return
	if FileAccess.file_exists(target)!=exists:
		note = "The destination changed while preparing the copy. Review the handoff again."
		handoff_review = {}
		return
	var temporary = target+".handoff-"+Crypto.new().generate_random_bytes(8).hex_encode()+".tmp"
	var output = FileAccess.open(temporary,FileAccess.WRITE)
	if output==null:
		note = "Could not prepare the file copy."
		handoff_review = {}
		return
	output.store_buffer(bytes)
	output.flush()
	var write_error = output.get_error()
	output.close()
	if write_error!=OK:
		DirAccess.remove_absolute(temporary)
		note = "Could not write the file copy. The source was left unchanged."
		handoff_review = {}
		return
	if FileAccess.file_exists(target)!=exists:
		DirAccess.remove_absolute(temporary)
		note = "The destination changed during the copy. Review the handoff again."
		handoff_review = {}
		return
	var backup = ""
	if exists:
		backup = target+".handoff-backup-"+Crypto.new().generate_random_bytes(8).hex_encode()+".tmp"
		if DirAccess.rename_absolute(target,backup)!=OK:
			DirAccess.remove_absolute(temporary)
			note = "Could not stage the existing destination. It was left unchanged."
			handoff_review = {}
			return
		if file_digest(backup)!=str(review.target_hash):
			var restored = DirAccess.rename_absolute(backup,target)==OK
			DirAccess.remove_absolute(temporary)
			note = "The destination changed while the copy was staged. "+("The original destination was restored." if restored else "The previous file is preserved at %s." % backup)
			handoff_review = {}
			return
	if DirAccess.rename_absolute(temporary,target)!=OK:
		DirAccess.remove_absolute(temporary)
		var restored = backup=="" or DirAccess.rename_absolute(backup,target)==OK
		note = "Could not finish the file copy. "+("The original destination was restored." if restored and exists else ("The previous file is preserved at %s." % backup if not restored else "The destination was left unchanged."))
	else:
		if backup!="": DirAccess.remove_absolute(backup)
		note = "Copied %s to %s%s." % [str(review.source).get_file(),str(review.target_name)," (replaced the existing file)" if exists else ""]
	handoff_review = {}

func key(code):
	if handoff_review.size()>0:
		if code==KEY_A: confirm_handoff()
		elif code==KEY_C:
			handoff_review = {}
			note = "File copy cancelled."
		return
	if code in [KEY_UP,KEY_DOWN]:
		index = step(index,code,list_entries().size())
		return
	if code==KEY_BACKSPACE:
		if resident!=-2:
			if relative_dir!="":
				relative_dir = relative_dir.get_base_dir()
				if relative_dir==".": relative_dir = ""
				index = 0
				refresh()
			else:
				resident = -2
				index = 0
				items = []
		return
	if resident==-2:
		if code in [KEY_ENTER,KEY_KP_ENTER]: open_selected()
		return
	if code in [KEY_ENTER,KEY_KP_ENTER]: open_selected()
	elif code==KEY_V and not items.is_empty() and not items[index].dir: open_file(items[index])
	elif code==KEY_S and not items.is_empty() and not items[index].dir: request_handoff(items[index])

func entry(text,tag):
	if tag!="file_handoff": return
	if resident<0:
		var target_id = town.w.agents.find_custom(func(agent): return str(town.w.NAMES[int(agent.id)]).to_lower()==text.strip_edges().to_lower())
		if target_id>=0: text = str(town.w.NAMES[int(town.w.agents[target_id].id)])
	elif text.strip_edges().to_lower()=="orchestrator":
		text = "Orchestrator"
	else:
		var found = town.w.agents.find_custom(func(agent): return str(town.w.NAMES[int(agent.id)]).to_lower()==text.strip_edges().to_lower())
		if found>=0: text = str(town.w.NAMES[int(town.w.agents[found].id)])
	if text.strip_edges().to_lower()!="orchestrator" and town.w.agents.find_custom(func(agent): return str(town.w.NAMES[int(agent.id)]).to_lower()==text.strip_edges().to_lower())<0:
		note = "Choose a crew member by name."
		return
	if items.is_empty() or items[index].dir: return
	prepare_handoff(items[index],text.strip_edges())

func copy():
	if handoff_review.size()>0:
		var warning = "\n\nThis replaces the existing file after you confirm." if handoff_review.overwrite else ""
		return {"title":"Review file handoff","subtitle":"Confirm the copy","body":with_note("Copy files/%s (%s) to %s at the same relative path?%s" % [handoff_review.source,byte_label(int(handoff_review.size)),handoff_review.target_name,warning]),"hint":"A   Confirm copy     C   Cancel"}
	if resident==-2:
		return {"title":"Resident workspaces","subtitle":"Browse each resident's files folder","body":with_note("Choose a resident to browse their saved work files."),"hint":"↑ / ↓   Choose resident     Enter   Open     Esc   Close"}
	refresh()
	var who = "Orchestrator" if resident<0 else str(town.w.NAMES[resident])
	var display_path = "files/"+relative_dir
	var body = workspace_error if workspace_error!="" else ("This folder is empty." if items.is_empty() else "Choose a folder to browse it, or select a file to preview it.")
	if workspace_error=="" and not items.is_empty() and not items[index].dir:
		body = "%s · %s\n\n%s" % [items[index].path,byte_label(items[index].size),preview(items[index])]
	return {"title":who+" files","subtitle":display_path,"body":with_note(body),"hint":"↑ / ↓   Select     Enter   Browse / open     V   Open file     S   Copy to resident…     Backspace   Up one level     Esc   Close"}
