extends RefCounted
## Alderwick Core, native (stage 2, step 6): long-term memory. Replaces Core's memory-store.js / feedbackmemory.js /
## recall for native runs. Each agent (resident or the Orchestrator) keeps facts it chose to remember; the most relevant
## ones are added to its instructions at the start of every task, and it can search them with the recall tool.
const DIR = "user://core-native/memory"
const MAX = 300
const STOP = ["the","a","an","and","or","of","to","in","on","for","is","are","was","it","this","that","with","at","by","be","as","i","you","we","my","your"]

static func path_for(who): return DIR+"/"+who+".json"

static func resident_key(resident_name: String) -> String:
	return "orchestrator" if resident_name=="" else "res-"+resident_name.to_lower()

static func load_all(who):
	var f = FileAccess.open(path_for(who),FileAccess.READ)
	var v = JSON.parse_string(f.get_as_text()) if f else []
	return v if typeof(v)==TYPE_ARRAY else []

static func add(who,text,at="",preserve_existing=false):
	text = text.strip_edges().left(500)
	if text=="": return "Nothing to remember."
	var items = load_all(who)
	for it in items:
		if str(it.get("text","")).to_lower()==text.to_lower(): return "Already remembered."
	if preserve_existing and items.size()>=MAX: return "Native memory is full."
	items.push_front({"text":text,"at":at,"when":Time.get_unix_time_from_system()})
	if items.size()>MAX: items.resize(MAX)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var path = path_for(who)
	var temporary = path+".tmp"
	var f = FileAccess.open(temporary,FileAccess.WRITE)
	if f==null: return "Could not save that memory."
	f.store_string(JSON.stringify(items))
	f.flush()
	var result = f.get_error()
	f.close()
	if result!=OK or DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),ProjectSettings.globalize_path(path))!=OK:
		return "Could not save that memory."
	return "Remembered."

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
