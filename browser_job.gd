extends RefCounted
## One isolated Chrome kept for one resident run, driven by core/browser-driver.js. It has its own throwaway profile.
## A web session reaches public addresses only; an app session shows one folder of the resident's files with no network.

const Web = preload("res://native_web.gd")
const Browser = preload("res://browser_job.gd")
const MAX_ADDRESS = 600
const MAX_TYPED = 400
const MAX_PREVIEW = 1200
const APP_FILES = 100
const APP_BYTES = 4194304
static var time_limit_ms = 45000

var pipes = {}
var app = ""          # the app being shown, or "" for the web
var url = ""          # the page and its numbered elements, as last read
var elements = []
var printed = PackedByteArray()

static func chrome_path():
	for variable in ["ProgramFiles","ProgramFiles(x86)","LOCALAPPDATA"]:
		var path = OS.get_environment(variable).replace("\\","/").path_join("Google/Chrome/Application/chrome.exe")
		if FileAccess.file_exists(path): return path
	return ""

## Printable text on one line, or "" when it cannot be shown exactly.
static func plain(value,limit):
	if not value is String or value=="" or value.length()>limit or RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]").search(value): return ""
	return value

## {address} or {error}. The driver checks every address again, including redirects and what a page loads.
static func address(value):
	if not value is String or value.length()>MAX_ADDRESS or RegEx.create_from_string("^[\\x21-\\x7e]+\\z").search(value)==null or "\\" in value:
		return {"error":"Give a web address of up to %d plain characters without spaces." % MAX_ADDRESS}
	var link = Web.parse_url(value)
	if link.is_empty() or "@" in value.get_slice("//",1).get_slice("/",0).get_slice("?",0).get_slice("#",0):
		return {"error":"Only http:// and https:// addresses without a name or password in them can be opened."}
	var why = Web.blocked_reason(link.host)
	if why!="": return {"error":"Blocked: %s is %s. The browser only reaches the public internet." % [link.host,why]}
	return {"address":value}

## A fingerprint of every file in an app folder, so a changed app needs a new approval. {} when it cannot be shown.
static func app_files(folder):
	var found = {"hashes":[],"bytes":0}
	var folders = [folder]
	if not FileAccess.file_exists(folder.path_join("index.html")): return {}
	while not folders.is_empty():
		var next = folders.pop_back()
		var directory = DirAccess.open(next)
		if directory==null or directory.is_link(next): return {}
		for sub in directory.get_directories(): folders.append(next.path_join(sub))
		for name in directory.get_files():
			var path = next.path_join(name)
			if directory.is_link(path): return {}
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null: return {}
			found.bytes += file.get_length()
			found.hashes.append(path+" "+FileAccess.get_sha256(path))
			if found.hashes.size()>APP_FILES or found.bytes>APP_BYTES: return {}
	found.hashes.sort()
	return found

## What a browser tool would do: {command,title,preview[,files]} or {error}. folder is the resident's files folder.
static func plan(name,args,session,folder):
	if name=="browser_open":
		var target = address(args.get("url"))
		if target.has("error"): return target
		return {"command":{"op":"open","url":target.address},"app":"","title":"Open a web page",
			"preview":"Open in the isolated browser:\n"+target.address+"\nThe page runs its scripts and may load other public addresses."}
	if name=="browser_app":
		var app_name = args.get("name")
		if not app_name is String or RegEx.create_from_string("^[a-z0-9][a-z0-9-]{0,39}\\z").search(app_name)==null:
			return {"error":"An app name is 1 to 40 lowercase letters, digits or hyphens."}
		var files = app_files(folder.path_join("apps").path_join(app_name))
		if files.is_empty(): return {"error":"Write files/apps/%s/index.html first (up to %d files, 4 MB, no links)." % [app_name,APP_FILES]}
		return {"command":{"op":"open"},"app":app_name,"files":files,"title":"Open your app "+app_name,
			"preview":"Open the app in files/apps/%s/ (%d files, %d bytes) in the isolated browser.\nIts scripts run there. Network requests from it are refused." % [app_name,files.hashes.size(),files.bytes]}
	if session==null or not session.alive(): return {"error":"No page is open. Use browser_open or browser_app first."}
	if name=="browser_read": return {"command":{"op":"read"},"app":session.app}
	if name=="browser_screenshot":
		var file = args.get("name")
		if not file is String or RegEx.create_from_string("^[A-Za-z0-9_-]{1,40}\\z").search(file)==null:
			return {"error":"A screenshot name is 1 to 40 letters, digits, - or _."}
		var path = folder.path_join("screenshots").path_join(file+".jpg")
		if FileAccess.file_exists(path): return {"error":"That screenshot already exists. Choose another name."}
		return {"command":{"op":"screenshot","path":path},"app":session.app,"title":"Save a screenshot",
			"preview":"Save a picture of the browser page as files/screenshots/%s.jpg" % file}
	var number = args.get("number")
	if not (number is int or number is float) or number!=floorf(number) or number<1 or number>session.elements.size():
		return {"error":"Use browser_read, then give one of its element numbers."}
	var element = str(session.elements[int(number)-1])
	var command = {"op":"click","number":int(number),"url":session.url,"element":element}
	var action = "Click"
	if name=="browser_type":
		var text = plain(args.get("text"),MAX_TYPED)
		if text=="": return {"error":"Give one line of up to %d characters to type." % MAX_TYPED}
		command.op = "type"
		command.text = text
		action = "Type \"%s\" into" % text
	var page = session.url if session.url.length()<=200 else session.url.left(200)+"…"
	# The element line holds every address it leads to, so it is never cut. The page address may be: it is rechecked whole.
	var preview = "%s element %d:\n%s\nOn page: %s\n%s" % [action,command.number,element,page,"The app has no network." if session.app!="" else "The page's scripts decide what happens next and may send it on."]
	if preview.length()>MAX_PREVIEW: return {"error":"Nothing was done: that element's addresses are too long to show on the approval card."}
	return {"command":command,"app":session.app,"title":"Click in the browser" if command.op=="click" else "Type in the browser","preview":preview}

