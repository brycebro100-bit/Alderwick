extends SceneTree
const Bridge = preload("res://omniscio_bridge.gd")
var failures := 0
var bridge
var server := TCPServer.new()
var peer: StreamPeerTCP
var request := ""
var answer := ""
var hold_response := false
var events := []
func check(label: String, value: bool) -> void:
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func _initialize() -> void: call_deferred("run")
func _process(_delta: float) -> bool:
	if server.is_connection_available(): peer = server.take_connection()
	if peer != null:
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			peer = null
			return false
		var available := peer.get_available_bytes()
		if available > 0:
			request += peer.get_utf8_string(available)
			if request.contains("\r\n\r\n") and not hold_response:
				peer.put_data(answer.to_utf8_buffer())
				peer.disconnect_from_host()
				peer = null
	return false
func response(code: String, body: String) -> void:
	request = ""
	answer = "HTTP/1.1 " + code + "\r\nContent-Type: application/json\r\nContent-Length: " + str(body.to_utf8_buffer().size()) + "\r\nConnection: close\r\n\r\n" + body
func wait_finished() -> void:
	for i in 400:
		if events.size() >= 2: return
		await create_timer(0.01).timeout
func run() -> void:
	bridge = Bridge.new()
	root.add_child(bridge)
	bridge.status_changed.connect(func(snapshot): events.append(snapshot))
	check("invalid port rejected", not bridge.configure(true, 0))
	check("disabled does not start", not bridge.refresh())
	check("fixture listening", server.listen(0, "127.0.0.1") == OK)
	var port := server.get_local_port()
	check("configure", bridge.configure(true, port))
	response("200 OK", '{"ok":true,"app":"Omniscio","ready":true,"appVersion":"1.2","routeSchemaV":3,"projectNames":["private"]}')
	check("refresh starts", bridge.refresh())
	check("concurrent refresh rejected", not bridge.refresh())
	await wait_finished()
	check("normalized ready result", events.size() == 2 and events[1] == {"state":"ready","app_version":"1.2","route_schema":"3"})
	check("only status without credentials", request.begins_with("GET /status ") and not request.to_lower().contains("authorization:"))
	events.clear()
	response("200 OK", '{"ok":true,"app":"Omniscio","ready":false}')
	bridge.refresh()
	await wait_finished()
	check("unready never ready", events.size() == 2 and events[1].state == "unavailable")
	events.clear()
	response("200 OK", '{"ok":true,"app":"Omniscio","ready":true,"appVersion":42}')
	bridge.refresh()
	await wait_finished()
	check("non-string version rejected", events.size() == 2 and events[1] == {"state":"invalid","app_version":"","route_schema":""})
	events.clear()
	response("200 OK", '{"ok":true,"app":"Omniscio","ready":true,"routeSchemaV":1.5}')
	bridge.refresh()
	await wait_finished()
	check("fractional schema rejected", events.size() == 2 and events[1].state == "invalid")
	events.clear()
	response("200 OK", '{"ok":true,"app":"Omniscio","ready":true,"routeSchemaV":"3"}')
	bridge.refresh()
	await wait_finished()
	check("string schema rejected", events.size() == 2 and events[1].state == "invalid")
	events.clear()
	response("401 Unauthorized", '{}')
	bridge.refresh()
	await wait_finished()
	check("unauthorized", events.size() == 2 and events[1].state == "unauthorized")
	events.clear()
	response("403 Forbidden", "{}")
	bridge.refresh()
	await wait_finished()
	check("forbidden", events.size() == 2 and events[1].state == "forbidden")
	events.clear()
	response("404 Not Found", "{}")
	bridge.refresh()
	await wait_finished()
	check("unsupported", events.size() == 2 and events[1].state == "unsupported")
	events.clear()
	response("200 OK", '{"ok":true}')
	bridge.refresh()
	await wait_finished()
	check("invalid health rejected", events.size() == 2 and events[1].state == "invalid")
	events.clear()
	response("302 Found", '{}')
	bridge.refresh()
	await wait_finished()
	check("redirect rejected", events.size() == 2 and events[1].state != "ready")
	events.clear()
	response("200 OK", "x".repeat(65537))
	bridge.refresh()
	await wait_finished()
	check("oversized rejected", events.size() == 2 and events[1].state == "invalid")
	events.clear()
	bridge.refresh()
	check("disable while busy succeeds", bridge.configure(false, port))
	await create_timer(0.2).timeout
	check("stop cancels and ignores stale completion", events.size() == 2 and events[1].state == "disconnected" and not bridge.refresh())
	events.clear()
	bridge.configure(true, port)
	hold_response = true
	response("200 OK", "{}")
	bridge.refresh()
	await wait_finished()
	check("real stalled request times out", events.size() == 2 and events[1].state == "timeout" and request.contains("GET /status"))
	hold_response = false
	if peer != null:
		peer.disconnect_from_host()
		peer = null
	server.stop()
	events.clear()
	bridge.configure(true, port)
	bridge.refresh()
	await wait_finished()
	check("offline bounded", events.size() == 2 and events[1].state in ["unavailable", "timeout"])
	bridge.queue_free()
	quit(1 if failures else 0)




