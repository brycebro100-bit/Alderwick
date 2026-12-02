extends Control

const World = preload("res://world.gd")
const TownContext = preload("res://town_context.gd")
const INK = "dcefff"
const MUTED = "7d9ba8"
const PAPER = "0d1a22"
const LINE = "1d3744"
var w = World.new()
var holder = SubViewportContainer.new()
var vp = SubViewport.new()
var ui = Control.new()
var serif = SystemFont.new()
var sans = SystemFont.new()
var bold = SystemFont.new()
var mono = SystemFont.new()
var hits = []
var tab = 0
var selected = -1
var selected_type = ""
var labels = true
var playing = 1.0
var side = 298.0
var header = 76.0
var footer = 36.0
var map_rect = Rect2()
var hover = ""
var pointer = Vector2.ZERO
var drag_start = Vector2.ZERO
var dragging = false
var moved = false
var explorer = preload("res://explorer.gd").new()
var fortress = preload("res://fortress.gd").new()
var help_open = false
var ground_mode = 1  # first-person (explorer.View.EYES)
var scroll = 0
var list_rect = Rect2()
var bottom_panel = Rect2()
var update_time = 0.0
var panel_styles = {}
var menu
var town_chat = preload("res://town_chat.gd").new()
var starnet_panel = preload("res://starnet_panel.gd").new()   # Recruit and Recipes
var walking_menu = preload("res://walking_menu.gd").new()
var interview_view = preload("res://interview_view.gd").new()
var console_section = "Crew"
var progress_expanded = true
var crew_expanded = true
var rail_asks = {}   # resident -> [the approval card, when the rail first showed it]
var minimized_panel = {}
var audio
var starnet
var task_edit: LineEdit
var task_note = ""
var orch_open = false   # the Orchestrator console (O)
var orch_schedule_id = null
const ORCH_SCHEDULE_ROWS = 3
var task_mode = "task"  # task, question answer, or model override
var model_resident = -1
var question_permission = null
var question_resident = -1
var workflow_picker: FileDialog
var connector_picker: FileDialog
var quest_picker: FileDialog
var quest_index = 0
var job_index = 0
var shown_id = 0
var held_job = 0
var catalog = []          # ready-made connector entries
var catalog_index = 0
var catalog_pick = {}     # the entry being added, with the residents chosen for it
var dashboard_index = 0
var away_since = -1.0     # stays negative in console, scheduled and editor runs, which are not the player's visit

func player_visit():
	var meta = get_tree().root
	return not meta.get_meta("headless_test",false) and not meta.get_meta("standalone_tasks",false)

func _exit_tree():
	# Only a game that held the workspace and loaded the town records when it closed.
	if away_since>=0: TownReport.mark_seen(Time.get_unix_time_from_system()*1000.0)
var media_index = 0
var media_pick = {}
var plugin_path = ""
var log_note = ""
var connector_index = 0
var connector_notice = ""
var removing = null   # the connector or schedule that a second X press removes
var inbox_index = 0
var displayed_inbox = {}
var inbox_note = ""
var reader_body = RichTextLabel.new()
var reader_mode = ""
var skill_index = 0
var history_resident = -1
var history_index = 0
var memory_resident = -1
var memory_index = 0
var memory_native = []
var render_scale = 1.0
var min_font = 11         # smallest canvas size that still draws about 11 real pixels
var card_seen = null      # the approval card on screen, and when it first appeared
var card_since = 0
var reader_seen = 0       # what the open reader last showed, and since when
var reader_since = 0
var feature_pick = null   # id of the selected row on the Features screen
var feature_notice = ""
var autosave = 0.0
var workspace_lease: TCPServer
const BACKGROUND_MARK = "user://core-native/background-check"

func _ready():
	# A game and a console worker share this save, budget and notebooks.
	workspace_lease = TCPServer.new()
	# Below the ports Windows hands to outgoing connections, so unrelated programs do not look like a second Alderwick.
	var lease_port = 20000+int(ProjectSettings.globalize_path("user://").to_lower().hash()%16384)
	if workspace_lease.listen(lease_port,"127.0.0.1")!=OK:
		var message = "Another Alderwick game or task is using this workspace. Close it and try again."
		if FileAccess.file_exists(BACKGROUND_MARK):
			message = "A scheduled Alderwick check is running in the background. It can take a few minutes with a task to run. Open Alderwick again after it finishes."
		if get_tree().root.get_meta("standalone_tasks",false): set_meta("workspace_error",message)
		else:
			if DisplayServer.get_name()!="headless":
				get_window().visible = false  # else the warning can sit behind an empty grey window
				OS.alert(message,"Alderwick workspace in use")
			get_tree().quit(3)
		return
	# Whoever holds the workspace now owns the mark, so one left by a stopped check is cleared.
	if FileAccess.file_exists(BACKGROUND_MARK): DirAccess.remove_absolute(ProjectSettings.globalize_path(BACKGROUND_MARK))
	var restored = TownBackup.apply_pending() if player_visit() else ""
	var gallery_note = LayoutGallery.apply_pending() if player_visit() else ""
	var fresh_note = TownSetup.apply_fresh("user://",TownBackup) if player_visit() else ""
	if fresh_note!="": gallery_note = (gallery_note+"\n"+fresh_note).strip_edges()
	if gallery_note!="": restored = (restored+"\n"+gallery_note).strip_edges()
	get_window().min_size = Vector2i(920,600)
	serif.font_names = PackedStringArray(["Georgia","DejaVu Serif"])
	sans.font_names = PackedStringArray(["Segoe UI","DejaVu Sans"])
	bold.font_names = sans.font_names
	bold.font_weight = 650
	mono.font_names = PackedStringArray(["Consolas","DejaVu Sans Mono"])
	add_child(holder)
	holder.stretch = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(vp)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# FSR2 gives temporal AA and upscales when layout() lowers scaling_3d_scale.
	if RenderingServer.get_current_rendering_method()=="forward_plus":
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
	vp.mesh_lod_threshold = 0.5
	vp.add_child(w)
	fortress.build(w)
	explorer.setup(w)
	w.set_meta("explorer",explorer)
	w.hall.build(w)
	w.factory.build(w)
	starnet = preload("res://resident_tasks.gd").new()
	add_child(starnet)
	starnet.setup(w)
	w.starnet = starnet
	w.core.build(w)
	w.load_game()
	if restored!="": w.log_event(restored)
	if player_visit():
		away_since = TownReport.last_seen()
		var away = TownReport.away(starnet.budget.ledger.get("runs",[]),away_since,[])
		if away!="": w.log_event("While you were away: "+away)
	audio = preload("res://audio.gd").new()
	audio.setup(self)
	add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.draw.connect(paint)
	ui.draw.connect(screen_overlay)
	ui.draw.connect(orch_overlay)
	ui.draw.connect(draw_reader)
	ui.add_child(reader_body)
	reader_body.add_theme_font_override("normal_font",sans)
	reader_body.add_theme_font_size_override("normal_font_size",17)
	reader_body.hide()
	task_edit = LineEdit.new()
	task_edit.placeholder_text = "Describe a real task for this resident's Core agent, then press Enter"
	task_edit.visible = false
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color("0c1a22")
	sb.border_color = Color("5ef2ff")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12
	task_edit.add_theme_stylebox_override("normal",sb)
	task_edit.add_theme_stylebox_override("focus",sb)
	task_edit.add_theme_color_override("font_color",Color("eaf9ff"))
	task_edit.add_theme_font_override("font",sans)
	task_edit.add_theme_font_size_override("font_size",15)
	add_child(task_edit)
	var paper_input = sb.duplicate()
	paper_input.bg_color = Color("fffdf4")
	paper_input.border_color = Color("286f60")
	paper_input.set_border_width_all(2)
	# However the box closes, a typed key is wiped and the next entry is readable again.
	task_edit.visibility_changed.connect(func():
		if task_edit.visible: explorer.active = false
		var in_interview = task_edit.visible and input_prior_orch!=null
		for style in ["normal","focus"]: task_edit.add_theme_stylebox_override(style,paper_input if in_interview else sb)
		task_edit.add_theme_color_override("font_color",Color("203932") if in_interview else Color("eaf9ff"))
		task_edit.add_theme_color_override("caret_color",Color("216559") if in_interview else Color("eaf9ff"))
		task_edit.add_theme_color_override("font_placeholder_color",Color("50645b") if in_interview else Color("99adb7"))
		if not task_edit.visible and task_edit.secret:
			task_edit.secret = false
			task_edit.text = ""
			task_mode = "task")
	task_edit.text_submitted.connect(func(text):
		if task_mode=="media_copy":
			var problem = starnet.copy_media(media_pick.connector,media_pick.file,text.strip_edges())
			task_edit.hide()
			task_mode = "task"
			var chosen = media_index
			open_media()
			media_index = chosen
			connector_notice = "Copied into that resident's files." if problem=="" else problem
			reader_body.show()
			return
		if task_mode=="plugin_residents":
			var chosen = Array(text.split(",",false)).map(func(name): return name.strip_edges()).filter(func(name): return name!="")
			task_edit.hide()
			task_mode = "task"
			var made = starnet.ResidentConnectors.plugin_definition(plugin_path,chosen,ProjectSettings.globalize_path(starnet.core_dir()).path_join("node.exe"))
			var problem = made.get("error","")
			if problem=="" and starnet.connectors.items.has(str(made.definition.id)): problem = "A connector with that ID exists. Remove it first."
			if problem=="": problem = starnet.connectors.register(made.definition,starnet)
			open_connectors()
			connector_notice = "Plugin added." if problem=="" else "Nothing was added. "+problem
			return
		if task_mode=="newres_answer":
			newres_entry(text)
			return
		if task_mode.begins_with("setup_"):
			setup_entry(text)
			return
		if task_mode=="brain_edit":
			brain_edit_entry(text)
			return
		if task_mode in ["catalog_residents","catalog_key"]:
			catalog_entry(text)
			return
		if task_mode=="model":
			task_note = starnet.set_model_override(model_resident,text)
			if task_note=="":
				task_note = "Using the default model." if text.strip_edges()=="" else "Model override saved."
			task_mode = "task"
			task_edit.hide()
			return
		if task_mode=="orchestrate":
			task_note = starnet.talk(text)
			if task_note=="": task_note = "The Orchestrator is on it."
			task_mode = "task"
			task_edit.hide()
			return
		if task_mode=="steps":
			var kept = starnet.quest_refresh.set_steps(text)
			task_mode = "task"
			task_edit.hide()
			open_log("quests")
			log_note = "Steps saved." if kept else "Could not save the steps."
			return
		if task_mode=="goal":
			var saved = starnet.quest_refresh.set_goal(text)
			task_mode = "task"
			task_edit.hide()
			open_log("quests")
			log_note = ("Goal cleared." if text.strip_edges()=="" else "Goal saved.") if saved else "Could not save the goal."
			return
		if task_mode=="send_back":
			var problem = starnet.decide_job(held_job,"back",text)
			task_mode = "task"
			task_edit.hide()
			open_log("jobs")
			log_note = problem if problem!="" else "Sent back."
			return
		if task_mode=="orch_answer":
			task_note = "Answer sent." if starnet.answer_question(question_resident,text,question_permission) else "That question is no longer active."
			question_permission = null
			task_mode = "task"
			task_edit.hide()
			return
		if task_mode=="orch_steer":
			task_note = starnet.steer_run(starnet.console_resident(),text)
			if task_note=="": task_note = "Instruction sent."
			task_mode = "task"
			task_edit.hide()
			return
		if task_mode=="answer":
			task_note = "Answer sent." if starnet.answer_question(explorer.viewing,text,question_permission) else "That question is no longer active."
			question_permission = null
		elif task_mode=="steer":
			task_note = starnet.steer_run(explorer.viewing,text)
			if task_note=="": task_note = "Sent to the running agent."
		else:
			task_note = starnet.submit_resident_task(explorer.viewing,text) if explorer.viewing>=0 else ""
			if task_note=="": task_note = "Sent to Core. Watch the screen."
		task_mode = "task"
		task_edit.hide())
	menu = preload("res://menu.gd").new()
	menu.town = self
	add_child(menu)
	town_chat.town = self
	add_child(town_chat)
	starnet_panel.town = self
	add_child(starnet_panel)
	reader_body.visibility_changed.connect(func():
		if reader_body.visible: minimized_panel = {}
		explorer.active = not reader_body.visible and not orch_open and explorer.viewing<0 and not help_open and menu.state=="" and not town_chat.visible)
	menu.load_settings()
	walking_menu.expanded = menu.s.get("walking_menu",1)!=0
	progress_expanded = menu.s.get("walking_progress",1)!=0
	crew_expanded = menu.s.get("walking_crew",1)!=0
	menu.apply()
	if get_tree().root.get_meta("standalone_tasks",false):
		w.speed = 0
		set_process(false)
		starnet.set_mode(starnet.Mode.CORE)
	elif not get_tree().root.get_meta("headless_test",false):
		menu.open("title")
	resized.connect(layout)
	get_window().size_changed.connect(layout)
	layout()

func _notification(what):
	if what==NOTIFICATION_WM_CLOSE_REQUEST:
		w.save_game()
		if starnet: starnet.shutdown()

func fs(points):
	return maxi(points,min_font)

func layout():
	min_font = clampi(ceili(11.0/maxf(get_viewport().get_final_transform().get_scale().x,0.01)),11,18)
	reader_body.add_theme_font_size_override("normal_font_size",fs(17))
	if task_edit: task_edit.add_theme_font_size_override("font_size",fs(15))
	if menu:
		for field in menu.ai_edit.values(): field.add_theme_font_size_override("font_size",fs(15))
	side = clampf(size.x*0.213,246,314)
	map_rect = Rect2(side,header,size.x-side,size.y-header-footer)
	if explorer.mode!=explorer.View.ATLAS: map_rect = Rect2(Vector2.ZERO,size)
	holder.position = map_rect.position
	holder.size = map_rect.size
	var pixel_ratio = float(get_window().size.x)/maxf(size.x,1.0)
	vp.scaling_3d_scale = clampf(minf(pixel_ratio,1920.0/maxf(map_rect.size.x,1.0)),0.5,1.0)*render_scale
	ui.queue_redraw()

func _process(dt):
	update_time += dt
	if audio: audio.update(dt)
	w.core.update(dt)
	autosave += dt
	if autosave>=60.0:
		autosave = 0.0
		if menu.state=="": w.save_game()
	var f = w.factory
	if f.w:
		if explorer.mode==explorer.View.ATLAS or not f.inside(explorer.position): f.build_mode = false
		f.update_ghost(w.camera,explorer.position)
	if update_time>0.034:
		update_time = 0
		ui.queue_redraw()

func rect(r,c):
	ui.draw_rect(r,Color(c))

func panel(r,c,radius=7,edge=""):
	var key = c+str(radius)+edge
	if not panel_styles.has(key):
		var style = StyleBoxFlat.new()
		style.bg_color = Color(c)
		style.set_corner_radius_all(radius)
		if edge!="":
			style.border_color = Color(edge)
			style.set_border_width_all(1)
		panel_styles[key] = style
	ui.draw_style_box(panel_styles[key],r)

func line(a,b,c,width=1.0):
	ui.draw_line(a,b,Color(c),width,true)

func dot(p,r,c):
	ui.draw_circle(p,r,Color(c),true,-1,true)

func label(x,y,value,fs=15,c=INK,font=null,width=-1):
	ui.draw_string(font if font!=null else sans,Vector2(x,y),str(value),HORIZONTAL_ALIGNMENT_LEFT,width,fs,Color(c))

func tag(r,id):
	hits.append([r,id])

func chip(r,title,id,on=false):
	panel(r,"1f7f8e" if on else ("1d3a46" if hover==id else "112530"),6,"5ef2ff" if on or hover==id else "2d5a68")
	var points = fs(14)
	var wid = bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
	if wid>r.size.x-12:
		points = maxi(13,floori(points*(r.size.x-12)/wid))
		wid = bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
	label(r.get_center().x-wid/2,r.get_center().y+points*0.34,title,points,"f2fbff" if on else INK,bold)
	tag(r,id)

func emblem(p,s,c):
	for j in 3:
		var x = p.x+s*(j-1)*0.49
		var h = [0.40,0.76,0.53][j]*s
		ui.draw_colored_polygon(PackedVector2Array([Vector2(x-s*0.21,p.y+0.34*s),Vector2(x-s*0.21,p.y-h*0.4),Vector2(x,p.y-h),Vector2(x+s*0.21,p.y-h*0.4),Vector2(x+s*0.21,p.y+0.34*s)]),Color(c))
	line(p+Vector2(-s*0.77,s*0.57),p+Vector2(s*0.77,s*0.57),c,2)

func stamp(p,i):
	var col = w.ROOFS[i]
	panel(Rect2(p-Vector2(19,19),Vector2(38,38)),"152b36",7,"2d5a68")
	var pts = [[[-10,8],[-10,-2],[0,-10],[10,-2],[10,8],[-10,8]], [[-10,8],[-10,-2],[-4,1],[-4,-4],[2,-1],[3,-10],[7,-10],[9,8],[-10,8]], [[-7,9],[0,-10],[7,9]], [[-10,-7],[-2,-6],[0,-4],[2,-6],[10,-7],[10,7],[2,8],[0,10],[-2,8],[-10,7],[-10,-7]], [[-9,8],[-7,2],[4,-9],[9,-4],[-3,7],[-9,8]], [[-10,-4],[-7,-9],[7,-9],[10,-4],[10,-1],[-10,-1],[-10,-4]]][i]
	for j in range(1,pts.size()):
		line(p+Vector2(pts[j-1][0],pts[j-1][1]),p+Vector2(pts[j][0],pts[j][1]),col,1.9)
	if i in [0,5]:
		line(p+Vector2(-7,0),p+Vector2(-7,8),col,2)
		line(p+Vector2(-7,8),p+Vector2(7,8),col,2)
		line(p+Vector2(7,8),p+Vector2(7,0),col,2)
	if i==2: line(p+Vector2(0,-9),p+Vector2(8,-6),col,2)

