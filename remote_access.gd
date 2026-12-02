extends Node
## Remote access: a small HTTPS page for seeing residents, sending tasks and answering approval cards. Off at every
## start of the game; nothing about it is saved. Each switch-on makes a new certificate and a new token.

const PORT = 8792
const CLIENTS = 8
const PER_MINUTE = 120       # connections, one request each
const PATIENCE_MS = 5000
const BODY_LIMIT = 16384
const REQUEST_LIMIT = 24576
const TASK_LIMIT = 4000
const MAX_FAILURES = 5
const ACTIVE_MS = 15000

var controller
var replay = preload("res://request_replay.gd").new()
var server = TCPServer.new()
var clients = []
var times = []
var port = PORT
var network = false          # false: this computer only. The player must choose the network separately.
var anywhere = false         # listen only on this PC's Tailscale address, so only the player's own signed-in devices can reach it
var address = "127.0.0.1"
var token = ""
var fingerprint = ""
var tls: TLSOptions
var certificate: X509Certificate
var failures = 0
var seen = -ACTIVE_MS        # when the last request with the right token arrived
var indicator: Label

func _ready():
	var layer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	indicator = Label.new()
	indicator.position = Vector2(12,4)
	indicator.add_theme_color_override("font_outline_color",Color.BLACK)
	indicator.add_theme_constant_override("outline_size",6)
	layer.add_child(indicator)

func running():
	return server.is_listening() and token!=""

func client_active():
	return running() and Time.get_ticks_msec()-seen<ACTIVE_MS

func status_line():
	if not running(): return ""
	var where = "over Tailscale" if anywhere else ("on your network" if address!="127.0.0.1" else "on this computer")
	if failures>=MAX_FAILURES: return "Remote access is locked after wrong tokens. Switch it off and on."
	return ("● REMOTE CLIENT ACTIVE · " if client_active() else "Remote access on · ")+where

## What the player needs to connect. Only ever shown on the game's own screen.
func details():
	if not running(): return []
	return ["Address: https://%s:%d/" % [address,port],"Token: "+token,"Certificate SHA-256: "+fingerprint]

## This PC's Tailscale address (100.64.0.0 to 100.127.255.255), or "" when Tailscale is not running.
static func tailscale_address(addresses):
	var regex = RegEx.create_from_string("^100\\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\\.[0-9]+\\.[0-9]+\\z")
	for found in addresses:
		if regex.search(found): return found
	return ""

## The link a phone opens: the token rides after the # so it is never sent to the game as part of a request.
func phone_link():
	if not running() or address=="127.0.0.1": return ""
	return "https://%s:%d/#%s" % [address,port,token]

## The first private IPv4 address, home ranges first. "" when there is none.
static func lan_address(addresses):
	for pattern in ["^192\\.168\\.","^10\\.","^172\\.(1[6-9]|2[0-9]|3[01])\\."]:
		var regex = RegEx.create_from_string(pattern+"[0-9.]+\\z")
		for found in addresses:
			if regex.search(found): return found
	return ""

func toggle():
	if running():
		stop()
		return "Remote access is off."
	var error = start()
	if error!="": return error
	return "Remote access is on. "+("Windows Firewall may ask whether to allow it. " if network else "")+"A new token was made."

func toggle_anywhere():
	if running(): return "Switch remote access off before changing where it listens."
	anywhere = not anywhere
	if anywhere: network = false
	return "Remote access will listen only on Tailscale, so only your own signed-in devices can reach it, from anywhere. Install Tailscale on the phone too." if anywhere else "Remote access will not use Tailscale."

func toggle_network():
	if running(): return "Switch remote access off before changing where it listens."
	network = not network
	if network: anywhere = false
	return "Remote access will be reachable from your local network." if network else "Remote access will be reachable from this computer only."

