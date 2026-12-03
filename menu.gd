extends Control
## Title, pause and settings menus, plus persistent settings in user://settings.cfg.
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
	["starnet","Alderwick Core","list",["Off","On"]]]
var town
var state = ""
var back_to = "title"
var hover = ""
var settings_group = 0
var choices = PopupMenu.new()
var choosing = ""
var budget_view = false
const SETTING_GROUPS = [["Display",0,5],["Movement",5,8],["Audio",8,11],["Core",11,12]]
var hits = []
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
var s = {"window":0,"quality":0,"render":100,"fps":0,"vsync":0,"sens":10,"fov":72,"bob":1,"master":80,"music":55,"sfx":80,"starnet":1,"walking_menu":1,"walking_progress":1,"walking_crew":1}

func _ready():
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(choices)
	choices.id_pressed.connect(func(index):
		change(choosing,index-int(s[choosing]))
		town.ui.queue_redraw())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for k in ["key","model","base_url","fallback"]:
		var e = LineEdit.new()
		e.visible = false
		e.secret = k=="key"
		e.placeholder_text = {"key":"API key (stored encrypted on this PC)","model":"Model, e.g. anthropic/claude-sonnet-4.5 or gpt-5","base_url":"Optional: server URL for Ollama / llama.cpp / custom","fallback":"Optional: model to use if the main one is unavailable"}[k]
		var sb = StyleBoxFlat.new()
		sb.bg_color = Color("0c1a22")
		sb.border_color = Color("2d5a68")
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(6)
		sb.content_margin_left = 10
		e.add_theme_stylebox_override("normal",sb)
		e.add_theme_stylebox_override("focus",sb)
		e.add_theme_color_override("font_color",Color("eaf9ff"))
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

	state = "ai"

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
	for k in s: s[k] = int(cfg.get_value("settings",k,s[k]))
	s.starnet = mini(s.starnet,1)

func save_settings():
	var cfg = ConfigFile.new()
	for k in s: cfg.set_value("settings",k,s[k])
	cfg.save(SETTINGS_PATH)

func apply():
	var w = town.w
	if not town.get_tree().root.get_meta("headless_test",false):
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if s.window==1 else DisplayServer.WINDOW_MODE_WINDOWED)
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
	state = which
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
func handle(e):
	if e is InputEventMouseMotion:
		var h = hit(e.position)
		if h!=hover and h!="" and town.audio: town.audio.ui("hover")
		hover = h
	if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
		var id = hit(e.position)
		if id!="": activate(id)
	if e is InputEventKey and e.pressed and not e.echo:
		if state in ["title","pause","settings"] and e.keycode in [KEY_TAB,KEY_DOWN,KEY_UP,KEY_LEFT,KEY_RIGHT]:
			var ids = hits.map(func(item): return item[1])
			if not ids.is_empty():
				var backwards = e.keycode in [KEY_UP,KEY_LEFT] or (e.keycode==KEY_TAB and e.shift_pressed)
				var index = ids.find(hover)
				hover = ids[posmod(index+(-1 if backwards else 1),ids.size())] if index>=0 else ids[-1 if backwards else 0]
			queue_redraw()
		elif state in ["title","pause","settings"] and e.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] and hits.any(func(item): return item[1]==hover):
			activate(hover)
		elif state=="ai" and model_picking and e.keycode in [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_ESCAPE]:
			if e.keycode==KEY_UP: model_pick = maxi(0,model_pick-1)
			elif e.keycode==KEY_DOWN: model_pick = mini(ai_models.size()-1,model_pick+1)
			elif e.keycode==KEY_ESCAPE: model_picking = false
			else: activate("model:%d" % model_pick)
			queue_redraw()
		elif e.keycode==KEY_ESCAPE:
			if state=="settings" or state=="ai": activate("back")
			elif state=="pause": activate("resume")
		elif e.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_SPACE] and state=="title": activate("play")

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
			state = "settings"
		"back":
			if state=="ai": state = "settings"
			elif back_to=="close": close()
			else: state = back_to
		"ai": open_ai()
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
			state = "settings"
		"cap_run_-","cap_run_+","cap_resident_day_-","cap_resident_day_+","cap_town_day_-","cap_town_day_+",\
		"cap_perRun_-","cap_perRun_+","cap_perAgent_-","cap_perAgent_+","cap_perDay_-","cap_perDay_+","cap_global_-","cap_global_+":
			var key = id.substr(4,id.length()-6)
			var message = town.starnet.adjust_budget_cap(key,1 if id.ends_with("+") else -1)
			if message!="": say(message)
		"ai_engine":
			ai_engine = "native" if ai_engine=="core" else "core"

		"ai_prev": ai_provider = posmod(ai_provider-1,town.starnet.PROVIDERS.size())
		"ai_next": ai_provider = posmod(ai_provider+1,town.starnet.PROVIDERS.size())
		"save":
			town.w.save_game()
			say("Game saved")
		"title": state = "title"
		"quit":
			town.w.save_game()
			town.get_tree().quit()
		_:
			if id.begins_with("choose:"):
				choose_setting(id.get_slice(":",1))
			elif id.begins_with("group:"):
				settings_group = int(id.get_slice(":",1))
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
	for row in ROWS:
		if row[0]!=key: continue
		if row[2]=="list": s[key] = posmod(s[key]+step,row[3].size())
		else: s[key] = clampi(s[key]+step*row[3][2],row[3][0],row[3][1])
	apply()
	save_settings()