## Lays out [title,id] buttons left to right, wrapping; an empty id is a group caption. Returns the height used.
func button_bar(items,x,y,width,draw=true):
	var points = fs(14)
	var tall = points+14
	var at = Vector2(x,y)
	for i in items.size():
		var item = items[i]
		var caption = item[1]==""
		var wide = bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+(8 if caption else 18)
		# A caption wraps together with its first button.
		var needed = wide
		if caption and i+1<items.size(): needed += bold.get_string_size(items[i+1][0],HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+24
		if at.x>x and at.x+needed>x+width: at = Vector2(x,at.y+tall+6)
		if draw:
			var r = Rect2(at.x,at.y,wide,tall)
			if caption: label(r.position.x+4,r.position.y+points+5,item[0],points,"d9c27a",bold)
			else:
				panel(r,"1d3a46" if hover==item[1] else "112530",6,"5ef2ff" if hover==item[1] else "2d5a68")
				label(r.position.x+9,r.position.y+points+5,item[0],points,"f2fbff",bold)
				tag(r,item[1])
		at.x += wide+6
	return at.y+tall-y

func key_button(title,code):
	return [title,"key:%d" % code]

## Turns a reader's key hint ("Enter   Add     ↑ / ↓   Browse") into buttons for the same keys.
func hint_buttons(hint):
	var out = []
	for part in RegEx.create_from_string(" {5,}").sub(hint,"\n",true).split("\n",false):
		var keys = part.get_slice("   ",0).strip_edges()
		var title = part.substr(keys.length()).strip_edges()
		if keys=="↑ / ↓":
			out.append(key_button("↑",KEY_UP))
			out.append(key_button("↓  "+title,KEY_DOWN))
		elif keys=="← / →":
			out.append(key_button("←",KEY_LEFT))
			out.append(key_button(title+" →",KEY_RIGHT))
		elif keys=="1-9":
			var options = Dossier.QUESTIONS[nr_q][3] if reader_mode=="newres" else TownSetup.QUESTIONS[setup_q][3]
			for i in options.size(): out.append(key_button(options[i][0],KEY_1+i))
		elif keys=="1-5":
			for i in range(1,6): out.append(key_button(str(i)+" ★",KEY_0+i))
			out.append(key_button("Clear rating",KEY_0))
		else:
			var code = KEY_ESCAPE if keys.ends_with("Esc") else (KEY_ENTER if keys=="Enter" else OS.find_keycode_from_string(keys))
			out.append(key_button(title if title!="" else keys,code))
	return out

## A click on an overlay button does what its key does.
func press(code):
	var key = InputEventKey.new()
	key.keycode = code
	key.pressed = true
	_input(key)

func overlay_mouse(e):
	if e is InputEventMouseMotion: hover = hit(e.position)
	elif e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT: click(hit(e.position))

func minimize_panel(kind,title):
	minimized_panel = {"kind":kind,"title":title,"desk":explorer.viewing,"console":orch_open,"contact":town_chat.recipient}
	explorer.viewing = -1
	orch_open = false
	town_chat.hide()
	reader_body.hide()
	explorer.active = true
	ui.queue_redraw()

func restore_panel():
	var saved = minimized_panel
	if saved.is_empty(): return
	minimized_panel = {}
	orch_open = saved.console
	explorer.viewing = saved.desk
	explorer.active = false
	match saved.kind:
		"reader": reader_body.show()
		"chat": town_chat.open(saved.contact)
	ui.queue_redraw()

func click(id):
	if id=="minimize_reader":
		minimize_panel("reader",str(reader_mode).capitalize())
		return
	if id=="minimize_console":
		minimize_panel("console","console")
		return
	# Buttons move when a screen changes by itself or under a quick second click, so only browsing and closing work at once.
	var settling = reader_body.visible and Time.get_ticks_msec()-reader_since<500
	if settling and (id.begins_with("toggle:") or id.begins_with("key:") and int(id.substr(4)) not in [KEY_UP,KEY_DOWN,KEY_ESCAPE]): return
	if id=="chat": town_chat.open(-1)
	elif id.begins_with("console_tab:"): console_section = id.get_slice(":",1)
	elif id.begins_with("guide_stage:"):
		var stage = int(id.get_slice(":",1))
		if reader_mode=="setup": setup_move(stage-starnet.guide.step())
		elif reader_mode=="newres" and nr_joined=="": newres_step([0,1,4,7,10][stage]-nr_q)
	elif id=="guide_default" and reader_mode=="setup":
		starnet.guide.assign(setup_names()[setup_pick],"","")
		setup_note = ""
	elif id.begins_with("guide_job:") and reader_mode=="setup":
		var preset = TownSetup.PRESETS[int(id.get_slice(":",1))]
		starnet.guide.assign(setup_names()[setup_pick],preset[0],preset[1])
		setup_note = ""
	elif id.begins_with("guide_style:") and reader_mode=="setup":
		starnet.guide.set_answer("orch_style",TownSetup.ORCH_STYLES[int(id.get_slice(":",1))][1])
		setup_note = ""
	elif id.begins_with("guide_class:") and reader_mode=="setup":
		starnet.guide.toggle_starter(TownSetup.STARTER_CLASSES[int(id.get_slice(":",1))])
		setup_note = ""
	elif id.begins_with("guide_task:") and reader_mode=="setup":
		setup_task = int(id.get_slice(":",1))
		setup_note = ""
	elif id.begins_with("key:"): press(int(id.substr(4)))
	elif id in ["card:yes","card:no"]:
		# A card that just appeared under the pointer must not be answered by a click meant for something else.
		var target = explorer.viewing if explorer.viewing>=0 and not orch_open else starnet.console_resident()
		var rec = starnet.runs.get(target)
		if rec and rec.get("consent")!=null and is_same(rec.consent,card_seen) and Time.get_ticks_msec()-card_since>=500:
			press(KEY_Y if id=="card:yes" else KEY_N)
	elif id.begins_with("crew:"): open_history(int(id.substr(5)))
	elif id.begins_with("sched:"):
		var entries = starnet.schedule_entries()
		var index = int(id.substr(6))
		if index<entries.size():
			removing = null
			orch_schedule_id = entries[index].id
	elif id.begins_with("pick:") or id.begins_with("toggle:"):
		var row_id = id.substr(id.find(":")+1)
		feature_pick = row_id
		feature_notice = ""
		if id.begins_with("toggle:"): toggle_feature(row_id)
	ui.queue_redraw()

# Full-screen view of a resident's live PC (same renderer as the desk monitors).
func screen_overlay():
	if orch_open or reader_body.visible: return
	var id = explorer.viewing
	if id<0 or id>=w.agents.size() or (menu and menu.state!=""):
		if task_edit and task_edit.visible and menu.state=="":
			hits.clear()
			var width = minf(850,size.x-60)
			var r = Rect2((size.x-width)/2,size.y/2-54,width,108)
			panel(r,"11252dfb",9,"447079")
			label(r.position.x+16,r.position.y+31,task_edit.placeholder_text,fs(16),INK,sans,width-32)
			task_edit.position = r.position+Vector2(16,51)
			task_edit.size = Vector2(width-224,36)
			draw_entry_actions(task_edit.position+Vector2(task_edit.size.x+6,0))
		return
	hits.clear()
	ui.draw_rect(Rect2(Vector2.ZERO,size),Color(0.0,0.02,0.04,0.82))
	var wd = minf(size.x-90,(size.y-150)*16.0/9.0)
	var r = Rect2((size.x-wd)/2,(size.y-wd*9.0/16.0)/2-8,wd,wd*9.0/16.0)
	panel(r.grow(14),"15232d",16,"3d6170")
	ui.draw_rect(r.grow(2),Color("05090c"))
	preload("res://screen.gd").paint(ui,r,w,w.agents[id])
	label(r.position.x,r.position.y-26,"DESK %02d  /  %d     ·     %s" % [id+1,w.agents.size(),w.NAMES[id].to_upper()],fs(14),"bfe9f5",mono)
	var ask = starnet.runs.get(id)
	var engine = ask.get("engine","core") if starnet.run_active(id) else starnet.engine_for(id)
	var model = str(starnet.model_for(id)).left(32)
	var link = ("Native" if engine=="native" else ("Core" if starnet.connected() else "Core offline"))
	if model!="": link += "  ·  "+model
	if engine=="native" or starnet.connected(): link += "  ·  "+starnet.spend_today(engine)
	var lw = mono.get_string_size(link,HORIZONTAL_ALIGNMENT_LEFT,-1,fs(13)).x
	label(r.end.x-lw,r.position.y-26,link,fs(13),"6dffb0" if engine=="native" or starnet.connected() else "ffc65e",mono)
	task_edit.position = Vector2(r.position.x,r.end.y+16)
	task_edit.size = Vector2(r.size.x-192,36)
	if task_edit.visible: draw_entry_actions(task_edit.position+Vector2(task_edit.size.x+6,0))
	if task_note!="" and not task_edit.visible: label(r.position.x,r.end.y+34,task_note.left(110),fs(14),"ffc65e" if not task_note.begins_with("Sent") else "6dffb0")
	if ask and ask.get("consent")!=null:
		draw_journal_approval(Rect2(r.position.x+20,r.end.y-104,r.size.x-40,92),ask.consent)
	if not task_edit.visible:
		var actions = [["Chat","resident_chat"],key_button("Steer" if starnet.run_active(id) else "Task",KEY_T),key_button("Helpers",KEY_F6),key_button("Memory",KEY_M),key_button("History",KEY_J),key_button("Model",KEY_V),key_button("Engine",KEY_G),key_button("Cancel task",KEY_C),key_button("Previous",KEY_LEFT),key_button("Next",KEY_RIGHT),key_button("Close",KEY_ESCAPE)]
		if explorer.mode!=explorer.View.ATLAS:
			actions.append(["Minimize","minimize_desk"])
		var height = button_bar(actions,20,0,size.x-40,false)
		button_bar(actions,20,size.y-height-8,size.x-40)

# The Orchestrator console: its current goal, live log (delegations, tool calls, results) and the town's schedules.
func open_workflow_picker():
	if starnet.workflow_active():
		task_note = "A workflow is already running."
		return
	if workflow_picker==null:
		workflow_picker = FileDialog.new()
		workflow_picker.title = "Open an Alderwick workflow"
		workflow_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		workflow_picker.access = FileDialog.ACCESS_FILESYSTEM
		workflow_picker.add_filter("*.json","Workflow")
		add_child(workflow_picker)
		workflow_picker.file_selected.connect(func(path):
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null or file.get_length()>1048576:
				task_note = "Choose a readable workflow JSON file under 1 MB."
				return
			var manifest = JSON.parse_string(file.get_as_text())
			if starnet.WallSchedules.scheduled(manifest):
				task_note = starnet.schedule_workflow(manifest)
				if task_note=="": task_note = "Workflow scheduled."
			else:
				task_note = starnet.start_workflow(manifest)
				if task_note=="": task_note = "Workflow started."
		)
	workflow_picker.popup_centered_ratio(0.7)

## Every Orchestrator key, grouped. The same list draws the button bar.
func open_helper_panel(id):
	var panel = preload("res://modules/resident_tasks/helper_panel.gd").new()
	add_child(panel)
	panel.open_for(starnet,id)

const TownReport = preload("res://town_report.gd")
const TownBackup = preload("res://town_backup.gd")
const LayoutGallery = preload("res://layout_gallery.gd")
const Qr = preload("res://qr_code.gd")
const TownSetup = preload("res://town_setup.gd")
const Dossier = preload("res://resident_dossier.gd")
var nr_q = 0                  # the new-resident interview: which question
var nr_answers = {}           # key -> {text, weight}
var nr_note = ""
var nr_joined = ""            # name of the resident the interview just added
var input_prior_orch = null   # while the guide or interview asks for text: whether the console was open before
var board_scroll = 0           # first resident shown on the crew board
var setup_q = 0               # which question of the guide's third step
var setup_pick = 0            # which resident the crew step points at
var setup_task = 0            # which first task is chosen
var setup_note = ""
var setup_resume = false      # reopen the guide when the AI setup page closes
var setup_shown = false
var start_over_armed = false
const SecondBrainText = preload("res://second_brain.gd")
var brain_view = "proposals"
var brain_index = 0
var brain_note = ""
var phone_cache = {"link":"","grid":[]}
var layout_names = []
var layout_index = 0
var layout_note = ""
var report_note = ""

func away_text():
	var waiting = [[starnet.drafts.visible(starnet.connectors).filter(func(item): return item.status=="ready").size(),"reply draft(s) waiting for you"],
		[starnet.inbox.rows.size(),"saved channel message(s) in the inbox"]]
	return TownReport.away(starnet.budget.ledger.get("runs",[]),away_since,waiting)

func open_brain(note=""):
	removing = null
	brain_note = note
	reader_mode = "brain"
	reader_body.show()
	ui.queue_redraw()

func brain_rows():
	return starnet.brain.pending() if brain_view=="proposals" else starnet.brain.facts().get("facts",[])

func brain_reader_copy():
	var brain = starnet.brain
	var counts = brain.stats()
	var rows = brain_rows()
	brain_index = clampi(brain_index,0,maxi(0,rows.size()-1))
	var body = "No proposals waiting. Residents suggest facts with brain_propose, and when learning is on a finished task is read for facts." if brain_view=="proposals" else "The second brain holds no facts yet. Keep a proposal to add one."
	var subtitle = "%s · %d kept fact(s) about %d thing(s) · learning from tasks: %s" % ["Proposals" if brain_view=="proposals" else "Kept facts",counts.get("relations",0),counts.get("entities",0),"on" if brain.learning() else "off"]
	if not rows.is_empty():
		var row = rows[brain_index]
		body = "%s\n\n%s" % [SecondBrainText.sentence(row),"Suggested by %s on %s." % [row.get("by","a resident"),str(row.get("at","")).replace("T"," ")] if brain_view=="proposals" else "Trust %.2f · used %d times. Trust fades with age; keep or correct it to renew it." % [row.get("trust",0),row.get("used",0)]]
		subtitle += " · %d of %d" % [brain_index+1,rows.size()]
	if brain_note!="": body = brain_note+"\n\n"+body
	var hint = "↑ / ↓   Browse     K   Keep     E   Edit     X   Discard     L   Kept facts     T   Learn from tasks     Esc   Close" if brain_view=="proposals" else "↑ / ↓   Browse     W   Wrong (lowers trust)     X   Forget     L   Proposals     T   Learn from tasks     Esc   Close"
	return {"title":"Second brain","subtitle":subtitle,"body":body,"hint":hint}

func brain_key(code):
	var brain = starnet.brain
	var rows = brain_rows()
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		brain_note = ""
		brain_index = clampi(brain_index+(-1 if code==KEY_UP else 1),0,maxi(0,rows.size()-1))
		return
	if code==KEY_L:
		brain_view = "facts" if brain_view=="proposals" else "proposals"
		brain_index = 0
		brain_note = ""
		return
	if code==KEY_T:
		brain.set_learning(not brain.learning())
		brain_note = "Finished tasks will be read for facts. Each reading is one small model call, up to %d a day, and nothing is kept without your answer." % brain.DAILY_REFLECTIONS if brain.learning() else "Finished tasks are no longer read."
		return
	if rows.is_empty(): return
	if brain_view=="proposals":
		if code==KEY_K:
			var problem = brain.keep(brain_index)
			brain_note = "Kept." if problem=="" else problem
		elif code==KEY_X:
			brain.discard(brain_index)
			brain_note = "Discarded."
		elif code==KEY_E:
			ask_catalog("brain_edit","subject | predicate | object | one short sentence",SecondBrainText.line_of(rows[brain_index]))
	elif code in [KEY_W,KEY_X]:
		var mark = "fact-%d-%s" % [int(rows[brain_index].id),str(code)]
		if code==KEY_X and removing!=mark:
			removing = mark
			brain_note = "Press X again to forget this fact."
			return
		removing = null
		var result = brain.feedback(int(rows[brain_index].id),"forget" if code==KEY_X else "wrong")
		brain_note = "Forgotten." if result.get("deleted",false) and code==KEY_X else ("Trust lowered." if not result.get("deleted",false) else "Trust fell so low that it was forgotten.")

func brain_edit_entry(text):
	task_edit.hide()
	task_mode = "task"
	open_brain("Saved your edit." if starnet.brain.edit(brain_index,text) else "Not saved. Use: subject | predicate | object | sentence, up to 80 characters for each of the first three.")

## Adds a resident as one of StarNet's classes. Returns "" or the reason it could not.
func recruit_class(class_id,chosen=""):
	var c = starnet.classes.find("classes",class_id)
	if c.is_empty(): return "That class is not in the catalog."
	var index = w.agents.size()
	chosen = chosen.strip_edges()
	if chosen!="":
		var problem = Dossier.name_problem(chosen,w.NAMES.slice(0,index))
		if problem!="": return problem
		starnet.dossiers.keep_name(index,chosen)
		w.apply_kept_names()
	if not w.add_resident(): return "The Hall is full."
	starnet.classes.set_class(w.NAMES[index],class_id)
	starnet.guide.assign(w.NAMES[index],c.name,c.tagline)
	return ""

func begin_new_resident():
	if w.agents.size()>=w.hall.MAX_DESKS: return
	nr_answers = {}
	nr_q = 0
	nr_note = ""
	nr_joined = ""
	reader_mode = "newres"
	reader_body.show()
	ui.queue_redraw()

func newres_reader_copy():
	if nr_joined!="":
		var index = w.NAMES.find(nr_joined)
		var first = str(nr_answers.get("first",{}).get("text",""))
		var body = "%s has joined the Hall, at desk %d, with the brief you gave.\n\nThe brief is part of every task they take. Approvals for risky actions work as before." % [nr_joined,index+1]
		if first!="": body += "\n\nFirst task: %s\n\n%s" % [first,"Press Enter to give it to them now." if starnet.native_ready() else "Connect an AI in Settings > AI setup, then give it to them from their desk."]
		return {"title":"%s joined" % nr_joined,"subtitle":"New resident","body":body,"hint":("Enter   Start the first task     " if first!="" and starnet.native_ready() else "")+"Esc   Close"}
	var question = Dossier.QUESTIONS[nr_q]
	var said = nr_answers.get(question[0],{})
	var body = ""
	if nr_q==0: body = "Choose a suggested answer, write your own, or skip a question. Select Add now whenever you’re ready.\n\n"
	body += "Question %d of %d\n%s\n%s\n\n%s\nYour answer: %s" % [nr_q+1,Dossier.QUESTIONS.size(),question[1],question[2],chip_lines(question[3]),(said.text+("" if said.weight=="seed" else "  (your words)")) if said.has("text") else "(none yet)"]
	if nr_note!="": body = nr_note+"\n\n"+body
	return {"title":"New resident","subtitle":"%d answered so far" % nr_answers.size(),"body":body,
		"hint":"1-9   Pick an answer     Enter   Type my own     S   Skip     B   Back     A   Add now     Esc   Cancel"}

func newres_step(by):
	nr_note = ""
	nr_q = clampi(nr_q+by,0,Dossier.QUESTIONS.size())
	if nr_q>=Dossier.QUESTIONS.size(): finish_new_resident()

func finish_new_resident():
	var index = w.agents.size()
	var chosen = str(nr_answers.get("name",{}).get("text",""))
	if chosen!="" and Dossier.name_problem(chosen,w.NAMES.slice(0,index))=="":
		starnet.dossiers.keep_name(index,chosen)
		w.apply_kept_names()
	if not w.add_resident():
		nr_note = "The Hall is full."
		nr_q = Dossier.QUESTIONS.size()-1
		return
	var brief = nr_answers.duplicate()
	brief.erase("name")
	starnet.dossiers.save_for(w.NAMES[index],brief)
	nr_joined = w.NAMES[index]
	scroll = 999

func newres_key(code):
	if nr_joined!="":
		if code in [KEY_ENTER,KEY_KP_ENTER] and nr_answers.has("first") and starnet.native_ready():
			var problem = starnet.start_run(w.NAMES.find(nr_joined),str(nr_answers.first.text))
			reader_body.hide()
			reader_mode = ""
			if problem!="": task_note = problem
		return
	var question = Dossier.QUESTIONS[nr_q]
	match code:
		KEY_S: newres_step(1)
		KEY_B: newres_step(-1)
		KEY_A: finish_new_resident()
		KEY_ENTER,KEY_KP_ENTER: ask_catalog("newres_answer",question[1],str(nr_answers.get(question[0],{}).get("text","")))
		_:
			var chips = question[3]
			if code>=KEY_1 and code<=KEY_9 and code-KEY_1<chips.size():
				nr_answers[question[0]] = Dossier.answer_of(question,chips[code-KEY_1][1])
				newres_step(1)

func newres_entry(text):
	end_wizard_input()
	task_edit.hide()
	task_mode = "task"
	var question = Dossier.QUESTIONS[nr_q]
	var said = Dossier.answer_of(question,text)
	var problem = Dossier.name_problem(str(said.get("text","")),w.NAMES.slice(0,w.agents.size())) if question[0]=="name" and not said.is_empty() else ""
	reader_mode = "newres"
	reader_body.show()
	if problem!="": nr_note = problem
	else:
		if said.is_empty(): nr_answers.erase(question[0])
		else: nr_answers[question[0]] = said
		newres_step(1)
	ui.queue_redraw()

func maybe_open_setup():
	if player_visit() and not setup_shown and not starnet.guide.done():
		setup_shown = true
		open_setup()

func open_setup(note=""):
	removing = null
	setup_note = note
	reader_mode = "setup"
	reader_body.show()
	ui.queue_redraw()

func setup_move(by):
	var guide = starnet.guide
	guide.set_value("step",clampi(guide.step()+by,0,TownSetup.STEPS.size()-1))
	setup_q = 0
	setup_note = ""

## Hides the text box and shows the guide or interview again, with the console as it was.
func end_wizard_input():
	if input_prior_orch==null: return
	orch_open = input_prior_orch
	input_prior_orch = null
	task_mode = "task"
	task_edit.hide()
	reader_body.show()
	ui.queue_redraw()

## The numbered tap answers of a question, one per line.
func chip_lines(chips):
	return "\n".join(PackedStringArray(range(chips.size()).map(func(i): return "    %d   %s" % [i+1,chips[i][0]])))

func setup_names():
	return starnet.w.NAMES

func setup_reader_copy():
	var guide = starnet.guide
	var name = TownSetup.STEPS[guide.step()]
	var title = "Setting up Alderwick · step %d of %d" % [guide.step()+1,TownSetup.STEPS.size()]
	var body = ""
	var hint = "Enter   Next     B   Back     S   Skip     Esc   Close for now"
	match name:
		"welcome":
			body = "Welcome to Alderwick.\n\nThis takes about two minutes. Every step can be skipped, and you can run this guide again from Features.\n\nWhat should the residents call you?\n\n    %s" % (guide.player_name() if guide.player_name()!="" else "(not set yet)")
			hint = "Enter   Set my name     S   Skip     X   Don't show again     Esc   Close for now"
		"connect":
			var ready = starnet.native_ready()
			body = "Residents think with an AI model that you connect. Alderwick sends a service only what a task needs.\n\n"
			body += "Connected: %s · %s\n\nPress Enter to continue." % [starnet.ai.provider,starnet.ai.model] if ready else "Not connected yet.\n\nPress Enter to open AI setup. Choose a provider, paste its key and a model, and save. This guide comes back when you close that page."
			hint = ("Enter   Next" if ready else "Enter   Open AI setup")+"     B   Back     S   Skip     Esc   Close for now"
		"about":
			var question = TownSetup.QUESTIONS[setup_q]
			var said = guide.answer(question[0])
			body = "A few plain questions, so every resident starts out knowing you. Tap a number or press Enter to answer in your own words.\n\nQuestion %d of %d\n%s\n%s\n\n%s\nYour answer: %s" % [setup_q+1,TownSetup.QUESTIONS.size(),question[1],question[2],chip_lines(question[3]),said if said!="" else "(none yet)"]
			hint = "1-9   Pick an answer     Enter   Type my own     S   Skip this question     B   Back     Esc   Close for now"
		"orchestrator":
			body = "Your Orchestrator leads the town: tell it what you want and it hands parts to specialists. The town starts with no residents.\n\nPick how it leads and, if you like, up to three specialists to recruit now."
			hint = "Enter   Next     B   Back     Esc   Close for now"
		"crew":
			var lines = PackedStringArray()
			for i in setup_names().size():
				var job = guide.job_for(setup_names()[i])
				lines.append("%s %s · %s" % ["›" if i==setup_pick else " ",setup_names()[i],job if job!="" else "%s (default)" % starnet.w.JOBS[i%6]])
			body = "Give each resident a job. It becomes part of who they are in every task.\n\n"+"\n".join(lines)
			hint = "↑ / ↓   Choose     ← / →   Change job     E   Write one     A   Starter crew     Enter   Next     B   Back"
		"first":
			var lines = PackedStringArray()
			for i in TownSetup.FIRST_TASKS.size(): lines.append("%s %s" % ["›" if i==setup_task else " ",TownSetup.FIRST_TASKS[i][0]])
			body = "Start with something real. Choose a first task, then paste or type what it is about. The resident with the matching job takes it.\n\n"+"\n".join(lines)
			hint = "↑ / ↓   Choose     Enter   Start it     S   Skip     B   Back     Esc   Close for now"
		"done":
			var assigned = guide.jobs().size()
			body = "All set%s.\n\n%s\n%d resident%s with a job of your own.\n\nWhere things are: Esc opens the Orchestrator. S there is the second brain, U the report, F Features (setup guide and start over are there), F6 helpers.\n\nYour first task runs like any other. Approve what it asks, and watch it in the Orchestrator." % [(", "+guide.player_name()) if guide.player_name()!="" else "","AI connected." if starnet.native_ready() else "AI not connected yet: Settings > AI setup.",assigned,"" if assigned==1 else "s"]
			hint = "Enter   Finish     B   Back"
	if setup_note!="": body = setup_note+"\n\n"+body
	return {"title":title,"subtitle":"Alderwick setup guide","body":body,"hint":hint}

func setup_key(code):
	var guide = starnet.guide
	var name = TownSetup.STEPS[guide.step()]
	setup_note = ""
	match code:
		KEY_B:
			if name=="about" and setup_q>0: setup_q -= 1
			else: setup_move(-1)
		KEY_S:
			if name=="about" and setup_q<TownSetup.QUESTIONS.size()-1: setup_q += 1
			elif name!="done": setup_move(1)
		KEY_X:
			if name=="welcome":
				guide.set_value("done",true)
				reader_body.hide()
				reader_mode = ""
		KEY_UP,KEY_DOWN:
			var step = -1 if code==KEY_UP else 1
			if name=="crew": setup_pick = clampi(setup_pick+step,0,setup_names().size()-1)
			elif name=="first": setup_task = clampi(setup_task+step,0,TownSetup.FIRST_TASKS.size()-1)
		KEY_LEFT,KEY_RIGHT:
			if name=="crew": guide.cycle(setup_names()[setup_pick],-1 if code==KEY_LEFT else 1)
		KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9:
			var chips = TownSetup.QUESTIONS[setup_q][3] if name=="about" else []
			if code-KEY_1<chips.size():
				guide.set_answer(TownSetup.QUESTIONS[setup_q][0],chips[code-KEY_1][1])
				if setup_q<TownSetup.QUESTIONS.size()-1: setup_q += 1
				else: setup_move(1)
		KEY_A:
			if name=="crew": setup_note = "Gave %d residents a job each." % guide.starter_crew(setup_names())
		KEY_E:
			if name=="crew":
				var job = guide.jobs().get(setup_names()[setup_pick])
				ask_catalog("setup_job","Title: what they do, for example Archivist: keeps the notes tidy",("%s: %s" % [job[0],job[1]]) if job is Array else "")
		KEY_ENTER,KEY_KP_ENTER:
			match name:
				"welcome": ask_catalog("setup_name","Your name",guide.player_name())
				"connect":
					if starnet.native_ready(): setup_move(1)
					else:
						setup_resume = true
						reader_body.hide()
						reader_mode = ""
						menu.back_to = "close"
						menu.open("settings")
						menu.open_ai()
				"about": ask_catalog("setup_answer",TownSetup.QUESTIONS[setup_q][1],guide.answer(TownSetup.QUESTIONS[setup_q][0]))
				"crew": setup_move(1)
				"orchestrator":
					var made = PackedStringArray()
					for class_id in guide.starter_classes():
						if starnet.classes.assigned().values().has(class_id): continue
						if recruit_class(class_id)=="": made.append(w.NAMES[w.agents.size()-1])
					guide.set_value("starter_classes",[])
					setup_move(1)
					if not made.is_empty(): setup_note = "Recruited "+", ".join(made)+"."
				"first":
					if starnet.native_ready(): ask_catalog("setup_task","Paste or type what the task is about","")
					else: setup_note = "Connect an AI first (step 2), or press S to skip."
				"done":
					guide.set_value("done",true)
					reader_body.hide()
					reader_mode = ""

func setup_entry(text):
	var guide = starnet.guide
	var kind = task_mode
	end_wizard_input()
	task_edit.hide()
	task_mode = "task"
	text = text.strip_edges()
	match kind:
		"setup_name":
			guide.set_value("name",text.left(40))
			setup_move(1)
		"setup_answer":
			if not Dossier.is_skip(text): guide.set_answer(TownSetup.QUESTIONS[setup_q][0],text)
			if setup_q<TownSetup.QUESTIONS.size()-1: setup_q += 1
			else: setup_move(1)
		"setup_job":
			var cut = text.find(":")
			guide.assign(setup_names()[setup_pick],text.left(cut) if cut>0 else text,text.substr(cut+1) if cut>0 else "")
		"setup_task":
			var who = "The Orchestrator"
			var spec = TownSetup.FIRST_TASKS[setup_task][1]
			var prompt = (spec+"\n\n" if spec!="" else "")+text
			var problem = starnet.start_run(-1,prompt) if text!="" else "Write what the task is about first."
			if problem=="":
				setup_move(1)
				setup_note = "%s took it. Watch it in the Orchestrator." % who
			else: setup_note = problem
	open_setup(setup_note)

func open_setup_row():
	open_setup()
	return ""

func start_over():
	if not start_over_armed:
		start_over_armed = true
		return "This saves a backup of your town, then clears it the next time Alderwick starts: the town, factory, dashboard, memories, skills, second brain and jobs. Your keys, connectors, spending history and the residents' work files stay. Choose Start over again to confirm."
	start_over_armed = false
	return "Close and reopen Alderwick to start over. A backup is saved first, and the setup guide runs again." if starnet.guide.request_fresh() else "It could not be requested."

func open_report(note=""):
	removing = null
	report_note = note
	reader_mode = "report"
	reader_body.show()
	ui.queue_redraw()

func report_reader_copy():
	var saved = TownBackup.list()
	var away = away_text()
	var body = "Since you last closed Alderwick\n    "+(away.replace("\n","\n    ") if away!="" else "Nothing new.")
	body += "\n\n"+TownReport.usage(starnet.budget.ledger.get("runs",[]),Time.get_unix_time_from_system()*1000.0)
	var budget = starnet.budget
	body += "\n\nPrices\n    "+("Live list from %s (%d models)." % [Time.get_datetime_string_from_unix_time(int(budget.live_at)).replace("T"," "),budget.live.size()] if budget.live_at>0 else "Built-in list. Press P to fetch OpenRouter's public price list (nothing about you is sent).")
	if budget.live_job!=null: body += "\n    Fetching…"
	body += "\n\nBackups\n    "+("None yet." if saved.is_empty() else "%d saved. Newest: %s" % [saved.size(),saved[0]])
	body += "\n    A backup holds the town, factory, settings, dashboard, memories and personal skills. Not keys, connectors, history or work files.\n    Folder: "+ProjectSettings.globalize_path("user://backups")
	if report_note!="": body = report_note+"\n\n"+body
	return {"title":"Report","subtitle":"From saved records · no model is asked","body":body,"hint":"B   Back up now     R   Restore newest     P   Fetch live prices     G   Layout gallery     Esc   Close"}

func open_layouts(note=""):
	layout_names = LayoutGallery.list(layout_core())
	layout_index = clampi(layout_index,0,maxi(0,layout_names.size()-1))
	layout_note = note
	reader_mode = "layouts"
	reader_body.show()
	ui.queue_redraw()

func layout_core():
	return ProjectSettings.globalize_path(starnet.core_dir())

func layouts_reader_copy():
	var body = "No layouts in the gallery yet. Press P to publish your factory's layout.\n\nFolder: "+LayoutGallery.folder()
	var subtitle = "Factory layouts"
	if not layout_names.is_empty():
		var name = layout_names[layout_index]
		subtitle = "%d of %d" % [layout_index+1,layout_names.size()]
		body = "%s\n%s\n\nEnter installs it the next time Alderwick starts. Your current layout is kept as factory-before-gallery.json.\nFolder: %s" % [name,LayoutGallery.describe(name),LayoutGallery.folder()]
	if layout_note!="": body = layout_note+"\n\n"+body
	return {"title":"Layout gallery","subtitle":subtitle,"body":body,"hint":"↑ / ↓   Browse     Enter   Install at next start     P   Publish your layout     Esc   Close"}

func layouts_key(code):
	if code in [KEY_UP,KEY_DOWN]:
		layout_note = ""
		layout_index = clampi(layout_index+(-1 if code==KEY_UP else 1),0,maxi(0,layout_names.size()-1))
	elif code==KEY_P:
		var name = "layout-"+Time.get_datetime_string_from_system().replace(":","").replace("-","").replace("T","-")
		var problem = LayoutGallery.publish(layout_core(),name)
		open_layouts("Published as %s." % name if problem=="" else "Not published. "+problem)
	elif not layout_names.is_empty():
		var problem = LayoutGallery.request(layout_core(),layout_names[layout_index])
		layout_note = "Close and reopen Alderwick to use %s." % layout_names[layout_index] if problem=="" else "Not installed. "+problem

func report_key(code):
	if code==KEY_G:
		open_layouts()
		return
	if code==KEY_P:
		starnet.budget.want_live(true)
		report_note = "Fetching prices…"
		return
	if code==KEY_B:
		removing = null
		var made = TownBackup.make()
		report_note = "Backed up to "+made+"." if made!="" else "The backup could not be written."
		return
	var saved = TownBackup.list()
	if saved.is_empty(): report_note = "There is no backup yet."
	elif str(removing)!="restore-"+saved[0]:
		removing = "restore-"+saved[0]
		report_note = "Press R again to restore %s the next time Alderwick starts." % saved[0]
	else:
		removing = null
		report_note = "Close and reopen Alderwick to restore it." if TownBackup.request(saved[0]) else "The restore could not be requested."

func orch_buttons():
	var target = starnet.console_resident()
	var onoff = func(value): return "on" if value else "off"
	return [["Crew",KEY_ENTER,"Enter  Message"],["",KEY_T,"T  Steer" if starnet.run_active(target) else "T  Crew goal"],["",KEY_C,"C  Cancel task"],["",KEY_W,"W  Workflow"],
		["",KEY_F6,"F6  Helpers"],["Town tools",KEY_Q,"Q  Quests"],["",KEY_H,"H  Jobs"],["",KEY_I,"I  Inbox"],["",KEY_L,"L  Connectors"],["",KEY_D,"D  Dashboard"],
		["Orchestrator",KEY_M,"M  Memory"],["",KEY_J,"J  History"],["",KEY_K,"K  Skills"],["",KEY_V,"V  Model"],["",KEY_G,"G  Engine"],
		["Settings",KEY_A,"A  Read aloud: "+onoff.call(starnet.ai.read_aloud=="on")],["",KEY_B,"B  Webhooks: "+onoff.call(starnet.ai.webhooks=="on")],
		["",KEY_F,"F  Features"],["",KEY_U,"U  Report"],["",KEY_S,"S  Brain"],["",KEY_ESCAPE,"Esc  Close"]]

func orch_overlay():
	if input_prior_orch!=null and task_edit.visible: return
	if not orch_open or reader_body.visible or (menu and menu.state!=""):
		return
	ui.draw_rect(Rect2(Vector2.ZERO,size),Color(0.0,0.02,0.04,0.84))
	hits.clear()
	var bar = []
	var section = ""
	for row in orch_buttons():
		if row[0]!="": section = row[0]
		if section==console_section and row[1]!=KEY_ESCAPE: bar.append(key_button(row[2].get_slice("  ",1),row[1]))
	var wd = minf(1180,size.x-80)
	var bar_height = 44+button_bar(bar,0,0,wd-40,false)
	var r = Rect2(size.x/2-wd/2,14,wd,size.y-bar_height-76)
	panel(r,"0c1820f5",14,"d9c27a")
	label(r.position.x+28,r.position.y+44,"The Orchestrator",30,"f2e2a8",serif)
	if not task_edit.visible:
		chip(Rect2(r.end.x-340,r.position.y+14,106,34),"Town chat","chat")
		if explorer.mode!=explorer.View.ATLAS: chip(Rect2(r.end.x-226,r.position.y+14,110,34),"Minimize","minimize_console")
		chip(Rect2(r.end.x-108,r.position.y+14,84,34),"Close","key:%d" % KEY_ESCAPE)
	var target = starnet.console_resident()
	var rec = starnet.runs.get(target)
	var st = "Crew ready" if rec==null else rec.status.capitalize()
	if starnet.workflow:
		var flow = starnet.workflow
		var together = " (%d at once)" % flow.group.size() if not flow.group.is_empty() else ""
		if starnet.workflow_active(): st = "%s · %d/%d · %s%s" % [flow.name,flow.position+1,flow.steps.size(),starnet.name_of(target),together]
		elif not starnet.run_active(-1): st = "%s · %s" % [flow.name,flow.status.capitalize()]
	var engine = rec.get("engine","core") if starnet.run_active(target) else starnet.engine_for(target)
	label(r.position.x+30,r.position.y+72,"%s  ·  %s  ·  %s" % ["NATIVE CONNECTION" if engine=="native" else "NODE RELAY",st,starnet.spend_today(engine)],fs(12),"d9c27a",mono,wd-60)
	var model = str(starnet.model_for(target))
	if model!="": label(r.position.x+30,r.position.y+96,"Model  ·  "+model,fs(12),"bfe9f5",mono,wd-60)
	var y = r.position.y+124
	var consent = rec.get("consent") if rec else null
	var card = approval_card(consent,wd-48) if consent!=null else null
	var sched = starnet.schedule_entries()
	var selected_row = selected_schedule_index(sched)
	var first = clampi(selected_row-ORCH_SCHEDULE_ROWS+1,0,maxi(0,sched.size()-ORCH_SCHEDULE_ROWS))
	var last = mini(first+ORCH_SCHEDULE_ROWS,sched.size())
	var row_height = fs(12)+8
	var head_height = fs(14)+22
	var sched_height = head_height+row_height*maxi(1,last-first)+(row_height if starnet.routine_edit_note!="" else 0)+8
	# A long approval card takes the schedule's space, so the card is never cut off.
	if card and card.height>r.end.y-y-sched_height-60: sched_height = 0
	var bottom = r.end.y-sched_height-8
	var board_w = 340.0 if wd>=900 else 0.0
	var main_w = wd-60-(board_w+16 if board_w>0 else 0.0)
	var talk_lines = conversation_lines(rec,main_w)
	if board_w>0: draw_crew_board(Rect2(r.end.x-board_w-24,y-14,board_w,bottom-(y-14)-(card.height+16 if card else 0.0)))
	if rec or not talk_lines.is_empty():
		var lines = talk_lines
		if talk_lines.is_empty():
			label(r.position.x+30,y,"GOAL",fs(11),"7d9ba8",mono)
			label(r.position.x+30,y+24,rec.prompt.left(110),fs(16),"eaf9ff",bold,main_w)
			y += 40
			for l in rec.lines: lines.append([l[0],l[1].to_html(false)])
			var said = rec.text.strip_edges().replace("\n"," ")
			var per = clampi(int(main_w/mono.get_string_size("M",HORIZONTAL_ALIGNMENT_LEFT,-1,fs(13)).x),20,110)
			while said.length()>0 and lines.size()<60:
				lines.append([said.left(per),"eaf9ff"])
				said = said.substr(per)
		else:
			label(r.position.x+30,y,"CONVERSATION",fs(11),"7d9ba8",mono)
			y += 6
		var log_height = fs(13)+7
		var room = maxi(0,int((bottom-y-(card.height+8 if card else 0.0))/log_height))
		for l in lines.slice(maxi(0,lines.size()-room)):
			label(r.position.x+30,y+log_height,l[0].left(118),fs(13),l[1],mono,main_w)
			y += log_height
	if card: draw_journal_approval(Rect2(r.position.x+24,bottom-92,wd-48,92),consent,card)
	if sched_height>0:
		var top = r.end.y-sched_height
		line(Vector2(r.position.x+24,top),Vector2(r.end.x-24,top),"24434f")
		var schedule_title = "SCHEDULED TASKS"
		var actions = []
		if not sched.is_empty():
			schedule_title += "  ·  %d–%d / %d  ·  click or ↑ ↓ to select" % [first+1,last,sched.size()]
			if sched.size()>1: actions = [key_button("↑",KEY_UP),key_button("↓",KEY_DOWN)]
			if selected_row>=0 and sched[selected_row].editable:
				actions += [key_button("P  Resume" if sched[selected_row].paused else "P  Pause",KEY_P),key_button("X  Remove",KEY_X)]
		label(r.position.x+30,top+fs(11)+12,schedule_title,fs(11),"7d9ba8",mono)
		if not actions.is_empty(): button_bar(actions,r.end.x-330,top+5,320)
		var row_y = top+head_height
		if sched.is_empty():
			label(r.position.x+30,row_y+fs(12),starnet.schedule_empty_text(),fs(12),"bfe9f5",mono)
		for i in range(first,last):
			var row = Rect2(r.position.x+24,row_y+(i-first)*row_height,wd-48,row_height)
			if hover=="sched:%d" % i: panel(row,"16303b",4)
			tag(row,"sched:%d" % i)
			var selected_prefix = "› " if i==selected_row else "  "
			label(r.position.x+30,row.position.y+fs(12)+2,selected_prefix+sched[i].line,fs(12),"f2e2a8" if i==selected_row else "bfe9f5",mono,wd-60)
		if starnet.routine_edit_note!="":
			label(r.position.x+30,r.end.y-10,starnet.routine_edit_note,fs(12),"bfe9f5",mono,wd-60)
	task_edit.position = Vector2(r.position.x,r.end.y+8)
	task_edit.size = Vector2(wd-192,36)
	if task_edit.visible: draw_entry_actions(task_edit.position+Vector2(task_edit.size.x+6,0))
	var console_note = task_note
	if starnet.workflow and starnet.workflow.error!="": console_note = starnet.workflow.error
	if console_note!="" and not task_edit.visible: label(r.position.x,r.end.y+32,console_note.left(120),fs(14),"bfe9f5",null,wd)
	if not task_edit.visible:
		var top = size.y-bar_height-10
		panel(Rect2(r.position.x,top-6,wd,bar_height+10),"10242d",9,"39535a")
		var tx = r.position.x+18
		for tab_name in ["Crew","Town tools","Orchestrator","Settings"]:
			chip(Rect2(tx,top,135,32),tab_name,"console_tab:"+tab_name,console_section==tab_name)
			tx += 143
		button_bar(bar,r.position.x+18,top+43,wd-40)

func draw_entry_actions(at):
	chip(Rect2(at,Vector2(90,36)),"Submit","entry_submit")
	chip(Rect2(at+Vector2(96,0),Vector2(90,36)),"Cancel","entry_cancel")

## The talk with the Orchestrator as wrapped lines [text, colour], oldest first, with what it is doing now at the end.
func conversation_lines(rec,width):
	var rows = starnet.chat.rows()
	var live = rec!=null and starnet.run_active(-1)
	if rows.is_empty() and not (live and rec.get("chat_turn",false)): return []
	var per = clampi(int(width/mono.get_string_size("M",HORIZONTAL_ALIGNMENT_LEFT,-1,fs(13)).x),20,110)
	var out = []
	var add = func(head,text,colour):
		var words = (head+"  "+str(text)).replace("\n"," ")
		while words!="":
			out.append([words.left(per),colour])
			words = "     "+words.substr(per).strip_edges() if words.length()>per else ""
		out.append(["","eaf9ff"])
	for row in rows.slice(-12): add.call("You:" if row.who=="you" else "Orchestrator:",row.text,"f2e2a8" if row.who=="you" else "eaf9ff")
	if live:
		for l in rec.lines.slice(-4): out.append([l[0].left(per),l[1].to_html(false)])
		if rec.get("chat_turn",false) and rec.text.strip_edges()!="": add.call("Orchestrator (typing):",rec.text.strip_edges(),"9fe3f0")
		elif not rec.get("chat_turn",false): out.append(["Working on: "+rec.prompt.left(per-12),"9fe3f0"])
	return out

## [state word, colour, detail] for one resident's latest task.
func crew_state(i):
	var rec = starnet.runs.get(i)
	if rec==null: return ["idle","7d9ba8"]
	if rec.get("consent")!=null: return ["needs you","ffc65e"]
	match rec.status:
		"starting","running": return ["working","6dffb0"]
		"failed": return ["failed","ff8a7a"]
		"cancelled": return ["stopped","7d9ba8"]
	return ["done","5ef2ff"]

func draw_crew_board(rect):
	panel(rect,"0a161d",8,"24434f")
	var counts = {}
	for i in w.agents.size():
		var state = crew_state(i)[0]
		counts[state] = counts.get(state,0)+1
	var summary = PackedStringArray()
	for word in ["working","needs you","failed"]:
		if counts.get(word,0)>0: summary.append("%d %s" % [counts[word],word])
	label(rect.position.x+12,rect.position.y+fs(11)+8,"CREW  ·  "+(", ".join(summary) if not summary.is_empty() else "all quiet"),fs(11),"7d9ba8",mono,rect.size.x-24)
	var row_h = fs(13)*2+14
	var fit = maxi(1,int((rect.size.y-34)/row_h))
	board_scroll = clampi(board_scroll,0,maxi(0,w.agents.size()-fit))
	var pulse = 0.55+0.45*sin(Time.get_ticks_msec()*0.007)
	for i in range(board_scroll,mini(board_scroll+fit,w.agents.size())):
		var row = Rect2(rect.position.x+6,rect.position.y+30+(i-board_scroll)*row_h,rect.size.x-12,row_h-4)
		var state = crew_state(i)
		var rec = starnet.runs.get(i)
		if hover=="crew:%d" % i: panel(row,"16303b",5)
		tag(row,"crew:%d" % i)
		dot(Vector2(row.position.x+10,row.position.y+row.size.y/2),5.0 if state[0]!="working" else 4.0+2.0*pulse,state[1])
		label(row.position.x+24,row.position.y+fs(13)+2,w.NAMES[i],fs(13),"eaf9ff",bold,row.size.x-110)
		var word = state[0]
		var wide = mono.get_string_size(word,HORIZONTAL_ALIGNMENT_LEFT,-1,fs(12)).x
		label(row.end.x-wide-8,row.position.y+fs(13)+2,word,fs(12),state[1],mono)
		var detail = starnet.guide.job_for(w.NAMES[i])
		if detail=="": detail = w.ROLES[i%6]
		if rec!=null and state[0]!="idle":
			var seconds = int((rec.get("t1",Time.get_ticks_msec())-rec.get("t0",Time.get_ticks_msec()))/1000.0)
			detail = "%s  ·  %ds  ·  $%.3f" % [str(rec.prompt).replace("\n"," ").left(24),seconds,rec.usd]
		label(row.position.x+24,row.position.y+row.size.y-5,detail,fs(11),"9bb4be",mono,row.size.x-32)
	if w.agents.size()>fit: label(rect.end.x-150,rect.end.y-6,"PgUp / PgDn  %d–%d of %d" % [board_scroll+1,mini(board_scroll+fit,w.agents.size()),w.agents.size()],fs(11),"7d9ba8",mono)

func selected_schedule_index(entries):
	if entries.is_empty(): return -1
	if orch_schedule_id==null: return 0
	return entries.find_custom(func(entry): return is_same(entry.id,orch_schedule_id))

func wrapped_lines(text,width,points=14):
	var lines = []
	# A few line breaks are kept; many would push the card off the screen, so they are marked instead.
	for part in (text.split("\n") if text.count("\n")<6 else PackedStringArray([text.replace("\n"," ⏎ ")])):
		while part!="":
			var split = part.length()
			while split>1 and sans.get_string_size(part.left(split),HORIZONTAL_ALIGNMENT_LEFT,-1,points).x>width:
				split -= 1
			lines.append(part.left(split))
			part = part.substr(split)
	return lines

func approval_card(consent,width):
	var words = starnet.remote.card_text(consent)
	var title = words.title
	var remaining = words.body
	var points = fs(14)
	var buttons = [["Y  Answer" if consent.tool=="brief.ask" else "Y  Allow","card:yes"],["N  Deny","card:no"]]
	var buttons_width = 0.0
	for item in buttons: buttons_width += bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+24
	var titles = wrapped_lines(title,(width-buttons_width-48)*0.92,points)
	var lines = wrapped_lines(remaining,width-32,points)
	var head = maxf(titles.size()*(points+4)+16,points+30)
	return {"titles":titles,"lines":lines,"buttons":buttons,"buttons_width":buttons_width,"head":head,"height":head+lines.size()*(points+4)+10}

## The card grows upward from the bottom of `box`.
func draw_journal_approval(box,consent,card=null):
	if card==null: card = approval_card(consent,box.size.x)
	if not is_same(card_seen,consent):
		card_seen = consent
		card_since = Time.get_ticks_msec()
	var points = fs(14)
	box = Rect2(box.position.x,box.end.y-card.height,box.size.x,card.height)
	panel(box,"3a2a0cf2",8,"ffc65e")
	for row in card.titles.size():
		label(box.position.x+16,box.position.y+points+9+row*(points+4),card.titles[row],points,"ffe2a8",bold)
	button_bar(card.buttons,box.end.x-card.buttons_width-12,box.position.y+7,card.buttons_width+8)
	for row in card.lines.size():
		label(box.position.x+16,box.position.y+card.head+points+row*(points+4),card.lines[row],points,INK)
	return box

func open_model_editor(resident_id):
	model_resident = resident_id
	task_mode = "model"
	task_note = ""
	task_edit.placeholder_text = "Model ID for %s (%s). Leave blank to use the default." % [starnet.name_of(resident_id),starnet.ai.provider]
	task_edit.text = starnet.model_override_of(resident_id)
	task_edit.show()
	task_edit.grab_focus()
	task_edit.select_all()

func open_memory(resident_id):
	reader_mode = "memory"
	memory_resident = resident_id
	memory_index = 0

	memory_native = starnet.request_memory(resident_id)
	reader_body.show()
	ui.queue_redraw()

func open_skills():
	reader_mode = "skills"

	reader_body.show()
	ui.queue_redraw()

func open_connectors():
	removing = null
	reader_mode = "connectors"
	connector_index = 0
	connector_notice = ""
	reader_body.show()
	ui.queue_redraw()

func open_inbox():
	removing = null
	starnet.draft_note = ""
	reader_mode = "inbox"
	inbox_index = 0
	displayed_inbox = {}
	inbox_note = ""
	reader_body.show()
	ui.queue_redraw()

func open_log(mode):
	removing = null
	log_note = ""
	quest_index = 0
	job_index = 0
	reader_mode = mode
	reader_body.show()
	ui.queue_redraw()

func quest_entries():
	var rows = starnet.quests.items.duplicate()
	rows.reverse()
	return rows.filter(func(row): return row.status=="proposed")+rows.filter(func(row): return row.status=="open")+rows.filter(func(row): return row.status=="done")

func quest_reader_copy():
	var rows = quest_entries()
	var body = "No quests yet. Press I to import one, or ask a resident to add one."
	if not starnet.quests.ready: body = "The quest log could not be read."
	var planner = starnet.quest_refresh
	var hint = "I   Import quest     T   Goal     A   Planner %s     Esc   Close" % ("off" if planner.state.on else "on")
	var subtitle = "%d open · %d suggested" % [rows.filter(func(row): return row.status=="open").size(),rows.filter(func(row): return row.status=="proposed").size()]
	shown_id = 0
	if not rows.is_empty():
		quest_index = clampi(quest_index,0,rows.size()-1)
		var row = rows[quest_index]
		shown_id = row.id
		subtitle += " · %d of %d" % [quest_index+1,rows.size()]
		var contract = {"run":"a task bound to it ends normally","artifact":"the file files/%s is written" % row.key,"connector":"connector %s is available" % row.key,
			"skill":"skill %s is enabled" % row.key,"attest":"you confirm it","fact":"a resident saves a memory containing \"%s\"" % row.key}[row.type]
		body = "#%d %s\n%s · for %s · added by %s\nCompletes when %s.\n%s" % [row.id,row.title,row.status.capitalize(),
			row.resident if row.resident!="" else "the town",row.by if row.by!="" else "you",contract,row.desc]
		for step in row.steps: body += "\n%s %s. %s %s" % ["✓" if step.done else "·",step.key,step.label,step.note]
		if row.pending: body += "\n\nProposed as finished:\n"+row.evidence
		if row.note!="": body += "\n\n"+row.note
		if row.status=="open":
			hint = "↑ / ↓   Browse     X   Dismiss     "+hint
			if row.type=="attest": hint = "Enter   Confirm done     "+("N   Not finished     " if row.pending else "")+hint
		elif row.status=="proposed": hint = "Enter   Accept     X   Decline     ↑ / ↓   Browse     "+hint
	var about = "Town planner: %s" % ("on, each look spends from your budget" if planner.state.on else "off")
	if not planner.ready: about = "The planner's saved state could not be read."
	if planner.state.goal!="":
		about += "\nYour goal: %s\nT   Change goal     S   Set steps" % planner.state.goal
		var steps = planner.state.steps
		if not steps.is_empty():
			var finished = steps.filter(func(step): return step.done).size()
			about += "\n%d of %d steps done (%d%%)     F   Current step done     B   Take one back" % [finished,steps.size(),finished*100/steps.size()]
			var current = planner.current_step().get("id","")
			for step in steps: about += "\n%s %s" % ["✓" if step.done else ("▶" if step.id==current else "·"),step.text]
	elif planner.state.northStar!="": about += "\nIt guesses your goal is: %s\nG   Yes, that is it     R   No     T   Say it yourself" % planner.state.northStar
	else: about += "\nNo goal yet. Press T to set one."
	if planner.latest()!="": about += "\nLast: "+planner.latest()
	body = about+"\n\n"+body
	if log_note!="": body = log_note+"\n\n"+body
	var more = []
	if planner.state.goal!="":
		more.append("S   Set steps")
		if not planner.state.steps.is_empty(): more.append_array(["F   Current step done","B   Take one back"])
	elif planner.state.northStar!="": more.append_array(["G   Yes, that is it","R   No"])
	return {"title":"Quest log","subtitle":subtitle,"body":body,"hint":hint,"more":"     ".join(PackedStringArray(more))}

func job_reader_copy():
	var rows = starnet.line_jobs.items.duplicate()
	rows.reverse()
	var body = "No workflow has run yet."
	if not starnet.line_jobs.ready: body = "The job records could not be read."
	var hint = "Esc   Close"
	var subtitle = "%d waiting for you" % rows.filter(func(row): return row.status=="held").size()
	shown_id = 0
	if not rows.is_empty():
		job_index = clampi(job_index,0,rows.size()-1)
		var row = rows[job_index]
		shown_id = row.id
		subtitle += " · %d of %d" % [job_index+1,rows.size()]
		body = "%s · %s\n%s" % [row.name,row.status.capitalize(),row.note]
		for i in row.steps.size(): body += "\n%d. %s · %s · $%.4f" % [i+1,row.steps[i].resident,row.steps[i].status,float(row.steps[i].usd)]
		if row.carry!="": body += "\n\nWork:\n"+row.carry
		if row.status=="held":
			body += "\n\nReviewer:\n"+row.feedback
			hint = "Enter   Approve and continue     B   Send back     X   Drop     ↑ / ↓   Browse     Esc   Close"
		else: hint = "↑ / ↓   Browse     Esc   Close"
	if log_note!="": body = log_note+"\n\n"+body
	return {"title":"Workflow jobs","subtitle":subtitle,"body":body,"hint":hint}

func import_quest():
	if quest_picker==null:
		quest_picker = FileDialog.new()
		quest_picker.title = "Import a quest"
		quest_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		quest_picker.access = FileDialog.ACCESS_FILESYSTEM
		quest_picker.add_filter("*.json","Quest")
		add_child(quest_picker)
		quest_picker.file_selected.connect(func(path):
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null or file.get_length()>65536:
				log_note = "Choose a readable quest JSON file under 64 KB."
				return
			var definition = JSON.parse_string(file.get_as_text().trim_prefix("\ufeff"))
			if not definition is Dictionary:
				log_note = "Choose a quest JSON object."
				return
			var resident = str(definition.get("resident",""))
			if resident!="":
				var found = starnet.find_resident(resident)
				if found<-1:
					log_note = "Resident not found."
					return
				resident = starnet.name_of(found)
			definition.type = definition.get("contract","attest")
			var made = starnet.quests.mint(definition,resident,"")
			log_note = made.get("error","Quest added.")
		)
	quest_picker.popup_centered_ratio(0.7)

## Keys for the quest log and job reader. Returns false for keys they leave to the shared handling.
func log_key(code):
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		log_note = ""
		var direction = -1 if code==KEY_UP else 1
		if reader_mode=="quests": quest_index = maxi(0,quest_index+direction)
		else: job_index = maxi(0,job_index+direction)
		return true
	if reader_mode=="quests":
		match code:
			KEY_I: import_quest()
			KEY_S:
				var planned = starnet.quest_refresh.state
				if planned.goal=="": log_note = "Press T to set a goal first."
				else:
					reader_body.hide()
					reader_body.clear()
					task_mode = "steps"
					task_edit.placeholder_text = "Up to 8 steps toward your goal, separated by ;  then press Enter"
					task_edit.text = "; ".join(PackedStringArray(planned.steps.map(func(step): return step.text)))
					task_edit.show()
					task_edit.grab_focus()
			KEY_F: log_note = "Step marked done." if starnet.quest_refresh.mark_step(true) else ""
			KEY_B: log_note = "Step reopened." if starnet.quest_refresh.mark_step(false) else ""
			KEY_G: log_note = "Goal confirmed." if starnet.quest_refresh.confirm_goal() else ""
			KEY_R: log_note = "Guess rejected." if starnet.quest_refresh.reject_goal() else ""
			KEY_T:
				reader_body.hide()
				reader_body.clear()
				task_mode = "goal"
				task_edit.placeholder_text = "What are you working toward? Press Enter to save, or save it empty to clear it"
				var planner = starnet.quest_refresh.state
				task_edit.text = planner.goal if planner.goal!="" else planner.northStar
				task_edit.show()
				task_edit.grab_focus()
			KEY_A: log_note = starnet.toggle_auto_quests()
			KEY_ENTER,KEY_KP_ENTER:
				if starnet.quests.accept(shown_id): log_note = "Quest accepted."
				else: log_note = "Quest completed." if starnet.quests.confirm(shown_id,true) else ""
			KEY_N: log_note = "Marked as not finished." if starnet.quests.confirm(shown_id,false) else ""
			KEY_X:
				var mark = "quest-%d" % shown_id
				if removing!=mark:
					removing = mark
					log_note = "Press X again to dismiss this quest."
				else:
					removing = null
					log_note = "Quest dismissed." if starnet.quests.dismiss(shown_id) else ""
			_: return false
		return true
	match code:
		KEY_ENTER,KEY_KP_ENTER:
			if starnet.line_jobs.find(shown_id).get("status")=="held":
				log_note = starnet.decide_job(shown_id,"approve")
				if log_note=="": log_note = "Approved."
		KEY_B:
			if starnet.line_jobs.find(shown_id).get("status")=="held":
				held_job = shown_id
				reader_body.hide()
				reader_body.clear()
				task_mode = "send_back"
				task_edit.placeholder_text = "What should change? Press Enter to send the work back"
				task_edit.text = ""
				task_edit.show()
				task_edit.grab_focus()
		KEY_X:
			var mark = "job-%d" % shown_id
			if removing!=mark:
				removing = mark
				log_note = "Press X again to drop this job."
			else:
				removing = null
				log_note = starnet.decide_job(shown_id,"drop")
				if log_note=="": log_note = "Job dropped."
		_: return false
	return true

func inbox_entries():
	return starnet.drafts.visible(starnet.connectors)+starnet.inbox.visible(starnet.connectors)

func inbox_reader_copy():
	var rows = inbox_entries()
	var body = "No messages collected yet."
	var hint = "R   Check watched channels     Esc   Close"
	var subtitle = starnet.inbox.notice
	if not starnet.inbox.readable: body = "The saved inbox could not be read."
	displayed_inbox = {}
	if not rows.is_empty():
		inbox_index = clampi(inbox_index,0,rows.size()-1)
		var row = rows[inbox_index]
		if row.has("status"):
			var entry = starnet.connectors.items[row.connector]
			displayed_inbox = {"draft":row.id}
			subtitle = "%s draft · %d of %d" % [entry.name,inbox_index+1,rows.size()]
			var state = {"waiting":"Waiting to be written","writing":"Being written","ready":"Ready for review","sending":"Sending","failed":"Not sent"}[row.status]
			body = "%s · by %s\n%s%s\nTo %s %s\n\n%s" % [row.title,row.resident,state,": "+row.note if row.note!="" else "",
				"everyone in the Signal group" if starnet.Channels.is_group(entry) else starnet.Channels.platform(entry.kind),entry.channel_id,row.text]
			hint = "↑ / ↓   Browse     X   Discard     R   Check channels     Esc   Close"
			if row.status=="ready": hint = "↑ / ↓   Browse     Enter   Send exactly this     X   Discard     Esc   Close"
		else:
			var assigned = starnet.inbox_resident(row)
			displayed_inbox = {"row":row,"resident":assigned}
			subtitle = "%s · %d of %d" % [row.name,inbox_index+1,rows.size()]
			var from = row.author
			if row.get("sender","") not in ["",row.author]: from += " (sender ID %s)" % row.sender
			body = "%s · %s\n\n%s" % [from,row.timestamp,row.text]
			hint = "↑ / ↓   Browse     R   Check channels     Esc   Close"
			if assigned>=-1:
				body += "\n\nPress Enter to share this text with the configured model for %s to summarize." % starnet.name_of(assigned)
				hint = "↑ / ↓   Browse     Enter   Summarize     R   Check channels     Esc   Close"
	var note = inbox_note if inbox_note!="" else starnet.draft_note
	if note!="": body = note+"\n\n"+body
	return {"title":"Channel inbox","subtitle":subtitle,"body":body,"hint":hint}

func import_connector():
	if connector_picker==null:
		connector_picker = FileDialog.new()
		connector_picker.title = "Import an Alderwick connector"
		connector_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		connector_picker.access = FileDialog.ACCESS_FILESYSTEM
		connector_picker.add_filter("*.json","Connector")
		add_child(connector_picker)
		connector_picker.file_selected.connect(func(path):
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null or file.get_length()>65536:
				connector_notice = "Choose a readable connector JSON file under 64 KB."
				return
			if path.get_file()=="alderwick-plugin.json":
				ask_plugin(path)
				return
			var definition = JSON.parse_string(file.get_as_text().trim_prefix("\ufeff"))
			connector_notice = starnet.save_connector(definition)
			if connector_notice=="": connector_notice = "Connector saved."
		)
	connector_picker.popup_centered_ratio(0.7)

func ask_plugin(path):
	plugin_path = path
	reader_body.hide()
	reader_body.clear()
	task_mode = "plugin_residents"
	task_edit.placeholder_text = "This plugin is a program that will run on your PC. Which residents may ask to use it?"
	task_edit.text = ""
	task_edit.show()
	task_edit.grab_focus()

func connector_reader_copy():
	var rows = starnet.connectors.summaries()
	var body = "No connectors configured."
	if not starnet.connectors.readable:
		body = "The connector settings could not be read."
	elif not rows.is_empty():
		connector_index = clampi(connector_index,0,rows.size()-1)
		var row = rows[connector_index]
		body = "%s · %s\n%s · %s\n%s\nAllowed residents: %s\n\n%d of %d" % [
			row.name,"Enabled" if row.enabled else "Disabled",row.id,row.host,
			connector_kind(row),", ".join(PackedStringArray(row.residents)),connector_index+1,rows.size()]
	if connector_notice!="": body = connector_notice+"\n\n"+body
	return {"title":"External connectors","subtitle":"Data and messaging","body":body,
		"hint":"I   Import     C   Catalog     ↑ / ↓   Browse     P   Enable / disable     X   Remove     Esc   Close"}

func open_catalog(note=""):
	if catalog.is_empty():
		var saved = JSON.parse_string(FileAccess.get_file_as_string("res://connector_catalog.json"))
		if saved is Array: catalog = saved
	removing = null
	connector_notice = note
	reader_mode = "catalog"
	reader_body.show()
	ui.queue_redraw()

func catalog_reader_copy():
	var body = "The catalog could not be read."
	var subtitle = ""
	if not catalog.is_empty():
		catalog_index = clampi(catalog_index,0,catalog.size()-1)
		var row = catalog[catalog_index]
		subtitle = "%d of %d" % [catalog_index+1,catalog.size()]
		body = "%s · %s%s\n%s\n\n%s\n%s\n\nThe service receives what you approve sending in each call." % [row.name,row.category,
			" · already added" if starnet.connectors.items.has(row.id) else "",row.about,row.url,
			"Needs an API key from the service." if row.key else ("Needs you to sign in. Use Settings > Sign-in after adding it." if row.get("oauth",false) else "No key needed.")]
	if connector_notice!="": body = connector_notice+"\n\n"+body
	return {"title":"Connector catalog","subtitle":subtitle,"body":body,"hint":"Enter   Add     ↑ / ↓   Browse     Esc   Close"}

func ask_catalog(mode,placeholder,text):
	if (mode.begins_with("setup_") or mode=="newres_answer") and input_prior_orch==null:
		input_prior_orch = orch_open
		orch_open = true
	reader_body.hide()
	reader_body.clear()
	task_mode = mode
	task_edit.placeholder_text = placeholder
	task_edit.secret = mode=="catalog_key"
	task_edit.text = text
	task_edit.show()
	task_edit.grab_focus()

func catalog_add():
	if catalog.is_empty(): return
	var row = catalog[catalog_index]
	if starnet.connectors.items.has(row.id):
		connector_notice = "%s is already added. Remove it first to set it up again." % row.name
		return
	catalog_pick = row.duplicate()
	ask_catalog("catalog_residents","Who may use %s? Resident names or Orchestrator, separated by commas" % row.name,"Orchestrator")

## Takes the residents, then the key when one is needed, and saves the connector. Nothing is contacted.
func catalog_entry(text):
	if task_mode=="catalog_residents":
		catalog_pick.residents = Array(text.split(",",false)).map(func(name): return name.strip_edges()).filter(func(name): return name!="")
		if catalog_pick.residents.is_empty() or not catalog_pick.residents.all(func(name): return starnet.find_resident(name)>=-1):
			task_edit.hide()
			task_mode = "task"
			open_catalog("Nothing was added. Use resident names or Orchestrator.")
			return
		if catalog_pick.key:
			ask_catalog("catalog_key","Paste the %s API key, then press Enter" % catalog_pick.name,"")
			return
		text = ""
	var needs_key = catalog_pick.key
	task_edit.hide()
	task_edit.text = ""
	task_mode = "task"
	var problem = "No key was entered."
	if not needs_key or text.strip_edges()!="":
		problem = "It was added meanwhile." if starnet.connectors.items.has(catalog_pick.id) else starnet.connectors.register({"id":catalog_pick.id,"kind":"mcp",
			"name":catalog_pick.name,"url":catalog_pick.url,"residents":catalog_pick.residents,"bearer":text.strip_edges(),
			"oauth":catalog_pick.get("oauth",false),"keyHeader":catalog_pick.get("keyHeader","")},starnet)
	open_catalog("%s added." % catalog_pick.name if problem=="" else "Nothing was added. "+problem)

func open_dashboard():
	removing = null
	connector_notice = ""
	dashboard_index = 0
	reader_mode = "widgets"
	reader_body.show()
	ui.queue_redraw()

func widget_reader_copy():
	var board = starnet.widgets
	var body = "Nothing on the dashboard yet. Ask a resident to show a figure there."
	if not board.ready: body = "The dashboard file could not be read."
	elif not board.items.is_empty():
		dashboard_index = clampi(dashboard_index,0,board.items.size()-1)
		body = board.describe(dashboard_index,int(Time.get_unix_time_from_system()))
	if connector_notice!="": body = connector_notice+"\n\n"+body
	return {"title":"Dashboard","subtitle":"%d readouts · reported by residents" % board.items.size(),"body":body,"hint":"↑ / ↓   Select     X   Remove     Esc   Close"}

func dashboard_key(code):
	var items = starnet.widgets.items
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		connector_notice = ""
		dashboard_index = clampi(dashboard_index+(-1 if code==KEY_UP else 1),0,maxi(0,items.size()-1))
	elif not items.is_empty():
		var id = items[clampi(dashboard_index,0,items.size()-1)].id
		if removing!="widget-"+id:
			removing = "widget-"+id
			connector_notice = "Press X again to remove this readout."
		else:
			removing = null
			connector_notice = "Removed." if starnet.widgets.remove(id) else "Could not remove it."

func connector_kind(row):
	if row.kind=="mcp": return "MCP local program tools" if row.get("local",false) else "MCP server tools"
	if row.kind=="read": return "Read-only data"
	if row.kind=="images": return "Image service"
	if row.kind=="shell": return "Runs PowerShell commands you approve"
	if row.kind=="api": return "Keyed web requests under %s" % row.base
	if row.kind=="browser": return "Isolated browser for pages and apps you approve"
	if row.kind=="desktop": return "Sees your screen and uses your mouse and keyboard when you approve"
	if row.kind=="speech": return "Speaks text into sound files you approve"
	if row.kind=="gmail": return "Gmail: reads and sends mail you approve"
	var abilities = ("send" if row.send else "")+(" and " if row.send and row.receive else "")+("read" if row.receive else "")
	var automatic = " · replies by itself, up to %d an hour" % row.autoSend if row.has("autoSend") else ""
	return "%s channel (%s)%s%s" % [starnet.Channels.platform(row.kind),abilities," · watched" if row.get("watch",false) else "",automatic]

const KIND_NAMES = {"shell":"Shell commands","mcp":"MCP tools","api":"Web API requests","images":"Image service","read":"Read-only data",
	"browser":"Browser","desktop":"Desktop control","gmail":"Gmail","speech":"Speech files"}

func open_features():
	removing = null
	feature_pick = null
	feature_notice = ""
	reader_mode = "features"
	reader_body.show()
	ui.queue_redraw()

func feature(id,name,on,detail,action=null,verb=""):
	return {"id":id,"name":name,"on":on,"detail":detail,"action":action,"verb":verb if verb!="" else ("Turn off" if on else "Turn on")}

## Everything the player has to opt into. A new capability is one more row here; "action" returns the note to show.
func feature_rows():
	var planner = starnet.quest_refresh
	var rows = [
		feature("webhooks","Webhooks",starnet.ai.webhooks=="on","Other programs on this PC can start scheduled workflows.",starnet.toggle_webhooks),
		feature("read_aloud","Read aloud",starnet.ai.read_aloud=="on","A Windows voice reads finished replies.",starnet.toggle_read_aloud),
		feature("planner","Town planner",planner.ready and planner.state.on,"Suggests quests; each look spends from your model budget." if planner.ready else "Its saved state could not be read.",
			starnet.toggle_auto_quests if planner.ready else null)]
	if not starnet.connectors.readable:
		rows.append(feature("connectors","Connectors",false,"The connector settings could not be read."))
	else:
		var found = starnet.connectors.summaries()
		var kinds = ["shell","mcp","api","images","read"]
		for row in found:
			if not starnet.Channels.KINDS.has(row.kind) and row.kind not in kinds: kinds.append(row.kind)
		for kind in kinds:
			var title = KIND_NAMES.get(kind,str(kind).capitalize())
			var matching = found.filter(func(row): return row.kind==kind)
			if matching.is_empty(): rows.append(feature("kind-"+kind,title,false,"None added."))
			for row in matching: rows.append(connector_feature(row,title))
		var channels = found.filter(func(row): return starnet.Channels.KINDS.has(row.kind))
		if channels.is_empty(): rows.append(feature("channels","Message channels",false,"None added."))
		for row in channels:
			rows.append(connector_feature(row,starnet.Channels.platform(row.kind)+" channel"))
			if row.has("autoSend"):
				rows.append(feature("auto-"+row.id,"Replies by itself · "+row.name,row.enabled,"Up to %d an hour without asking you.%s" % [row.autoSend,"" if row.enabled else " Channel is off."],
					stop_channel_flag.bind(row.id,"auto_send"),"Turn off"))
			if row.get("live",false):
				rows.append(feature("live-"+row.id,"Live checking · "+row.name,row.enabled,"Reads the channel every few seconds."+("" if row.enabled else " Channel is off."),
					stop_channel_flag.bind(row.id,"live"),"Turn off"))
	# While remote access is on, its connection details come first so they are on screen.
	var access = access_rows()
	if starnet.remote.running(): rows = access+rows
	else: rows.append_array(access)
	var loops = starnet.wall_schedules.items.filter(func(item): return item.has("loop"))
	if loops.is_empty(): rows.append(feature("loops","Loops",false,"None scheduled."))
	for item in loops:
		var over = item.loop.get("over","")
		var detail = "Round %d of %d, $%.2f of $%.2f spent." % [int(item.loop.runs),int(item.loop.max),item.loop.spent,item.loop.usd]
		rows.append(feature("loop-%d" % int(item.id),"Loop · "+str(item.name),over=="" and not item.paused,detail+(" Ended: "+over if over!="" else ""),
			toggle_loop.bind(int(item.id),item.paused) if over=="" else null,"Resume" if item.paused else "Pause"))
	return rows

## Remote access, dictation, files from channels and connector sign-in.
func access_rows():
	var remote = starnet.remote
	var rows = [feature("setup_guide","Setup guide",starnet.guide.done(),"Name, AI, a few questions, a job for each resident and a first task. Safe to run again.",open_setup_row,"Open guide"),
		feature("start_over","Start over",false,"Saves a backup, then clears the town at the next start and runs the guide again. Keys and spending history stay.",start_over,"Start over"),
		feature("remote","Remote access",remote.running(),"Anyone with the token who can reach it can start tasks and approve actions.",remote.toggle),
		feature("remote_network","Remote access on your network",remote.network,"Off: this PC only. Change it while remote access is off.",remote.toggle_network,"This PC only" if remote.network else "Use network")]
	rows.append(feature("remote_anywhere","Remote access from anywhere (Tailscale)",remote.anywhere,"Needs Tailscale on this PC and on your phone, signed in to the same account. Only your own devices can connect. Change it while remote access is off.",remote.toggle_anywhere,"Stop using Tailscale" if remote.anywhere else "Use Tailscale"))
	rows.append(feature("phone","Phone link (QR code)",remote.phone_link()!="","Scan it with your phone's camera. The code holds the token, so show it only to yourself.",open_phone,"Show QR code"))
	# The token and certificate fingerprint must be readable in full, so each long one gets its own rows.
	for line in remote.details():
		var half = 60
		for start in range(0,line.length(),half):
			rows.append(feature("remote-info-%d" % rows.size(),"Connect with" if start==0 else "…",true,line.substr(start,half)))
	rows.append(feature("dictation","Dictation",starnet.ai.get("dictation","")=="on","Hold F9 in a text box. The words go into the box for you to send.",starnet.dictation.toggle))
	var saved = starnet.media_files().size()
	rows.append(feature("media","Files from channels",saved>0,"%d saved. Residents get one only when you copy it." % saved,open_media if saved>0 else null,"Open"))
	if not starnet.connectors.readable: return rows
	for row in starnet.connectors.summaries():
		if not row.get("oauth",false): continue
		var done = starnet.signed_in(row.id)
		rows.append(feature("signin-"+row.id,"Sign-in · "+row.name,done,"Signed in." if done else "Not signed in.",starnet.start_sign_in.bind(row.id),"Sign in again" if done else "Sign in"))
	var status = starnet.sign_in_status()
	if not status.is_empty():
		var waiting = status.state=="waiting"
		rows.append(feature("signin-status","Sign-in progress",waiting,str(status.message)+(" At "+str(status.server) if waiting else ""),starnet.open_sign_in if waiting else null,"Open browser"))
		if waiting: rows.append(feature("signin-cancel","Stop signing in",true,"Closes the waiting sign-in.",starnet.cancel_sign_in,"Cancel"))
	return rows

func open_media():
	removing = null
	connector_notice = ""
	media_index = 0
	reader_mode = "media"
	return ""

func media_reader_copy():
	var rows = starnet.media_files()
	var body = "No files have been saved from channels."
	if not rows.is_empty():
		media_index = clampi(media_index,0,rows.size()-1)
		var lines = PackedStringArray()
		# The selected file is first, so the one an action touches is always in view.
		for i in rows.size():
			var row = rows[(media_index+i)%rows.size()]
			lines.append("%s %s · %d KB · from %s" % ["›" if i==0 else " ",row.file,row.bytes/1024+1,row.connector])
		body = "\n".join(lines)+"\n\nFiles from other people are not checked for malware. Alderwick never opens or runs them."
	if connector_notice!="": body = connector_notice+"\n\n"+body
	return {"title":"Files from channels","subtitle":"%d saved" % rows.size(),"body":body,"hint":"↑ / ↓   Select     C   Copy to a resident     X   Delete     Esc   Close"}

func media_key(code):
	var rows = starnet.media_files()
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		connector_notice = ""
		media_index = clampi(media_index+(-1 if code==KEY_UP else 1),0,maxi(0,rows.size()-1))
		return
	if rows.is_empty(): return
	var row = rows[clampi(media_index,0,rows.size()-1)]
	if code==KEY_C:
		media_pick = row
		reader_body.hide()
		reader_body.clear()
		task_mode = "media_copy"
		task_edit.placeholder_text = "Which resident gets %s? Type a name, then press Enter" % row.file
		task_edit.text = ""
		task_edit.show()
		task_edit.grab_focus()
	elif removing!="media-"+row.file:
		removing = "media-"+row.file
		connector_notice = "Press X again to delete this file."
	else:
		removing = null
		var problem = starnet.delete_media(row.connector,row.file)
		connector_notice = "Deleted." if problem=="" else problem

func connector_feature(row,title):
	return feature("connector-"+row.id,title+" · "+row.name,row.enabled,"For "+", ".join(PackedStringArray(row.residents))+".",
		func():
			var problem = starnet.connectors.set_enabled(row.id,not row.enabled)
			return problem if problem!="" else ("Connector disabled." if row.enabled else "Connector enabled."))

## Removes one automatic behaviour from a saved channel. Importing its file again is the only way to turn it back on.
func stop_channel_flag(id,key):
	if not starnet.connectors.items.has(id): return "Unknown connector."
	var updated = starnet.connectors.items.duplicate()
	updated[id] = updated[id].duplicate()
	updated[id].erase(key)
	var problem = starnet.connectors.save(updated)
	if problem!="": return problem
	if key=="auto_send":
		for item in starnet.drafts.items.duplicate():
			if item.connector==id and item.get("auto",false): starnet.drafts.update(item.id,{"auto":false})
	return "Turned off. Import the connector file again to turn it back on."

func toggle_loop(id,paused):
	starnet.toggle_schedule({"id":"wall-%d" % id,"paused":paused})
	return starnet.routine_edit_note

func toggle_feature(id):
	for row in feature_rows():
		if row.id==id and row.action!=null:
			feature_notice = str(row.action.call())
			return

func selected_feature(rows):
	if rows.is_empty(): return -1
	if feature_pick==null: return 0
	return rows.map(func(row): return row.id).find(feature_pick)

func feature_key(code):
	var rows = feature_rows()
	var index = selected_feature(rows)
	if code in [KEY_UP,KEY_DOWN]:
		feature_notice = ""
		start_over_armed = false
		if not rows.is_empty(): feature_pick = rows[clampi(index+(-1 if code==KEY_UP else 1),0,rows.size()-1)].id
	elif index>=0:
		feature_pick = rows[index].id
		toggle_feature(feature_pick)

func open_phone():
	if starnet.remote.phone_link()=="": return "Turn on remote access first, set to your network or to Tailscale. This PC only has no link for a phone."
	reader_mode = "phone"
	reader_body.show()
	return ""

func phone_reader_copy():
	var remote = starnet.remote
	var body = "1. Point your phone's camera at the code and open the link.\n2. The phone will warn about the certificate. It is Alderwick's own. Compare the fingerprint below, then choose Advanced and continue.\n3. The page signs itself in. Then you can send tasks, approve or deny cards and cancel runs."
	body += "\n\n" + ("This works from anywhere. Tailscale must be running on the phone, signed in to the same account." if remote.anywhere else "This works only on the same Wi-Fi. To use it from anywhere, turn on Tailscale in Features.")
	body += "\n\nAnyone who sees this code can control Alderwick while remote access is on. Do not share a picture of it, and turn remote access off when you are done.\n\nCertificate SHA-256\n"+remote.fingerprint
	return {"title":"Phone link","subtitle":remote.status_line(),"body":body,"hint":"Esc   Close"}

## Draws the QR code at the right of the panel and returns the width it took, 0 when the link does not fit a code.
func draw_phone_qr(r,top):
	var link = starnet.remote.phone_link()
	if phone_cache.link!=link: phone_cache = {"link":link,"grid":Qr.matrix(link)}
	var grid = phone_cache.grid
	if grid.is_empty(): return 0
	var cell = 7
	var side = (grid.size()+8)*cell
	var origin = Vector2(r.end.x-side-30,top)
	ui.draw_rect(Rect2(origin,Vector2(side,side)),Color.WHITE)
	for y in grid.size():
		for x in grid.size():
			if grid[y][x]: ui.draw_rect(Rect2(origin+Vector2((x+4)*cell,(y+4)*cell),Vector2(cell,cell)),Color.BLACK)
	return side

func feature_reader_copy():
	var rows = feature_rows()
	return {"title":"Features","subtitle":"%d of %d on · nothing here is needed to play" % [rows.filter(func(row): return row.on).size(),rows.size()],
		"body":"","rows":rows,"hint":"↑ / ↓   Select     Enter   Switch selected     Esc   Close"}

func draw_features(r,rows,top,bottom):
	if feature_notice!="":
		label(r.position.x+30,top+fs(14),feature_notice,fs(14),"ffc65e",null,r.size.x-60)
	top += fs(14)+14
	var row_height = fs(15)+fs(13)+20
	var fit = maxi(1,int((bottom-top)/row_height))
	var index = selected_feature(rows)
	var first = clampi(index-fit+1,0,maxi(0,rows.size()-fit))
	# Wide enough for the longest verb on any row.
	var button_width = rows.reduce(func(widest,row): return maxf(widest,bold.get_string_size(row.verb,HORIZONTAL_ALIGNMENT_LEFT,-1,fs(14)).x),0.0)+30
	for i in range(first,mini(first+fit,rows.size())):
		var row = rows[i]
		var box = Rect2(r.position.x+20,top+(i-first)*row_height,r.size.x-40,row_height-4)
		panel(box,"16303b" if i==index or hover=="pick:"+row.id else "10232d",6,"5ef2ff" if i==index else "")
		tag(box,"pick:"+row.id)
		label(box.position.x+12,box.position.y+box.size.y/2+fs(15)*0.35,"ON" if row.on else "OFF",fs(15),"6dffb0" if row.on else MUTED,bold)
		var room = box.size.x-button_width-110
		label(box.position.x+76,box.position.y+fs(15)+5,row.name,fs(15),INK,bold,room)
		label(box.position.x+76,box.position.y+fs(15)+fs(13)+11,row.detail,fs(13),MUTED,sans,room)
		if row.action!=null: button_bar([[row.verb,"toggle:"+row.id]],box.end.x-button_width,box.position.y+(box.size.y-fs(14)-14)/2,button_width)
	if rows.size()>fit:
		label(r.position.x+30,bottom+fs(12)-2,"Rows %d–%d of %d" % [first+1,mini(first+fit,rows.size()),rows.size()],fs(12),MUTED,mono)

func open_history(resident_id):
	reader_mode = "history"
	history_resident = resident_id
	history_index = 0

	reader_body.show()
	ui.queue_redraw()

func memory_snapshot():
	return {"records":memory_native}

func draw_reader():
	var interview = reader_mode in ["newres","setup"]
	if interview and (reader_body.visible or (task_edit.visible and input_prior_orch!=null)) and menu.state=="":
		interview_view.draw(self)
		return
	if not reader_body.visible: return
	hits.clear()
	ui.draw_rect(Rect2(Vector2.ZERO,size),Color(0.0,0.02,0.04,0.86))
	var wd = minf(1000,size.x-80)
	var r = Rect2((size.x-wd)/2,24,wd,size.y-48)
	panel(r,"10242df9",14,"45626a")
	panel(Rect2(r.position,Vector2(wd,87)),"19343b",12)
	var copy
	match reader_mode:
		"skills": copy = skill_reader_copy()
		"history": copy = history_reader_copy()
		"connectors": copy = connector_reader_copy()
		"catalog": copy = catalog_reader_copy()
		"layouts": copy = layouts_reader_copy()
		"brain": copy = brain_reader_copy()
		"widgets": copy = widget_reader_copy()
		"report": copy = report_reader_copy()
		"inbox": copy = inbox_reader_copy()
		"quests": copy = quest_reader_copy()
		"jobs": copy = job_reader_copy()
		"features": copy = feature_reader_copy()
		"phone": copy = phone_reader_copy()
		"media": copy = media_reader_copy()
		_: copy = memory_reader_copy()
	label(r.position.x+28,r.position.y+43,copy.title,31,INK,serif,wd-260)
	if explorer.mode!=explorer.View.ATLAS:
		chip(Rect2(r.end.x-210,r.position.y+16,105,34),"Minimize","minimize_reader")
	chip(Rect2(r.end.x-97,r.position.y+16,74,34),"Close","key:%d" % KEY_ESCAPE)
	label(r.position.x+30,r.position.y+74,copy.subtitle,fs(13),MUTED,mono,wd-60)
	line(Vector2(r.position.x+24,r.position.y+86),Vector2(r.end.x-24,r.position.y+86),"24434f")
	var shown = [reader_mode,copy.hint,copy.get("more",""),copy.body,copy.get("rows",[]).map(func(row): return row.id)].hash()
	if shown!=reader_seen:
		reader_seen = shown
		reader_since = Time.get_ticks_msec()
	var buttons = hint_buttons(copy.hint)
	if copy.get("more","")!="": buttons = hint_buttons(copy.more)+buttons
	buttons = buttons.filter(func(item): return item[1]!="key:%d" % KEY_ESCAPE)
	var buttons_height = button_bar(buttons,r.position.x+24,0,wd-48,false)
	var buttons_top = r.end.y-buttons_height-14
	line(Vector2(r.position.x+24,buttons_top-10),Vector2(r.end.x-24,buttons_top-10),"39535a")
	button_bar(buttons,r.position.x+24,buttons_top,wd-48)
	var top = r.position.y+98
	reader_body.position = Vector2(r.position.x+30,top)
	reader_body.size = Vector2.ZERO if copy.has("rows") else Vector2(wd-60,buttons_top-top-10)
	if reader_mode=="phone": reader_body.size.x = wd-60-draw_phone_qr(r,top)-24
	if copy.has("rows"): draw_features(r,copy.rows,top,buttons_top-fs(12)-8)
	if reader_body.text!=copy.body:
		reader_body.text = copy.body
		if copy.body!="": reader_body.scroll_to_line(0)

func memory_reader_copy():
	var records = memory_snapshot().records
	var body = "No saved memories."
	var subtitle = "Shared resident memory"
	if not records.is_empty():
		memory_index = clampi(memory_index,0,records.size()-1)
		body = str(records[memory_index].body)
		subtitle += "  ·  %d of %d" % [memory_index+1,records.size()]
	return {"title":starnet.name_of(memory_resident)+" · Memory","subtitle":subtitle,"body":body,
		"hint":"↑ / ↓   Browse     R   Refresh     M / Esc   Close"}

func skill_reader_copy():
	var skills = starnet.packaged_skills()
	var hint = "↑ / ↓   Browse skills      K / Esc   Close"
	if skills.is_empty():
		return {"title":"Skills","subtitle":"","body":"No bundled skills were found.","hint":hint}
	var skill = skills[skill_index]
	var enabled = starnet.skill_preference(skill)
	var source = starnet.skill_preference_source()
	var subtitle = "%s  ·  %d of %d  ·  %s" % [skill.category,skill_index+1,skills.size(),source]
	var needs = ", ".join(PackedStringArray(skill.get("requires",[])))
	var body = skill.description+"\n\n"+("Enabled" if enabled else "Disabled")
	if needs!="": body += "\nRequired station gear: "+needs
	if not starnet.NativeTools.skill_fits(skill,true): body += "\nThis skill requires gear unavailable to Alderwick's native runner."
	elif not starnet.connected(): body += "\nConnect Alderwick Core to change this setting."
	if starnet.skill_edit_note!="": body += "\n\n"+starnet.skill_edit_note
	if starnet.can_toggle_skill(skill):
		hint += "      Enter   " + ("Disable" if enabled else "Enable")
	return {"title":skill.name,"subtitle":subtitle,"body":body,"hint":hint}

## Stars (1 to 5, or 0 to clear) for the run shown in history, kept with its saved record.
func rate_run(stars):
	var rows = starnet.run_history(history_resident).get("runs",[])
	if rows.is_empty(): return
	var row = rows[clampi(history_index,0,rows.size()-1)]
	if stars==0: row.erase("rating")
	else: row.rating = float(stars)
	starnet.budget.save_ledger()

func history_reader_copy():
	var snapshot = starnet.run_history(history_resident)
	var rows = snapshot.get("runs",[])
	var subtitle = "Recent runs"
	var notice = str(snapshot.get("message",""))
	var body = notice if notice!="" else "No recent runs."
	if not rows.is_empty():
		history_index = clampi(history_index,0,rows.size()-1)
		var row = rows[history_index]
		var engine = row.get("engine","native")
		var reason = str(row.get("end",""))
		var outcome = {"done":"Completed","end":"Completed","error":"Failed","cancelled":"Cancelled",
			"max_turns":"Turn limit","budget":"Budget stop"}.get(reason,reason.capitalize())
		subtitle += "  ·  %s  ·  %d of %d  ·  %s" % ["Native" if engine=="native" else "Node relay",history_index+1,rows.size(),outcome]
		var task = str(row.get("title","")).strip_edges()
		body = task if task!="" else "Task title unavailable."
		var at = str(row.get("at","")).replace("T"," ")
		var model = str(row.get("model","")).strip_edges()
		body += "\n\n%s%s" % [at,("  ·  "+model) if at!="" and model!="" else model]
		var tokens = int(row.get("in",0))+int(row.get("out",0))
		var cost = "$%.4f" % float(row.get("usd",0))
		if row.get("unmetered",false): cost = "unmetered"
		elif row.get("unpriced",false): cost = "price unavailable"
		elif row.get("usageMissing",false): cost = "at least "+cost
		elif row.get("source")=="estimate": cost = "estimated "+cost
		body += "\n%d tokens  ·  %s" % [tokens,cost]
		body += "\nRating: "+("★".repeat(int(row.rating))+"☆".repeat(5-int(row.rating)) if row.get("rating") is float else "not rated. Press 1 to 5 to rate this work.")
		body += history_outputs_copy(row)
		var reply = str(row.get("preview","")).strip_edges()
		if reply!="": body += "\n\n"+reply
		if notice!="": body = notice+"\n\n"+body
	return {"title":starnet.name_of(history_resident)+" · Run history","subtitle":subtitle,"body":body,
		"hint":"↑ / ↓   Browse runs      1-5   Rate (0 clears)      J / Esc   Close"}

func history_outputs_copy(row):
	var sections = PackedStringArray()
	var note = row.get("deliverable")
	if note is Dictionary:
		var title = str(note.get("title","")).strip_edges()
		var summary = str(note.get("summary","")).strip_edges()
		if title!="":
			sections.append("Deliverable note\n"+title+("\n"+summary if summary!="" else ""))
	var artifacts = row.get("artifacts",[])
	if artifacts is Array:
		var outputs = PackedStringArray()
		for artifact in artifacts:
			if not artifact is Dictionary: continue
			var location = str(artifact.get("path",artifact.get("target",""))).strip_edges()
			if location!="":
				outputs.append("• "+location)
		if not outputs.is_empty(): sections.append("Recorded outputs\n"+"\n".join(outputs))
	return "\n\n"+"\n\n".join(sections) if not sections.is_empty() else ""

func time_text(t):
	return TownContext.clock(t)

func paint():
	hits.clear()
	if menu and menu.state!="": return
	if explorer.mode!=explorer.View.ATLAS:
		field_hud()
		return
	rect(Rect2(0,0,size.x,header),"08141b")
	line(Vector2(0,header),Vector2(size.x,header),"2d5a68")
	panel(Rect2(22,17,42,42),"12303b",11,"5ef2ff")
	emblem(Vector2(43,39),18,"5ef2ff")
	label(77,45,"Alderwick",34,"eaf9ff",serif)
	line(Vector2(242,23),Vector2(242,53),"24434f")
	chip(Rect2(259,21,150,33),"Return to town  [M]","return")
	chip(Rect2(420,21,86,33),"Chat","chat")
	var status_x = size.x-341
	dot(Vector2(status_x,38),4,"b7ca84" if w.speed>0 else "dfb77a")
	label(status_x+12,43,"Town live" if w.speed>0 else "Paused",15,"cfe6ee",bold)
	line(Vector2(size.x-232,24),Vector2(size.x-232,52),"24434f")
	label(size.x-214,43,"DAY %02d" % (1+int((540+w.seconds*1.7)/1440)),14,"7d9ba8",mono)
	label(size.x-142,44,time_text(w.seconds),18,"eaf9ff",mono)
	chip(Rect2(size.x-72,21,50,33),"Ⅱ" if w.speed>0 else "▶","pause",false)
	rect(Rect2(0,header,side,size.y-header-footer),PAPER)
	label(23,header+38,"Town desk",29,INK,serif)
	label(24,header+64,"6 workplaces   /   %d agents" % w.agents.size(),14,MUTED)
	var tabs_y = header+86
	for i in 4:
		var tw = (side-42)/4
		var r = Rect2(21+i*tw,tabs_y,tw,34)
		if tab==i: panel(r,"18323d",5,"2d5a68")
		label(r.position.x+7,r.position.y+22,["Places","People","Journal","Core"][i],14,INK if tab==i else MUTED,bold if tab==i else sans)
		tag(r,"tab"+str(i))
	var y = tabs_y+62
	var systems = starnet_systems()
	if tab==3:
		var col = {"connected":"6dffb0","searching":"ffc65e","error":"ff8a7a","off":"7d9ba8"}[starnet.state]
		dot(Vector2(28,y-4),4,col)
		label(38,y,"CORE  ·  "+starnet.state.to_upper(),12,col,mono)
		label(24,y+18,starnet.detail.left(44),11,MUTED)
		label(24,y+34,"%d modules  ·  %d systems" % [starnet.catalog.get("count",0),systems.size()],11,MUTED,mono)
		y += 40
	else: label(24,y,["WORKPLACE DIRECTORY","RESIDENT DIRECTORY","TOWN JOURNAL",""][tab],12,MUTED,mono)
	y += 13
	var rowh = [56,40,61,46][tab]
	list_rect = Rect2(12,y,side-24,size.y-footer-63-y-(40 if tab==1 else 0))
	var count = [6,w.agents.size(),w.events.size(),systems.size()][tab]
	var capacity = maxi(1,int(list_rect.size.y/rowh))
	scroll = clampi(scroll,0,maxi(0,count-capacity))
	for i in range(scroll,mini(count,scroll+capacity)):
		var r = Rect2(12,y,side-24,rowh-2)
		var id = ["place","agent","event","system"][tab]+str(i)
		if (tab<2 or tab==3) and (hover==id or (selected==i and selected_type==["place","agent","event","system"][tab])):
			panel(r,"16303b",6)
		if tab==0:
			stamp(Vector2(44,y+26),i)
			label(73,y+23,w.PLACES[i],16,INK,bold)
			label(73,y+42,w.ROLES[i],13,MUTED)
			label(side-40,y+33,"›",21,MUTED)
			tag(r,id)
		elif tab==1:
			dot(Vector2(36,y+18),12,w.TONES[i%6])
			label(32,y+23,w.NAMES[i].left(1),13,"ffffff",bold)
			label(58,y+22,w.NAMES[i],15,INK,bold)
			label(side-102,y+22,w.recreation.VERBS[w.agents[i].activity] if w.agents[i].leisure=="playing" else ("Walking" if w.agents[i].walk else ("At desk" if w.agents[i].at_desk else "Working")),13,MUTED)
			tag(r,id)
		elif tab==3:
			var sysname = systems[i][0]
			var st = starnet.system_status(sysname)
			dot(Vector2(30,y+15),5,st[1].to_html(false))
			label(44,y+20,sysname,14,INK,bold)
			label(side-60,y+20,str(systems[i][1]),12,MUTED,mono)
			label(44,y+37,st[0].left(36),11,MUTED)
			tag(r,id)
		else:
			label(24,y+16,time_text(w.events[i][0]),12,MUTED,mono)
			var msg = w.events[i][1]
			var wrap = msg.rfind(" ",30) if msg.length()>32 else -1
			label(24,y+34,msg.substr(0,wrap) if wrap>0 else msg,14,INK,sans,side-46)
			if wrap>0: label(24,y+51,msg.substr(wrap+1),14)
		y+=rowh
		line(Vector2(24,y-1),Vector2(side-24,y-1),LINE)
	if count>capacity:
		var nav_y = size.y-footer-54
		chip(Rect2(23,nav_y,38,29),"↑","up")
		chip(Rect2(66,nav_y,38,29),"↓","down")
		label(116,nav_y+20,"%d–%d / %d" % [scroll+1,min(count,scroll+capacity),count],12,MUTED,mono)
	else:
		dot(Vector2(28,size.y-footer-29),4,"6dffb0" if starnet.connected() else "78966a")
		label(40,size.y-footer-24,"Live Core link" if starnet.connected() else "Local simulation",14,MUTED)
	if tab==1:
		var full = w.agents.size()>=w.hall.MAX_DESKS
		chip(Rect2(23,size.y-footer-96,side-46,32),"Hall is full (48 desks)" if full else "+  Add resident  (interview, then a desk)","addres",false)
	draw_map()
	rect(Rect2(0,size.y-footer,size.x,footer),"08141b")
	line(Vector2(0,size.y-footer),Vector2(size.x,size.y-footer),"2d5a68")
	label(24,size.y-12,"ALDERWICK  /  TOWN VIEW",12,"7d9ba8",mono)
	label(side+18,size.y-12,"Drag to pan    ·    Scroll to zoom    ·    Space to pause    ·    Esc menu",13,"7d9ba8")
	label(size.x-135,size.y-12,"GODOT   /   3D",12,MUTED,mono)

func system_panel(left,y,wide):
	var systems = starnet_systems()
	if selected>=systems.size(): return
	var sysname = systems[selected][0]
	var st = starnet.system_status(sysname)
	label(left+15,y+21,"CORE SYSTEM  /  %d MODULES" % systems[selected][1],12,MUTED,mono)
	label(left+15,y+48,sysname,23,INK,serif)
	label(left+wide-26,y+24,"×",21,MUTED)
	tag(Rect2(left+wide-43,y,43,39),"close")
	label(left+15,y+70,st[0].left(46),13,st[1].to_html(false))
	var names = []
	for m in starnet.catalog.get("modules",[]):
		if m.system==sysname: names.append(m.name)
	label(left+15,y+92,", ".join(PackedStringArray(names.slice(0,6))).left(52)+("…" if names.size()>6 else ""),12,MUTED,mono)

func starnet_systems():
	var out = []
	var sys = starnet.catalog.get("systems",{})
	for k in sys: out.append([k,int(sys[k])])
	out.sort_custom(func(a,b): return a[1]>b[1])
	return out

func project(p):
	return map_rect.position + w.camera.unproject_position(p)*map_rect.size/Vector2(vp.size)

func draw_map():
	var left = side+21
	var top = header+19
	panel(Rect2(left,top,167,58),"0d1a22e6",8,"2d5a68")
	label(left+15,top+19,"TOWN ATLAS",11,MUTED,mono)
	label(left+15,top+44,"Alderwick",23,INK,serif)
	chip(Rect2(size.x-200,top,86,32),"Labels","labels",labels)
	chip(Rect2(size.x-105,top,84,32),"Dusk" if not w.night else "Daylight","light",w.night)
	if labels:
		for k in 5:
			var center = Vector3.ZERO if k==4 else w.boroughs.CENTRES[k]
			var name_text = "The Common" if k==4 else w.boroughs.NAMES[k]
			var point = project(center)
			var wide = bold.get_string_size(name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+24
			var box = Rect2(point-Vector2(wide/2,16),Vector2(wide,27))
			if map_rect.encloses(box) and box.position.y>top+65 and box.end.y<map_rect.end.y-68 and (k!=4 or w.zoom<1.7):
				panel(box,"213d45f5",5)
				label(box.position.x+12,box.position.y+19,name_text,14,"f6f1de",bold)
				tag(box,"district"+str(k))
		for i in (6 if w.zoom>=1.7 else 0):
			var p = project(w.sites[i]+Vector3(0,0.1,2.82))
			var title = w.PLACES[i]
			var tw = bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
			var r = Rect2(p-Vector2(tw*0.5+12,0),Vector2(tw+24,24))
			if not map_rect.encloses(r) or r.position.y<top+62 or r.end.y>map_rect.end.y-66: continue
			panel(r,"1f7f8e" if selected_type=="place" and selected==i else "0d1a22e6",6,"2d5a68")
			dot(r.position+Vector2(8,12),2.8,w.TONES[i])
			label(r.position.x+15,r.position.y+17,title,13,"ffffff" if selected_type=="place" and selected==i else INK,bold)
			tag(r,"place"+str(i))
	var marker = project(explorer.position+Vector3.UP*1.86)
	if map_rect.grow(-42).has_point(marker) and marker.y>top+70:
		dot(marker,7,"5ef2ff")
		dot(marker,4,"08141b")
		label(marker.x+11,marker.y+4,"You",13,INK,bold)
	var bottom = map_rect.end.y-50
	chip(Rect2(left,bottom,44,32),"−","minus")
	chip(Rect2(left+48,bottom,44,32),"+","plus")
	chip(Rect2(left+96,bottom,65,32),"Home","home")
	chip(Rect2(size.x-83,bottom,61,32),str(int(playing))+"×","speed")
	bottom_panel = Rect2()
	if selected>=0:
		var wide = minf(370,map_rect.size.x-40)
		bottom_panel = Rect2(left,bottom-123,wide,111)
		panel(bottom_panel,"0d1a22f2",9,"2d5a68")
		var y = bottom_panel.position.y
		if selected_type=="system":
			system_panel(left,y,wide)
			return
		var who = selected_type=="agent"
		var idx = selected%6
		label(left+15,y+21,w.ROLES[idx].to_upper()+"  /  "+("RESIDENT" if who else "WORKPLACE"),12,MUTED,mono)
		label(left+15,y+48,w.NAMES[selected] if who else w.PLACES[selected],23,INK,serif)
		label(left+wide-26,y+24,"×",21,MUTED)
		tag(Rect2(left+wide-43,y,43,39),"close")
		if who:
			var a = w.agents[selected]
			label(left+15,y+71,w.recreation.describe(a),14)
			chip(Rect2(left+15,y+77,105,28),"Unfollow" if w.follow==selected else "Follow agent","follow",w.follow==selected)
			chip(Rect2(left+126,y+77,92,28),"View PC","viewpc")
		else:
			label(left+15,y+70,w.JOBS[selected],14)
			for j in 2:
				var id = selected+6*j
				chip(Rect2(left+15+j*96,y+77,87,28),w.NAMES[id]+"  ›","agent"+str(id))

func activate(id):
	if audio: audio.ui("click")
	if id=="chat":
		town_chat.open(selected if selected_type=="agent" and selected>=0 else -1)
		return
	if id.begins_with("district"):
		var k = int(id.substr(8))
		w.follow = -1
		w.target_focus = Vector3.ZERO if k==4 else w.boroughs.CENTRES[k]
		w.zoom = 3.4
		return
	if id.begins_with("system"):
		selected_type = "system"
		selected = int(id.substr(6))
		w.follow = -1
		w.target_focus = Vector3(-39,0,72)
		w.zoom = 2.6
		ui.queue_redraw()
		return
	if id=="return":
		change_view(ground_mode)
		return
	if id.begins_with("tab"):
		tab = int(id.substr(3))
		scroll = 0
	elif id.begins_with("place") or id.begins_with("agent"):
		selected_type = id.left(5)
		selected = int(id.substr(5))
		w.follow = -1
		w.target_focus = (w.sites[selected] if selected_type=="place" else w.agents[selected].node.position)*0.6
	elif id=="viewpc": explorer.viewing = selected
	elif id=="addres":
		begin_new_resident()

	elif id=="pause": w.speed = playing if w.speed==0 else 0.0
	elif id=="speed":
		playing = 2 if playing==1 else (4 if playing==2 else 1)
		if w.speed>0: w.speed = playing
	elif id=="labels": labels = not labels
	elif id=="light": w.set_evening(not w.night)
	elif id=="plus": w.zoom = minf(6.0,w.zoom*1.2)
	elif id=="minus": w.zoom = maxf(0.7,w.zoom/1.2)
	elif id=="follow":
		w.follow = -1 if w.follow==selected else selected
		if w.follow>=0: w.zoom = maxf(w.zoom,4.3)
	elif id=="home":
		w.follow = -1
		w.zoom = 1
		w.target_focus = Vector3.ZERO
		selected = -1
	elif id=="close":
		selected = -1
		w.follow = -1
	elif id=="up": scroll -= 1
	elif id=="down": scroll += 1
	ui.queue_redraw()

func hit(p):
	for j in range(hits.size()-1,-1,-1):
		if hits[j][0].has_point(p): return hits[j][1]
	return ""

func _input(e):
	if not w.scene_ready: return
	if not menu or menu.choices.visible: return
	if task_edit.visible and e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
		var id = hit(e.position)
		if input_prior_orch!=null and id.begins_with("key:"):
			var code = int(id.substr(4))
			if code>=KEY_1 and code<=KEY_9:
				end_wizard_input()
				press(code)
				get_viewport().set_input_as_handled()
				return
		match hit(e.position):
			"entry_submit":
				task_edit.text_submitted.emit(task_edit.text)
				get_viewport().set_input_as_handled()
				return
			"entry_cancel":
				press(KEY_ESCAPE)
				get_viewport().set_input_as_handled()
				return
	if task_edit.visible and explorer.viewing<0 and not orch_open and not reader_body.visible:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
			task_edit.hide()
			task_mode = "task"
			reader_body.show()
			get_viewport().set_input_as_handled()
		return
	if starnet_panel.visible:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE and not starnet_panel.runner.get_popup().visible:
			starnet_panel.dismiss()
			get_viewport().set_input_as_handled()
		return
	if town_chat.visible:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
			town_chat.dismiss()
			get_viewport().set_input_as_handled()
		return
	if menu and menu.state!="":
		if menu.wants_gui(e): return
		menu.handle(e)
		get_viewport().set_input_as_handled()
		return
	if reader_body.visible:
		if e is InputEventMouse:
			# The text itself keeps the mouse, so the wheel and its scroll bar work.
			if reader_mode!="features" and reader_body.get_global_rect().has_point(e.position): return
			if reader_mode=="features" and e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				feature_key(KEY_UP if e.button_index==MOUSE_BUTTON_WHEEL_UP else KEY_DOWN)
			overlay_mouse(e)
		if e is InputEventKey and e.pressed and (not e.echo or e.keycode in [KEY_UP,KEY_DOWN]):
			if reader_mode=="features" and e.keycode in [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_F]:
				if e.keycode==KEY_F:
					reader_body.hide()
					reader_body.clear()
				else: feature_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="media" and e.keycode in [KEY_UP,KEY_DOWN,KEY_C,KEY_X]:
				media_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="catalog" and e.keycode in [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER]:
				if e.keycode in [KEY_UP,KEY_DOWN]:
					connector_notice = ""
					catalog_index = maxi(0,catalog_index+(-1 if e.keycode==KEY_UP else 1))
				else: catalog_add()
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="widgets" and e.keycode in [KEY_UP,KEY_DOWN,KEY_X]:
				dashboard_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="history" and e.keycode in [KEY_0,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5]:
				rate_run(e.keycode-KEY_0)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="newres" and e.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_S,KEY_B,KEY_A,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9]:
				newres_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="setup" and e.keycode in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_ENTER,KEY_KP_ENTER,KEY_S,KEY_B,KEY_X,KEY_E,KEY_A,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9]:
				setup_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="brain" and e.keycode in [KEY_UP,KEY_DOWN,KEY_K,KEY_E,KEY_X,KEY_W,KEY_L,KEY_T]:
				brain_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="layouts" and e.keycode in [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_P]:
				layouts_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="report" and e.keycode in [KEY_B,KEY_R,KEY_P,KEY_G]:
				report_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			if reader_mode=="connectors" and e.keycode==KEY_C:
				open_catalog()
				get_viewport().set_input_as_handled()
				return
			if reader_mode in ["quests","jobs"] and log_key(e.keycode):
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return
			match e.keycode:
				KEY_M,KEY_K,KEY_J,KEY_L,KEY_ESCAPE:
					reader_body.hide()
					reader_body.clear()
				KEY_R:
					if reader_mode=="memory": memory_native = starnet.request_memory(memory_resident)
					if reader_mode=="inbox":
						inbox_note = ""
						starnet.inbox.begin(starnet.connectors)
				KEY_I:
					if reader_mode=="connectors": import_connector()
				KEY_X:
					if reader_mode=="inbox" and displayed_inbox.has("draft"):
						var mark = "draft-%d" % int(displayed_inbox.draft)
						if removing!=mark:
							removing = mark
							inbox_note = "Press X again to discard this draft."
						elif starnet.drafts.find(displayed_inbox.draft).get("status") in ["writing","sending"]:
							inbox_note = "Wait for this draft to finish first."
						else:
							removing = null
							inbox_note = "Draft discarded." if starnet.drafts.discard(displayed_inbox.draft) else "Could not discard the draft."
					if reader_mode=="connectors":
						var rows = starnet.connectors.summaries()
						if not rows.is_empty():
							var selected_row = rows[clampi(connector_index,0,rows.size()-1)]
							if removing!=selected_row.id:
								removing = selected_row.id
								connector_notice = "Press X again to remove "+selected_row.name+" and its saved messages."
							else:
								removing = null
								connector_notice = starnet.remove_connector(selected_row.id)
								if connector_notice=="": connector_notice = "Connector removed."
				KEY_P:
					if reader_mode=="connectors":
						var rows = starnet.connectors.summaries()
						if not rows.is_empty():
							var selected_row = rows[clampi(connector_index,0,rows.size()-1)]
							connector_notice = starnet.connectors.set_enabled(selected_row.id,not selected_row.enabled)
							if connector_notice=="": connector_notice = "Connector disabled." if selected_row.enabled else "Connector enabled."
				KEY_UP,KEY_DOWN:
					removing = null
					var direction = -1 if e.keycode==KEY_UP else 1
					match reader_mode:
						"skills":
							skill_index = clampi(skill_index+direction,0,maxi(0,starnet.packaged_skills().size()-1))
						"history":
							var count = starnet.run_history(history_resident).get("runs",[]).size()
							history_index = clampi(history_index+direction,0,maxi(0,count-1))
						"connectors":
							connector_index = clampi(connector_index+direction,0,maxi(0,starnet.connectors.items.size()-1))
						"inbox":
							inbox_note = ""
							displayed_inbox = {}
							starnet.draft_note = ""
							inbox_index = clampi(inbox_index+direction,0,maxi(0,inbox_entries().size()-1))
						_:

							var count = memory_snapshot().get("records",[]).size()
							memory_index = clampi(memory_index+direction,0,maxi(0,count-1))
				KEY_ENTER,KEY_KP_ENTER:
					if reader_mode=="skills" and not starnet.packaged_skills().is_empty():
						starnet.toggle_skill(starnet.packaged_skills()[skill_index])
					if reader_mode=="inbox" and displayed_inbox.has("draft"):
						inbox_note = starnet.send_draft(displayed_inbox.draft)
						if inbox_note=="": inbox_note = "Sending…"
						starnet.draft_note = ""
					elif reader_mode=="inbox" and not displayed_inbox.is_empty():
						inbox_note = starnet.summarize_inbox(displayed_inbox.row,displayed_inbox.resident)
						if inbox_note=="": inbox_note = "Summary task started."
			get_viewport().set_input_as_handled()
		return
	if orch_open:
		if task_edit.visible:
			if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
				task_edit.hide()
				end_wizard_input()
				get_viewport().set_input_as_handled()
			return
		if e is InputEventMouse: overlay_mouse(e)
		if e is InputEventKey and e.pressed and not e.echo:
			var target = starnet.console_resident()
			var rec = starnet.runs.get(target)
			match e.keycode:
				KEY_PAGEUP,KEY_PAGEDOWN: board_scroll = clampi(board_scroll+(-6 if e.keycode==KEY_PAGEUP else 6),0,maxi(0,w.agents.size()-1))
				KEY_T,KEY_ENTER,KEY_KP_ENTER:
					if starnet.workflow_active() and not starnet.run_active(target): return
					task_mode = "orch_steer" if starnet.run_active(target) else "orchestrate"
					task_edit.placeholder_text = "Add an instruction for the Orchestrator" if task_mode=="orch_steer" else "Say something to the Orchestrator, or give the crew a goal, then press Enter"
					task_note = ""
					task_edit.text = ""
					task_edit.show()
					task_edit.grab_focus()
				KEY_C:
					if starnet.workflow_active(): starnet.workflow.cancel(starnet)
					else: starnet.cancel_run(-1)
				KEY_W: open_workflow_picker()
				KEY_Q: open_log("quests")
				KEY_F6: open_helper_panel(-1)
				KEY_H: open_log("jobs")
				KEY_L: open_connectors()
				KEY_F: open_features()
				KEY_I: open_inbox()
				KEY_G: task_note = starnet.cycle_engine(-1)
				KEY_A: task_note = starnet.toggle_read_aloud()
				KEY_D: open_dashboard()
				KEY_U: open_report()
				KEY_S: open_brain()
				KEY_B: task_note = starnet.toggle_webhooks()
				KEY_M: open_memory(-1)
				KEY_V: open_model_editor(-1)
				KEY_K: open_skills()
				KEY_J: open_history(-1)
				KEY_Y:
					if rec and rec.get("consent")!=null:
						if rec.consent.tool=="brief.ask":
							task_mode = "orch_answer"
							question_permission = rec.consent
							question_resident = target
							task_edit.placeholder_text = "Type your answer for the Orchestrator, then press Enter"
							task_edit.clear()
							task_edit.show()
							task_edit.grab_focus()
						else:
							starnet.answer_consent(target,"once")
				KEY_N: if rec and rec.get("consent")!=null: starnet.answer_consent(target,"deny")
				KEY_UP,KEY_DOWN:
					removing = null
					var entries = starnet.schedule_entries()
					if not entries.is_empty():
						var direction = -1 if e.keycode==KEY_UP else 1
						var index = clampi(selected_schedule_index(entries)+direction,0,entries.size()-1)
						orch_schedule_id = entries[index].id
				KEY_P:
					var entries = starnet.schedule_entries()
					var index = selected_schedule_index(entries)
					if index>=0: starnet.toggle_schedule(entries[index])
				KEY_X:
					var entries = starnet.schedule_entries()
					var index = selected_schedule_index(entries)
					if index>=0:
						if not is_same(removing,entries[index].id):
							removing = entries[index].id
							starnet.routine_edit_note = "Press X again to remove this routine."
						else:
							removing = null
							starnet.remove_schedule(entries[index])
							orch_schedule_id = null
				KEY_ESCAPE,KEY_O:
					orch_open = false
					explorer.active = true
		get_viewport().set_input_as_handled()
		return
	if explorer.viewing>=0:
		if task_edit.visible:
			if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
				task_edit.hide()
				get_viewport().set_input_as_handled()
			return
		if e is InputEventKey and e.pressed and not e.echo:
			match e.keycode:
				KEY_Y,KEY_N:
					var rec = starnet.runs.get(explorer.viewing)
					if rec and rec.get("consent")!=null:
						if e.keycode==KEY_N: starnet.answer_consent(explorer.viewing,"deny")
						elif rec.consent.tool=="brief.ask":
							task_mode = "answer"
							question_permission = rec.consent
							task_edit.placeholder_text = "Type your answer for the agent, then press Enter"
							task_edit.text = ""
							task_edit.show()
							task_edit.grab_focus()
						else: starnet.answer_consent(explorer.viewing,"once")
					get_viewport().set_input_as_handled()
					return
				KEY_T:
					task_mode = "steer" if starnet.run_active(explorer.viewing) else "task"
					task_edit.placeholder_text = "Add an instruction for the running agent, then press Enter" if task_mode=="steer" else "Describe a real task for this resident, then press Enter"
					task_note = ""
					task_edit.text = ""
					task_edit.show()
					task_edit.grab_focus()
					get_viewport().set_input_as_handled()
					return
				KEY_C:
					starnet.cancel_run(explorer.viewing)
					task_note = "Cancel sent to Core."
				KEY_F6: open_helper_panel(explorer.viewing)
				KEY_G: task_note = starnet.cycle_engine(explorer.viewing)
				KEY_M: open_memory(explorer.viewing)
				KEY_V: open_model_editor(explorer.viewing)
				KEY_J: open_history(explorer.viewing)
				KEY_E,KEY_ESCAPE: explorer.viewing = -1
				KEY_LEFT,KEY_A: explorer.viewing = posmod(explorer.viewing-1,w.agents.size())
				KEY_RIGHT,KEY_D: explorer.viewing = posmod(explorer.viewing+1,w.agents.size())
		if e is InputEventMouseMotion: hover = hit(e.position)
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			var id = hit(e.position)
			if id=="minimize_desk": minimize_panel("desk","resident desk")
			elif id=="resident_chat": town_chat.open(explorer.viewing)
			elif id.begins_with("card:") or id.begins_with("key:"): click(id)
			else: explorer.viewing = -1
		explorer.active = explorer.viewing<0 and not help_open
		get_viewport().set_input_as_handled()
		return
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_M:
		change_view(ground_mode if explorer.mode==explorer.View.ATLAS else explorer.View.ATLAS)
		return
	if explorer.mode!=explorer.View.ATLAS:
		field_input(e)
		return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_SPACE: activate("pause")
		if e.keycode==KEY_HOME: activate("home")
		if e.keycode==KEY_ESCAPE:
			if selected>=0: activate("close")
			else: menu.open("pause")
	if e is InputEventMouseMotion:
		pointer = e.position
		hover = hit(pointer)
		if dragging and (moved or pointer.distance_to(drag_start)>4):
			moved = true
			w.follow = -1
			var scale_factor = w.camera.size/map_rect.size.y
			var right = w.camera.global_basis.x
			var back = Vector3(-right.z,0,right.x)
			w.target_focus -= (right*e.relative.x+back*e.relative.y*1.6)*scale_factor
			w.target_focus.x = clampf(w.target_focus.x,-74,74)
			w.target_focus.z = clampf(w.target_focus.z,-55,80)
	if e is InputEventMouseButton:
		var p = e.position
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN] and e.pressed:
			if list_rect.has_point(p): activate("up" if e.button_index==MOUSE_BUTTON_WHEEL_UP else "down")
			elif map_rect.has_point(p): activate("plus" if e.button_index==MOUSE_BUTTON_WHEEL_UP else "minus")
		elif e.button_index==MOUSE_BUTTON_LEFT:
			if e.pressed:
				drag_start = p
				moved = false
				dragging = map_rect.has_point(p) and hit(p)=="" and not bottom_panel.has_point(p)
			else:
				dragging = false
				if moved: return
				var id = hit(p)
				if id!="": activate(id)
				elif map_rect.has_point(p) and not bottom_panel.has_point(p):
					pick_world(p)

