extends RefCounted
## The Hall of Orchestration: a futuristic cathedral north of the Common. One desk + live PC per
## resident, the Orchestrator on its throne at the far end. Grows wider and taller as residents are added.
## layout() is pure (checked by work/hall_test.gd); rebuild() regenerates geometry into its own node.
const FRONT = -11.6
const BACK = -28.9
const ROW0 = -15.0
const ROW_GAP = 2.6
const AISLE = 1.2
const DESK_PITCH = 1.75
# shortcut: depth is fixed by the transit line at z=-30 and width by the north gate at x=16, so the hall
# tops out at 48 desks (4 rows x 12); past that it would need a second wing.
const MAX_DESKS = 48
const DAIS_Z = -26.6
const Robot = preload("res://robot.gd")

var w
var root: Node3D
var body: StaticBody3D
var info = {}
var screens = []
var orchestrator
var orch_yaw = 0.0
var overseer_plaque: Label3D
var refresh = 0.0
var name_ids = {}
var screen_shader: Shader
var pool = {}
var screen_root: Node3D
const Screen = preload("res://screen.gd")
const HISTORY = 48
var history = {}   # agent id -> recent throughput samples (0..100)
var consoles = {}  # agent id -> [[time, text, colour], ...]
var sample_time = 0.0
var last_event = null
var rng = RandomNumberGenerator.new()
const STREAM = [
	["route sector-%d dispatch ... ok","sort inbound queue: %d items","notify field team %d","roster checksum 0x%x verified"],
	["compile rotor_core_%d ... ok","run test suite: %d passed","torque sim step %d converged","flash firmware v1.%d"],
	["draft bulletin section %d","translate -> %d locales","schedule broadcast slot %d","spellcheck pass: 0 issues (%d words)"],
	["index field note #%d","cross-ref archive shard %d","embed %d vectors","summarize report %d -> 3 bullets"],
	["render concept frame %d","palette pass %d complete","export board v%d","vectorize sketch layer %d"],
	["reconcile order #%d","ledger delta +%d credits","invoice batch %d sent","forecast q%d updated"]]

static func layout(n):
	n = clampi(n,1,MAX_DESKS)
	var cols = clampi(ceili(n/8.0),3,6)
	var rows = ceili(n/float(2*cols))
	var desks = []
	for k in n:
		var r = floori(k/float(2*cols))
		var within = k%(2*cols)
		var side = -1 if within<cols else 1
		var c = within%cols
		desks.append(Vector3(side*(AISLE+DESK_PITCH*0.5+c*DESK_PITCH),0.04,ROW0-r*ROW_GAP))
	return {"hw":AISLE+cols*DESK_PITCH+1.1,"height":9.0+cols*1.1,"desks":desks,"rows":rows,"cols":cols}

static func seat(d): return Vector3(d.x,0.1,d.z+0.8)
static func row_aisle(d): return d.z+1.7

func inside(p):
	return not info.is_empty() and abs(p.x)<info.hw+0.3 and p.z<FRONT and p.z>BACK

func build(world):
	w = world
	screen_root = Node3D.new()
	w.add_child(screen_root)
	screen_shader = Shader.new()
	screen_shader.code = """
shader_type spatial;
render_mode unshaded,shadows_disabled;
uniform sampler2D screen_tex : source_color,filter_linear;
void fragment(){
	vec3 c = texture(screen_tex,UV).rgb;
	float scan = 0.94+0.06*sin(UV.y*720.0);
	vec2 v = UV-0.5;
	float vignette = 1.0-dot(v,v)*0.55;
	float glare = smoothstep(0.35,0.0,abs(UV.x+UV.y*0.6-0.55))*0.035;
	ALBEDO = c*1.35*scan*vignette+glare;
}"""
	rebuild()

func rebuild():
	if root: root.queue_free()
	screens.clear()
	info = layout(w.agents.size())
	root = Node3D.new()
	w.add_child(root)
	body = StaticBody3D.new()
	root.add_child(body)
	shell()
	for i in info.desks.size(): desk(i)
	throne()
	w.flush(root)
	# Desks moved: re-seat anyone sitting or heading to one; pull the player out of new collision.
	for a in w.agents:
		if a.get("at_desk",false) or a.get("heading","")=="desk":
			a.node.position = seat(info.desks[a.id])
			a.node.rotation.y = PI
			a.walk = false
			a.path.clear()
			a.at_desk = true
			a.heading = ""
	if w.has_meta("explorer"):
		var e = w.get_meta("explorer")
		if inside(e.position): e.position = Vector3(0,0.1,-9.4)

