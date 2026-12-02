extends RefCounted
## Approved desktop control: one picture of the screen, or one click, one line of text, or one key.
## Input runs through core/desktop-input.ps1, which decides at the moment of sending whether it is still safe.

const Analysis = preload("res://image_analysis.gd")
const Provider = preload("res://native_provider.gd")
const Web = preload("res://native_web.gd")
const Shell = preload("res://shell_job.gd")
const Self = preload("res://desktop_control.gd")   # so the jobs below can reach the statics
const TOOLS = ["look_at_screen","click_screen","type_text","press_key","scroll_screen","drag_screen"]
# Everything else is refused, so no Windows key, Alt or Ctrl+Esc combination can be sent. Paste is left out
# because the approval could not show what is on the clipboard. core/desktop-input.ps1 knows the same names.
const KEYS = ["enter","tab","shift+tab","escape","backspace","delete","space","up","down","left","right","home","end","pageup","pagedown",
	"ctrl+a","ctrl+c","ctrl+f","ctrl+s","ctrl+y","ctrl+z"]
const MAX_TYPE = 200
const PICTURE_SIDE = 1280
static var wait_ms = 15000     # how long the player has to bring the window forward
static var settle_ms = 1500    # how long it must stay there
static var fake = null         # tests: stands in for the screen, the focus and the helper process
static var held_until = 0      # approvals are ignored while input may be in flight

static func screen_size():
	return fake.screen_size() if fake else DisplayServer.screen_get_size(DisplayServer.get_primary_screen())

static func grab():
	# shortcut: only the main screen is seen and clicked; other monitors need virtual-desktop coordinates.
	return fake.grab() if fake else DisplayServer.screen_get_image(DisplayServer.get_primary_screen())

static func game_focused():
	return fake.game_focused() if fake else DisplayServer.window_is_focused()

## A headless game has no screen of its own, and a console takes approvals in a terminal that typed text could reach.
static func supported():
	return fake!=null or (OS.get_name()=="Windows" and DisplayServer.get_name()!="headless")

static func input_busy():
	return Time.get_ticks_msec()<held_until

static func shown(text,limit):
	if not text is String or text=="" or text.length()>limit: return false
	return RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]").search(text)==null

static func whole(value,below):
	return (value is int or value is float) and value==floorf(value) and value>=0 and value<below

static func picture_size(screen):
	var scale = minf(1.0,float(PICTURE_SIDE)/maxi(screen.x,screen.y))
	return Vector2i(maxi(1,roundi(screen.x*scale)),maxi(1,roundi(screen.y*scale)))

## Exactly what would be done, or {error}.
static func plan(tool,args,cfg):
	if tool=="look_at_screen":
		var question = str(args.get("question","")).strip_edges()
		if not shown(question,300): return {"error":"Ask a question about the screen, on one line of up to 300 characters."}
		return {"action":"look","question":question,"provider":str(cfg.get("provider","")),"model":str(cfg.get("model","")),"base_url":str(cfg.get("base_url",""))}
	var window = args.get("window")
	if not shown(window,80) or window.strip_edges().length()<3:
		return {"error":"window is 3 to 80 characters of the title of the window this is meant for."}
	if tool in ["click_screen","scroll_screen","drag_screen"]:
		var screen = screen_size()
		var x = args.get("x")
		var y = args.get("y")
		if screen.x<=0 or screen.y<=0 or not whole(x,screen.x) or not whole(y,screen.y):
			return {"error":"x and y are whole screen pixels on the main screen, which is %d by %d." % [screen.x,screen.y]}
		var at = {"window":window,"x":int(x),"y":int(y),"screen_w":screen.x,"screen_h":screen.y}
		if tool=="click_screen":
			var button = args.get("button","left")
			if not button is String or button not in ["left","right","double"]: return {"error":"button is left, right or double."}
			return at.merged({"action":"click","button":button})
		if tool=="scroll_screen":
			var direction = args.get("direction")
			var notches = args.get("notches",3)
			if not direction is String or direction not in ["up","down","left","right"] or not whole(notches,11) or notches<1:
				return {"error":"direction is up, down, left or right, and notches is 1 to 10."}
			return at.merged({"action":"scroll","direction":direction,"notches":int(notches)})
		var to_x = args.get("to_x")
		var to_y = args.get("to_y")
		if not whole(to_x,screen.x) or not whole(to_y,screen.y): return {"error":"to_x and to_y are whole screen pixels on the main screen."}
		return at.merged({"action":"drag","to_x":int(to_x),"to_y":int(to_y)})
	if tool=="type_text":
		var text = args.get("text")
		if not shown(text,MAX_TYPE): return {"error":"text is one line of 1 to %d characters, without tabs or hidden characters. Use press_key for Enter or Tab." % MAX_TYPE}
		return {"action":"type","window":window,"text":text}
	if tool=="press_key":
		var key = str(args.get("key","")).to_lower()
		if key not in KEYS: return {"error":"That key is not allowed. Allowed: "+", ".join(PackedStringArray(KEYS))+"."}
		return {"action":"key","window":window,"key":key}
	return {"error":"Unknown desktop action."}