func start():
	if running(): return ""
	address = tailscale_address(IP.get_local_addresses()) if anywhere else (lan_address(IP.get_local_addresses()) if network else "127.0.0.1")
	if address=="": return "Tailscale is not running on this PC (no 100.x address was found). Start Tailscale and sign in." if anywhere else "No local network address was found."
	var crypto = Crypto.new()
	var key = crypto.generate_rsa(2048)
	var now = Time.get_unix_time_from_system()
	certificate = crypto.generate_self_signed_certificate(key,"CN=Alderwick,O=Alderwick",stamp(now-86400),stamp(now+365*86400))
	if key==null or certificate==null: return "Could not make a certificate for remote access."
	var der = Marshalls.base64_to_raw(certificate.save_to_string().get_slice("-----BEGIN CERTIFICATE-----",1).get_slice("-----END",0).replace("\n","").replace("\r",""))
	var hasher = HashingContext.new()
	hasher.start(HashingContext.HASH_SHA256)
	hasher.update(der)
	var hex = hasher.finish().hex_encode().to_upper()
	var pairs = PackedStringArray()
	for i in range(0,hex.length(),2): pairs.append(hex.substr(i,2))
	fingerprint = ":".join(pairs)
	tls = TLSOptions.server(key,certificate)
	if server.listen(port,address)!=OK: return "Port %d is in use, so remote access stayed off." % port
	token = crypto.generate_random_bytes(24).hex_encode()
	failures = 0
	times = []
	seen = -ACTIVE_MS
	return ""

static func stamp(unix):
	var d = Time.get_datetime_dict_from_unix_time(int(unix))
	return "%04d%02d%02d%02d%02d%02d" % [d.year,d.month,d.day,d.hour,d.minute,d.second]

func stop():
	token = ""
	fingerprint = ""
	for client in clients: client.tcp.disconnect_from_host()
	clients = []
	server.stop()

func _exit_tree():
	stop()

func _process(_dt):
	step()
	if indicator:
		indicator.text = status_line()
		indicator.modulate = Color("ff8a7a") if client_active() else Color("ffc65e")

func step():
	if not running(): return
	while server.is_connection_available():
		var tcp = server.take_connection()
		var now = Time.get_ticks_msec()
		times = times.filter(func(at): return now-at<60000)
		var peer = StreamPeerTLS.new()
		if clients.size()>=CLIENTS or times.size()>=PER_MINUTE or peer.accept_stream(tcp,tls)!=OK:
			tcp.disconnect_from_host()
			continue
		times.append(now)
		clients.append({"tcp":tcp,"peer":peer,"bytes":PackedByteArray(),"out":PackedByteArray(),"since":now,"sent":0})
	for client in clients.duplicate():
		if not running(): return
		var peer: StreamPeerTLS = client.peer
		peer.poll()
		var now = Time.get_ticks_msec()
		var state = peer.get_status()
		if state not in [StreamPeerTLS.STATUS_HANDSHAKING,StreamPeerTLS.STATUS_CONNECTED] or now-client.since>PATIENCE_MS or client.sent>0 and now-client.sent>300:
			peer.disconnect_from_stream()
			client.tcp.disconnect_from_host()
			clients.erase(client)
			continue
		if state!=StreamPeerTLS.STATUS_CONNECTED or client.sent>0: continue
		# Partial writes only, so a slow reader can never stall the game.
		if not client.out.is_empty():
			var wrote = peer.put_partial_data(client.out)
			if wrote[0]!=OK: client.sent = now
			else:
				client.out = client.out.slice(wrote[1])
				if client.out.is_empty(): client.sent = now
			continue
		var count = peer.get_available_bytes()
		if count<=0: continue
		var chunk = peer.get_partial_data(mini(count,REQUEST_LIMIT+1))
		if chunk[0]!=OK: continue
		client.bytes.append_array(chunk[1])
		var answer = judge(client.bytes)
		if not answer.is_empty(): client.out = response(answer[0],answer[1],answer[2] if answer.size()>2 else "application/json")

static func response(status,body,type):
	var data = body.to_utf8_buffer()
	return ("HTTP/1.1 %s\r\nContent-Type: %s; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nX-Frame-Options: DENY\r\nReferrer-Policy: no-referrer\r\nContent-Security-Policy: default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'\r\n\r\n" % [status,type,data.size()]).to_ascii_buffer()+data

static func fail(status,message):
	return [status,JSON.stringify({"error":message})]