func pick_world(p):
	var nearest = -1
	var dist = 23.0
	for a in w.agents:
		var d = project(a.node.position+Vector3.UP*0.75).distance_to(p)
		if d<dist:
			nearest = a.id
			dist = d
	if nearest>=0:
		activate("agent"+str(nearest))
		return
	var uv = (p-map_rect.position)*Vector2(vp.size)/map_rect.size
	var origin = w.camera.project_ray_origin(uv)
	var dir = w.camera.project_ray_normal(uv)
	var best = INF
	for i in 6:
		var box = AABB(w.sites[i]+Vector3(-2.7,0,-1.8),Vector3(5.4,3.55,3.6))
		var point = box.intersects_ray(origin,dir)
		if point!=null and origin.distance_to(point)<best:
			nearest = i
			best = origin.distance_to(point)
	if nearest>=0: activate("place"+str(nearest))


func change_view(value):
	if explorer.mode!=explorer.View.ATLAS: ground_mode = explorer.mode
	explorer.set_mode(value)
	help_open = false
	explorer.active = true
	dragging = false
	selected = -1
	layout()

func factory_input(e):
	var f = w.factory
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode==KEY_B and f.inside(explorer.position):
			f.build_mode = not f.build_mode
			return true
		if not f.build_mode: return false
		match e.keycode:
			KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6:
				f.tool = e.keycode-KEY_1
				audio.ui("hover")
			KEY_R: f.rot = (f.rot+1)%4
			KEY_T: f.cycle_role()
			KEY_X,KEY_DELETE:
				var at = f.hover
				if f.remove(): audio.at("remove",f.center(at)+Vector3.UP*0.5)
			_: return false
		return true
	if f.build_mode and e is InputEventMouseButton and e.pressed and not explorer.looking:
		if e.button_index==MOUSE_BUTTON_LEFT and hit(e.position)=="":
			var at = f.hover
			if f.place(explorer.position): audio.at("place",f.center(at)+Vector3.UP*0.5)
			return true
		if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			f.tool = posmod(f.tool+(1 if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -1),f.TYPES.size())
			return true
	return false

