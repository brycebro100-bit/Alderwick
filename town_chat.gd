extends PanelContainer
## Town chat, laid out like StarNet's COMMS: the crew list on the left with each one's live state, the conversation on
## the right. While a resident works you see each tool they use, can steer them by typing, stop them, and answer
## approvals or questions right here. Esc or Close returns to walking.
## The header shows how full the model's context window is for this conversation; hover it or click it for the
## token count.

const MenuTheme = preload("res://menu_theme.gd")
const NativeTools = preload("res://native_tools.gd")
const ATTACHMENT_TEXT_LIMIT = 65536
const ATTACHMENT_DOCUMENT_LIMIT = 4194304
const ATTACHMENT_IMAGE_LIMIT = 1000000
const ATTACHMENT_OFFICE = ["docx","xlsx","ipynb"]
const ATTACHMENT_IMAGES = ["png","jpg","jpeg","webp"]
const ATTACHMENT_EXTENSIONS = ATTACHMENT_OFFICE + ATTACHMENT_IMAGES + ["txt","md","csv","json","yaml","yml","xml","log"]
const TASK_TEMPLATES = [
	{"label":"Research brief","prompt":"Research this question using current, reliable sources. Compare at least two independent sources, note uncertainty, and give me a concise brief with links. Question: "},
	{"label":"Plan and start","prompt":"Break this goal into a short ordered plan. Tell me what you need from me, then start the first step you can do safely. Goal: "},
	{"label":"Review work","prompt":"Review this work for correctness, missing cases, and clarity. Give the most important findings first, explain how to reproduce issues, and suggest specific fixes. Work or folder: "}
]
const CUSTOM_TEMPLATES_PATH = "user://core-native/task-templates.json"
const CUSTOM_TEMPLATES_LIMIT = 20
const TEMPLATE_NAME_LIMIT = 48
const TEMPLATE_PROMPT_LIMIT = 4000
const TEMPLATE_FILE_LIMIT = 393216
var town
var recipient = -1
var draft = {}
var contacts = ItemList.new()
var transcript = RichTextLabel.new()
var composer = LineEdit.new()
var status = Label.new()
var send = Button.new()
var attach = Button.new()
var handoff_button = Button.new()
var attach_dialog: FileDialog
var queue_task_button = Button.new()
var inspect = Button.new()
var stop = Button.new()
var allow = Button.new()
var always = Button.new()
var deny = Button.new()
var card = PanelContainer.new()
var card_text = Label.new()
var who_label = Label.new()
var who_detail = Label.new()
var who_growth = Label.new()   # level, XP to next, confidence and reliability
var starters = HFlowContainer.new()
var template_picker = OptionButton.new()
var save_template_button = Button.new()
var delete_template_button = Button.new()
var template_hint = Label.new()
var save_template_dialog = ConfirmationDialog.new()
var save_template_name = LineEdit.new()
var delete_template_dialog = ConfirmationDialog.new()
var custom_templates = []
var custom_templates_readable = true
var pending_delete_template = ""
var gauge = Button.new()           # the context gauge: a bar under a short label; click to show the token count
var gauge_bar = Control.new()
var gauge_state = {}
var gauge_detail = false
var last_state = ""
var last_roster = ""
var feedback = ""
var refresh_left = 0.0
var last_starters = ""

func style(bg,edge,radius=8,margin=10):
	var s = StyleBoxFlat.new()
	s.bg_color = Color(bg)
	s.border_color = Color(edge)
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s

