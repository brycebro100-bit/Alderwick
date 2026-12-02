extends RefCounted
## Local, encrypted inbox for opted-in channel watches.

const PATH = "user://core-native/channel-inbox.cfg"
const Channels = preload("res://channels.gd")
const ChannelMedia = preload("res://channel_media.gd")
var media = ChannelMedia.new()
const PAGE = 25
const MAX_PAGES = 4
var rows = []
var watermarks = {}
var readable = true
var queue = []
var active = {}
var notice = ""
var added = 0
var errors = []
var arrivals = []   # messages saved since the controller last looked, for channels that draft replies

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var config = ConfigFile.new()
	if config.load_encrypted_pass(PATH,OS.get_unique_id())!=OK:
		readable = false
		return
	var stored_rows = config.get_value("inbox","messages",null)
	var stored_watermarks = config.get_value("inbox","watermarks",null)
	if not stored_rows is Array or not stored_watermarks is Dictionary:
		readable = false
		return
	rows = stored_rows
	watermarks = stored_watermarks
	for row in rows:   # saved by the Discord-only inbox
		if not row.has("kind"):
			row.kind = "discord-inbox"
			row.at = (str(row.id).to_int()>>22)+1420070400000

func save(updated,updated_watermarks):
	var target = ProjectSettings.globalize_path(PATH)
	if not readable or DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var config = ConfigFile.new()
	config.set_value("inbox","messages",updated)
	config.set_value("inbox","watermarks",updated_watermarks)
	if config.save_encrypted_pass(target+".tmp",OS.get_unique_id())!=OK or DirAccess.rename_absolute(target+".tmp",target)!=OK:
		return false
	rows = updated
	watermarks = updated_watermarks
	return true

func busy():
	if media.busy(): return true
	return not active.is_empty() or not queue.is_empty()

static func watched(entry):
	return entry.get("enabled",false) and entry.get("watch",false) and Channels.can_read(entry.get("kind"))

func begin(connectors,live_only=false):
	if busy(): return
	media.begin()
	added = 0
	errors = []
	if not readable:
		notice = "The saved inbox could not be read."
		errors.append(notice)
		return
	for id in connectors.items:
		if watched(connectors.items[id]) and (not live_only or connectors.items[id].get("live",false)): queue.append(id)
	notice = "Checking watched channels…" if busy() else "No watched channels."

func step(connectors):
	if not busy(): return
	if active.is_empty() and queue.is_empty():   # channels are read; now their files
		media.step(connectors)
		if not busy(): finish_poll()
		return
	if active.is_empty():
		var id = queue.pop_front()
		var entry = connectors.items.get(id,{})
		if watched(entry):
			active = {"id":id,"entry":entry.duplicate(),"request":Channels.reader(entry,PAGE,"",checkpoint(id,entry)),"data":[],"page":1}
		if not busy(): finish_poll()
		return
	var reader = active.request
	reader.step()
	if not reader.done: return
	var current = connectors.items.get(active.id,{})
	if current==active.entry:
		if reader.ok:
			active.data.append_array(reader.messages)
			var saved = str(watermarks.get(cursor_key(active.id,current),""))
			var oldest = str(reader.messages[-1].mark) if not reader.messages.is_empty() else ""
			if saved!="" and reader.next!="" and not Channels.drained(current.kind) and (oldest=="" or newer(oldest,saved)):
				if active.page<MAX_PAGES:
					active.page += 1
					active.request = Channels.reader(current,PAGE,reader.next)
					return
				errors.append(current.name+" had more than %d new messages." % (PAGE*MAX_PAGES))
			store_page(active.id,current,active.data,reader.mark)
		else: errors.append("Could not read "+current.name+".")
	active = {}
	if not busy(): finish_poll()

func finish_poll():
	notice = "%d new messages." % added
	if not errors.is_empty(): notice += " "+errors[0]
	if media.note!="": notice += " "+media.note

static func newer(candidate,previous):
	return candidate.length()>previous.length() or (candidate.length()==previous.length() and candidate>previous)

static func later(left,right):
	return left.at>right.at if left.at!=right.at else newer(str(left.id),str(right.id))

func cursor_key(id,entry):
	return id+":"+entry.channel_id

## Telegram restarts its update numbering after a quiet week and keeps updates for a day,
## so an old checkpoint is dropped instead of being sent back as an offset.
func checkpoint(id,entry):
	var key = cursor_key(id,entry)
	if entry.kind=="telegram" and Time.get_unix_time_from_system()-float(watermarks.get(key+":at",0))>518400:
		return ""
	return str(watermarks.get(key,""))

func store_page(id,entry,messages,seen_mark=""):
	var channel = entry.channel_id
	var key = cursor_key(id,entry)
	var since = checkpoint(id,entry)
	var seen_before = watermarks.has(key)   # the first check imports history, which gets no replies
	var latest = since
	var fresh = []
	var seen = {}
	var wanted = []
	var file_only = {}
	for row in rows:
		if row.connector==id and row.channel==channel: seen[row.id] = true
	for message in messages:
		var mark = str(message.mark)
		# Matrix messages can share a millisecond; a drained service only hands out each message once.
		var recent = Channels.drained(entry.kind) or newer(mark,since) or (entry.kind=="matrix" and mark==since)
		if mark=="" or message.id=="" or seen.has(message.id) or not recent: continue
		seen[message.id] = true
		if newer(mark,latest) or Channels.drained(entry.kind) and latest==since: latest = mark
		var files = message.get("files",[]) if entry.get("save_media",false) else []
		wanted.append_array(files)
		if not files.is_empty() and message.text.strip_edges()=="":
			message.text = ChannelMedia.placeholder(files)
			file_only[message.id] = true
		if message.text.strip_edges()=="":
			continue
		fresh.append({"id":message.id,"connector":id,"channel":channel,"name":entry.name,"kind":entry.kind,"at":message.at,
			"author":message.author,"sender":message.get("sender",""),"timestamp":message.timestamp,"text":message.text})
	if seen_mark!="": latest = seen_mark
	# An empty first check is still recorded, so the first real message after it counts as new.
	if seen_before and latest==since and fresh.is_empty(): return
	var next_marks = watermarks.duplicate()
	next_marks[key] = latest
	next_marks[key+":at"] = Time.get_unix_time_from_system()
	var updated = fresh+rows
	updated.sort_custom(later)
	if save(updated.slice(0,200),next_marks):
		added += fresh.size()
		if seen_before: arrivals.append_array(fresh)
		# A bare file gets no reply draft. A first check imports history, whose files are left alone;
		# a drained service never offers them again, so those are fetched at once.
		arrivals = arrivals.filter(func(row): return row.connector!=id or not file_only.has(row.id))
		if seen_before or Channels.drained(entry.kind): media.add(id,entry,wanted)
	else: errors.append("Could not save messages from "+entry.name+".")

func forget(id):
	var marks = watermarks.duplicate()
	for key in watermarks:
		if key.begins_with(id+":"): marks.erase(key)
	return save(rows.filter(func(row): return row.connector!=id),marks)

func visible(connectors):
	return rows.filter(func(row):
		var entry = connectors.items.get(row.connector,{})
		return watched(entry) and entry.get("channel_id")==row.channel)
