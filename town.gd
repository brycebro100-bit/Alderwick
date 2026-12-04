extends Control

const World = preload("res://world.gd")
const FieldHud = preload("res://field_hud.gd")
const TownAtlas = preload("res://town_atlas.gd")
const TownContext = preload("res://town_context.gd")
const INK = "dcefff"
const MUTED = "8fb0bd"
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
var desk_tools_open = false
var desk_card_consent = null
var desk_card_expanded = false
var desk_card_page = 0
var desk_card_pages = 1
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
var night_away_reason = ""
var away_since = -1.0     # stays negative in console, scheduled and editor runs, which are not the player's visit

func player_visit():
	var meta = get_tree().root
	return not meta.get_meta("headless_test",false) and not meta.get_meta("standalone_tasks",false)

func _exit_tree():
	# Only a game that held the workspace and loaded the town records when it closed.
	if away_since>=0: TownReport.mark_seen(Time.get_unix_time_from_system()*1000.0)
var removing = null   # the connector or schedule that a second X press removes
var reader_body = RichTextLabel.new()
var reader_rendered = []
var reader_mode = ""
var reader_more_open = false
var render_scale = 1.0
var min_font = 11         # smallest canvas size that still draws about 11 real pixels
var card_seen = null      # the approval card on screen, and when it first appeared
var card_since = 0
var approval_cache_key = []
var approval_cache = {}
var reader_seen = 0       # what the open reader last showed, and since when
var reader_since = 0
var autosave = 0.0
var workspace_lease: TCPServer
const BACKGROUND_MARK = "user://core-native/background-check"
const SCREENS = {"companion":preload("res://modules/screens/companion.gd"),"home":preload("res://modules/screens/home.gd"),"outputs":preload("res://modules/screens/outputs.gd"),"trophies":preload("res://modules/screens/trophies.gd"),"report":preload("res://modules/screens/report.gd"),"layouts":preload("res://modules/screens/layouts.gd"),
	"brain":preload("res://modules/screens/brain.gd"),"widgets":preload("res://modules/screens/widgets.gd"),
	"media":preload("res://modules/screens/media.gd"),"phone":preload("res://modules/screens/phone.gd"),
	"memory":preload("res://modules/screens/memory.gd"),"skills":preload("res://modules/screens/skills.gd"),
	"history":preload("res://modules/screens/history.gd"),"connectors":preload("res://modules/screens/connectors.gd"),
	"catalog":preload("res://modules/screens/catalog.gd"),"inbox":preload("res://modules/screens/inbox.gd"),
	"quests":preload("res://modules/screens/quests.gd"),"jobs":preload("res://modules/screens/jobs.gd"),
	"night_drafts":preload("res://modules/screens/night_drafts.gd"),"features":preload("res://modules/screens/features.gd"),"briefing":preload("res://modules/screens/briefing.gd"),"needs":preload("res://modules/screens/needs.gd"),
	"workflow_starter":preload("res://modules/screens/workflow_starter.gd"),"task_queue":preload("res://modules/screens/task_queue.gd"),"grants":preload("res://modules/screens/grants.gd"),"files":preload("res://modules/screens/files.gd")}
var screens = {}       # reader_mode -> its screen object
var text_owner = []    # [screen, tag] while a screen waits for typed text

func show_screen(screen):
	reader_mode = screen.id
	reader_more_open = false
	reader_body.show()
	ui.queue_redraw()

## A screen asks for one line of text; it gets it back in entry(text,tag).
func ask_text(screen,placeholder,text,tag,secret=false):
	text_owner = [screen,tag]
	ask_catalog("screen",placeholder,text,secret)

