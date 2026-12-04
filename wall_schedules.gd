extends RefCounted
## Local-clock workflow schedules. A workspace lease ensures there is only one writer to this file.
## A manifest names one trigger: dailyAt "HH:MM", everyMinutes N, onceAt "YYYY-MM-DDTHH:MM", or a five-field cron.
## watchFolder "C:/path" instead runs once for each new or changed file there, at most maxPerHour times an hour.
## A run missed while Alderwick was closed happens once at the next check (cron: missed times from today only).
## "timeZone" reads dailyAt, onceAt and cron on that zone's clock instead of this computer's.

const PATH = "user://core-native/wall-schedules.json"
const TRIGGERS = {"dailyAt":"daily","everyMinutes":"every","onceAt":"once","cron":"cron","watchFolder":"folder","webhook":"hook"}
const FILE_LIMIT = 32768
const SETTLE_SECONDS = 2
const CRON_RANGES = [[0,59],[0,23],[1,31],[1,12],[0,7]]
const ZONE_YEARS = 20
var items = []
var next_id = 1
var ready = true
var runtime = ""   # the bundled node.exe, which has the time zone data

## The local calendar fields plus the real time, which interval schedules use so clock changes do not move them.
static func now():
	var clock = Time.get_datetime_dict_from_system()
	clock.unix = int(Time.get_unix_time_from_system())
	return clock

static func scheduled(manifest):
	return manifest is Dictionary and TRIGGERS.keys().any(func(key): return manifest.has(key))

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Dictionary or not data.get("items") is Array:
		ready = false
		return
	for item in data.items:
		if not valid_item(item):
			ready = false
			return
	items = data.items
	for item in items:
		next_id = maxi(next_id,int(item.id)+1)
		if item.state=="running":
			item.state = "interrupted"

static func valid_item(item):
	if not item is Dictionary or not item.has_all(["id","name","time","paused","state","workflow"]): return false
	if not item.name is String or not item.workflow is Dictionary: return false
	if item.has("zone") and not (item.zone is Dictionary and item.zone.get("name") is String and item.zone.get("offsets") is Array and not item.zone.offsets.is_empty()): return false
	match item.get("kind","daily"):
		"daily": return item.has_all(["minute","last_day"])
		"every": return item.has_all(["every","last"])
		"once": return item.has_all(["at","last"])
		"cron": return item.has("last") and not parse_cron(item.get("expr")).is_empty()
		"folder": return item.has_all(["folder","seen","pending","ready","recent","limit"])
		"hook": return item.has_all(["hook","secret_hash"])
	return false

func save(updated):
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

static func day(clock):
	return int(clock.year)*10000+int(clock.month)*100+int(clock.day)

static func minute(clock):
	return int(clock.hour)*60+int(clock.minute)

## Minutes counted on the local wall clock.
static func stamp(clock):
	return int(Time.get_unix_time_from_datetime_dict(clock)/60.0)

static func real_minutes(clock):
	return int(clock.unix/60.0) if clock.has("unix") else stamp(clock)

## The clock on the schedule's own zone, or the local one it was given.
static func zoned(item,clock):
	if not item.has("zone"): return clock
	var at = seconds(clock)
	var offset = int(item.zone.offsets[0][1])
	for row in item.zone.offsets:
		if int(row[0])>at: break
		offset = int(row[1])
	var wall = Time.get_datetime_dict_from_unix_time(at+offset*60)
	wall.unix = at
	return wall

## shortcut: zone rules are fixed when the schedule is added; add it again after they change.
func zone_table(title,clock):
	if not title is String or RegEx.create_from_string("^[A-Za-z][A-Za-z0-9_+/-]{0,59}\\z").search(title)==null: return {}
	var output = []
	var script = runtime.get_base_dir().path_join("zone-offsets.js")
	# Two days early, because catching up looks back to the start of the day.
	if OS.execute(runtime,[script,title,str(seconds(clock)-172800),str(ZONE_YEARS)],output)!=0: return {}
	var rows = JSON.parse_string(str(output[0]))
	return {"name":title,"offsets":rows} if rows is Array and not rows.is_empty() else {}

