extends Node3D
## Friendly hover service droid (original design). Interface: dress(parent,height,tint,offset) -> self,
## pose(moving,effort,delta), hand/chest sockets.
## Geometry for each moving part group is merged once and shared by every robot; per-robot colour comes
## from shared tinted materials, so ~28 draw calls per robot despite ~120 parts.
const EYES = ["5ef2ff","7dffb2","ffc65e","b49bff"]
static var groups = {}      # group -> {material key -> ArrayMesh}
static var materials = {}
var hand: Node3D
var chest: Node3D
var rig = Node3D.new()
var head: Node3D
var tip: Node3D
var shoulders = []
var elbows = []
var seed = 0.0
var lean = 0.0
var swing = 0.0

const PAINT = """
shader_type spatial;
uniform vec3 base : source_color = vec3(0.92,0.93,0.94);
uniform float tint_mix = 0.3;
uniform float metal = 0.25;
uniform float rough = 0.26;
uniform float coat = 0.7;
uniform float wear = 1.0;
uniform vec3 panel = vec3(5.5,7.5,5.5);
uniform vec3 tint : source_color = vec3(1.0);
varying vec3 lp;
varying vec3 ln;
float hash(vec3 p){p=fract(p*0.3183099+0.1);p*=17.0;return fract(p.x*p.y*p.z*(p.x+p.y+p.z));}
float noise(vec3 x){vec3 i=floor(x);vec3 f=fract(x);f=f*f*(3.0-2.0*f);
	return mix(mix(mix(hash(i),hash(i+vec3(1,0,0)),f.x),mix(hash(i+vec3(0,1,0)),hash(i+vec3(1,1,0)),f.x),f.y),
		mix(mix(hash(i+vec3(0,0,1)),hash(i+vec3(1,0,1)),f.x),mix(hash(i+vec3(0,1,1)),hash(i+vec3(1,1,1)),f.x),f.y),f.z);}
void vertex(){ lp = VERTEX; ln = NORMAL; }
void fragment(){
	// Staggered panel grid projected along the dominant normal axis -> engraved seams.
	vec3 cell = lp*panel;
	cell.xz += floor(cell.y)*0.37;
	vec3 g = abs(fract(cell)-0.5);
	vec3 w = pow(abs(ln),vec3(4.0)); w /= (w.x+w.y+w.z);
	float e = 0.478;
	float seam = dot(w,vec3(max(smoothstep(e,0.5,g.y),smoothstep(e,0.5,g.z)),
		max(smoothstep(e,0.5,g.x),smoothstep(e,0.5,g.z)),
		max(smoothstep(e,0.5,g.x),smoothstep(e,0.5,g.y))));
	// Rivet dots near panel corners.
	vec3 c = fract(cell)-0.5;
	float rivet = dot(w,vec3(step(length(abs(c.yz)-0.4),0.035),step(length(abs(c.xz)-0.4),0.035),step(length(abs(c.xy)-0.4),0.035)))*step(0.6,hash(floor(cell)));
	float n = noise(lp*14.0)*0.6+noise(lp*43.0)*0.4;
	float dirt = (smoothstep(0.58,0.92,n)+smoothstep(0.7,0.25,lp.y)*0.3)*wear;
	float scratch = smoothstep(0.83,0.9,noise(lp*vec3(110.0,7.0,110.0)))*wear;
	vec3 col = mix(base,tint,tint_mix);
	col *= 1.0-seam*0.6;
	col = mix(col,col*0.5,clamp(dirt,0.0,1.0)*0.55);
	col = mix(col,vec3(0.8),scratch*0.45);
	col *= 1.0-rivet*0.25;
	ALBEDO = col;
	METALLIC = clamp(metal+scratch*0.5+rivet*0.4,0.0,1.0);
	ROUGHNESS = clamp(rough+dirt*0.35+seam*0.3-scratch*0.1,0.04,1.0);
	CLEARCOAT = coat*(1.0-clamp(dirt,0.0,1.0));
	CLEARCOAT_ROUGHNESS = 0.08;
	float h = -seam+rivet*0.6+noise(lp*70.0)*0.06;
	vec3 dpdx = dFdx(VERTEX); vec3 dpdy = dFdy(VERTEX);
	vec3 r1 = cross(dpdy,NORMAL); vec3 r2 = cross(NORMAL,dpdx);
	float det = dot(dpdx,r1);
	vec3 grad = sign(det)*(dFdx(h)*r1+dFdy(h)*r2);
	NORMAL = normalize(abs(det)*NORMAL-grad*0.0025);
}"""

const GLOW = """
shader_type spatial;
render_mode unshaded;
uniform vec3 eye : source_color = vec3(0.37,0.95,1.0);
uniform float power = 6.0;
void fragment(){ ALBEDO = eye*power; }"""

