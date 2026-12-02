extends RefCounted
## Alderwick Works: a buildable 3D workflow factory south of the town.
## A grid of blocks moves task packets: Inbox -> Conveyor -> Splitter / Merger -> Workstation -> Outbox.
## Workstations are staffed by residents (they beam over and work the station). Layout saves to user://.
const CELL = 1.5
const GW = 26
const GD = 16
const ORIGIN = Vector3(-14.5,0,60)
const IN_MIN = Vector3(-17,0,57)
const IN_MAX = Vector3(27,0,87)
const HEIGHT = 11.0
const TYPES = ["inbox","belt","splitter","merger","station","outbox"]
const LABELS = ["Inbox","Conveyor","Splitter","Merger","Workstation","Outbox"]
const FWD = [Vector2i(0,1),Vector2i(1,0),Vector2i(0,-1),Vector2i(-1,0)]
const SPEED = 1.4
const ITEM_Y = 0.66
const SAVE_PATH = "user://factory.json"
const MAX_ITEMS = 600

var w
var building: Node3D
var blocks_node: Node3D
var blocks = {}
var items = []
var item_mm: MultiMesh
var build_mode = false
var tool = 1
var rot = 1
var hover = null
var ghost: Node3D
var ghost_mat: StandardMaterial3D
var delivered = 0
var received = 0
var ship_batch = 0
var board: Label3D
var crane: Node3D
var hoist: Node3D
var crane_t = 0.0
var belt_shader: Shader
var body: StaticBody3D

# ---------- grid helpers ----------
static func center(c): return ORIGIN+Vector3((c.x+0.5)*CELL,0,(c.y+0.5)*CELL)
static func in_grid(c): return c.x>=0 and c.y>=0 and c.x<GW and c.y<GD
static func yaw(r): return atan2(FWD[r].x,FWD[r].y)
static func v3(d): return Vector3(d.x,0,d.y)
static func cell_at(p): return Vector2i(floori((p.x-ORIGIN.x)/CELL),floori((p.z-ORIGIN.z)/CELL))
func inside(p): return p.x>IN_MIN.x and p.x<IN_MAX.x and p.z>IN_MIN.z and p.z<IN_MAX.z

func bp(c,r,local,size,color,kind="box",extra=Vector3.ZERO):
	var y = yaw(r)
	w.piece(center(c)+local.rotated(Vector3.UP,y),size,color,kind,Vector3(extra.x,extra.y+y,extra.z))

# ---------- setup ----------
func build(world):
	w = world
	building = Node3D.new()
	w.add_child(building)
	build_building()
	w.flush(building)
	belt_shader = Shader.new()
	belt_shader.code = """
shader_type spatial;
uniform float speed = 1.4;
varying vec3 lp;
void vertex(){ lp = VERTEX; }
void fragment(){
	float chevron = fract(3.0*(lp.z-TIME*speed)-abs(lp.x)*1.6);
	float mark = smoothstep(0.0,0.025,chevron)*smoothstep(0.085,0.06,chevron);
	float grain = fract(sin(dot(floor(lp.xz*vec2(40.0,60.0)),vec2(12.9,78.2)))*43758.5);
	ALBEDO = vec3(0.045,0.05,0.055)+grain*0.015;
	ROUGHNESS = 0.75;
	EMISSION = vec3(0.1,0.75,0.7)*mark*0.55;
}"""
	var item_mat = ShaderMaterial.new()
	item_mat.shader = Shader.new()
	item_mat.shader.code = """
shader_type spatial;
void fragment(){ ALBEDO = COLOR.rgb; EMISSION = COLOR.rgb*0.55; ROUGHNESS = 0.3; METALLIC = 0.25; }"""
	item_mm = MultiMesh.new()
	item_mm.transform_format = MultiMesh.TRANSFORM_3D
	item_mm.use_colors = true
	item_mm.mesh = w.surfaces.character_mesh()
	item_mm.instance_count = MAX_ITEMS
	item_mm.visible_instance_count = 0
	var mmi = MultiMeshInstance3D.new()
	mmi.multimesh = item_mm
	mmi.material_override = item_mat
	w.add_child(mmi)
	ghost_mat = StandardMaterial3D.new()
	ghost_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ghost_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ghost_mat.albedo_color = Color(0.3,1,0.95,0.35)
	ghost = Node3D.new()
	var g1 = MeshInstance3D.new()
	g1.mesh = BoxMesh.new()
	g1.scale = Vector3(1.4,0.55,1.4)
	g1.position.y = 0.3
	g1.material_override = ghost_mat
	ghost.add_child(g1)
	var g2 = MeshInstance3D.new()
	g2.mesh = w.mesh("cone")
	g2.scale = Vector3(0.5,0.5,0.25)
	g2.rotation.x = PI/2
	g2.position = Vector3(0,0.75,0.35)
	g2.material_override = ghost_mat
	ghost.add_child(g2)
	ghost.visible = false
	w.add_child(ghost)
	load_layout()
	rebuild()
	assign()

