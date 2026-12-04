extends Control
## Title, pause and settings menus, plus persistent settings in user://settings.cfg.
## Every screen is a list: a primary action, labelled groups, keycap hints at the right edge, one focus
## (mouse hover and keyboard focus share it), Esc to go back one level.
const SETTINGS_PATH = "user://settings.cfg"
const QUALITY = ["Ultra","High","Medium","Low"]
const WINDOW = ["Windowed","Fullscreen"]
const FPS = [60,120,144,0]
const ROWS = [
	["window","Display mode","list",WINDOW],
	["quality","Graphics quality","list",QUALITY],
	["render","Render scale","range",[50,100,5,"%"]],
	["fps","Frame cap","list",["60 FPS","120 FPS","144 FPS","Unlimited"]],
	["vsync","VSync","list",["Off","On"]],
	["sens","Mouse sensitivity","range",[2,30,1,"x0.1"]],
	["fov","Field of view","range",[55,100,1,"°"]],
	["bob","Head bob","list",["Off","On"]],
	["master","Master volume","range",[0,100,10,"%"]],
	["music","Music volume","range",[0,100,10,"%"]],
	["sfx","Effects volume","range",[0,100,10,"%"]],
	["starnet","Alderwick Core","list",["Off","On"]],
	["alerts","Alert me when away","list",["Off","On"]],
	["quiet","Quiet for 1 hour","list",["Off","1 hour"]]]
const SETTING_GROUPS = [["Display",0,5],["Movement",5,8],["Audio",8,11],["Core",11,14]]
const AI_TAB = "AI connection"
const ROW_NOTES = {"alerts":"Flashes the taskbar and chimes when a task needs you, finishes or fails while this window is in the background.","starnet":"Runs the Node relay that connects residents to their tools. Off leaves only the native connection."}
const INK = Color("f2fbff")
const BODY = Color("d5e9f0")
const MUTED = Color("8fb0bd")
const CYAN = Color("5ef2ff")
const TEAL = Color("7aebe1")
const EDGE = Color("2d5a68")
const PANEL = Color("0c1820f7")
const FOCUS_START = {"title":"play","pause":"resume","settings":"tabs","ai":"tabs"}
const FADE = 0.16
var town
var state = ""
var back_to = "title"
var hover = ""
var settings_group = 0
var budget_view = false
var hits = []
var tracks = {}            # range setting key -> the rectangle of its slider track
var dragging = ""
var opened_at = 0
var toast = ""
var toast_time = 0.0
var saved_speed = 1.0
const ModelList = preload("res://model_list.gd")
const HELP = {"openrouter":"One key reaches many models from many makers.","openai":"GPT models. Key from platform.openai.com.","anthropic":"Claude models. Key from console.anthropic.com.",
	"gemini":"Google Gemini. Key from aistudio.google.com.","xai":"Grok models. Key from console.x.ai.","mistral":"Mistral models. Key from console.mistral.ai.","groq":"Fast open models. Key from console.groq.com.",
	"deepseek":"DeepSeek models. Key from platform.deepseek.com.","together":"Open models. Key from api.together.ai.","fireworks":"Open models. Key from fireworks.ai.","perplexity":"Search-grounded models. Key from perplexity.ai/settings/api.",
	"cerebras":"Very fast open models. Key from cloud.cerebras.ai.","moonshot":"Kimi models through the Moonshot API. Key from platform.moonshot.ai.","ollama":"Free, runs on this PC. Start Ollama first, then list its models.",
	"custom":"Any OpenAI-style server: llama.cpp, LM Studio, vLLM. Enter its address."}
var lister = null           # a model-list request in progress
var ai_models = []          # model ids the account can use
var model_pick = 0
var model_picking = false
var model_note = ""
var ai_edit = {}        # key / model / base_url LineEdits on the AI setup page
var ai_provider = 0
var ai_engine = "core"
var s = {"window":0,"quality":0,"render":100,"fps":0,"vsync":0,"sens":10,"fov":72,"bob":1,"master":80,"music":55,"sfx":80,"starnet":1,"alerts":1,"quiet":0,"quiet_until":0,"walking_menu":0,"walking_progress":1,"walking_crew":1,"launcher":1}

