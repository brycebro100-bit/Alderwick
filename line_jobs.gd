extends RefCounted
## One saved record for every workflow run: the request, each step, the work being carried and how it ended.
## A held job waits here for the player, across restarts.

const PATH = "user://core-native/line-jobs.json"
const KEEP = 50
var items = []
var next_id = 1
var ready = true

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary or not data.get("items") is Array:
		ready = false
		return
	for item in data.items:
		if not item is Dictionary or not item.has_all(["id","name","manifest","status","steps","position","carry","feedback","passes","note","input"]):
			ready = false
			return
	items = data.items
	for item in items:
		item.id = int(item.id)
		next_id = maxi(next_id,item.id+1)
		if item.status=="running": item.status = "interrupted"

func save(updated):
	if not ready: return false
	var target = ProjectSettings.globalize_path(PATH)
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var file = FileAccess.open(target+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify({"items":updated}))
	file.flush()
	var error = file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(target+".tmp",target)!=OK: return false
	items = updated
	return true

func find(id):
	for item in items:
		if item.id==int(id): return item
	return {}

## Adds the record, or replaces the one with its id. Held jobs are never dropped to make room.
func put(record):
	var updated = items.duplicate()
	if int(record.id)==0:
		record.id = next_id
		while updated.size()>=KEEP:
			var old = updated.find_custom(func(item): return item.status!="held")
			if old<0: break
			updated.remove_at(old)
		updated.append(record.duplicate(true))
		if not save(updated): return false
		next_id += 1
		return true
	var index = updated.find_custom(func(item): return item.id==int(record.id))
	if index<0: return false
	updated[index] = record.duplicate(true)
	return save(updated)
