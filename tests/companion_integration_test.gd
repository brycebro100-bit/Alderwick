extends SceneTree
## Real screen and bridge against a local, controlled HTTP server; no player save or external service.
var failures = 0
var server = TCPServer.new()
var peer: StreamPeerTCP
var request = ""
var response = ""
var hold = false

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func _process(_delta):
	if server.is_connection_available() and peer==null: peer = server.take_connection()
	if peer:
		peer.poll()
		if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED:
			peer = null
			return false
		var available = peer.get_available_bytes()
		if available>0: request += peer.get_utf8_string(available)
		if request.contains("\r\n\r\n") and not hold:
			peer.put_data(response.to_utf8_buffer())
			peer.disconnect_from_host()
			peer = null
	return false

func check(label,ok):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1

func answer(body):
	request = ""
	response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n%s" % [body.to_utf8_buffer().size(),body]

func wait_state(screen,expected):
	for i in 300:
		if screen.status.get("state")==expected: return true
		await create_timer(0.01).timeout
	return false

func wait_request():
	for i in 300:
		if request.contains("\r\n\r\n"): return true
		await create_timer(0.01).timeout
	return false

func run():
	check("Fixture server starts",server.listen(0,"127.0.0.1")==OK)
	var town = load("res://Town.tscn").instantiate()
	root.add_child(town)
	while not town.w.scene_ready: await process_frame
	var screen = town.screens.companion
	screen.port = server.get_local_port()
	town.walking_menu.open_action(town,"companion")
	check("Opening is opt-in",not screen.enabled and screen.bridge==null and request=="")
	answer('{"ok":true,"app":"Omniscio","ready":true,"appVersion":"1.2","routeSchemaV":3}')
	screen.key(KEY_E)
	check("Real bridge reaches ready",await wait_state(screen,"ready"))
	check("Ready shows actual service version",screen.copy().body.contains("1.2"))
	answer('{"ok":true,"app":"Omniscio","ready":false}')
	screen.key(KEY_R)
	check("Unready service is unavailable",await wait_state(screen,"unavailable"))
	answer('{"ok":true,"app":"Omniscio","ready":true}')
	hold = true
	screen.key(KEY_R)
	check("Delayed request reaches fixture",await wait_request())
	screen.key(KEY_E)
	hold = false
	await create_timer(0.1).timeout
	check("Stopping pending request remains disconnected",not screen.enabled and screen.status.get("state")=="disconnected")
	if peer: peer.disconnect_from_host()
	peer = null
	answer('{"ok":true,"app":"Omniscio","ready":true}')
	screen.open()
	screen.key(KEY_E)
	check("Reopening and enabling works",await wait_state(screen,"ready"))
	hold = true
	answer('{"ok":true,"app":"Omniscio","ready":true}')
	screen.key(KEY_R)
	check("Teardown request reaches fixture",await wait_request())
	var reference = weakref(screen.bridge)
	# Reader controllers reference their town; break test-owned references before teardown.
	for reader in town.screens.values(): reader.town = null
	town.screens.clear()
	town.queue_free()
	await process_frame
	await process_frame
	check("Town teardown frees pending bridge",reference.get_ref()==null)
	if peer: peer.disconnect_from_host()
	server.stop()
	print("Companion integration checks finished: ",failures," failure(s)")
	quit(1 if failures else 0)
