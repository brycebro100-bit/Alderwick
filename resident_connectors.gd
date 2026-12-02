extends RefCounted
## Player-configured data and messaging destinations.

const Web = preload("res://native_web.gd")
const Channels = preload("res://channels.gd")
const OAuth = preload("res://mcp_oauth.gd")
const PATH = "user://core-native/connectors.cfg"
var items = {}
var readable = true

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var config = ConfigFile.new()
	if config.load_encrypted_pass(PATH,OS.get_unique_id())!=OK:
		readable = false
		return
	var saved = config.get_value("connectors","items",null)
	if not saved is Dictionary:
		readable = false
		return
	for entry in saved.values():
		if not entry is Dictionary or not entry.has_all(["name","url","host","bearer","residents","enabled"]) or not entry.residents is Array:
			readable = false
			return
	items = saved

func save(updated):
	if not readable: return "The saved connector settings could not be read."
	var file = ProjectSettings.globalize_path(PATH)
	var config = ConfigFile.new()
	config.set_value("connectors","items",updated)
	if DirAccess.make_dir_recursive_absolute(file.get_base_dir())!=OK:
		return "Could not open the connector settings folder."
	if config.save_encrypted_pass(file+".tmp",OS.get_unique_id())!=OK or DirAccess.rename_absolute(file+".tmp",file)!=OK:
		return "Could not save the connector settings."
	items = updated
	return ""

## The program a local MCP connector starts. Importing the file is the decision to trust it.
func local_program(definition,id):
	var command = definition.get("command")
	if not command is String or not command.is_absolute_path() or command.get_extension().to_lower()!="exe" or not FileAccess.file_exists(command):
		return {"error":"command must be the full path of an existing .exe. For npx, use node.exe with npx-cli.js as the first argument."}
	var args = definition.get("args",[])
	var unsafe = RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]")
	if not args is Array or args.size()>32 or not args.all(func(value): return value is String and unsafe.search(value)==null):
		return {"error":"args must be a list of up to 32 text values."}
	if unsafe.search(command) or (command+JSON.stringify(args)).length()>500:
		return {"error":"Keep the command and args under 500 characters so the approval can show all of them."}
	var variables = definition.get("env",{})
	var name_pattern = RegEx.create_from_string("^[A-Za-z_][A-Za-z0-9_]{0,99}\\z")
	if not variables is Dictionary or variables.size()>32 or not variables.keys().all(func(key): return name_pattern.search(key)!=null and variables[key] is String and variables[key].length()<=4096):
		return {"error":"env must be an object of up to 32 text values."}
	var folder = definition.get("cwd","")
	if not folder is String or folder!="" and (not folder.is_absolute_path() or not DirAccess.dir_exists_absolute(folder)):
		return {"error":"cwd must be the full path of an existing folder."}
	if folder=="": folder = ProjectSettings.globalize_path("user://core-native/mcp/"+id)
	return {"command":command,"args":args.duplicate(),"env":variables.duplicate(),"cwd":folder}

## A plugin is a folder holding alderwick-plugin.json and a program that speaks MCP. It becomes an ordinary local
## MCP connector, so every call still shows the program it starts and needs approval. The player, not the plugin,
## chooses who may use it. Returns {definition} or {error}.
static func plugin_definition(manifest_path,residents,node):
	var file = FileAccess.open(manifest_path,FileAccess.READ)
	if file==null or file.get_length()>65536: return {"error":"The plugin file could not be read."}
	var manifest = JSON.parse_string(file.get_as_text().trim_prefix("\ufeff"))
	if not manifest is Dictionary: return {"error":"The plugin file is not a JSON object."}
	if not manifest.keys().all(func(key): return key in ["id","name","program","args"]): return {"error":"A plugin file holds only id, name, program and args."}
	var folder = manifest_path.replace("\\","/").get_base_dir()
	var program = manifest.get("program")
	if not program is String or program=="" or program.is_absolute_path() or program.contains(":") or ".." in program.replace("\\","/").split("/"):
		return {"error":"program is a file inside the plugin folder."}
	var full = folder.path_join(program)
	var type = full.get_extension().to_lower()
	if type not in ["js","exe"] or not FileAccess.file_exists(full): return {"error":"program must be a .js or .exe file inside the plugin folder."}
	var args = manifest.get("args",[])
	if not args is Array or args.size()>20 or not args.all(func(value): return value is String): return {"error":"args is a list of up to 20 text values."}
	var definition = {"id":manifest.get("id",""),"kind":"mcp","name":manifest.get("name",manifest.get("id","")),"residents":residents,"cwd":folder,
		"command":full if type=="exe" else node,"args":args if type=="exe" else [full]+args}
	return {"definition":definition}