## Five fields of numbers, *, lists, ranges and steps. Returns [] when invalid.
static func parse_cron(expression):
	if not expression is String: return []
	var fields = expression.strip_edges().split(" ",false)
	if fields.size()!=5: return []
	var parsed = []
	var pattern = RegEx.create_from_string("^(\\*|([0-9]{1,2})(?:-([0-9]{1,2}))?)(?:/([0-9]{1,2}))?\\z")
	for i in 5:
		var low = CRON_RANGES[i][0]
		var high = CRON_RANGES[i][1]
		var values = {}
		for part in fields[i].split(","):
			var found = pattern.search(part)
			if found==null: return []
			var stride = int(found.get_string(4)) if found.get_string(4)!="" else 1
			var from = low
			var to = high
			if found.get_string(1)!="*":
				from = int(found.get_string(2))
				to = int(found.get_string(3)) if found.get_string(3)!="" else (high if found.get_string(4)!="" else from)
			if stride<1 or from<low or to>high or from>to: return []
			for value in range(from,to+1,stride): values[value%7 if i==4 else value] = true
		parsed.append({"any":fields[i].begins_with("*"),"values":values})
	return parsed

static func cron_matches(fields,clock):
	if not (fields[0].values.has(int(clock.minute)) and fields[1].values.has(int(clock.hour)) and fields[3].values.has(int(clock.month))):
		return false
	var date = fields[2].values.has(int(clock.day))
	var weekday = fields[4].values.has(int(clock.weekday))
	# Standard cron: when both day fields are restricted, either one is enough.
	if not fields[2].any and not fields[4].any: return date or weekday
	return date and weekday