func field_input(e):
	if e is InputEventMouseButton and e.pressed and not explorer.looking:
		var id = hit(e.position)
		if e.button_index==MOUSE_BUTTON_LEFT and id.begins_with("activity:"):
			var who = int(id.get_slice(":",1))
			if who<0: orch_open = true
			else: explorer.viewing = who
			explorer.release_mouse()
			explorer.active = false
			return
		if id.begins_with("nav:") and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]: return
		if e.button_index==MOUSE_BUTTON_LEFT and id.begins_with("buildslot:"):
			w.factory.tool = int(id.get_slice(":",1))
			return
		if e.button_index==MOUSE_BUTTON_LEFT and id.begins_with("nav:"):
			walking_menu.activate(self,id)
			if id=="nav:fold":
				menu.s.walking_menu = int(walking_menu.expanded)
				menu.save_settings()
			get_viewport().set_input_as_handled()
			return
		if e.button_index==MOUSE_BUTTON_LEFT and (id.begins_with("railallow:") or id.begins_with("raildeny:")):
			# Answer only the card that was drawn, and only once it has been on screen for half a second.
			var who = int(id.get_slice(":",1))
			var seen = rail_asks.get(who)
			var ask = starnet.runs.get(who,{}).get("consent")
			if seen!=null and ask!=null and is_same(seen[0],ask) and Time.get_ticks_msec()-seen[1]>=500:
				starnet.answer_consent(who,"once" if id.begins_with("railallow:") else "deny")
			get_viewport().set_input_as_handled()
			return
		if e.button_index==MOUSE_BUTTON_LEFT and id.begins_with("railask:"):
			town_chat.open(int(id.get_slice(":",1)))
			get_viewport().set_input_as_handled()
			return
		if e.button_index==MOUSE_BUTTON_LEFT and id.begins_with("crewrow:"):
			town_chat.open(int(id.get_slice(":",1)))
			get_viewport().set_input_as_handled()
			return
		if e.button_index==MOUSE_BUTTON_LEFT and id=="crew_recruit":
			starnet_panel.open("classes")
			get_viewport().set_input_as_handled()
			return
		if e.button_index==MOUSE_BUTTON_LEFT and id=="crew_fold":
			crew_expanded = not crew_expanded
			menu.s.walking_crew = int(crew_expanded)
			menu.save_settings()
			ui.queue_redraw()
			return
		if e.button_index==MOUSE_BUTTON_LEFT and id=="progress":
			progress_expanded = not progress_expanded
			menu.s.walking_progress = int(progress_expanded)
			menu.save_settings()
			ui.queue_redraw()
			return
	if factory_input(e): return
	if e is InputEventKey and e.pressed and not e.echo:
		match e.keycode:
			KEY_F1:
				help_open = not help_open
			KEY_ESCAPE:
				if w.factory.build_mode: w.factory.build_mode = false
				elif help_open or explorer.message_time>0:
					help_open = false
					explorer.message_time = 0
				else: menu.open("pause")
				explorer.release_mouse()
			KEY_C:
				town_chat.open(walking_menu.contact(self))
				get_viewport().set_input_as_handled()
			KEY_E: explorer.inspect()
			KEY_O:
				orch_open = true
				explorer.release_mouse()
				explorer.active = false
			KEY_H: explorer.recall()
			KEY_R: explorer.read_mail()
		explorer.active = not help_open and explorer.viewing<0 and menu.state=="" and not town_chat.visible and not orch_open
	if e is InputEventMouseButton:
		if e.button_index==MOUSE_BUTTON_RIGHT:
			if e.pressed and not help_open:
				explorer.looking = true
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			else: explorer.release_mouse()
		if e.button_index==MOUSE_BUTTON_LEFT and e.pressed and not explorer.looking:
			match hit(e.position):
				"buildrotate": w.factory.rot = (w.factory.rot+1)%4
				"buildrole": w.factory.cycle_role()
				"buildexit": w.factory.build_mode = false
				"resume_reader": restore_panel()
				"chat": town_chat.open(walking_menu.contact(self))
				"quests": open_log("quests")
				"console":
					orch_open = true
					explorer.release_mouse()
					explorer.active = false
				"desk": change_view(explorer.View.ATLAS)
				"help":
					help_open = not help_open
					explorer.active = not help_open
				"build": w.factory.build_mode = true
				"interact": explorer.inspect()
				"mail": explorer.read_mail()
		if e.pressed and explorer.mode==explorer.View.CHASE and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			explorer.distance = clampf(explorer.distance+(0.5 if e.button_index==MOUSE_BUTTON_WHEEL_DOWN else -0.5),1.8,7.0)
	if e is InputEventMouseMotion:
		hover = hit(e.position)
		if explorer.looking: explorer.turn(e.relative)