func box(p,s):
	var col = CollisionShape3D.new()
	var shape = BoxShape3D.new()
	shape.size = s
	col.shape = shape
	col.position = p
	body.add_child(col)

func label(text,p,size,px,color,rot=0.0):
	var l = Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = px
	l.modulate = color
	l.outline_size = 0
	l.position = p
	l.rotation.y = rot
	root.add_child(l)
	return l

func arc(center,r,from,to,steps,c,thick,plane_z=true):
	for j in steps:
		var a = lerpf(from,to,j/float(steps))
		var b = lerpf(from,to,(j+1)/float(steps))
		var p = center+(Vector3(cos(a)*r,sin(a)*r,0) if plane_z else Vector3(cos(a)*r,0,sin(a)*r))
		var q = center+(Vector3(cos(b)*r,sin(b)*r,0) if plane_z else Vector3(cos(b)*r,0,sin(b)*r))
		var d = q-p
		w.piece((p+q)*0.5,Vector3(thick,d.length()+0.04,thick*1.3),c,"cyl",Quaternion(Vector3.UP,d.normalized()).get_euler())

func shell():
	var hw = info.hw
	var H = info.height
	var mid = (FRONT+BACK)*0.5
	var depth = FRONT-BACK
	# Floor, central runner with light lines.
	w.b(0,0.02,mid,hw*2+0.4,0.05,depth,"4c6575")
	w.b(0,0.05,mid-0.6,AISLE*2-0.3,0.012,depth-2.0,"344657")
	for s in [-1,1]: w.b(s*(AISLE-0.12),0.058,mid-0.6,0.05,0.01,depth-2.0,"54ebde")
	# Side walls: dado, piers, buttresses, lancet windows, clerestory band.
	var bays = floori((depth-0.8)/ROW_GAP)
	var win_bot = 1.6
	var win_top = H-2.7
	for s in [-1,1]:
		var x = s*(hw+0.3)
		box(Vector3(x,H/2,mid),Vector3(0.6,H,depth))
		w.b(x,win_bot/2,mid,0.6,win_bot,depth,"526779")
		w.b(x,H-0.9,mid,0.6,1.8,depth,"526779")
		w.b(x-s*0.31,win_bot,mid,0.08,0.06,depth,"54ebde")
		for j in bays+1:
			var z = FRONT-0.4-j*ROW_GAP
			w.piece(Vector3(x,H/2,z),Vector3(0.95,H,0.8),"afbfc3","rounded")
			w.b(x-s*0.49,H*0.5,z,0.04,H*0.86,0.07,"54ebde")
			w.piece(Vector3(x+s*0.95,H*0.3,z),Vector3(0.8,H*0.6,0.65),"99978e","rounded")
			w.piece(Vector3(x+s*0.72,H*0.68,z),Vector3(0.4,H*0.34,0.5),"99978e","rounded",Vector3(0,0,-s*0.32))
			w.piece(Vector3(x+s*0.95,H*0.6+0.25,z),Vector3(0.5,0.5,0.5),"afbfc3","cone")
		for j in bays:
			var z = FRONT-0.4-(j+0.5)*ROW_GAP
			var wh = win_top-win_bot
			w.b(x,win_bot+wh/2,z,0.16,wh,1.8,"6f8fe0")
			w.b(x,win_bot+wh/2,z,0.24,wh,0.06,"d8ded9")
			for k in 4: w.b(x,win_bot+(k+1)*wh/5,z,0.24,0.05,1.8,"d8ded9")
			w.b(x+s*0.15,win_top+0.45,z,0.3,0.9,1.8,"526779")
			for t in [-1,1]:
				w.piece(Vector3(x-s*0.02,win_top+0.42,z+t*0.45),Vector3(0.18,1.05,0.12),"6f8fe0","box",Vector3(-t*0.62,0,0))
				w.piece(Vector3(x-s*0.1,win_top+0.42,z+t*0.5),Vector3(0.1,1.15,0.07),"d8ded9","box",Vector3(-t*0.62,0,0))
	# Pitched roof, ridge, and interior vault ribs with hanging halo lamps.
	var slope = hw*sqrt(2.0)+1.0
	for s in [-1,1]:
		w.piece(Vector3(s*hw*0.5,H+hw*0.5,mid),Vector3(slope,0.35,depth+0.8),"344c65","box",Vector3(0,0,-s*PI/4))
		for j in bays+1:
			var z = FRONT-0.4-j*ROW_GAP
			w.piece(Vector3(s*hw*0.5,H+hw*0.5+0.2,z),Vector3(slope,0.08,0.12),"afbfc3","box",Vector3(0,0,-s*PI/4))
	w.b(0,H+hw+0.05,mid,0.7,0.4,depth+0.9,"afbfc3")
	w.b(0,H+hw+0.27,mid,0.1,0.06,depth+0.9,"54ebde")
	for j in bays+1:
		var z = FRONT-0.4-j*ROW_GAP
		arc(Vector3(0,H-0.2,z),hw-0.15,0,PI,14,"d8ded9",0.22)
	for j in bays:
		var z = FRONT-0.4-(j+0.5)*ROW_GAP
		var y = H-0.8
		w.piece(Vector3(0,y,z),Vector3(2.4,0.12,2.4),"d8ded9","smooth")
		w.piece(Vector3(0,y-0.07,z),Vector3(2.2,0.04,2.2),"cde8ff","smooth")
		for t in [-1,1]: w.b(t*0.9,y+(hw+H-y)*0.5,z,0.025,hw+H-y,0.025,"475b70")
	for j in 3:
		var light = OmniLight3D.new()
		light.light_color = Color("dcefff")
		light.light_energy = 1.6
		light.omni_range = hw*1.7
		light.position = Vector3(0,H-1.6,FRONT-3.0-j*5.2)
		root.add_child(light)
	front_facade(hw,H)
	# Back wall with a gable and light-organ pipes behind the throne.
	box(Vector3(0,H/2,BACK),Vector3(hw*2+1.2,H,0.8))
	w.b(0,H/2,BACK,hw*2+1.2,H,0.8,"526779")
	gable(BACK,hw,H)
	for k in 13:
		var x = (k-6)*0.62
		var h = 6.0+3.2*cos((k-6)/6.0*PI*0.5)
		w.piece(Vector3(x,h/2,BACK+0.55),Vector3(0.28,h,0.28),"d8ded9","smooth")
		w.piece(Vector3(x,h+0.1,BACK+0.55),Vector3(0.3,0.2,0.3),"ffd27a","smooth")
	label("THE  ORCHESTRATOR",Vector3(0,H-1.6,BACK+0.45),96,0.008,Color(1.6,1.3,0.6))
	# Link the hall to the north curtain wall so the fortress stays closed.
	for s in [-1,1]:
		var from = hw+0.6
		if from<14.0:
			w.b(s*(from+(14.0-from)/2),1.36,-22,14.0-from,2.72,1.5,"92918a")
			w.b(s*(from+(14.0-from)/2),2.72,-22,14.0-from+0.14,0.19,1.64,"b4afa1")
			box(Vector3(s*(from+(14.0-from)/2),1.4,-22),Vector3(14.0-from,2.8,1.5))