func _ready():
	hide()
	set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	offset_left = -760
	offset_right = -20
	offset_top = 20
	offset_bottom = -20
	add_theme_stylebox_override("panel",style("0d1f27fb","43727b",14,16))
	theme = MenuTheme.make(town.sans)
	visibility_changed.connect(func():
		if visible: MenuTheme.fade_in(self))
	var body = HBoxContainer.new()
	body.add_theme_constant_override("separation",14)
	add_child(body)
	# the crew list
	var left = VBoxContainer.new()
	left.custom_minimum_size.x = 220
	body.add_child(left)
	var crew = Label.new()
	crew.text = "CREW"
	crew.add_theme_font_override("font",town.mono)
	crew.add_theme_font_size_override("font_size",13)
	crew.add_theme_color_override("font_color",Color("7aebe1"))
	left.add_child(crew)
	contacts.size_flags_vertical = Control.SIZE_EXPAND_FILL
	contacts.add_theme_stylebox_override("panel",style("0a171e","24434f",8,6))
	contacts.add_theme_stylebox_override("selected",style("23454e","5ef2ff",6,6))
	contacts.add_theme_stylebox_override("selected_focus",style("23454e","5ef2ff",6,6))
	contacts.add_theme_stylebox_override("hovered",style("16303b","2d5a68",6,6))
	contacts.add_theme_constant_override("v_separation",6)
	contacts.add_theme_font_size_override("font_size",15)
	contacts.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	contacts.max_text_lines = 1
	contacts.item_selected.connect(select_contact)
	left.add_child(contacts)
	var recruit = Button.new()
	recruit.text = "+ Recruit"
	recruit.pressed.connect(func():
		dismiss()
		town.starnet_panel.open("classes"))
	left.add_child(recruit)
	# the conversation
	var column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation",10)
	body.add_child(column)
	var header = HBoxContainer.new()
	column.add_child(header)
	var names = VBoxContainer.new()
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(names)
	who_label.add_theme_font_override("font",town.serif)
	who_label.add_theme_font_size_override("font_size",26)
	names.add_child(who_label)
	who_detail.add_theme_font_size_override("font_size",14)
	who_detail.add_theme_color_override("font_color",Color("8fb0b8"))
	who_detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	names.add_child(who_detail)
	var meta = HBoxContainer.new()
	meta.add_theme_constant_override("separation",12)
	who_growth.add_theme_font_override("font",town.mono)
	who_growth.add_theme_font_size_override("font_size",13)
	who_growth.add_theme_color_override("font_color",Color("ffd88a"))
	who_growth.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who_growth.mouse_filter = Control.MOUSE_FILTER_STOP   # the full line shows on hover
	who_growth.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.add_child(who_growth)
	gauge.flat = true
	gauge.custom_minimum_size = Vector2(150,34)
	gauge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gauge.alignment = HORIZONTAL_ALIGNMENT_LEFT
	gauge.add_theme_font_override("font",town.mono)
	gauge.add_theme_font_size_override("font_size",12)
	gauge.pressed.connect(func():
		gauge_detail = not gauge_detail
		show_gauge())
	gauge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauge_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	gauge_bar.offset_top = -7
	gauge_bar.offset_bottom = -2
	gauge_bar.draw.connect(draw_gauge)
	gauge.add_child(gauge_bar)
	stop.text = "Stop"
	stop.theme_type_variation = "DangerButton"
	stop.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	stop.pressed.connect(func(): town.starnet.cancel_run(recipient))
	header.add_child(stop)
	var minimize = Button.new()
	minimize.text = "Minimize"
	minimize.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	minimize.pressed.connect(func(): town.minimize_panel("chat","chat"))
	header.add_child(minimize)
	visibility_changed.connect(func(): minimize.visible = town.explorer.mode!=town.explorer.View.ATLAS)
	var close = Button.new()
	close.text = "Close  ·  Esc"
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(dismiss)
	header.add_child(close)
	column.add_child(meta)
	meta.add_child(gauge)
	transcript.size_flags_vertical = Control.SIZE_EXPAND_FILL
	transcript.scroll_following = true
	transcript.selection_enabled = true
	transcript.bbcode_enabled = true
	transcript.add_theme_font_override("normal_font",town.sans)
	transcript.add_theme_font_override("bold_font",town.bold)
	transcript.add_theme_font_override("mono_font",town.mono)
	transcript.add_theme_stylebox_override("normal",style("0a171e","1c3540",8,14))
	column.add_child(transcript)
	starters.add_theme_constant_override("h_separation",6)
	starters.add_theme_constant_override("v_separation",6)
	column.add_child(starters)
	# an approval or question waiting on you
	card.add_theme_stylebox_override("panel",style("2a2410","d6a640",8,12))
	column.add_child(card)
	var card_box = VBoxContainer.new()
	card.add_child(card_box)
	card_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	card_text.add_theme_color_override("font_color",Color("ffe2a3"))
	card_box.add_child(card_text)
	var card_row = HBoxContainer.new()
	card_box.add_child(card_row)
	allow.text = "Allow once"
	allow.theme_type_variation = "PrimaryButton"
	allow.pressed.connect(func(): answer("once"))
	card_row.add_child(allow)
	always.text = "Always"
	always.tooltip_text = "Allow now and every time this resident asks for this tool. Revoke under Town menu, System, Approvals."
	always.pressed.connect(func(): answer("always"))
	deny.text = "Deny"
	deny.theme_type_variation = "DangerButton"
	deny.pressed.connect(func(): answer("deny"))
	card_row.add_child(deny)
	card_row.add_child(always)  # last, so Allow and Deny keep their places
	inspect.text = "Review at desk"
	inspect.pressed.connect(review)
	card_row.add_child(inspect)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color",Color("91d6d3"))
	column.add_child(status)
	var row = HBoxContainer.new()
	column.add_child(row)
	attach.text = "Attach"
	attach.tooltip_text = "Copy a supported local file into this resident's workspace and add its path to the task prompt."
	attach.pressed.connect(attach_local_file)
	row.add_child(attach)
	handoff_button.text = "Hand off"
	handoff_button.tooltip_text = "Summarize this conversation into a handoff note and start fresh"
	handoff_button.pressed.connect(hand_off)
	handoff_button.hide()
	row.add_child(handoff_button)
	composer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	composer.text_submitted.connect(submit)
	composer.text_changed.connect(func(_value): update_send())
	row.add_child(composer)
	send.text = "Send"
	send.theme_type_variation = "PrimaryButton"
	send.pressed.connect(func(): submit(composer.text))
	row.add_child(send)
	queue_task_button.text = "Queue"
	queue_task_button.tooltip_text = "Add this as a follow-up task for this resident. It starts after current work finishes."
	queue_task_button.pressed.connect(queue_composer)
	queue_task_button.hide()
	row.add_child(queue_task_button)
	var templates_row = HBoxContainer.new()
	templates_row.add_theme_constant_override("separation",6)
	column.add_child(templates_row)
	template_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	template_picker.tooltip_text = "Choose a saved task to fill the composer. It will not be sent until you press Send."
	template_picker.item_selected.connect(select_custom_template)
	templates_row.add_child(template_picker)
	save_template_button.text = "Save current"
	save_template_button.tooltip_text = "Save the current composer text to your local task template library."
	save_template_button.pressed.connect(open_save_template)
	templates_row.add_child(save_template_button)
	delete_template_button.text = "Delete…"
	delete_template_button.tooltip_text = "Delete the selected saved template after confirmation."
	delete_template_button.disabled = true
	delete_template_button.pressed.connect(confirm_delete_template)
	templates_row.add_child(delete_template_button)
	template_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	template_hint.add_theme_font_size_override("font_size",MenuTheme.px(town,12))
	template_hint.add_theme_color_override("font_color",Color("8fb0b8"))
	column.add_child(template_hint)
	add_child(save_template_dialog)
	save_template_dialog.title = "Save task template"
	save_template_dialog.get_ok_button().text = "Save"
	# AcceptDialog has no get_vbox(); its own dialog_text label would overlap a custom child, so build the content here.
	var save_template_box = VBoxContainer.new()
	var save_template_text = Label.new()
	save_template_text.text = "Name this reusable task template. Saving an existing name replaces its prompt."
	save_template_box.add_child(save_template_text)
	save_template_box.add_child(save_template_name)
	save_template_dialog.add_child(save_template_box)
	save_template_dialog.register_text_enter(save_template_name)
	save_template_name.placeholder_text = "Template name"
	save_template_name.max_length = TEMPLATE_NAME_LIMIT
	save_template_dialog.confirmed.connect(save_custom_template)
	add_child(delete_template_dialog)
	delete_template_dialog.title = "Delete task template"
	delete_template_dialog.get_ok_button().text = "Delete"
	delete_template_dialog.confirmed.connect(delete_custom_template)
	load_custom_templates()
	refresh_template_picker()