func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["key","model","base_url","fallback"]:
		var e = LineEdit.new()
		e.visible = false
		e.secret = k=="key"
		e.placeholder_text = {"key":"API key (stored encrypted on this PC)","model":"Model, e.g. anthropic/claude-sonnet-4.5 or gpt-5","base_url":"Optional: server URL for Ollama / llama.cpp / custom","fallback":"Optional: model to use if the main one is unavailable"}[k]
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color("0a141a")
		sb.border_color = Color("3d6c7a")
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(7)
		sb.content_margin_left = 12
		e.add_theme_stylebox_override("normal",sb)
		var focused = sb.duplicate()
		focused.border_color = CYAN
		e.add_theme_stylebox_override("focus",focused)
		e.add_theme_color_override("font_color",Color("eaf9ff"))
		e.add_theme_color_override("font_placeholder_color",Color("7f9faa"))
		e.add_theme_font_size_override("font_size",15)
		add_child(e)
		ai_edit[k] = e

func open_ai():
	budget_view = false
	var sn = town.starnet
	ai_provider = 0
	for i in sn.PROVIDERS.size():
		if sn.PROVIDERS[i][0]==sn.ai.provider: ai_provider = i
	for k in ai_edit: ai_edit[k].text = sn.ai.get(k,"")
	ai_engine = sn.ai.get("engine","core")
	lister = null
	ai_models = []
	model_picking = false
	model_note = ""
	go("ai")

## Moves to another menu page and restarts its short fade-in; focus starts on the page's main item.
func go(next):
	state = next
	opened_at = Time.get_ticks_msec()
	hover = FOCUS_START.get(next,"")
	queue_redraw()

# While typing in an AI setup field, keys belong to that field (Esc still leaves the page).
func wants_gui(e):
	if state!="ai": return false
	if e is InputEventKey and e.keycode==KEY_ESCAPE: return false
	for k in ai_edit:
		if not ai_edit[k].visible: continue
		if ai_edit[k].has_focus() and e is InputEventKey: return true
		if e is InputEventMouseButton and ai_edit[k].get_global_rect().has_point(e.position): return true
	return false

func _process(dt):
	if toast_time>0: toast_time -= dt
	if state!="" or toast_time>0: queue_redraw()
	modulate.a = clampf((Time.get_ticks_msec()-opened_at)/(FADE*1000.0),0.0,1.0) if state!="" else 1.0
	if state=="title": town.explorer.yaw += dt*0.045
	if lister!=null:
		lister.step()
		if lister.done:
			model_note = lister.message
			ai_models = lister.models
			model_picking = not ai_models.is_empty()
			model_pick = maxi(0,ai_models.find(ai_edit.model.text))
			lister = null
		queue_redraw()

# ---------- settings ----------
func load_settings():
	var cfg = ConfigFile.new()
	if cfg.load(SETTINGS_PATH)!=OK: return
	var older = not cfg.has_section_key("settings","launcher")   # saved before the Town menu became a launcher: start it closed
	for k in s: s[k] = int(cfg.get_value("settings",k,s[k]))
	if older: s.walking_menu = 0
	s.starnet = mini(s.starnet,1)

func save_settings():
	var cfg = ConfigFile.new()
	for k in s: cfg.set_value("settings",k,s[k])
	cfg.save(SETTINGS_PATH)

func apply_display_mode():
	var current = DisplayServer.window_get_mode()
	if s.window==1:
		if current not in [DisplayServer.WINDOW_MODE_FULLSCREEN,DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif current in [DisplayServer.WINDOW_MODE_FULLSCREEN,DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]:
		# Windows maximizes inside the work area, keeping the taskbar clear.
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)

func apply():
	var w = town.w
	if not town.get_tree().root.get_meta("headless_test",false):
		apply_display_mode()
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if s.vsync==1 else DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = FPS[s.fps]
	var q = s.quality
	w.quality = q
	w.env.ssil_enabled = RenderingServer.get_current_rendering_method()=="forward_plus" and q==0
	w.env.ssao_enabled = RenderingServer.get_current_rendering_method()=="forward_plus" and q<=2
	w.env.ssr_enabled = RenderingServer.get_current_rendering_method()=="forward_plus" and q<=1
	RenderingServer.directional_shadow_atlas_set_size([8192,8192,4096,2048][q],true)
	RenderingServer.directional_soft_shadow_filter_set_quality([RenderingServer.SHADOW_QUALITY_SOFT_ULTRA,RenderingServer.SHADOW_QUALITY_SOFT_HIGH,RenderingServer.SHADOW_QUALITY_SOFT_LOW,RenderingServer.SHADOW_QUALITY_HARD][q])
	town.explorer.apply_env()
	town.render_scale = s.render/100.0
	town.explorer.sensitivity = 0.003*s.sens/10.0
	town.explorer.fov = s.fov
	town.explorer.bob_enabled = s.bob==1
	if town.explorer.mode==town.explorer.View.EYES: w.camera.fov = s.fov
	for bus in [["Master",s.master],["Music",s.music],["SFX",s.sfx]]:
		var i = AudioServer.get_bus_index(bus[0])
		if i>=0:
			AudioServer.set_bus_volume_db(i,linear_to_db(maxf(bus[1]/100.0,0.0001)))
			AudioServer.set_bus_mute(i,bus[1]==0)
	if town.starnet: town.starnet.set_mode(s.starnet)
	town.layout()