func gable(z,hw,H):
	for j in 10:
		var f = j/10.0
		w.b(0,H+(j+0.5)*hw/10,z,(hw*2+1.2)*(1-f),hw/10+0.02,0.8,"6d8384")
	for s in [-1,1]:
		w.piece(Vector3(s*(hw+0.6)*0.5,H+hw*0.5+0.1,z+(0.45 if z>-20 else -0.45)),Vector3((hw+0.6)*sqrt(2.0),0.16,0.18),"d8ded9","box",Vector3(0,0,-s*PI/4))

func front_facade(hw,H):
	var dw = 3.2
	var dh = 5.4
	var z = FRONT
	for s in [-1,1]:
		var wid = hw+0.6-dw/2
		w.b(s*(dw/2+wid/2),H/2,z,wid,H,0.8,"6d8384")
		box(Vector3(s*(dw/2+wid/2),H/2,z),Vector3(wid,H,0.8))
		# Recessed portal: three nested jambs stepping outward.
		for k in 3:
			var x = s*(dw/2+0.18+k*0.32)
			w.piece(Vector3(x,dh/2,z+0.45+k*0.22),Vector3(0.3,dh,0.3),"d8ded9","smooth")
			w.piece(Vector3(x,dh+0.55+k*0.35,z+0.45+k*0.22),Vector3(0.3,1.6,0.3),"d8ded9","box",Vector3(0,0,s*0.6))
		w.b(s*(dw/2+0.02),dh/2,z+0.42,0.05,dh,0.05,"54ebde")
		# Twin spire towers.
		var tx = s*(hw+1.75)
		var tz = z-0.6
		var th = H+3.5
		w.piece(Vector3(tx,th/2,tz),Vector3(2.5,th,2.5),"afbfc3","rounded")
		box(Vector3(tx,th/2,tz),Vector3(2.5,th,2.5))
		for k in 4:
			var y = th*(k+1)/5.0
			w.piece(Vector3(tx,y,tz),Vector3(2.62,0.16,2.62),"d8ded9","rounded")
			w.b(tx,y-th/10,tz+1.27,0.26,th/5-0.7,0.05,"cde8ff")
		for k in 6:
			var r = 2.1*(1-k/7.0)
			w.piece(Vector3(tx,th+k*1.15+0.57,tz),Vector3(r,1.15,r),"526779","smooth")
			w.piece(Vector3(tx,th+k*1.15+1.15,tz),Vector3(r+0.08,0.07,r+0.08),"54ebde","smooth")
		w.piece(Vector3(tx,th+6.9+1.3,tz),Vector3(0.5,2.6,0.5),"afbfc3","cone")
		w.piece(Vector3(tx,th+9.7,tz),Vector3.ONE*0.32,"54ebde","ball")
	w.b(0,(dh+H)/2,z,dw,H-dh,0.8,"6d8384")
	box(Vector3(0,(dh+H)/2,z),Vector3(dw,H-dh,0.8))
	gable(z,hw,H)
	# Rose window with tracery.
	var cy = (dh+H)/2+0.5
	var r = minf(2.0,(H-dh)/2-0.25)
	w.piece(Vector3(0,cy,z+0.41),Vector3(r*2,0.05,r*2),"9f91ff","smooth",Vector3(PI/2,0,0))
	arc(Vector3(0,cy,z+0.46),r,0,TAU,28,"d8ded9",0.16)
	arc(Vector3(0,cy,z+0.46),r*0.5,0,TAU,18,"d8ded9",0.09)
	for k in 12:
		var a = k*TAU/12
		w.piece(Vector3(cos(a)*r*0.5,cy+sin(a)*r*0.5,z+0.47),Vector3(0.06,r,0.06),"d8ded9","box",Vector3(0,0,a+PI/2))
	w.piece(Vector3(0,cy,z+0.5),Vector3(0.4,0.1,0.4),"ffd27a","smooth",Vector3(PI/2,0,0))
	label("HALL OF ORCHESTRATION",Vector3(0,dh+0.35,z+0.43),64,0.0042,Color(0.75,1.5,1.6))