## Keeps small text at least 12 px tall on the real screen at any window scale.
func scale_text():
	theme.default_font_size = MenuTheme.px(town,16)
	contacts.add_theme_font_size_override("font_size",MenuTheme.px(town,15))
	who_detail.add_theme_font_size_override("font_size",MenuTheme.px(town,14))
	who_growth.add_theme_font_size_override("font_size",MenuTheme.px(town,13))
	gauge.add_theme_font_size_override("font_size",MenuTheme.px(town,12))
	template_hint.add_theme_font_size_override("font_size",MenuTheme.px(town,12))
	transcript.add_theme_font_size_override("normal_font_size",MenuTheme.px(town,16))
	transcript.add_theme_font_size_override("bold_font_size",MenuTheme.px(town,16))
	transcript.add_theme_font_size_override("mono_font_size",MenuTheme.px(town,14))
	status.add_theme_font_size_override("font_size",MenuTheme.px(town,15))

func valid_template(name,prompt):
	return name is String and prompt is String and not name.strip_edges().is_empty() and name.strip_edges().length()<=TEMPLATE_NAME_LIMIT and not prompt.strip_edges().is_empty() and prompt.length()<=TEMPLATE_PROMPT_LIMIT

func load_custom_templates():
	custom_templates.clear()
	custom_templates_readable = true
	if not FileAccess.file_exists(CUSTOM_TEMPLATES_PATH): return
	var file = FileAccess.open(CUSTOM_TEMPLATES_PATH,FileAccess.READ)
	if file==null or file.get_length()>TEMPLATE_FILE_LIMIT:
		custom_templates_readable = false
		template_hint.text = "Saved templates could not be read. The library is protected from being overwritten."
		return
	var data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or data.get("version")!=1 or not data.get("templates") is Array or data.templates.size()>CUSTOM_TEMPLATES_LIMIT:
		custom_templates_readable = false
		template_hint.text = "Saved templates could not be read. The library is protected from being overwritten."
		return
	var seen = {}
	for row in data.templates:
		if not row is Dictionary or not valid_template(row.get("name"),row.get("prompt")):
			custom_templates_readable = false
			custom_templates.clear()
			template_hint.text = "Saved templates could not be read. The library is protected from being overwritten."
			return
		var name = str(row.name).strip_edges()
		var key = name.to_lower()
		if seen.has(key):
			custom_templates_readable = false
			custom_templates.clear()
			template_hint.text = "Saved templates could not be read. The library is protected from being overwritten."
			return
		seen[key] = true
		custom_templates.append({"name":name,"prompt":str(row.prompt)})
	if template_hint.text=="Saved templates could not be read. The library is protected from being overwritten.": template_hint.text = ""