# ---------- open / close ----------
func open(which):
	if state=="":
		saved_speed = town.w.speed if town.w.speed>0 else 1.0
		town.w.speed = 0.0
	go(which)
	town.explorer.active = false
	town.explorer.release_mouse()
	town.w.factory.build_mode = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	if town.audio: town.audio.ui("open")
	queue_redraw()

func close():
	state = ""
	if town.setup_resume:
		town.setup_resume = false
		town.call_deferred("open_setup")
	town.w.speed = saved_speed
	town.explorer.active = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if town.audio: town.audio.ui("close")
	town.layout()
	queue_redraw()

func say(text):
	toast = text
	toast_time = 2.2

# ---------- input ----------
## What keyboard focus is on: every control of one settings row, and all the tabs, share one stop.
func stop_of(id):
	var bits = id.split(":")
	if id=="tabs" or id=="ai" or bits[0]=="group": return "tabs"
	if bits.size()>1 and bits[0] in ["row","set","pick","slide"]: return "row:"+bits[1]
	return id

func stops():
	var out = []
	for item in hits:
		var stop = stop_of(item[1])
		if not out.has(stop): out.append(stop)
	return out

func move_focus(backwards):
	var list = stops()
	if list.is_empty(): return
	var index = list.find(stop_of(hover))
	hover = list[posmod(index+(-1 if backwards else 1),list.size())] if index>=0 else list[-1 if backwards else 0]

## Left and right: change tab when the tabs have focus, otherwise nudge the focused setting.
func nudge(direction):
	var stop = stop_of(hover)
	if stop=="tabs":
		var tab = clampi((SETTING_GROUPS.size() if state=="ai" else settings_group)+direction,0,SETTING_GROUPS.size())
		if tab==SETTING_GROUPS.size(): activate("ai")
		else: activate("group:%d" % tab)
		hover = "tabs"
	elif stop.begins_with("row:"): change(stop.get_slice(":",1),direction)

func handle(e):
	if e is InputEventMouseMotion:
		if dragging!="": slide(dragging,e.position.x)
		var h = hit(e.position)
		if h!=hover and h!="" and town.audio: town.audio.ui("hover")
		if h!="": hover = h
	if e is InputEventMouseButton and e.button_index==MOUSE_BUTTON_LEFT:
		if not e.pressed: dragging = ""
		else:
			var id = hit(e.position)
			if id.begins_with("slide:"):
				dragging = id.get_slice(":",1)
				slide(dragging,e.position.x)
			elif id!="": activate(id)
	if e is InputEventKey and e.pressed and not e.echo:
		var key = e.keycode
		if state=="ai" and model_picking and key in [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_ESCAPE]:
			if key==KEY_UP: model_pick = maxi(0,model_pick-1)
			elif key==KEY_DOWN: model_pick = mini(ai_models.size()-1,model_pick+1)
			elif key==KEY_ESCAPE: model_picking = false
			else: activate("model:%d" % model_pick)
		elif key==KEY_ESCAPE:
			if state in ["settings","ai"]: activate("back")
			elif state=="pause": activate("resume")
		elif key in [KEY_TAB,KEY_DOWN,KEY_UP]: move_focus(key==KEY_UP or (key==KEY_TAB and e.shift_pressed))
		elif key in [KEY_LEFT,KEY_RIGHT] and state in ["settings","ai"]: nudge(-1 if key==KEY_LEFT else 1)
		elif key in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE]:
			var stop = stop_of(hover)
			if stop.begins_with("row:"): change(stop.get_slice(":",1),1)
			elif state=="title" and not hits.any(func(item): return item[1]==hover): activate("play")
			elif stops().has(stop) and stop!="tabs": activate(hover)
		elif state in ["title","pause"] and key==KEY_C: activate("chat")
		elif state in ["title","pause"] and key==KEY_M: activate("desk")
		elif state=="pause" and key==KEY_Q: activate("quests")
	queue_redraw()

func hit(p):
	for j in range(hits.size()-1,-1,-1):
		if hits[j][0].has_point(p): return hits[j][1]
	return ""

