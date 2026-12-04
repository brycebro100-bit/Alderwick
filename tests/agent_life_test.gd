extends SceneTree
## Isolated check of how AI residents live in town: real task state decides desk or roaming,
## walking is smooth, and nothing is invented. No model or network request is started.
const Arcology = preload("res://arcology.gd")
const Walker = preload("res://walker.gd")
const DT = 1.0/30.0
var stage = SubViewport.new()
var t
var w
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func check(label,ok):
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1

func fixture(id,status,consent=null):
	return {"resident":id,"agent":w.NAMES[id],"prompt":"Write the weekly report","text":"","lines":[],"status":status,"usd":0.0,"tools":0,"started":w.seconds,"consent":consent,"runId":"fixture-%d" % id}

func in_building(p) -> bool:
	for i in 6:
		var s = w.sites[i]
		if absf(p.x-s.x)<Arcology.WIDTHS[i]/2+0.15 and absf(p.z-s.z)<Arcology.DEPTH/2+0.15: return true
	for o in w.street_obstacles:
		if is_equal_approx(o[1].x,1.3): continue   # benches: residents sit on them
		if absf(p.x-o[0].x)<o[1].x/2 and absf(p.z-o[0].z)<o[1].z/2: return true
	return false

func run():
	stage.size = Vector2i(1280,720)
	root.add_child(stage)
	t = load("res://Town.tscn").instantiate()
	stage.add_child(t)
	while not t.w.scene_ready: await process_frame
	for i in 4: await process_frame
	w = t.w
	w.speed = 0.0   # the test advances time itself
	# The old leisure games (being moved to townsfolk) must not steer the AI residents in this check.
	if w.get("recreation")!=null:
		w.recreation.w = null
		for a in w.agents:
			a.leisure = ""
			if w.recreation.rigs.has(a.id): w.recreation.rigs[a.id].visible = false
	w.life.claimed.clear()
	for a in w.agents:
		a.path.clear()
		a.walk = false
		a.at_desk = false
		a.heading = ""
		w.life.start(a)
	var sn = t.starnet
	check("Twelve residents in the fixture town",w.agents.size()==12)
	check("Real tasks only: none are running at the start",sn.runs.is_empty())
	var worked = w.events.filter(func(e): return e[1].contains("signed in") or e[1].contains("uploaded") or e[1].contains("prototype"))
	check("The opening log has no invented work",worked.is_empty())

	# A running task and a task waiting for the player, the rest free.
	sn.runs[0] = fixture(0,"running")
	sn.runs[1] = fixture(1,"running",{"promptId":"fixture","tool":"write_file","label":"write the report"})
	var worst_turn = 0.0
	var stuck = {}
	var longest = 0.0
	var visited = {}
	var inside = 0
	var last_yaw = {}
	var last_pos = {}
	var seated_at = -1.0
	var chats = 0
	var chat_gap = 0.0
	for step in int(240.0/DT):
		w.tick(DT)
		for a in w.agents:
			if step%3==0 and in_building(a.node.position): inside += 1
			var yaw = a.node.rotation.y
			if last_yaw.has(a.id): worst_turn = maxf(worst_turn,absf(wrapf(yaw-last_yaw[a.id],-PI,PI)))
			last_yaw[a.id] = yaw
			if a.walk and last_pos.has(a.id) and a.node.position.distance_to(last_pos[a.id])<0.002: stuck[a.id] = stuck.get(a.id,0.0)+DT
			else: stuck[a.id] = 0.0
			longest = maxf(longest,stuck[a.id])
			last_pos[a.id] = a.node.position
			if a.life.chat!=null:
				chats += 1
				chat_gap = maxf(chat_gap,a.node.position.distance_to(w.agents[a.life.chat].node.position))
			if a.id>=2 and a.life.spot>=0: visited[a.id] = visited.get(a.id,{}).merged({a.life.spot:true})
		if seated_at<0.0 and w.agents[0].at_desk: seated_at = w.seconds
	var a0 = w.agents[0]
	var seat = w.hall.seat(w.hall.info.desks[0])
	check("A resident with a running task reaches their desk and sits",seated_at>0.0 and a0.at_desk and a0.node.position.distance_to(seat)<0.06)
	check("They face the desk and stay seated",absf(wrapf(a0.node.rotation.y-PI,-PI,PI))<0.05 and not a0.walk)
	check("Working is described plainly",w.life.describe(a0)=="Working at desk 1" and w.hall.status_line(a0)=="Working at desk 1")
	var a1 = w.agents[1]
	check("A resident who needs the player is at their desk with a marker",a1.at_desk and a1.has("marker") and a1.marker.visible and w.life.describe(a1)=="Needs you at desk 2")
	check("The marker is gone for a resident who is not waiting",not a0.has("marker") or not a0.marker.visible)
	check("The Hall screen shows the real state",load("res://screen.gd").state(a0)[0]=="WORKING" and load("res://screen.gd").state(a1)[0]=="NEEDS YOU")
	check("Needs-you count agrees with the tasks",w.life.counts()=={"work":1,"needs":1,"free":10})
	var spots_each = visited.values().map(func(v): return v.size())
	spots_each.sort()
	check("Free residents roam to several different places",spots_each.size()==10 and spots_each[0]>=3)
	var kinds = {}
	for id in visited: for k in visited[id]: kinds[w.life.spots[k].kind] = true
	check("Roaming covers streets, benches, lab doors and more",kinds.size()>=4)
	check("No walker stands frozen for long while walking",longest<3.0)
	check("Free residents sometimes stop and chat, standing close (widest %.2f m)" % chat_gap,chats>0 and chat_gap<1.5)
	check("Nobody walked through a building or a tree",inside==0)
	check("Turning is smooth (at most %.3f rad per frame)" % (Walker.TURN*DT),worst_turn<=Walker.TURN*DT+0.01)
	check("The free residents are doing something plain",w.agents.slice(2).all(func(a): return w.life.describe(a)!="" and not w.life.describe(a).contains("desk")))

	# Nothing invented: no fake work lines, and the done count only grows from real finished tasks.
	var fake = ["uploaded","prototype","signed in","pushed the dispatch","published the town","synced field","shared a concept","closed out","filed the dispatch","issued a town","catalogued","concept sketch","reconciled","arrived at"]
	var invented = w.events.filter(func(e): return fake.any(func(f): return e[1].contains(f)))
	check("No invented work lines in the field log",invented.is_empty())
	check("Done counts do not grow without real tasks",w.agents.all(func(a): return a.done==0))
	var lines = w.events.map(func(e): return e[1])
	check("Real changes are logged",lines.has("%s headed to the Hall to work." % w.NAMES[0]) and lines.has("%s needs you at desk 2." % w.NAMES[1]))
	sn.runs[0].status = "done"
	sn.runs[1].consent = null
	sn.runs[1].status = "failed"
	for step in int(60.0/DT): w.tick(DT)
	check("A finished task counts once",a0.done==1 and w.events.any(func(e): return e[1]==w.NAMES[0]+" finished a task."))
	check("A failed task does not count",a1.done==0)
	check("Both leave their desks when the task is over",not a0.at_desk and not a1.at_desk and (a0.walk or a0.life.mode=="stay"))
	for step in int(30.0/DT): w.tick(DT)
	var b = w.agents[5]
	for step in int(40.0/DT): w.tick(DT)
	sn.runs[5] = fixture(5,"running")
	w.tick(DT)
	check("Their route to the desk starts at once",b.life.mode=="desk_walk" and b.walk and b.heading=="desk")
	var gone = false
	for step in int(120.0/DT):
		w.tick(DT)
		if in_building(b.node.position) and step%3==0: gone = true
	check("They get to the desk without crossing a building",not gone and b.at_desk and b.node.position.distance_to(w.hall.seat(w.hall.info.desks[5]))<0.06)

	check_walker()
	print("Agent life checks finished: ",failures," failure(s)")
	stage.queue_free()
	for i in 3: await process_frame
	quit(1 if failures else 0)

