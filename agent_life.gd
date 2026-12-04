extends RefCounted
## What each AI resident does, driven by the real state of their task (w.starnet.runs).
## Working or waiting for the player: at their Hall desk (a raised arm and a marker mean "needs you").
## Otherwise free: roaming the streets, the plaza, the Common, benches, lab doors and flowerbeds.
## Everything walks along one street network (an AStar3D graph), so a route can start anywhere on it
## and never crosses a building. Walking itself is walker.gd.
const SPEED = 1.25
const LANES = [-8.0,0.0,8.25]
const LANE_NAMES = ["the north street","the middle street","the south street"]
const STREETS = [-15.45,-5.25,5.25,15.45]
const BENCHES = [-12.8,-7.6,-2.6,2.6,7.6,12.8]
const COMMON = [-12.0,-6.0,0.0,6.0,12.0]
const COMMON_Z = -9.4
const Y = 0.1
const HALL_FIRST = 100000
const TEMP = 999999
## Per kind of spot: how likely it is, how long a resident stays (seconds) and what they say they are doing.
const KINDS = {"street":[3.0,2.0,5.0,"Looking around"],"plaza":[1.5,4.0,8.0,"Taking in the plaza"],"common":[2.0,4.0,9.0,"Resting on the Common"],
	"bench":[3.0,12.0,24.0,"Sitting on a bench"],"lab":[2.5,4.0,8.0,"Looking over %s"],"flower":[2.0,5.0,9.0,"Admiring the flowerbeds"]}

var w
var astar = AStar3D.new()
var edges = []          # [a, b, position a, position b] for every street segment
var spots = []          # {id, kind, label, yaw, stand}
var claimed = {}        # spot index -> resident id walking to it or staying at it
var seats = {}          # resident id -> graph id of the desk seat
var hall_door = -1
var hall_desks = -1
var built = false

func _init(world):
	w = world

func point(id,p):
	astar.add_point(id,p)

func link(a,b):
	astar.connect_points(a,b)
	edges.append([a,b,astar.get_point_position(a),astar.get_point_position(b)])

func build():
	built = true
	var grid = {}
	var next = 0
	var xs_lab = [w.sites[0].x,w.sites[1].x,w.sites[2].x]
	for z in LANES:
		var xs = STREETS.duplicate()
		if z==-8.0: xs.append_array(COMMON)
		else:
			xs.append_array(xs_lab)
			xs.append_array(BENCHES)
		xs.sort()
		for x in xs:
			grid[Vector2(x,z)] = next
			point(next,Vector3(x,Y,z))
			next += 1
	for z in LANES:
		var row = grid.keys().filter(func(k): return k.y==z)
		row.sort_custom(func(p,q): return p.x<q.x)
		for i in range(1,row.size()): link(grid[row[i-1]],grid[row[i]])
	for x in STREETS:
		for k in 2: link(grid[Vector2(x,LANES[k])],grid[Vector2(x,LANES[k+1])])
	var common = []
	for x in COMMON:
		var id = next
		next += 1
		point(id,Vector3(x,Y,COMMON_Z))
		link(grid[Vector2(x,-8.0)],id)
		if not common.is_empty(): link(common[-1],id)
		common.append(id)
		spots.append({"id":id,"kind":"plaza" if x==0.0 else "common","label":"the plaza" if x==0.0 else "the Common","yaw":0.0,"stand":Vector3(x,Y,COMMON_Z)})
	hall_door = next
	next += 1
	point(hall_door,Vector3(0,Y,-12.6))
	link(common[2],hall_door)
	for k in 3:
		for x in STREETS:
			var side = 0.38 if (k+STREETS.find(x))%2==0 else -0.38
			var p = Vector3(x,Y,LANES[k])
			spots.append({"id":grid[Vector2(x,LANES[k])],"kind":"street","label":LANE_NAMES[k],"yaw":0.0,"stand":p+Vector3(side,0,0.38)})
	for x in BENCHES:
		for j in 2:
			var p = Vector3(x+(j-0.5)*0.9,Y,-0.98)
			point(next,p)
			link(grid[Vector2(x,0.0)],next)
			spots.append({"id":next,"kind":"bench","label":"a bench","yaw":0.0,"stand":p})
			next += 1
		var f = Vector3(x,Y,8.85)
		point(next,f)
		link(grid[Vector2(x,8.25)],next)
		spots.append({"id":next,"kind":"flower","label":"the flowerbeds","yaw":0.0,"stand":f})
		next += 1
	for i in 6:
		var door = w.entrance(i)
		point(next,door)
		link(grid[Vector2(w.sites[i].x,0.0 if i<3 else 8.25)],next)
		spots.append({"id":next,"kind":"lab","label":w.PLACES[i],"yaw":PI,"stand":door})
		next += 1