# ---------- static building ----------
func build_building():
	var x0 = IN_MIN.x
	var x1 = IN_MAX.x
	var z0 = IN_MIN.z
	var z1 = IN_MAX.z
	var cx = (x0+x1)*0.5
	var cz = (z0+z1)*0.5
	var W = x1-x0
	var D = z1-z0
	var H = HEIGHT
	body = StaticBody3D.new()
	building.add_child(body)
	# Floor: dark epoxy with a painted build grid and a glowing safety border.
	w.b(cx,0.03,cz,W,0.06,D,"344c65")
	var g0 = ORIGIN
	for i in GW+1: w.b(g0.x+i*CELL,0.065,g0.z+GD*CELL*0.5,0.03,0.01,GD*CELL,"475b70")
	for j in GD+1: w.b(g0.x+GW*CELL*0.5,0.065,g0.z+j*CELL,GW*CELL,0.01,0.03,"475b70")
	for s in [0,1]:
		w.b(g0.x+GW*CELL*0.5,0.07,g0.z+s*GD*CELL+(s*2-1)*0.25,GW*CELL+1.0,0.01,0.12,"ffab73")
		w.b(g0.x+s*GW*CELL+(s*2-1)*0.25,0.07,g0.z+GD*CELL*0.5,0.12,0.01,GD*CELL+1.0,"ffab73")
	w.b(5,0.068,(z0+g0.z)*0.5,7.6,0.01,g0.z-z0-0.6,"4c6575")
	# Walls: concrete plinth, ribbed metal cladding, clerestory glazing band.
	for side in [[x0,cz,0.6,D,true],[x1,cz,0.6,D,true],[cx,z1,W,0.6,false]]:
		var sx = side[0]
		var sz = side[1]
		w.b(sx,1.5,sz,side[2],3.0,side[3],"99978e")
		w.b(sx,5.6,sz,side[2]*0.9,5.2,side[3]*0.999 if side[4] else side[3],"6d8384")
		w.b(sx,9.2,sz,side[2]*0.8,1.9,side[3],"405f72")
		w.b(sx,H-0.35,sz,side[2]+0.1,0.7,side[3]+0.1,"526779")
		body_box(Vector3(sx,H/2,sz),Vector3(side[2],H,side[3]))
		var n = int((side[3] if side[4] else side[2])/1.0)
		for k in n:
			var t = -0.5+(k+0.5)/n
			var p = Vector3(sx,5.6,sz+t*side[3]) if side[4] else Vector3(sx+t*side[2],5.6,sz)
			var inset = Vector3(0.33*sign(cx-sx),0,0) if side[4] else Vector3(0,0,-0.33)
			w.b(p.x+inset.x,p.y,p.z+inset.z,0.06 if side[4] else 0.12,5.2,0.12 if side[4] else 0.06,"58747b")
	# Front facade with a big loading door opening (x 1..9).
	for s in [[x0,1.0],[9.0,x1]]:
		var a = s[0]
		var b = s[1]
		w.b((a+b)/2,H/2,z0,b-a,H,0.6,"6d8384")
		w.b((a+b)/2,1.5,z0-0.05,b-a,3.0,0.7,"99978e")
		body_box(Vector3((a+b)/2,H/2,z0),Vector3(b-a,H,0.6))
	w.b(5,(6.5+H)/2,z0,8,H-6.5,0.6,"6d8384")
	body_box(Vector3(5,(6.5+H)/2,z0),Vector3(8,H-6.5,0.6))
	for s in [-1,1]:
		w.b(5+s*4.15,3.25,z0-0.1,0.3,6.5,0.8,"ffab73")
		for k in 8: w.piece(Vector3(5+s*4.15,0.4+k*0.8,z0-0.52),Vector3(0.32,0.32,0.04),"344657","box",Vector3(0,0,0.785))
		w.b(5+s*5.8,3.2,z0-0.42,3.2,6.3,0.12,"58747b")  # slid-open door panels
		for k in 5: w.b(5+s*5.8,0.8+k*1.2,z0-0.5,3.1,0.06,0.04,"475b70")
	w.b(5,6.6,z0-0.1,8.6,0.25,0.9,"ffab73")
	w.b(5,7.25,z0-1.6,12,0.2,3.6,"b7c5c7")
	w.b(5,7.1,z0-3.3,12,0.04,0.1,"54ebde")
	for s in [-1,1]: w.piece(Vector3(5+s*5.7,3.6,z0-3.2),Vector3(0.2,7.2,0.2),"475b70","smooth")
	var sign = Label3D.new()
	sign.text = "ALDERWICK  WORKS"
	sign.font_size = 120
	sign.pixel_size = 0.011
	sign.modulate = Color(1.7,1.05,0.55)
	sign.outline_size = 0
	sign.position = Vector3(5,8.9,z0-0.34)
	sign.rotation.y = PI
	building.add_child(sign)
	# Steel frame: I-section columns and bow-string roof trusses every 6 m, sawtooth roof with skylights.
	var bays = int(D/6.0)
	for k in bays+1:
		var z = z0+0.6+k*(D-1.2)/bays
		for x in [x0+0.7,x1-0.7]:
			w.b(x,H/2,z,0.5,H,0.14,"475b70")
			for f in [-1,1]: w.b(x,H/2,z+f*0.18,0.5,H,0.06,"475b70")
			body_box(Vector3(x,H/2,z),Vector3(0.5,H,0.5))
		w.b(cx,H-1.2,z,W-1.4,0.18,0.18,"526779")
		w.b(cx,H-0.2,z,W-1.4,0.18,0.18,"526779")
		for j in 14:
			var xa = x0+0.7+j*(W-1.4)/14
			var xb = xa+(W-1.4)/14
			var up = j%2==0
			var p = Vector3(xa,H-1.2 if up else H-0.2,z)
			var q = Vector3(xb,H-0.2 if up else H-1.2,z)
			var d = q-p
			w.piece((p+q)*0.5,Vector3(0.08,d.length(),0.08),"526779","cyl",Quaternion(Vector3.UP,d.normalized()).get_euler())
		if k<bays:
			var zn = z0+0.6+(k+1)*(D-1.2)/bays
			var seg = zn-z
			var slope = Vector3(0,2.2,seg*0.7)
			w.piece(Vector3(cx,H+1.1,z+seg*0.35),Vector3(W,0.18,slope.length()),"526779","box",Vector3(-atan2(2.2,seg*0.7),0,0))
			w.b(cx,H+1.1,z+seg*0.7+0.05,W,2.2,0.08,"cde8ff")
			w.b(cx,H+0.05,z+seg*0.85,W,0.12,seg*0.3,"526779")
	# Gantry crane: rails on the side walls, a moving bridge and hoist.
	for x in [x0+1.1,x1-1.1]: w.b(x,8.3,cz,0.4,0.35,D-1.6,"b7c5c7")
	crane = Node3D.new()
	building.add_child(crane)
	w.limb(crane,Vector3(0,8.75,0),Vector3(W-2.0,0.55,0.7),"ffab73")
	w.limb(crane,Vector3(0,9.1,0),Vector3(W-2.2,0.12,0.75),"344657")
	hoist = Node3D.new()
	crane.add_child(hoist)
	w.limb(hoist,Vector3(0,8.2,0),Vector3(1.1,0.7,1.0),"526779")
	w.limb(hoist,Vector3(0,6.8,0),Vector3(0.05,2.6,0.05),"344657")
	w.limb(hoist,Vector3(0,5.4,0),Vector3(0.5,0.3,0.4),"ffab73")
	crane.position = Vector3(cx,0,cz)
	# Back mezzanine: catwalk, railings, stairs, control room with live stats board.
	var mz = z1-2.4
	w.b(cx,4.0,mz,W-1.6,0.2,3.6,"526779")
	body_box(Vector3(cx,4.0,mz),Vector3(W-1.6,0.2,3.6))
	for k in int((W-1.6)/0.6): w.b(x0+1.1+k*0.6,4.55,mz-1.8,0.04,1.0,0.04,"b7c5c7")
	w.b(cx,5.05,mz-1.8,W-1.6,0.06,0.06,"ffab73")
	for k in 12:
		w.b(x0+2.0+k*0.35,0.17+k*0.33,mz-2.4-(11-k)*0.0,0.35,0.06,1.0,"475b70")
	for k in 6: w.piece(Vector3(cx-W*0.35+k*W*0.14,2.0,mz-1.6),Vector3(0.22,4.0,0.22),"475b70","smooth")
	w.b(cx,6.0,z1-1.6,11,3.6,2.2,"526779")
	w.b(cx,6.1,z1-2.72,10,2.2,0.06,"405f72")
	board = Label3D.new()
	board.font_size = 54
	board.pixel_size = 0.009
	board.modulate = Color(0.6,1.5,1.6)
	board.outline_size = 0
	board.position = Vector3(cx,8.6,z1-0.4)
	board.rotation.y = PI
	board.width = 1500
	board.autowrap_mode = TextServer.AUTOWRAP_OFF
	building.add_child(board)
	w.b(cx,8.6,z1-0.3,16,2.6,0.12,"344657")
	# Service pipes along the side walls.
	for s in [x0+0.55,x1-0.55]:
		for k in 3:
			var y = 6.4+k*0.45
			w.piece(Vector3(s,y,cz),Vector3(0.24,D-1.4,0.24),["b7c5c7","ffab73","54ebde"][k] if k!=2 else "b7c5c7","smooth",Vector3(PI/2,0,0))
		for k in int(D/3.0): w.b(s,6.85,z0+1.5+k*3.0,0.12,1.4,0.12,"475b70")
	# Hanging high-bay lights.
	for i in 4:
		for j in 3:
			var p = Vector3(x0+5+i*(W-10)/3.0,H-2.4,z0+6+j*(D-12)/2.0)
			w.piece(p,Vector3(1.4,0.25,1.4),"526779","smooth")
			w.piece(p-Vector3(0,0.14,0),Vector3(1.2,0.03,1.2),"cde8ff","smooth")
			w.b(p.x,p.y+1.0,p.z,0.03,2.0,0.03,"344657")
	for i in 3:
		for j in 2:
			var l = OmniLight3D.new()
			l.light_color = Color("e6f2ff")
			l.light_energy = 2.2
			l.omni_range = 17
			l.position = Vector3(x0+7+i*(W-14)/2.0,H-3.2,z0+8+j*(D-16))
			building.add_child(l)
	# Exterior: twin stacks with glowing rings and a south road apron.
	for x in [x0+2.5,x1-2.5]:
		var z = z1+1.8
		w.piece(Vector3(x,9,z),Vector3(1.6,18,1.6),"6d8384","smooth")
		for k in 4: w.piece(Vector3(x,4+k*3.8,z),Vector3(1.75,0.18,1.75),"ffab73","smooth")
		body_box(Vector3(x,9,z),Vector3(1.6,18,1.6))
	w.b(5.15,0.02,52.0,8.5,0.05,10,"929fa5")

