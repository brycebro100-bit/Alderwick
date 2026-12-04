extends "res://modules/screens/screen.gd"
## Explicit, session-only opt-in to the external service's public health check.
var bridge = null
var enabled = false
var port = 19519
var status = {"state":"disconnected", "app_version":"", "route_schema":""}
## Session-only status trail; it never writes to town or user data.
var recent_checks = []

func keys(): return [KEY_E,KEY_R]

func ensure_bridge():
	if is_instance_valid(bridge): return true
	if not ResourceLoader.exists("res://omniscio_bridge.gd"): return false
	bridge = load("res://omniscio_bridge.gd").new()
	town.add_child(bridge)
	bridge.status_changed.connect(update_status)
	return true

func update_status(snapshot):
	status = snapshot.duplicate(true)
	recent_checks.push_front({"state":str(status.get("state","unknown")),"at":Time.get_datetime_string_from_system()})
	if recent_checks.size()>5: recent_checks.resize(5)
	town.ui.queue_redraw()

func key(code):
	if code==KEY_E:
		if enabled:
			bridge.stop()
			enabled = false
			status = {"state":"disconnected"}
		elif ensure_bridge():
			enabled = bridge.configure(true,port)
			if enabled: bridge.refresh()
			else: status = {"state":"invalid"}
		else: status = {"state":"unavailable"}
	elif code==KEY_R and enabled:
		bridge.refresh()

func copy():
	var state = str(status.get("state","disconnected"))
	var messages = {"disconnected":"Off. Enable the optional connection to check Omniscio's public service status.",
		"connecting":"Checking Omniscio…", "ready":"Omniscio is ready.",
		"unavailable":"Omniscio is unavailable or offline.", "unauthorized":"Omniscio rejected the request as unauthorized.",
		"forbidden":"Omniscio refused access.", "unsupported":"This Omniscio version is not supported.",
		"timeout":"The Omniscio status check timed out.", "invalid":"The Omniscio status response or configuration is invalid."}
	var body = str(messages.get(state,"The Omniscio status is unknown."))
	if state=="ready":
		var version = str(status.get("app_version",""))
		var schema = str(status.get("route_schema",""))
		if version!="": body += "\nApp version: "+version
		if schema!="": body += "\nRoute schema: "+schema
	if not recent_checks.is_empty():
		body += "\n\nRecent status changes (this session):"
		for check in recent_checks:
			body += "\n%s · %s" % [check.at, str(messages.get(check.state,"Unknown status"))]
	body += "\n\nOnly public service health is checked. No credentials are saved or town data changed."
	return {"title":"Companion","subtitle":"Optional Omniscio connection · separate from your town", "body":body,
		"hint":("E   Turn off     R   Refresh" if enabled else "E   Enable health check")+"     Esc   Close"}