func activate(id):
	if town.audio: town.audio.ui("click")
	match id:
		"chat","quests","desk":
			close()
			match id:
				"chat": town.town_chat.open(-1)
				"quests": town.screens.quests.open()
				"desk": town.change_view(town.explorer.View.ATLAS)
		"play","resume":
			close()
			if id=="play":
				town.maybe_open_setup()
				if not town.reader_body.visible: town.screens.home.open()
		"settings":
			back_to = state
			go("settings")
		"back":
			if back_to=="close": close()
			else: go(back_to)
		"ai": if state!="ai": open_ai()
		"ai_models":
			var sn = town.starnet
			lister = ModelList.new({"provider":sn.PROVIDERS[ai_provider][0],"key":ai_edit.key.text,"base_url":ai_edit.base_url.text})
			ai_models = []
			model_picking = false
			model_note = "Checking the connection…"
		"ai_type": model_picking = false
		"ai_connection": budget_view = false
		"ai_budget": budget_view = true
		"models_prev": model_pick = maxi(0,model_pick-8)
		"models_next": model_pick = mini(ai_models.size()-1,model_pick+8)
		"ai_save":
			town.starnet.save_ai({"provider":town.starnet.PROVIDERS[ai_provider][0],"key":ai_edit.key.text,"model":ai_edit.model.text,"base_url":ai_edit.base_url.text,"fallback":ai_edit.fallback.text,"engine":ai_engine})
			say("AI setup saved" + (" and sent to Alderwick Core" if town.starnet.connected() else ""))
		"cap_run_-","cap_run_+","cap_resident_day_-","cap_resident_day_+","cap_town_day_-","cap_town_day_+",\
		"cap_perRun_-","cap_perRun_+","cap_perAgent_-","cap_perAgent_+","cap_perDay_-","cap_perDay_+","cap_global_-","cap_global_+":
			var key = id.substr(4,id.length()-6)
			var message = town.starnet.adjust_budget_cap(key,1 if id.ends_with("+") else -1)
			if message!="": say(message)
		"ai_engine":
			ai_engine = "native" if ai_engine=="core" else "core"
		"engine:core","engine:native": ai_engine = id.get_slice(":",1)
		"ai_prev": ai_provider = posmod(ai_provider-1,town.starnet.PROVIDERS.size())
		"ai_next": ai_provider = posmod(ai_provider+1,town.starnet.PROVIDERS.size())
		"save":
			town.w.save_game()
			say("Game saved")
		"title": go("title")
		"quit":
			town.w.save_game()
			town.get_tree().quit()
		_:
			if id.begins_with("group:"):
				settings_group = int(id.get_slice(":",1))
				if state=="ai": go("settings")
				hover = "tabs"
			elif id.begins_with("pick:"):
				var bits = id.split(":")
				change(bits[1],int(bits[2])-int(s[bits[1]]))
			elif id.begins_with("model:"):
				var chosen = int(id.get_slice(":",1))
				if chosen>=0 and chosen<ai_models.size():
					ai_edit.model.text = ai_models[chosen]
					model_note = "Model set to %s. Press Save to keep it." % ai_models[chosen]
				model_picking = false
			elif id.begins_with("set:"):
				var bits = id.split(":")
				change(bits[1],int(bits[2]))
	queue_redraw()

func change(key,step):
	if key=="quiet":   # mutes alerts (not the title count) until a saved time
		s.quiet_until = int(Time.get_unix_time_from_system())+3600 if step>0 else 0
		save_settings()
		return
	for row in ROWS:
		if row[0]!=key: continue
		if row[2]=="list": s[key] = posmod(s[key]+step,row[3].size())
		else: s[key] = clampi(s[key]+step*row[3][2],row[3][0],row[3][1])
	apply()
	save_settings()

## Puts a range setting where the mouse is on its slider track.
func slide(key,x):
	if not tracks.has(key): return
	for row in ROWS:
		if row[0]!=key or row[2]!="range": continue
		var steps = row[3][2]
		var fraction = clampf((x-tracks[key].position.x)/tracks[key].size.x,0.0,1.0)
		var value = clampi(row[3][0]+roundi((row[3][1]-row[3][0])*fraction/steps)*steps,row[3][0],row[3][1])
		if value!=s[key]:
			s[key] = value
			apply()
			save_settings()

func setting_value(row):
	var v = s[row[0]]
	if row[2]=="list": return row[3][v]
	return "%.1fx" % (v/10.0) if row[0]=="sens" else "%d%s" % [v,row[3][3]]

# ---------- drawing pieces ----------
func box(r,fill,radius=8,edge=Color(0,0,0,0)):
	var sb = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	if edge.a>0:
		sb.border_color = edge
		sb.set_border_width_all(1)
	draw_style_box(sb,r)