## The approval card: at most 5 line breaks.
static func preview(plan):
	if plan.action=="look":
		var base = plan.base_url if plan.base_url!="" else str(Provider.PROFILES.get(plan.provider,{}).get("base",""))
		return "A picture of your WHOLE main screen is sent to the model provider: %s, %s (%s).\nEverything visible goes with it: other apps, messages, notifications, anything private.\nAfter Y, leave Alderwick within %d seconds. The picture is taken once it is no longer in front.\nQuestion: %s" % [
			plan.provider,plan.model,Web.parse_url(base).get("host","address unknown"),wait_ms/1000,plan.question]
	var act = ""
	match plan.action:
		"click": act = "One %s click at %d, %d on your main screen (%d by %d). Not under Alderwick's window." % [plan.button,plan.x,plan.y,plan.screen_w,plan.screen_h]
		"scroll": act = "Scroll %s %d notches at %d, %d on your main screen (%d by %d)." % [plan.direction,plan.notches,plan.x,plan.y,plan.screen_w,plan.screen_h]
		"drag": act = "Drag with the left button from %d, %d to %d, %d on your main screen (%d by %d). This can move or drop things." % [plan.x,plan.y,plan.to_x,plan.to_y,plan.screen_w,plan.screen_h]
		"type": act = "Type exactly these %d characters, between the quotes:\n\"%s\"" % [plan.text.length(),plan.text]
		"key": act = "Press once: %s" % plan.key
	return "%s\nOnly while the window in front has \"%s\" in its title.\nAfter Y, switch to it within %d seconds. Minimize Alderwick if it covers the target.\nTo stop: come back to Alderwick and press C. Y is ignored until this ends." % [act,plan.window,wait_ms/1000]

## The command for core/run-command.js. The values travel as base64, so none of them can become PowerShell code.
static func command(core_folder,plan):
	var spec = plan.merged({"game":OS.get_process_id(),"wait_ms":wait_ms,"settle_ms":settle_ms,
		"script":core_folder.path_join("desktop-input.ps1"),"guard":core_folder.path_join("desktop-guard.ps1")})
	return "$a = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('%s')) | ConvertFrom-Json; & ([ScriptBlock]::Create((Get-Content -Raw -Encoding UTF8 -LiteralPath $a.script))) $a" % Marshalls.utf8_to_base64(JSON.stringify(spec))

static func start(plan,core_folder,folder,cfg,secrets):
	if plan.action=="look": return Look.new(cfg,plan.question,secrets)
	if input_busy(): return "Another desktop action is still in progress."
	return Act.new(core_folder,command(core_folder,plan),folder)

## Waits for the player to leave Alderwick, takes one picture, and asks the model about it in a separate call.
class Look:
	var cfg
	var question
	var secrets
	var analysis
	var done = false
	var result = ""
	var tokens_in = 0
	var tokens_out = 0
	var started = Time.get_ticks_msec()
	var away = 0

	func _init(c,q,hidden):
		cfg = c
		question = q
		secrets = hidden

	func step():
		if done: return
		if analysis:
			analysis.step()
			if analysis.done: collect()
			return
		var now = Time.get_ticks_msec()
		if Self.game_focused():
			away = 0
			if now-started>=Self.wait_ms: finish("No picture was taken or sent: Alderwick stayed in front.")
			return
		if away==0: away = now
		if now-away<Self.settle_ms: return
		var picture = Self.grab()
		if not picture is Image or picture.is_empty(): return finish("The screen could not be captured. Nothing was sent.")
		var screen = picture.get_size()
		var size = Self.picture_size(screen)
		picture.convert(Image.FORMAT_RGB8)
		if size!=screen: picture.resize(size.x,size.y,Image.INTERPOLATE_LANCZOS)
		var bytes = PackedByteArray()
		for quality in [0.8,0.5,0.25]:
			bytes = picture.save_jpg_to_buffer(quality)
			if bytes.size()<=Analysis.MAX_BYTES: break
		if bytes.is_empty() or bytes.size()>Analysis.MAX_BYTES: return finish("The picture was too large to send. Nothing was sent.")
		var asked = "This is a screenshot, %d by %d pixels. The real screen is %d by %d. Give any position as x,y in real screen pixels, and quote window titles exactly. Question: %s" % [size.x,size.y,screen.x,screen.y,question]
		analysis = Analysis.new(cfg,asked,{"mime":"image/jpeg","data":Marshalls.raw_to_base64(bytes)})
		if analysis.done: collect()

	func collect():
		var text = analysis.result
		for secret in secrets:
			if secret.length()>=6: text = text.replace(secret,"[redacted]")
		tokens_in = analysis.tokens_in
		tokens_out = analysis.tokens_out
		finish(text)

	func finish(text):
		done = true
		result = text

	func cancel():
		if analysis: analysis.cancel()
		finish("Looking at the screen was cancelled.")

## One run of the input helper. Cancelling closes its pipes, which makes run-command.js stop it.
class Act:
	var job
	var done = false
	var result = ""

	func _init(core_folder,script,folder):
		Self.held_until = Time.get_ticks_msec()+int(Shell.time_limit_ms)+20000
		job = Self.fake.run(script) if Self.fake else Shell.new(core_folder,script,folder,[])

	func step():
		if done: return
		job.step()
		if not job.done: return
		var found = RegEx.create_from_string("(?m)^DESKTOP: (.*?)\\r?$").search(str(job.result))
		var line = found.get_string(1) if found else ""
		if line=="SENT": finish("The input was sent. Its effect is not known: look at the screen again to check.")
		elif line.begins_with("REFUSED") or line.begins_with("PARTIAL"): finish(line)
		else: finish("The input helper did not report success. Some or all of the input may have been sent.")

	func finish(text):
		done = true
		result = text
		# A moment more, so that anything still queued cannot answer the next card.
		Self.held_until = Time.get_ticks_msec()+700

	func cancel():
		if done: return
		job.cancel()
		finish("The desktop action was cancelled. Some of the input may have been sent.")
