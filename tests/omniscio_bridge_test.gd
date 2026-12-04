extends SceneTree
const Bridge = preload("res://omniscio_bridge.gd")
var failures := 0
var bridge
var server := TCPServer.new()
var peer: StreamPeerTCP
var request := ""
var answer := ""
var events := []
func check(label: String, value: bool) -> void:
	print(("PASS " if value else "FAIL ") + label)
	if not value: failures += 1
func _initialize() -> void:
	call_deferred("run")
func _process(_delta: float) -> bool:
	if server.is_connection_available(): peer = server.take_connection()
	if peer != null:
		peer.poll()
		var available := peer.get_available_bytes()
		if available > 0:
			request += peer.get_utf8_string(available)
			if request.contains("\r\n\r\n"):
				peer.put_data(answer.to_utf8_buffer())
				peer.disconnect_from_host()
				peer = null
	return false
func response(code: String, body: String) -> void:
	request = ""
	answer = "HTTP/1.1 " + code + "\r\nContent-Type: application/json\r\nContent-Length: " + str(body.to_utf8_buffer().size()) + "\r\nConnection: close\r\n\r\n" + body
func wait_event() -> void:
	for i in 700:
		if not events.is_empty(): return
		await create_timer(0.01).timeout
func run() -> void:
	bridge = Bridge.new()
	root.add_child(bridge)
	bridge.completed.connect(func(op, state, data): events.append([op, state, data]))
	check("reject invalid configuration", not bridge.configure(0) and not bridge.configure(1234, "bad\nheader"))
	check("unconfigured requests refused", not bridge.ping())
	check("fixture listening", server.listen(0, "127.0.0.1") == OK)
	var port := server.get_local_port()
	check("configure", bridge.configure(port, "fixture-token"))
	response("200 OK", '{"ok":true,"app":"Omniscio"}')
	check("ping starts", bridge.ping())
	check("concurrent request refused", not bridge.status())
	await wait_event()
	check("ping parsed", events.size() == 1 and events[0][0] == "ping" and events[0][1] == "ok" and events[0][2].get("app") == "Omniscio")
	check("ping sends no credential", not request.to_lower().contains("authorization:"))
	events.clear()
	response("401 Unauthorized", '{}')
	check("capability query starts", bridge.search_capabilities("town tasks"))
	await wait_event()
	check("401 reported", events.size() == 1 and events[0][1] == "unauthorized")
	check("query encoded and token supplied", request.contains("q=town%20tasks") and request.contains("Bearer fixture-token"))
	events.clear()
	response("200 OK", 'not json')
	check("status starts", bridge.status())
	await wait_event()
	check("invalid JSON rejected", events.size() == 1 and events[0][1] == "invalid_response")
	check("status sends no credential", not request.to_lower().contains("authorization:"))
	events.clear()
	response("302 Found", "{}")
	check("redirect request starts", bridge.ping())
	await wait_event()
	check("redirect rejected", events.size() == 1 and events[0][1] != "ok")
	events.clear()
	response("200 OK", "x".repeat(262145))
	check("large request starts", bridge.ping())
	await wait_event()
	check("oversized response rejected", events.size() == 1 and events[0][1] == "too_large")
	events.clear()
	check("start cancellable request", bridge.ping())
	bridge.disconnect_bridge()
	check("cancellation and cleared config", events.size() == 1 and events[0][1] == "cancelled" and not bridge.ping())
	server.stop()
	events.clear()
	bridge.configure(port)
	check("offline request starts", bridge.ping())
	await wait_event()
	check("offline or timeout reported", events.size() == 1 and events[0][1] in ["offline", "timeout"])
	bridge.queue_free()
	quit(1 if failures else 0)



