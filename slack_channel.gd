extends RefCounted
## Fixed Slack Web API methods for one saved channel.

const Web = preload("res://native_web.gd")
const Job = preload("res://channel_job.gd")
const Slack = preload("res://slack_channel.gd")
const ChannelMedia = preload("res://channel_media.gd")

static func valid_channel_id(value):
	return value is String and RegEx.create_from_string("^[CGD][A-Z0-9]{8,23}\\z").search(value)!=null

static func valid_token(value):
	return value is String and RegEx.create_from_string("^xoxb-[A-Za-z0-9-]{12,240}\\z").search(value)!=null

static func safe_message(text):
	return text!="" and not text.contains("<@") and not text.contains("<!")

static func timestamp_valid(value):
	return value is String and RegEx.create_from_string("^[0-9]{1,20}\\.[0-9]{1,9}\\z").search(value)!=null

static func fetch(settings,path,payload=""):
	var origin = Job.origin("https://slack.com","ALDERWICK_SLACK_TEST_ORIGIN")
	var options = {"headers":["Authorization: Bearer "+settings.bot_token],"redirects":false,"limit":131072}
	if payload!="": options.content_type = "application/json; charset=utf-8"
	return Web.Fetch.new(origin+"/api/"+path,payload,options)

static func rejection(response):
	var code = str(response.get("error",""))
	if code in ["invalid_auth","token_revoked","missing_scope","channel_not_found","not_in_channel","is_archived","ratelimited"]:
		return "Slack rejected this request ("+code+")."
	return "Slack rejected this request."

class Send extends "res://channel_job.gd":
	var receipts

	func _init(settings,text,history):
		entry = settings
		receipts = history
		var data = {"channel":entry.channel_id,"text":text,"mrkdwn":false,"link_names":false,
			"parse":"none","unfurl_links":false,"unfurl_media":false}
		request = Slack.fetch(entry,"chat.postMessage",JSON.stringify(data))

	func answered(response):
		if not request.ok or not response is Dictionary:
			unconfirmed("Slack")
		elif response.get("ok")!=true:
			result = Slack.rejection(response)
		elif response.get("channel")!=entry.channel_id or not Slack.timestamp_valid(response.get("ts")):
			unconfirmed("Slack")
		else:
			ok = true
			receipts.append({"target":"Slack · %s · message %s" % [entry.name,response.ts]})
			result = "Slack confirmed delivery to "+entry.name+"."

class Inbox extends "res://channel_job.gd":
	var count

	func _init(settings,limit,before=""):
		entry = settings
		count = limit
		var path = "conversations.history?channel=%s&limit=%d" % [entry.channel_id,count]
		if before!="": path += "&latest="+before
		request = Slack.fetch(entry,path)

	func answered(response):
		if not request.ok or not response is Dictionary:
			result = "Slack did not return channel messages."
			return
		if response.get("ok")!=true:
			result = Slack.rejection(response)
			return
		var rows = response.get("messages")
		if not rows is Array:
			result = "Slack returned an invalid message list."
			return
		for row in rows.slice(0,count):
			if not row is Dictionary or row.get("channel",entry.channel_id)!=entry.channel_id:
				result = "Slack returned messages outside the approved channel. No messages were shared."
				messages = []
				return
			var ts = row.get("ts")
			if not Slack.timestamp_valid(ts): continue
			messages.append({"id":ts,"mark":ts,"at":int(ts.to_float()*1000.0),"timestamp":ts,"sender":clean(row.get("user",""),entry.bot_token,80),
				"author":clean(row.get("user",row.get("username","")),entry.bot_token,80),
				"text":clean(row.get("text",""),entry.bot_token,1200)})
			if entry.get("save_media",false): messages[-1].files = ChannelMedia.refs("slack",row,entry.bot_token)
		if rows.size()>=count and not messages.is_empty(): next = messages[-1].id
		share("Slack")
