extends SceneTree

var failures = 0
func check(label, passed):
	print(("PASS: " if passed else "FAIL: ")+label)
	if not passed: failures += 1

func _initialize():
	check("windowed startup uses the desktop work area",int(ProjectSettings.get_setting("display/window/size/mode",0))==DisplayServer.WINDOW_MODE_MAXIMIZED)
	call_deferred("run")

func settle():
	await create_timer(0.3).timeout

func run():
	if DisplayServer.get_name()=="headless":
		quit(failures)
		return
	var menu = load("res://menu.gd").new()
	await settle()
	check("startup is maximized",DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_MAXIMIZED)
	var usable = DisplayServer.screen_get_usable_rect()
	var client = Rect2i(DisplayServer.window_get_position(),DisplayServer.window_get_size())
	check("game fits above taskbar",usable.encloses(client))
	print("Desktop work area: ",usable,"; game: ",client)
	menu.s.window = 1
	menu.apply_display_mode()
	await settle()
	check("fullscreen still works",DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_FULLSCREEN)
	menu.s.window = 0
	menu.apply_display_mode()
	await settle()
	check("leaving fullscreen restores maximized mode",DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_MAXIMIZED)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	await settle()
	DisplayServer.window_set_size(Vector2i(960,640))
	await settle()
	menu.apply_display_mode()
	await settle()
	check("other settings preserve a resized window",DisplayServer.window_get_mode()==DisplayServer.WINDOW_MODE_WINDOWED and DisplayServer.window_get_size()==Vector2i(960,640))
	menu.free()
	quit(failures)
