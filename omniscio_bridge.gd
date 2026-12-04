extends Node
## Optional unauthenticated loopback health check, with a deliberately narrow result.
signal status_changed(snapshot: Dictionary)
const LIMIT = 65536
var _enabled := false
var _port := 19519
var _http: HTTPRequest
var _busy := false

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 2.0
	_http.body_size_limit = LIMIT
	_http.max_redirects = 0
	add_child(_http)
	_http.request_completed.connect(_finished)

func configure(enabled: bool, port: int = 19519) -> bool:
	if port < 1 or port > 65535: return false
	if not enabled:
		stop()
		_port = port
		return true
	if _busy: return false
	_enabled = true
	_port = port
	return true

func refresh() -> bool:
	if not _enabled or _http == null or _busy: return false
	_busy = true
	var error := _http.request("http://127.0.0.1:%d/status" % _port, PackedStringArray(), HTTPClient.METHOD_GET)
	if error != OK:
		_busy = false
		_emit("unavailable")
		return false
	_emit("connecting")
	return true

func stop() -> void:
	_enabled = false
	if _busy and _http != null: _http.cancel_request()
	_busy = false
	_emit("disconnected")

func _emit(state: String, version: String = "", schema: String = "") -> void:
	status_changed.emit({"state": state, "app_version": version, "route_schema": schema})

func _finished(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if not _busy: return
	_busy = false
	if result == HTTPRequest.RESULT_TIMEOUT:
		_emit("timeout")
	elif result == HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
		_emit("invalid")
	elif result != HTTPRequest.RESULT_SUCCESS:
		_emit("unavailable")
	elif code == 401:
		_emit("unauthorized")
	elif code == 403:
		_emit("forbidden")
	elif code == 404:
		_emit("unsupported")
	elif code < 200 or code >= 300:
		_emit("unavailable")
	else:
		var parser := JSON.new()
		if parser.parse(body.get_string_from_utf8()) != OK or not parser.data is Dictionary:
			_emit("invalid")
			return
		var data: Dictionary = parser.data
		if data.get("ok") != true or data.get("app") != "Omniscio" or not data.get("ready") is bool:
			_emit("invalid")
			return
		var version = data.get("appVersion", "")
		var schema = data.get("routeSchemaV", "")
		if not version is String:
			_emit("invalid")
			return
		if data.has("routeSchemaV"):
			if not (schema is int or schema is float) or not is_finite(float(schema)) or float(schema) != floor(float(schema)):
				_emit("invalid")
				return
			schema = int(schema)
		_emit("ready" if data.ready else "unavailable", version.left(100), str(schema).left(100))



