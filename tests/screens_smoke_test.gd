extends SceneTree
## Open every reader screen, draw it and press its common keys, so a runtime script error in any screen shows up.
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func check(label,passed):
	print(("PASS " if passed else "FAIL ")+label)
	if not passed: failures += 1

func run():
	var town = load("res://Town.tscn").instantiate()
	root.add_child(town)
	while not town.w.scene_ready: await process_frame
	for mode in town.SCREENS:
		var screen = town.screens[mode]
		town.show_screen(screen)
		for i in 3: await process_frame
		var copy = screen.copy()
		check("%s opens" % mode,copy is Dictionary and str(copy.get("title","")).length()>0)
		for code in [KEY_DOWN,KEY_UP,KEY_S,KEY_C]:
			if screen.has_method("key"): screen.key(code)
			await process_frame
		if town.task_edit.visible: town.task_edit.hide(); town.task_mode = "task"
	quit(1 if failures>0 else 0)
