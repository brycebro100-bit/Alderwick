extends RefCounted
## Replies and scheduled results waiting for the player. Nothing here is sent until the player sends it, except
## reply drafts on a channel whose settings ask for automatic sending, within its hourly limit.
## status: waiting (to be written) -> writing -> ready -> sending -> removed once delivery is confirmed, else failed.

const Channels = preload("res://channels.gd")
const PATH = "user://core-native/channel-drafts.cfg"
const LIMIT = 2000
const KEEP = 50
const AUTO_LENGTH = 500
var sent = {}    # connector -> times of automatic sends in the last hour
var local_items = [] # local proposals, never eligible for channel sending
var items = []   # {id,connector,channel,resident,title,prompt,text,status,note}
var next_id = 1
var readable = true

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var config = ConfigFile.new()
	if config.load_encrypted_pass(PATH,OS.get_unique_id())!=OK:
		readable = false
		return
	var saved = config.get_value("drafts","items",null)
	if not saved is Array:
		readable = false
		return
	items = saved
	var local = config.get_value("drafts","local",[])
	if not local is Array:
		readable = false
		return
	local_items = local
	var times = config.get_value("drafts","sent",{})
	sent = times if times is Dictionary else {}
	for item in items:
		next_id = maxi(next_id,int(item.id)+1)
		if item.status=="writing": item.status = "waiting"
		elif item.status=="sending":
			item.status = "failed"
			item.note = "Delivery could not be confirmed. Check the channel before sending this again."

func save(updated,times=sent,local=local_items):
	var target = ProjectSettings.globalize_path(PATH)
	if not readable or DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var config = ConfigFile.new()
	config.set_value("drafts","items",updated)
	config.set_value("drafts","sent",times)
	config.set_value("drafts","local",local)
	if config.save_encrypted_pass(target+".tmp",OS.get_unique_id())!=OK or DirAccess.rename_absolute(target+".tmp",target)!=OK:
		return false
	items = updated
	sent = times
	local_items = local
	return true

## Counts one automatic send against the channel's hourly limit; false when the limit is used up.
func take_turn(connector,limit,now):
	var recent = sent.get(connector,[]).filter(func(at): return now-int(at)<3600)
	if recent.size()>=limit: return false
	var times = sent.duplicate(true)
	recent.append(now)
	times[connector] = recent
	return save(items,times)

## The text exactly as it would be sent, or "" when it may not be sent. Line breaks are kept.
static func clean(kind,value):
	var text = str(value).replace("\r\n","\n")
	text = RegEx.create_from_string("[^\\P{Cc}\\n\\t]|[\\p{Cf}\\p{Zl}\\p{Zp}]").sub(text,"",true).strip_edges().left(LIMIT)
	if kind=="slack" and not Channels.Slack.safe_message(text): return ""
	return text

## A draft with a prompt still has to be written; one with text is ready for review.
func add(connector,entry,resident,title,text="",prompt=""):
	var updated = items.duplicate()
	if updated.size()>=KEEP:
		var old = updated.find_custom(func(item): return item.status=="failed")
		if old<0: return false
		updated.remove_at(old)
	var item = {"id":next_id,"connector":connector,"channel":entry.channel_id,"resident":resident,"title":title,
		"prompt":prompt,"text":text,"status":"waiting" if prompt!="" else "ready","note":"","at":Time.get_unix_time_from_system()*1000.0}
	if prompt=="":
		item.text = clean(entry.kind,text)
		if item.text=="":
			item.status = "failed"
			item.note = "This result cannot be sent as written."
	updated.append(item)
	if not save(updated): return false
	next_id += 1
	return true

func find(id):
	for item in items:
		if int(item.id)==int(id): return item
	return {}

func update(id,patch):
	var index = items.find_custom(func(item): return int(item.id)==int(id))
	if index<0: return false
	var updated = items.duplicate()
	updated[index] = items[index].duplicate()
	updated[index].merge(patch,true)
	return save(updated)

func discard(id):
	return save(items.filter(func(item): return int(item.id)!=int(id)))

func forget(connector):
	return save(items.filter(func(item): return item.connector!=connector))

func visible(connectors):
	return items.filter(func(item):
		var entry = connectors.items.get(item.connector,{})
		return entry.get("enabled",false) and entry.get("channel_id")==item.channel)

## Local proposals have no connector, destination, or send action.
func add_local(title,text):
	var cleaned = clean("local",text)
	if cleaned=="" or local_items.size()>=KEEP: return false
	var updated = local_items.duplicate(true)
	updated.append({"id":Crypto.new().generate_random_bytes(8).hex_encode(),"title":str(title).left(80),"text":cleaned,"at":Time.get_unix_time_from_system()*1000.0,"kept":false})
	return save(items,sent,updated)

func update_local(id,keep):
	var updated = local_items.duplicate(true)
	var index = updated.find_custom(func(row): return row.id==id)
	if index<0: return false
	if keep: updated[index].kept = true
	else: updated.remove_at(index)
	return save(items,sent,updated)
