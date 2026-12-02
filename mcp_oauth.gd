extends RefCounted
## OAuth sign-in for remote MCP servers: discovery (RFC 9728, RFC 8414), dynamic client registration (RFC 7591) and
## PKCE, with a one-time callback on 127.0.0.1. Tokens are kept encrypted, apart from the connector, and are tied
## to its address. They are never logged or given to a resident.

const OAuth = preload("res://mcp_oauth.gd")
const Web = preload("res://native_web.gd")
const Mcp = preload("res://mcp_connector.gd")
const PATH = "user://core-native/oauth.cfg"
const SIGN_IN_MS = 300000
static var refreshing = {}   # connector id -> Refresh, so one refresh token is never used twice at once

# ---------- the token store ----------
## null when the file exists but cannot be read, so it is never overwritten.
static func read_store():
	if not FileAccess.file_exists(PATH): return {}
	var config = ConfigFile.new()
	if config.load_encrypted_pass(PATH,OS.get_unique_id())!=OK: return null
	var saved = config.get_value("oauth","tokens",null)
	return saved if saved is Dictionary else null

static func write_store(tokens):
	var file = ProjectSettings.globalize_path(PATH)
	var config = ConfigFile.new()
	config.set_value("oauth","tokens",tokens)
	DirAccess.make_dir_recursive_absolute(file.get_base_dir())
	return config.save_encrypted_pass(file+".tmp",OS.get_unique_id())==OK and DirAccess.rename_absolute(file+".tmp",file)==OK

static func keep(id,record):
	var tokens = read_store()
	if tokens==null: return false
	tokens[id] = record
	return write_store(tokens)

## The sign-in saved for this connector at this address, or {}.
static func record_for(id,url):
	var tokens = read_store()
	var record = {} if tokens==null else tokens.get(id,{})
	return record if record.get("url")==url else {}

static func forget(id):
	var tokens = read_store()
	if tokens!=null and tokens.erase(id): write_store(tokens)

static func secrets():
	var found = []
	var tokens = read_store()
	if tokens!=null:
		for record in tokens.values(): found.append_array([record.access,record.refresh,record.secret])
	return found

# ---------- address and reply rules ----------
## Why an address may not be used, or "". Applied to every discovered address, including the browser's.
static func url_problem(url,resolve=false):
	if not url is String or url.length()>2048 or RegEx.create_from_string("^https?://[A-Za-z0-9.-]+(?::[0-9]{1,5})?(?:/[A-Za-z0-9._~!$&'()*+,;=:@%/?-]*)?\\z").search(url)==null:
		return "not a plain web address"
	var link = Web.parse_url(url)
	var fixture = OS.get_environment("ALDERWICK_ALLOW_LOCAL_FETCH")=="1"
	if link.is_empty() or link.port<1 or link.port>65535: return "not a plain web address"
	if not link.tls and not (fixture and link.host=="127.0.0.1"): return "not HTTPS"
	var why = Web.blocked_reason(link.host)
	# Requests are checked again when they connect; this covers the address only the browser will open.
	if why=="" and resolve and not fixture:
		var addresses = IP.resolve_hostname_addresses(link.host)
		if addresses.is_empty(): why = "a name that cannot be found"
		for address in addresses:
			if why=="": why = Web.ip_reason(address)
	return why

static func origin(url):
	var link = Web.parse_url(url)
	return "%s://%s%s" % [link.scheme,link.host,"" if link.port==(443 if link.tls else 80) else ":%d" % link.port]

static func path_of(url):
	return Web.parse_url(url).path.get_slice("?",0).trim_suffix("/")

static func base64url(bytes):
	return Marshalls.raw_to_base64(bytes).replace("+","-").replace("/","_").replace("=","")

static func challenge(verifier):
	return base64url(verifier.sha256_buffer())

static func query(fields):
	return "&".join(PackedStringArray(fields.keys().map(func(key): return key+"="+str(fields[key]).uri_encode())))

static func printable(value,limit=2048):
	return value is String and value.length()<=limit and RegEx.create_from_string("^[\\x21-\\x7e]+\\z").search(value)!=null

static func json_of(request):
	if request.result!="" or not request.ok: return null
	var parser = JSON.new()
	return parser.data if parser.parse(request.body.get_string_from_utf8())==OK and parser.data is Dictionary else null

static func fetch(url,form="",extra={}):
	var options = {"redirects":false,"limit":65536,"accept":"application/json"}
	options.merge(extra,true)
	return Web.Fetch.new(url,form,options)

