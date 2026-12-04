extends Node3D

const PLACES = ["Dispatch Hall", "The Foundry", "Signal House", "Field Archive", "Design Atelier", "Market Exchange"]
const ROLES = ["Operations", "Engineering", "Communications", "Research", "Creative", "Commerce"]
const TONES = ["c36f4c","668a91","bb9550","8d9875","b78389","679689"]
const ROOFS = ["ad5744","476b76","a1783f","677d5b","936b73","48766a"]
var NAMES = ["Mara", "Bram", "Pip", "Iris", "Cleo", "Finn", "Nell", "Jules", "Ada", "Otto", "Bea", "Theo"]
const JOBS = ["Sorting dispatches", "Assembling a prototype", "Preparing a bulletin", "Indexing field notes", "Sketching a concept", "Reviewing orders"]
var sites = []
var agents = []
var events = []
var batches = {}
var street_obstacles = []
var meshes = {}
var materials = {}
var surfaces = preload("res://surfaces.gd").new()
var camera = Camera3D.new()
var sun = DirectionalLight3D.new()
var env = Environment.new()
var rng = RandomNumberGenerator.new()
var seconds = 0.0
var speed = 1.0
var zoom = 1.0
var focus = Vector3.ZERO
var target_focus = Vector3.ZERO
var follow = -1
var night = false
var turbine = Node3D.new()
var recreation = preload("res://recreation.gd").new()
var boroughs = preload("res://boroughs.gd").new()
var groves = preload("res://groves.gd").new()
var hall = preload("res://hall.gd").new()
var factory = preload("res://factory.gd").new()
var townsfolk = preload("res://townsfolk.gd").new()
var core = preload("res://core.gd").new()
var walker = preload("res://walker.gd").new()
var starnet
var quality = 0
var fortress
var scene_ready = false
var exploring = true

func mat(c):
	if not materials.has(c):
		var m = StandardMaterial3D.new()
		m.albedo_color = Color(c)
		m.roughness = 1.0
		m.metallic_specular = 0.06
		surfaces.finish(m,c)
		if c in surfaces.SPECIAL and c!="ffe6a4":  # neon trims; lamp glass is handled by set_evening
			m.emission_enabled = true
			m.emission = Color(c)
			m.emission_energy_multiplier = {"cde8ff":0.55,"6f8fe0":1.1}.get(c,1.8)  # hall glass stays soft, not blown out
		materials[c] = m
	return materials[c]

func mesh(k):
	if not meshes.has(k):
		var m
		if k == "box":
			m = BoxMesh.new()
		elif k=="rounded":
			m = surfaces.rounded_block()
		elif k=="smooth":
			m = CylinderMesh.new()
			m.radial_segments = 36
			m.rings = 0
			m.height = 1.0
		elif k=="dome":
			m = SphereMesh.new()
			m.radial_segments = 32
			m.rings = 12
			m.height = 0.5
			m.is_hemisphere = true
		elif k == "ball":
			m = SphereMesh.new()
			m.radial_segments = 8
			m.rings = 4
		else:
			m = CylinderMesh.new()
			m.radial_segments = 8
			m.height = 1
			m.top_radius = 0 if k == "cone" else 0.5
			m.bottom_radius = 0.5
		meshes[k] = m
	return meshes[k]

func piece(p, s, c, k="box", rot=Vector3.ZERO):
	var style = surfaces.batch_style(c)
	var key = k+":"+style
	if not batches.has(key): batches[key] = []
	batches[key].append([Transform3D(Basis.from_euler(rot).scaled_local(s),p),c])

func b(x,y,z,w,h,d,c):
	piece(Vector3(x,y,z),Vector3(w,h,d),c)

func flush(parent=self):
	for key in batches:
		var bits = key.split(":")
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = mesh(bits[0])
		mm.instance_count = batches[key].size()
		var single_color = bits[1].begins_with("#")
		for i in mm.instance_count:
			var item = batches[key][i]
			mm.set_instance_transform(i,item[0])
			mm.set_instance_color(i,Color.WHITE if single_color else Color(item[1]).srgb_to_linear())
		var inst = MultiMeshInstance3D.new()
		inst.multimesh = mm
		inst.material_override = mat(bits[1].substr(1)) if single_color else surfaces.batch_material(bits[1])
		if bits[1]=="groundcover": inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(inst)
	batches.clear()