func body_box(p,s):
	var c = CollisionShape3D.new()
	var b = BoxShape3D.new()
	b.size = s
	c.shape = b
	c.position = p
	body.add_child(c)

# ---------- blocks ----------
func rebuild():
	if blocks_node: blocks_node.queue_free()
	blocks_node = Node3D.new()
	w.add_child(blocks_node)
	var col = StaticBody3D.new()
	blocks_node.add_child(col)
	var belts = []
	for c in blocks:
		var b = blocks[c]
		var r = b.rot
		match b.type:
			"belt": belt_frame(c,r,belts)
			"inbox": machine(c,r,belts,"54ebde","INBOX")
			"outbox": machine(c,r,belts,"ffab73","OUTBOX")
			"splitter": hub(c,r,belts,"9f91ff",[3,0,1])
			"merger": hub(c,r,belts,"ffab73",[3,2,1])
			"station": station(c,r,belts,b)
		var shape = CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(1.36,0.9,1.36)
		shape.position = center(c)+Vector3(0,0.45,0)
		col.add_child(shape)
	w.flush(blocks_node)
	if not belts.is_empty():
		var mm = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = w.mesh("box")
		mm.instance_count = belts.size()
		for i in belts.size(): mm.set_instance_transform(i,belts[i])
		var inst = MultiMeshInstance3D.new()
		inst.multimesh = mm
		var m = ShaderMaterial.new()
		m.shader = belt_shader
		inst.material_override = m
		blocks_node.add_child(inst)
	for c in blocks:
		var b = blocks[c]
		if b.type in ["inbox","outbox","station"]:
			var l = Label3D.new()
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.font_size = 30
			l.pixel_size = 0.0022
			l.outline_size = 8
			l.outline_modulate = Color(0,0.04,0.06,0.85)
			l.position = center(c)+Vector3(0,2.05 if b.type=="station" else 1.85,0)
			blocks_node.add_child(l)
			b.label = l