func desk(i):
	var d = info.desks[i]
	var c = "54ebde"
	w.piece(d+Vector3(0,0.74,0),Vector3(1.34,0.06,0.66),"d8ded9","rounded")
	w.piece(d+Vector3(0,0.712,0.33),Vector3(1.28,0.02,0.02),c,"rounded")
	for s in [-1,1]: w.piece(d+Vector3(s*0.55,0.37,0),Vector3(0.1,0.72,0.56),"475b70","rounded")
	w.piece(d+Vector3(0,0.46,-0.2),Vector3(1.0,0.4,0.06),"344657","rounded")
	# Monitor: slim bezel, ambient backlight, stand, top projector for the status hologram.
	w.piece(d+Vector3(0,1.16,-0.215),Vector3(0.97,0.57,0.035),"344657","rounded")
	w.piece(d+Vector3(0,1.16,-0.24),Vector3(0.86,0.46,0.01),"54ebde","rounded")
	w.piece(d+Vector3(0,1.16,-0.235),Vector3(0.5,0.3,0.03),"475b70","rounded")
	w.piece(d+Vector3(0,0.86,-0.25),Vector3(0.06,0.3,0.04),"475b70","rounded")
	w.piece(d+Vector3(0,0.775,-0.23),Vector3(0.32,0.02,0.18),"475b70","rounded")
	w.piece(d+Vector3(0,1.455,-0.215),Vector3(0.09,0.025,0.09),"475b70","smooth")
	w.piece(d+Vector3(0,1.47,-0.215),Vector3(0.06,0.01,0.06),"54ebde","smooth")
	# Keyboard with lit keys, a trackpad and a small side tablet.
	w.piece(d+Vector3(-0.04,0.78,0.08),Vector3(0.52,0.02,0.16),"344657","rounded")
	for row in 3: w.piece(d+Vector3(-0.04,0.792,0.035+row*0.045),Vector3(0.47,0.004,0.03),"9f91ff","rounded")
	w.piece(d+Vector3(0.32,0.78,0.09),Vector3(0.14,0.01,0.11),"475b70","rounded")
	w.piece(d+Vector3(-0.5,0.79,-0.02),Vector3(0.2,0.012,0.28),"344657","rounded",Vector3(0,0.35,0))
	w.piece(d+Vector3(-0.5,0.797,-0.02),Vector3(0.17,0.003,0.24),"54ebde","rounded",Vector3(0,0.35,0))
	var st = seat(d)
	w.piece(Vector3(st.x,0.03,st.z),Vector3(0.82,0.02,0.82),c,"smooth")
	w.piece(Vector3(st.x,0.04,st.z),Vector3(0.72,0.025,0.72),"344657","smooth")
	box(d+Vector3(0,0.42,-0.02),Vector3(1.34,0.84,0.7))
	# The live screen: a 640x360 UI rendered into a SubViewport, shown on the monitor face.
	# Screens live in a persistent pool so growing the Hall only creates the new desk's screen.
	if not pool.has(i):
		var vp = SubViewport.new()
		vp.size = Vector2i(640,360)
		vp.disable_3d = true
		if RenderingServer.get_current_rendering_method()!="gl_compatibility":
			vp.msaa_2d = Viewport.MSAA_4X
		vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		var ui = Screen.new()
		ui.w = w
		ui.agent_id = i
		ui.size = Vector2(640,360)
		vp.add_child(ui)
		screen_root.add_child(vp)
		var quad = MeshInstance3D.new()
		quad.mesh = QuadMesh.new()
		quad.mesh.size = Vector2(0.92,0.5175)
		var m = ShaderMaterial.new()
		m.shader = screen_shader
		m.set_shader_parameter("screen_tex",vp.get_texture())
		quad.material_override = m
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		screen_root.add_child(quad)
		var holo = Label3D.new()
		holo.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		holo.font_size = 30
		holo.pixel_size = 0.0017
		holo.outline_size = 8
		holo.outline_modulate = Color(0,0.05,0.08,0.8)
		screen_root.add_child(holo)
		pool[i] = {"vp":vp,"ui":ui,"holo":holo,"quad":quad,"id":i,"state":""}
	var sc = pool[i]
	sc.quad.position = d+Vector3(0,1.16,-0.196)
	sc.holo.position = d+Vector3(0,1.72,-0.215)
	sc.desk = d
	screens.append(sc)
	label(w.NAMES[i].to_upper(),d+Vector3(0,0.72,0.342),40,0.0016,Color(0.6,1.4,1.5))

