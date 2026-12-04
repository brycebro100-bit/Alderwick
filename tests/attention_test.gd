extends SceneTree
## Out-of-window alerts: throttle, mute, toggle and window title. Needs an isolated APPDATA.
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func check(label,passed):
	print(("PASS " if passed else "FAIL ")+label)
	if not passed: failures += 1

func stream(id,asking,status="running"):
	return {"rec":{"runId":id,"consent":{} if asking else null,"status":status}}

func run():
	var town = load("res://Town.tscn").instantiate()
	root.add_child(town)
	while not town.w.scene_ready: await process_frame
	var a = town.get_children().filter(func(n): return n.get_script()!=null and n.get_script().resource_path=="res://attention.gd")[0]
	var s = town.menu.s
	var name = a.base()
	s.alerts = 1
	s.quiet_until = 0
	a.focused = true
	a.poll([stream("r1",true)],1000.0)
	check("No alert while focused",a.raised==0)
	check("Title counts waiting approvals even when focused",a.title=="(1) "+name)
	a.focused = false
	a.poll([stream("r1",true),stream("r2",true)],1100.0)
	check("Alert when unfocused and the waiting count rises",a.raised==1 and a.title=="(2) "+name)
	var r3 = stream("r3",true)
	a.poll([stream("r1",true),stream("r2",true),r3],1110.0)
	check("Second alert within 20 s is throttled",a.raised==1 and a.title=="(3) "+name)
	r3.rec.status = "done"
	a.poll([stream("r1",true),stream("r2",true)],1121.0)
	check("A task ending after the gap alerts (finished or failed)",a.raised==2)
	a.poll([],1150.0)
	check("Title restored when nothing waits",a.title==name and a.raised==2)
	s.quiet_until = 1000000
	a.poll([stream("q",false)],1200.0)
	a.poll([stream("q",true)],1300.0)
	check("Quiet hour mutes alerts but not the title",a.raised==2 and a.title=="(1) "+name)
	s.quiet_until = 0
	s.alerts = 0
	a.poll([],1400.0)
	a.poll([stream("t",true)],1500.0)
	check("Toggle off mutes alerts",a.raised==2)
	town.menu.change("quiet",1)
	check("Quiet action saves a time about an hour ahead",absf(s.quiet_until-Time.get_unix_time_from_system()-3600)<5)
	town.menu.change("quiet",-1)
	check("Quiet action clears",s.quiet_until==0)
	quit(1 if failures>0 else 0)
