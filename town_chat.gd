extends PanelContainer
## Town chat, laid out like StarNet's COMMS: the crew list on the left with each one's live state, the conversation on
## the right. While a resident works you see each tool they use, can steer them by typing, stop them, and answer
## approvals or questions right here. Esc or Close returns to walking.
## The header shows how full the model's context window is for this conversation; hover it or click it for the
## token count.

const MenuTheme = preload("res://menu_theme.gd")
var town
var recipient = -1
var draft = {}
var contacts = ItemList.new()
var transcript = RichTextLabel.new()
var composer = LineEdit.new()
var status = Label.new()
var send = Button.new()
var inspect = Button.new()
var stop = Button.new()
var allow = Button.new()
var deny = Button.new()
var card = PanelContainer.new()
var card_text = Label.new()
var who_label = Label.new()
var who_detail = Label.new()
var who_growth = Label.new()   # level, XP to next, confidence and reliability
var starters = HFlowContainer.new()
var gauge = Button.new()           # the context gauge: a bar under a short label; click to show the token count
var gauge_bar = Control.new()
var gauge_state = {}
var gauge_detail = false
var last_state = ""
var last_roster = ""
var feedback = ""
var refresh_left = 0.0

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
	deny.text = "Deny"
	deny.theme_type_variation = "DangerButton"
	deny.pressed.connect(func(): answer("deny"))
	card_row.add_child(deny)
	inspect.text = "Review at desk"
	inspect.pressed.connect(review)
	card_row.add_child(inspect)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color",Color("91d6d3"))
	column.add_child(status)
	var row = HBoxContainer.new()
	column.add_child(row)
	composer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	composer.text_submitted.connect(submit)
	composer.text_changed.connect(func(_value): update_send())
	row.add_child(composer)
	send.text = "Send"
	send.theme_type_variation = "PrimaryButton"
	send.pressed.connect(func(): submit(composer.text))
	row.add_child(send)

## Keeps small text at least 12 px tall on the real screen at any window scale.
func scale_text():
	theme.default_font_size = MenuTheme.px(town,16)
	contacts.add_theme_font_size_override("font_size",MenuTheme.px(town,15))
	who_detail.add_theme_font_size_override("font_size",MenuTheme.px(town,14))
	who_growth.add_theme_font_size_override("font_size",MenuTheme.px(town,13))
	gauge.add_theme_font_size_override("font_size",MenuTheme.px(town,12))
	transcript.add_theme_font_size_override("normal_font_size",MenuTheme.px(town,16))
	transcript.add_theme_font_size_override("bold_font_size",MenuTheme.px(town,16))
	transcript.add_theme_font_size_override("mono_font_size",MenuTheme.px(town,14))
	status.add_theme_font_size_override("font_size",MenuTheme.px(town,15))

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
	for child in starters.get_children(): child.queue_free()
	if town.starnet.conversation(recipient).rows().size()>0: return
	var c = town.starnet.classes.class_of(town.w.NAMES[recipient]) if recipient>=0 else {}
	var ideas = c.get("starters",[]) if recipient>=0 else ["What is the crew working on?","Plan my week","Split this goal across the crew: "]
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
		if feedback=="" or value=="/clear": composer.clear()
		fill_starters()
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

func refresh():
	var sn = town.starnet
	var rec = sn.runs.get(recipient,{})
	var busy = sn.run_active(recipient)
	var pending = rec.get("consent")
	var question = pending!=null and pending.get("tool")=="brief.ask"
	var state = town.crew_state(recipient)
	who_label.text = sn.name_of(recipient)
	var c = sn.classes.class_of(town.w.NAMES[recipient]) if recipient>=0 else {}
	who_detail.text = (c.get("name","")+"  ·  "+c.get("tagline","") if not c.is_empty() else ("Leads the crew and hands out work" if recipient<0 else town.w.ROLES[recipient%6]))+"   —   "+("needs your OK" if state[0]=="needs you" else state[0])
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
		deny.visible = true
	composer.placeholder_text = "Type your answer" if question else ("Add an instruction while %s works" % sn.name_of(recipient) if busy else "Message "+sn.name_of(recipient))
	status.text = feedback if feedback!="" else ("Working on it…" if busy and pending==null else "")
	status.visible = status.text!=""
	update_send()
	var shape = str([recipient,rec.get("runId"),rec.get("status"),rec.get("text","").length(),rec.get("lines",[]).size(),pending!=null,rec.get("ctx"),sn.budget.live_at])
	if last_state==shape: return
	last_state = shape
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
