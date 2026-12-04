extends Node
## Pulls the player back when the window is in the background: a taskbar flash and a soft chime when a task asks for
## approval, finishes or fails, and a "(2)" in the window title while approvals wait. Polls once a second.
const GAP = 20.0   # seconds between alerts
var town
var focused = null   # tests set true/false; null asks the window
var raised = 0       # alerts raised so far
var title = ""       # the window title last set
var pending = 0
var tracked = {}     # runId -> rec of the tasks running at the last poll
var last_alert = -GAP
var clock = 0.0

func _process(dt):
	clock += dt
	if clock>=1.0:
		clock = 0.0
		poll(town.starnet.streams)

func is_focused():
	if focused!=null: return focused
	return DisplayServer.get_name()=="headless" or DisplayServer.window_is_focused()

## `streams` are the running tasks (resident_tasks.gd streams); `now` is a unix time.
func poll(streams,now=Time.get_unix_time_from_system()):
	var waiting = streams.filter(func(s): return s.rec.get("consent")!=null).size()
	var event = waiting>pending
	pending = waiting
	var live = {}
	for s in streams:
		if s.rec.has("runId"): live[s.rec.runId] = s.rec
	for id in tracked:
		if not live.has(id) and tracked[id].get("status","") in ["done","failed"] and not tracked[id].has("helper_id"): event = true
	tracked = live
	set_title("(%d) %s" % [pending,base()] if pending>0 else base())
	var menu = town.menu
	if event and not is_focused() and menu.s.alerts==1 and now>=menu.s.quiet_until and now-last_alert>=GAP:
		last_alert = now
		raised += 1
		if DisplayServer.get_name()!="headless": DisplayServer.window_request_attention()
		if town.audio: town.audio.ui("chime")

func base(): return str(ProjectSettings.get_setting("application/config/name"))

func set_title(t):
	if t==title: return
	title = t
	if DisplayServer.get_name()!="headless": DisplayServer.window_set_title(t)