## [status, body, type] for a request, or [] while more of it is still to come.
func judge(bytes):
	if not running(): return fail("403 Forbidden","Remote access is off.")
	if bytes.size()>REQUEST_LIMIT: return fail("413 Payload Too Large","Too large.")
	var end = -1
	for i in range(0,bytes.size()-3):
		if bytes[i]==13 and bytes[i+1]==10 and bytes[i+2]==13 and bytes[i+3]==10:
			end = i
			break
	if end<0: return []
	var head = bytes.slice(0,end)
	for byte in head:
		if byte>126 or byte<32 and byte not in [9,10,13]: return fail("400 Bad Request","Bad request.")
	var lines = head.get_string_from_ascii().split("\r\n")
	var headers = {}
	for i in range(1,lines.size()):
		var name = lines[i].get_slice(":",0).to_lower()
		if headers.has(name): return fail("400 Bad Request","Bad request.")
		headers[name] = lines[i].substr(name.length()+1).strip_edges()
	var length = str(headers.get("content-length","0"))
	if not length.is_valid_int() or int(length)<0 or int(length)>BODY_LIMIT or headers.has("transfer-encoding"): return fail("413 Payload Too Large","Too large.")
	if bytes.size()-end-4<int(length): return []
	# A page elsewhere that points its own name at this address still sends its own name here.
	var hosts = ["127.0.0.1:%d" % port,"localhost:%d" % port] if address=="127.0.0.1" else ["%s:%d" % [address,port]]
	if headers.get("host","") not in hosts: return fail("403 Forbidden","Wrong host.")
	# Exact request lines only: nothing, and so no token, can ride in the address.
	var found = RegEx.create_from_string("^(GET /|GET /state|POST /task|POST /answer|POST /cancel) HTTP/1\\.[01]\\z").search(lines[0])
	if found==null: return fail("404 Not Found","Not found.")
	var route = found.get_string(1)
	if route=="GET /": return ["200 OK",PAGE,"text/html"]
	if failures>=MAX_FAILURES: return fail("423 Locked","Locked after wrong tokens. Switch remote access off and on in the game.")
	var given = str(headers.get("x-alderwick-token",""))
	if given=="": return fail("401 Unauthorized","A token is needed.")
	if not Crypto.new().constant_time_compare(token.sha256_buffer(),given.sha256_buffer()):
		failures += 1
		if failures==MAX_FAILURES: controller.w.log_event("Remote access locked after %d wrong tokens." % MAX_FAILURES)
		return fail("401 Unauthorized","Wrong token.")
	if not client_active(): controller.w.log_event("A remote client is using remote access.")
	seen = Time.get_ticks_msec()
	if route=="GET /state": return ["200 OK",JSON.stringify(snapshot())]
	var parser = JSON.new()
	if headers.get("content-type","")!="application/json" or parser.parse(bytes.slice(end+4,end+4+int(length)).get_string_from_utf8())!=OK or not parser.data is Dictionary:
		return fail("400 Bad Request","Bad request.")
	return replay.execute(headers,[token.sha256_text(),route],bytes.slice(end+4,end+4+int(length)),mutate.bind(route,parser.data))

func mutate(route,data):
	var id = data.get("resident")
	if not id is float or id!=floorf(id) or id< -1 or id>=controller.w.agents.size(): return fail("400 Bad Request","No such resident.")
	id = int(id)
	if route=="POST /task": return send_task(id,data.get("task"))
	if route=="POST /cancel": return cancel(id,data.get("run"))
	return answer(id,data.get("card"),data.get("decision"))

func hidden():
	return controller.NativeTools.new(controller.w,-1).saved_keys()+[controller.token,token]

static func redact(text,secrets):
	for secret in secrets:
		if secret.length()>=6: text = text.replace(secret,"[redacted]")
	return text

