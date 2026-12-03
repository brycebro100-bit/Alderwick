extends RefCounted
## The town's quest log. A quest is created only with a completion contract, and only that contract completes it:
##   run        a resident binds the quest to their current task; it completes when that task ends normally
##   artifact   an approved write of that exact file in the resident's work folder
##   connector  that connector is available to the resident when a task starts
##   skill      that skill is enabled when a task starts
##   attest     a resident proposes completion with evidence and the player confirms it
##   fact       a resident saves a memory containing the quest's phrase
## Ticking steps only shows progress. A "proposed" quest waits for the player and is hidden from residents.

const PATH = "user://core-native/quests.json"
const TYPES = ["run","artifact","connector","skill","attest","fact"]
const MIN_FACT = 4
const OPEN_PER_RESIDENT = 3
const KEEP = 300
const MIN_EVIDENCE = 10
const BLOCK_LIMIT = 1500
var items = []   # {id,title,desc,resident,by,type,key,steps,status,evidence,pending,note,run}
var denied = []  # titles of dismissed resident quests, never offered again
var next_id = 1
var ready = true
var record = null

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary or not data.get("items") is Array or not data.get("denied") is Array:
		ready = false
		return
	for item in data.items:
		if not item is Dictionary or not item.has_all(["id","title","desc","resident","by","type","key","steps","status","evidence","pending","note","run"]):
			ready = false
			return
	items = data.items
	denied = data.denied
	for item in items:
		item.id = int(item.id)
		next_id = maxi(next_id,item.id+1)
		if item.run!="":   # the task it was bound to ended with the last session
			item.run = ""
			item.note = "The task working on this was interrupted."

func save(updated,updated_denied=denied):
	if not ready: return false
	var target = ProjectSettings.globalize_path(PATH)
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var file = FileAccess.open(target+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify({"items":updated,"denied":updated_denied}))
	file.flush()
	var error = file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(target+".tmp",target)!=OK: return false
	items = updated
	denied = updated_denied
	return true

static func file_key(value):
	var key = str(value).strip_edges().replace("\\","/").trim_prefix("files/")
	if key=="" or key.begins_with("/") or key.contains(":") or ".." in key.split("/"): return ""
	return key

## Lower case with single spaces, so a phrase matches however it was typed.
static func plain(text):
	return RegEx.create_from_string("\\s+").sub(str(text).to_lower()," ",true).strip_edges()

func find(id):
	for item in items:
		if item.id==int(id): return item
	return {}

## resident "" means a quest for the whole town. by "" means the player made it.
## Returns the new quest, or {error}.
func mint(definition,resident,by,status="open"):
	var title = str(definition.get("title","")).strip_edges().left(120)
	if title=="": return {"error":"a quest needs a title"}
	var type = str(definition.get("type",""))
	var key = str(definition.get("key","")).strip_edges().left(200)
	if type=="artifact": key = file_key(key)
	if type=="fact":
		key = plain(key)
		if key.length()<MIN_FACT: return {"error":"a fact quest needs a phrase of at least 4 characters"}
	if type not in TYPES or (type in ["artifact","connector","skill"] and key==""):
		return {"error":"a quest needs a valid completion contract"}
	var wanted = title.to_lower()
	if by!="" and wanted in denied: return {"error":"that quest was dismissed before and will not be offered again"}
	if items.any(func(item): return item.status in ["open","proposed"] and item.title.to_lower()==wanted):
		return {"error":"that quest is already open"}
	if by!="" and items.filter(func(item): return item.status in ["open","proposed"] and item.by==by).size()>=OPEN_PER_RESIDENT:
		return {"error":"this resident already has the most open quests allowed"}
	var steps = []
	var listed = definition.get("steps",[])
	if listed is Array:
		for label in listed.slice(0,10):
			steps.append({"key":str(steps.size()+1),"label":str(label).strip_edges().left(120),"done":false,"note":""})
	var updated = items.duplicate()
	if updated.size()>=KEEP:
		var old = updated.find_custom(func(item): return item.status not in ["open","proposed"])
		if old<0: return {"error":"the quest log is full"}
		updated.remove_at(old)
	var item = {"id":next_id,"title":title,"desc":str(definition.get("desc","")).strip_edges().left(600),"resident":resident,"by":by,
		"type":type,"key":key,"steps":steps,"status":status,"evidence":"","pending":false,"note":"","run":""}
	if str(definition.get("goalStep",""))!="": item.goalStep = str(definition.goalStep)
	updated.append(item)
	if not save(updated): return {"error":"the quest log could not be saved"}
	next_id += 1
	return item