## Starts a browser for the web (app "") or for one app folder. Returns the session, or an explanation.
static func start(core_folder,app_name,folder):
	var node = core_folder.path_join("node.exe")
	var script = core_folder.path_join("browser-driver.js")
	var chrome = chrome_path()
	if chrome=="": return "Google Chrome was not found, so the browser is not available."
	if not FileAccess.file_exists(node) or not FileAccess.file_exists(script): return "Alderwick could not prepare the browser."
	var profile = ProjectSettings.globalize_path("user://core-native/browser/"+Crypto.new().generate_random_bytes(8).hex_encode())
	var settings = {"chrome":chrome,"profile":profile,"mode":"app" if app_name!="" else "web","folder":folder,
		"offline":OS.get_environment("ALDERWICK_BROWSER_OFFLINE")=="1",
		"allowLocal":OS.get_environment("ALDERWICK_ALLOW_LOCAL_FETCH")=="1"}
	var previous = OS.get_environment("ALDERWICK_BROWSER")
	OS.set_environment("ALDERWICK_BROWSER",JSON.stringify(settings))
	var started = OS.execute_with_pipe(node,[script],false)
	if previous=="": OS.unset_environment("ALDERWICK_BROWSER")
	else: OS.set_environment("ALDERWICK_BROWSER",previous)
	if started.is_empty(): return "Alderwick could not start the browser."
	var session = Browser.new()
	session.pipes = started
	session.app = app_name
	return session

func alive():
	return not pipes.is_empty() and OS.is_process_running(pipes.pid)

## Closing the pipes tells the driver to stop Chrome's whole process tree, delete the profile and exit.
func close():
	if pipes.is_empty(): return
	pipes.stdio.close()
	pipes.stderr.close()
	pipes = {}
	elements = []

func send(command,secrets):
	if command.op=="open": elements = []
	printed = PackedByteArray()
	pipes.stdio.store_string(JSON.stringify(command)+"\n")
	pipes.stdio.flush()
	return Job.new(self,command.op,secrets)

class Job:
	var done = false
	var result = ""
	var session
	var op
	var secrets
	var started = Time.get_ticks_msec()
	func _init(owner,operation,hidden):
		session = owner
		op = operation
		secrets = hidden
	func step():
		if done: return
		if session.pipes.is_empty(): return finish("The browser was closed.")
		session.pipes.stderr.get_buffer(4096)
		while session.printed.size()<1048576:
			var chunk = session.pipes.stdio.get_buffer(65536)
			if chunk.is_empty(): break
			session.printed.append_array(chunk)
		var end = session.printed.find(10)
		if end<0:
			if Time.get_ticks_msec()-started>Browser.time_limit_ms: stop("The browser did not answer and was closed. The step may have partly happened.")
			elif not session.alive(): stop("The browser stopped. The step may have partly happened.")
			return
		var reply = JSON.parse_string(session.printed.slice(0,end).get_string_from_utf8())
		if not reply is Dictionary: return stop("The browser's answer could not be read.")
		if reply.get("elements") is Array:
			session.url = str(reply.get("url",""))
			session.elements = reply.elements
		elif op in ["open","click"]: session.elements = []
		var text = str(reply.get("text",""))
		for secret in secrets:
			if secret.length()>=6: text = text.replace(secret,"[redacted]")
		finish(text.left(24000))
	func finish(text):
		done = true
		result = text
	func stop(text):
		session.close()
		finish(text)
	func cancel():
		if not done: stop("The browser step was cancelled. It may have partly happened.")
