extends RefCounted
## Matrix client-server API for one saved room. End-to-end encrypted rooms are not supported.

const Web = preload("res://native_web.gd")
const Matrix = preload("res://matrix_channel.gd")
const ChannelMedia = preload("res://channel_media.gd")

static func valid_room_id(value):
	return value is String and RegEx.create_from_string("^![A-Za-z0-9._~=+/-]{4,200}(?::[A-Za-z0-9.-]+(?::[0-9]{1,5})?)?\\z").search(value)!=null

static func valid_token(value):
	return value is String and RegEx.create_from_string("^[A-Za-z0-9._~+/=-]{12,512}\\z").search(value)!=null

static func fetch(settings,path,payload="",method=-1):
	var options = {"headers":["Authorization: Bearer "+settings.bot_token],"redirects":false,"limit":524288}
	if payload!="": options.content_type = "application/json"
	if method>=0: options.method = method
	return Web.Fetch.new(settings.url.trim_suffix("/")+"/_matrix/client/v3/rooms/"+settings.channel_id.uri_encode()+"/"+path,payload,options)

class Send extends "res://channel_job.gd":
	var receipts

	func _init(settings,text,history):
		entry = settings
		receipts = history
		var transaction = "alderwick-"+Crypto.new().generate_random_bytes(12).hex_encode()
		var data = {"msgtype":"m.text","body":text,"m.mentions":{}}
		request = Matrix.fetch(entry,"send/m.room.message/"+transaction,JSON.stringify(data),HTTPClient.METHOD_PUT)

	func answered(response):
		if request.status in [400,401,403,404,429]:
			result = "Matrix rejected the message (HTTP %d)." % request.status
		elif not request.ok or not response is Dictionary or not response.get("event_id") is String:
			unconfirmed("Matrix")
		else:
			ok = true
			receipts.append({"target":"Matrix · %s · message %s" % [entry.name,response.event_id.left(120)]})
			result = "Matrix confirmed delivery to "+entry.name+"."

class Inbox extends "res://channel_job.gd":
	var count

	func _init(settings,limit,before=""):
		entry = settings
		count = limit
		var path = "messages?dir=b&limit=%d&filter=%s" % [count,'{"types":["m.room.message"]}'.uri_encode()]
		if before!="": path += "&from="+before.uri_encode()
		request = Matrix.fetch(entry,path)

	func answered(response):
		if not request.ok or not response is Dictionary or not response.get("chunk") is Array:
			result = "Matrix did not return room messages." if request.status==0 else "Matrix rejected the room read (HTTP %d)." % request.status
			return
		for row in response.chunk.slice(0,count):
			if not row is Dictionary or row.get("room_id",entry.channel_id)!=entry.channel_id:
				result = "Matrix returned messages outside the approved room. No messages were shared."
				messages = []
				return
			var content = row.get("content")
			if row.get("type")!="m.room.message" or not content is Dictionary: continue
			var at = int(row.get("origin_server_ts",0))
			messages.append({"id":str(row.get("event_id","")).left(120),"mark":str(at),"at":at,"sender":clean(row.get("sender",""),entry.bot_token,200),
				"timestamp":Time.get_datetime_string_from_unix_time(int(at/1000.0))+"Z",
				"author":clean(row.get("sender",""),entry.bot_token,80),
				"text":clean(content.get("body",""),entry.bot_token,1200)})
			if entry.get("save_media",false): messages[-1].files = ChannelMedia.refs("matrix",content,entry.bot_token)
		if response.chunk.size()>=count: next = str(response.get("end",""))
		share("Matrix")