func change(id,patch):
	var index = items.find_custom(func(item): return item.id==int(id))
	if index<0: return false
	var updated = items.duplicate()
	updated[index] = items[index].duplicate(true)
	updated[index].merge(patch,true)
	if not save(updated): return false
	if record!=null and items[index].status=="done" and str(patch.get("status",""))=="done": record.quest_done(items[index],Time.get_unix_time_from_system())
	return true

## A resident may only act on their own open quests and the town's.
func open_for(resident):
	return items.filter(func(item): return item.status=="open" and item.resident in ["",resident])

func reachable(id,resident):
	for item in open_for(resident):
		if item.id==int(id): return item
	return {}

func start(id,resident,run):
	var item = reachable(id,resident)
	if item.is_empty(): return "no such open quest"
	if item.type!="run": return "only a run quest is started this way"
	if item.run!="" and item.run!=run: return "another task is already working on that quest"
	return "" if change(id,{"run":run,"note":""}) else "the quest log could not be saved"

func progress(id,resident,step,note):
	var item = reachable(id,resident)
	if item.is_empty(): return "no such open quest"
	var steps = item.steps.duplicate(true)
	for row in steps:
		if row.key==str(step):
			row.done = true
			row.note = str(note).left(200)
			return "" if change(id,{"steps":steps}) else "the quest log could not be saved"
	return "no such step"

func attest(id,resident,evidence):
	var item = reachable(id,resident)
	if item.is_empty(): return "no such open quest"
	if item.type!="attest": return "this quest completes mechanically, not by attestation"
	if item.pending: return "this quest is already awaiting the player's confirmation"
	var text = str(evidence).strip_edges().left(600)
	if text.length()<MIN_EVIDENCE: return "attesting completion needs real evidence of what was done"
	return "" if change(id,{"pending":true,"evidence":text,"note":""}) else "the quest log could not be saved"

## The player's decision. Confirming completes; declining keeps the quest open with a note.
func confirm(id,accepted,note=""):
	var item = find(id)
	if item.is_empty() or item.status!="open" or item.type!="attest": return false
	if accepted: return change(id,{"status":"done","pending":false})
	if not item.pending: return false
	return change(id,{"pending":false,"evidence":"","note":note if note!="" else "The player declined this as not finished."})

func accept(id):
	if find(id).get("status")!="proposed": return false
	return change(id,{"status":"open"})

func dismiss(id):
	var item = find(id)
	if item.is_empty() or item.status not in ["open","proposed"]: return false
	var updated = items.duplicate()
	var index = updated.find(item)
	updated[index] = item.duplicate(true)
	updated[index].status = "dismissed"
	var refused = denied.duplicate()
	if item.by!="" and item.title.to_lower() not in refused: refused.append(item.title.to_lower())
	return save(updated,refused.slice(maxi(0,refused.size()-500)))

func settle_run(run,succeeded):
	for item in items.filter(func(row): return row.status=="open" and row.run==run):
		if succeeded: change(item.id,{"status":"done","run":""})
		else: change(item.id,{"run":"","note":"The task working on this did not finish."})

func complete(type,key,resident):
	for item in open_for(resident).filter(func(row): return row.type==type and row.key==key):
		change(item.id,{"status":"done"})

## A saved memory completes the open fact quests whose phrase it contains.
func learned(text,resident):
	var memory = plain(text)
	for item in open_for(resident).filter(func(row): return row.type=="fact" and memory.contains(row.key)):
		change(item.id,{"status":"done"})

func block(resident):
	var rows = open_for(resident)
	if rows.is_empty(): return ""
	var lines = ["QUESTS open for you (use quest_update; completion follows each quest's contract, never your say-so):"]
	var used = lines[0].length()
	for i in range(rows.size()-1,maxi(-1,rows.size()-6),-1):
		var item = rows[i]
		# A fact quest's phrase is not handed to the resident who could save it.
		var text = "#%d %s [%s%s]" % [item.id,item.title,item.type," "+item.key if item.key!="" and item.type!="fact" else ""]
		var open_steps = item.steps.filter(func(step): return not step.done)
		if not open_steps.is_empty(): text += " next step %s: %s" % [open_steps[0].key,open_steps[0].label]
		if item.pending: text += " (awaiting the player)"
		if used+text.length()>BLOCK_LIMIT: break
		used += text.length()
		lines.append(text)
	return "\n".join(PackedStringArray(lines))