## The Hall's aisles and seats follow the number of desks, so they are rebuilt when residents join.
func build_hall():
	var n = w.agents.size()
	if n==hall_desks: return
	hall_desks = n
	for id in astar.get_point_ids():
		if id>=HALL_FIRST: astar.remove_point(id)
	edges = edges.filter(func(e): return e[0]<HALL_FIRST and e[1]<HALL_FIRST)
	seats.clear()
	var desks = w.hall.layout(n).desks
	var rows = {}
	for i in desks.size():
		var rz = w.hall.row_aisle(desks[i])
		if not rows.has(rz): rows[rz] = []
		rows[rz].append(i)
	var order = rows.keys()
	order.sort()
	order.reverse()
	var next = HALL_FIRST
	var above = hall_door
	for rz in order:
		var centre = next
		next += 1
		point(centre,Vector3(0,Y,rz))
		link(above,centre)
		above = centre
		for side in [-1,1]:
			var mine = rows[rz].filter(func(i): return desks[i].x*side>0)
			mine.sort_custom(func(p,q): return absf(desks[p].x)<absf(desks[q].x))
			var before = centre
			for i in mine:
				var seat = w.hall.seat(desks[i])
				point(next,Vector3(seat.x,Y,rz))
				link(before,next)
				before = next
				point(next+1,seat)
				link(next,next+1)
				seats[i] = next+1
				next += 2

## A walking route from any position to a graph point: first onto the nearest street segment, then along the streets.
func route(from,goal) -> Array:
	var f = Vector3(from.x,Y,from.z)
	var best = INF
	var pick = null
	var proj = f
	for e in edges:
		var c = Geometry3D.get_closest_point_to_segment(f,e[2],e[3])
		var d = c.distance_squared_to(f)
		if d<best:
			best = d
			pick = e
			proj = c
	var out = []
	astar.add_point(TEMP,proj)
	astar.connect_points(TEMP,pick[0])
	astar.connect_points(TEMP,pick[1])
	var found = astar.get_point_path(TEMP,goal)
	astar.remove_point(TEMP)
	for p in found:
		if out.is_empty() and p.distance_to(f)<0.05: continue
		if not out.is_empty() and p.distance_to(out[-1])<0.03: continue
		out.append(p)
	if out.is_empty(): out.append(astar.get_point_position(goal))
	return out

func life(a):
	if not a.has("life"):
		var rng = RandomNumberGenerator.new()
		rng.seed = 7919*(a.id+1)
		a.life = {"want":null,"mode":"stay","spot":-1,"timer":2.0,"look":0.0,"yaw":0.0,"last":"","chat":null,"meet":null,"rng":rng,"visited":{}}
	return a.life

## Free residents open the day somewhere in town, not at a lab.
func start(a):
	if not built: build()
	var L = life(a)
	var k = (a.id*7+3)%spots.size()
	var spot = spots[k]
	a.node.position = spot.stand
	a.node.rotation.y = spot.yaw
	L.spot = k
	claimed[k] = a.id
	L.timer = L.rng.randf_range(1.0,6.0)
	L.yaw = spot.yaw

## "work", "needs" (waiting for the player) or "idle", straight from the resident's task record.
func want_of(a) -> String:
	var rec = w.starnet.runs.get(a.id) if w.starnet else null
	if rec==null: return "idle"
	if rec.get("consent")!=null: return "needs"
	if str(rec.get("status","")) in ["starting","running"]: return "work"
	return "idle"

func update(a,dt):
	if not built: build()
	var L = life(a)
	var want = want_of(a)
	if want!=L.want: changed(a,L,want)
	if want!="idle":
		if L.mode!="desk" and L.mode!="desk_walk": go_desk(a,L)
	elif L.mode=="desk" or L.mode=="desk_walk": leave_desk(a,L)
	if L.mode=="desk_walk" and a.get("at_desk",false): L.mode = "desk"   # the Hall seated them when it was rebuilt
	if a.has("tool"): a.tool.visible = false
	a.phase += dt*(8.5 if a.walk else 2.2)
	var effort = 0.54+0.28*sin(a.phase)
	if a.walk:
		if w.walker.step(a,dt,SPEED): arrived(a,L)
	elif L.mode=="desk":
		w.walker.face(a,PI,dt)
	else: effort = linger(a,L,dt)
	var sitting = L.mode=="stay" and not a.walk and L.spot>=0 and spots[L.spot].kind=="bench"
	a.body.position.y = move_toward(a.body.position.y,0.27 if sitting else 0.0,dt*1.2)
	a.person.pose(a.walk,effort,dt*1.12)
	marker(a,L,want=="needs")