func save_custom_templates():
	if not custom_templates_readable or custom_templates.size()>CUSTOM_TEMPLATES_LIMIT: return false
	var payload = {"version":1,"templates":custom_templates}
	var json = JSON.stringify(payload)
	if json.to_utf8_buffer().size()>TEMPLATE_FILE_LIMIT: return false
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CUSTOM_TEMPLATES_PATH.get_base_dir()))
	var file = FileAccess.open(CUSTOM_TEMPLATES_PATH+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(json)
	file.flush()
	var ok = file.get_error()==OK
	file.close()
	if not ok: return false
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(CUSTOM_TEMPLATES_PATH+".tmp"),ProjectSettings.globalize_path(CUSTOM_TEMPLATES_PATH))==OK

func refresh_template_picker():
	template_picker.clear()
	template_picker.add_item("Saved templates…")
	template_picker.set_item_disabled(0,true)
	for item in custom_templates: template_picker.add_item(str(item.name))
	var selected = template_picker.selected
	delete_template_button.disabled = not custom_templates_readable or selected<1 or selected>custom_templates.size()
	if not custom_templates_readable:
		save_template_button.disabled = true
		template_hint.text = "Saved templates could not be read. The library is protected from being overwritten."
	else:
		save_template_button.disabled = false
		if template_hint.text=="Saved templates could not be read. The library is protected from being overwritten.": template_hint.text = ""
		if template_hint.text=="": template_hint.text = "Choose a saved template to fill the composer; Save current stores its text on this PC. Nothing is sent until you press Send."

func select_custom_template(index):
	var row_index = index-1
	if row_index<0 or row_index>=custom_templates.size(): return
	var prompt = str(custom_templates[row_index].prompt)
	composer.text = prompt
	composer.caret_column = prompt.length()
	composer.grab_focus()
	update_send()
	template_hint.text = "Loaded “%s” into the composer. Edit it, then press Send when you are ready." % custom_templates[row_index].name
	delete_template_button.disabled = false

func open_save_template():
	if not custom_templates_readable:
		template_hint.text = "Saved templates could not be read. The library is protected from being overwritten."
		return
	if composer.text.strip_edges().is_empty():
		template_hint.text = "Type a task in the composer first, then choose Save current."
		return
	if composer.text.length()>TEMPLATE_PROMPT_LIMIT:
		template_hint.text = "This task is too long to save as a template. Keep it under %d characters." % TEMPLATE_PROMPT_LIMIT
		return
	save_template_name.text = ""
	save_template_dialog.popup_centered(Vector2i(440,180))
	save_template_name.grab_focus()