## A point size that stays at least `floor_px` on the real screen, whatever the window scale.
func px(points,floor_px=14):
	var scale = maxf(get_viewport().get_final_transform().get_scale().x,0.01)
	return maxi(town.fs(points),ceili(floor_px/scale))

func text(x,y,t,size,color,font=null,width=-1):
	draw_string(font if font else town.sans,Vector2(x,y),t,HORIZONTAL_ALIGNMENT_LEFT,width,town.fs(size),color)

func text_width(t,size,font=null):
	return (font if font else town.sans).get_string_size(t,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(size)).x

## A small key label with its right edge at x. Returns its width.
func keycap(x,cy,label,lit=false):
	var size = px(11,12)
	var w = maxf(26.0,town.bold.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x+14)
	var r = Rect2(x-w,cy-size*0.9,w,size*1.8)
	box(r,Color("1b6b73") if lit else Color("142a34"),5,Color("86e4d7") if lit else Color("46727e"))
	draw_string(town.bold,Vector2(r.position.x+7,cy+size*0.36),label,HORIZONTAL_ALIGNMENT_LEFT,-1,size,Color("e4f7fb") if lit else Color("c8e2ea"))
	return w

## A section label with a hairline running out to the right.
func section(x,y,w,title):
	var size = px(13,13)
	text(x,y+12,title,size,TEAL,town.mono)
	var tw = text_width(title,size,town.mono)
	draw_line(Vector2(x+tw+12,y+size*0.5+2),Vector2(x+w,y+size*0.5+2),Color("24434f"),1)

## One menu row: kind "primary" is filled, "danger" turns red on focus; every row shows a left accent bar when focused.
func item(r,title,id,hint="",kind=""):
	var on = hover==id
	var danger = kind=="danger"
	if kind=="primary":
		box(r,Color("2c8790") if on else Color("22636b"),9,Color("9df1e6") if on else Color("5fc9c0"))
	elif kind=="ghost":
		box(r,Color("163744f0") if on else Color("0f2029"),8,CYAN if on else EDGE)
	elif kind=="secondary":
		box(r,Color("2a5562") if on else Color("1d3f4b"),9,CYAN if on else Color("4f8794"))
	elif on:
		box(r,Color("3a1f24e0") if danger else Color("163744f0"),8)
		box(Rect2(r.position.x,r.position.y+8,3,r.size.y-16),Color("ff8a7a") if danger else CYAN,2)
	else: box(r,Color(0.09,0.19,0.24,0.5),8)   # a faint resting row, so its key badge sits inside something
	var color = INK if kind in ["primary","ghost","secondary"] or on else BODY
	if danger and on: color = Color("ffb3a7")   # red only while focused
	var size = px(18 if kind=="primary" else 17)
	var font = town.bold if kind in ["primary","secondary"] else town.sans
	var tx = r.get_center().x-text_width(title,size,font)/2 if kind=="secondary" else r.position.x+20
	draw_string(font,Vector2(tx,r.get_center().y+size*0.34),title,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color)
	if hint!="": keycap(r.end.x-14,r.get_center().y,hint,kind=="primary")
	hits.append([r,id])

## A small ‹ value › control. A fraction between 0 and 1 also draws a slider track.
func stepper(x,y,width,value,minus,plus,fraction=-1.0,key=""):
	for b in [[Rect2(x,y,30,30),"‹",minus],[Rect2(x+width-30,y,30,30),"›",plus]]:
		box(b[0],Color("23505c") if hover==b[2] else Color("122630"),7,Color("5ef2ff") if hover==b[2] else EDGE)
		text(b[0].position.x+10,b[0].position.y+22,b[1],18,CYAN,town.bold)
		hits.append([b[0],b[2]])
	var inner = Rect2(x+38,y,width-76,30)
	if fraction>=0.0:
		var track = Rect2(inner.position.x,y+13,inner.size.x-72,4)
		draw_rect(track,Color("26424f"))
		draw_rect(Rect2(track.position,Vector2(track.size.x*fraction,4)),CYAN)
		draw_circle(Vector2(track.position.x+track.size.x*fraction,y+15),7,INK)
		tracks[key] = track
		hits.append([Rect2(track.position.x-8,y,track.size.x+16,30),"slide:"+key])
		text(inner.end.x-36-text_width(value,15,town.bold)/2,y+21,value,15,INK,town.bold)
	else:
		text(inner.get_center().x-text_width(value,15,town.bold)/2,y+21,value,15,INK,town.bold)