func throne():
	var z = DAIS_Z
	for k in 3:
		w.piece(Vector3(0,0.1+k*0.2,z-k*0.4),Vector3(9.0-k*1.8,0.2,4.6-k*0.8),"b4afa1","rounded")
		w.b(0,0.205+k*0.2,z-k*0.4+(2.3-k*0.4),9.0-k*1.8,0.02,0.04,"ffd27a")
	box(Vector3(0,0.35,z),Vector3(9.0,0.7,4.6))
	var tz = z-0.9
	w.piece(Vector3(0,0.95,tz),Vector3(2.2,0.7,1.6),"344657","rounded")
	w.piece(Vector3(0,3.1,tz-0.85),Vector3(2.5,4.9,0.55),"526779","rounded")
	w.piece(Vector3(0,3.1,tz-0.56),Vector3(1.9,4.3,0.08),"344657","rounded")
	for k in 3: w.b((k-1)*0.5,3.0,tz-0.51,0.05,3.6-abs(k-1)*0.8,0.03,"ffd27a")
	for s in [-1,1]:
		w.piece(Vector3(s*1.25,1.35,tz),Vector3(0.42,0.95,1.6),"afbfc3","rounded")
		w.b(s*1.25,1.84,tz,0.3,0.03,1.4,"ffd27a")
		w.piece(Vector3(s*1.5,5.3,tz-0.85),Vector3(0.6,2.2,0.4),"d8ded9","rounded",Vector3(0,0,-s*0.42))
	box(Vector3(0,2.5,tz-0.3),Vector3(2.9,5.0,2.4))
	arc(Vector3(0,5.8,tz-1.2),2.3,0,TAU,32,"ffd27a",0.12)
	arc(Vector3(0,5.8,tz-1.25),2.6,0,TAU,32,"d8ded9",0.08)
	var warm = OmniLight3D.new()
	warm.light_color = Color("ffd9a0")
	warm.light_energy = 2.2
	warm.omni_range = 9.0
	warm.position = Vector3(0,5.5,z+3.0)
	root.add_child(warm)
	# The Orchestrator: an original crowned overseer in the residents' droid family.
	overseer_plaque = Label3D.new()
	overseer_plaque.font_size = 40
	overseer_plaque.pixel_size = 0.005
	overseer_plaque.outline_size = 10
	overseer_plaque.outline_modulate = Color(0,0.04,0.06,0.9)
	overseer_plaque.modulate = Color(1.6,1.3,0.6)
	overseer_plaque.position = Vector3(0,1.1,z+1.6)
	root.add_child(overseer_plaque)
	orchestrator = Robot.new().dress(root,3.8,"d9c27a",0.02)
	orchestrator.position = Vector3(0,0.75,tz+0.25)
	var gold = Color("ffd27a")
	var ring = MeshInstance3D.new()
	ring.mesh = Robot.shape("ring")
	ring.material_override = Robot.colored_material("glow",gold)
	ring.position = Vector3(0,0.2,0)
	ring.scale = Vector3(0.34,0.25,0.34)
	orchestrator.head.add_child(ring)
	for k in 7:
		var a = k*TAU/7
		var spike = MeshInstance3D.new()
		spike.mesh = Robot.shape("capsule")
		spike.material_override = Robot.colored_material("glow",gold)
		spike.position = Vector3(cos(a)*0.16,0.27,sin(a)*0.16)
		spike.rotation = Vector3(sin(a)*0.35,0,-cos(a)*0.35)
		spike.scale = Vector3(0.02,0.05,0.02)
		orchestrator.head.add_child(spike)
	for s in [-1,1]:
		var cape = MeshInstance3D.new()
		cape.mesh = Robot.shape("capsule")
		cape.material_override = Robot.colored_material("accent",Color("d9c27a"))
		cape.position = Vector3(s*0.3,0.98,-0.15)
		cape.rotation = Vector3(0.15,0,s*0.32)
		cape.scale = Vector3(0.14,0.34,0.05)
		orchestrator.rig.add_child(cape)

