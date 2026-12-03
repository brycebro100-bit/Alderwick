extends PanelContainer
## StarNet's Recruit and Recipes screens. Recruit adds a resident as one of StarNet's agent classes; Recipes runs one of
## StarNet's ready tasks with the resident you pick. Everything is clickable; Esc or Close returns to walking.

const Catalog = preload("res://starnet_catalog.gd")
const MenuTheme = preload("res://menu_theme.gd")
var recruiter = preload("res://recruiter.gd").new()   # who to hire next, from what the player asks for
var town
var kind = "classes"      # "classes" (Recruit) or "recipes"
var group = ""
var picked = {}
var notice = ""
var title = Label.new()
var tabs = {}
var groups_box = VBoxContainer.new()
var search = LineEdit.new()
var grid = GridContainer.new()
var list_view = VBoxContainer.new()
var detail = VBoxContainer.new()
var about = VBoxContainer.new()   # the detail view's left column: what this is
var form = VBoxContainer.new()    # and its right column: what to fill in and the main button
var detail_scroll = ScrollContainer.new()
var status = Label.new()
var fields = {}           # recipe param key -> LineEdit
var runner = OptionButton.new()
var name_edit = LineEdit.new()
var suggestion = PanelContainer.new()   # the "Recommended" card above the class grid
var suggested = {}        # recruiter.for_town(): class_id, reason, row

func _ready():
	hide()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left","top","right","bottom"]: set("offset_"+side,(1 if side in ["left","top"] else -1)*28)
	add_theme_stylebox_override("panel",box("0d1f27fa","43727b",14,18))
	theme = MenuTheme.make(town.sans)
	visibility_changed.connect(func():
		if visible: MenuTheme.fade_in(self))
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation",12)
	add_child(column)
	var header = HBoxContainer.new()
	header.add_theme_constant_override("separation",8)
	column.add_child(header)
	title.add_theme_font_override("font",town.serif)
	title.add_theme_font_size_override("font_size",30)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	for k in [["classes","Recruit"],["recipes","Recipes"]]:
		var b = Button.new()
		b.text = k[1]
		b.toggle_mode = true
		b.pressed.connect(func(): open(k[0]))
		tabs[k[0]] = b
		header.add_child(b)
	var close = Button.new()
	close.text = "Close  ·  Esc"
	close.pressed.connect(dismiss)
	var gap = Control.new()
	gap.custom_minimum_size.x = 14
	header.add_child(gap)
	header.add_child(close)
	var body = HBoxContainer.new()
	body.add_theme_constant_override("separation",16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(body)
	groups_box.custom_minimum_size.x = 190
	groups_box.add_theme_constant_override("separation",6)
	body.add_child(groups_box)
	var right = VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(right)
	list_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(list_view)
	list_view.add_child(suggestion)
	search.placeholder_text = "Search"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_t): fill_grid())
	list_view.add_child(search)
	var scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_view.add_child(scroll)
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation",10)
	grid.add_theme_constant_override("v_separation",10)
	scroll.add_child(grid)
	detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(detail_scroll)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.add_theme_constant_override("separation",10)
	detail_scroll.add_child(detail)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color",Color("9fe6e0"))
	status.add_theme_font_size_override("font_size",16)
	column.add_child(status)

func box(bg,edge,radius,margin):
	var s = StyleBoxFlat.new()
	s.bg_color = Color(bg)
	s.border_color = Color(edge)
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(margin)
	return s

func open(which="classes",note=""):
	town.explorer.release_mouse()
	town.explorer.active = false
	if which!=kind: group = ""
	kind = which
	picked = {}
	notice = note
	search.text = ""
	show()
	refresh()

func dismiss():
	hide()
	town.explorer.active = not town.orch_open and town.explorer.viewing<0 and not town.help_open and not town.reader_body.visible
	town.ui.queue_redraw()

## Esc inside a card goes back to the list first; the town then closes the panel on the next Esc.
func _input(e):
	if visible and not picked.is_empty() and e is InputEventKey and e.pressed and not e.echo and e.keycode==KEY_ESCAPE and not runner.get_popup().visible:
		picked = {}
		notice = ""
		refresh()
		get_viewport().set_input_as_handled()

func px(points):
	return MenuTheme.px(town,points)