func save_custom_template():
	var name = save_template_name.text.strip_edges()
	var prompt = composer.text
	if not valid_template(name,prompt):
		template_hint.text = "Enter a name (up to %d characters) and task text (up to %d characters)." % [TEMPLATE_NAME_LIMIT,TEMPLATE_PROMPT_LIMIT]
		return
	var key = name.to_lower()
	var existing = custom_templates.find_custom(func(row): return str(row.name).to_lower()==key)
	var previous = custom_templates.duplicate(true)
	if existing>=0:
		custom_templates[existing] = {"name":name,"prompt":prompt}
	else:
		if custom_templates.size()>=CUSTOM_TEMPLATES_LIMIT:
			template_hint.text = "The template library is full (%d). Delete one before saving another." % CUSTOM_TEMPLATES_LIMIT
			return
		custom_templates.append({"name":name,"prompt":prompt})
	if not save_custom_templates():
		custom_templates = previous
		template_hint.text = "Could not save the template. Your previous library is still available."
		return
	refresh_template_picker()
	template_picker.select(existing+1 if existing>=0 else custom_templates.size())
	delete_template_button.disabled = false
	template_hint.text = "Saved “%s”. Choose it above to fill the composer; it will not send until you press Send." % name

func confirm_delete_template():
	var index = template_picker.selected-1
	if index<0 or index>=custom_templates.size(): return
	pending_delete_template = str(custom_templates[index].name)
	delete_template_dialog.dialog_text = "Delete the saved template “%s”? This cannot be undone." % pending_delete_template
	delete_template_dialog.popup_centered(Vector2i(460,170))

func delete_custom_template():
	var index = custom_templates.find_custom(func(row): return str(row.name)==pending_delete_template)
	if index<0: return
	var previous = custom_templates.duplicate(true)
	custom_templates.remove_at(index)
	if not save_custom_templates():
		custom_templates = previous
		template_hint.text = "Could not delete the template. Your previous library is still available."
		return
	pending_delete_template = ""
	refresh_template_picker()
	template_hint.text = "Deleted the saved template."

func open(id):
	scale_text()
	town.explorer.release_mouse()
	town.explorer.active = false
	last_roster = ""
	fill_contacts()
	show()
	id = clampi(id,-1,town.w.agents.size()-1)
	contacts.select(id+1)
	select_contact(id+1)

func fill_contacts():
	var sn = town.starnet
	var rows = []
	for target in range(-1,town.w.agents.size()):
		var state = town.crew_state(target)
		var c = sn.classes.class_of(town.w.NAMES[target]) if target>=0 else {"name":"Leads the crew"}
		rows.append(["%s  ·  %s" % [sn.name_of(target),"needs OK" if state[0]=="needs you" else state[0]],state[1],"%s  ·  %s" % [c.get("name",town.w.ROLES[target%6] if target>=0 else ""),"needs your OK" if state[0]=="needs you" else state[0]]])
	var shape = str(rows)
	if shape==last_roster: return
	last_roster = shape
	var selected = recipient+1
	contacts.clear()
	for r in rows:
		var i = contacts.add_item(r[0])
		contacts.set_item_custom_fg_color(i,Color("eaf9ff"))
		contacts.set_item_icon_modulate(i,Color(r[1]))
		contacts.set_item_icon(i,dot_icon())
		contacts.set_item_tooltip(i,r[2])
	if selected<contacts.item_count: contacts.select(selected)

static var DOT = null
func dot_icon():
	if DOT==null:
		var image = Image.create(12,12,false,Image.FORMAT_RGBA8)
		for y in 12:
			for x in 12:
				var d = Vector2(x-5.5,y-5.5).length()
				image.set_pixel(x,y,Color(1,1,1,clampf(5.0-d,0.0,1.0)))
		DOT = ImageTexture.create_from_image(image)
	return DOT

func select_contact(index):
	draft[recipient] = composer.text
	recipient = index-1
	composer.text = draft.get(recipient,"")
	feedback = ""
	last_state = ""
	fill_starters()
	refresh()
	composer.grab_focus()