func feed(a):
	var lines = []
	lines.append("%s  //  %s" % [w.NAMES[a.id].to_upper(),w.ROLES[a.id%6].to_upper()])
	var status = ""
	var p = 0.0
	if a.get("leisure","")=="playing": status = "ON BREAK  -  "+w.recreation.VERBS[a.activity]
	elif a.get("at_desk",false): status = "AT DESK  -  "+w.JOBS[a.place]
	elif a.walk: status = "EN ROUTE  -  "+("Hall of Orchestration" if a.get("heading","")=="desk" else w.PLACES[a.dest])
	else: status = "ON SITE  -  "+w.JOBS[a.place]+" @ "+w.PLACES[a.place]
	if not a.walk and a.get("leisure","")=="":
		p = clampf(1.0-a.wait/maxf(a.get("wait_total",12.0),0.1),0,1)
	lines.append(status)
	var filled = int(p*20)
	lines.append("TASK [%s%s] %d%%" % ["#".repeat(filled),"-".repeat(20-filled),int(p*100)])
	lines.append("")
	var shown = 0
	for e in w.events:
		if shown>=4: break
		if e[1].begins_with(w.NAMES[a.id]+" "):
			var minutes = 540+int(e[0]*1.7)
			lines.append("> %02d:%02d  %s" % [int(minutes/60.0)%24,minutes%60,e[1]])
			shown += 1
	if shown==0: lines.append("> awaiting first log entry...")
	return ["\n".join(lines),p]