func setting_value(row):
	var v = s[row[0]]
	if row[2]=="list": return row[3][v]
	return "%.1fx" % (v/10.0) if row[0]=="sens" else "%d%s" % [v,row[3][3]]

func choose_setting(key):
	for row in ROWS:
		if row[0]!=key or row[2]!="list": continue
		choosing = key
		choices.clear()
		for index in row[3].size():
			choices.add_radio_check_item(row[3][index],index)
			choices.set_item_checked(index,index==s[key])
		var point = get_viewport().get_mouse_position() if choices.is_embedded() else Vector2(DisplayServer.mouse_get_position())
		choices.popup(Rect2i(Vector2i(point),Vector2i(165,0)))
		return

# ---------- drawing ----------
func box(r,fill,radius=8,edge=Color(0,0,0,0)):
	var sb = StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(radius)
	if edge.a>0:
		sb.border_color = edge
		sb.set_border_width_all(1)
	draw_style_box(sb,r)

func text(x,y,t,size,color,font=null,width=-1):
	draw_string(font if font else town.sans,Vector2(x,y),t,HORIZONTAL_ALIGNMENT_LEFT,width,town.fs(size),color)

func button(r,title,id,primary=false):
	var on = hover==id
	box(r,Color("327b80") if primary and on else (Color("225b62") if primary else (Color("213e48") if on else Color("11242dee"))),6,Color("86e4d7") if on or primary else Color("39535b"))
	var tw = town.bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(17)).x
	text(r.get_center().x-tw/2,r.get_center().y+6,title,17,Color("f2fbff"),town.bold)
	hits.append([r,id])