func changed(a,L,want):
	var before = L.want
	L.want = want
	if before==null: return
	var name = w.NAMES[a.id]
	if want=="needs": w.log_event("%s needs you at desk %d." % [name,a.id+1])
	elif want=="work" and before=="idle": w.log_event("%s headed to the Hall to work." % name)
	elif want=="idle":
		var rec = w.starnet.runs.get(a.id) if w.starnet else null
		if rec!=null and str(rec.get("status","")) in ["done","completed"]:
			a.done = a.get("done",0)+1
			w.log_event("%s finished a task." % name)

# ---- desk ----

func go_desk(a,L):
	release(a,L)
	build_hall()
	L.mode = "desk_walk"
	a.heading = "desk"
	a.at_desk = false
	a.path = route(a.node.position,seats[a.id])
	a.walk = true

func leave_desk(a,L):
	a.at_desk = false
	a.heading = ""
	L.mode = "stay"
	L.spot = -1
	roam(a,L)

# ---- roaming ----

## Gives up the spot and any conversation the resident was holding.
func release(a,L):
	if L.spot>=0 and claimed.get(L.spot)==a.id: claimed.erase(L.spot)
	if L.chat!=null:
		var other = life(w.agents[L.chat])
		if other.chat==a.id: other.chat = null
	L.chat = null
	L.meet = null

func roam(a,L):
	release(a,L)
	var partner = chat_partner(a,L)
	if partner!=null:
		var pl = life(partner)
		L.mode = "walk"
		L.meet = partner.id
		L.spot = -1
		a.path = route(a.node.position,nearest_point(partner.node.position))
		var from = a.path[-2] if a.path.size()>1 else a.node.position
		var away = flat(from-partner.node.position).normalized()
		if away==Vector3.ZERO: away = Vector3(0,0,1)
		a.path[-1] = Vector3(partner.node.position.x,Y,partner.node.position.z)+away*0.9
		var far = 0.0   # the partner is asked to wait until the walker is there
		for i in a.path.size(): far += a.path[i].distance_to(a.path[i-1] if i>0 else a.node.position)
		pl.timer = maxf(pl.timer,far/SPEED+6.0)
		a.walk = true
		return
	var k = pick_spot(a,L)
	var spot = spots[k]
	L.spot = k
	claimed[k] = a.id
	L.last = spot.kind
	L.visited[k] = true
	L.mode = "walk"
	a.path = route(a.node.position,spot.id)
	if spot.stand.distance_to(a.path[-1])>0.05: a.path.append(spot.stand)
	a.walk = true

func flat(v) -> Vector3:
	return Vector3(v.x,0,v.z)

func nearest_point(p) -> int:
	return astar.get_closest_point(Vector3(p.x,Y,p.z))

func pick_spot(a,L) -> int:
	var open = []
	var weight = []
	var total = 0.0
	for k in spots.size():
		if claimed.has(k) and claimed[k]!=a.id and claimed.size()<spots.size(): continue
		var wt = KINDS[spots[k].kind][0]*(0.25 if spots[k].kind==L.last else 1.0)*(0.05 if k==L.spot else 1.0)
		open.append(k)
		weight.append(wt)
		total += wt
	var roll = L.rng.randf()*total
	for i in open.size():
		roll -= weight[i]
		if roll<=0.0: return open[i]
	return open[-1]

## Now and then a free resident walks over to another who is standing about, to talk.
func chat_partner(a,L):
	if L.rng.randf()>0.28: return null
	var found = []
	for b in w.agents:
		var M = life(b)
		if b.id!=a.id and M.want=="idle" and M.mode=="stay" and not b.walk and M.chat==null and M.spot>=0 and spots[M.spot].kind!="bench": found.append(b)
	return found[L.rng.randi()%found.size()] if not found.is_empty() else null