func _ready():
	for id in SCREENS: screens[id] = SCREENS[id].new(self,id)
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
		screens.briefing.greet.call_deferred()  # after _ready, which hides the reader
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
	paper_input.bg_color = Color("0c1a22")
	paper_input.border_color = Color("5ef2ff")
	paper_input.set_border_width_all(2)
	# However the box closes, a typed key is wiped and the next entry is readable again.
	task_edit.visibility_changed.connect(func():
		if task_edit.visible: explorer.active = false
		var in_interview = task_edit.visible and input_prior_orch!=null
		for style in ["normal","focus"]: task_edit.add_theme_stylebox_override(style,paper_input if in_interview else sb)
		task_edit.add_theme_color_override("font_color",Color("eaf9ff"))
		task_edit.add_theme_color_override("caret_color",Color("eaf9ff"))
		task_edit.add_theme_color_override("font_placeholder_color",Color("a9c7d1"))
		if not task_edit.visible and task_edit.secret:
			task_edit.secret = false
			task_edit.text = ""
			task_mode = "task")
	task_edit.text_submitted.connect(func(text):
		if task_mode=="screen":
			task_edit.hide()
			task_mode = "task"
			var owner = text_owner[0]
			var tag = text_owner[1]
			text_owner = []
			owner.entry(text,tag)
			var another_surface = task_edit.visible or town_chat.visible or starnet_panel.visible or (menu!=null and menu.state!="")
			if text_owner.is_empty() and not another_surface and not reader_body.visible: show_screen(owner)
			return
		if task_mode=="newres_answer":
			newres_entry(text)
			return
		if task_mode.begins_with("setup_"):
			setup_entry(text)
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
	var attention = preload("res://attention.gd").new()
	attention.town = self
	add_child(attention)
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

func ellipsize(value,font,points,width):
	var text = str(value)
	if font.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x<=width: return text
	var suffix = "…"
	if font.get_string_size(suffix,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x>width: return ""
	var low = 0
	var high = text.length()
	while low<high:
		var mid = ceili((low+high)/2.0)
		if font.get_string_size(text.left(mid)+suffix,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x<=width: low = mid
		else: high = mid-1
	var clipped = text.left(low).strip_edges()
	var last_space = clipped.rfind(" ")
	if low<text.length() and low>0 and text[low]!=" " and last_space>0: clipped = clipped.left(last_space)
	return clipped.strip_edges()+suffix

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

func close_chip(r):
	var id = "key:%d" % KEY_ESCAPE
	panel(r,"1d3a46" if hover==id else "112530",6,"5ef2ff" if hover==id else "2d5a68")
	label(r.position.x+10,r.get_center().y+fs(14)*0.34,"Close",fs(14),INK,bold)
	var badge = Rect2(r.end.x-39,r.position.y+6,31,r.size.y-12)
	panel(badge,"19343b",3,"45626a")
	label(badge.position.x+5,badge.get_center().y+fs(11)*0.34,"Esc",fs(11),INK,mono)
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
func button_bar(items,x,y,width,draw=true,primary_id=""):
	var points = fs(14)
	var tall = points+14
	var at = Vector2(x,y)
	for i in items.size():
		var item = items[i]
		var caption = item[1]==""
		var shortcut = ""
		if not caption and item[1].begins_with("key:"):
			shortcut = OS.get_keycode_string(int(item[1].substr(4)))
		var key_width = mono.get_string_size(shortcut,HORIZONTAL_ALIGNMENT_LEFT,-1,fs(11)).x+12 if shortcut!="" else 0
		var wide = bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+(8 if caption else 18+key_width)
		# A caption wraps together with its first button.
		var needed = wide
		if caption and i+1<items.size(): needed += bold.get_string_size(items[i+1][0],HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+24
		if at.x>x and at.x+needed>x+width: at = Vector2(x,at.y+tall+6)
		if draw:
			var r = Rect2(at.x,at.y,wide,tall)
			if caption: label(r.position.x+4,r.position.y+points+5,item[0],points,"d9c27a",bold)
			else:
				var primary = item[1]=="resident_chat" or item[1]=="card:yes" or item[1]==primary_id and primary_id!=""
				panel(r,"1f7f8e" if primary else ("1d3a46" if hover==item[1] else "112530"),6,"5ef2ff" if primary or hover==item[1] else "2d5a68")
				label(r.position.x+9,r.position.y+points+5,item[0],points,"f2fbff",bold)
				if shortcut!="":
					var badge = Rect2(r.end.x-key_width-5,r.position.y+5,key_width,r.size.y-10)
					panel(badge,"19343b",3,"45626a")
					label(badge.position.x+6,badge.position.y+fs(11)+2,shortcut,fs(11),"dcefff",mono)
				tag(r,item[1])
		at.x += wide+6
	return at.y+tall-y

func key_button(title,code):
	return [title,"key:%d" % code]

func command_row(r,title,code):
	var id = "key:%d" % code
	if hover==id:
		panel(r,"1d3a46",4)
		rect(Rect2(r.position.x,r.position.y,3,r.size.y),"5ef2ff")
	var shortcut = OS.get_keycode_string(code)
	var key_width = mono.get_string_size(shortcut,HORIZONTAL_ALIGNMENT_LEFT,-1,fs(11)).x+12
	label(r.position.x+9,r.position.y+r.size.y/2+fs(13)*0.35,title,fs(13),INK,sans,r.size.x-key_width-20)
	var badge = Rect2(r.end.x-key_width-6,r.position.y+3,key_width,r.size.y-6)
	panel(badge,"19343b",3,"45626a")
	label(badge.position.x+6,badge.position.y+fs(11)+1,shortcut,fs(11),"dcefff",mono)
	tag(r,id)

## Turns a reader's key hint ("Enter   Add     ↑ / ↓   Browse") into buttons for the same keys.
func hint_buttons(hint):
	var out = []
	for part in RegEx.create_from_string(" {5,}").sub(hint,"\n",true).split("\n",false):
		var keys = part.get_slice("   ",0).strip_edges()
		var title = part.substr(keys.length()).strip_edges()
		if keys=="↑ / ↓":
			out.append(key_button("Previous",KEY_UP))
			out.append(key_button(title,KEY_DOWN))
		elif keys=="← / →":
			out.append(key_button("Previous",KEY_LEFT))
			out.append(key_button(title,KEY_RIGHT))
		elif keys=="1-9":
			var options = Dossier.QUESTIONS[nr_q][3] if reader_mode=="newres" else TownSetup.QUESTIONS[setup_q][3]
			for i in options.size(): out.append(key_button(options[i][0],KEY_1+i))
		elif keys=="1-5":
			for i in range(1,6): out.append(key_button(str(i)+" ★",KEY_0+i))
			out.append(key_button("Clear rating",KEY_0))
		else:
			var code = KEY_ESCAPE if keys.ends_with("Esc") else (KEY_ENTER if keys=="Enter" else (KEY_SLASH if keys=="/" else OS.find_keycode_from_string(keys)))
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
	if id=="card:expand":
		desk_card_expanded = true
		desk_card_page = 0
		ui.queue_redraw()
		return
	if id in ["card:previous","card:next"]:
		desk_card_page = clampi(desk_card_page+(-1 if id=="card:previous" else 1),0,desk_card_pages-1)
		ui.queue_redraw()
		return
	if id=="reader_more":
		reader_more_open = not reader_more_open
		ui.queue_redraw()
		return
	if id.begins_with("reader_list:"):
		var screen = screens.get(reader_mode)
		if screen: screen.list_select(int(id.get_slice(":",1)))
		reader_more_open = false
		ui.queue_redraw()
		return
	if id=="desk_tools":
		desk_tools_open = not desk_tools_open
		ui.queue_redraw()
		return
	if id=="desk_queue":
		screens.task_queue.open_for(explorer.viewing)
		return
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
	elif id.begins_with("key:"):
		reader_more_open = false
		press(int(id.substr(4)))
	elif id in ["card:yes","card:no","card:always"]:
		# A card that just appeared under the pointer must not be answered by a click meant for something else.
		var target = explorer.viewing if explorer.viewing>=0 and not orch_open else starnet.console_resident()
		var rec = starnet.runs.get(target)
		if rec and rec.get("consent")!=null and is_same(rec.consent,card_seen) and Time.get_ticks_msec()-card_since>=500:
			if id=="card:always": starnet.answer_consent(target,"always")
			else: press(KEY_Y if id=="card:yes" else KEY_N)
	elif id.begins_with("crew:"): screens.history.open_for(int(id.substr(5)))
	elif id.begins_with("sched:"):
		var entries = starnet.schedule_entries()
		var index = int(id.substr(6))
		if index<entries.size():
			removing = null
			orch_schedule_id = entries[index].id
	elif id.begins_with("pick:") or id.begins_with("toggle:"):
		var row_id = id.substr(id.find(":")+1)
		var screen = screens.get(reader_mode)
		if screen and screen.has_method("choose"): screen.choose(row_id,id.begins_with("toggle:"))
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
	ui.draw_rect(Rect2(Vector2.ZERO,size),Color(0.0,0.02,0.04,0.97))
	var wd = minf(size.x-90,(size.y-150)*16.0/9.0)
	var r = Rect2((size.x-wd)/2,(size.y-wd*9.0/16.0)/2-8,wd,wd*9.0/16.0)
	panel(r.grow(14),"15232d",16,"3d6170")
	ui.draw_rect(r.grow(2),Color("05090c"))
	var ask = starnet.runs.get(id)
	var consent = ask.get("consent") if ask else null
	if not is_same(desk_card_consent,consent):
		desk_card_consent = consent
		desk_card_expanded = false
		desk_card_page = 0
	var card = approval_card(consent,r.size.x-40) if consent!=null else null
	var card_preview = false
	var card_paginated = false
	desk_card_pages = 1
	if card and not desk_card_expanded and card.height>r.size.y*0.27:
		var line_height = fs(14)+4
		var fit = maxi(1,int((r.size.y*0.27-card.head-10)/line_height)-1)
		card.lines = card.lines.slice(0,fit)
		card.lines.append("… Show all to read the full request")
		card.height = card.head+card.lines.size()*line_height+10
		card_preview = true
	elif card and desk_card_expanded and card.height>r.size.y*0.40:
		var line_height = fs(14)+4
		var fit = maxi(1,int((r.size.y*0.40-card.head-10)/line_height)-1)
		desk_card_pages = maxi(1,ceili(float(card.lines.size())/fit))
		desk_card_page = clampi(desk_card_page,0,desk_card_pages-1)
		card.lines = card.lines.slice(desk_card_page*fit,mini((desk_card_page+1)*fit,card.lines.size()))
		card.lines.append("")
		card.height = card.head+card.lines.size()*line_height+10
		card_paginated = true
	if card and (card_preview or card_paginated and desk_card_page<desk_card_pages-1):
		card.buttons = card.buttons.filter(func(item): return item[1] not in ["card:yes","card:always"])
		card.buttons_width = 0.0
		for item in card.buttons: card.buttons_width += bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,fs(14)).x+24
	var card_bottom = r.end.y-12
	var content_bottom = card_bottom-card.height-8 if card else r.end.y
	preload("res://screen.gd").paint(ui,r,w,w.agents[id],content_bottom)
	panel(Rect2(r.position.x-4,r.position.y-48,r.size.x+8,37),"10242d",6,"39535a")
	chip(Rect2(r.position.x+4,r.position.y-45,34,30),"‹","key:%d" % KEY_LEFT)
	chip(Rect2(r.position.x+42,r.position.y-45,34,30),"›","key:%d" % KEY_RIGHT)
	label(r.position.x+86,r.position.y-25,"DESK %02d / %d  ·  %s" % [id+1,w.agents.size(),w.NAMES[id].to_upper()],fs(14),"bfe9f5",mono)
	var engine = ask.get("engine","core") if starnet.run_active(id) else starnet.engine_for(id)
	var model = str(starnet.model_for(id)).left(32)
	var link = ("Native" if engine=="native" else ("Core" if starnet.connected() else "Core offline"))
	if model!="": link += "  ·  "+model
	if engine=="native" or starnet.connected(): link += "  ·  "+starnet.spend_today()
	if explorer.mode!=explorer.View.ATLAS: chip(Rect2(r.end.x-204,r.position.y-45,104,30),"Minimize","minimize_desk")
	chip(Rect2(r.end.x-94,r.position.y-45,90,30),"Close","key:%d" % KEY_ESCAPE)
	panel(Rect2(r.position.x-14,r.end.y-4,r.size.x+28,58),"15232d",8,"3d6170")
	task_edit.position = Vector2(r.position.x,r.end.y+16)
	task_edit.size = Vector2(r.size.x-192,36)
	if task_edit.visible: draw_entry_actions(task_edit.position+Vector2(task_edit.size.x+6,0))
	if task_note!="" and not task_edit.visible: label(r.position.x+360,r.end.y+34,task_note.left(110),fs(14),"6dffb0" if task_note.begins_with("Sent") or task_note.begins_with("Queued") else "ffc65e",null,r.size.x-370)
	var card_box = Rect2()
	if card:
		card_box = draw_journal_approval(Rect2(r.position.x+20,card_bottom-92,r.size.x-40,92),consent,card)
		if card_preview:
			var expand = Rect2(card_box.position.x+12,card_box.end.y-fs(14)-14,card_box.size.x-24,fs(14)+8)
			panel(expand,"17343c",4,"5ef2ff")
			label(expand.position.x+8,expand.position.y+fs(14)+3,"Show all · read the full request",fs(14),"5ef2ff",bold,expand.size.x-16)
			tag(expand,"card:expand")
		elif card_paginated:
			var footer = Rect2(card_box.position.x+12,card_box.end.y-fs(14)-14,card_box.size.x-24,fs(14)+8)
			panel(footer,"17343c",4,"45626a")
			label(footer.position.x+10,footer.position.y+fs(14)+3,"Page %d / %d" % [desk_card_page+1,desk_card_pages],fs(14),INK,bold)
			if desk_card_page>0:
				label(footer.get_center().x-75,footer.position.y+fs(14)+3,"Previous  [PgUp]",fs(14),"5ef2ff",bold)
				tag(Rect2(footer.get_center().x-85,footer.position.y,150,footer.size.y),"card:previous")
			if desk_card_page<desk_card_pages-1:
				label(footer.end.x-140,footer.position.y+fs(14)+3,"Next  [PgDn]",fs(14),"5ef2ff",bold)
				tag(Rect2(footer.end.x-150,footer.position.y,145,footer.size.y),"card:next")
	if not task_edit.visible:
		var by = r.end.y+12
		chip(Rect2(r.position.x,by,110,34),"Chat","resident_chat",true)
		chip(Rect2(r.position.x+118,by,110,34),"Steer" if starnet.run_active(id) else "Task","key:%d" % KEY_T)
		chip(Rect2(r.position.x+236,by,110,34),"Tools  ·  Tab","desk_tools",desk_tools_open)
		chip(Rect2(r.position.x+354,by,120,34),"Queue · %d" % starnet.queued_tasks_for(id).size(),"desk_queue")
		var scale = r.size.x/640.0
		var cancel = Rect2(r.position.x+110*scale,r.position.y+171*scale,120,30)
		if not cancel.intersects(card_box):
			panel(cancel,"322319" if hover=="key:%d" % KEY_C else "1c2022",6,"ffc65e")
			label(cancel.position.x+15,cancel.position.y+20,"Cancel task",fs(13),"ffe2a8",bold)
			tag(cancel,"key:%d" % KEY_C)
		if desk_tools_open:
			var tools = [key_button("Helpers",KEY_F6),key_button("Memory",KEY_M),key_button("History",KEY_J),key_button("Model",KEY_V),key_button("Engine",KEY_G)]
			var pop = Rect2(r.position.x+236,by-tools.size()*32-10,190,tools.size()*32+5)
			if card: pop.position.y = minf(pop.position.y,card_box.position.y-pop.size.y-8)
			panel(pop,"10242d",8,"5ef2ff")
			for i in tools.size(): command_row(Rect2(pop.position.x+5,pop.position.y+4+i*32,pop.size.x-10,29),tools[i][0],int(tools[i][1].substr(4)))

# The Orchestrator console: its current goal, live log (delegations, tool calls, results) and the town's schedules.
func open_workflow_picker():
	if starnet.workflow_active():
		task_note = "A workflow is already running."
		return
	screens.workflow_starter.open()

func open_workflow_json_picker():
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
				screens.workflow_starter.import_problem("Choose a readable workflow JSON file under 1 MB.")
				return
			var manifest = JSON.parse_string(file.get_as_text())
			if manifest==null:
				screens.workflow_starter.import_problem("That file is not valid JSON.")
				return
			screens.workflow_starter.review_manifest(manifest)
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
	ui.draw_rect(Rect2(Vector2.ZERO,size),Color(0.0,0.02,0.04,0.97))
	hits.clear()
	var wd = minf(1180,size.x-80)
	var r = Rect2(size.x/2-wd/2,14,wd,size.y-78)
	panel(r,"0c1820f5",14,"d9c27a")
	label(r.position.x+28,r.position.y+44,"The Orchestrator",30,"f2e2a8",serif)
	if not task_edit.visible:
		chip(Rect2(r.end.x-370,r.position.y+14,106,34),"Town chat","chat")
		if explorer.mode!=explorer.View.ATLAS: chip(Rect2(r.end.x-250,r.position.y+14,110,34),"Minimize","minimize_console")
		close_chip(Rect2(r.end.x-132,r.position.y+14,108,34))
	var target = starnet.console_resident()
	var rec = starnet.runs.get(target)
	var st = "Crew ready" if rec==null else rec.status.capitalize()
	if starnet.workflow:
		var flow = starnet.workflow
		var together = " (%d at once)" % flow.group.size() if not flow.group.is_empty() else ""
		if starnet.workflow_active(): st = "%s · %d/%d · %s%s" % [flow.name,flow.position+1,flow.steps.size(),starnet.name_of(target),together]
		elif not starnet.run_active(-1): st = "%s · %s" % [flow.name,flow.status.capitalize()]
	var engine = rec.get("engine","core") if starnet.run_active(target) else starnet.engine_for(target)
	label(r.position.x+30,r.position.y+72,"%s  ·  %s  ·  %s" % ["NATIVE CONNECTION" if engine=="native" else "NODE RELAY",st,starnet.spend_today()],fs(12),"d9c27a",mono,wd-60)
	var model = str(starnet.model_for(target))
	var console_note = task_note
	if starnet.workflow and starnet.workflow.error!="": console_note = starnet.workflow.error
	if console_note!="" and not task_edit.visible: label(r.position.x+30,r.position.y+96,console_note,fs(13),"ffc65e",sans,wd-60)
	elif model!="": label(r.position.x+30,r.position.y+96,"Model  ·  "+model,fs(12),"bfe9f5",mono,wd-60)
	var y = r.position.y+124
	var column_w = 228.0
	var command_x = r.position.x+24
	var command_y = y-12
	var section_gap = float(fs(12))
	var row_step = minf(26.0,(r.end.y-command_y-22-3*section_gap)/24.0)
	panel(Rect2(command_x,command_y,column_w,r.end.y-command_y-16),"0a161d",8,"24434f")
	var at = command_y+4
	var first_section = true
	for row in orch_buttons():
		if row[0]!="":
			if not first_section: at += section_gap
			first_section = false
			label(command_x+10,at+fs(11)+2,row[0].to_upper(),fs(11),"d9c27a",mono)
			tag(Rect2(command_x+5,at,column_w-10,row_step),"console_tab:"+row[0])
			at += row_step
		if row[1] in [KEY_ENTER,KEY_ESCAPE]: continue
		command_row(Rect2(command_x+5,at,column_w-10,row_step-1),row[2].get_slice("  ",1),row[1])
		at += row_step
	var main_x = command_x+column_w+20
	var consent = rec.get("consent") if rec else null
	var board_w = 0.0 if wd<900 else (300.0 if wd>=1100 else 240.0)
	var main_w = r.end.x-24-main_x-(board_w+16 if board_w>0 else 0.0)
	var card = approval_card(consent,main_w) if consent!=null else null
	var sched = starnet.schedule_entries()
	var selected_row = selected_schedule_index(sched)
	var first = clampi(selected_row-ORCH_SCHEDULE_ROWS+1,0,maxi(0,sched.size()-ORCH_SCHEDULE_ROWS))
	var last = mini(first+ORCH_SCHEDULE_ROWS,sched.size())
	var row_height = fs(12)+8
	var head_height = fs(14)+22
	var controls_height = fs(14)+20 if not sched.is_empty() else 0
	var sched_height = head_height+controls_height+row_height*maxi(1,last-first)+(row_height if starnet.routine_edit_note!="" else 0)+8
	# A long approval card takes the schedule's space, so the card is never cut off.
	if card and card.height>r.end.y-(y+58)-sched_height-60: sched_height = 0
	var bottom = r.end.y-sched_height-8
	var talk_lines = conversation_lines(rec,main_w)
	if board_w>0: draw_crew_board(Rect2(r.end.x-board_w-24,y-14,board_w,r.end.y-y-2))
	if not task_edit.visible:
		chip(Rect2(main_x,y,230,38),"Message the Orchestrator","key:%d" % KEY_ENTER,true)
	y += 58
	if rec==null and talk_lines.is_empty() and not task_edit.visible:
		label(main_x,y+22,"READY WHEN YOU ARE",fs(12),"d9c27a",mono)
		label(main_x,y+58,"Give the crew a goal or ask a question.",fs(18),"eaf9ff",sans,main_w)
		label(main_x,y+84,"The Orchestrator can coordinate the next steps for you.",fs(14),"bfe9f5",sans,main_w)
	if rec or not talk_lines.is_empty():
		var lines = talk_lines
		if talk_lines.is_empty():
			label(main_x,y,"GOAL",fs(11),"8fb0bd",mono)
			label(main_x,y+24,rec.prompt.left(110),fs(16),"eaf9ff",bold,main_w)
			y += 40
			for l in rec.lines: lines.append([l[0],l[1].to_html(false)])
			var said = rec.text.strip_edges().replace("\n"," ")
			var per = clampi(int(main_w/mono.get_string_size("M",HORIZONTAL_ALIGNMENT_LEFT,-1,fs(13)).x),20,110)
			while said.length()>0 and lines.size()<60:
				lines.append([said.left(per),"eaf9ff"])
				said = said.substr(per)
		else:
			label(main_x,y,"CONVERSATION",fs(11),"8fb0bd",mono)
			y += 6
		var log_height = fs(13)+7
		var room = maxi(0,int((bottom-y-(card.height+8 if card else 0.0))/log_height))
		for l in lines.slice(maxi(0,lines.size()-room)):
			label(main_x,y+log_height,l[0].left(118),fs(13),l[1],mono,main_w)
			y += log_height
	if card: draw_journal_approval(Rect2(main_x,bottom-92,main_w,92),consent,card)
	if sched_height>0:
		var top = r.end.y-sched_height
		line(Vector2(main_x,top),Vector2(main_x+main_w,top),"24434f")
		var schedule_title = "SCHEDULED TASKS"
		var actions = []
		if not sched.is_empty():
			schedule_title += "  ·  %d–%d / %d  ·  click or ↑ ↓ to select" % [first+1,last,sched.size()]
			if sched.size()>1: actions = [key_button("Previous",KEY_UP),key_button("Next",KEY_DOWN)]
			if selected_row>=0 and sched[selected_row].editable:
				actions += [key_button("Resume" if sched[selected_row].paused else "Pause",KEY_P),key_button("Remove",KEY_X)]
		label(main_x,top+fs(11)+12,schedule_title,fs(11),"8fb0bd",mono,main_w)
		if not actions.is_empty(): button_bar(actions,main_x,top+head_height,main_w)
		var row_y = top+head_height+controls_height
		if sched.is_empty():
			label(main_x,row_y+fs(12),starnet.schedule_empty_text(),fs(12),"bfe9f5",mono,main_w)
		for i in range(first,last):
			var row = Rect2(main_x,row_y+(i-first)*row_height,main_w,row_height)
			if hover=="sched:%d" % i: panel(row,"16303b",4)
			tag(row,"sched:%d" % i)
			var selected_prefix = "› " if i==selected_row else "  "
			var text = ellipsize(selected_prefix+sched[i].line,mono,fs(12),main_w)
			label(main_x,row.position.y+fs(12)+2,text,fs(12),"f2e2a8" if i==selected_row else "bfe9f5",mono,main_w)
		if starnet.routine_edit_note!="":
			label(main_x,r.end.y-10,starnet.routine_edit_note,fs(12),"bfe9f5",mono,main_w)
	task_edit.position = Vector2(r.position.x,r.end.y+8)
	task_edit.size = Vector2(wd-192,36)
	if task_edit.visible: draw_entry_actions(task_edit.position+Vector2(task_edit.size.x+6,0))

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
		var queued = starnet.queued_tasks_for(i).size()
		if rec!=null and state[0]!="idle":
			var seconds = int((rec.get("t1",Time.get_ticks_msec())-rec.get("t0",Time.get_ticks_msec()))/1000.0)
			detail = "%s  ·  %ds  ·  $%.3f" % [str(rec.prompt).replace("\n"," ").left(24),seconds,rec.usd]
		if queued>0: detail += "  ·  %d queued" % queued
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
			var low = 1
			var high = part.length()
			while low<high:
				var mid = ceili((low+high)/2.0)
				if sans.get_string_size(part.left(mid),HORIZONTAL_ALIGNMENT_LEFT,-1,points).x<=width: low = mid
				else: high = mid-1
			var split = low
			if split<part.length() and part[split]==" ": split += 1
			elif split<part.length() and part[split-1]!=" ":
				var word_end = part.left(split).rfind(" ")
				if word_end>0: split = word_end+1
			lines.append(part.left(split))
			part = part.substr(split)
	return lines

func approval_card(consent,width):
	var words = starnet.remote.card_text(consent)
	var title = words.title
	var remaining = words.body
	var points = fs(14)
	var cache_key = [title,remaining,width,points,consent.tool]
	if cache_key==approval_cache_key: return approval_cache.duplicate(true)
	var buttons = [["Y  Answer" if consent.tool=="brief.ask" else "Y  Allow","card:yes"],["N  Deny","card:no"]]
	# Always goes last, so Allow and Deny keep their places; tools that can never be granted simply lack it.
	if consent.tool!="brief.ask" and not starnet.grants.refused(consent.tool): buttons.append(["Always","card:always"])
	var buttons_width = 0.0
	for item in buttons: buttons_width += bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+24
	var titles = wrapped_lines(title,(width-buttons_width-48)*0.92,points)
	var lines = wrapped_lines(remaining,width-32,points)
	var head = maxf(titles.size()*(points+4)+16,points+30)
	approval_cache_key = cache_key
	approval_cache = {"titles":titles,"lines":lines,"buttons":buttons,"buttons_width":buttons_width,"head":head,"height":head+lines.size()*(points+4)+10}
	return approval_cache.duplicate(true)

## The card grows upward from the bottom of `box`.
func draw_journal_approval(box,consent,card=null):
	if card==null: card = approval_card(consent,box.size.x)
	if not is_same(card_seen,consent):
		card_seen = consent
		card_since = Time.get_ticks_msec()
	var points = fs(14)
	box = Rect2(box.position.x,box.end.y-card.height,box.size.x,card.height)
	panel(box,"3a2a0c",8,"ffc65e")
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

func ask_catalog(mode,placeholder,text,secret=false):
	if (mode.begins_with("setup_") or mode=="newres_answer") and input_prior_orch==null:
		input_prior_orch = orch_open
		orch_open = true
	reader_body.hide()
	reader_body.clear()
	reader_rendered = []
	task_mode = mode
	task_edit.placeholder_text = placeholder
	task_edit.secret = secret
	task_edit.text = text
	task_edit.show()
	task_edit.grab_focus()

func draw_reader():
	var interview = reader_mode in ["newres","setup"]
	if interview and (reader_body.visible or (task_edit.visible and input_prior_orch!=null)) and menu.state=="":
		interview_view.draw(self)
		return
	if not reader_body.visible: return
	var screen = screens.get(reader_mode)
	if not screen: return
	hits.clear()
	ui.draw_rect(Rect2(Vector2.ZERO,size),Color(0.0,0.02,0.04,0.97))
	var wd = minf(1000,size.x-80)
	var r = Rect2((size.x-wd)/2,24,wd,size.y-48)
	panel(r,"10242df9",14,"45626a")
	panel(Rect2(r.position,Vector2(wd,87)),"19343b",12)
	var copy = screen.copy()
	label(r.position.x+28,r.position.y+43,copy.title,31,INK,serif,wd-260)
	if explorer.mode!=explorer.View.ATLAS:
		chip(Rect2(r.end.x-244,r.position.y+16,105,34),"Minimize","minimize_reader")
	close_chip(Rect2(r.end.x-131,r.position.y+16,108,34))
	label(r.position.x+30,r.position.y+74,copy.subtitle,fs(13),MUTED,mono,wd-60)
	line(Vector2(r.position.x+24,r.position.y+86),Vector2(r.end.x-24,r.position.y+86),"24434f")
	var shown = [reader_mode,copy.hint,copy.get("more",""),copy.body,copy.get("rows",[]).map(func(row): return row.id)].hash()
	if shown!=reader_seen:
		reader_seen = shown
		reader_since = Time.get_ticks_msec()
	var buttons = hint_buttons(copy.hint)
	if copy.get("more","")!="": buttons = hint_buttons(copy.more)+buttons
	buttons = buttons.filter(func(item): return item[1]!="key:%d" % KEY_ESCAPE)
	var compact = reader_mode in ["quests","connectors","inbox","memory","history","report","brain","skills","task_queue","files"]
	var hidden = []
	var primary_id = ""
	if compact and not buttons.is_empty():
		var preferred = {"quests":KEY_ENTER,"connectors":KEY_C,"inbox":KEY_ENTER,"memory":KEY_R,"history":KEY_DOWN,"report":KEY_B,"brain":KEY_K,"skills":KEY_ENTER,"task_queue":KEY_X,"files":KEY_ENTER}[reader_mode]
		var chosen = buttons.find_custom(func(item): return item[1]=="key:%d" % preferred)
		if chosen<0: chosen = 0
		var primary = buttons[chosen]
		primary_id = primary[1]
		buttons.remove_at(chosen)
		var visible = [primary]
		for item in buttons:
			if visible.size()<4: visible.append(item)
			else: hidden.append(item)
		buttons = visible
		if not hidden.is_empty(): buttons.append(["More","reader_more"])
	if hidden.is_empty(): reader_more_open = false
	var buttons_height = button_bar(buttons,r.position.x+24,0,wd-48,false)
	var buttons_top = r.end.y-buttons_height-14
	line(Vector2(r.position.x+24,buttons_top-10),Vector2(r.end.x-24,buttons_top-10),"39535a")
	button_bar(buttons,r.position.x+24,buttons_top,wd-48,true,primary_id)
	var top = r.position.y+98
	var content_bottom = buttons_top-10
	if reader_more_open and not hidden.is_empty():
		var pop_h = hidden.size()*32+8
		var pop = Rect2(r.end.x-270,buttons_top-pop_h-14,246,pop_h)
		content_bottom = pop.position.y-8
		panel(pop,"10242d",8,"5ef2ff")
		for i in hidden.size(): command_row(Rect2(pop.position.x+5,pop.position.y+4+i*32,pop.size.x-10,29),hidden[i][0],int(hidden[i][1].substr(4)))
	var list = screen.list_entries() if compact else []
	var list_width = minf(260.0,wd*0.30) if not list.is_empty() else 0.0
	if list_width>0:
		var list_box = Rect2(r.position.x+24,top,list_width,content_bottom-top)
		panel(list_box,"0a1921",8,"24434f")
		var height = fs(15)+18
		var fit = maxi(1,int((list_box.size.y-16)/height))
		var selected = clampi(screen.list_index(),0,list.size()-1)
		var first = clampi(selected-fit+1,0,maxi(0,list.size()-fit))
		for i in range(first,mini(first+fit,list.size())):
			var row = Rect2(list_box.position.x+6,list_box.position.y+8+(i-first)*height,list_width-12,height-3)
			var id = "reader_list:%d" % i
			if i==selected or hover==id: panel(row,"163744",5,"5ef2ff" if i==selected else "")
			label(row.position.x+10,row.position.y+fs(15)+5,ellipsize(list[i],sans,fs(15),row.size.x-20),fs(15),INK,sans,row.size.x-20)
			tag(row,id)
	var detail_x = r.position.x+30+(list_width+16 if list_width>0 else 0)
	if list_width>0: panel(Rect2(detail_x-6,top,wd-(detail_x-r.position.x)-24,content_bottom-top),"0c1b23",8,"24434f")
	reader_body.position = Vector2(detail_x,top+8 if list_width>0 else top)
	reader_body.size = Vector2.ZERO if copy.has("rows") else Vector2(r.end.x-detail_x-30,content_bottom-reader_body.position.y-8)
	var aside = screen.aside(r,top)
	if aside>0: reader_body.size.x = wd-60-aside-24
	if copy.has("rows"): screen.draw_rows(r,copy.rows,top,content_bottom-fs(12)-8)
	var rendered = [copy.get("heading",""),copy.get("meta",""),copy.get("display_body",copy.body)]
	if reader_rendered!=rendered:
		reader_rendered = rendered
		reader_body.clear()
		if rendered[0]!="":
			reader_body.push_font(bold)
			reader_body.push_font_size(fs(22))
			reader_body.add_text(str(rendered[0])+"\n")
			reader_body.pop()
			reader_body.pop()
		if rendered[1]!="":
			reader_body.push_color(Color(MUTED))
			reader_body.add_text(str(rendered[1])+"\n")
			reader_body.pop()
		if rendered[0]!="" or rendered[1]!="": reader_body.add_text("\n")
		var body_text = str(rendered[2])
		if rendered[0]!="" and body_text.begins_with(str(rendered[0])+"\n\n"):
			body_text = body_text.substr(str(rendered[0]).length()+2)
		if rendered[0]=="" and rendered[1]=="": reader_body.text = body_text
		else: reader_body.add_text(body_text)
		reader_body.scroll_to_line(0)

func time_text(t):
	return TownContext.clock(t)

func paint():
	hits.clear()
	if menu and menu.state!="": return
	if explorer.mode!=explorer.View.ATLAS:
		FieldHud.draw(self)
		return
	TownAtlas.draw(self)

func project(p):
	return map_rect.position + w.camera.unproject_position(p)*map_rect.size/Vector2(vp.size)

## What a click on the map screen's buttons, lists and markers does. Ids are "name" or "kind:index".
func activate(id):
	if audio: audio.ui("click")
	var index = int(id.get_slice(":",1))
	match id.get_slice(":",0):
		"work_home":
			screens.home.open()
			return
		"chat":
			town_chat.open(selected if selected_type=="agent" and selected>=0 else -1)
			return
		"district":
			w.follow = -1
			w.target_focus = Vector3.ZERO if index==4 else w.boroughs.CENTRES[index]
			w.zoom = 3.4
			return
		"system":
			selected_type = "system"
			selected = index
			w.follow = -1
			w.target_focus = Vector3(-39,0,72)
			w.zoom = 2.6
		"return":
			change_view(ground_mode)
			return
		"tab":
			tab = index
			scroll = 0
		"place","agent":
			selected_type = id.get_slice(":",0)
			selected = index
			w.follow = -1
			w.target_focus = (w.sites[selected] if selected_type=="place" else w.agents[selected].node.position)*0.6
		"viewpc": explorer.viewing = selected
		"addres": begin_new_resident()
		"pause": w.speed = playing if w.speed==0 else 0.0
		"speed":
			playing = 2 if playing==1 else (4 if playing==2 else 1)
			if w.speed>0: w.speed = playing
		"labels": labels = not labels
		"light": w.set_evening(not w.night)
		"plus": w.zoom = minf(6.0,w.zoom*1.2)
		"minus": w.zoom = maxf(0.7,w.zoom/1.2)
		"follow":
			w.follow = -1 if w.follow==selected else selected
			if w.follow>=0: w.zoom = maxf(w.zoom,4.3)
		"home":
			w.follow = -1
			w.zoom = 1
			w.target_focus = Vector3.ZERO
			selected = -1
		"close":
			selected = -1
			w.follow = -1
		"up": scroll -= 1
		"down": scroll += 1
	ui.queue_redraw()

func hit(p):
	for j in range(hits.size()-1,-1,-1):
		if hits[j][0].has_point(p): return hits[j][1]
	return ""

func _input(e):
	if not w.scene_ready: return
	if player_visit() and (e is InputEventKey or e is InputEventMouseButton or e is InputEventMouseMotion):
		var previous = starnet.night_shift.last_input
		var night_reason = starnet.night_shift.reason(int(Time.get_unix_time_from_system()),previous)
		if starnet.night_shift.activity(starnet,int(Time.get_unix_time_from_system())):
			away_since = previous*1000.0
			night_away_reason = (night_reason if night_reason!="" else "No eligible job was started. Look in Features to check night shift.") if starnet.night_shift.state.on else ""
			screens.briefing.greet.call_deferred()
	if not menu: return
	# From the top of the screen down: the first layer that takes the event ends it.
	for layer in [entry_click_input,entry_input,starnet_panel_input,chat_input,menu_input,reader_input,console_input,desk_input,map_input]:
		if layer.call(e): return

## Clicks on the text box's own buttons, and number answers while the guide or interview waits for text. True when it took the event.
func entry_click_input(e):
	if task_edit.visible and e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
		var id = hit(e.position)
		if input_prior_orch!=null and id.begins_with("key:"):
			var code = int(id.substr(4))
			if code>=KEY_1 and code<=KEY_9:
				end_wizard_input()
				press(code)
				get_viewport().set_input_as_handled()
				return true
		match hit(e.position):
			"entry_submit":
				task_edit.text_submitted.emit(task_edit.text)
				get_viewport().set_input_as_handled()
				return true
			"entry_cancel":
				press(KEY_ESCAPE)
				get_viewport().set_input_as_handled()
				return true
	return false

## The text box on its own: Esc closes it. True when it took the event.
func entry_input(e):
	if task_edit.visible and task_mode=="screen":
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
			var owner = text_owner[0] if not text_owner.is_empty() else screens.get(reader_mode)
			task_edit.hide()
			task_mode = "task"
			text_owner = []
			if owner!=null and not town_chat.visible and not starnet_panel.visible: show_screen(owner)
			get_viewport().set_input_as_handled()
		return true
	if task_edit.visible and explorer.viewing<0 and not orch_open and not reader_body.visible:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
			task_edit.hide()
			task_mode = "task"
			reader_body.show()
			get_viewport().set_input_as_handled()
		return true
	return false

## Recruit and Recipes: Esc closes it. True when it took the event.
func starnet_panel_input(e):
	if starnet_panel.visible:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE and not starnet_panel.runner.get_popup().visible:
			starnet_panel.dismiss()
			get_viewport().set_input_as_handled()
		return true
	return false

## Town chat: Esc closes it. True when it took the event.
func chat_input(e):
	if town_chat.visible:
		if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
			town_chat.dismiss()
			get_viewport().set_input_as_handled()
		return true
	return false

## The game menus. True when it took the event.
func menu_input(e):
	if menu and menu.state!="":
		if menu.wants_gui(e): return true
		menu.handle(e)
		get_viewport().set_input_as_handled()
		return true
	return false

## The open reader screen, its buttons and its keys. True when it took the event.
func reader_input(e):
	if reader_body.visible:
		if e is InputEventMouse:
			# The text itself keeps the mouse, so the wheel and its scroll bar work.
			if reader_mode!="features" and reader_body.get_global_rect().has_point(e.position): return true
			if reader_mode=="features" and e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				screens.features.key(KEY_UP if e.button_index==MOUSE_BUTTON_WHEEL_UP else KEY_DOWN)
			overlay_mouse(e)
		if e is InputEventKey and e.pressed and (not e.echo or e.keycode in [KEY_UP,KEY_DOWN]):
			if reader_more_open and e.keycode==KEY_ESCAPE:
				reader_more_open = false
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return true
			var screen = screens.get(reader_mode)
			if screen and e.keycode in screen.keys():
				screen.key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return true
			if reader_mode=="newres" and e.keycode in [KEY_ENTER,KEY_KP_ENTER,KEY_S,KEY_B,KEY_A,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9]:
				newres_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return true
			if reader_mode=="setup" and e.keycode in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_ENTER,KEY_KP_ENTER,KEY_S,KEY_B,KEY_X,KEY_E,KEY_A,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_6,KEY_7,KEY_8,KEY_9]:
				setup_key(e.keycode)
				ui.queue_redraw()
				get_viewport().set_input_as_handled()
				return true
			if e.keycode in [KEY_M,KEY_K,KEY_J,KEY_L,KEY_ESCAPE]:
				reader_body.hide()
				reader_body.clear()
				reader_rendered = []
			get_viewport().set_input_as_handled()
		return true
	return false

## The Orchestrator console. True when it took the event.
func console_input(e):
	if orch_open:
		if task_edit.visible:
			if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
				task_edit.hide()
				end_wizard_input()
				get_viewport().set_input_as_handled()
			return true
		if e is InputEventMouse: overlay_mouse(e)
		if e is InputEventKey and e.pressed and not e.echo:
			var target = starnet.console_resident()
			var rec = starnet.runs.get(target)
			match e.keycode:
				KEY_PAGEUP,KEY_PAGEDOWN: board_scroll = clampi(board_scroll+(-6 if e.keycode==KEY_PAGEUP else 6),0,maxi(0,w.agents.size()-1))
				KEY_T,KEY_ENTER,KEY_KP_ENTER:
					if starnet.workflow_active() and not starnet.run_active(target): return true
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
				KEY_Q: screens.quests.open()
				KEY_F6: open_helper_panel(-1)
				KEY_H: screens.jobs.open()
				KEY_L: screens.connectors.open()
				KEY_F: screens.features.open()
				KEY_I: screens.inbox.open()
				KEY_G: task_note = starnet.cycle_engine(-1)
				KEY_A: task_note = starnet.toggle_read_aloud()
				KEY_D: screens.widgets.open()
				KEY_U: screens.report.open()
				KEY_S: screens.brain.open()
				KEY_B: task_note = starnet.toggle_webhooks()
				KEY_M: screens.memory.open_for(-1)
				KEY_V: open_model_editor(-1)
				KEY_K: screens.skills.open()
				KEY_J: screens.history.open_for(-1)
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
		return true
	return false

## A resident's desk, seen full screen. True when it took the event.
func desk_input(e):
	if explorer.viewing>=0:
		if task_edit.visible:
			if e is InputEventKey and e.pressed and e.keycode==KEY_ESCAPE:
				task_edit.hide()
				get_viewport().set_input_as_handled()
			return true
		if e is InputEventKey and e.pressed and not e.echo:
			match e.keycode:
				KEY_PAGEUP,KEY_PAGEDOWN:
					if desk_card_expanded and desk_card_pages>1:
						click("card:previous" if e.keycode==KEY_PAGEUP else "card:next")
				KEY_TAB: desk_tools_open = not desk_tools_open
				KEY_Q: screens.task_queue.open_for(explorer.viewing)
				KEY_Y,KEY_N:
					var rec = starnet.runs.get(explorer.viewing)
					if rec and rec.get("consent")!=null:
						if e.keycode==KEY_Y:
							if not is_same(desk_card_consent,rec.consent):
								desk_card_consent = rec.consent
								desk_card_expanded = false
								desk_card_page = 0
							var desk_width = minf(size.x-90,(size.y-150)*16.0/9.0)
							var desk_height = desk_width*9.0/16.0
							var full_card = approval_card(rec.consent,desk_width-40)
							if not desk_card_expanded and full_card.height>desk_height*0.27:
								desk_card_expanded = true
								ui.queue_redraw()
								get_viewport().set_input_as_handled()
								return true
							if full_card.height>desk_height*0.40:
								var fit = maxi(1,int((desk_height*0.40-full_card.head-10)/(fs(14)+4))-1)
								desk_card_pages = maxi(1,ceili(float(full_card.lines.size())/fit))
							if desk_card_expanded and desk_card_page<desk_card_pages-1:
								desk_card_page += 1
								ui.queue_redraw()
								get_viewport().set_input_as_handled()
								return true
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
					return true
				KEY_T:
					task_mode = "steer" if starnet.run_active(explorer.viewing) else "task"
					task_edit.placeholder_text = "Add an instruction for the running agent, then press Enter" if task_mode=="steer" else "Describe a real task for this resident, then press Enter"
					task_note = ""
					task_edit.text = ""
					task_edit.show()
					task_edit.grab_focus()
					get_viewport().set_input_as_handled()
					return true
				KEY_C:
					starnet.cancel_run(explorer.viewing)
					task_note = "Cancel sent to Core."
				KEY_F6: open_helper_panel(explorer.viewing)
				KEY_G: task_note = starnet.cycle_engine(explorer.viewing)
				KEY_M: screens.memory.open_for(explorer.viewing)
				KEY_V: open_model_editor(explorer.viewing)
				KEY_J: screens.history.open_for(explorer.viewing)
				KEY_ESCAPE:
					if desk_tools_open: desk_tools_open = false
					else: explorer.viewing = -1
				KEY_E: explorer.viewing = -1
				KEY_LEFT,KEY_A: explorer.viewing = posmod(explorer.viewing-1,w.agents.size())
				KEY_RIGHT,KEY_D: explorer.viewing = posmod(explorer.viewing+1,w.agents.size())
		if e is InputEventMouseMotion: hover = hit(e.position)
		if e is InputEventMouseButton and e.pressed and e.button_index==MOUSE_BUTTON_LEFT:
			var id = hit(e.position)
			if id=="minimize_desk": minimize_panel("desk","resident desk")
			elif id=="resident_chat": town_chat.open(explorer.viewing)
			elif id in ["desk_tools","desk_queue"]: click(id)
			elif id.begins_with("card:") or id.begins_with("key:"):
				desk_tools_open = false
				click(id)
			else: explorer.viewing = -1
		explorer.active = explorer.viewing<0 and not help_open
		get_viewport().set_input_as_handled()
		return true
	return false

## The town itself: walking, or the map with its lists. True when it took the event.
func map_input(e):
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_F2:
		screens.home.open()
		return true
	if e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_M:
		change_view(ground_mode if explorer.mode==explorer.View.ATLAS else explorer.View.ATLAS)
		return true
	if explorer.mode!=explorer.View.ATLAS:
		field_input(e)
		return true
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
				if moved: return true
				var id = hit(p)
				if id!="": activate(id)
				elif map_rect.has_point(p) and not bottom_panel.has_point(p):
					pick_world(p)
	return false

func pick_world(p):
	var nearest = -1
	var dist = 23.0
	for a in w.agents:
		var d = project(a.node.position+Vector3.UP*0.75).distance_to(p)
		if d<dist:
			nearest = a.id
			dist = d
	if nearest>=0:
		activate("agent:%d" % nearest)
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
	if nearest>=0: activate("place:%d" % nearest)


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
		if e.button_index==MOUSE_BUTTON_LEFT and id.begins_with("crewlevel:"):
			screens.history.open_for(int(id.get_slice(":",1)))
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
				if walking_menu.expanded:
					walking_menu.expanded = false
					menu.s.walking_menu = 0
					menu.save_settings()
					ui.queue_redraw()
					get_viewport().set_input_as_handled()
					return true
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
				"quests": screens.quests.open()
				"needs": screens.needs.open()
				"work_home": screens.home.open()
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
