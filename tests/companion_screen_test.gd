extends SceneTree
## Exercise the real town menu and screen without connecting to an external service.
var failures = 0
class FakeBridge extends Node:
	signal status_changed(snapshot)
	var configured = false
	var refreshes = 0
	var stopped = false
	func configure(on, _port=19519):
		configured = on
		return true
	func refresh():
		refreshes += 1
		return true
	func stop(): stopped = true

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
	check("Test uses isolated app data",OS.get_user_data_dir().replace("\\","/").contains("companion-test-data"))
	check("Companion appears in Connect",["Companion","companion"] in town.walking_menu.GROUPS.Connect)
	town.walking_menu.open_action(town,"companion")
	check("Menu opens Companion",town.reader_mode=="companion" and town.reader_body.visible)
	var screen = town.screens.companion
	check("Connection starts off",not screen.enabled and screen.copy().body.contains("Off."))
	var fake = FakeBridge.new()
	town.add_child(fake)
	screen.bridge = fake
	fake.status_changed.connect(screen.update_status)
	check("Opening the screen makes no request",fake.refreshes==0)
	screen.key(KEY_E)
	check("Opt-in starts one health check",screen.enabled and fake.configured and fake.refreshes==1)
	fake.status_changed.emit({"state":"ready","app_version":"1.2","route_schema":"3"})
	check("Ready shows real service details",screen.copy().body.contains("App version: 1.2") and screen.copy().body.contains("Route schema: 3"))
	fake.status_changed.emit({"state":"unauthorized"})
	check("Authorization errors are shown",screen.copy().body.contains("unauthorized"))
	screen.key(KEY_R)
	check("Refresh checks again",fake.refreshes==2)
	screen.key(KEY_E)
	check("Turn off stops checks",fake.stopped and not screen.enabled and screen.copy().body.contains("Off."))
	print("Companion checks finished: ",failures," failure(s)")
	town.queue_free()
	await process_frame
	quit(1 if failures else 0)