const BEAM = """
shader_type spatial;
render_mode unshaded,blend_add,cull_disabled,depth_draw_never,shadows_disabled;
uniform vec3 eye : source_color = vec3(0.37,0.95,1.0);
varying float along;
void vertex(){ along = VERTEX.y+0.5; }  // 0 at the narrow end under the pod, 1 at the wide end
void fragment(){
	float edge = pow(abs(dot(NORMAL,VIEW)),1.5);
	float flicker = 0.85+0.15*sin(TIME*31.0+UV.x*20.0);
	ALBEDO = eye*1.6;
	ALPHA = pow(1.0-along,2.0)*0.45*edge*flicker;
}"""

static func shader_mat(code,params):
	var m = ShaderMaterial.new()
	m.shader = Shader.new()
	m.shader.code = code
	for k in params: m.set_shader_parameter(k,params[k])
	return m

static func material(key):
	if materials.is_empty():
		materials["shell"] = shader_mat(PAINT,{})
		materials["accent"] = shader_mat(PAINT,{"base":Color("3a4048"),"tint_mix":0.75,"metal":0.55,"rough":0.3,"coat":0.4,"panel":Vector3(16,16,16)})
		materials["metal"] = shader_mat(PAINT,{"base":Color("272b31"),"tint_mix":0.0,"metal":0.88,"rough":0.32,"coat":0.0,"wear":0.6,"panel":Vector3(30,30,30)})
		materials["chrome"] = shader_mat(PAINT,{"base":Color("b8bec6"),"tint_mix":0.0,"metal":1.0,"rough":0.12,"coat":0.0,"wear":0.3,"panel":Vector3(60,60,60)})
		materials["glow"] = shader_mat(GLOW,{})
		materials["beam"] = shader_mat(BEAM,{})
		var glass = StandardMaterial3D.new()
		glass.albedo_color = Color("05070a")
		glass.metallic = 0.7
		glass.roughness = 0.03
		glass.clearcoat_enabled = true
		materials["glass"] = glass
	return materials[key]

static func colored_material(key, color):
	var base = material(key)
	var cache_key = key + ":" + color.to_html()
	if not materials.has(cache_key):
		var variant = base.duplicate()
		var parameter = "eye" if key in ["glow","beam"] else "tint"
		variant.set_shader_parameter(parameter,color)
		materials[cache_key] = variant
	return materials[cache_key]

static func shape(kind):
	var m
	match kind:
		"capsule": m = CapsuleMesh.new(); m.radius = 0.5; m.height = 2.0; m.radial_segments = 40; m.rings = 12
		"sphere": m = SphereMesh.new(); m.radius = 0.5; m.height = 1.0; m.radial_segments = 40; m.rings = 20
		"cyl": m = CylinderMesh.new(); m.top_radius = 0.5; m.bottom_radius = 0.5; m.height = 1.0; m.radial_segments = 32; m.rings = 1
		"cone": m = CylinderMesh.new(); m.top_radius = 0.5; m.bottom_radius = 0.2; m.height = 1.0; m.radial_segments = 40; m.rings = 3
		"ring": m = TorusMesh.new(); m.inner_radius = 0.4; m.outer_radius = 0.5; m.rings = 40; m.ring_segments = 10
		"box": m = BoxMesh.new()
	return m

