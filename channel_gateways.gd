extends RefCounted
## Gateway packets wake the ordinary authenticated inbox read for matching watches.
const Web = preload("res://native_web.gd")
var sessions = {}
var refresh_at = 0

func step(items,inbox):
	var now = Time.get_ticks_msec()
	if now>=refresh_at:
		refresh_at = now+1000
		var desired = {}
		for id in items:
			var entry = items[id]
			if not entry.get("live",false) or not inbox.watched(entry): continue
			var slack = entry.kind=="slack"
			if not slack and entry.kind!="discord-inbox": continue
			var token = entry.get("app_token","") if slack else entry.bot_token
			if token=="": continue
			if not desired.has(token): desired[token] = {}
			desired[token][id] = entry.channel_id
			if not sessions.has(token): sessions[token] = Session.new(slack,token)
		for token in sessions.keys():
			if desired.has(token): sessions[token].channels = desired[token]
			else:
				sessions[token].shutdown()
				sessions.erase(token)
	for session in sessions.values():
		for id in session.step(now):
			var entry = items.get(id,{})
			if inbox.readable and inbox.watched(entry) and entry.get("live",false) and entry.channel_id==session.channels[id] and entry.get("app_token",entry.bot_token)==session.token and not inbox.queue.has(id):
				inbox.queue.append(id)

class Session:
	var slack
	var token
	var channels = {}
	var socket
	var opening
	var retry_at = 0
	var deadline = 0
	var interval = 0
	var beat_at = 0
	var awaiting_ack = false
	var sequence = null

	func _init(is_slack,credential):
		slack = is_slack
		token = credential

	func shutdown():
		if socket: socket.close()
		socket = null
		opening = null
		interval = 0
		awaiting_ack = false
		sequence = null

	func connect_socket(url,now):
		socket = WebSocketPeer.new()
		socket.inbound_buffer_size = 262144
		deadline = now+15000
		if socket.connect_to_url(url)!=OK: shutdown()

	func step(now):
		var dirty = []
		if not socket and not opening:
			if now<retry_at: return dirty
			retry_at = now+60000
			if slack:
				opening = Web.Fetch.new("https://slack.com/api/apps.connections.open","",{"method":HTTPClient.METHOD_POST,"headers":["Authorization: Bearer "+token],"redirects":false,"limit":8192})
			else: connect_socket("wss://gateway.discord.gg/?v=10&encoding=json",now)
		if opening:
			opening.step()
			if not opening.done: return dirty
			var data = JSON.parse_string(opening.body.get_string_from_utf8()) if opening.ok else null
			opening = null
			if data is Dictionary and data.get("ok")==true and str(data.get("url","")).begins_with("wss://"):
				connect_socket(data.url,now)
		if not socket: return dirty
		socket.poll()
		if socket.get_ready_state()!=WebSocketPeer.STATE_OPEN:
			if socket.get_ready_state()==WebSocketPeer.STATE_CLOSED or now>=deadline: shutdown()
			return dirty
		for i in mini(socket.get_available_packet_count(),32):
			var packet = JSON.parse_string(socket.get_packet().get_string_from_utf8())
			if not packet is Dictionary: continue
			var channel = handle(packet,now)
			if not socket: break
			for id in channels:
				if channels[id]==channel and not dirty.has(id): dirty.append(id)
		if socket and not slack and interval>0 and now>=beat_at:
			if awaiting_ack: shutdown()
			else: heartbeat(now)
		return dirty

	func heartbeat(now):
		socket.send_text(JSON.stringify({"op":1,"d":sequence}))
		awaiting_ack = true
		beat_at = now+interval

	func handle(packet,now):
		if slack:
			if packet.has("envelope_id"): socket.send_text(JSON.stringify({"envelope_id":packet.envelope_id}))
			if packet.get("type")=="disconnect": shutdown()
			if packet.get("type")=="events_api":
				var event = packet.get("payload",{}).get("event",{})
				if event.get("type")=="message": return event.get("channel","")
		else:
			if packet.get("s")!=null: sequence = packet.s
			match int(packet.get("op",-1)):
				10:
					interval = int(packet.get("d",{}).get("heartbeat_interval",0))
					if interval<=0:
						shutdown()
						return ""
					beat_at = now+randi_range(0,interval)
					socket.send_text(JSON.stringify({"op":2,"d":{"token":token,"intents":4608,"properties":{"os":OS.get_name(),"browser":"Alderwick","device":"Alderwick"}}}))
				1: heartbeat(now)
				11: awaiting_ack = false
				7,9: shutdown()
				0:
					if packet.get("t")=="MESSAGE_CREATE": return packet.get("d",{}).get("channel_id","")
		return ""