func register(definition,controller):
	if not definition is Dictionary: return "Choose a connector JSON object."
	var id = str(definition.get("id",""))
	if RegEx.create_from_string("^[a-z][a-z0-9-]{0,39}\\z").search(id)==null:
		return "Use a connector ID with 1–40 lowercase letters, digits, or hyphens."
	var kind = definition.get("kind","read")
	if str(kind) in ["speech","gmail"]: return load("res://account_tools.gd").register(self,definition,controller)
	if kind=="browser": return register_browser(id,definition,controller)
	if kind not in ["read","mcp","images","api","shell","desktop"] and not Channels.KINDS.has(kind):
		return "Choose a connector kind: read, mcp, images, api, shell, desktop, browser, speech, gmail, discord, discord-inbox, slack, telegram, matrix, or signal."
	var model = definition.get("model","")
	if kind=="images" and (not model is String or RegEx.create_from_string("^[A-Za-z0-9._:/-]{1,100}\\z").search(model)==null):
		return "An images connector needs model set to the image model's ID."
	if kind=="images" and str(definition.get("url","")).strip_edges().length()>300:
		return "Keep the images address under 300 characters so the approval can show it."
	var channel_id = definition.get("channelId","")
	var bot_token = definition.get("botToken","")
	var watch = definition.get("watch",false)
	if not watch is bool or (watch and not Channels.can_read(kind)):
		return "Watching is available for channels Alderwick can read."
	var url = str(definition.get("url","")).strip_edges()
	var token = definition.get("bearer","")
	if not token is String or token.length()>4096 or RegEx.create_from_string("[^a-zA-Z0-9._~+/=%-]").search(token):
		return "Enter a bearer token without spaces or line breaks."
	match kind:
		"discord-inbox":
			if not Channels.Discord.valid_channel_id(channel_id) or not bot_token is String or RegEx.create_from_string("^[a-zA-Z0-9._-]{12,256}\\z").search(bot_token)==null:
				return "Enter a Discord channel ID and a bot token."
		"slack":
			if not Channels.Slack.valid_channel_id(channel_id) or not Channels.Slack.valid_token(bot_token):
				return "Enter a Slack channel ID and a Slack bot token."
		"telegram":
			if not Channels.Telegram.valid_chat_id(channel_id) or not Channels.Telegram.valid_token(bot_token):
				return "Enter a numeric Telegram chat ID and a bot token."
		"matrix":
			if not Channels.Matrix.valid_room_id(channel_id) or not Channels.Matrix.valid_token(bot_token):
				return "Enter a Matrix room ID and an access token."
		"signal":
			if bot_token!="": return "Signal uses account, not botToken."
			# The account number identifies the bridge login, so it is kept where tokens are.
			bot_token = definition.get("account","")
			if not Channels.Signal_.valid_number(bot_token) or not Channels.Signal_.valid_chat(channel_id):
				return "Enter account as a phone number such as +15551234567, and channelId as a phone number or a group ID that starts with group."
			if not Channels.Signal_.valid_endpoint(url):
				return "Enter the signal-cli REST address on this computer, such as http://127.0.0.1:8080."
		_:
			if bot_token!="": return "Bot credentials are only used by channel connectors."
	var live = definition.get("live",false)
	if not live is bool or live and not watch: return "live goes with watch: it checks that channel every few seconds."
	var app_token = definition.get("appToken","")
	if definition.has("appToken") and (kind!="slack" or not live or not app_token is String or not RegEx.create_from_string("^xapp-[A-Za-z0-9-]{8,250}\\z").search(app_token)):
		return "appToken requires a live Slack watch and an app-level token."
	var save_media = definition.get("saveMedia",false)
	if not save_media is bool or save_media and not watch: return "saveMedia goes with watch: it saves files sent in that channel."
	if watch and Channels.drained(kind):
		for other in items:
			var saved = items[other]
			if other!=id and saved.get("kind")==kind and saved.get("watch",false) and saved.bot_token==bot_token:
				return "Use a separate %s for each watched chat." % ("Telegram bot" if kind=="telegram" else "Signal account")
	if kind in ["discord-inbox","slack","telegram","matrix","signal"] and token!="":
		return "Enter the channel credential in botToken."
	if kind in ["discord-inbox","slack","telegram"]:
		if url!="": return "Alderwick sets the address for this channel."
		url = {"discord-inbox":"https://discord.com","slack":"https://slack.com","telegram":"https://api.telegram.org"}[kind]
	var local = {}
	var host = ""
	if kind=="mcp" and definition.has("command"):
		if url!="" or token!="": return "A local MCP program takes command, args, env and cwd, with no url or bearer."
		local = local_program(definition,id)
		if local.has("error"): return local.error
		host = local.command.get_file()
	elif kind=="signal":
		host = "127.0.0.1"
	elif kind=="desktop":
		if url!="" or token!="": return "A desktop connector takes only an ID, name and residents."
		host = "This computer"
	elif kind=="shell":
		if url!="" or token!="": return "A shell connector takes only an ID, name and residents."
		host = "PowerShell"
	else:
		var link = Web.parse_url(url)
		var valid_url = RegEx.create_from_string("^https?://[a-zA-Z0-9.-]+(?::[0-9]{1,5})?(?:/[^#\\s]*)?\\z").search(url)
		if link.is_empty() or valid_url==null or url.length()>2048 or "\\" in url or int(link.port)<1 or int(link.port)>65535:
			return "Enter a complete HTTPS endpoint with no credentials or fragment in the address."
		var fixture = OS.get_environment("ALDERWICK_ALLOW_LOCAL_FETCH")=="1" and link.host=="127.0.0.1"
		if not link.tls and not fixture: return "Connector endpoints require HTTPS."
		if Web.blocked_reason(link.host)!="": return "Connector endpoints must be on the public internet."
		if kind=="matrix" and link.path.contains("?"): return "Enter the homeserver address without a query."
		if kind=="api" and (token=="" or link.path.contains("?") or url.length()>300): return "An api connector needs a bearer key and a base address of up to 300 characters without a query."
		if kind=="discord" and (token!="" or not Channels.Discord.valid_destination(url,link,channel_id,fixture)):
			return "Use a Discord webhook URL and the channel ID, without a separate bearer credential."
		host = link.host
	var scope = definition.get("residents",[])
	if not scope is Array or scope.is_empty(): return "Choose at least one resident by name."
	var allowed = []
	for resident in scope:
		if not resident is String or controller.find_resident(resident)<-1:
			return "Connector residents must be existing Alderwick residents or the Orchestrator."
		var name = controller.name_of(controller.find_resident(resident))
		if name not in allowed: allowed.append(name)
	var reply_as = definition.get("replyAs","")
	var authors = definition.get("authors",[])
	if not reply_as is String or not authors is Array: return "replyAs is a resident name and authors is a list of sender IDs."
	if reply_as!="":
		if not Channels.can_read(kind) or not watch:
			return "Reply drafts need a watched Discord inbox, Slack, Telegram, Matrix, or Signal channel."
		var wanted = controller.find_resident(reply_as)
		if wanted<-1 or controller.name_of(wanted) not in allowed: return "replyAs must be one of this connector's residents."
		reply_as = controller.name_of(wanted)
		if authors.is_empty() or authors.size()>20 or not authors.all(func(value): return value is String and value!="" and value.length()<=200):
			return "List up to 20 sender IDs in authors. Only their messages get reply drafts."
	var auto_send = definition.get("autoSend",0)
	if not (auto_send is int or auto_send is float) or auto_send!=floorf(auto_send) or auto_send<0 or auto_send>20:
		return "autoSend is the most replies to send by itself each hour, from 1 to 20."
	if auto_send>0 and reply_as=="": return "autoSend needs replyAs and authors: it only sends reply drafts."
	var routes = definition.get("routes",[])
	if not routes is Array or routes.size()>10: return "routes is a list of up to 10 rules."
	if not routes.is_empty() and reply_as=="": return "routes needs replyAs and authors: it only chooses who drafts a reply."
	var rules = []
	for rule in routes:
		var words = rule.get("contains") if rule is Dictionary else null
		var who = rule.get("resident") if rule is Dictionary else null
		if not words is String or words.strip_edges()=="" or words.length()>80 or not who is String: return "Each route has contains (up to 80 characters) and resident."
		var wanted = controller.find_resident(who)
		if wanted<-1 or controller.name_of(wanted) not in allowed: return "Each route's resident must be one of this connector's residents."
		rules.append({"contains":words.strip_edges(),"resident":controller.name_of(wanted)})
	var sample = {}
	if definition.has("sample"):
		var asked = definition.sample
		if kind!="read" or not asked is Dictionary: return "sample goes with a read connector and is a JSON object."
		var every = asked.get("everyMinutes")
		var field = asked.get("field","")
		var label = asked.get("label",id)
		if not (every is int or every is float) or every!=floorf(every) or every<5 or every>1440 or not field is String or field.length()>80 or not label is String or label.length()>28:
			return "sample takes everyMinutes (5 to 1440), and optionally field (up to 80 characters) and label (up to 28)."
		sample = {"every":int(every),"field":field,"label":label}
	var oauth = definition.get("oauth",false)
	if not oauth is bool or oauth and (kind!="mcp" or not local.is_empty() or token!=""):
		return "oauth goes with an mcp connector that has a url and no bearer or command."
	var key_header = definition.get("keyHeader","")
	if not key_header is String or key_header!="" and (kind!="mcp" or token=="" or RegEx.create_from_string("^[A-Za-z][A-Za-z0-9-]{0,40}\\z").search(key_header)==null):
		return "keyHeader is a header name, and goes with an mcp connector that has a key."
	var title = str(definition.get("name",id)).strip_edges().left(70)
	var updated = items.duplicate()
	updated[id] = {"name":title if title!="" else id,"url":url,"host":host,"bearer":token,
		"residents":allowed,"enabled":true,"kind":kind,"channel_id":channel_id,"bot_token":bot_token,"watch":watch,
		"reply_as":reply_as,"authors":authors}
	updated[id].merge(local)
	if auto_send>0: updated[id].auto_send = int(auto_send)
	if not rules.is_empty(): updated[id].routes = rules
	if not sample.is_empty(): updated[id].sample = sample
	if live: updated[id].live = true
	if app_token!="": updated[id].app_token = app_token
	if save_media: updated[id].save_media = true
	if kind=="images": updated[id].model = model
	if oauth: updated[id].oauth = true
	if key_header!="": updated[id].key_header = key_header
	return save(updated)