func refresh():
	theme.default_font_size = px(16)   # buttons, fields and the status line stay readable at small window sizes
	status.add_theme_font_size_override("font_size",px(16))
	title.text = "Recruit a specialist" if kind=="classes" else "Recipes"
	for k in tabs: tabs[k].button_pressed = k==kind
	for child in groups_box.get_children(): child.queue_free()
	for g in [""]+Catalog.groups(kind):
		var b = Button.new()
		b.text = "All" if g=="" else g
		b.toggle_mode = true
		b.button_pressed = g==group
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.pressed.connect(func():
			group = g
			picked = {}
			refresh())
		groups_box.add_child(b)
	var hint = Label.new()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color",Color("8fb0bd"))
	hint.add_theme_font_size_override("font_size",px(14))
	hint.text = "%d residents in town.\nPick a class to add one." % town.w.agents.size() if kind=="classes" else "Pick a recipe, fill in the blanks, choose who runs it."
	groups_box.add_child(hint)
	list_view.visible = picked.is_empty()
	detail_scroll.visible = not picked.is_empty()
	if picked.is_empty():
		fill_suggestion()
		fill_grid()
	else: fill_detail()
	status.text = notice
	status.visible = notice!=""

func fill_grid():
	for child in grid.get_children(): child.queue_free()
	var words = search.text.strip_edges().to_lower()
	for row in Catalog.in_group(kind,group):
		if words!="" and not (row.name+" "+row.tagline+" "+row.blurb).to_lower().contains(words): continue
		var card = Button.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size.y = px(16)*2.6+26
		card.add_theme_font_size_override("font_size",px(16))
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.text = "%s  %s\n%s" % [row.emoji,row.name,row.tagline]
		var accent = Color(row.get("accent","#7aebe1"))
		for state in ["normal","hover","pressed"]:
			var s = box("142c36" if state=="normal" else "1f4450","2d5a68",8,12)
			s.border_width_left = 4
			s.border_color = accent if state!="normal" else accent.darkened(0.25)
			card.add_theme_stylebox_override(state,s)
		card.pressed.connect(func():
			picked = row
			notice = ""
			refresh())
		grid.add_child(card)

func label(value,points=16,color="d7e6ea",font=null):
	var l = Label.new()
	l.text = value
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size",px(points))
	l.add_theme_color_override("font_color",Color(color))
	if font: l.add_theme_font_override("font",font)
	return l

## Adds a line of text to the detail view: the about column by default, or the form column.
func text(value,points=16,color="d7e6ea",font=null,into=null):
	var l = label(value,points,color,font)
	(into if into!=null else about).add_child(l)
	return l

## The "Recommended" card: the class to hire next and the real counts behind it, with Hire, details and Not now.
## Hidden until the player has asked for enough of one kind of work that nobody on the crew covers.
func fill_suggestion():
	for child in suggestion.get_children(): child.queue_free()
	suggested = {}
	if kind=="classes" and town.w.agents.size()<town.w.hall.MAX_DESKS:
		suggested = recruiter.for_town(town.starnet,town.w.NAMES.slice(0,town.w.agents.size()))
	suggestion.visible = not suggested.is_empty()
	if suggested.is_empty(): return
	var row = suggested.row
	var accent = Color(row.get("accent","#7aebe1"))
	var frame = box("17343f","2d5a68",10,14)
	frame.border_width_left = 5
	frame.border_color = accent
	suggestion.add_theme_stylebox_override("panel",frame)
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation",6)
	suggestion.add_child(column)
	column.add_child(label("Recommended for you",13,accent.to_html(false)))
	column.add_child(label("%s  %s  ·  %s" % [row.emoji,row.name,row.tagline],20,"eaf9ff",town.bold))
	column.add_child(label(suggested.reason,15))
	var buttons = HBoxContainer.new()
	buttons.add_theme_constant_override("separation",8)
	column.add_child(buttons)
	for b in [["Hire %s" % row.name,hire_suggested],["See details",show_suggested],["Not now",dismiss_suggestion]]:
		var button = Button.new()
		button.text = b[0]
		if b[1]==hire_suggested: button.theme_type_variation = "PrimaryButton"
		button.pressed.connect(b[1])
		buttons.add_child(button)

func hire_suggested():
	picked = suggested.row
	name_edit.text = ""
	recruit()

func show_suggested():
	picked = suggested.row
	notice = ""
	refresh()

func dismiss_suggestion():
	recruiter.dismiss(suggested.class_id)
	notice = "Okay, %s will not be suggested for a week." % suggested.row.name
	refresh()