func arrived(a,L):
	if L.mode=="desk_walk":
		L.mode = "desk"
		a.at_desk = true
		a.heading = ""
		return
	L.mode = "stay"
	if L.meet!=null:
		var partner = w.agents[L.meet]
		var P = life(partner)
		L.meet = null
		if P.mode=="stay" and not partner.walk and P.chat==null and P.want=="idle" and partner.node.position.distance_to(a.node.position)<1.4:
			var time = L.rng.randf_range(5.0,9.0)
			L.chat = partner.id
			P.chat = a.id
			L.timer = time
			P.timer = maxf(P.timer,time)
		else: L.timer = 1.5
		return
	if L.spot<0:
		L.timer = 1.5
		return
	var kind = KINDS[spots[L.spot].kind]
	L.timer = L.rng.randf_range(kind[1],kind[2])
	L.look = 0.0
	L.yaw = spots[L.spot].yaw

## Standing about: sit, look around, or talk. Returns how much the arms move.
func linger(a,L,dt) -> float:
	L.timer -= dt
	var effort = 0.1+0.05*sin(a.phase*0.5)
	if L.chat!=null:
		var other = w.agents[L.chat]
		var d = flat(other.node.position-a.node.position)
		if d.length()>0.01: w.walker.face(a,atan2(d.x,d.z),dt,4.0)
		effort = 0.5+0.3*sin(a.phase*1.3+a.id)
		if L.timer<=0.0 or life(other).chat!=a.id: end_chat(a,L)
		return effort
	var spot = spots[L.spot] if L.spot>=0 else null
	if spot!=null and spot.kind!="bench":
		L.look -= dt
		if L.look<=0.0:
			L.look = L.rng.randf_range(1.2,2.6)
			L.yaw = spot.yaw+L.rng.randf_range(-1.5,1.5)*(0.3 if spot.kind in ["lab","flower"] else 1.0)
	if spot!=null: w.walker.face(a,L.yaw,dt,1.8)
	if L.timer<=0.0: roam(a,L)
	return effort

func end_chat(a,L):
	var other = life(w.agents[L.chat])
	if other.chat==a.id: other.chat = null
	L.chat = null
	if L.timer<=0.0: roam(a,L)

## A small amber "!" over the head while the resident is waiting for the player.
func marker(a,L,on):
	if not a.has("marker"):
		if not on: return
		var m = Label3D.new()
		m.text = "!"
		m.font_size = 96
		m.pixel_size = 0.0055
		m.modulate = Color("ffc65e")
		m.outline_size = 14
		m.outline_modulate = Color(0.2,0.12,0,0.9)
		m.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		m.no_depth_test = true
		m.position = Vector3(0,2.25,0)
		a.node.add_child(m)
		a.marker = m
	a.marker.visible = on
	if on:
		a.marker.position.y = 2.25+0.06*sin(a.phase*1.5)
		a.person.shoulders[1].rotation = Vector3(-2.7+0.22*sin(a.phase*2.2),0,-0.2)
		a.person.elbows[1].rotation.x = -0.12

# ---- what to tell the player ----

func describe(a) -> String:
	var L = a.get("life",{})
	var seat = "desk %d" % (a.id+1)
	var want = state(a)
	var seated = a.get("at_desk",false)
	if want=="needs": return "Needs you at "+seat if seated else "Heading to "+seat+" - needs you"
	if want=="work": return "Working at "+seat if seated else "Heading to "+seat+" to work"
	if L.get("chat")!=null: return "Chatting with "+w.NAMES[L.chat]
	if L.get("meet")!=null: return "Walking over to "+w.NAMES[L.meet]
	var k = L.get("spot",-1)
	if k==null or k<0 or k>=spots.size(): return "Strolling around town"
	var spot = spots[k]
	if a.walk: return "Strolling to "+spot.label
	return KINDS[spot.kind][3] % spot.label if spot.kind=="lab" else KINDS[spot.kind][3]

## One or two words for lists.
func word(a) -> String:
	var want = state(a)
	if want=="needs": return "Needs you"
	if want=="work": return "Working" if a.get("at_desk",false) else "To desk"
	if a.get("life",{}).get("chat")!=null: return "Chatting"
	return "Walking" if a.walk else "Free"

func counts() -> Dictionary:
	var c = {"work":0,"needs":0,"free":0}
	for a in w.agents:
		var want = state(a)
		c["free" if want=="idle" else want] += 1
	return c

## "work", "needs" or "idle" as of the last update (idle before the first one).
func state(a) -> String:
	var s = a.get("life",{}).get("want")
	return s if s!=null else "idle"
