extends Node
## Optional, local-only, read-only Omniscio companion. One request at a time.
signal completed(operation: String, state: String, data: Dictionary)

const LIMIT = 262144
var _port := 0
var _token := ""
var _http: HTTPRequest
var _operation := ""

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 5.0
	_http.body_size_limit = LIMIT
	_http.max_redirects = 0
	add_child(_http)
	_http.request_completed.connect(_finished)

func configure(port: int, token: String = "") -> bool:
	if _operation != "" or port < 1 or port > 65535 or token.length() > 4096 or RegEx.create_from_string("[^\\x21-\\x7e]").search(token) != null:
		return false
	_port = port
	_token = token
	return true

func ping() -> bool:
	return _start("ping", "/ping", false)

func status() -> bool:
	return _start("status", "/status", false)

func search_capabilities(query: String) -> bool:
	if query.strip_edges().is_empty() or query.length() > 100:
		return false
	return _start("capabilities", "/capabilities/search?q=" + query.uri_encode(), true)

func _start(operation: String, path: String, auth: bool) -> bool:
	if _port == 0 or _http == null or _operation != "":
		return false
	var headers := PackedStringArray()
	if auth and _token != "":
		headers.append("Authorization: Bearer " + _token)
	_operation = operation
	var error := _http.request("http://127.0.0.1:%d%s" % [_port, path], headers, HTTPClient.METHOD_GET)
	if error != OK:
		_operation = ""
		return false
	return true

func disconnect_bridge() -> void:
	var previous := _operation
	_operation = ""
	if _http != null and previous != "":
		_http.cancel_request()
	_port = 0
	_token = ""
	if previous != "":
		completed.emit(previous, "cancelled", {})

func _finished(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	var operation := _operation
	_operation = ""
	if operation == "": return
	var state := "ok"
	var data := {}
	if result == HTTPRequest.RESULT_TIMEOUT:
		state = "timeout"
	elif result == HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
		state = "too_large"
	elif result != HTTPRequest.RESULT_SUCCESS:
		state = "offline"
	elif code == 401:
		state = "unauthorized"
	elif code == 403:
		state = "forbidden"
	elif code == 404:
		state = "unavailable"
	elif code < 200 or code >= 300:
		state = "http_error"
	else:
		var parser := JSON.new()
		if parser.parse(body.get_string_from_utf8()) == OK and parser.data is Dictionary:
			data = parser.data
		else:
			state = "invalid_response"
	completed.emit(operation, state, data)

