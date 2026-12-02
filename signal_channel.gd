extends RefCounted
## Signal chats and groups through a signal-cli REST service on this computer (normal or native mode).
## The saved account number takes the place of a token and is never reported.

const Web = preload("res://native_web.gd")
const Job = preload("res://channel_job.gd")
const Signal_ = preload("res://signal_channel.gd")
const ChannelMedia = preload("res://channel_media.gd")

static func valid_number(value):
	return value is String and RegEx.create_from_string("^\\+[1-9][0-9]{6,14}\\z").search(value)!=null

## The part after "group." in a group ID from the bridge's /v1/groups list, or "".
static func group_suffix(value):
	if not value is String or value.length()>140: return ""
	var found = RegEx.create_from_string("^group\\.([A-Za-z0-9+/]+={0,2})\\z").search(value)
	return found.get_string(1) if found and found.get_string(1).length()%4==0 else ""

static func is_group(value):
	return group_suffix(value)!=""

static func valid_chat(value):
	return valid_number(value) or is_group(value)

## The names received messages may use for a saved group. The bridge's ID normally wraps the received one
## in a second layer of base64, so both are accepted.
static func group_names(channel):
	var suffix = group_suffix(channel)
	var names = [suffix]
	var inner = Marshalls.base64_to_raw(suffix).get_string_from_ascii()
	if RegEx.create_from_string("^[A-Za-z0-9+/]{16,}={0,2}\\z").search(inner): names.append(inner)
	return names

static func valid_endpoint(value):
	var found = RegEx.create_from_string("^http://127\\.0\\.0\\.1:([0-9]{1,5})\\z").search(str(value))
	return found!=null and int(found.get_string(1))>0 and int(found.get_string(1))<65536

static func fetch(settings,path,payload=""):
	var options = {"redirects":false,"limit":524288,"loopback":true}
	if payload!="": options.content_type = "application/json"
	return Web.Fetch.new(settings.url+path,payload,options)

class Send extends "res://channel_job.gd":
	var receipts

	func _init(settings,text,history):
		entry = settings
		receipts = history
		var data = {"message":text,"number":entry.bot_token,"recipients":[entry.channel_id]}
		request = Signal_.fetch(entry,"/v2/send",JSON.stringify(data))

	func answered(response):
		if request.status in [400,401,403,404,429]:
			result = "Signal rejected the message (HTTP %d)." % request.status
		elif not request.ok or not response is Dictionary or not response.has("timestamp"):
			unconfirmed("Signal")
		else:
			ok = true
			receipts.append({"target":"Signal · %s · message %s" % [entry.name,str(response.timestamp).left(24)]})
			result = "Signal confirmed delivery to "+entry.name+"."

## Receiving empties the account's queue, so only the watcher calls this. Messages from other chats and groups,
## the account's own messages, receipts and typing notices are dropped.
class Inbox extends "res://channel_job.gd":
	func _init(settings):
		entry = settings
		request = Signal_.fetch(entry,"/v1/receive/%s?timeout=1" % entry.bot_token.uri_encode())

	func answered(response):
		if not request.ok or not response is Array:
			result = "Signal did not return messages." if request.status==0 else "Signal rejected the receive (HTTP %d)." % request.status
			if request.status==400: result += " Run signal-cli-rest-api in normal or native mode, not json-rpc."
			return
		var group = Signal_.group_names(entry.channel_id) if Signal_.is_group(entry.channel_id) else []
		for row in response:
			var envelope = row.get("envelope") if row is Dictionary else null
			if not envelope is Dictionary: continue
			var data = envelope.get("dataMessage")
			# A bare file arrives with no text at all.
			if entry.get("save_media",false) and data is Dictionary and data.get("message")==null and data.get("attachments") is Array and not data.attachments.is_empty(): data.message = ""
			if not data is Dictionary or not data.get("message") is String: continue
			var info = data.get("groupInfo")
			if group.is_empty():
				if info!=null: continue
			elif not info is Dictionary or not info.get("groupId") is String or info.groupId not in group: continue
			var sources = [envelope.get("sourceNumber"),envelope.get("source"),envelope.get("sourceUuid")].filter(func(value): return value is String and value!="")
			if sources.is_empty() or group.is_empty() and entry.channel_id not in sources: continue
			var at = int(data.get("timestamp",envelope.get("timestamp",0)))
			var title = envelope.get("sourceName")
			# Two group members can send in the same millisecond. Residents see this ID, so it never holds a number.
			var id = str(at) if group.is_empty() else "%d-%s" % [at,str(sources[0]).sha256_text().left(12)]
			messages.push_front({"id":id,"mark":str(at),"at":at,"sender":clean(sources[0],entry.bot_token,80),
				"timestamp":Time.get_datetime_string_from_unix_time(int(at/1000.0))+"Z",
				"author":clean(title if title is String and title!="" else "Signal contact",entry.bot_token,80),
				"text":clean(data.message,entry.bot_token,1200)})
			if entry.get("save_media",false): messages[0].files = ChannelMedia.refs("signal",data,entry.bot_token)
		share("Signal")