func field_button(r,title,id):
	panel(r,"0c1a22e6" if hover!=id else "1d3a46",5,"2d5a68" if hover!=id else "5ef2ff")
	label(r.position.x+12,r.position.y+22,title,14,"eaf9ff",bold)
	tag(r,id)

func factory_hud(cx,dark,gold,ivory):
	var f = w.factory
	var staffed = 0
	var stations = 0
	for c in f.blocks:
		if f.blocks[c].type=="station":
			stations += 1
			if f.blocks[c].get("worker",-1)>=0: staffed += 1
	var r = Rect2(23,242 if progress_expanded else 156,257,112)
	panel(r,dark,7)
	label(r.position.x+16,r.position.y+24,"THE WORKS  /  LIVE",11,gold,mono)
	var rows = [["Tasks in",f.received],["Shipped",f.delivered],["In flight",f.items.size()],["Stations staffed","%d / %d" % [staffed,stations]]]
	for i in rows.size():
		label(r.position.x+16,r.position.y+48+i*18,rows[i][0],13,"b9cbc3")
		label(r.position.x+170,r.position.y+48+i*18,str(rows[i][1]),13,ivory,mono)
	if not f.build_mode: return
	# Build toolbar: six block slots, rotation and controls.
	var slot = 98.0
	var total = slot*f.TYPES.size()
	var y = size.y-178
	var x0 = cx-total/2
	panel(Rect2(x0-12,y-12,total+24,92),"132532f0",9,"3d6170")
	var colours = ["54ebde","8e9ca1","9f91ff","ffab73","c36f4c","ffab73"]
	for i in f.TYPES.size():
		var rr = Rect2(x0+i*slot+4,y,slot-8,58)
		tag(rr,"buildslot:%d" % i)
		panel(rr,"2d5a68" if f.tool==i else "1b3340",6,"7aebe1" if f.tool==i else "2d4a57")
		dot(rr.position+Vector2(16,18),6,colours[i])
		label(rr.position.x+28,rr.position.y+22,str(i+1),13,gold,mono)
		label(rr.position.x+10,rr.position.y+46,f.LABELS[i],13,ivory,bold)
	button_bar([["Rotate · "+["S","E","N","W"][f.rot],"buildrotate"],["Station role","buildrole"],["Exit build mode","buildexit"]],x0+12,y+61,total-24)
	if f.hover!=null and f.blocks.has(f.hover):
		var b = f.blocks[f.hover]
		var info = f.LABELS[f.TYPES.find(b.type)]+(("  ·  "+w.ROLES[b.role]+" role") if b.type=="station" else "")
		var iw = bold.get_string_size(info,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+28
		field_button(Rect2(cx-iw/2,y-52,iw,32),info,"")

func activity_target():
	var active = null
	for id in starnet.runs:
		if starnet.runs[id].get("consent")!=null: return id
		if active==null and starnet.run_active(id): active = id
	return active

func field_progress():
	var x = 23
	var y = 109
	var header_box = Rect2(x,y,257,34)
	if not progress_expanded:
		panel(header_box,"10252ef2",7,"45656f")
		label(x+15,y+23,"Town progress",fs(15),INK,bold)
		label(x+228,y+23,"+",18,"7aebe1",bold)
		tag(header_box,"progress")
		return
	var task = "Crew idle"
	var detail = ""
	var who = activity_target()
	var state = ["idle",MUTED]
	if who!=null:
		state = crew_state(who)
		task = starnet.name_of(who)+" · "+str(state[0]).capitalize()
		var rec = starnet.runs.get(who,{})
		detail = str(rec.get("display_prompt",rec.get("prompt",""))).replace("\n"," ")
	var title = "Explore workplaces"
	var done = explorer.visited.size()
	var total = 6
	var plan = starnet.quest_refresh.state
	if str(plan.get("goal","")).strip_edges()!="":
		title = plan.goal
		total = plan.steps.size()
		done = plan.steps.filter(func(step): return step.done).size()
	for quest in starnet.quests.items:
		if quest.status!="open": continue
		title = quest.title
		total = quest.steps.size()
		done = quest.steps.filter(func(step): return step.done).size()
		break
	panel(Rect2(x,y,257,100 if detail=="" else 122),"0c1a22ed",7,"2d5a68")
	label(x+15,y+22,"TOWN PROGRESS",11,"7aebe1",mono)
	label(x+228,y+23,"−",18,"7aebe1",bold)
	tag(header_box,"progress")
	label(x+15,y+46,title,16,INK,bold,173)
	label(x+196,y+45,("%d/%d" % [done,total]) if total else "Open",13,MUTED,mono)
	rect(Rect2(x+15,y+56,227,4),"29444d")
	if total and done: rect(Rect2(x+15,y+56,227.0*done/total,4),"7aebe1")
	if who!=null:
		var target = "activity:%d" % who
		var row = Rect2(x+6,y+64,245,30 if detail=="" else 51)
		panel(row,"203f49" if hover==target else "122a34",5)
		tag(row,target)
		label(x+231,y+84,"›",18,"7aebe1",bold)
	label(x+15,y+84,task,fs(14),state[1],sans,209)
	if detail!="": label(x+15,y+106,detail,13,MUTED,sans,227)

## StarNet's CREW rail: the Orchestrator and every resident, who is working, on what, for how long, and who needs you.
## A row opens their chat; Recruit opens the class list.
func crew_order():
	var order = range(w.agents.size())
	var rank = func(i): return {"needs you":0,"working":1,"failed":2}.get(crew_state(i)[0],3)
	order.sort_custom(func(a,b): return rank.call(a)<rank.call(b) or (rank.call(a)==rank.call(b) and a<b))
	return [-1]+order

func field_crew(top,limit):
	var x = 23
	var width = 257
	var working = 0
	var asking = 0
	for i in range(-1,w.agents.size()):
		var state = crew_state(i)[0]
		if state=="working": working += 1
		elif state=="needs you": asking += 1
	var header = Rect2(x,top,width,34)
	panel(header,"10252ef2",7,"45656f")
	label(x+14,top+22,"CREW",fs(12),"7aebe1",mono)
	var summary = ("%d working" % working if working else "all idle")+(" · %d need you" % asking if asking else "")
	label(x+56,top+22,summary,fs(12),"ffc65e" if asking else MUTED,sans,170)
	label(x+width-28,top+23,"−" if crew_expanded else "+",18,"7aebe1",bold)
	tag(header,"crew_fold")
	if not crew_expanded: return
	var y = top+40
	var row_h = 46
	var order = crew_order()
	var room = maxi(1,int((limit-y-40)/row_h))
	var shown = order.slice(0,room if order.size()>room else order.size())
	var pulse = 0.55+0.45*sin(Time.get_ticks_msec()*0.007)
	for i in shown:
		var state = crew_state(i)
		var rec = starnet.runs.get(i,{})
		var r = Rect2(x,y,width,row_h-4)
		var target = "crewrow:%d" % i
		panel(r,"203f49" if hover==target else "0c1a22e6",6,"d6a640" if state[0]=="needs you" else "24434f")
		tag(r,target)
		var live = state[0]=="working"
		dot(Vector2(x+13,y+15),(3.5+1.8*pulse) if live else 4.0,state[1])
		var title = starnet.name_of(i)
		label(x+26,y+19,title,fs(14),INK,bold,120)
		var word = "needs your OK" if state[0]=="needs you" else state[0]
		var ww = mono.get_string_size(word,HORIZONTAL_ALIGNMENT_LEFT,-1,fs(11)).x
		label(x+width-ww-10,y+18,word,fs(11),state[1],mono)
		var line = ""
		if live or state[0]=="needs you":
			var seconds = int((Time.get_ticks_msec()-int(rec.get("t0",Time.get_ticks_msec())))/1000.0)
			line = "%d:%02d  ·  %s" % [seconds/60,seconds%60,str(rec.get("step","")) if rec.get("step","")!="" else str(rec.get("display_prompt",rec.get("prompt",""))).replace("
"," ")]
		elif i<0: line = "Leads the crew"
		else:
			var c = starnet.classes.class_of(w.NAMES[i])
			line = c.name if not c.is_empty() else w.ROLES[i%6]
			if state[0] in ["done","failed"]: line = state[0].capitalize()+"  ·  "+str(rec.get("display_prompt",rec.get("prompt",""))).replace("
"," ")
		var ask = rec.get("consent")
		if ask!=null:
			if not rail_asks.has(i) or not is_same(rail_asks[i][0],ask): rail_asks[i] = [ask,Time.get_ticks_msec()]
			var question = ask.get("tool")=="brief.ask"
			var bx = x+width-(70 if question else 116)
			if question: chip(Rect2(bx,y+24,62,18),"Answer","railask:%d" % i)
			else:
				chip(Rect2(bx,y+24,54,18),"Allow","railallow:%d" % i)
				chip(Rect2(bx+58,y+24,50,18),"Deny","raildeny:%d" % i)
			label(x+26,y+36,line,fs(12),MUTED,sans,bx-x-32)
		else: label(x+26,y+36,line,fs(12),MUTED,sans,width-36)
		y += row_h
	if order.size()>shown.size():
		label(x+10,y+12,"+%d more in Town chat" % (order.size()-shown.size()),fs(12),MUTED,sans)
		y += 18
	if w.agents.size()<w.hall.MAX_DESKS:
		var b = Rect2(x,y+2,width,32)
		chip(b,"+ Recruit a specialist" if w.agents.size() else "+ Recruit your first resident","crew_recruit")

func field_hud():
	var gold = "7aebe1"
	var ivory = "eaf9ff"
	var dark = "0c1a22e6"
	var cx = size.x*0.5
	panel(Rect2(23,22,257,77),dark,7)
	emblem(Vector2(53,56),18,gold)
	line(Vector2(80,35),Vector2(80,85),"2d5a68")
	label(94,47,"ALDERWICK",12,gold,mono)
	label(93,78,explorer.district(),24,ivory,serif)
	# A heading strip displays the compass bearing of the camera.
	panel(Rect2(cx-112,23,224,39),"0c1a22e6",5,"2d5a68")
	var bearing = fposmod(-rad_to_deg(explorer.yaw),360)
	for i in 24:
		var offset = wrapf(i*15-bearing,-180,180)
		if abs(offset)>44: continue
		var x = cx+offset*2.25
		if i%3==0:
			var letter = ["N","NE","E","SE","S","SW","W","NW"][int(i/3.0)]
			label(x-5,48,letter,14,ivory,mono)
		else: line(Vector2(x,38),Vector2(x,43),"7d9ba8")
	ui.draw_colored_polygon(PackedVector2Array([Vector2(cx-4,58),Vector2(cx+4,58),Vector2(cx,52)]),Color(gold))
	var left_y = (241 if progress_expanded else 156)+(125 if w.factory.inside(explorer.position) else 0)
	if explorer.dispatched and not explorer.mail_read:
		field_button(Rect2(23,left_y,222,35),"Read Dispatch Hall post","mail")
		left_y += 45
	if explorer.mode==explorer.View.EYES: dot(size*0.5,2.3,"f5eed4ca")
	var foot = size.y-78
	panel(Rect2(23,foot,313,54),dark,7)
	dot(Vector2(43,foot+18),3.2,"6dffb0")
	label(54,foot+22,"HABITAT  /  LIVE",11,gold,mono)
	var leisure = 0
	var working = 0
	for a in w.agents:
		if a.leisure=="playing": leisure+=1
		elif not a.walk: working+=1
	label(38,foot+42,"%d work   /   %d walk   /   %d play" % [working,w.agents.size()-working-leisure,leisure],15,ivory)
	label(259,foot+35,time_text(w.seconds),14,gold,mono)
	field_progress()
	field_crew(left_y,foot-10)
	field_button(Rect2(size.x-138,foot+13,114,35),"Town chat","chat")
	if not minimized_panel.is_empty():
		field_button(Rect2(size.x-348,foot+13,202,35),"Reopen "+str(minimized_panel.title),"resume_reader")
	if w.factory.inside(explorer.position): factory_hud(cx,dark,gold,ivory)
	var prompt = ""
	if w.factory.build_mode: pass
	elif w.factory.inside(explorer.position) and explorer.nearest_agent<0: prompt = "B   Build mode"
	elif w.core.inside(explorer.position) and w.core.nearest_unit(w.camera.global_position,-w.camera.global_basis.z)>=0:
		prompt = "E   Read module  "+w.core.units[w.core.nearest_unit(w.camera.global_position,-w.camera.global_basis.z)][0].name
	elif explorer.nearest_desk>=0: prompt = "E   Read "+w.NAMES[explorer.nearest_desk]+"'s screen"
	elif explorer.nearest_agent>=0: prompt = "E   Speak to "+w.NAMES[explorer.nearest_agent]
	elif explorer.nearest_neighbor>=0: prompt = "E   Speak to "+w.boroughs.locals[explorer.nearest_neighbor].name
	elif explorer.nearest_site>=0: prompt = "E   Inspect "+w.PLACES[explorer.nearest_site]
	elif explorer.position.distance_to(Vector3(5.1,0,44))<4: prompt = "E   Read waystone"
	if prompt!="":
		var width = bold.get_string_size(prompt,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+28
		field_button(Rect2(cx-width/2,size.y-131,width,34),prompt,"build" if prompt=="B   Build mode" else "interact")
	if explorer.message_time>0:
		var width = minf(620,size.x-55)
		var r = Rect2(cx-width/2,size.y-238,width,88)
		panel(r,"0c1a22f2",7,"2d5a68")
		label(r.position.x+20,r.position.y+32,explorer.interaction,23,INK,serif)
		label(r.position.x+20,r.position.y+60,explorer.detail,15,MUTED,sans,width-36)
	if w.seconds<16 and explorer.message_time<=0 and not help_open and prompt=="" and not orch_open and not reader_body.visible:
		panel(Rect2(cx-181,size.y-124,362,30),"0c1a22d9",5)
		label(cx-167,size.y-104,"WASD to walk    ·    Hold right mouse to look",15,ivory)
	if not help_open and not reader_body.visible and not orch_open and explorer.viewing<0 and not town_chat.visible and not starnet_panel.visible:
		walking_menu.draw(self)
	if help_open:
		hits.clear()
		var r = Rect2(cx-231,size.y*0.5-175,462,350)
		panel(r,"0c1a22f5",9,"2d5a68")
		label(r.position.x+25,r.position.y+42,"Field controls",27,INK,serif)
		var rows = [["W A S D  /  Shift","Walk / run"],["Right mouse  /  arrows","Look around"],["M","Town desk (map)"],["E","Talk, inspect, read a PC screen"],["B","Build mode in the Works"],["H","Return to Southgate Ward"],["R","Read a field message"],["O","Orchestrator console"],["Esc","Pause menu  /  close"]]
		for j in rows.size():
			var y = r.position.y+78+j*29
			label(r.position.x+25,y,rows[j][0],14,MUTED,mono)
			label(r.position.x+229,y,rows[j][1],14,INK)
		label(r.position.x+25,r.end.y-15,"Workplaces visited   %d / 6" % explorer.visited.size(),13,MUTED)
		field_button(Rect2(r.end.x-100,r.position.y+12,80,32),"Close","help")