## Joined buttons, one per option, the chosen one filled.
func segments(right,y,options,chosen,prefix,height=32,ids=[]):
	var widths = options.map(func(o): return text_width(o,14,town.bold)+30)
	var total = 0.0
	for w in widths: total += w
	var x = right-total
	box(Rect2(x-3,y-3,total+6,height+6),Color("0a141a"),9,EDGE)
	for i in options.size():
		var r = Rect2(x,y,widths[i],height)
		var id = ids[i] if not ids.is_empty() else prefix+str(i)
		if i==chosen: box(r,Color("1f7f8e"),7,Color("86e4d7"))
		elif hover==id: box(r,Color("1d3a46"),7)
		text(x+(widths[i]-text_width(options[i],14,town.bold))/2,y+height*0.68,options[i],14,INK if i==chosen or hover==id else Color("b4d0da"),town.bold)
		hits.append([r,id])
		x += widths[i]

func modal(vs,width,height,dim=0.82):
	draw_rect(Rect2(Vector2.ZERO,vs),Color(0.0,0.02,0.04,dim))
	var r = Rect2(vs.x/2-width/2,vs.y/2-height/2,width,height)
	box(r,PANEL,14,EDGE)
	return r

# ---------- screens ----------
func _draw():
	hits.clear()
	for k in ai_edit: ai_edit[k].visible = state=="ai" and not model_picking and not budget_view
	if state=="":
		if toast_time>0: toast_box()
		return
	var vs = size
	match state:
		"title": draw_title(vs)
		"pause": draw_pause(vs)
		"settings": draw_settings(vs)
		"ai": draw_ai(vs)
	if toast_time>0: toast_box()

func draw_title(vs):
	var width = clampf(vs.x*0.25,340,400)
	# A scrim over the left 55% of the screen, strong behind the rows and easing out into the scene.
	var top = PackedVector2Array()
	var bottom = PackedVector2Array()
	var shade = PackedColorArray()
	for i in 13:
		var f = i/12.0
		top.append(Vector2(vs.x*0.55*f,0))
		bottom.append(Vector2(vs.x*0.55*f,vs.y))
		shade.append(Color(0.01,0.05,0.08,0.93*pow(1.0-f,1.5)))
	bottom.reverse()
	var back = shade.duplicate()
	back.reverse()
	top.append_array(bottom)
	shade.append_array(back)
	draw_polygon(top,shade)
	var x = 72.0
	var y = clampf(vs.y*0.18,60,200)
	draw_line(Vector2(x,y),Vector2(x+70,y),CYAN,3)
	text(x,y+66,"ALDERWICK",64,Color("eaf9ff"),town.serif)
	text(x+4,y+100,"AGENT TOWN  ·  ORCHESTRATION SIMULATOR",15,TEAL,town.mono)
	y += 150
	section(x,y,width,"PLAY")
	item(Rect2(x,y+26,width,54),"Enter Alderwick","play","Enter","primary")
	y += 106
	section(x,y,width,"TOWN")
	item(Rect2(x,y+26,width,42),"Town chat","chat","C")
	item(Rect2(x,y+70,width,42),"Town map","desk","M")
	y += 138
	section(x,y,width,"SYSTEM")
	item(Rect2(x,y+26,width,42),"Settings","settings")
	var quit = Rect2(x,vs.y-132,width,42)
	draw_line(Vector2(x,quit.position.y-12),Vector2(x+width,quit.position.y-12),Color("24434f"),1)
	item(quit,"Quit","quit","","danger")
	text(x,vs.y-48,"%d residents  ·  Hall of Orchestration  ·  Alderwick Works" % town.w.agents.size(),px(13,13),Color("a9c6d1"),town.mono)

func draw_pause(vs):
	var r = modal(vs,440,minf(vs.y-40,590),0.7)
	var x = r.position.x+32
	var w = r.size.x-64
	text(x,r.position.y+60,"PAUSED",30,Color("eaf9ff"),town.serif)
	text(x+2,r.position.y+86,"Day %d  ·  %s" % [1+int((540+town.w.seconds*1.7)/1440),town.time_text(town.w.seconds)],13,TEAL,town.mono)
	var y = r.position.y+110
	item(Rect2(x,y,w,52),"Return to town","resume","Esc","primary")
	y += 72
	section(x,y,w,"TOWN")
	item(Rect2(x,y+24,w,40),"Town chat","chat","C")
	item(Rect2(x,y+66,w,40),"Quest log","quests","Q")
	item(Rect2(x,y+108,w,40),"Town map","desk","M")
	y += 168
	section(x,y,w,"GAME")
	item(Rect2(x,y+24,w,40),"Settings","settings")
	item(Rect2(x,y+66,w,40),"Save game","save")
	item(Rect2(x,y+108,w,40),"Main menu","title")
	var quit = Rect2(x,r.end.y-70,w,42)
	draw_line(Vector2(x,quit.position.y-10),Vector2(x+w,quit.position.y-10),Color("24434f"),1)
	item(quit,"Save & quit","quit","","danger")

