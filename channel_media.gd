extends RefCounted
## Saves files sent in watched channels that set saveMedia, into a quarantine folder no resident can read.
## Files are never opened or run. A resident gets one only when the player copies it.

const Web = preload("res://native_web.gd")
const Job = preload("res://channel_job.gd")
const Telegram = preload("res://telegram_channel.gd")
const ROOT = "user://core-native/media/"
const CONNECTOR = "^[a-z][a-z0-9-]{0,39}\\z"
const NAME = "^[0-9]{10,16}-[A-Za-z0-9_-]{1,40}\\.(png|jpg|gif|webp|pdf|txt)\\z"
static var max_file = 5242880
static var max_total = 104857600
static var max_poll = 5
var queue = []      # {id,entry,name,from}; memory only
var active = {}
var taken = 0
var note = ""

static func matches(pattern,value):
	return value is String and RegEx.create_from_string(pattern).search(value)!=null

static func safe_name(value,limit):
	return RegEx.create_from_string("[^A-Za-z0-9_-]").sub(str(value),"_",true).left(limit)

## The files a received message names, as {name,from}. "from" is checked only when it is fetched.
static func refs(kind,row,secret):
	var found = []
	match kind:
		"slack": found = pick(row.get("files"),"name",["url_private_download","url_private"])
		"discord-inbox": found = pick(row.get("attachments"),"filename",["url"])
		"signal": found = pick(row.get("attachments"),"filename",["id"])
		"matrix": found = pick([row],"filename" if row.has("filename") else "body",["url"])
		"telegram":
			found = pick([row.get("document")],"file_name",["file_id"])
			var sizes = row.get("photo")   # one picture in several sizes, the largest last
			if sizes is Array and not sizes.is_empty(): found.append_array(pick([sizes[-1]],"",["file_id"]))
	for ref in found: ref.name = ref.name.replace(secret,"[redacted]")
	return found

static func pick(list,name_key,from_keys):
	var found = []
	if not list is Array: return found
	for item in list:
		if not item is Dictionary: continue
		for key in from_keys:
			if item.get(key) is String:
				var name = item.get(name_key)
				found.append({"name":name.left(120) if name is String and name!="" else "file","from":item[key]})
				break
	return found

static func placeholder(files):
	return "(sent a file: %s)" % ", ".join(PackedStringArray(files.slice(0,3).map(func(ref): return safe_name(ref.name.get_basename(),40))))

static func options():
	return {"redirects":false,"limit":max_file,"accept":"*/*"}

## The one request that may fetch a file, or null. The address is rebuilt on the service's own host,
## so a saved credential cannot go anywhere else. Telegram's first step is getFile.
static func request(entry,from):
	var settings = options()
	match entry.kind:
		"slack","discord-inbox":
			var slack = entry.kind=="slack"
			var hosts = "files\\.slack\\.com" if slack else "cdn\\.discordapp\\.com|media\\.discordapp\\.net"
			var found = RegEx.create_from_string("^https://("+hosts+")(/[A-Za-z0-9._~%!$'()*+,;=:@&?/-]+)\\z").search(from)
			if found==null: return null
			if slack: settings.headers = ["Authorization: Bearer "+entry.bot_token]
			var origin = Job.origin("https://"+found.get_string(1),"ALDERWICK_SLACK_TEST_ORIGIN" if slack else "ALDERWICK_DISCORD_TEST_ORIGIN")
			return Web.Fetch.new(origin+found.get_string(2),"",settings)
		"telegram":
			if not matches("^[A-Za-z0-9_-]{1,200}\\z",from): return null
			return Telegram.fetch(entry,"getFile?file_id="+from)
		"signal":
			if not matches("^[A-Za-z0-9_-]{1,100}(\\.[A-Za-z0-9]{1,10})?\\z",from): return null
			settings.loopback = true
			return Web.Fetch.new(entry.url+"/v1/attachments/"+from,"",settings)
		"matrix":
			var found = RegEx.create_from_string("^mxc://([A-Za-z0-9][A-Za-z0-9.-]{0,252}(?::[0-9]{1,5})?)/([A-Za-z0-9_-]{1,255})\\z").search(from)
			if found==null: return null
			settings.headers = ["Authorization: Bearer "+entry.bot_token]
			return Web.Fetch.new(entry.url.trim_suffix("/")+"/_matrix/client/v1/media/download/%s/%s" % [found.get_string(1),found.get_string(2)],"",settings)
	return null

static func telegram_file(entry,path):
	if not matches("^[A-Za-z0-9_-]{1,64}(/[A-Za-z0-9_-][A-Za-z0-9_.-]{0,127}){1,3}\\z",path): return null
	var origin = Job.origin("https://api.telegram.org","ALDERWICK_TELEGRAM_TEST_ORIGIN")
	return Web.Fetch.new(origin+"/file/bot"+entry.bot_token+"/"+path,"",options())

