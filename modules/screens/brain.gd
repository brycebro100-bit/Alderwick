extends "res://modules/screens/screen.gd"
## The second brain: facts residents propose, and the facts kept.

const SecondBrainText = preload("res://second_brain.gd")

var view = "proposals"
var index = 0
var list_cache = []
var query = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_K,KEY_E,KEY_X,KEY_W,KEY_L,KEY_T,KEY_S,KEY_C]

func rows(): return starnet.brain.pending() if view=="proposals" else starnet.brain.facts().get("facts",[])

func visible_rows():
	var all = rows()
	var visible = []
	var needle = query.to_lower()
	for source_index in all.size():
		var row = all[source_index]
		var fields = [SecondBrainText.sentence(row),str(row.get("by","")),str(row.get("source","")),str(row.get("at",""))]
		if needle!="" and not " ".join(PackedStringArray(fields)).to_lower().contains(needle): continue
		var item = row.duplicate(true)
		item._source_index = source_index
		visible.append(item)
	return visible

func list_entries(): return list_cache
func list_index(): return index
func list_select(value):
	index = clampi(value,0,maxi(0,list_cache.size()-1))
	removing = null
	note = ""

func copy():
	var brain = starnet.brain
	var counts = brain.stats()
	var found = visible_rows()
	list_cache = found.map(func(row): return SecondBrainText.sentence(row))
	index = clampi(index,0,maxi(0,found.size()-1))
	var body = "No proposals waiting. Residents suggest facts with brain_propose, and when learning is on a finished task is read for facts." if view=="proposals" else "The second brain holds no facts yet. Keep a proposal to add one."
	if view=="proposals" and brain.pending_error!="": body = brain.pending_error
	var subtitle = "%s · %d kept fact(s) about %d thing(s) · learning from tasks: %s" % ["Proposals" if view=="proposals" else "Kept facts",counts.get("relations",0),counts.get("entities",0),"on" if brain.learning() else "off"]
	if query!="": subtitle += " · Search: "+query
	if found.is_empty() and query!="" and not (view=="proposals" and brain.pending_error!=""): body = "No facts match ‘%s’. Press C to clear the search." % query
	if not found.is_empty():
		var row = found[index]
		body = "%s\n\n%s" % [SecondBrainText.sentence(row),"Suggested by %s on %s." % [row.get("by","a resident"),str(row.get("at","")).replace("T"," ")] if view=="proposals" else "Trust %.2f · used %d times. Trust fades with age; keep or correct it to renew it." % [row.get("trust",0),row.get("used",0)]]
		subtitle += " · %d of %d" % [index+1,found.size()]
	var hint = "↑ / ↓   Browse     S   Search     C   Clear     K   Keep     E   Edit     X   Discard     L   Kept facts     T   Learn from tasks     Esc   Close" if view=="proposals" else "↑ / ↓   Browse     S   Search     C   Clear     W   Wrong (lowers trust)     X   Forget     L   Proposals     T   Learn from tasks     Esc   Close"
	return {"title":"Second brain","subtitle":subtitle,"body":with_note(body),"hint":hint}

func key(code):
	var brain = starnet.brain
	var found = visible_rows()
	if view=="proposals" and brain.pending_error!="" and code not in [KEY_L,KEY_T,KEY_S,KEY_C,KEY_UP,KEY_DOWN]:
		note = brain.pending_error
		return
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		note = ""
		index = step(index,code,found.size())
		return
	if code==KEY_S:
		ask("Search facts by subject, relation, object, description, or proposer. Leave blank to show all.",query,"search")
		return
	if code==KEY_C:
		query = ""
		index = 0
		removing = null
		note = "Search cleared."
		return
	if code==KEY_L:
		view = "facts" if view=="proposals" else "proposals"
		index = 0
		note = ""
		return
	if code==KEY_T:
		brain.set_learning(not brain.learning())
		note = "Finished tasks will be read for facts. Each reading is one small model call, up to %d a day, and nothing is kept without your answer." % brain.DAILY_REFLECTIONS if brain.learning() else "Finished tasks are no longer read."
		return
	if found.is_empty(): return
	if view=="proposals":
		var source_index = int(found[index]._source_index)
		if code==KEY_K:
			var problem = brain.keep(source_index)
			note = "Kept." if problem=="" else problem
		elif code==KEY_X:
			var problem = brain.discard(source_index)
			note = "Discarded." if problem=="" else str(problem)
		elif code==KEY_E:
			ask("subject | predicate | object | one short sentence",SecondBrainText.line_of(found[index]),"edit")
	elif code in [KEY_W,KEY_X]:
		var mark = "fact-%d-%s" % [int(found[index].id),str(code)]
		if code==KEY_X and removing!=mark:
			removing = mark
			note = "Press X again to forget this fact."
			return
		removing = null
		var result = brain.feedback(int(found[index].id),"forget" if code==KEY_X else "wrong")
		note = "Forgotten." if result.get("deleted",false) and code==KEY_X else ("Trust lowered." if not result.get("deleted",false) else "Trust fell so low that it was forgotten.")

func entry(text,tag):
	if tag=="search":
		query = text.strip_edges()
		index = 0
		removing = null
		note = "Search updated." if query!="" else "Showing all facts."
	elif tag=="edit":
		var found = visible_rows()
		if index>=0 and index<found.size():
			var problem = starnet.brain.edit(int(found[index]._source_index),text)
			note = "Saved your edit." if problem=="" else problem
		else: note = "That proposal is no longer available."