func belt_surface(c,r,belts,length=CELL,offset=0.0):
	var y = yaw(r)
	belts.append(Transform3D(Basis(Vector3.UP,y).scaled_local(Vector3(1.12,0.04,length)),center(c)+Vector3(0,0.47,offset).rotated(Vector3.UP,y)))

func belt_frame(c,r,belts):
	for s in [-1,1]:
		bp(c,r,Vector3(s*0.62,0.42,0),Vector3(0.1,0.16,1.5),"475b70")
		bp(c,r,Vector3(s*0.68,0.45,0),Vector3(0.02,0.03,1.46),"54ebde")
		for e in [-0.55,0.55]: bp(c,r,Vector3(s*0.55,0.18,e),Vector3(0.08,0.36,0.08),"344657")
	bp(c,r,Vector3(0,0.12,0),Vector3(1.1,0.05,0.06),"344657")
	for e in [-0.7,0.7]: bp(c,r,Vector3(0,0.43,e),Vector3(0.11,1.16,0.11),"b7c5c7","smooth",Vector3(0,0,PI/2))
	belt_surface(c,r,belts)

func machine(c,r,belts,glow,title):
	bp(c,r,Vector3(0,0.36,-0.15),Vector3(1.38,0.72,1.1),"526779","rounded")
	bp(c,r,Vector3(0,0.74,-0.15),Vector3(1.42,0.06,1.14),glow,"rounded")
	bp(c,r,Vector3(0,1.08,-0.2),Vector3(1.15,0.62,1.0),"6d8384","cone",Vector3(PI,0,0))
	bp(c,r,Vector3(0,1.4,-0.2),Vector3(1.2,0.05,1.05),glow,"smooth")
	bp(c,r,Vector3(0.52,0.95,0.44),Vector3(0.1,0.1,0.1),glow,"ball")
	for s in [-1,1]: bp(c,r,Vector3(s*0.55,0.2,0.5),Vector3(0.1,0.4,0.36),"344657")
	bp(c,r,Vector3(0,0.42,0.5),Vector3(1.0,0.1,0.5),"475b70")
	belt_surface(c,r,belts,0.5,0.5)

