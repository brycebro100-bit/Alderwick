extends SceneTree
## Townsfolk (not AI residents) carry every game activity: the lab trades, the three Recreation venues and the
## Works workstations. Fixture-only: no model or network request is started.
var stage = SubViewport.new()
var t
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func check(label,ok):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1

func build(empty):
	root.set_meta("empty_town",empty)
	t = load("res://Town.tscn").instantiate()
	stage.add_child(t)
	while not t.w.scene_ready: await process_frame
	for i in 8: await process_frame
	t.w.speed = 0.0  # the test advances the world itself

func words(line):
	return line.replace("."," ").replace(","," ").split(" ",false)

func names_in(line,names):
	var found = []
	for n in names:
		if line.contains(n): found.append(n)
	return found

func run():
	stage.size = Vector2i(1280,720)
	root.add_child(stage)
	await scenario("12 AI residents",false,12)
	stage.remove_child(t)
	t.free()
	for i in 4: await process_frame
	await scenario("empty town",true,0)
	print("townsfolk test failures: ",failures)
	quit(1 if failures>0 else 0)

func scenario(label,empty,ai_count):
	await build(empty)
	var w = t.w
	var crew = w.townsfolk.folk
	var crew_names = crew.map(func(f): return f.name)
	check(label+": town has the expected AI residents",w.agents.size()==ai_count)
	check(label+": a crew of townsfolk is built",crew.size()>=8)
	check(label+": townsfolk are not AI residents",crew.all(func(f): return not w.agents.has(f) and not (f.name in w.NAMES) and f.id>=w.townsfolk.ID0))
	check(label+": townsfolk walk with the shared walker",crew.all(func(f): return w.walker.walkers.has(f)))
	check(label+": saved resident count ignores townsfolk",w.agents.size()==ai_count and w.hall.info.desks.size()>=w.agents.size())
	var stations = []
	for c in w.factory.blocks:
		if w.factory.blocks[c].type=="station": stations.append(c)
	check(label+": the Works has stations",stations.size()>0)
	check(label+": every station is staffed by townsfolk on opening",stations.all(func(c): var b = w.factory.blocks[c]; return b.worker>=0 and crew[b.worker].works==c and crew[b.worker].works_ready))
	check(label+": two venues are busy on opening",w.recreation.sessions.size()>=2)
	var venues = {}
	var lines = {}
	var ai_trouble = 0
	var foreign = 0
	var trades = 0
	for i in 2400:  # four minutes
		w.tick(0.1)
		for k in w.recreation.sessions:
			venues[k] = true
			if not w.recreation.sessions[k].who.all(func(f): return crew.has(f)): foreign += 1
		for a in w.agents:
			if a.leisure!="" or a.works!=null or a.has("break_ready"): ai_trouble += 1
		for e in w.events: lines[str(e[0])+e[1]] = e[1]
	check(label+": all three venues were used",venues.size()==3)
	check(label+": venues were used only by townsfolk",foreign==0)
	check(label+": AI residents never got leisure, works or a break",ai_trouble==0)
	check(label+": every station stayed staffed",stations.all(func(c): return w.factory.blocks[c].worker>=0 and crew[w.factory.blocks[c].worker].works_ready))
	check(label+": the Works shipped tasks",w.factory.delivered>0)
	var activity = 0
	var wrong = []
	for line in lines.values():
		var who = names_in(line,crew_names)
		var ai = names_in(line,w.NAMES).filter(func(n): return n in words(line))
		var venue_line = line.contains("silverfin") or line.contains("scored.") or line.contains("passed the turn") or line.contains("station at the Works")
		if line.begins_with("Townsfolk") or venue_line:
			activity += 1
			if who.is_empty() or not ai.is_empty(): wrong.append(line)
	check(label+": activity lines name townsfolk and never an AI resident "+str(wrong),wrong.is_empty())
	check(label+": the field log shows townsfolk activity",activity>=10)
	check(label+": the log stays readable ("+str(activity/4)+" townsfolk lines a minute)",activity/4<=30)
	check(label+": fishing, archery or hex lines appear",lines.values().any(func(l): return l.contains("silverfin") or l.contains("scored.") or l.contains("passed the turn")))
	# A station that is removed frees its hand; a new one gets a hand who walks over.
	if stations.is_empty(): return
	var cell = stations[0]
	var hand = crew[w.factory.blocks[cell].worker]
	w.factory.hover = cell
	check(label+": removing a station releases its hand",w.factory.remove() and hand.works==null and hand.walk)
	w.factory.hover = cell
	w.factory.tool = 4
	w.factory.rot = 1
	check(label+": a new station can be built",w.factory.place(Vector3(0,0,-9)))
	var staffed = false
	for i in 2400:
		w.tick(0.1)
		var b = w.factory.blocks[cell]
		if b.worker>=0 and crew[b.worker].works_ready:
			staffed = true
			break
	check(label+": the new station gets a townsperson who walks to it",staffed)
