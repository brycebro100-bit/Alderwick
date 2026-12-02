extends RefCounted
## Asks a provider which models an account can use, and doubles as a connection test: a list means the address answered
## and the key was accepted. One request, GET only, to the address the player chose for that provider. The key goes in a
## header, never in the address. Call step() each frame until done; then models holds the ids and message says what happened.

const Provider = preload("res://native_provider.gd")
const TIMEOUT_MS = 10000
const MAX_BYTES = 2000000

var done = false
var models = []
var message = ""
var client = HTTPClient.new()
var started = 0
var sent = false
var body = PackedByteArray()
var status = 0
var wire = "chat"
var tls = true
var request = {}

## The request for a provider: {host, port, tls, path, headers, wire} or {error}.
static func plan(cfg):
	var profile = Provider.PROFILES.get(cfg.get("provider","custom"),Provider.PROFILES["custom"])
	var base = str(cfg.get("base_url","")).strip_edges()
	if base=="": base = profile.base
	if base=="": return {"error":"Enter the server address first."}
	var parsed = RegEx.create_from_string("^(https?)://([^/:?#]+)(?::(\\d+))?(/[^?#]*)?\\z").search(base.trim_suffix("/"))
	if parsed==null: return {"error":"The server address should look like https://host/v1."}
	var key = str(cfg.get("key","")).strip_edges()
	if profile.get("key",true) and key=="": return {"error":"Enter the API key first."}
	if RegEx.create_from_string("[^\\x21-\\x7e]").search(key): return {"error":"The key has spaces or line breaks in it."}
	var secure = parsed.get_string(1)=="https"
	var path = parsed.get_string(4)+"/models"
	var headers = ["Accept: application/json"]
	match profile.wire:
		"anthropic":
			headers.append_array(["x-api-key: "+key,"anthropic-version: "+Provider.ANTHROPIC_VERSION])
			path += "?limit=100"
		"gemini":
			headers.append("x-goog-api-key: "+key)
			path += "?pageSize=200"
		_:
			if key!="": headers.append("Authorization: Bearer "+key)
	return {"host":parsed.get_string(2),"port":int(parsed.get_string(3)) if parsed.get_string(3)!="" else (443 if secure else 80),"tls":secure,"path":path,"headers":headers,"wire":profile.wire}

## The model ids in a reply body, sorted, or [] when the shape is not recognised.
static func parse(text,wire):
	var data = JSON.parse_string(text)
	var ids = []
	if not data is Dictionary: return ids
	if wire=="gemini":
		for row in data.get("models",[]):
			if row is Dictionary and "generateContent" in row.get("supportedGenerationMethods",["generateContent"]): ids.append(str(row.get("name","")).trim_prefix("models/"))
	else:
		for row in data.get("data",data.get("models",[])):
			if row is Dictionary and row.has("id"): ids.append(str(row.id))
	ids = ids.filter(func(id): return id!="" and id.length()<=120)
	ids.sort()
	return ids

static func explain(code):
	if code in [401,403]: return "The server refused the key (%d)." % code
	if code==404: return "That server has no model list. Type the model name yourself."
	if code==429: return "The server is busy or the account is out of quota (429)."
	return "The server answered with an error (%d)." % code

func _init(cfg):
	request = plan(cfg)
	if request.has("error"):
		finish(request.error)
		return
	wire = request.wire
	tls = request.tls
	started = Time.get_ticks_msec()
	var error = client.connect_to_host(request.host,request.port,TLSOptions.client() if request.tls else null)
	if error!=OK:
		finish("Could not reach that address.")
		return

func finish(text):
	done = true
	message = text

func step():
	if done: return
	if Time.get_ticks_msec()-started>TIMEOUT_MS: return finish("The server did not answer in time.")
	client.poll()
	match client.get_status():
		HTTPClient.STATUS_CONNECTED:
			if not sent:
				sent = true
				if client.request(HTTPClient.METHOD_GET,request.path,request.headers)!=OK: finish("The request could not be sent.")
			else: complete()
		HTTPClient.STATUS_BODY:
			var chunk = client.read_response_body_chunk()
			body.append_array(chunk)
			if body.size()>MAX_BYTES: finish("The server sent too much.")
		HTTPClient.STATUS_DISCONNECTED:
			if sent: complete()
			else: finish("Could not reach that address.")
		HTTPClient.STATUS_CANT_CONNECT,HTTPClient.STATUS_CANT_RESOLVE,HTTPClient.STATUS_CONNECTION_ERROR,HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			finish("Could not reach that address.")
		HTTPClient.STATUS_REQUESTING:
			pass

func complete():
	if done: return
	status = client.get_response_code()
	if status<200 or status>=300: return finish(explain(status))
	models = parse(body.get_string_from_utf8(),wire)
	finish("Connected. %d model%s available." % [models.size(),"" if models.size()==1 else "s"] if not models.is_empty() else "Connected, but the server listed no models. Type the model name yourself.")