func hub(c,r,belts,glow,arrows):
	belt_surface(c,r,belts,1.5,0.0)
	for s in [-1,1]: bp(c,r,Vector3(s*0.62,0.42,0),Vector3(0.1,0.16,1.5),"475b70")
	bp(c,r,Vector3(0,0.2,0),Vector3(1.2,0.4,1.2),"344657","rounded")
	bp(c,r,Vector3(0,0.76,0),Vector3(0.62,0.28,0.62),"526779","smooth")
	bp(c,r,Vector3(0,0.9,0),Vector3(0.62,0.4,0.62),"405f72","dome")
	bp(c,r,Vector3(0,0.905,0),Vector3(0.66,0.03,0.66),glow,"smooth")
	# Arrows on the deck: directions in block space (0 = forward, 1 = right, 2 = back, 3 = left).
	for a in arrows:
		var d = [Vector3(0,0,1),Vector3(-1,0,0),Vector3(0,0,-1),Vector3(1,0,0)][a]
		var into = a==2 or (arrows==[3,2,1] and a!=0)
		var p = d*0.52
		var ang = atan2(d.x,d.z)+(PI if into else 0.0)
		bp(c,r,p+Vector3(0,0.5,0),Vector3(0.24,0.3,0.04),glow,"cone",Vector3(PI/2,ang,0))
	if arrows==[3,2,1]: bp(c,r,Vector3(0,0.5,0.6),Vector3(0.24,0.3,0.04),glow,"cone",Vector3(PI/2,0,0))