func status_line(a):
	var f = feed(a)
	return f[0].split("\n")[1]+"   ("+str(int(f[1]*100))+"%)"

func console_line(id,text,colour):
	if not consoles.has(id): consoles[id] = []
	consoles[id].append([Screen.clock(w.seconds),text,colour])
	if consoles[id].size()>12: consoles[id].pop_front()

func throughput(a):
	if a.get("leisure","")=="playing": return 4.0+rng.randf()*4
	if a.walk: return 10.0+rng.randf()*8
	if a.get("at_desk",false): return clampf(62+28*sin(w.seconds*0.7+a.id)+rng.randf_range(-10,10),5,100)
	return clampf(42+18*sin(w.seconds*0.5+a.id*2)+rng.randf_range(-8,8),5,100)

func update(dt):
	# Data: throughput samples, a typing stream at desks, and journal events mirrored into consoles.
	sample_time += dt
	if sample_time>=0.6:
		sample_time = 0.0
		for a in w.agents:
			if not history.has(a.id): history[a.id] = []
			history[a.id].append(throughput(a))
			if history[a.id].size()>HISTORY: history[a.id].pop_front()
			var busy = a.get("at_desk",false) or (not a.walk and a.get("leisure","")=="")
			if busy and rng.randf()<(0.55 if a.at_desk else 0.2):
				var lines = STREAM[a.place]
				console_line(a.id,lines[rng.randi()%lines.size()] % rng.randi_range(2,999),Color("9fe8c0"))
	if not w.events.is_empty() and w.events[0]!=last_event:
		var fresh = []
		for e in w.events:
			if e==last_event: break
			fresh.push_front(e)
		last_event = w.events[0]
		for e in fresh:
			var who = e[1].get_slice(" ",0)
			if name_ids.has(who): console_line(name_ids[who],e[1],Color("ffffff"))
	# Screens redraw only when someone could read them: ~10 Hz within 4 m, ~3 Hz across the Hall.
	refresh += dt
	var cam = w.camera.global_position
	var near_hall = abs(cam.x)<info.hw+8 and cam.z<FRONT+10 and cam.z>BACK-4 and cam.y<40
	for s in screens:
		var d = cam.distance_to(s.desk)
		var rate = 0.1 if d<4.0 else 0.33
		if near_hall and d<24 and fmod(refresh+s.id*0.037,rate)<dt:
			s.ui.queue_redraw()
			s.vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		if s.id>=w.agents.size(): continue   # an empty desk in a new town
		var st = Screen.state(w.agents[s.id])
		if st[0]!=s.state:
			s.state = st[0]
			s.holo.text = w.NAMES[s.id].to_upper()+"\n"+st[0]
			s.holo.modulate = Color(st[1].r*1.3,st[1].g*1.3,st[1].b*1.3)
	# The Orchestrator turns to watch whichever resident logged the latest event.
	if name_ids.size()!=w.agents.size():
		name_ids.clear()
		for a in w.agents: name_ids[w.NAMES[a.id]] = a.id
	var target = 0.0
	if not w.events.is_empty():
		var who = w.events[0][1].get_slice(" ",0)
		if name_ids.has(who) and name_ids[who]<info.desks.size():
			var d = info.desks[name_ids[who]]-orchestrator.global_position
			target = clampf(atan2(d.x,d.z),-0.9,0.9)
	orch_yaw = lerp_angle(orch_yaw,target,1-exp(-dt*2.5))
	if refresh<dt and w.starnet:
		var sn = w.starnet
		if sn.connected():
			overseer_plaque.text = "ORCHESTRATOR\n%d residents  ·  %d live tasks  ·  %s" % [w.agents.size(),sn.streams.size(),sn.spend_today()]
		else: overseer_plaque.text = "NODE RELAY OFFLINE\n"+sn.detail.left(48)
	orchestrator.pose(false,0.1,dt)
	orchestrator.head.rotation.y = orch_yaw
