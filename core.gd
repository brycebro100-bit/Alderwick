extends RefCounted
## Alderwick technology hall, with a rack for each game system.
## its light shows live status from the station (offline / live / active run / separate process).
const MIN = Vector3(-54,0,58)
const MAX = Vector3(-24,0,86)
const UNIT_H = 0.2
var w
var node: Node3D
var units = []           # [module dict, world position]
var lights: MultiMesh
var board: Label3D
var clock = 0.0
var active_systems = {}

func inside(p): return p.x>MIN.x and p.x<MAX.x and p.z>MIN.z and p.z<MAX.z

func build(world):
	w = world
	node = Node3D.new()
	w.add_child(node)
	var body = StaticBody3D.new()
	node.add_child(body)
	var box = func(p,s):
		var c = CollisionShape3D.new()
		c.shape = BoxShape3D.new()
		c.shape.size = s
		c.position = p
		body.add_child(c)
	var cx = (MIN.x+MAX.x)/2
	var cz = (MIN.z+MAX.z)/2
	var W = MAX.x-MIN.x
	var D = MAX.z-MIN.z
	var H = 8.0
	# Raised-floor data hall: dark tiles, cold-aisle light strips, glass-banded walls, south entrance.
	w.b(cx,0.05,cz,W,0.1,D,"344c65")
	for i in int(W/1.2)+1: w.b(MIN.x+i*1.2,0.105,cz,0.03,0.01,D,"475b70")
	for j in int(D/1.2)+1: w.b(cx,0.105,MIN.z+j*1.2,W,0.01,0.03,"475b70")
	for wall in [[MIN.x,cz,0.6,D],[MAX.x,cz,0.6,D],[cx,MAX.z,W,0.6]]:
		w.b(wall[0],1.4,wall[1],wall[2],2.8,wall[3],"4d6572")
		w.b(wall[0],4.4,wall[1],wall[2]*0.9,3.2,wall[3],"526779")
		w.b(wall[0],6.6,wall[1],wall[2]*0.8,1.2,wall[3],"405f72")
		w.b(wall[0],2.85,wall[1],wall[2]+0.06,0.05,wall[3]+0.06,"54ebde")
		box.call(Vector3(wall[0],H/2,wall[1]),Vector3(wall[2],H,wall[3]))
	for s in [[MIN.x,cx-2.2],[cx+2.2,MAX.x]]:
		w.b((s[0]+s[1])/2,H/2,MIN.z,s[1]-s[0],H,0.6,"526779")
		w.b((s[0]+s[1])/2,2.85,MIN.z-0.05,s[1]-s[0],0.05,0.7,"54ebde")
		box.call(Vector3((s[0]+s[1])/2,H/2,MIN.z),Vector3(s[1]-s[0],H,0.6))
	w.b(cx,(4.6+H)/2,MIN.z,4.4,H-4.6,0.6,"526779")
	box.call(Vector3(cx,(4.6+H)/2,MIN.z),Vector3(4.4,H-4.6,0.6))
	for s in [-1,1]:
		w.b(cx+s*2.3,2.3,MIN.z-0.1,0.3,4.6,0.8,"afbfc3")
		w.b(cx+s*2.13,2.3,MIN.z-0.52,0.04,4.4,0.04,"54ebde")
	w.b(cx,H+0.15,cz,W+0.4,0.3,D+0.4,"344c65")
	for k in 5: w.b(cx,H+0.32,MIN.z+3+k*5.5,W-2,0.06,1.2,"cde8ff")
	var sign = Label3D.new()
	sign.text = "ALDERWICK  CORE"
	sign.font_size = 110
	sign.pixel_size = 0.009
	sign.modulate = Color(0.55,1.6,1.7)
	sign.outline_size = 0
	sign.position = Vector3(cx,6.0,MIN.z-0.34)
	sign.rotation.y = PI
	node.add_child(sign)
	# Walkway from the South Road.
	w.b((cx+5)/2,0.02,55.6,5-cx,0.05,2.6,"929fa5")
	w.b(cx,0.02,(55.6+MIN.z)/2,2.6,0.05,MIN.z-55.6,"929fa5")
	# Racks: modules grouped by system, PER_RACK units each, in rows facing a central aisle.
	var mods = w.starnet.catalog.get("modules",[]) if w.starnet else []
	var order = mods.duplicate()
	order.sort_custom(func(a,b): return a.system<b.system if a.system!=b.system else a.file<b.file)
	var racks = {}
	for module in order:
		if not racks.has(module.system): racks[module.system] = []
		racks[module.system].append(module)
	var per_row = 4
	var rows = ceili(racks.size()/float(per_row))
	lights = MultiMesh.new()
	lights.transform_format = MultiMesh.TRANSFORM_3D
	lights.use_colors = true
	lights.mesh = BoxMesh.new()
	lights.instance_count = order.size()
	var systems = racks.keys()
	for r in systems.size():
		var group = racks[systems[r]]
		var row = floori(r/float(per_row))
		var col = r%per_row
		var x = MIN.x+4.0+col*7.3
		var z = MIN.z+4.0+row*(D-7.0)/maxf(rows-1,1)
		var face = 1 if row%2==0 else -1
		w.piece(Vector3(x,1.85,z),Vector3(1.0,3.7,1.1),"344657","rounded")
		w.b(x,3.75,z,1.06,0.08,1.16,"54ebde")
		w.b(x,0.06,z+face*0.62,1.0,0.02,0.1,"54ebde")
		box.call(Vector3(x,1.85,z),Vector3(1.0,3.7,1.1))
		for u in group.size():
			var i = units.size()
			var y = 0.35+u*UNIT_H
			var front = Vector3(x,y,z+face*0.56)
			w.b(x,y,z+face*0.52,0.92,UNIT_H*0.82,0.06,"475b70")
			lights.set_instance_transform(i,Transform3D(Basis.IDENTITY.scaled(Vector3(0.5,0.035,0.015)),front+Vector3(-0.12,0,face*0.025)))
			lights.set_instance_color(i,Color("3a4a52"))
			units.append([group[u],front])
			if u==0:
				var tag = Label3D.new()
				tag.text = systems[r].to_upper()+"\n%d modules" % group.size()
				tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
				tag.font_size = 28
				tag.pixel_size = 0.0026
				tag.outline_size = 8
				tag.outline_modulate = Color(0,0.05,0.08,0.85)
				tag.modulate = Color(0.6,1.5,1.6)
				tag.position = Vector3(x,4.35,z)
				node.add_child(tag)
	var mat = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = lights
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(mmi)
	board = Label3D.new()
	board.font_size = 46
	board.pixel_size = 0.008
	board.modulate = Color(0.6,1.5,1.6)
	board.outline_size = 0
	board.position = Vector3(cx,6.2,MAX.z-0.35)
	board.rotation.y = PI
	node.add_child(board)
	w.b(cx,6.2,MAX.z-0.28,18,2.4,0.1,"344657")
	for k in 3:
		var l = OmniLight3D.new()
		l.light_color = Color("bfe9ff")
		l.light_energy = 1.6
		l.omni_range = 14
		l.position = Vector3(MIN.x+5+k*(W-10)/2.0,H-1.5,cz)
		node.add_child(l)
	w.flush(node)

func update(dt):
	clock += dt
	if clock<0.25: return
	clock = 0.0
	var sn = w.starnet
	var live = sn.connected()
	var t = Time.get_ticks_msec()*0.001
	var running = not sn.streams.is_empty()
	for i in units.size():
		var m = units[i][0]
		var c = Color("3a4a52")
		if live:
			if not m.loaded: c = Color(0.55,0.42,1.0)*0.9
			else:
				var st = sn.system_status(m.system)
				c = st[1]
				if running and m.system in ["Run Engine","Providers","Agents & Orchestration","Tools"]:
					c = c.lerp(Color(0.6,1.8,0.9),0.5+0.5*sin(t*9.0+i*0.7))
		else: c = Color("4a3a2a") if (i+int(t*2))%7==0 else Color("2c363c")
		lights.set_instance_color(i,c*(1.6 if live else 1.0))
	board.text = "ALDERWICK CORE\n%s  ·  %d residents\n%s" % [sn.detail,sn.w.agents.size(),sn.spend_today()]


func nearest_unit(cam_pos,forward):
	var target = cam_pos+forward*1.3
	var best = -1
	var dist = 0.9
	for i in units.size():
		var d = units[i][1].distance_to(target)
		if d<dist:
			dist = d
			best = i
	return best