func station(c,r,belts,b):
	var tone = w.TONES[b.role]
	belt_frame(c,r,belts)
	for s in [-1,1]:
		bp(c,r,Vector3(s*0.62,0.95,0),Vector3(0.1,1.0,0.12),"526779")
		bp(c,r,Vector3(s*0.56,0.95,0),Vector3(0.02,0.9,0.03),"54ebde")
	bp(c,r,Vector3(0,1.47,0),Vector3(1.36,0.14,0.2),"526779","rounded")
	bp(c,r,Vector3(0,1.39,0),Vector3(1.1,0.02,0.12),"9f91ff")
	bp(c,r,Vector3(0.72,0.5,0.0),Vector3(0.22,1.0,1.0),tone,"rounded")
	bp(c,r,Vector3(0.72,1.02,0.0),Vector3(0.3,0.05,1.05),"d8ded9","rounded")
	bp(c,r,Vector3(0.74,1.3,0.0),Vector3(0.04,0.42,0.7),"344657","rounded",Vector3(0,0,0.2))
	bp(c,r,Vector3(0.72,1.3,0.0),Vector3(0.02,0.36,0.62),"54ebde","rounded",Vector3(0,0,0.2))

# ---------- simulation ----------
func accepts(b,move):
	var f = FWD[b.rot]
	match b.type:
		"inbox": return false
		"outbox": return true
		"splitter": return move==f
		_: return move!=-f

func outs(b):
	var r = b.rot
	if b.type=="splitter": return [FWD[(r+3)%4],FWD[r],FWD[(r+1)%4]]
	return [FWD[r]]

func can_take(c,move):
	var nb = blocks.get(c)
	return nb!=null and nb.item==null and accepts(nb,move)

func update(dt):
	crane_t += dt
	crane.position.z = (IN_MIN.z+IN_MAX.z)*0.5+sin(crane_t*0.12)*9.0
	hoist.position.x = sin(crane_t*0.21)*12.0
	for c in blocks:
		var b = blocks[c]
		if b.type=="inbox" and b.item==null:
			b.timer += dt
			if b.timer>=2.4 and items.size()<MAX_ITEMS:
				b.timer = 0.0
				var it = {"cell":c,"in":FWD[b.rot],"out":FWD[b.rot],"t":0.5,"color":Color("dfe8ee"),"stamps":[],"worked":false}
				b.item = it
				items.append(it)
				received += 1
	for it in items.duplicate():
		var b = blocks.get(it.cell)
		if b==null or not is_same(b.item,it):
			items.erase(it)
			continue
		if b.type=="station":
			if it.t<0.5: it.t = minf(0.5,it.t+dt*SPEED)
			elif not it.worked:
				var staffed = b.get("worker",-1)>=0 and w.agents[b.worker].get("works_ready",false)
				b.timer += dt
				if b.timer>=(2.6 if staffed else 8.0):
					b.timer = 0.0
					it.worked = true
					it.stamps.append(b.role)
					it.color = Color(w.TONES[b.role]).lightened(0.15)
					b.done = b.get("done",0)+1
			else: advance(it,b,dt)
		elif b.type=="outbox":
			it.t += dt*SPEED
			if it.t>=0.5:
				b.item = null
				items.erase(it)
				delivered += 1
				b.done = b.get("done",0)+1
				ship_batch += 1
				if ship_batch>=5:
					ship_batch = 0
					var route = " -> ".join(PackedStringArray(it.stamps.map(func(k): return w.ROLES[k]))) if not it.stamps.is_empty() else "unprocessed"
					w.log_event("The Works shipped 5 tasks (last route: %s)." % route)
		else: advance(it,b,dt)
	draw_items()
	refresh_labels()