func fill_detail():
	for kept in [name_edit,runner]:
		if kept.get_parent(): kept.get_parent().remove_child(kept)   # kept and reused
	for child in detail.get_children(): child.queue_free()
	fields = {}
	var row = picked
	var back = Button.new()
	back.text = "‹ Back to the list  ·  Esc"
	back.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back.pressed.connect(func():
		picked = {}
		notice = ""
		refresh())
	detail.add_child(back)
	# Two columns: what it is on the left, the form with its one main button on the right.
	var columns = HBoxContainer.new()
	columns.add_theme_constant_override("separation",24)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail.add_child(columns)
	about = VBoxContainer.new()
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about.size_flags_stretch_ratio = 1.15
	about.add_theme_constant_override("separation",10)
	columns.add_child(about)
	var card = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	card.add_theme_stylebox_override("panel",box("0f242c","2d5a68",10,16))
	columns.add_child(card)
	form = VBoxContainer.new()
	form.add_theme_constant_override("separation",10)
	card.add_child(form)
	text("%s  %s" % [row.emoji,row.name],30,"eaf9ff",town.serif)
	text(row.tagline,17,str(row.get("accent","#7aebe1")).trim_prefix("#"))
	if str(row.blurb).strip_edges()!=str(row.tagline).strip_edges(): text(row.blurb,16)   # some recipes repeat the tagline
	var gear = ", ".join(PackedStringArray(row.get("gear",[])))
	var skills = ", ".join(PackedStringArray(row.get("skills",[]).map(func(slug): return Catalog.skill(slug).get("name",slug))))
	text("Uses: %s%s" % [gear if gear!="" else "chat only","   ·   Skills: "+skills if skills!="" else ""],14,"8fb0b8")
	if kind=="classes":
		if not row.get("starters",[]).is_empty():
			text("Things to ask them: "+"  ·  ".join(PackedStringArray(row.starters)),14,"8fb0b8")
		text("Name",15,"eaf9ff",town.bold,form)
		name_edit.placeholder_text = "Leave empty for a suggested name"
		form.add_child(name_edit)
		var go = Button.new()
		go.text = "Recruit %s" % row.name
		go.theme_type_variation = "PrimaryButton"
		go.disabled = town.w.agents.size()>=town.w.hall.MAX_DESKS
		go.pressed.connect(recruit)
		form.add_child(go)
		return
	var cadence = Catalog.CADENCE.get(row.get("cadence",""))
	if cadence!=null: text("A standing watch: it remembers earlier runs and reports what changed. Repeat it %s, or run it once." % cadence[2],14,"8fb0b8")
	for p in row.get("params",[]):
		text(p.label+("" if p.get("required",true) else "  (optional)"),15,"eaf9ff",town.bold,form)
		var edit = LineEdit.new()
		edit.placeholder_text = p.placeholder if p.placeholder!="" else p.get("default","")
		form.add_child(edit)
		fields[p.key] = edit
	text("Who runs it",15,"eaf9ff",town.bold,form)
	runner.clear()
	runner.add_item("Orchestrator")
	for i in town.w.agents.size():
		var c = town.starnet.classes.class_of(town.w.NAMES[i])
		runner.add_item(town.w.NAMES[i]+("  ·  "+c.name if not c.is_empty() else ""))
	runner.select(town.starnet.classes.suggest(row,town.w.NAMES.slice(0,town.w.agents.size()))+1)
	form.add_child(runner)
	var buttons = HBoxContainer.new()
	form.add_child(buttons)
	var go = Button.new()
	go.text = "Run now"
	go.theme_type_variation = "PrimaryButton"
	go.pressed.connect(run_recipe)
	buttons.add_child(go)
	if cadence!=null:
		var again = Button.new()
		again.text = "Repeat %s" % cadence[2]
		again.pressed.connect(repeat_recipe)
		buttons.add_child(again)

func recruit():
	var w = town.w
	var index = w.agents.size()
	var problem = town.recruit_class(picked.id,name_edit.text)
	if problem!="":
		notice = problem
		refresh()
		return
	var who = w.NAMES[index]
	name_edit.text = ""
	var label = picked.name
	picked = {}
	notice = "%s joined as your %s, at desk %d. Find them in the crew list or Town chat." % [who,label,index+1]
	refresh()

func repeat_recipe():
	var values = {}
	for key in fields: values[key] = fields[key].text
	var made = Catalog.fill(picked,values)
	if made.has("error"):
		notice = made.error
		refresh()
		return
	var who = town.starnet.name_of(runner.selected-1)
	var problem = town.starnet.schedule_workflow(Catalog.schedule_manifest(picked,made.task,who))
	notice = problem if problem!="" else "%s will run %s %s. Pause or remove it in the Orchestrator's schedules." % [who,picked.name,Catalog.CADENCE[picked.cadence][2]]
	refresh()

func run_recipe():
	var values = {}
	for key in fields: values[key] = fields[key].text
	var made = Catalog.fill(picked,values)
	if made.has("error"):
		notice = made.error
		refresh()
		return
	if not town.starnet.native_ready():
		notice = "Connect an AI first: Town menu > Settings > AI connection."
		refresh()
		return
	var who = runner.selected-1
	if town.starnet.run_active(who):
		notice = "%s is busy. Pick someone else or wait." % town.starnet.name_of(who)
		refresh()
		return
	var problem = town.starnet.start_run(who,made.task)
	if problem=="" and town.starnet.runs.has(who):
		town.starnet.runs[who].display_prompt = "Recipe: "+picked.name
		town.starnet.runs[who].recipe = picked.name
	notice = problem if problem!="" else "%s is running %s. Follow it in the crew list." % [town.starnet.name_of(who),picked.name]
	refresh()