## The isolated browser has no address or key: the connector only names who may use it.
func register_browser(id,definition,controller):
	if not definition.keys().all(func(key): return key in ["id","kind","name","residents"]): return "A browser connector takes only an ID, name and residents."
	var scope = definition.get("residents",[])
	if not scope is Array or scope.is_empty(): return "Choose at least one resident by name."
	var allowed = []
	for resident in scope:
		if not resident is String or controller.find_resident(resident)<-1:
			return "Connector residents must be existing Alderwick residents or the Orchestrator."
		var name = controller.name_of(controller.find_resident(resident))
		if name not in allowed: allowed.append(name)
	var title = str(definition.get("name",id)).strip_edges().left(70)
	var updated = items.duplicate()
	updated[id] = {"name":title if title!="" else id,"url":"","host":"Isolated browser","bearer":"","residents":allowed,"enabled":true,
		"kind":"browser","channel_id":"","bot_token":"","watch":false,"reply_as":"","authors":[]}
	return save(updated)

## Whether a channel still asks for replies to be sent by themselves.
func automatic(id):
	return items.get(id,{}).get("auto_send",0)>0

## Who drafts the reply to a message: the first route whose words it contains (any letter case), else replyAs.
static func reply_resident(entry,text):
	for rule in entry.get("routes",[]):
		if str(text).containsn(rule.contains): return rule.resident
	return entry.get("reply_as","")