## The tokens in a token reply as {access,refresh,expires}, or {}.
static func tokens_in(data,old_refresh=""):
	if data==null or str(data.get("token_type","")).to_lower()!="bearer": return {}
	var access = data.get("access_token")
	var refresh = data.get("refresh_token",old_refresh)
	if not access is String or access.length()>8192 or RegEx.create_from_string("^[a-zA-Z0-9._~+/=%-]+\\z").search(access)==null: return {}
	if refresh!="" and not printable(refresh,8192): return {}
	var life = data.get("expires_in",0)
	if not (life is float or life is int): life = 0
	return {"access":access,"refresh":refresh,"expires":int(Time.get_unix_time_from_system()+life) if life>0 else 0}

# ---------- signing in, started by the player ----------
class SignIn:
	var connectors
	var id
	var url = ""
	var state = "working"      # working, waiting, done, failed
	var message = "Looking up how to sign in."
	var stage = "probe"
	var request
	var candidates = []
	var resource = ""
	var scope = ""
	var meta = {}
	var server = TCPServer.new()
	var peers = []
	var rejected = 0
	var redirect = ""
	var client_id = ""
	var client_secret = ""
	var verifier = ""
	var expected = ""
	var address = ""           # what the player's browser opens
	var started = 0

	func _init(saved,connector):
		connectors = saved
		id = connector
		var entry = connectors.items.get(id,{})
		if not entry.get("oauth",false) or not entry.get("enabled",false):
			fail("That connector is not an enabled sign-in connector.")
			return
		url = entry.url
		request = OAuth.fetch(url,JSON.stringify({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":Mcp.VERSION,
			"capabilities":{},"clientInfo":{"name":"Alderwick","version":"1.0"}}}),{"content_type":"application/json","accept":"application/json, text/event-stream"})

	func status():
		return {"connector":id,"state":state,"message":message,"address":address if state=="waiting" else "",
			"server":Web.parse_url(meta.issuer).host if meta.has("issuer") else ""}

	func finished(): return state in ["done","failed"]

	func fail(text):
		state = "failed"
		message = text
		close()

	func close():
		if request: request.finish("Cancelled.")
		request = null
		for peer in peers: peer.socket.disconnect_from_host()
		peers = []
		server.stop()

	func cancel():
		if not finished(): fail("Sign-in cancelled.")

	func step():
		if finished(): return
		if started>0 and Time.get_ticks_msec()-started>OAuth.SIGN_IN_MS: return fail("Sign-in was not finished in time. Start it again.")
		if stage=="callback": return listen()
		request.step()
		if not request.done: return
		match stage:
			"probe": probed()
			"resource": found_resource()
			"server": found_server()
			"register": registered()
			"token": exchanged()

	func probed():
		var header = str(request.headers.get("www-authenticate",""))
		var hint = RegEx.create_from_string("resource_metadata=\"([^\"]+)\"").search(header)
		var root = OAuth.origin(url)
		candidates = []
		if hint and OAuth.url_problem(hint.get_string(1))=="" and OAuth.origin(hint.get_string(1))==root: candidates.append(hint.get_string(1))
		for guess in [root+"/.well-known/oauth-protected-resource"+OAuth.path_of(url),root+"/.well-known/oauth-protected-resource"]:
			if guess not in candidates: candidates.append(guess)
		stage = "resource"
		next_candidate("This server does not describe how to sign in.")

	func next_candidate(otherwise):
		if candidates.is_empty(): return fail(otherwise)
		request = OAuth.fetch(candidates.pop_front())

	func found_resource():
		var data = OAuth.json_of(request)
		if data==null: return next_candidate("This server does not describe how to sign in.")
		resource = data.get("resource")
		var named = resource.trim_suffix("/") if resource is String else ""
		# The description must be about this server, or its token could be meant for somewhere else.
		if OAuth.url_problem(resource)!="" or url.trim_suffix("/")!=named and not url.begins_with(named+"/"):
			return fail("The sign-in description is for a different address.")
		var servers = data.get("authorization_servers")
		if not servers is Array or servers.is_empty() or OAuth.url_problem(servers[0])!="" or servers[0].contains("?"):
			return fail("The sign-in server's address is missing or not allowed (it must be public HTTPS).")
		var scopes = data.get("scopes_supported",[])
		if scopes is Array and scopes.size()<=40 and scopes.all(func(value): return OAuth.printable(value,100)): scope = " ".join(PackedStringArray(scopes))
		meta = {"issuer":servers[0]}
		var root = OAuth.origin(servers[0])
		var path = OAuth.path_of(servers[0])
		candidates = [root+"/.well-known/oauth-authorization-server"+path,root+"/.well-known/openid-configuration"+path]
		if path!="": candidates.append(root+path+"/.well-known/openid-configuration")
		stage = "server"
		next_candidate("The sign-in server did not describe itself.")

	func found_server():
		var data = OAuth.json_of(request)
		if data==null: return next_candidate("The sign-in server did not describe itself.")
		if data.get("issuer")!=meta.issuer: return fail("The sign-in server's description names a different server.")
		for field in ["authorization_endpoint","token_endpoint","registration_endpoint"]:
			if not data.has(field): return fail("This sign-in server does not let apps register themselves, so Alderwick cannot sign in to it.")
			if OAuth.url_problem(data[field],field=="authorization_endpoint")!="": return fail("The sign-in server gave an address that is not allowed (it must be public HTTPS).")
		var methods = data.get("code_challenge_methods_supported")
		if not methods is Array or "S256" not in methods: return fail("This sign-in server does not offer PKCE (S256).")
		meta = data
		if server.listen(0,"127.0.0.1")!=OK: return fail("Could not open a callback port on this computer.")
		redirect = "http://127.0.0.1:%d/callback" % server.get_local_port()
		stage = "register"
		request = OAuth.fetch(meta.registration_endpoint,JSON.stringify({"client_name":"Alderwick","redirect_uris":[redirect],
			"grant_types":["authorization_code","refresh_token"],"response_types":["code"],"token_endpoint_auth_method":"none"}),{"content_type":"application/json"})

	func registered():
		var data = OAuth.json_of(request)
		if data==null or not OAuth.printable(data.get("client_id"),512): return fail("The sign-in server did not register Alderwick.")
		client_id = data.client_id
		client_secret = data.get("client_secret","")
		# shortcut: a client secret is only sent in the form body; add the Basic header if a server insists on it.
		if client_secret!="" and (not OAuth.printable(client_secret) or data.get("token_endpoint_auth_method")=="client_secret_basic"):
			return fail("This sign-in server needs a sign-in method Alderwick does not support.")
		var random = Crypto.new()
		verifier = OAuth.base64url(random.generate_random_bytes(32))
		expected = OAuth.base64url(random.generate_random_bytes(32))
		var fields = {"response_type":"code","client_id":client_id,"redirect_uri":redirect,"state":expected,
			"code_challenge":OAuth.challenge(verifier),"code_challenge_method":"S256","resource":resource}
		if scope!="": fields.scope = scope
		var start = meta.authorization_endpoint
		address = start+("&" if start.contains("?") else "?")+OAuth.query(fields)
		request = null
		stage = "callback"
		state = "waiting"
		started = Time.get_ticks_msec()
		message = "Open the sign-in page in your browser and allow Alderwick."

	func answer(peer,status_line,text):
		peer.socket.put_data(("HTTP/1.1 %s\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [status_line,text.to_utf8_buffer().size(),text]).to_utf8_buffer())
		peer.socket.disconnect_from_host()
		peers.erase(peer)

	func listen():
		while server.is_connection_available():
			var socket = server.take_connection()
			if peers.size()<4: peers.append({"socket":socket,"bytes":PackedByteArray(),"at":Time.get_ticks_msec()})
			else: socket.disconnect_from_host()
		for peer in peers.duplicate():
			var socket = peer.socket
			socket.poll()
			if socket.get_status()!=StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec()-peer.at>5000:
				socket.disconnect_from_host()
				peers.erase(peer)
				continue
			var count = mini(socket.get_available_bytes(),8193)
			if count>0: peer.bytes.append_array(socket.get_data(count)[1])
			if peer.bytes.size()>8192:
				answer(peer,"431 Request Header Fields Too Large","Too large.")
				continue
			var text = peer.bytes.get_string_from_ascii()
			if not text.contains("\r\n\r\n"): continue
			var line = RegEx.create_from_string("^GET /callback\\?([^ ]*) HTTP/1\\.[01]\\z").search(text.get_slice("\r\n",0))
			var fields = {}
			if line:
				for pair in line.get_string(1).split("&",false):
					var at = pair.find("=")
					if at>0: fields[pair.left(at)] = pair.substr(at+1).replace("+"," ").uri_decode()
			if not Crypto.new().constant_time_compare(expected.sha256_buffer(),str(fields.get("state","")).sha256_buffer()):
				# Anything without the secret state is ignored, so another program cannot end or hijack the sign-in.
				answer(peer,"400 Bad Request","This is not the sign-in Alderwick is waiting for.")
				rejected += 1
				if rejected>=50: return fail("Too many wrong callbacks arrived. Start the sign-in again.")
				continue
			# RFC 9207: a reply from another sign-in server must not be exchanged here.
			var wrong_server = fields.has("iss") and fields.iss!=meta.issuer or meta.get("authorization_response_iss_parameter_supported")==true and not fields.has("iss")
			var good = not fields.has("error") and not wrong_server and OAuth.printable(fields.get("code"))
			answer(peer,"200 OK","Alderwick received the answer. You can close this tab." if good else "Sign-in was not completed. Return to Alderwick.")
			server.stop()
			if not good: return fail("The sign-in server refused, or the answer was not valid.")
			var form = {"grant_type":"authorization_code","code":fields.code,"redirect_uri":redirect,"client_id":client_id,
				"code_verifier":verifier,"resource":resource}
			if client_secret!="": form.client_secret = client_secret
			stage = "token"
			state = "working"
			message = "Finishing the sign-in."
			request = OAuth.fetch(meta.token_endpoint,OAuth.query(form))
			return

	func exchanged():
		var record = OAuth.tokens_in(OAuth.json_of(request))
		if record.is_empty(): return fail("The sign-in server did not give a usable token.")
		var entry = connectors.items.get(id,{})
		if not entry.get("oauth",false) or entry.url!=url: return fail("The connector changed during sign-in, so nothing was saved.")
		record.merge({"url":url,"client_id":client_id,"secret":client_secret,"token_endpoint":meta.token_endpoint,"resource":resource})
		if not OAuth.keep(id,record): return fail("Could not save the sign-in.")
		state = "done"
		message = "Signed in."
		close()

# ---------- using the tokens ----------
class Refresh:
	var done = false
	var ok = false
	var id
	var record
	var request

	func _init(connector,saved):
		id = connector
		record = saved
		var form = {"grant_type":"refresh_token","refresh_token":record.refresh,"client_id":record.client_id,"resource":record.resource}
		if record.secret!="": form.client_secret = record.secret
		if OAuth.url_problem(record.token_endpoint)!="": done = true
		else: request = OAuth.fetch(record.token_endpoint,OAuth.query(form))

	func step():
		if not done:
			request.step()
			if not request.done: return
			done = true
			var fresh = OAuth.tokens_in(OAuth.json_of(request),record.refresh)
			# Nothing is saved if the player removed or replaced this sign-in meanwhile.
			if not fresh.is_empty() and OAuth.record_for(id,record.url).get("refresh")==record.refresh:
				record = record.merged(fresh,true)
				ok = OAuth.keep(id,record)
		OAuth.refreshing.erase(id)

## Called every frame by the controller, so a started refresh finishes even if its task is cancelled.
static func pump():
	for job in refreshing.values(): job.step()

## One approved MCP request to a signed-in server, refreshing an expired token first.
class Call:
	var done = false
	var result = ""
	var connectors
	var id
	var entry
	var wanted
	var receipts
	var refresh
	var mcp

	func _init(saved,connector,settings,request,history):
		connectors = saved
		id = connector
		entry = settings
		wanted = request
		receipts = history
		var record = OAuth.record_for(id,entry.url)
		if record.is_empty(): finish("Nothing was sent: the player has not signed in to this connector.")
		elif record.expires==0 or Time.get_unix_time_from_system()<record.expires-60: begin(record)
		elif record.refresh=="": finish("Nothing was sent: the sign-in has expired. The player has to sign in again.")
		else:
			if not OAuth.refreshing.has(id): OAuth.refreshing[id] = OAuth.Refresh.new(id,record)
			refresh = OAuth.refreshing[id]

	func begin(record):
		mcp = Mcp.new(entry.merged({"bearer":record.access},true),wanted,receipts)

	func finish(text):
		done = true
		for secret in OAuth.secrets():
			if secret.length()>=6: text = text.replace(secret,"[redacted]")
		result = text

	func step():
		if done: return
		if mcp==null:
			if not refresh.done: return
			# The connector may have been removed or disabled while the token was being renewed.
			if connectors.items.get(id,{})!=entry: return finish("Nothing was sent: the connector changed.")
			if not refresh.ok or refresh.record.url!=entry.url: return finish("Nothing was sent: the sign-in could not be renewed. The player has to sign in again.")
			begin(refresh.record)
		mcp.step()
		if mcp.done: finish(mcp.result+("\nThe player may need to sign in again." if mcp.result.contains("answered HTTP 401") else ""))

	func cancel():
		if mcp: mcp.cancel()
		done = true