func _draw():
	hits.clear()
	for k in ai_edit: ai_edit[k].visible = state=="ai" and not model_picking and not budget_view
	if state=="":
		if toast_time>0: toast_box()
		return
	var vs = size
	if state=="title":
		draw_rect(Rect2(Vector2.ZERO,vs),Color(0.0,0.03,0.05,0.35))
		draw_rect(Rect2(0,0,vs.x*0.42,vs.y),Color(0.01,0.05,0.08,0.72))
		var x = 64.0
		var y = vs.y*0.3
		draw_line(Vector2(x,y-58),Vector2(x+70,y-58),Color("5ef2ff"),3)
		text(x,y,"ALDERWICK",64,Color("eaf9ff"),town.serif)
		text(x+4,y+34,"AGENT TOWN  ·  ORCHESTRATION SIMULATOR",15,Color("7aebe1"),town.mono)
		var names = [["Enter Alderwick","play",true],["Town chat","chat",false],["Town desk","desk",false],["Settings","settings",false],["Quit","quit",false]]
		for i in names.size():
			var slot = Rect2(x,y+65,328,50) if i==0 else Rect2(x+((i-1)%2)*168,y+125+floori((i-1)/2.0)*52,160,42)
			button(slot,names[i][0],names[i][1],names[i][2])
		text(x,vs.y-46,"%d residents  ·  Hall of Orchestration  ·  Alderwick Works" % town.w.agents.size(),13,Color("7d9ba8"),town.mono)
	elif state=="pause":
		draw_rect(Rect2(Vector2.ZERO,vs),Color(0.0,0.02,0.04,0.7))
		var r = Rect2(vs.x/2-230,vs.y/2-200,460,400)
		box(r,Color("0c1820f2"),14,Color("2d5a68"))
		text(r.position.x+32,r.position.y+56,"PAUSED",30,Color("eaf9ff"),town.serif)
		text(r.position.x+34,r.position.y+80,"Day %d  ·  %s" % [1+int((540+town.w.seconds*1.7)/1440),town.time_text(town.w.seconds)],13,Color("7aebe1"),town.mono)
		var names = [["Return to town","resume",true],["Town chat","chat",false],["Quest log","quests",false],["Town desk","desk",false],["Settings","settings",false],["Save game","save",false],["Main menu","title",false],["Save & quit","quit",false]]
		for i in names.size():
			var slot = Rect2(r.position+Vector2(32,102),Vector2(396,48)) if i==0 else Rect2(r.position+Vector2(32+((i-1)%2)*202,164+floori((i-1)/2.0)*53),Vector2(194,42))
			button(slot,names[i][0],names[i][1],names[i][2])
	elif state=="settings":
		draw_rect(Rect2(Vector2.ZERO,vs),Color(0.0,0.02,0.04,0.82))
		var wd = minf(720,vs.x-60)
		var hgt = 450
		var r = Rect2(vs.x/2-wd/2,maxf(10,vs.y/2-hgt/2),wd,hgt)
		box(r,Color("0c1820f5"),14,Color("2d5a68"))
		text(r.position.x+32,r.position.y+52,"Settings",30,Color("eaf9ff"),town.serif)
		text(r.position.x+34,r.position.y+76,"Changes apply instantly and are saved.",13,Color("7d9ba8"),town.mono)
		var tab_width = (wd-64)/4
		for i in SETTING_GROUPS.size():
			button(Rect2(r.position.x+32+i*tab_width,r.position.y+96,tab_width-5,38),SETTING_GROUPS[i][0],"group:%d" % i,settings_group==i)
		var group = SETTING_GROUPS[settings_group]
		for i in range(group[1],group[2]):
			var row = ROWS[i]
			var y = r.position.y+158+(i-group[1])*40
			var line = Rect2(r.position.x+24,y-4,wd-48,31)
			if hover.begins_with("set:"+row[0]+":"): box(line,Color("13262f"),6)
			text(r.position.x+36,y+18,row[1],15,Color("cfe6ee"))
			var v = s[row[0]]
			var value = setting_value(row)
			var vx = r.end.x-250
			if row[2]=="list":
				button(Rect2(vx,y-4,220,34),value+"  ▾","choose:"+row[0])
				continue
			var minus = Rect2(vx,y-2,30,28)
			var plus = Rect2(vx+190,y-2,30,28)
			for b in [[minus,"‹","-1"],[plus,"›","1"]]:
				var id = "set:"+row[0]+":"+b[2]
				box(b[0],Color("1d3a46") if hover==id else Color("122630"),6,Color("2d5a68"))
				text(b[0].position.x+10,b[0].position.y+21,b[1],18,Color("5ef2ff"),town.bold)
				hits.append([b[0],id])
			var tw = town.bold.get_string_size(value,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(15)).x
			text(vx+110-tw/2,y+18,value,15,Color("f2fbff"),town.bold)
			if row[2]=="range":
				var f = float(v-row[3][0])/(row[3][1]-row[3][0])
				draw_rect(Rect2(vx+36,y+24,148,3),Color("1f3a48"))
				draw_rect(Rect2(vx+36,y+24,148*f,3),Color("5ef2ff"))
		button(Rect2(r.position.x+32,r.end.y-62,180,42),"Back","back",true)
		button(Rect2(r.position.x+228,r.end.y-62,220,42),"AI setup  ›","ai")
	elif state=="ai":
		draw_rect(Rect2(Vector2.ZERO,vs),Color(0.0,0.02,0.04,0.86))
		var wd = minf(720,vs.x-60)
		var r = Rect2(vs.x/2-wd/2,maxf(8,vs.y/2-320),wd,640)
		box(r,Color("0c1820f5"),14,Color("2d5a68"))
		text(r.position.x+32,r.position.y+52,"AI setup",30,Color("eaf9ff"),town.serif)
		var sn = town.starnet
		var caps = sn.cap_values()
		var cap_rows = [["run","Max per task"],["resident_day","Per resident / day"],["town_day","Whole town / day"]]
		button(Rect2(r.position.x+32,r.position.y+92,190,36),"Connection","ai_connection",not budget_view)
		button(Rect2(r.position.x+230,r.position.y+92,190,36),"Spending limits","ai_budget",budget_view)
		var cy = r.position.y+197
		var budget_text = "SHARED TOWN BUDGET  ·  "+sn.spend_today()
		if budget_view: text(r.position.x+36,cy-10,budget_text,14,Color("7aebe1"),town.mono)
		for cap in (cap_rows if budget_view else []):
			text(r.position.x+36,cy+20,cap[1],15,Color("cfe6ee"))
			if caps.has(cap[0]):
				for b in [[Rect2(r.end.x-290,cy,30,28),"‹","cap_"+cap[0]+"_-"],[Rect2(r.end.x-60,cy,30,28),"›","cap_"+cap[0]+"_+"]]:
					box(b[0],Color("1d3a46") if hover==b[2] else Color("122630"),6,Color("2d5a68"))
					text(b[0].position.x+10,b[0].position.y+21,b[1],18,Color("5ef2ff"),town.bold)
					hits.append([b[0],b[2]])
			var val = sn.budget.money(float(caps[cap[0]])) if caps.has(cap[0]) else "—"
			var vw = town.bold.get_string_size(val,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(15)).x
			text(r.end.x-175-vw/2,cy+20,val,15,Color("f2fbff"),town.bold)
			cy += 36
		text(r.position.x+34,r.position.y+76,HELP.get(sn.PROVIDERS[ai_provider][0],"Both connection modes use this provider and model."),13,Color("7d9ba8"),town.mono,wd-64)
		if budget_view:
			button(Rect2(r.position.x+32,r.end.y-62,180,42),"Back","back")
			return
		var y = r.position.y+160
		text(r.position.x+36,y+18,"Provider",15,Color("cfe6ee"))
		for b in [[Rect2(r.end.x-290,y-2,30,28),"‹","ai_prev"],[Rect2(r.end.x-60,y-2,30,28),"›","ai_next"]]:
			box(b[0],Color("1d3a46") if hover==b[2] else Color("122630"),6,Color("2d5a68"))
			text(b[0].position.x+10,b[0].position.y+21,b[1],18,Color("5ef2ff"),town.bold)
			hits.append([b[0],b[2]])
		var pname = sn.PROVIDERS[ai_provider][1]
		var pw = town.bold.get_string_size(pname,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(15)).x
		text(r.end.x-175-pw/2,y+18,pname,15,Color("f2fbff"),town.bold)
		var ey = r.end.y-138
		text(r.position.x+36,ey+18,"Model connection",15,Color("cfe6ee"))
		var ename = "Node relay" if ai_engine=="core" else "Native connection"
		button(Rect2(r.end.x-290,ey-6,260,34),ename,"ai_engine",ai_engine=="native")
		var labels = {"key":"API key","model":"Model","base_url":"Server URL","fallback":"Fallback model"}
		var row = 0
		for k in ["key","model","base_url","fallback"]:
			var fy = y+44+row*44
			text(r.position.x+36,fy+22,labels[k],15,Color("cfe6ee"))
			ai_edit[k].position = Vector2(r.position.x+170,fy)
			ai_edit[k].size = Vector2(wd-206,36)
			row += 1
		var ready = sn.native_ready() if ai_engine=="native" else sn.can_run()
		var status = ("Native connection" if ai_engine=="native" else sn.detail)+("  ·  ready to run" if ready else "  ·  add a key and model, then Save")
		var good = ready
		if model_note!="":
			status = model_note
			good = model_note.begins_with("Connected") or model_note.begins_with("Model set")
		text(r.position.x+36,r.end.y-82,status,13,Color("6dffb0") if good else Color("ffc65e"),town.mono,wd-64)
		button(Rect2(r.position.x+32,r.end.y-62,180,42),"Save","ai_save",true)
		button(Rect2(r.position.x+228,r.end.y-62,150,42),"Back","back")
		button(Rect2(r.position.x+394,r.end.y-62,wd-426,42),"Test and list models","ai_models")
		if model_picking:
			hits.clear()
			var panel = Rect2(r.position.x+24,r.position.y+96,wd-48,r.size.y-196)
			box(panel,Color("0c1820"),10,Color("2d5a68"))
			text(panel.position.x+14,panel.position.y+28,"Models this account can use  ·  %d" % ai_models.size(),15,Color("cfe6ee"),town.bold)
			var rows = int((panel.size.y-96)/30)
			var first = clampi(model_pick-rows/2,0,maxi(0,ai_models.size()-rows))
			for i in range(first,mini(first+rows,ai_models.size())):
				var row_rect = Rect2(panel.position.x+10,panel.position.y+42+(i-first)*30,panel.size.x-20,28)
				if i==model_pick or hover=="model:%d" % i: box(row_rect,Color("16303b"),6,Color("5ef2ff") if i==model_pick else Color(0,0,0,0))
				text(row_rect.position.x+10,row_rect.position.y+20,ai_models[i],14,Color("eaf9ff"),town.mono,row_rect.size.x-20)
				hits.append([row_rect,"model:%d" % i])
			button(Rect2(panel.position.x+10,panel.end.y-46,220,36),"Type it myself","ai_type")
			button(Rect2(panel.position.x+240,panel.end.y-46,118,36),"Previous","models_prev")
			button(Rect2(panel.position.x+366,panel.end.y-46,118,36),"Next","models_next")
	if toast_time>0: toast_box()

func toast_box():
	var tw = town.bold.get_string_size(toast,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(15)).x+40
	var r = Rect2(size.x/2-tw/2,40,tw,40)
	box(r,Color("103a44f0"),8,Color("5ef2ff"))
	text(r.position.x+20,r.position.y+26,toast,15,Color("eaf9ff"),town.bold)
