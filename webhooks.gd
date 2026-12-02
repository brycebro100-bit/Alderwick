extends RefCounted
## Listens on this computer only, while the game is open and the player has switched it on. A request that carries a
## scheduled workflow's secret queues that workflow with the request body as quoted input. Nothing else happens, and
## nothing about Alderwick is sent back.

const PORT = 8791
const BODY_LIMIT = 8192
const PER_MINUTE = 30
const CLIENTS = 8
const PATIENCE_MS = 5000

var replay = preload("res://request_replay.gd").new()
var server = TCPServer.new()
var clients = []
var times = []
var port = PORT
var tried = false   # the saved switch is applied once at start, then retried with the inbox checks

func running():
	return server.is_listening()

func start():
	if running(): return true
	return server.listen(port,"127.0.0.1")==OK

func stop():
	for client in clients: client.peer.disconnect_from_host()
	clients = []
	server.stop()

static func same(first,second):
	if first.length()!=second.length(): return false
	var difference = 0
	for i in first.length(): difference |= first.unicode_at(i)^second.unicode_at(i)
	return difference==0

func step(schedules):
	if not running(): return
	while server.is_connection_available():
		var peer = server.take_connection()
		if clients.size()>=CLIENTS: peer.disconnect_from_host()
		else: clients.append({"peer":peer,"bytes":PackedByteArray(),"since":Time.get_ticks_msec(),"closing":0})
	for client in clients.duplicate():
		var peer: StreamPeerTCP = client.peer
		peer.poll()
		var now = Time.get_ticks_msec()
		if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED or now-client.since>PATIENCE_MS or client.closing>0 and now-client.closing>200:
			peer.disconnect_from_host()
			clients.erase(client)
			continue
		var count = peer.get_available_bytes()
		if client.closing>0 or count<=0: continue
		var chunk = peer.get_data(mini(count,BODY_LIMIT+4096))
		if chunk[0]!=OK: continue
		client.bytes.append_array(chunk[1])
		var answer = judge(client.bytes,schedules)
		if answer=="": continue
		peer.put_data(("HTTP/1.1 %s\r\nContent-Length: 0\r\nConnection: close\r\n\r\n" % answer).to_ascii_buffer())
		client.closing = now

## The status line for a request, or "" while more of it is still to come.
func judge(bytes,schedules):
	if bytes.size()>BODY_LIMIT+4096: return "413 Payload Too Large"
	var end = -1
	for i in range(0,bytes.size()-3):
		if bytes[i]==13 and bytes[i+1]==10 and bytes[i+2]==13 and bytes[i+3]==10:
			end = i
			break
	if end<0: return ""
	var head = bytes.slice(0,end)
	for byte in head:
		if byte>126 or byte<32 and byte not in [9,10,13]: return "400 Bad Request"
	var lines = head.get_string_from_ascii().split("\r\n")
	var headers = {}
	for i in range(1,lines.size()):
		var name = lines[i].get_slice(":",0).to_lower()
		if headers.has(name): return "400 Bad Request"
		headers[name] = lines[i].substr(name.length()+1).strip_edges()
	var length = str(headers.get("content-length","0"))
	if not length.is_valid_int() or int(length)<0 or int(length)>BODY_LIMIT or headers.has("transfer-encoding"): return "413 Payload Too Large"
	if bytes.size()-end-4<int(length): return ""
	var now = int(Time.get_unix_time_from_system())
	times = times.filter(func(at): return now-at<60)
	if times.size()>=PER_MINUTE: return "429 Too Many Requests"
	times.append(now)
	# A web page cannot pass these: it cannot set the host, and a custom header needs a permission never given here.
	if headers.get("host","") not in ["127.0.0.1:%d" % port,"localhost:%d" % port]: return "403 Forbidden"
	var found = RegEx.create_from_string("^POST /hook/([a-z0-9-]{1,40}) HTTP/1\\.[01]\\z").search(lines[0])
	var given = str(headers.get("x-alderwick-secret",""))
	var matched = {}
	var digest = given.sha256_text()
	for item in schedules.items:
		if item.get("kind")=="hook" and found and item.hook==found.get_string(1) and same(digest,str(item.secret_hash)): matched = item
	if matched.is_empty(): return "401 Unauthorized"
	var body = bytes.slice(end+4,end+4+int(length))
	if body.has(0): return "400 Bad Request"
	return replay.execute(headers,[matched.name,matched.hook,digest],body,func():
		if matched.paused: return ["409 Conflict"]
		return ["202 Accepted" if schedules.queue(matched.name,"Webhook %s received:\n%s" % [matched.hook,body.get_string_from_utf8()],0) else "429 Too Many Requests"])[0]