func summaries():
	var rows = []
	for id in items:
		var entry = items[id]
		var kind = entry.get("kind","read")
		rows.append({"id":id,"name":entry.name,"host":entry.host,"enabled":entry.enabled,"residents":entry.residents,
			"kind":kind,"send":Channels.can_send(kind),
			# Telegram and Signal can only be read from what the watcher has saved.
			"receive":Channels.can_read(kind) and (not Channels.drained(kind) or entry.get("watch",false))})
		if entry.has("command"): rows[-1].local = true
		if kind=="api": rows[-1].base = entry.url
		if entry.get("oauth",false): rows[-1].oauth = true
		if Channels.KINDS.has(kind): rows[-1].channelId = entry.channel_id
		if entry.get("watch",false): rows[-1].watch = true
		if entry.get("live",false): rows[-1].live = true
		if entry.get("save_media",false): rows[-1].saveMedia = true
		if entry.get("reply_as","")!="": rows[-1].replyAs = entry.reply_as
		if entry.get("auto_send",0)>0: rows[-1].autoSend = entry.auto_send
	return rows

func permitted(id,resident):
	var entry = items.get(id,{})
	if entry.get("enabled",false) and resident in entry.residents: return entry
	return {}

func remove(id):
	if not items.has(id): return "Unknown connector."
	var updated = items.duplicate()
	OAuth.forget(id)
	updated.erase(id)
	return save(updated)

func set_enabled(id,enabled):
	if not items.has(id): return "Unknown connector."
	var updated = items.duplicate()
	updated[id] = updated[id].duplicate()
	updated[id].enabled = enabled
	return save(updated)

class Lookup:
	var request
	var token
	var name
	var done = false
	var result = ""

	func _init(entry):
		name = entry.name
		token = entry.bearer
		var headers = [] if token=="" else ["Authorization: Bearer "+token]
		request = Web.Fetch.new(entry.url,"",{"headers":headers,"redirects":false,"limit":262144})

	func step():
		request.step()
		if not request.done: return
		done = true
		if request.result!="":
			result = request.result
		elif not request.ok:
			result = "Connector answered HTTP %d." % request.status
		elif request.ctype.contains("json") or request.ctype.begins_with("text/"):
			var body = request.body.get_string_from_utf8()
			if token!="": body = body.replace(token,"[redacted]")
			result = "External data from %s\n\n%s" % [name,body.left(16000)]
		else:
			result = "The connector did not return text or JSON."

	func cancel():
		request.finish("Connector request cancelled.")