## The Settings page frame: title, tab strip (the AI connection is the last tab) and the Back button. Returns the panel.
func settings_frame(vs,active):
	var r = modal(vs,minf(800,vs.x-60),minf(640,vs.y-40))
	var x = r.position.x+36
	text(x,r.position.y+58,"Settings",30,Color("eaf9ff"),town.serif)
	text(x+2,r.position.y+82,"Changes apply instantly and are saved.",13,MUTED,town.mono)
	var names = SETTING_GROUPS.map(func(g): return g[0])
	names.append(AI_TAB)
	var tab_x = x
	for i in names.size():
		var id = "ai" if i==SETTING_GROUPS.size() else "group:%d" % i
		var tab = Rect2(tab_x,r.position.y+100,text_width(names[i],16,town.bold)+36,40)
		var lit = i==active
		var on = hover==id or (hover=="tabs" and lit)
		if on: box(tab,Color("163744f0"),8)
		text(tab.position.x+18,tab.position.y+26,names[i],16,CYAN if lit else (INK if on else BODY),town.bold)
		if lit: draw_rect(Rect2(tab.position.x+10,tab.end.y-3,tab.size.x-20,3),CYAN)
		hits.append([tab,id])
		tab_x += tab.size.x+4
	draw_line(Vector2(r.position.x+28,r.position.y+141),Vector2(r.end.x-28,r.position.y+141),Color("24434f"),1)
	return r

## The Back button, drawn last so it is the last stop of the keyboard focus.
func footer_back(r,kind):
	item(Rect2(r.position.x+36,r.end.y-72,170,44),"Back","back","Esc",kind)

func draw_settings(vs):
	tracks.clear()
	var r = settings_frame(vs,settings_group)
	var group = SETTING_GROUPS[settings_group]
	var y = r.position.y+158
	for i in range(group[1],group[2]):
		var row = ROWS[i]
		var key = row[0]
		var note = ROW_NOTES.get(key,"")
		var line = Rect2(r.position.x+24,y,r.size.x-48,60 if note!="" else 46)
		hits.append([line,"row:"+key])
		var focused = stop_of(hover)=="row:"+key
		if focused:
			box(line,Color("12303bf0"),8)
			box(Rect2(line.position.x,line.position.y+8,3,line.size.y-16),CYAN,2)
		text(line.position.x+20,line.position.y+29 if note=="" else line.position.y+25,row[1],16,INK if focused else BODY)
		if note!="": text(line.position.x+20,line.position.y+47,note,13,MUTED,town.sans,line.size.x-40)
		var right = line.end.x-16
		var cy = line.position.y+(line.size.y-30)/2 if note=="" else line.position.y+15
		if row[2]=="list":
			segments(right,cy,row[3],int(Time.get_unix_time_from_system()<s.quiet_until) if key=="quiet" else s[key],"pick:%s:" % key)
		else:
			var span = 310.0
			stepper(right-span,cy,span,setting_value(row),"set:%s:-1" % key,"set:%s:1" % key,float(s[key]-row[3][0])/(row[3][1]-row[3][0]),key)
		y += line.size.y+4
	footer_back(r,"primary")
	text(r.end.x-36-text_width("↑ ↓ move     ← → change",13,town.mono),r.end.y-44,"↑ ↓ move     ← → change",13,MUTED,town.mono)