func fill_starters():
	var has_history = town.starnet.conversation(recipient).rows().size()>0
	var busy = town.starnet.run_active(recipient)
	var shape = str([recipient,has_history,busy])
	if shape==last_starters: return
	last_starters = shape
	for child in starters.get_children(): child.queue_free()
	if busy: return
	var c = town.starnet.classes.class_of(town.w.NAMES[recipient]) if recipient>=0 else {}
	# Keep the crew-splitting entry point available after the first conversation too. The
	# Orchestrator is the player's main way to hand a larger goal to several residents.
	var ideas = c.get("starters",[]) if recipient>=0 else ["Split this goal across the crew: "]
	if not has_history and recipient<0: ideas = ["What is the crew working on?","Plan my week"]+ideas
	for idea in ideas.slice(0,3):
		var b = Button.new()
		b.text = idea
		b.add_theme_font_size_override("font_size",MenuTheme.px(town,14))
		b.pressed.connect(func():
			composer.text = idea
			composer.caret_column = idea.length()
			composer.grab_focus()
			update_send())
		starters.add_child(b)
	if has_history:
		for template in TASK_TEMPLATES:
			var b = Button.new()
			b.text = template.label
			b.tooltip_text = template.prompt
			b.add_theme_font_size_override("font_size",MenuTheme.px(town,14))
			b.pressed.connect(func():
				composer.text = template.prompt
				composer.caret_column = template.prompt.length()
				composer.grab_focus()
				update_send())
			starters.add_child(b)

func dismiss():
	hide()
	town.explorer.active = not town.orch_open and town.explorer.viewing<0 and not town.help_open
	town.ui.queue_redraw()

func review():
	dismiss()
	town.orch_open = recipient<0
	town.explorer.viewing = recipient
	town.explorer.active = false

func answer(decision):
	town.starnet.answer_consent(recipient,decision)
	last_state = ""
	refresh()

func hand_off():
	feedback = town.starnet.start_handoff(recipient)
	last_state = ""
	refresh()

func submit(value):
	var sn = town.starnet
	value = value.strip_edges()
	if value=="": return
	var rec = sn.runs.get(recipient,{})
	var asking = rec.get("consent")
	if asking!=null and asking.get("tool")=="brief.ask":
		feedback = "Answer sent." if sn.answer_question(recipient,value,asking) else "That answer could not be delivered."
		composer.clear()
	elif sn.run_active(recipient):
		feedback = sn.steer_run(recipient,value)
		if feedback=="":
			feedback = "Sent while they work."
			composer.clear()
	else:
		feedback = sn.talk(value,recipient)
		if feedback=="" or feedback.begins_with("Queued follow-up task") or value=="/clear": composer.clear()
		fill_starters()
	last_state = ""
	refresh()
	composer.grab_focus()

func attach_local_file():
	if attach_dialog==null:
		attach_dialog = FileDialog.new()
		attach_dialog.title = "Attach a source file to this task"
		attach_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		attach_dialog.access = FileDialog.ACCESS_FILESYSTEM
		attach_dialog.add_filter("*.docx,*.xlsx,*.ipynb,*.txt,*.md,*.csv,*.json,*.yaml,*.yml,*.xml,*.log,*.png,*.jpg,*.jpeg,*.webp","Task source files (Office documents, text, images)")
		town.add_child(attach_dialog)
		attach_dialog.file_selected.connect(copy_task_attachment)
	attach_dialog.popup_centered_ratio(0.75)

func attachment_name(source_name,extension,tools):
	var stem = source_name.get_basename().validate_filename().strip_edges().replace(" ","-").left(64)
	if stem=="" or stem in [".",".."]: stem = "attachment"
	var folder = tools.safe_path("attachments")
	if folder=="": return ""
	var candidate = stem+"."+extension
	var suffix = 2
	while FileAccess.file_exists(tools.safe_path("attachments/"+candidate)) and suffix<10000:
		candidate = "%s-%d.%s" % [stem,suffix,extension]
		suffix += 1
	return candidate if suffix<10000 else ""