func add(manifest,clock):
	if not ready: return "The wall-clock schedule file could not be read."
	var named = TRIGGERS.keys().filter(func(key): return manifest.has(key))
	if named.size()!=1: return "Give the workflow exactly one of dailyAt, everyMinutes, onceAt, cron, or watchFolder."
	var title = str(manifest.get("name","")).strip_edges().left(70)
	if title=="": return "Give the scheduled workflow a name."
	if items.any(func(item): return item.name.nocasecmp_to(title)==0):
		return "A scheduled workflow with that name already exists."
	var value = manifest[named[0]]
	var item = {"id":next_id,"name":title,"kind":TRIGGERS[named[0]],"paused":false,"state":"scheduled","workflow":manifest}
	if manifest.has("loop"):
		var loop = manifest.loop
		if item.kind!="every" or not loop is Dictionary: return "A loop runs on everyMinutes and sets maxRuns and maxUsd."
		var rounds = loop.get("maxRuns")
		var money = loop.get("maxUsd")
		# Both limits are required: nothing repeats without an end.
		if not (rounds is int or rounds is float) or rounds!=floorf(rounds) or rounds<1 or rounds>50: return "A loop's maxRuns is 1 to 50."
		if not (money is int or money is float) or money<=0 or money>100: return "A loop's maxUsd is above 0 and at most 100."
		if manifest.get("steps",[]).is_empty() or manifest.steps[-1].has("gate") or manifest.steps[-1].has("branches"): return "A loop's last step is an ordinary task, which says whether to go again."
		item.loop = {"max":int(rounds),"usd":float(money),"runs":0,"spent":0.0,"work":"","over":""}
	if manifest.has("timeZone"):
		if item.kind not in ["daily","once","cron"]: return "timeZone goes with dailyAt, onceAt, or cron."
		var zone = zone_table(manifest.timeZone,clock)
		if zone.is_empty(): return "timeZone must be a name such as America/New_York, and the bundled Node runtime must be present to read it."
		item.zone = zone
		clock = zoned(item,clock)
	match item.kind:
		"daily":
			if not value is String or RegEx.create_from_string("^(?:[01][0-9]|2[0-3]):[0-5][0-9]\\z").search(value)==null:
				return "Enter dailyAt in 24-hour HH:MM format."
			var start = int(value.left(2))*60+int(value.right(2))
			item.merge({"time":value,"minute":start,"last_day":day(clock) if minute(clock)>=start else 0})
		"every":
			if not (value is int or value is float) or value!=floorf(value) or value<5 or value>10080:
				return "Enter everyMinutes as a whole number from 5 to 10080."
			item.merge({"time":"every %d min" % int(value),"every":int(value),"last":real_minutes(clock)})
		"once":
			if not value is String or RegEx.create_from_string("^[0-9]{4}-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01])T(?:[01][0-9]|2[0-3]):[0-5][0-9]\\z").search(value)==null:
				return "Enter onceAt as YYYY-MM-DDTHH:MM."
			var at = int(Time.get_unix_time_from_datetime_string(value+":00")/60.0)
			if Time.get_datetime_string_from_unix_time(at*60).left(16)!=value: return "onceAt is not a real date."
			if at<=stamp(clock): return "Choose a onceAt time in the future."
			item.merge({"time":"once "+value.replace("T"," "),"at":at,"last":0})
		"hook":
			var secret = manifest.get("secret")
			if not value is String or RegEx.create_from_string("^[a-z0-9-]{1,40}\\z").search(value)==null: return "webhook is a name of lowercase letters, digits and hyphens."
			if items.any(func(other): return other.get("hook")==value): return "Another workflow already uses that webhook name."
			if not secret is String or secret.length()<20 or secret.length()>200 or RegEx.create_from_string("^[\\x21-\\x7e]*\\z").search(secret)==null:
				return "Set secret to 20 to 200 characters without spaces. Requests must send it."
			# Only a fingerprint of the secret is saved.
			var kept = manifest.duplicate()
			kept.erase("secret")
			item.merge({"time":"webhook "+value,"hook":value,"secret_hash":secret.sha256_text(),"workflow":kept},true)
		"folder":
			if not value is String or not value.is_absolute_path() or not DirAccess.dir_exists_absolute(value):
				return "watchFolder must be the full path of an existing folder."
			var limit = manifest.get("maxPerHour",10)
			if not (limit is int or limit is float) or limit!=floorf(limit) or limit<1 or limit>60: return "maxPerHour is 1 to 60."
			# Files already there when the watch starts never run it.
			item.merge({"time":"new files in "+value.get_file(),"folder":value,"seen":listing(value),"pending":{},"ready":"","recent":[],"limit":int(limit)})
		"cron":
			if parse_cron(value).is_empty():
				return "Enter cron as five fields (minute hour day month weekday) using numbers, *, lists, ranges, and steps."
			item.merge({"time":"cron "+value.strip_edges(),"expr":value,"last":stamp(clock)})
	var updated = items.duplicate()
	updated.append(item)
	if not save(updated): return "Could not save the wall-clock workflow."
	next_id += 1
	return ""

## Top-level files and a signature that changes when they do. Temporary and hidden names are ignored.
static func listing(folder):
	var found = {}
	var directory = DirAccess.open(folder)
	if directory==null: return found
	for file in directory.get_files():
		if file.begins_with(".") or file.begins_with("~") or file.get_extension().to_lower() in ["tmp","part","crdownload","partial"]: continue
		if found.size()>=500: break
		var path = folder.path_join(file)
		found[file] = "%d:%d" % [FileAccess.get_modified_time(path),FileAccess.get_size(path)]
	return found

static func seconds(clock):
	return int(clock.unix) if clock.has("unix") else int(Time.get_unix_time_from_datetime_dict(clock))