func advance(it,b,dt):
	var was = it.t
	it.t = minf(1.0,it.t+dt*SPEED)
	if was<0.5 and it.t>=0.5:
		it.out = pick_out(b,it.cell)
	if it.t>=1.0:
		var o = it.out
		if not can_take(it.cell+o,o):
			o = pick_out(b,it.cell,true)
		if o!=null and can_take(it.cell+o,o):
			b.item = null
			var nb = blocks[it.cell+o]
			nb.item = it
			nb.timer = 0.0 if nb.type=="station" else nb.timer
			it.cell = it.cell+o
			it["in"] = o
			it.t = 0.0
			it.worked = false
			it.out = outs(nb)[0] if nb.type!="splitter" else o

func pick_out(b,c,must=false):
	var options = outs(b)
	if options.size()==1: return options[0] if (not must or can_take(c+options[0],options[0])) else null
	var start = b.get("toggle",0)
	for k in options.size():
		var o = options[(start+k)%options.size()]
		if can_take(c+o,o):
			b.toggle = (start+k+1)%options.size()
			return o
	return null if must else options[start%options.size()]

func item_pos(it):
	var c = center(it.cell)
	var y = ITEM_Y
	if it.t<0.5: return c-v3(it["in"])*CELL*(0.5-it.t)+Vector3.UP*y
	var o = it.out if it.out!=null else it["in"]
	return c+v3(o)*CELL*(it.t-0.5)+Vector3.UP*y

func draw_items():
	var n = mini(items.size(),MAX_ITEMS)
	item_mm.visible_instance_count = n
	var t = Time.get_ticks_msec()*0.001
	for i in n:
		var it = items[i]
		var s = 0.3+0.035*it.stamps.size()
		var basis = Basis(Vector3.UP,t*1.5+i).scaled_local(Vector3.ONE*s)
		var p = item_pos(it)
		var b = blocks.get(it.cell)
		if b and b.type=="station" and it.t>=0.5 and not it.worked: p.y += 0.12+0.05*sin(t*8.0)
		item_mm.set_instance_transform(i,Transform3D(basis,p))
		item_mm.set_instance_color(i,it.color)

func refresh_labels():
	if Engine.get_process_frames()%10!=0: return
	var staffed = 0
	var stations = 0
	for c in blocks:
		var b = blocks[c]
		if b.type=="station":
			stations += 1
			var who = b.get("worker",-1)
			if who>=0: staffed += 1
			var busy = b.item!=null and b.item.t>=0.5 and not b.item.worked
			b.label.text = "%s  STATION\n%s  ·  %s" % [w.ROLES[b.role].to_upper(),w.NAMES[who] if who>=0 else "UNSTAFFED","WORKING" if busy else "IDLE"]
			b.label.modulate = Color(w.TONES[b.role]).lightened(0.35)*1.3 if who>=0 else Color(1.6,0.7,0.4)
		elif b.type=="inbox":
			b.label.text = "INBOX\nqueued %d" % received

			b.label.modulate = Color(0.5,1.6,1.5)
		elif b.type=="outbox":
			b.label.text = "OUTBOX\nshipped %d" % b.get("done",0)

			b.label.modulate = Color(1.7,1.1,0.55)
	board.text = "TASKS IN %d     SHIPPED %d     IN FLIGHT %d     STATIONS %d / %d STAFFED" % [received,delivered,items.size(),staffed,stations]

# ---------- staffing ----------
func worker_spot(c,r):
	return center(c)+Vector3(0.98,0,0).rotated(Vector3.UP,yaw(r))

func assign():
	var free = w.agents.filter(func(a): return a.get("works")==null and a.get("leisure","")=="" and not a.get("break_ready",false))
	for c in blocks:
		var b = blocks[c]
		if b.type!="station": continue
		if b.get("worker",-1)>=0: continue
		if free.is_empty(): continue
		var a = free.pop_back()
		b.worker = a.id
		a.works = c
		a.works_ready = true
		a.at_desk = false
		a.walk = false
		a.heading = ""
		a.path.clear()
		w.log_event("%s beamed to the Works to run the %s station." % [w.NAMES[a.id],w.ROLES[b.role]])

func release(b):
	var who = b.get("worker",-1)
	b.worker = -1
	if who<0: return
	var a = w.agents[who]
	a.works = null
	a.works_ready = false
	a.node.position = w.entrance(a.place)+Vector3(w.stand_offset(a.id),0,0)
	a.wait = 5.0
	a.wait_total = 5.0
	w.log_event("%s beamed back from the Works to %s." % [w.NAMES[a.id],w.PLACES[a.place]])