func _ready():
	rng.seed = 55319
	add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.current = true
	add_child(sun)
	sun.rotation_degrees = Vector3(-52,-28,0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 67
	sun.shadow_bias = 0.035
	sun.shadow_normal_bias = 1.25
	env.background_mode = Environment.BG_COLOR
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	var we = WorldEnvironment.new()
	we.environment = env
	add_child(we)
	set_evening(false)
	b(0,-1.24,0,260,0.2,260,"899c8e")
	b(0,-0.68,0,34,0.92,22,"9a8668")
	b(0,-0.25,0,34.3,0.38,22.3,"83956c")
	b(0,-0.07,0,34.45,0.18,22.45,"8a9d8d")
	for z in [0,8.25]: b(0,0.03,z,32.3,0.07,1.5,"8e9ca1")
	for x in [-15.45,-5.25,5.25,15.45]: b(x,0.032,0.45,1.35,0.078,17.3,"8e9ca1")
	b(0,0.032,-8,32.3,0.078,1.1,"91a5a9")
	for i in 720:
		var x = rng.randf_range(-16.6,16.6)
		var z = rng.randf_range(-10.7,10.7)
		b(x,0.028,z,rng.randf_range(0.06,0.28),0.015,0.05,["96a577","b6bc88","899c70"].pick_random())
	for i in 6:
		var x = (i%3-1)*10.4
		var z = -4.5 if i<3 else 4.1
		sites.append(Vector3(x,0,z))
		preload("res://arcology.gd").lab(self,x,z,i)
	for x in [-14.6,-6.1,-4.4,4.4,6.1,14.6]:
		for z in [-7.1,1.4,7.25]:
			if abs(x)>14 or z<0: tree(x,z,rng.randf_range(1.65,2.35))
	for x in [-15,15]: tree(x,-9.7,rng.randf_range(2.1,3.05))
	for x in [-13.7,-7.2,3.3,13.6]: tree(x,9.75,1.7)
	for x in [-12.8,-7.6,-2.6,2.6,7.6,12.8]:
		lamp(x,0.99)
		bench(x, -1.03)
		fence(x,9.45)
		flowerbed(x,9.92)
	for i in 14:
		if i in [6,7]: continue  # gap in front of the Hall doors
		b(-15.8+i*2.45,0.23,-10.65,2.5,0.09,0.1,"ccbd95")
		b(-15.8+i*2.45,0.31,-10.65,0.15,0.64,0.17,"a79777")
	b(0,0.035,-9.6,3.4,0.07,2.4,"8e9ca1")  # plaza path from the Common to the Hall
	flush()
	apply_kept_names()
	for i in saved_count(): spawn_agent(i)
	townsfolk.setup(self)
	events.push_front([0.0,"Town opened for the morning shift."])
	scene_ready = true
	update_camera(1)

func fence(x,z):
	street_obstacles.append([Vector3(x,0.28,z),Vector3(2.16,0.56,0.12)])
	for dx in [-1.05,0,1.05]: b(x+dx,0.29,z,0.12,0.6,0.13,"e2ceb0")
	for y in [0.17,0.42]: b(x,y,z,2.1,0.10,0.1,"ddc7a4")

func flowerbed(x,z):
	b(x,0.08,z,1.84,0.15,0.51,"837d55")
	for j in 8:
		var p = Vector3(x-0.77+j*0.22,0.23,z+rng.randf_range(-0.14,0.14))
		piece(p,Vector3(0.24,0.28,0.25),"69834e","ball")
		piece(p+Vector3.UP*0.13,Vector3.ONE*0.13,["e4ba69","de9079","e9d6ab"][j%3],"ball")

func tree(x,z,h):
	street_obstacles.append([Vector3(x,h*0.31,z),Vector3(0.32,h*0.62,0.32)])
	groves.put(x,z,h*1.28)

func bench(x,z):
	street_obstacles.append([Vector3(x,0.30,z),Vector3(1.30,0.60,0.50)])
	for dz in [-0.12,0.08]: b(x,0.35,z+dz,1.3,0.1,0.15,"a37c53")
	for dx in [-0.46,0.46]: b(x+dx,0.19,z,0.1,0.35,0.35,"51594b")
	b(x,0.62,z-0.21,1.3,0.23,0.09,"ad865b")

func lamp(x,z):
	street_obstacles.append([Vector3(x,0.80,z),Vector3(0.14,1.60,0.14)])
	b(x,0.72,z,0.11,1.42,0.11,"505b50")
	b(x,1.55,z,0.26,0.32,0.26,"ffe6a4")
	piece(Vector3(x,1.79,z),Vector3(0.43,0.23,0.43),"49554b","cone")

func limb(parent, p, s, c, kind="box"):
	var n = MeshInstance3D.new()
	n.mesh = surfaces.character_mesh() if kind=="box" else mesh(kind)
	n.material_override = mat(c)
	parent.add_child(n)
	n.position = p
	n.scale = s
	return n

func entrance(i):
	var p = sites[i]
	return Vector3(p.x,0.10,p.z+2.42)

func lane(i):
	return 0.0 if i<3 else 8.25

func route(a,i):
	var start = a.place
	var p = entrance(start)
	var end = entrance(i)
	var aisle = -1.16 if a.id<6 else 1.16
	var points = [p+Vector3(aisle,0,0),Vector3(p.x+aisle,0.1,lane(start))]
	if lane(start)!=lane(i):
		var crossing = -5.25 if (p.x+end.x)<0 else 5.25
		points.append(Vector3(crossing,0.1,lane(start)))
		points.append(Vector3(crossing,0.1,lane(i)))
	points.append(Vector3(end.x+aisle,0.1,lane(i)))
	points.append(end+Vector3(aisle,0,0))
	points.append(end + Vector3(stand_offset(a.id),0,0))
	a.path = points
	a.dest = i
	a.walk = true
	a.heading = ""

func stand_offset(id):
	return ((floori(id/6.0)%2)-0.5)*0.76

func crossing_x(a,x):
	if abs(x)>1: return -5.25 if x<0 else 5.25
	return -5.25 if a.id%2==0 else 5.25

# Lab entrance -> crossing road -> north street -> Hall doors -> centre aisle -> row aisle -> seat.
func route_desk(a):
	var p = entrance(a.place)
	var aisle = -1.16 if a.id<6 else 1.16
	var cx = crossing_x(a,p.x)
	var off = (a.id%3-1)*0.45
	var d = hall.info.desks[a.id]
	var st = hall.seat(d)
	var row_z = hall.row_aisle(d)
	a.path = [p+Vector3(aisle,0,0),Vector3(p.x+aisle,0.1,lane(a.place)),Vector3(cx,0.1,lane(a.place)),Vector3(cx,0.1,-8),Vector3(off,0.1,-8),Vector3(off,0.1,-12.6),Vector3(off,0.1,row_z),Vector3(st.x,0.1,row_z),st]
	a.walk = true
	a.heading = "desk"

func route_from_desk(a,i):
	var d = hall.info.desks[a.id]
	var off = (a.id%3-1)*0.45
	var end = entrance(i)
	var aisle = -1.16 if a.id<6 else 1.16
	var cx = crossing_x(a,end.x)
	a.path = [Vector3(d.x,0.1,hall.row_aisle(d)),Vector3(off,0.1,hall.row_aisle(d)),Vector3(off,0.1,-12.6),Vector3(off,0.1,-8),Vector3(cx,0.1,-8),Vector3(cx,0.1,lane(i)),Vector3(end.x+aisle,0.1,lane(i)),end+Vector3(aisle,0,0),end+Vector3(stand_offset(a.id),0,0)]
	a.dest = i
	a.walk = true
	a.at_desk = false
	a.heading = "lab"

const SAVE_PATH = "user://alderwick.cfg"
func saved_count():
	var cfg = ConfigFile.new()
	if cfg.load(SAVE_PATH)==OK: return clampi(int(cfg.get_value("town","residents",12)),0,hall.MAX_DESKS)
	# A new town starts with only the Orchestrator; residents are recruited by class (StarNet's Recruit).
	# shortcut: test scripts keep the classic twelve-resident town their fixtures expect, unless they set "empty_town".
	var root = Engine.get_main_loop().root
	return 12 if root.get_meta("headless_test",false) and not root.get_meta("empty_town",false) else 0

func save_count():
	var cfg = ConfigFile.new()
	cfg.load(SAVE_PATH)
	cfg.set_value("town","residents",agents.size())
	cfg.save(SAVE_PATH)

const Dossier = preload("res://resident_dossier.gd")

## Names the player chose for desks that have a built-in default (a recruit in a new town) replace that default.
func apply_kept_names():
	for i in NAMES.size():
		var kept = Dossier.kept_name(i)
		if kept=="" or NAMES[i]==kept: continue
		var j = NAMES.find(kept)
		if j>=0:
			if Dossier.kept_name(j)!="": continue
			NAMES[j] = NAMES[i]
		NAMES[i] = kept

func name_for(i):
	const FIRST = ["Ka","Ze","Lo","Mi","Ra","Vo","Te","Su","Ny","Qu","Do","Fe","Ri","Ash"]
	const LAST = ["rin","x","la","to","vik","ne","ro","sa","lu","dan","mo","by"]
	while NAMES.size()<=i:
		var k = NAMES.size()
		var n = Dossier.kept_name(k)
		if n=="" or n in NAMES: n = FIRST[(k*7)%FIRST.size()]+LAST[(k*5)%LAST.size()]
		while n in NAMES: n += "a"
		NAMES.append(n)
	return NAMES[i]

func add_resident():
	if agents.size()>=hall.MAX_DESKS: return false
	var i = agents.size()
	spawn_agent(i)
	var a = agents[i]
	if fortress: fortress.equip(a)
	recreation.idle(a)
	hall.rebuild()
	a.node.position = entrance(a.place)+Vector3(stand_offset(i),0,0)
	route_desk(a)
	save_count()
	events.push_front([seconds,NAMES[i]+" joined Alderwick and was given desk %d in the Hall." % (i+1)])
	return true

func spawn_agent(i):
	name_for(i)
	var n = Node3D.new()
	add_child(n)
	var body = Node3D.new()
	n.add_child(body)
	var shades = ["f2c6a6","afd2df","e6d4a2","b8cfb0","dbc3da","a8dccd"]
	var person = preload("res://robot.gd").new().dress(body,1.58+0.035*(i%4),shades[i%6],i*0.11)
	var a = {"id":i,"node":n,"body":body,"person":person,"place":i%6,"dest":i%6,"path":[],"walk":false,"wait":6.0+i%12,"wait_total":6.0+i%12,"phase":i*1.32,"trips":0,"at_desk":false,"heading":"","done":0,"works":null,"works_ready":false}
	n.position = entrance(i%6)+Vector3(stand_offset(i),0,0)
	agents.append(a)
	walker.register(a)
	# Odd residents (outside the three seeded leisure pairs) open the day at their Hall desk;
	# hall.rebuild() moves anyone with at_desk onto their seat.
	if i%2==1 and not i in [1,7]:  # 0-2 and 6-8 open the day in leisure pairs
		a.at_desk = true
		a.wait = 8.0+i%7
		a.wait_total = a.wait
	elif i%2==0:
		route(a,(i+2)%6)
		n.position = Vector3(sites[i%6].x-2,0.10,lane(i%6))
		a.path.pop_front()
		a.path.pop_front()

func tick(dt):
	seconds += dt
	turbine.rotation.z += dt*0.47
	for a in agents:
		a.phase += dt*(8.5 if a.walk else 2.2)
		if a.works!=null:
			if a.has("tool"): a.tool.visible = false
			factory.pose_worker(a,dt)
			continue
		if a.walk:
			if walker.step(a,dt,1.23+(a.id%3)*0.12):
				if a.get("leisure","")!="":
					recreation.arrive(a)
					continue
				if a.heading=="desk":
					a.at_desk = true
					a.heading = ""
					a.wait = 26.0+(a.id*5+a.trips)%11  # long desk shifts keep the Hall busy
					a.wait_total = a.wait
					a.node.rotation.y = PI
					log_event(NAMES[a.id]+" signed in at desk %d in the Hall." % (a.id+1))
					continue
				a.heading = ""
				a.place = a.dest
				a.wait = 10.0+(a.id*3+a.trips)%13
				a.wait_total = a.wait
				a.node.rotation.y = 0
				log_event(NAMES[a.id]+" arrived at "+PLACES[a.place]+".")
		elif a.get("leisure","")=="" and not a.get("break_ready",false):
			a.wait -= dt
			if a.wait<=0:
				var next = a.id%6 if a.place!=a.id%6 else (a.place+1+(a.trips+a.id)%5)%6
				if a.at_desk:
					var uploads = ["pushed the dispatch roster to the network","uploaded prototype specs","published the town bulletin","synced field notes to the archive","shared a concept board","closed out the order ledger"]
					log_event(NAMES[a.id]+" "+uploads[a.place]+" from the Hall.")
					a.done = a.get("done",0)+1
					route_from_desk(a,next)
				else:
					var outcomes = ["filed the dispatch roster","finished a prototype","issued a town bulletin","catalogued a field report","finished a concept sketch","reconciled the order book"]
					log_event(NAMES[a.id]+" "+outcomes[a.place]+".")
					a.done = a.get("done",0)+1
					a.trips += 1
					if a.trips%2==0 and a.has("break_ready"):
						a.break_ready = true
					elif hall.root: route_desk(a)
					else: route(a,next)
		if a.has("tool"):
			a.tool.visible = not a.walk and a.get("leisure","")=="" and not a.at_desk
			if not a.walk:
				for j in 6: a.tool.get_child(j).visible = j==a.place
		a.person.pose(a.walk,0.54+0.28*sin(a.phase),dt*1.12)

	townsfolk.update(dt)
	if recreation.w!=null: recreation.update(dt)
	if hall.root: hall.update(dt)
	if factory.w: factory.update(dt)
	if boroughs.train: boroughs.tick(dt)

func log_event(s):
	events.push_front([seconds,s])
	if events.size()>64: events.pop_back()

func set_evening(value):
	night = value
	env.background_color = Color("566c72" if value else "bdceba")
	env.ambient_light_color = Color("c3cee4" if value else "f4f7f1")
	env.ambient_light_energy = 0.32 if value else 0.42
	sun.light_color = Color("ffbd84" if value else "ffe5c9")
	sun.light_energy = 0.38 if value else 1.12
	sun.rotation_degrees.x = -19 if value else -31
	var glass = mat("ffe6a4")
	glass.emission_enabled = value
	glass.emission = Color("ffc673")
	glass.emission_energy_multiplier = 1.6

func update_camera(dt):
	if follow>=0: target_focus = agents[follow].node.position
	focus = focus.lerp(target_focus,1-exp(-dt*6))
	var v = get_viewport().get_visible_rect().size
	camera.size = max(106.0,161.0/max(0.5,v.x/max(1.0,v.y)))/zoom
	camera.position = focus+Vector3(54,136,165)
	camera.look_at(focus)

func _process(dt):
	if scene_ready:
		if speed>0: tick(minf(dt,0.12)*speed)
		if not exploring: update_camera(dt)



# ---------- save game (time of day, journal, work counts, factory counters) ----------
const GAME_SAVE = "user://alderwick_save.json"
func save_game():
	if get_tree().root.get_meta("headless_test",false): return
	var data = {"version":1,"seconds":seconds,"night":night,"events":events.slice(0,64),
		"done":agents.map(func(a): return a.get("done",0)),
		"factory":{"received":factory.received,"delivered":factory.delivered},
		"visited_workplaces":get_meta("explorer").visited.keys() if has_meta("explorer") else []}
	var f = FileAccess.open(GAME_SAVE,FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(data))

func load_game():
	if get_tree().root.get_meta("headless_test",false) or not FileAccess.file_exists(GAME_SAVE): return
	var d = JSON.parse_string(FileAccess.get_file_as_string(GAME_SAVE))
	if typeof(d)!=TYPE_DICTIONARY: return
	seconds = float(d.get("seconds",0.0))
	set_evening(bool(d.get("night",false)))
	var loaded = []
	for e in d.get("events",[]):
		if typeof(e)==TYPE_ARRAY and e.size()==2: loaded.append([float(e[0]),str(e[1])])
	if not loaded.is_empty(): events = loaded
	var done = d.get("done",[])
	for i in mini(done.size(),agents.size()): agents[i].done = int(done[i])
	if has_meta("explorer"):
		var visited = get_meta("explorer").visited
		visited.clear()
		var ids = d.get("visited_workplaces",[])
		if typeof(ids)==TYPE_ARRAY:
			for id in ids:
				if (typeof(id)==TYPE_INT or typeof(id)==TYPE_FLOAT) and float(id)==float(int(id)) and int(id)>=0 and int(id)<PLACES.size(): visited[int(id)] = true
	var fc = d.get("factory",{})
	factory.received = int(fc.get("received",0))
	factory.delivered = int(fc.get("delivered",0))
	log_event("Welcome back to Alderwick.")