## A file is ready once two checks agree on its time and size.
func scan_folders(clock):
	for item in items.duplicate():
		if item.get("kind")!="folder" or item.paused: continue
		var files = listing(item.folder)
		var pending = {}
		var waiting = ""
		for file in files:
			if item.seen.get(file)==files[file]: continue
			pending[file] = files[file]
			var modified = int(files[file].get_slice(":",0))
			if waiting=="" and item.pending.get(file)==files[file] and int(Time.get_unix_time_from_system())-modified>=SETTLE_SECONDS: waiting = file
		if pending!=item.pending or waiting!=item.ready: update(int(item.id),{"pending":pending,"ready":waiting})

## The file's text, or "" when it is empty, unreadable or not text.
static func file_text(path):
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null: return ""
	var bytes = file.get_buffer(mini(file.get_length(),FILE_LIMIT))
	if bytes.has(0): return ""
	return bytes.get_string_from_utf8()

static func is_due(item,clock):
	if item.paused or item.get("loop",{}).get("over","")!="": return false
	if not item.get("queued",[]).is_empty(): return true
	clock = zoned(item,clock)
	match item.get("kind","daily"):
		"every": return real_minutes(clock)-int(item.last)>=int(item.every)
		"hook": return false
		"folder": return item.ready!="" and item.recent.filter(func(at): return seconds(clock)-int(at)<3600).size()<int(item.limit)
		"once": return int(item.last)==0 and stamp(clock)>=int(item.at)
		"cron":
			var fields = parse_cron(item.expr)
			var current = stamp(clock)
			var first = maxi(int(item.last)+1,current-minute(clock))
			for candidate in range(current,first-1,-1):
				if cron_matches(fields,Time.get_datetime_dict_from_unix_time(candidate*60)): return true
			return false
	return int(item.last_day)<day(clock) and int(item.minute)<=minute(clock)

## The change that records this run, saved before the run starts so a restart cannot repeat it.
static func claim(item,clock):
	# Work handed on from another line runs on its own and leaves the regular timing alone.
	if not item.get("queued",[]).is_empty():
		var waiting = item.queued.duplicate()
		var next = waiting.pop_front()
		return {"queued":waiting,"input":next.input,"depth":next.depth}
	clock = zoned(item,clock)
	match item.get("kind","daily"):
		"every":
			if not item.has("loop"): return {"last":real_minutes(clock)}
			# The round is counted before it starts, so a stopped game cannot buy it twice.
			var loop = item.loop.duplicate()
			loop.runs = int(loop.runs)+1
			return {"last":real_minutes(clock),"loop":loop,"input":loop.work}
		"once","cron": return {"last":stamp(clock)}
		"folder":
			var seen = item.seen.duplicate()
			seen[item.ready] = item.pending.get(item.ready,"")
			var recent = item.recent.filter(func(at): return seconds(clock)-int(at)<3600)
			recent.append(seconds(clock))
			var text = file_text(item.folder.path_join(item.ready))
			return {"seen":seen,"ready":"","recent":recent,"input":"" if text=="" else "File %s:\n%s" % [item.ready,text]}
	return {"last_day":day(clock)}

func named(title):
	for item in items:
		if item.name.nocasecmp_to(title)==0: return item
	return {}

## Queues finished work for a scheduled workflow. At most five can wait.
func queue(title,input,depth):
	var item = named(title)
	if item.is_empty() or item.has("loop") or item.get("queued",[]).size()>=5: return false
	var waiting = item.get("queued",[]).duplicate()
	waiting.append({"input":input,"depth":depth})
	return update(int(item.id),{"queued":waiting})

func due(clock):
	if not ready: return []
	return items.filter(func(item): return is_due(item,clock))

func update(id,patch):
	var index = items.find_custom(func(item): return int(item.id)==id)
	if index<0 or not ready: return false
	var updated = items.duplicate()
	updated[index] = items[index].duplicate()
	updated[index].merge(patch,true)
	return save(updated)

