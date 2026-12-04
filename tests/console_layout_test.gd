extends SceneTree
## Exercises command and desk controls against a temporary user profile.
var town
var stage = SubViewport.new()
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func frames(count=8):
	for i in count: await process_frame

func check(name,condition):
	print(("PASS " if condition else "FAIL ")+name)
	if not condition: failures += 1

func area(id):
	town.ui.queue_redraw()
	await frames()
	for item in town.hits:
		if item[1]==id: return item[0]
	return Rect2()

func click(id):
	var r = await area(id)
	if not r.has_area(): return false
	var event = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = true
	event.position = r.get_center()
	town._input(event)
	return true

func run():
	stage.size = Vector2i(920,600)
	stage.size_2d_override = Vector2i(1440,939)
	stage.size_2d_override_stretch = true
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	town = load("res://Town.tscn").instantiate()
	stage.add_child(town)
	while not town.w.scene_ready: await process_frame
	await frames(20)
	town.menu.close()
	town.change_view(town.explorer.View.EYES)
	town.walking_menu.expanded = true
	var escape = InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	town._input(escape)
	check("Escape closes the expanded Town menu before Pause",not town.walking_menu.expanded and town.menu.state=="")
	town._input(escape)
	check("A second Escape opens Pause",town.menu.state=="pause")
	town.menu.close()
	town.orch_open = true
	check("A small window still shows the crew board",(await area("crew:0")).has_area())
	stage.size = Vector2i(1920,1080)
	stage.size_2d_override = Vector2i(1564,880)
	town.size = Vector2(1564,880)
	town.layout()
	await frames(12)
	check("Wide console shows clickable crew",(await area("crew:0")).has_area() and (await area("crew:1")).has_area())
	var long_line = "A long scheduled task that cannot fit in this narrow column"
	var shortened = town.ellipsize(long_line,town.mono,town.fs(12),120)
	check("Long schedule text ends at a word with an ellipsis",shortened.ends_with("…") and not shortened.ends_with(" …") and town.mono.get_string_size(shortened,HORIZONTAL_ALIGNMENT_LEFT,-1,town.fs(12)).x<=120)
	var wrap_text = "Keys and spending history stay available"
	var wrapped = town.wrapped_lines(wrap_text,110,town.fs(13))
	check("Wrapped text preserves words and content","".join(PackedStringArray(wrapped))==wrap_text and wrapped.size()>1 and wrapped[0].ends_with(" "))
	var quests = await area("key:%d" % KEY_Q)
	var memory = await area("key:%d" % KEY_M)
	check("Console commands share a vertical column",quests.has_area() and memory.has_area() and absf(quests.position.x-memory.position.x)<1 and quests.position.y<memory.position.y)
	check("Quest command opens its reader",await click("key:%d" % KEY_Q) and town.reader_body.visible and town.reader_mode=="quests")
	town.starnet.quests.items = [
		{"id":1,"title":"First quest","status":"proposed","resident":"","by":"you","type":"attest","key":"","desc":"First","steps":[],"pending":false,"note":""},
		{"id":2,"title":"Second quest","status":"proposed","resident":"","by":"you","type":"attest","key":"","desc":"Second","steps":[],"pending":false,"note":""}]
	town.screens.quests.open()
	town.screens.quests.removing = "quest-2"
	check("Quest list selection changes the action target and clears confirmation",await click("reader_list:1") and (await area("reader_list:1")).has_area() and town.screens.quests.shown_id==1 and town.screens.quests.removing==null)
	town.screens.memory.records = [{"body":"First memory"},{"body":"Second memory"}]
	town.screens.memory.open()
	check("Memory list selection changes the detail",await click("reader_list:1") and (await area("reader_list:1")).has_area() and town.screens.memory.copy().body=="Second memory")
	town.screens.report.open()
	check("Report has selectable sections",(await area("reader_list:3")).has_area())
	check("Report selection changes the detail",await click("reader_list:3") and town.screens.report.index==3)
	check("Extra reader actions start hidden",not (await area("key:%d" % KEY_R)).has_area())
	check("More reveals the extra reader actions",await click("reader_more") and (await area("key:%d" % KEY_R)).has_area())
	town.reader_body.hide()
	town.orch_open = false
	town.explorer.viewing = 0
	await frames()
	check("Desk tools start closed",not (await area("key:%d" % KEY_M)).has_area())
	check("Tools opens the popover",await click("desk_tools") and town.desk_tools_open and (await area("key:%d" % KEY_M)).has_area())
	check("A tool opens the resident reader",await click("key:%d" % KEY_M) and town.reader_mode=="memory" and town.reader_body.visible)
	town.reader_body.hide()
	town.explorer.viewing = 0
	town.desk_tools_open = false
	check("Desk navigation stays in its header",(await area("key:%d" % KEY_LEFT)).has_area() and (await area("key:%d" % KEY_RIGHT)).has_area())
	var key = InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_TAB
	town._input(key)
	check("Tab opens desk tools",town.desk_tools_open)
	key.keycode = KEY_ESCAPE
	town._input(key)
	check("Escape closes tools before the desk",not town.desk_tools_open and town.explorer.viewing==0)
	town.starnet.runs[0] = {"resident":0,"agent":"Resident","prompt":"Review","text":"","lines":[],"status":"running","engine":"native","usd":0.0,"tools":0,"started":0,"consent":{"tool":"send_channel","label":"Review request","outbound":"Long request ".repeat(120)}}
	await click("desk_tools")
	var first_tool = await area("key:%d" % KEY_F6)
	var last_tool = await area("key:%d" % KEY_G)
	var pop_area = first_tool.merge(last_tool).grow(5)
	check("Tools do not cover approval",first_tool.has_area() and last_tool.has_area() and not pop_area.intersects(await area("card:expand")))
	check("Long approval is capped with a Show all control",(await area("card:expand")).has_area())
	check("Approval waits until the full request is visible",not (await area("card:yes")).has_area())
	check("Show all reveals the approval pages",await click("card:expand") and town.desk_card_expanded and not (await area("card:expand")).has_area() and ((await area("card:yes")).has_area() or (await area("card:next")).has_area()))
	town.desk_card_expanded = false
	await area("card:expand")
	key.keycode = KEY_Y
	town._input(key)
	check("Allow shortcut first expands a truncated request",town.desk_card_expanded and town.starnet.runs[0].consent!=null)
	town.starnet.runs[0].consent = {"tool":"send_channel","label":"Very long request","outbound":"Long request ".repeat(800)}
	await area("card:expand")
	await click("card:expand")
	check("Very long approval stays paginated",(await area("card:next")).has_area() and town.desk_card_pages>1 and not (await area("card:yes")).has_area())
	check("Approval pages leave the task controls visible",(await area("key:%d" % KEY_C)).has_area())
	var pages = town.desk_card_pages
	for i in range(1,pages): await click("card:next")
	check("Allow appears only on the last approval page",town.desk_card_page==pages-1 and (await area("card:yes")).has_area())
	quit(failures)