## The words of an approval card as the game draws it: town.gd screen_overlay, orch_overlay and draw_journal_approval.
## Change them together.
## An approval card's words, used by the game's card and by the remote page, so the two cannot differ.
static func card_text(consent):
	var detail = consent.get("child_permission",consent)
	var sharing = detail.has("journal_count")
	var title = "Share the town journal?" if sharing else ("Post to the town journal?" if detail.has("journal") else "Approval needed")
	if consent.tool=="brief.ask": title = "A question for you"
	if detail.has("native_delegate"): title = "Delegate to "+detail.native_delegate.resident+"?"
	if consent.has("delegated_request"):
		title = consent.delegate_author+" · "+title if detail.has("journal") or sharing else consent.delegate_author+" requests approval"
	if detail.has("outbound") or detail.has("inbound"): title = detail.label
	var body = ("Send up to %d recent entries to the configured model." % detail.journal_count) if sharing else detail.get("journal",detail.label)
	if detail.has("native_delegate"): body = detail.native_delegate.task
	if detail.has("outbound"): body = detail.outbound
	if detail.has("inbound"): body = "Share up to %d recent messages with the configured model." % detail.inbound
	body = str(body)
	if body.count("\n")>=6: body = body.replace("\n"," ⏎ ")
	return {"title":str(title),"body":body}

## The card waiting for this resident, with an ID that belongs to this one card only.
func waiting_card(id,secrets):
	var stream = controller.stream_for(id)
	if stream==null or stream.rec.consent==null: return {}
	var consent = stream.rec.consent
	if not consent.has("remote_id"): consent.remote_id = Crypto.new().generate_random_bytes(12).hex_encode()
	var text = card_text(consent)
	var card = {"id":consent.remote_id,"title":redact(text.title,secrets),"body":redact(text.body,secrets),"note":""}
	if consent.tool=="brief.ask": card.note = "This is a question. Answer it in the game, or deny it here."
	elif card.title!=text.title or card.body!=text.body: card.note = "Part of this card is a saved key, hidden here. Approve it in the game, or deny it here."
	return card

## Built field by field: records hold much more than a remote screen should see.
func snapshot():
	var secrets = hidden()
	var rows = []
	for id in range(-1,controller.w.agents.size()):
		var rec = controller.runs.get(id)
		var row = {"id":id,"name":controller.name_of(id),"status":"idle" if rec==null else rec.status,
			"task":"" if rec==null else redact(rec.prompt,secrets).left(TASK_LIMIT),"run":"" if rec==null else rec.runId}
		var card = waiting_card(id,secrets)
		if not card.is_empty(): row.card = card
		rows.append(row)
	return {"residents":rows}

func send_task(id,task):
	if not task is String or task.strip_edges()=="" or task.length()>TASK_LIMIT: return fail("400 Bad Request","Type a task of up to %d characters." % TASK_LIMIT)
	if id<0 and controller.workflow_active(): return fail("409 Conflict","A workflow is running.")
	var problem = controller.start_run(id,task.strip_edges())
	if problem!="": return fail("409 Conflict",redact(problem,hidden()))
	controller.w.log_event("The task for %s was sent remotely." % controller.name_of(id))
	return ["200 OK","{}"]

func cancel(id,run):
	var stream = controller.stream_for(id)
	if stream==null or not run is String or stream.rec.runId!=run: return fail("409 Conflict","That run is no longer active.")
	# The same as the C key: the Orchestrator console stops a whole workflow.
	if id<0 and controller.workflow_active(): controller.workflow.cancel(controller)
	else: controller.cancel_run(id)
	controller.w.log_event("Cancel for %s was sent remotely." % controller.name_of(id))
	return ["200 OK","{}"]

func answer(id,card_id,decision):
	if not decision in ["once","deny"] or not card_id is String: return fail("400 Bad Request","Bad request.")
	var card = waiting_card(id,hidden())
	if card.is_empty() or card.id!=card_id: return fail("409 Conflict","That card is no longer waiting.")
	var consent = controller.stream_for(id).rec.consent
	if consent.has("delegated_request"):
		var child = controller.runs.get(consent.child)
		if not is_same(child,consent.delegated_request) or not is_same(child.consent,consent.child_permission): return fail("409 Conflict","That card is no longer waiting.")
	if decision=="once" and card.note!="": return fail("403 Forbidden",card.note)
	controller.answer_consent(id,decision)
	controller.w.log_event("%s's request was %s remotely." % [controller.name_of(id),"approved" if decision=="once" else "denied"])
	return ["200 OK","{}"]