func dummy(id,at,path):
	var n = Node3D.new()
	stage.add_child(n)
	n.position = at
	return {"id":id,"node":n,"path":path,"walk":true}

func check_walker():
	var wk = Walker.new()
	var a = dummy(1,Vector3(-6,0.1,0),[Vector3(6,0.1,0)])
	var b = dummy(2,Vector3(6,0.1,0),[Vector3(-6,0.1,0)])
	wk.register(a)
	wk.register(b)
	var gap = INF
	var frames = 0
	while (a.walk or b.walk) and frames<2000:
		for who in [a,b]:
			if who.walk: wk.step(who,DT,1.25)
		gap = minf(gap,a.node.position.distance_to(b.node.position))
		frames += 1
	check("Two walkers crossing head-on arrive",not a.walk and not b.walk and a.node.position.distance_to(Vector3(6,0.1,0))<0.05)
	check("They keep a gap (closest %.2f m)" % gap,gap>=0.4)
	# A sharp corner: the turn is gradual, the walker eases in and out, and the corner is rounded.
	var c = dummy(3,Vector3(0,0.1,0),[Vector3(4,0.1,0),Vector3(4,0.1,4)])
	var wk2 = Walker.new()
	wk2.register(c)
	var turn = 0.0
	var before = 0.0
	var first = 0.0
	var top = 0.0
	var corner = INF
	frames = 0
	while c.walk and frames<2000:
		var yaw = c.node.rotation.y
		var at = c.node.position
		wk2.step(c,DT,1.25)
		turn = maxf(turn,absf(wrapf(c.node.rotation.y-yaw,-PI,PI)))
		var v = at.distance_to(c.node.position)/DT
		if frames==0: first = v
		top = maxf(top,v)
		corner = minf(corner,Vector2(c.node.position.x,c.node.position.z).distance_to(Vector2(4,0)))
		frames += 1
	check("A corner is turned smoothly",turn<=Walker.TURN*DT+0.001 and not c.walk)
	check("A walker eases in (first step %.2f of %.2f m/s) and the corner is rounded (%.2f m from it)" % [first,top,corner],first<top*0.3 and corner>0.03)
	check("The last point is reached exactly",c.node.position.distance_to(Vector3(4,0.1,4))<0.03)
	# A walker blocked by someone standing on its way still gets through.
	var d = dummy(4,Vector3(0,0.1,0),[Vector3(8,0.1,0)])
	var blocker = dummy(5,Vector3(4,0.1,0),[])
	blocker.walk = false
	var wk3 = Walker.new()
	wk3.register(d)
	wk3.register(blocker)
	frames = 0
	while d.walk and frames<3000:
		wk3.step(d,DT,1.25)
		frames += 1
	check("A walker never freezes behind someone standing in the way",not d.walk and frames<3000)