# Geometry definition, in the local space of each moving group (robot is 1.6 m tall before scaling).
static func define():
	var tools = {}
	var meshes = {}
	var add = func(group,kind,mat,p,s=Vector3.ONE,rot=Vector3.ZERO):
		var key = group+"|"+mat
		if not tools.has(key):
			var st = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			tools[key] = st
		if not meshes.has(kind): meshes[kind] = shape(kind)
		tools[key].append_from(meshes[kind],0,Transform3D(Basis.from_euler(rot).scaled_local(s),p))
	# --- body (rig) ---
	add.call("rig","cone","metal",Vector3(0,0.42,0),Vector3(0.34,0.34,0.34))
	add.call("rig","ring","accent",Vector3(0,0.58,0),Vector3(0.36,0.25,0.36))
	add.call("rig","ring","glow",Vector3(0,0.255,0),Vector3(0.17,0.3,0.17))
	add.call("rig","ring","chrome",Vector3(0,0.3,0),Vector3(0.21,0.4,0.21))
	for k in 6:
		var a = k*TAU/6
		add.call("rig","box","accent",Vector3(cos(a)*0.13,0.43,sin(a)*0.13),Vector3(0.02,0.26,0.07),Vector3(0,-a,0.18))
	for k in 4:  # ribbed waist
		add.call("rig","cyl","metal",Vector3(0,0.64+k*0.045,0),Vector3(0.3-k*0.0,0.03,0.25))
	add.call("rig","capsule","shell",Vector3(0,1.0,0),Vector3(0.4,0.26,0.33))
	add.call("rig","capsule","accent",Vector3(0,1.07,0.07),Vector3(0.33,0.13,0.2))
	for k in 3: add.call("rig","sphere","glow",Vector3(-0.05+k*0.05,1.12,0.172),Vector3(0.022,0.022,0.012))
	add.call("rig","box","glow",Vector3(0,1.0,0.168),Vector3(0.12,0.012,0.01))
	for side in [-1,1]:
		for k in 5:  # side vents
			add.call("rig","box","metal",Vector3(side*0.19,0.92+k*0.035,0.0),Vector3(0.03,0.012,0.16))
		# back thrusters with glowing nozzles
		add.call("rig","capsule","accent",Vector3(side*0.08,1.03,-0.15),Vector3(0.09,0.07,0.09),Vector3(-0.15,0,0))
		add.call("rig","ring","glow",Vector3(side*0.08,0.9,-0.165),Vector3(0.06,0.2,0.06))
		# neck hydraulics
		add.call("rig","cyl","chrome",Vector3(side*0.06,1.31,-0.02),Vector3(0.016,0.16,0.016),Vector3(0,0,side*0.2))
	add.call("rig","cyl","metal",Vector3(0,1.25,0),Vector3(0.22,0.05,0.2))
	add.call("rig","ring","chrome",Vector3(0,1.275,0),Vector3(0.2,0.2,0.18))
	add.call("rig","cyl","metal",Vector3(0,1.32,0),Vector3(0.07,0.12,0.07))
	for k in 3: add.call("rig","ring","metal",Vector3(0,1.29+k*0.03,0),Vector3(0.08,0.2,0.08))
	# --- head ---
	add.call("head","sphere","shell",Vector3.ZERO,Vector3(0.3,0.24,0.315))
	add.call("head","sphere","glass",Vector3(0,0,0.07),Vector3(0.24,0.145,0.18))
	add.call("head","ring","chrome",Vector3(0,0,0.075),Vector3(0.25,0.15,0.19),Vector3(PI/2,0,0))
	add.call("head","capsule","accent",Vector3(0,0.115,-0.01),Vector3(0.035,0.1,0.035),Vector3(PI/2,0,0))
	for side in [-1,1]:
		add.call("head","sphere","glow",Vector3(side*0.045,0.012,0.152),Vector3(0.036,0.026,0.016))
		add.call("head","ring","metal",Vector3(side*0.045,0.012,0.15),Vector3(0.05,0.12,0.04),Vector3(PI/2,0,0))
		add.call("head","cyl","accent",Vector3(side*0.148,0,0),Vector3(0.11,0.035,0.11),Vector3(0,0,PI/2))
		add.call("head","ring","glow",Vector3(side*0.168,0,0),Vector3(0.075,0.25,0.075),Vector3(0,0,PI/2))
		add.call("head","cyl","chrome",Vector3(side*0.17,0,0),Vector3(0.035,0.012,0.035),Vector3(0,0,PI/2))
	add.call("head","cyl","metal",Vector3(0.07,0.18,-0.03),Vector3(0.018,0.22,0.018),Vector3(0,0,-0.2))
	add.call("head","cyl","accent",Vector3(0.05,0.11,-0.03),Vector3(0.04,0.03,0.04),Vector3(0,0,-0.2))
	add.call("tip","sphere","glow",Vector3.ZERO,Vector3.ONE*0.04)
	# --- arms ---
	for side in [-1,1]:
		var s = "L" if side==1 else "R"
		add.call("shoulder"+s,"sphere","metal",Vector3.ZERO,Vector3.ONE*0.12)
		add.call("shoulder"+s,"sphere","accent",Vector3(side*0.015,0.03,0),Vector3(0.17,0.12,0.17),Vector3(0,0,-side*0.35))
		for k in 3: add.call("shoulder"+s,"sphere","chrome",Vector3(side*(0.03+k*0.025),0.075-k*0.012,0.06),Vector3.ONE*0.014)
		add.call("shoulder"+s,"capsule","shell",Vector3(0,-0.15,0),Vector3(0.085,0.15,0.085))
		add.call("shoulder"+s,"cyl","chrome",Vector3(0,-0.17,-0.05),Vector3(0.014,0.2,0.014))
		add.call("shoulder"+s,"cyl","metal",Vector3(0,-0.24,-0.05),Vector3(0.024,0.07,0.024))
		add.call("elbow"+s,"sphere","metal",Vector3.ZERO,Vector3.ONE*0.085)
		add.call("elbow"+s,"cyl","metal",Vector3(0,-0.14,0),Vector3(0.05,0.24,0.05))
		add.call("elbow"+s,"capsule","accent",Vector3(0,-0.16,0.006),Vector3(0.078,0.07,0.072))
		add.call("elbow"+s,"ring","glow",Vector3(0,-0.1,0),Vector3(0.082,0.15,0.076))
		add.call("elbow"+s,"ring","chrome",Vector3(0,-0.265,0),Vector3(0.07,0.25,0.07))
		add.call("grip"+s,"sphere","shell",Vector3(0,-0.02,0),Vector3(0.075,0.07,0.06))
		for f in [-1,0,1]:
			var root = Vector3(f*0.022,-0.05,0.012*abs(f))
			var bend = Vector3(0.25,0,f*0.25)
			add.call("grip"+s,"capsule","metal",root,Vector3(0.016,0.016,0.016),bend)
			add.call("grip"+s,"capsule","metal",root+Vector3(f*0.007,-0.032,0.012),Vector3(0.014,0.014,0.014),bend+Vector3(0.45,0,0))
		add.call("grip"+s,"capsule","metal",Vector3(-side*0.035,-0.03,0.02),Vector3(0.016,0.016,0.016),Vector3(0.3,0,-side*0.9))
	for key in tools:
		var bits = key.split("|")
		if not groups.has(bits[0]): groups[bits[0]] = {}
		groups[bits[0]][bits[1]] = tools[key].commit()