func copy_task_attachment(path):
	var extension = path.get_extension().to_lower()
	if extension not in ATTACHMENT_EXTENSIONS:
		feedback = "Choose a Word, Excel, notebook, text, or supported image file."
		refresh()
		return
	var input = FileAccess.open(path,FileAccess.READ)
	var limit = ATTACHMENT_DOCUMENT_LIMIT if extension in ATTACHMENT_OFFICE else (ATTACHMENT_IMAGE_LIMIT if extension in ATTACHMENT_IMAGES else ATTACHMENT_TEXT_LIMIT)
	if input==null or input.get_length()>limit:
		feedback = "This file is over its attachment limit (%s)." % ("4 MB for Office documents, 1 MB for images, 64 KB for text files")
		refresh()
		return
	var tools = NativeTools.new(town.w,recipient)
	var relative_folder = "attachments"
	var folder = tools.safe_path(relative_folder)
	if folder=="":
		feedback = "The resident's attachments folder path is unsafe."
		refresh()
		return
	if DirAccess.make_dir_recursive_absolute(folder)!=OK:
		feedback = "Could not create the resident's attachments folder."
		refresh()
		return
	var filename = attachment_name(path.get_file(),extension,tools)
	if filename=="":
		feedback = "Could not choose a safe attachment name."
		refresh()
		return
	var relative = relative_folder+"/"+filename
	var target = tools.safe_path(relative)
	if target=="" or FileAccess.file_exists(target):
		feedback = "That attachment path is no longer available."
		refresh()
		return
	var expected_size = input.get_length()
	var bytes = input.get_buffer(expected_size)
	if bytes.size()>limit or bytes.size()!=expected_size:
		feedback = "The task file changed while it was being read."
		refresh()
		return
	var temporary = target+".attach-"+Crypto.new().generate_random_bytes(8).hex_encode()+".tmp"
	var output = FileAccess.open(temporary,FileAccess.WRITE)
	if output==null:
		feedback = "Could not prepare the attachment copy."
		refresh()
		return
	output.store_buffer(bytes)
	output.flush()
	var error = output.get_error()
	output.close()
	if error!=OK or FileAccess.file_exists(target) or DirAccess.rename_absolute(temporary,target)!=OK:
		DirAccess.remove_absolute(temporary)
		feedback = "Could not copy the file into the resident's workspace."
		refresh()
		return
	var reference = "Please use the attached file: files/"+relative
	composer.text = composer.text.strip_edges()+("  " if composer.text.strip_edges()!="" else "")+reference
	composer.caret_column = composer.text.length()
	feedback = "Copied %s into %s's workspace and added its path to the prompt. The file stays there if you remove it from the prompt." % [filename,town.starnet.name_of(recipient)]
	last_state = ""
	refresh()
	composer.grab_focus()

func queue_composer():
	var value = composer.text.strip_edges()
	if value=="": return
	if value=="/recap":
		feedback = "Use Send to request a recap."
	else:
		feedback = town.starnet.talk(value,recipient)
		if feedback.begins_with("Queued follow-up task"): composer.clear()
	last_state = ""
	refresh()
	composer.grab_focus()

func _process(dt):
	if not visible: return
	refresh_left -= dt
	if refresh_left<=0:
		refresh_left = 0.25
		fill_contacts()
		refresh()

func update_send():
	send.disabled = composer.text.strip_edges()==""
	queue_task_button.disabled = composer.text.strip_edges()==""