func draw_ai(vs):
	var r = settings_frame(vs,SETTING_GROUPS.size())
	var x = r.position.x+36
	var w = r.size.x-72
	var sn = town.starnet
	var sub = r.position.y+158
	# One inline toggle, not a second row of tabs.
	var toggle = ["Connection","Spending limits"]
	var toggle_width = 0.0
	for o in toggle: toggle_width += text_width(o,14,town.bold)+30
	segments(x+toggle_width+2,sub+3,toggle,1 if budget_view else 0,"",32,["ai_connection","ai_budget"])
	if budget_view:
		var caps = sn.cap_values()
		var cap_rows = [["run","Max per task"],["resident_day","Per resident / day"],["town_day","Whole town / day"]]
		var cy = sub+58
		text(x+2,sub+66,"SHARED TOWN BUDGET  ·  "+sn.spend_today(),px(13,13),TEAL,town.mono)
		cy += 34
		for cap in cap_rows:
			text(x+20,cy+31,cap[1],16,BODY)
			if caps.has(cap[0]):
				stepper(r.end.x-36-250,cy+8,250,sn.budget.money(float(caps[cap[0]])),"cap_"+cap[0]+"_-","cap_"+cap[0]+"_+")
			else: text(r.end.x-36-60,cy+31,"—",16,MUTED)
			draw_line(Vector2(x,cy+46),Vector2(x+w,cy+46),Color("1c3540"),1)
			cy += 50
		footer_back(r,"primary")
		return
	var help = HELP.get(sn.PROVIDERS[ai_provider][0],"Both connection modes use this provider and model.")
	text(x+2,sub+66,help,px(14),MUTED,town.sans,w)
	var y = sub+84
	text(x+20,y+22,"Provider",16,BODY)
	stepper(r.end.x-36-270,y,270,sn.PROVIDERS[ai_provider][1],"ai_prev","ai_next")
	var labels = {"key":"API key","model":"Model","base_url":"Server URL","fallback":"Fallback model"}
	var row = 0
	for k in ["key","model","base_url","fallback"]:
		var fy = y+46+row*46
		text(x+20,fy+25,labels[k],16,BODY)
		ai_edit[k].position = Vector2(x+190,fy)
		ai_edit[k].size = Vector2(w-190,36)
		row += 1
	var ey = y+46+4*46
	text(x+20,ey+25,"Model connection",16,BODY)
	segments(r.end.x-36,ey,["Node relay","Native connection"],0 if ai_engine=="core" else 1,"",34,["engine:core","engine:native"])
	var ready = sn.native_ready() if ai_engine=="native" else sn.can_run()
	var status = ("Native connection" if ai_engine=="native" else sn.detail)+("  ·  ready to run" if ready else "  ·  add a key and model, then Save")
	var good = ready
	if model_note!="":
		status = model_note
		good = model_note.begins_with("Connected") or model_note.begins_with("Model set")
	status_banner(Rect2(x,r.end.y-122,w,36),status,good)
	# Back (drawn by the frame) is the way out; Save is the main action here.
	footer_back(r,"ghost")
	item(Rect2(x+186,r.end.y-72,230,44),"Test and list models","ai_models","","secondary")
	item(Rect2(r.end.x-36-170,r.end.y-72,170,44),"Save","ai_save","","primary")
	if model_picking: draw_model_picker(r)

## One line that says whether the connection can run: green when ready, amber when something is missing.
func status_banner(r,message,good):
	var tint = Color("6dffb0") if good else Color("ffc65e")
	box(r,Color(tint.r,tint.g,tint.b,0.12),8,Color(tint.r,tint.g,tint.b,0.45))
	box(Rect2(r.position.x,r.position.y+6,4,r.size.y-12),tint,2)
	var size = px(14)
	text(r.position.x+18,r.get_center().y+size*0.34,ellipsize(message,size,r.size.x-36),size,Color("eaf9ff"),town.sans)

func ellipsize(value,size,width):
	return town.ellipsize(value,town.sans,town.fs(size),width)

func draw_model_picker(r):
	hits.clear()
	var panel = Rect2(r.position.x+24,r.position.y+96,r.size.x-48,r.size.y-196)
	box(panel,Color("0c1820"),10,EDGE)
	text(panel.position.x+16,panel.position.y+30,"Models this account can use  ·  %d" % ai_models.size(),16,BODY,town.bold)
	var rows = int((panel.size.y-96)/30)
	var first = clampi(model_pick-rows/2,0,maxi(0,ai_models.size()-rows))
	for i in range(first,mini(first+rows,ai_models.size())):
		var row_rect = Rect2(panel.position.x+10,panel.position.y+42+(i-first)*30,panel.size.x-20,28)
		if i==model_pick or hover=="model:%d" % i: box(row_rect,Color("16303b"),6,CYAN if i==model_pick else Color(0,0,0,0))
		text(row_rect.position.x+10,row_rect.position.y+20,ai_models[i],14,Color("eaf9ff"),town.mono,row_rect.size.x-20)
		hits.append([row_rect,"model:%d" % i])
	item(Rect2(panel.position.x+10,panel.end.y-46,220,38),"Type it myself","ai_type")
	item(Rect2(panel.position.x+240,panel.end.y-46,118,38),"Previous","models_prev")
	item(Rect2(panel.position.x+366,panel.end.y-46,118,38),"Next","models_next")

func toast_box():
	var tw = text_width(toast,15,town.bold)+40
	var r = Rect2(size.x/2-tw/2,40,tw,40)
	box(r,Color("103a44f0"),8,CYAN)
	text(r.position.x+20,r.position.y+26,toast,15,Color("eaf9ff"),town.bold)
