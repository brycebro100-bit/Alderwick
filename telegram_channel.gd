extends RefCounted
## Telegram Bot API for one saved chat. The bot token is part of every address, so no address is ever reported.

const Web = preload("res://native_web.gd")
const Job = preload("res://channel_job.gd")
const Telegram = preload("res://telegram_channel.gd")
const ChannelMedia = preload("res://channel_media.gd")
const PAGE = 100

static func valid_chat_id(value):
	return value is String and RegEx.create_from_string("^-?[0-9]{1,15}\\z").search(value)!=null

static func valid_token(value):
	return value is String and RegEx.create_from_string("^[0-9]{5,20}:[A-Za-z0-9_-]{30,80}\\z").search(value)!=null

static func same_chat(chat,chat_id):
	return chat is Dictionary and chat.get("id") is float and "%.0f" % chat.id==chat_id

static func fetch(settings,method,payload=""):
	var origin = Job.origin("https://api.telegram.org","ALDERWICK_TELEGRAM_TEST_ORIGIN")
	var options = {"redirects":false,"limit":524288}
	if payload!="": options.content_type = "application/json"
	return Web.Fetch.new(origin+"/bot"+settings.bot_token+"/"+method,payload,options)

class Send extends "res://channel_job.gd":
	var receipts

	func _init(settings,text,history):
		entry = settings
		receipts = history
		var data = {"chat_id":entry.channel_id,"text":text,"link_preview_options":{"is_disabled":true}}
		request = Telegram.fetch(entry,"sendMessage",JSON.stringify(data))

	func answered(response):
		if request.status in [400,401,403,404,429]:
			result = "Telegram rejected the message (HTTP %d)." % request.status
			return
		var sent = response.get("result") if request.ok and response is Dictionary and response.get("ok")==true else null
		if not sent is Dictionary or not Telegram.same_chat(sent.get("chat"),entry.channel_id) or not sent.get("message_id") is float:
			unconfirmed("Telegram")
			return
		ok = true
		receipts.append({"target":"Telegram · %s · message %.0f" % [entry.name,sent.message_id]})
		result = "Telegram confirmed delivery to "+entry.name+"."

## Asking from an offset tells Telegram to drop older updates, so the caller passes only a saved checkpoint.
## shortcut: updates for other chats are consumed and dropped, so one bot watches one chat; share a reader
## across chats if one bot ever needs to watch several.
class Inbox extends "res://channel_job.gd":
	func _init(settings,since=""):
		entry = settings
		var method = "getUpdates?timeout=0&limit=%d&allowed_updates=%s" % [Telegram.PAGE,'["message","channel_post"]'.uri_encode()]
		if since!="": method += "&offset=%d" % (since.to_int()+1)
		request = Telegram.fetch(entry,method)

	func answered(response):
		if not request.ok or not response is Dictionary or response.get("ok")!=true or not response.get("result") is Array:
			result = "Telegram did not return updates." if request.status==0 else "Telegram rejected the update read (HTTP %d)." % request.status
			return
		for update in response.result:
			if not update is Dictionary or not update.get("update_id") is float: continue
			mark = "%.0f" % update.update_id
			var row = update.get("message",update.get("channel_post"))
			if not row is Dictionary or not Telegram.same_chat(row.get("chat"),entry.channel_id): continue
			var from = row.get("from",row.chat)
			if not from is Dictionary: from = {}
			var seconds = int(row.get("date",0))
			messages.push_front({"id":"%.0f" % row.get("message_id",0),"mark":mark,"at":seconds*1000,
				"sender":"%.0f" % from.id if from.get("id") is float and from.get("is_bot",false)!=true else "",
				"timestamp":Time.get_datetime_string_from_unix_time(seconds)+"Z",
				"author":clean(from.get("username",from.get("first_name",from.get("title",""))),entry.bot_token,80),
				"text":clean(row.get("text",""),entry.bot_token,1200)})
			if entry.get("save_media",false):
				messages[0].files = ChannelMedia.refs("telegram",row,entry.bot_token)
				if messages[0].text=="": messages[0].text = clean(row.get("caption",""),entry.bot_token,1200)
		share("Telegram")