func refresh():
	var sn = town.starnet
	var rec = sn.runs.get(recipient,{})
	var busy = sn.run_active(recipient)
	var queued = recipient>=0 and (busy or sn.checkpoint_busy(recipient) or sn.workflow_active() or not sn.queued_tasks_for(recipient).is_empty())
	var pending = rec.get("consent")
	var question = pending!=null and pending.get("tool")=="brief.ask"
	attach.disabled = question
	var state = town.crew_state(recipient)
	who_label.text = sn.name_of(recipient)
	var c = sn.classes.class_of(town.w.NAMES[recipient]) if recipient>=0 else {}
	var queue_detail = "  ·  %d queued" % sn.queued_tasks_for(recipient).size() if recipient>=0 and not sn.queued_tasks_for(recipient).is_empty() else ""
	who_detail.text = (c.get("name","")+"  ·  "+c.get("tagline","") if not c.is_empty() else ("Leads the crew and hands out work" if recipient<0 else town.w.ROLES[recipient%6]))+"   —   "+("needs your OK" if state[0]=="needs you" else state[0])+queue_detail
	who_detail.add_theme_color_override("font_color",Color("8fb0bd" if state[0]=="idle" else state[1]))
	var growth = sn.growth.line(sn.name_of(recipient))
	who_growth.text = " · ".join(growth.split(" · ").slice(0,2))
	who_growth.tooltip_text = growth.replace(" · ","
")
	stop.visible = busy
	card.visible = pending!=null
	if pending!=null:
		card_text.text = ("%s asks you:\n%s" % [sn.name_of(recipient),pending.get("label","")]) if question else ("%s wants to %s" % [sn.name_of(recipient),pending.get("label",pending.get("tool","act"))])
		allow.visible = not question
		always.visible = not question and not sn.grants.refused(pending.get("tool",""))
		deny.visible = true
	composer.placeholder_text = "Type your answer" if question else ("Add an instruction while %s works" % sn.name_of(recipient) if busy else "Message "+sn.name_of(recipient))
	send.text = "Steer" if busy else "Send"
	queue_task_button.visible = queued
	queue_task_button.disabled = composer.text.strip_edges()==""
	var hint = "Context almost full — Hand off keeps the important parts." if gauge_state.get("level")=="crit" and handoff_button.visible else ""
	var failed = str(rec.get("handoff_error",""))
	status.text = feedback if feedback!="" else (failed if failed!="" else ("Working on it…" if busy and pending==null else hint))
	status.visible = status.text!=""
	update_send()
	var shape = str([recipient,rec.get("runId"),rec.get("status"),rec.get("text","").length(),rec.get("lines",[]).size(),pending!=null,rec.get("ctx"),sn.budget.live_at,queued,sn.queued_tasks_for(recipient).size(),sn.task_queue_error(recipient)])
	if last_state==shape: return
	last_state = shape
	fill_starters()
	gauge_state = sn.context_gauge(recipient)
	show_gauge()
	transcript.clear()
	var rows = sn.conversation(recipient).rows()
	for message in rows: bubble(message.who=="you",sn.name_of(recipient),str(message.text))
	if rows.is_empty() and not busy:
		transcript.push_color(Color("8fb0b8"))
		transcript.add_text("Start a conversation with %s. Ask a question, or give them a task — they will use their tools and show each step here." % sn.name_of(recipient))
		transcript.pop()
	if busy:
		if not rec.get("chat_turn",false):
			transcript.push_color(Color("8fb0b8"))
			transcript.add_text("Working on: %s\n" % str(rec.get("display_prompt",rec.get("prompt",""))).replace("\n"," ").left(240))
			transcript.pop()
		var steps = rec.get("lines",[]).filter(func(l): return str(l[0]).begins_with("⋯ ")).map(func(l): return str(l[0]).substr(2).get_slice(" ",0))
		if not steps.is_empty():
			transcript.push_color(Color("ffc65e"))
			transcript.push_mono()
			transcript.add_text("  ".join(PackedStringArray(steps.slice(-6).map(func(s): return "▶ "+s)))+"\n")
			transcript.pop()
			transcript.pop()
		if rec.get("chat_turn",false) and str(rec.get("text",""))!="": bubble(false,sn.name_of(recipient),str(rec.text))

func show_gauge():
	var g = gauge_state
	gauge.text = ("" if str(g.label).begins_with("context") else "Context  ")+(g.count if gauge_detail and g.count!="" else g.label)
	gauge.tooltip_text = g.detail+"\nHow much of the model's memory for one request this conversation fills. Click to switch views."
	gauge.add_theme_color_override("font_color",g.colour)
	gauge.add_theme_color_override("font_hover_color",g.colour.lightened(0.2))
	gauge_bar.visible = g.level!="unknown"
	handoff_button.visible = recipient>=0 and g.level in ["warn","crit"] and not town.starnet.run_active(recipient)
	gauge_bar.queue_redraw()

func draw_gauge():
	var r = Rect2(Vector2.ZERO,gauge_bar.size)
	gauge_bar.draw_rect(r,Color("1c3540"))
	if gauge_state.get("frac",0.0)>0: gauge_bar.draw_rect(Rect2(r.position,Vector2(maxf(2.0,r.size.x*gauge_state.frac),r.size.y)),gauge_state.colour)

func bubble(mine,name,text):
	transcript.push_paragraph(HORIZONTAL_ALIGNMENT_RIGHT if mine else HORIZONTAL_ALIGNMENT_LEFT)
	transcript.push_bold()
	transcript.push_color(Color("9ab6c0" if mine else "7aebe1"))
	transcript.add_text("You" if mine else name)
	transcript.pop()
	transcript.pop()
	transcript.add_text("\n")
	transcript.push_bgcolor(Color("1d3a46" if mine else "13303a"))
	transcript.push_color(Color("eaf9ff"))
	transcript.add_text(" "+text.strip_edges()+" ")
	transcript.pop()
	transcript.pop()
	transcript.pop()
	transcript.add_text("\n\n")
