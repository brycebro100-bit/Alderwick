extends RefCounted
## Alderwick Core, native (stage 2, step 7): scheduled tasks on the game clock. Replaces Core's cron.js / cron-store.js /
## cron-driver.js for native runs. A schedule runs a resident's task once per game day at a set time; a run that the
## budget refuses, or that finds the resident already busy, is skipped for that day and logged.
const PATH = "user://core-native/schedules.json"
var items = []      # {id, resident, task, hour, minute, last_day, paused?}
var next_id = 1
var retry_due_at = 0

func _init():
	var f = FileAccess.open(PATH,FileAccess.READ)
	var v = JSON.parse_string(f.get_as_text()) if f else null
	if typeof(v)==TYPE_DICTIONARY:
		items = v.get("items",[])
		next_id = int(v.get("next_id",1))

func save(updated: Array, updated_next_id: int) -> bool:
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(PATH.get_base_dir()))!=OK:
		return false
	var temp_path = PATH+".tmp"
	var f = FileAccess.open(temp_path,FileAccess.WRITE)
	if f==null: return false
	f.store_string(JSON.stringify({"items":updated,"next_id":updated_next_id}))
	f.flush()
	var write_error = f.get_error()
	f.close()
	if write_error!=OK: return false
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temp_path),ProjectSettings.globalize_path(PATH))!=OK:
		return false
	items = updated
	next_id = updated_next_id
	return true

static func game_minutes(seconds): return 540+int(seconds*1.7)

static func parse_time(t):
	var m = RegEx.create_from_string("^\\s*(\\d{1,2}):(\\d{2})\\s*\\z").search(str(t))
	if m==null: return []
	var h = int(m.get_string(1))
	var mi = int(m.get_string(2))
	if h>23 or mi>59: return []
	return [h,mi]

func add(resident,task,time_text,seconds):
	var hm = parse_time(time_text)
	if hm.is_empty(): return {"error":"Use a time like 09:30."}
	if task.strip_edges()=="": return {"error":"What should be done?"}
	var now = game_minutes(seconds)
	var day = int(now/1440.0)
	# if today's time already passed, the first run is tomorrow
	var already = (now%1440)>=hm[0]*60+hm[1]
	var item = {"id":next_id,"resident":resident,"task":task.strip_edges().left(400),"hour":hm[0],"minute":hm[1],"last_day":day if already else day-1}
	var updated = items.duplicate()
	updated.append(item)
	if not save(updated,next_id+1): return {"error":"Could not save the schedule."}
	return item

func remove(id) -> Error:
	for i in items.size():
		if int(items[i].id)==int(id):
			var updated = items.duplicate()
			updated.remove_at(i)
			return OK if save(updated,next_id) else ERR_FILE_CANT_WRITE
	return ERR_DOES_NOT_EXIST

func set_paused(id, paused: bool, seconds) -> Error:
	for i in items.size():
		var item = items[i]
		if int(item.id)!=int(id): continue
		if item.get("paused",false)==paused: return OK
		var changed = item.duplicate()
		changed.paused = paused
		if not paused:
			var now = game_minutes(seconds)
			var day = int(now/1440.0)
			if (now%1440)>=int(item.hour)*60+int(item.minute):
				changed.last_day = maxi(int(item.last_day),day)
		var updated = items.duplicate()
		updated[i] = changed
		return OK if save(updated,next_id) else ERR_FILE_CANT_WRITE
	return ERR_DOES_NOT_EXIST

# Returns the schedules due now (and marks them done for today).
func due(seconds,eligible: Callable = Callable()):
	if Time.get_ticks_msec()<retry_due_at: return []
	var now = game_minutes(seconds)
	var day = int(now/1440.0)
	var out = []
	var updated = items.duplicate()
	for i in items.size():
		var it = items[i]
		if eligible.is_valid() and not eligible.call(it): continue
		if not it.get("paused",false) and day>int(it.last_day) and (now%1440)>=int(it.hour)*60+int(it.minute):
			var claimed = it.duplicate()
			claimed.last_day = day
			updated[i] = claimed
			out.append(claimed)
	if not out.is_empty() and not save(updated,next_id):
		retry_due_at = Time.get_ticks_msec()+1000
		return []
	return out

## Stores the latest launch attempt or completed run for the routine rail.
func set_outcome(id,outcome,detail="",at=0):
	for i in items.size():
		if int(items[i].id)!=int(id): continue
		var changed = items[i].duplicate(true)
		changed.last_outcome = str(outcome).left(24)
		changed.last_detail = str(detail).strip_edges().left(180)
		changed.last_attempt = int(at) if at>0 else int(Time.get_unix_time_from_system())
		var updated = items.duplicate(true)
		updated[i] = changed
		return save(updated,next_id)
	return false

func describe(names,seconds=0):
	if items.is_empty(): return "No scheduled tasks."
	var lines = PackedStringArray()
	for item in items:
		lines.append(describe_item(item,names,seconds))
	return "\n".join(lines)

func describe_item(item,names,seconds=0):
	var name = names[item.resident] if item.resident>=0 and item.resident<names.size() else "Orchestrator"
	var state = "paused" if item.get("paused",false) else "daily"
	var next = "paused" if item.get("paused",false) else next_due(item,seconds)
	var previous = ""
	if int(item.get("last_attempt",0))>0:
		var at = Time.get_datetime_dict_from_unix_time(int(item.last_attempt))
		var outcome = str(item.get("last_outcome","started"))
		previous = " · last %s %02d:%02d" % [outcome,int(at.hour),int(at.minute)]
		if outcome in ["skipped","failed","cancelled","stopped"] and str(item.get("last_detail",""))!="": previous += " (%s)" % str(item.last_detail).left(28)
	return "#%d  %02d:%02d %s · %s%s · %s: %s" % [item.id,item.hour,item.minute,state,next,previous,name,item.task.left(30)]

## The game clock advances only while the town runs. Describe the delay in game time, not real time.
static func next_due(item,seconds):
	var now = game_minutes(seconds)
	var day = int(floor(float(now)/1440.0))
	var minute_of_day = posmod(now,1440)
	var target = int(item.hour)*60+int(item.minute)
	if day>int(item.get("last_day",day-1)) and minute_of_day>=target: return "due now"
	var next_day = day if target>minute_of_day else day+1
	if next_day<=int(item.get("last_day",day-1)): next_day = int(item.last_day)+1
	var remaining = next_day*1440+target-now
	if remaining<=0: return "due now"
	if remaining<60: return "due in %dm game time" % remaining
	if remaining<1440: return "due in %dh%02dm game time" % [remaining/60,remaining%60]
	var days = int(floor(float(remaining)/1440.0))
	return "due in %d game day%s" % [days,"" if days==1 else "s"]