func pose_worker(a,dt):
	var b = blocks.get(a.works)
	if b==null: return
	var spot = worker_spot(a.works,b.rot)
	a.node.position = spot+Vector3(0,0.06,0)
	a.node.rotation.y = yaw(b.rot)-PI/2
	var busy = b.item!=null and b.item.t>=0.5 and not b.item.worked
	a.person.pose(false,(0.85+0.2*sin(a.phase*3.0)) if busy else 0.2,dt)

# ---------- building tool ----------
func aim(cam):
	var o = cam.global_position
	var d = -cam.global_basis.z
	if d.y>-0.05: return null
	var p = o+d*(-o.y/d.y)
	if o.distance_to(p)>14: return null
	var c = cell_at(p)
	return c if in_grid(c) else null

func update_ghost(cam,player):
	hover = aim(cam) if build_mode else null
	ghost.visible = hover!=null
	if hover==null: return
	ghost.position = center(hover)
	ghost.rotation.y = yaw(rot)
	var ok = not blocks.has(hover) and cell_at(player)!=hover
	ghost_mat.albedo_color = Color(0.3,1,0.95,0.35) if ok else Color(1,0.35,0.3,0.35)

func place(player):
	if hover==null or blocks.has(hover) or cell_at(player)==hover: return false
	blocks[hover] = {"type":TYPES[tool],"rot":rot,"role":0,"item":null,"timer":0.0,"worker":-1}
	rebuild()
	assign()
	save_layout()
	return true

func remove():
	if hover==null or not blocks.has(hover): return false
	var b = blocks[hover]
	if b.item: items.erase(b.item)
	release(b)
	blocks.erase(hover)
	rebuild()
	save_layout()
	return true

func cycle_role():
	if hover==null or not blocks.has(hover) or blocks[hover].type!="station": return false
	blocks[hover].role = (blocks[hover].role+1)%6
	rebuild()
	save_layout()
	return true

# ---------- persistence ----------
func save_layout():
	var out = []
	for c in blocks:
		var b = blocks[c]
		out.append({"x":c.x,"z":c.y,"type":b.type,"rot":b.rot,"role":b.role})
	var f = FileAccess.open(SAVE_PATH,FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(out))

func load_layout():
	blocks.clear()
	var data = null
	if FileAccess.file_exists(SAVE_PATH):
		data = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(data)!=TYPE_ARRAY: data = starter()
	for e in data:
		if not (e.type in TYPES): continue
		var c = Vector2i(int(e.x),int(e.z))
		if in_grid(c): blocks[c] = {"type":e.type,"rot":int(e.rot)%4,"role":int(e.get("role",0))%6,"item":null,"timer":0.0,"worker":-1}

# Demo line: inbox -> splitter -> three parallel stations -> merger -> QA station -> outbox.
func starter():
	var L = []
	var add = func(x,z,t,r,role=0): L.append({"x":x,"z":z,"type":t,"rot":r,"role":role})
	add.call(2,8,"inbox",1)
	for x in [3,4,5]: add.call(x,8,"belt",1)
	add.call(6,8,"splitter",1)
	add.call(6,9,"belt",0); add.call(6,10,"belt",0); add.call(6,11,"belt",1); add.call(7,11,"belt",1)
	add.call(8,11,"station",1,3)
	add.call(9,11,"belt",1); add.call(10,11,"belt",1); add.call(11,11,"belt",2); add.call(11,10,"belt",2); add.call(11,9,"belt",2)
	add.call(7,8,"belt",1)
	add.call(8,8,"station",1,1)
	add.call(9,8,"belt",1); add.call(10,8,"belt",1)
	add.call(6,7,"belt",2); add.call(6,6,"belt",2); add.call(6,5,"belt",1); add.call(7,5,"belt",1)
	add.call(8,5,"station",1,2)
	add.call(9,5,"belt",1); add.call(10,5,"belt",1); add.call(11,5,"belt",0); add.call(11,6,"belt",0); add.call(11,7,"belt",0)
	add.call(11,8,"merger",1)
	add.call(12,8,"belt",1); add.call(13,8,"belt",1)
	add.call(14,8,"station",1,5)
	for x in [15,16,17]: add.call(x,8,"belt",1)
	add.call(18,8,"outbox",1)
	return L