## Records a loop round and says why the loop ended, or "" while it goes on.
func settle_loop(id,state,verdict,work,cost):
	var found = items.filter(func(row): return int(row.id)==id)
	if found.is_empty() or not found[0].has("loop"): return ""
	var loop = found[0].loop.duplicate()
	loop.spent = float(loop.spent)+cost
	loop.work = str(work).left(8000)
	if verdict=="approved": loop.over = "the objective was met."
	elif verdict=="blocked": loop.over = "the resident reported it cannot be done."
	elif state!="done": loop.over = "a round did not finish (%s)." % state
	elif int(loop.runs)>=int(loop.max): loop.over = "it used all %d rounds." % int(loop.max)
	elif loop.spent>=loop.usd: loop.over = "it reached its spending limit."
	return loop.over if update(id,{"loop":loop}) else ""

func finish(id,state):
	# A schedule removed while it ran has nothing left to record.
	if ready and items.all(func(item): return int(item.id)!=id): return true
	return update(id,{"state":state,"last_run":seconds(now()),"last_outcome":str(state)})

func remove(id):
	if not ready or items.all(func(item): return int(item.id)!=id): return false
	return save(items.filter(func(item): return int(item.id)!=id))

## Resuming skips times that passed while paused. A one-time run that is overdue still runs.
func set_paused(id,paused,clock):
	var found = items.filter(func(row): return int(row.id)==id)
	if found.is_empty(): return false
	var patch = {"paused":paused}
	if not paused:
		clock = zoned(found[0],clock)
		match found[0].get("kind","daily"):
			"every": patch.last = real_minutes(clock)
			"cron": patch.last = stamp(clock)
			"folder": patch.merge({"seen":listing(found[0].folder),"pending":{},"ready":""})
			"daily":
				if minute(clock)>=int(found[0].minute):
					patch.last_day = maxi(int(found[0].last_day),day(clock))
	return update(id,patch)

func entries():
	return items.map(func(item):
		var state = "paused" if item.paused else ("interrupted · review" if item.state=="interrupted" else str(item.state))
		var zone = item.zone.name if item.has("zone") else "local"
		if item.has("loop"):
			state = "paused · round %d/%d" % [int(item.loop.runs),int(item.loop.max)] if item.paused else ("round %d/%d, $%.2f/$%.2f%s" % [int(item.loop.runs),int(item.loop.max),item.loop.spent,item.loop.usd,"" if item.loop.over=="" else " · ended: "+item.loop.over])
		var timing = next_run_hint(item,now())
		var previous = ""
		if int(item.get("last_run",0))>0:
			var ended = Time.get_datetime_dict_from_unix_time(int(item.last_run))
			previous = " · last %s %02d:%02d" % [str(item.get("last_outcome","finished")),int(ended.hour),int(ended.minute)]
		return {"id":"wall-%d"%int(item.id),"line":"%s · %s %s · %s%s%s" % [item.name,item.time,zone,state," · "+timing if timing!="" else "",previous],
			"paused":item.paused,"editable":true})

## Short status for the compact schedule rail; event driven triggers have no clock time.
static func next_run_hint(item,clock):
	if item.paused or item.get("state","")=="interrupted" or item.get("loop",{}).get("over","")!="": return ""
	if not item.get("queued",[]).is_empty(): return "queued handoff"
	clock = zoned(item,clock)
	match item.get("kind","daily"):
		"every":
			var remaining = maxi(0,int(item.get("every",0))-(real_minutes(clock)-int(item.get("last",0))))
			return "due now" if remaining==0 else "in %dm" % remaining
		"daily":
			var target = int(item.get("minute",0))
			if int(item.get("last_day",0))<day(clock) and target<=minute(clock): return "due now"
			var remaining = target-minute(clock)
			if remaining<=0: remaining += 1440
			return "in %dh%02d" % [remaining/60,remaining%60]
		"once":
			if int(item.get("last",0))>0: return "completed"
			return str(item.time).trim_prefix("once ")
		"cron": return "cron trigger"
		"folder": return "when a file arrives"
		"hook": return "on webhook"
	return ""
