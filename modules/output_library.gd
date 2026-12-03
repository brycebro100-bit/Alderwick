extends RefCounted
## Retain up to the newest 500 output runs within 2 MB; work files are never removed.
const PATH = "user://core-native/outputs.json"
const LIMIT = 500
const MAX_BYTES = 2000000
var runs = []
var readable = true
var save_error = false

func _init():
 if not FileAccess.file_exists(PATH): return
 var f = FileAccess.open(PATH,FileAccess.READ)
 if f==null or f.get_length()>MAX_BYTES: readable = false; return
 var data = JSON.parse_string(f.get_as_text())
 if not data is Array: readable = false; return
 for row in data.slice(0,LIMIT):
  if not row is Dictionary or not row.get("output_key") is String:
   readable = false
   runs.clear()
   return
  runs.append(row)

static func has_outputs(row):
 return (row.get("deliverable") is Dictionary and not row.deliverable.is_empty()) or (row.get("artifacts") is Array and not row.artifacts.is_empty())

static func key_for(row):
 if str(row.get("output_key",""))!="": return str(row.output_key)
 var copy = row.duplicate(true)
 copy.erase("output_decisions")
 copy.erase("rating")
 copy.erase("seen")
 return JSON.stringify(copy).sha256_text()

func seed(ledger_runs):
 if not readable or not ledger_runs is Array: return
 var known = {}
 for row in runs: known[row.output_key] = true
 var added = []
 for row in ledger_runs:
  if not row is Dictionary or not has_outputs(row): continue
  var id = key_for(row)
  if known.has(id): continue
  var saved = snapshot(row,id)
  added.append(saved)
  known[id] = true
 if added.is_empty(): return
 var combined = added+runs
 var kept = []
 var bytes = 2
 for row in combined:
  var size = JSON.stringify(row).to_utf8_buffer().size()+1
  if kept.size()>=LIMIT or bytes+size>MAX_BYTES: break
  kept.append(row)
  bytes += size
 if kept.is_empty(): save_error = true; return
 var previous = runs
 runs = kept
 save_error = not save()
 if save_error: runs = previous

func snapshot(row,id):
 var saved = {}
 for field in ["at","ts","resident","model","engine","in","out","usd","source","end","title","preview","problem","rating"]:
  if row.has(field): saved[field] = str(row[field]).left(2000) if row[field] is String else row[field]
 saved.output_key = id
 var deliverable = row.get("deliverable",{})
 if deliverable is Dictionary and not deliverable.is_empty(): saved.deliverable = {"title":str(deliverable.get("title","")).left(500),"summary":str(deliverable.get("summary","")).left(1000)}
 var artifacts = []
 if row.get("artifacts") is Array:
  for item in row.artifacts:
   if item is Dictionary:
    var path = str(item.get("path",item.get("target",""))).left(1000)
    if path!="": artifacts.append({"path":path})
 saved.artifacts = artifacts
 if row.get("output_decisions") is Dictionary: saved.output_decisions = row.output_decisions.duplicate(true)
 return saved

func save():
 if not readable: return false
 var json = JSON.stringify(runs)
 if json.to_utf8_buffer().size()>MAX_BYTES: return false
 DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH.get_base_dir()))
 var f = FileAccess.open(PATH+".tmp",FileAccess.WRITE)
 if f==null: return false
 f.store_string(json)
 f.flush()
 if f.get_error()!=OK: return false
 f.close()
 return DirAccess.rename_absolute(ProjectSettings.globalize_path(PATH+".tmp"),ProjectSettings.globalize_path(PATH))==OK