func mount(node,group,tint,eye):
	for key in groups[group]:
		var mi = MeshInstance3D.new()
		mi.mesh = groups[group][key]
		mi.material_override = material(key)
		if key in ["shell","accent"]: mi.material_override = colored_material(key,tint)
		if key=="glow": mi.material_override = colored_material(key,eye)
		node.add_child(mi)

func dress(parent,height,tint,offset=0.0):
	parent.add_child(self)
	if groups.is_empty(): define()
	seed = offset*7.3
	var eye = Color(EYES[int(offset*100)%EYES.size()])
	var paint = Color(tint)
	add_child(rig)
	mount(rig,"rig",paint,eye)
	var beam = MeshInstance3D.new()
	beam.mesh = shape("cone")
	beam.mesh.cap_top = false
	beam.mesh.cap_bottom = false
	beam.scale = Vector3(0.3,0.26,0.3)
	beam.rotation.x = PI
	beam.position.y = 0.12
	beam.material_override = colored_material("beam",eye)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.add_child(beam)
	var light = OmniLight3D.new()
	light.light_color = eye
	light.light_energy = 0.9
	light.omni_range = 1.5
	light.position.y = 0.15
	rig.add_child(light)
	chest = Node3D.new()
	chest.position = Vector3(0,1.08,0.18)
	rig.add_child(chest)
	head = Node3D.new()
	head.position = Vector3(0,1.44,0)
	rig.add_child(head)
	mount(head,"head",paint,eye)
	tip = Node3D.new()
	tip.position = Vector3(0.093,0.29,-0.03)
	head.add_child(tip)
	mount(tip,"tip",paint,eye)
	for side in [-1,1]:
		var s = "L" if side==1 else "R"
		var shoulder = Node3D.new()
		shoulder.position = Vector3(side*0.25,1.15,0)
		rig.add_child(shoulder)
		mount(shoulder,"shoulder"+s,paint,eye)
		var elbow = Node3D.new()
		elbow.position = Vector3(0,-0.31,0)
		shoulder.add_child(elbow)
		mount(elbow,"elbow"+s,paint,eye)
		var grip = Node3D.new()
		grip.position = Vector3(0,-0.3,0)
		elbow.add_child(grip)
		mount(grip,"grip"+s,paint,eye)
		shoulders.append(shoulder)
		elbows.append(elbow)
		if side==1: hand = grip
	scale = Vector3.ONE*(height/1.6)
	pose(false,0,0)
	return self

func pose(moving,effort,delta):
	var t = Time.get_ticks_msec()*0.001+seed
	lean = move_toward(lean,0.14 if moving else 0.0,maxf(delta,0.016)*1.5)
	swing = move_toward(swing,1.0 if moving else 0.0,maxf(delta,0.016)*4.0)
	rig.position.y = 0.05+sin(t*2.1)*0.025
	rig.rotation.x = lean
	head.rotation.y = sin(t*0.37)*0.55*(1.0-swing)
	head.rotation.x = -lean*0.8+sin(t*0.53)*0.06
	tip.visible = fmod(t,2.4)>0.25
	for j in 2:
		var side = -1.0 if j==0 else 1.0
		var walk_arm = sin(t*5.5)*0.35*side*swing
		var work_arm = -(0.45+effort*0.7)*(1.0-swing)
		shoulders[j].rotation = Vector3(walk_arm+work_arm,0,side*(0.12+0.05*sin(t*1.3)))
		elbows[j].rotation.x = -(0.35+effort*0.5)*(1.0-swing)-0.25*swing
