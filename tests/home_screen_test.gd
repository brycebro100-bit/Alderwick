extends SceneTree
## Integration check with isolated APPDATA: no provider, model requests, or player save.
var t
var stage = SubViewport.new()
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	if DisplayServer.get_name()!="headless": root.hide()
	call_deferred("run")

func check(label,passed):
	print(("PASS " if passed else "FAIL ")+label)
	if not passed: failures += 1

func frames(count=4):
	for i in count: await process_frame

func fixture(who):
	return {"resident":who,"agent":"Orchestrator" if who==-1 else t.starnet.name_of(who),
		"prompt":"Prepare the weekly report","text":"","lines":[],"status":"running","engine":"native",
		"usd":0.0,"started":0,"tools":0,"turns":0,"tokens":0,"consent":null}

func run():
	stage.size = Vector2i(1280,720)
	stage.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(stage)
	t = load("res://Town.tscn").instantiate()
	stage.add_child(t)
	while not t.w.scene_ready: await process_frame
	await frames(8)
	var sn = t.starnet
	var home = t.screens.home
	check("Test save is isolated",OS.get_user_data_dir().replace("\\","/").contains("home-test-data"))
	check("Home is registered",home!=null)
	home.open()
	check("An empty town has no active work or outputs",home.summary().active.is_empty() and home.summary().outputs==0)
	home.key(KEY_RIGHT)
	home.key(KEY_DOWN)
	check("Arrow navigation reaches the fourth action",home.index==3)
	await frames(18)
	# Exercise the actual hit target and input path, not only the screen's methods.
	var request_box = Rect2()
	for item in t.hits:
		if item[1]=="toggle:needs": request_box = item[0]
	var click = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = request_box.get_center()
	t.reader_since = Time.get_ticks_msec()-600
	t._input(click)
	check("Clicking a Home card opens its destination",request_box.has_area() and t.reader_mode=="needs")
	home.open()
	home.key(KEY_3)
	check("Requests opens the existing Needs you screen",t.reader_mode=="needs")
	home.open()
	home.key(KEY_2)
	check("Idle progress opens workflow jobs",t.reader_mode=="jobs")
	t.screens.outputs.query = "missing"
	t.screens.outputs.resident_filter = "Nobody"
	t.screens.outputs.status_filter = "Discarded"
	home.open()
	home.key(KEY_4)
	check("Results clears stale library filters",t.reader_mode=="outputs" and t.screens.outputs.query=="" and t.screens.outputs.resident_filter=="All residents" and t.screens.outputs.status_filter=="All statuses")
	home.open()
	home.key(KEY_1)
	check("Start work opens the Orchestrator composer without sending",t.town_chat.visible and t.town_chat.recipient==-1 and not t.reader_body.visible and sn.runs.is_empty())
	t.town_chat.dismiss()
	sn.runs[0] = fixture(0)
	sn.runs[1] = fixture(1)
	sn.runs[1].status = "done"
	sn.budget.outputs.runs = [{"output_key":"fixture","resident":sn.name_of(0),"deliverable":{"title":"Report","summary":"Ready"},
		"artifacts":[{"path":"files/report.md"},{"path":"files/old.md"}],"output_decisions":{"file-1":"discarded"}}]
	sn.budget.ledger.day = Time.get_date_string_from_system()
	sn.budget.ledger.town = 1.25
	sn.budget.caps.town_day = 5.0
	home.open()
	check("Counts exclude finished tasks and discarded outputs",home.summary().active==[0] and home.summary().outputs==2)
	check("Home reads actual daily spending and cap",home.summary().spent==1.25 and home.summary().cap==5.0)
	home.key(KEY_2)
	check("Progress opens the active resident desk",t.explorer.viewing==0 and not t.reader_body.visible)
	sn.runs[-1] = fixture(-1)
	home.open()
	home.key(KEY_2)
	check("Progress prefers the active Orchestrator",t.orch_open and t.explorer.viewing==-1 and not t.reader_body.visible)
	t.orch_open = false
	sn.runs.clear()
	sn.line_jobs.items = [{"id":1,"name":"Review report","status":"held","note":"Waiting","steps":[],"carry":"","feedback":"","passes":0}]
	t.screens.needs.counted[1] = -100000
	home.open()
	check("Held review work appears in the requests count",home.summary().waiting==1)
	sn.budget.outputs.readable = false
	home.open()
	check("Unreadable output data is not reported as healthy",not home.summary().readable)
	sn.budget.outputs.readable = true
	for dimensions in [Vector2i(920,600),Vector2i(1280,720),Vector2i(1920,1080)]:
		stage.size = dimensions
		t.size = Vector2(dimensions)
		t.layout()
		home.open()
		await frames(8)
		var cards = []
		for item in t.hits:
			if item[1] in ["toggle:start","toggle:progress","toggle:needs","toggle:outputs"]: cards.append(item[0])
		var fits = cards.size()==4
		for card in cards:
			fits = fits and Rect2(Vector2.ZERO,t.size).encloses(card) and card.size.y>=100
		check("All four clickable cards fit at %dx%d" % [dimensions.x,dimensions.y],fits)
		if DisplayServer.get_name()!="headless" and OS.get_environment("ALDERWICK_SHOTS")!="":
			stage.get_texture().get_image().save_png(OS.get_environment("ALDERWICK_SHOTS").path_join("home-%dx%d.png" % [dimensions.x,dimensions.y]))
	t.reader_body.hide()
	var key = InputEventKey.new()
	key.keycode = KEY_F2
	key.pressed = true
	t._input(key)
	check("F2 opens Home from the town",t.reader_mode=="home" and t.reader_body.visible)
	t.reader_body.hide()
	t.change_view(t.explorer.View.ATLAS)
	t.activate("work_home")
	check("The atlas Home button opens Home",t.reader_mode=="home" and t.reader_body.visible)
	t.reader_body.hide()
	t.walking_menu.open_action(t,"work_home")
	check("The town menu opens Home",t.reader_mode=="home" and t.reader_body.visible)
	t.reader_body.hide()
	t.menu.open("title")
	t.menu.activate("play")
	check("Play opens Home after setup",t.reader_mode=="home" and t.reader_body.visible)
	print("Home checks finished: ",failures," failure(s)")
	stage.queue_free()
	await frames(3)
	quit(1 if failures else 0)
