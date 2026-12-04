extends RefCounted
## Ordinary townsfolk: not AI residents. They carry the town's game activities (the six lab trades,
## the three Recreation venues and the Alderwick Works stations), so the AI residents are free to show real work.
## Townsfolk are walkers (registered with w.walker, moved only by w.walker.step) but never join w.agents or w.NAMES,
## get no Hall desk and are not counted in the saved resident count.
const NAMES = ["Wren Tanner","Hob Miller","Dilys Cooper","Perrin Fisher","Marl Thatcher","Edda Wheeler","Tobias Reed","Sunny Baker","Cass Carter","Lowen Smith"]
const TINTS = ["8a7b64","6f7f69","8c6f5a","6d7b8a","8a8460","7a6b6b"]
const HATS = ["d9b860","b5533c","e0cf9a","5f7f8f","c98a4b"]
const APRONS = ["8b5a44","4f6f8a","a0803f"]
const OUTCOMES = ["filed the dispatch roster","finished a prototype","issued a town bulletin","catalogued a field report","finished a concept sketch","reconciled the order book"]
const ID0 = 100  # townsfolk ids start here, so they never collide with an AI resident's id
const MIN_IN_TOWN = 4  # hands kept for the labs and Recreation however many stations the Works has
const ROAD = [Vector3(5.25,0.1,10.5),Vector3(5.15,0.1,15.0),Vector3(5.15,0.1,52.0),Vector3(5.0,0.1,56.0),Vector3(5.0,0.1,59.0)]  # town street -> Works door
var w
var folk = []
var staff_clock = 0.0

func setup(world):
	w = world
	for i in NAMES.size(): folk.append(spawn(i))

func spawn(i):
	var n = Node3D.new()
	w.add_child(n)
	var body = Node3D.new()
	n.add_child(body)
	var person = preload("res://robot.gd").new().dress(body,1.5+0.04*(i%3),TINTS[i%TINTS.size()],3.0+i*0.17)
	# Work clothes make townsfolk easy to tell from AI residents: a hat and an apron over a muted shell.
	var hat = HATS[i%HATS.size()]
	w.limb(person.head,Vector3(0,0.115,0),Vector3(0.46,0.035,0.46),hat,"cyl")
	w.limb(person.head,Vector3(0,0.17,0),Vector3(0.27,0.11,0.27),hat,"cyl")
	w.limb(person.chest,Vector3(0,-0.1,0),Vector3(0.3,0.38,0.03),APRONS[i%APRONS.size()])
	var f = {"id":ID0+i,"slot":i,"name":NAMES[i],"node":n,"body":body,"person":person,"place":i%6,"dest":i%6,"path":[],"walk":false,"wait":3.0+i*1.7,"wait_total":3.0+i*1.7,"phase":i*1.32,"trips":i%2,"done":0,"works":null,"works_ready":false,"leisure":"","activity":-1,"seat":0,"partner":null,"break_ready":false,"break_wait":0.0}
	n.position = stand(f,f.place)
	w.walker.register(f)
	return f

## Where a townsperson waits outside lab i: just in front of its door, clear of the AI residents' spots.
func stand(f,i):
	return w.entrance(i)+Vector3((f.slot%2)*1.6-0.8,0,0.55)

func aisle(f):
	return -1.16 if f.slot%2==0 else 1.16

## Lab door -> lane in front of the lab.
func lab_exit(f,i):
	var p = w.entrance(i)
	return [p+Vector3(aisle(f),0,0),Vector3(p.x+aisle(f),0.1,w.lane(i))]

## Lane in front of lab i -> the north-south street at x = 5.25 that leads to the Works road.
func to_street(f,i):
	var points = lab_exit(f,i)
	points.append(Vector3(5.25,0.1,w.lane(i)))
	if w.lane(i)==0: points.append(Vector3(5.25,0.1,8.25))
	return points

func route(f,i):
	var start = f.place
	var p = w.entrance(start)
	var end = w.entrance(i)
	var points = lab_exit(f,start)
	if w.lane(start)!=w.lane(i):
		var crossing = -5.25 if (p.x+end.x)<0 else 5.25
		points.append(Vector3(crossing,0.1,w.lane(start)))
		points.append(Vector3(crossing,0.1,w.lane(i)))
	points.append(Vector3(end.x+aisle(f),0.1,w.lane(i)))
	points.append(end+Vector3(aisle(f),0,0))
	points.append(stand(f,i))
	f.path = points
	f.dest = i
	f.walk = true

func route_to_works(f,spot):
	f.path = to_street(f,f.place)+ROAD+[spot]
	f.walk = true

func route_from_works(f,i):
	var end = w.entrance(i)
	var back = ROAD.duplicate()
	back.reverse()
	var street = [Vector3(5.25,0.1,8.25)]
	if w.lane(i)==0: street.append(Vector3(5.25,0.1,0))
	f.path = back+street+[Vector3(end.x+aisle(f),0.1,w.lane(i)),end+Vector3(aisle(f),0,0),stand(f,i)]
	f.dest = i
	f.walk = true

# ---------- the Works ----------
## Hands free to take a workstation. Enough stay in town for the labs and Recreation.
func available():
	var staffed = folk.filter(func(f): return f.works!=null).size()
	var free = folk.filter(func(f): return f.works==null and f.leisure=="" and not f.break_ready and not f.walk)
	return free.slice(0,maxi(0,folk.size()-MIN_IN_TOWN-staffed))

## instant: the person is simply at the station already (the town opening in mid-shift).
func send_to_works(f,c,instant):
	f.works = c
	f.works_ready = instant
	f.path.clear()
	f.walk = false
	var spot = w.factory.worker_spot(c,w.factory.blocks[c].rot)
	if instant: f.node.position = spot+Vector3(0,0.06,0)
	else: route_to_works(f,spot)

func release(f):
	f.works = null
	f.works_ready = false
	f.wait = 5.0
	f.wait_total = 5.0
	route_from_works(f,f.place)

# ---------- daily round ----------
func speed(f):
	return 1.1+(f.slot%3)*0.1

## Picks the next lab to visit; never the one the person is at.
func next_job(f):
	route(f,(f.place+1+(f.trips+f.slot)%5)%6)

func finish_trade(f):
	w.log_event("Townsfolk "+f.name+" "+OUTCOMES[f.place]+".")
	f.done += 1
	f.trips += 1
	if f.trips%2==0: f.break_ready = true  # the Recreation venues pair up whoever is ready
	else: next_job(f)

func arrived(f):
	if f.works!=null: f.works_ready = true
	elif f.leisure!="": w.recreation.arrive(f)
	else:
		f.place = f.dest
		f.wait = 10.0+(f.slot*3+f.trips)%13
		f.wait_total = f.wait
		f.node.rotation.y = 0

func update(dt):
	if w==null: return
	staff_clock += dt
	if staff_clock>=5.0 and w.factory.w:
		staff_clock = 0.0
		w.factory.assign()
	for f in folk:
		f.phase += dt*(8.5 if f.walk else 2.2)
		if f.works!=null and not f.walk:
			if f.works_ready: w.factory.pose_worker(f,dt)
		elif f.walk:
			if w.walker.step(f,dt,speed(f)): arrived(f)
		elif f.leisure=="" and not f.break_ready:
			f.wait -= dt
			if f.wait<=0: finish_trade(f)
		if f.has("tool"):
			f.tool.visible = not f.walk and f.leisure=="" and f.works==null
			if not f.walk:
				for j in 6: f.tool.get_child(j).visible = j==f.place
		if f.works==null or f.walk: f.person.pose(f.walk,0.54+0.28*sin(f.phase),dt*1.12)