const PAGE = """<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Alderwick remote</title>
<style>
body{font:16px system-ui,sans-serif;margin:0 auto;max-width:640px;padding:16px;background:#0c1820;color:#eaf9ff}
input,select,textarea,button{font:inherit;padding:8px;margin:4px 4px 4px 0}
input,select,textarea{width:100%;box-sizing:border-box}
section{border:1px solid #3d6170;border-radius:8px;padding:8px 12px;margin:8px 0}
.card{border-color:#ffc65e}
pre,p{white-space:pre-wrap;overflow-wrap:anywhere;direction:ltr;unicode-bidi:bidi-override;font:inherit}
</style></head><body>
<h1>Alderwick remote</h1>
<form id="login"><label>Token shown in the game<input id="token" type="password" autocomplete="off" required></label><button>Connect</button></form>
<p id="note" role="status"></p>
<div id="app" hidden>
<h2>Waiting for approval</h2><div id="cards"></div>
<h2>Send a task</h2>
<form id="send"><label>Resident<select id="who"></select></label><label>Task<textarea id="task" rows="3" maxlength="4000" required></textarea></label><button>Send</button></form>
<h2>Residents</h2><div id="residents"></div>
</div>
<script>
const $ = id => document.getElementById(id);
let token = '', shown = '', timer = 0;
function make(tag, text, parent) { const e = document.createElement(tag); e.textContent = text; parent.appendChild(e); return e; }
async function call(path, data) {
  const headers = {'X-Alderwick-Token': token};
  if (data) headers['Content-Type'] = 'application/json';
  let reply;
  try { reply = await fetch(path, {method: data ? 'POST' : 'GET', headers, body: data ? JSON.stringify(data) : undefined}); }
  catch (e) { $('note').textContent = 'The game cannot be reached.'; $('app').hidden = true; shown = ''; return null; }
  const result = await reply.json();
  if (reply.status === 401 || reply.status === 423) { token = ''; clearInterval(timer); $('app').hidden = true; $('login').hidden = false; }
  if (!reply.ok) { $('note').textContent = result.error; return null; }
  return result;
}
async function act(path, data) { const ok = await call(path, data); if (ok) $('note').textContent = 'Sent.'; await refresh(); return ok; }
async function refresh() {
  if (!token) return;
  const state = await call('/state');
  if (!state) return;
  $('app').hidden = false; $('login').hidden = true;
  const next = JSON.stringify(state);
  if (next === shown) return;
  shown = next;
  if (!$('who').length) for (const r of state.residents) make('option', r.name, $('who')).value = r.id;
  $('cards').textContent = ''; $('residents').textContent = '';
  for (const r of state.residents) {
    const box = make('section', '', $('residents'));
    make('strong', r.name + ' - ' + r.status, box);
    if (r.task) make('p', r.task, box);
    if (r.status === 'running') make('button', 'Cancel run', box).onclick = () => { if (confirm('Cancel the run of ' + r.name + '?')) act('/cancel', {resident: r.id, run: r.run}); };
    if (!r.card) continue;
    const c = r.card, card = make('section', '', $('cards'));
    card.className = 'card';
    make('strong', r.name, card); make('p', c.title, card); make('pre', c.body, card);
    const answer = decision => act('/answer', {resident: r.id, card: c.id, decision});
    if (c.note) make('p', c.note, card);
    else make('button', 'Approve', card).onclick = () => { if (confirm('Allow once?' + String.fromCharCode(10, 10) + c.title + String.fromCharCode(10) + c.body)) answer('once'); };
    make('button', 'Deny', card).onclick = () => answer('deny');
  }
  if (!$('cards').firstChild) make('p', 'Nothing is waiting.', $('cards'));
}
$('login').onsubmit = e => { e.preventDefault(); token = $('token').value.trim(); $('token').value = ''; $('note').textContent = ''; shown = ''; clearInterval(timer); timer = setInterval(refresh, 3000); refresh(); };
// A phone link carries the token after the #; it is used once and removed from the address bar.
if (/^#[0-9a-f]{48}$/.test(location.hash)) { $('token').value = location.hash.slice(1); history.replaceState(null, '', location.pathname); $('login').dispatchEvent(new Event('submit', {cancelable: true})); }
$('send').onsubmit = async e => { e.preventDefault(); if (await act('/task', {resident: Number($('who').value), task: $('task').value})) $('task').value = ''; };
</script></body></html>
"""
