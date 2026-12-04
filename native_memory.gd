extends RefCounted
## Alderwick Core, native (stage 2, step 6): long-term memory. Replaces Core's memory-store.js / feedbackmemory.js /
## recall for native runs. Each agent (resident or the Orchestrator) keeps facts it chose to remember; the most relevant
## ones are added to its instructions at the start of every task, and it can search them with the recall tool.
const DIR = "user://core-native/memory"
const MAX = 300
const MAX_FILE_BYTES = 1048576
const STOP = ["the","a","an","and","or","of","to","in","on","for","is","are","was","it","this","that","with","at","by","be","as","i","you","we","my","your"]

static func path_for(who): return DIR+"/"+who+".json"

static func resident_key(resident_name: String) -> String:
	return "orchestrator" if resident_name=="" else "res-"+resident_name.to_lower()

static func load_all(who):
	var f = FileAccess.open(path_for(who),FileAccess.READ)
	var v = JSON.parse_string(f.get_as_text()) if f else []
	return v if typeof(v)==TYPE_ARRAY else []

## A strict read for edits. A corrupt file must never look like an empty memory store to a writer.
static func read_validated(who):
	var path = path_for(who)
	if not FileAccess.file_exists(path): return {"ok":true,"items":[],"error":""}
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()>MAX_FILE_BYTES:
		return {"ok":false,"items":[],"error":"Saved memory could not be read; the file was left untouched."}
	var parsed = JSON.parse_string(file.get_as_text())
	if not valid_items(parsed):
		return {"ok":false,"items":[],"error":"Saved memory is invalid; the file was left untouched."}
	return {"ok":true,"items":parsed,"error":""}

static func valid_items(items):
	if not items is Array or items.size()>MAX: return false
	for item in items:
		if not item is Dictionary or not item.get("text") is String or item.text.strip_edges()=="" or item.text.length()>500:
			return false
		if item.has("at") and not item.at is String: return false
		if item.has("when") and not (item.when is int or item.when is float): return false
	return true

## Writes a fully validated snapshot using a temporary file and atomic replacement.
static func write_validated(who,items):
	if not valid_items(items): return "Saved memory is invalid; no changes were written."
	var current = read_validated(who)
	if not current.ok: return current.error
	var json = JSON.stringify(items)
	if json.to_utf8_buffer().size()>MAX_FILE_BYTES: return "Saved memory is too large; no changes were written."
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))!=OK:
		return "Could not create the memory folder."
	var absolute = ProjectSettings.globalize_path(path_for(who))
	var temporary = absolute+".tmp"
	var file = FileAccess.open(temporary,FileAccess.WRITE)
	if file==null: return "Could not save that memory."
	file.store_string(json)
	file.flush()
	var written = file.get_error()==OK
	file.close()
	if not written:
		DirAccess.remove_absolute(temporary)
		return "Could not save that memory."
	if DirAccess.rename_absolute(temporary,absolute)!=OK:
		DirAccess.remove_absolute(temporary)
		return "Could not save that memory."
	return ""

static func add(who,text,at="",preserve_existing=false):
	text = text.strip_edges().left(500)
	if text=="": return "Nothing to remember."
	var checked = read_validated(who)
	if not checked.ok: return checked.error
	var items = checked.items.duplicate(true)
	for it in items:
		if str(it.get("text","")).to_lower()==text.to_lower(): return "Already remembered."
	if preserve_existing and items.size()>=MAX: return "Native memory is full."
	items.push_front({"text":text,"at":at,"when":Time.get_unix_time_from_system()})
	if items.size()>MAX: items.resize(MAX)
	var problem = write_validated(who,items)
	return problem if problem!="" else "Remembered."

## Replaces only the remembered text; metadata and order stay with the fact.
static func update_at(who,index,text):
	var kept = text.strip_edges()
	if kept=="": return "A memory cannot be empty."
	if kept.length()>500: return "Memories can be up to 500 characters."
	var checked = read_validated(who)
	if not checked.ok: return checked.error
	var items = checked.items.duplicate(true)
	if index<0 or index>=items.size(): return "That memory is no longer available."
	items[index].text = kept
	var problem = write_validated(who,items)
	return problem if problem!="" else "Memory updated."

## Removes one fact by its original newest-first storage index.
static func forget_at(who,index):
	var checked = read_validated(who)
	if not checked.ok: return checked.error
	var items = checked.items.duplicate(true)
	if index<0 or index>=items.size(): return "That memory is no longer available."
	items.remove_at(index)
	var problem = write_validated(who,items)
	return problem if problem!="" else "Memory forgotten."

static func words(s):
	var out = {}
	for t in RegEx.create_from_string("[a-z0-9']+").search_all(s.to_lower()):
		var w = t.get_string()
		if w.length()>2 and not w in STOP: out[w] = true
	return out

# Most relevant first: shared words with the query, ties broken by recency (the list is newest-first).
static func search(who,query,n=5):
	var q = words(query)
	var scored = []
	var items = load_all(who)
	for i in items.size():
		var hit = 0
		for w in words(str(items[i].get("text",""))):
			if q.has(w): hit += 1
		if hit>0 or q.is_empty(): scored.append([hit,-i,items[i]])
	scored.sort_custom(func(a,b): return a[0]>b[0] if a[0]!=b[0] else a[1]>b[1])
	return scored.slice(0,n).map(func(s): return s[2])

static func brief(who,task):
	var hits = search(who,task,5)
	if hits.is_empty(): return ""
	return "\nThings you remember that may help:\n"+"\n".join(PackedStringArray(hits.map(func(m): return "- "+str(m.text))))
