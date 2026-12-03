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
	var quests = await area("key:%d" % KEY_Q)
	var memory = await area("key:%d" % KEY_M)
	check("Console commands share a vertical column",quests.has_area() and memory.has_area() and absf(quests.position.x-memory.position.x)<1 and quests.position.y<memory.position.y)
	check("Quest command opens its reader",await click("key:%d" % KEY_Q) and town.reader_body.visible and town.reader_mode=="quests")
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
	quit(failures)