## The extension the first bytes allow, or "". The sender's name and content type never choose it.
static func extension(bytes):
	if bytes.is_empty(): return ""
	var head = bytes.slice(0,12).hex_encode()
	if head.begins_with("89504e470d0a1a0a"): return "png"
	if head.begins_with("ffd8ff"): return "jpg"
	if head.begins_with("474946383761") or head.begins_with("474946383961"): return "gif"
	if head.begins_with("52494646") and head.substr(16)=="57454250": return "webp"
	if head.begins_with("255044462d"): return "pdf"
	return "" if bytes.has(0) else "txt"

func busy():
	return not queue.is_empty() or not active.is_empty()

func begin():
	taken = 0
	note = ""

func add(id,entry,files):
	for ref in files:
		# shortcut: files over the per-check limit are dropped, not retried; add a saved queue if players miss them.
		if taken>=max_poll:
			note = "Some files were not saved: only %d are fetched per check." % max_poll
			return
		taken += 1
		queue.append({"id":id,"entry":entry.duplicate(),"name":ref.name,"from":ref.from})

func current(connectors,job):
	var entry = connectors.items.get(job.id,{})
	return entry==job.entry and entry.get("enabled",false) and entry.get("watch",false) and entry.get("save_media",false)

func step(connectors):
	if active.is_empty():
		if queue.is_empty(): return
		var job = queue.pop_front()
		if not current(connectors,job): return
		job.request = request(job.entry,job.from)
		job.lookup = job.entry.kind=="telegram"
		if job.request==null: refuse(job,"its address is not one this service uses")
		else: active = job
		return
	active.request.step()
	if not active.request.done: return
	var job = active
	active = {}
	if not current(connectors,job): return
	if job.lookup:
		var parser = JSON.new()
		var data = parser.data if job.request.ok and parser.parse(job.request.body.get_string_from_utf8())==OK else null
		var found = data.get("result") if data is Dictionary else null
		job.request = telegram_file(job.entry,found.get("file_path")) if found is Dictionary else null
		job.lookup = false
		if job.request==null: refuse(job,"Telegram did not give a usable file address")
		else: active = job
		return
	var problem = keep(job.id,job.name,job.request)
	if problem!="": refuse(job,problem)

func refuse(job,why):
	note = "A file from %s was not saved: %s." % [job.entry.name,why]

func keep(id,name,fetched):
	var bytes = fetched.body
	if not fetched.ok or fetched.headers.has("content-length") and int(fetched.headers["content-length"])!=bytes.size():
		return "the download failed or it was over the size limit"
	var type = extension(bytes)
	# A web page is usually a sign-in or error page, not the file.
	if type=="" or fetched.ctype.contains("text/html"): return "only pictures, PDF and plain text are kept"
	var used = saved().reduce(func(sum,row): return sum+row.bytes,0)
	if used+bytes.size()>max_total: return "the saved files folder is full"
	if not matches(CONNECTOR,id): return "the connector name is not usable"
	var folder = ProjectSettings.globalize_path(ROOT+id)
	if DirAccess.make_dir_recursive_absolute(folder)!=OK: return "the folder could not be made"
	var stem = safe_name(name.get_basename(),40)
	if stem=="": stem = "file"
	var stamp = int(Time.get_unix_time_from_system()*1000.0)
	while FileAccess.file_exists(folder.path_join("%d-%s.%s" % [stamp,stem,type])): stamp += 1
	var target = folder.path_join("%d-%s.%s" % [stamp,stem,type])
	var file = FileAccess.open(target+".tmp",FileAccess.WRITE)
	var written = file!=null and file.store_buffer(bytes)
	if file: file.close()
	if not written or DirAccess.rename_absolute(target+".tmp",target)!=OK:
		DirAccess.remove_absolute(target+".tmp")
		return "it could not be written"
	return ""

## Saved files, newest first: {connector,file,bytes}.
static func saved():
	var rows = []
	var base = ProjectSettings.globalize_path(ROOT)
	if not DirAccess.dir_exists_absolute(base): return rows
	for id in DirAccess.get_directories_at(base):
		for file in DirAccess.get_files_at(base.path_join(id)):
			var path = path_of(id,file)
			if path=="": continue
			var open = FileAccess.open(path,FileAccess.READ)
			if open: rows.append({"connector":id,"file":file,"bytes":open.get_length()})
	rows.sort_custom(func(a,b): return a.file>b.file)
	return rows

static func path_of(id,file):
	if not matches(CONNECTOR,id) or not matches(NAME,file): return ""
	return ProjectSettings.globalize_path(ROOT+id+"/"+file)

static func delete(id,file):
	var path = path_of(id,file)
	if path=="" or not FileAccess.file_exists(path): return "That saved file was not found."
	return "" if DirAccess.remove_absolute(path)==OK else "The file could not be deleted."

static func copy(id,file,target):
	var path = path_of(id,file)
	if path=="" or not FileAccess.file_exists(path): return "That saved file was not found."
	if target=="" or FileAccess.file_exists(target): return "The resident already has a file with that name."
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK or DirAccess.copy_absolute(path,target)!=OK:
		return "The file could not be copied."
	return ""
