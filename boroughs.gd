extends RefCounted

const NAMES = ["Meridian Quay","Glass Gardens","Relay Heights","Lantern Ward"]
const CENTRES = [Vector3(36,0,2),Vector3(-45,0,1),Vector3(8,0,-35),Vector3(-10,0,35)]
const LOCAL_NAMES = ["Miko","Sora","Kit","Rae","Wren","Tali","Yuna","Noor","Orin","Lux","Ari","Sol"]
const LOCAL_GREETINGS = ["Along the quay,", "From this promenade,", "Across the waterfront,", "By the gardens,", "From the garden path,", "Near these gardens,", "Along the northern road,", "Under the railway,", "From Relay Heights,", "Along Lantern Ward,", "From the south road,", "Near the southern gate,"]
var locals = []
var w
var fort
var road_material
var train
var minutes = 0.0
var trees = []

func local_line(index,visited):
	var origin = locals[index].node.position
	var nearest = -1
	var best = INF
	for i in w.PLACES.size():
		if visited.has(i): continue
		var distance = origin.distance_squared_to(w.entrance(i))
		if distance<best:
			best = distance
			nearest = i
	if nearest<0: return "You've found every workplace. The atlas can help you revisit them."
	var delta = w.entrance(nearest)-origin
	var direction = ("east" if delta.x>0 else "west") if abs(delta.x)>abs(delta.z) else ("south" if delta.z>0 else "north")
	return LOCAL_GREETINGS[index%LOCAL_GREETINGS.size()]+" "+w.PLACES[nearest]+" is "+direction+" of here. Look for it on your atlas."

func build(world,f):
	w = world
	fort = f
	road_material = StandardMaterial3D.new()
	road_material.albedo_texture = w.surfaces.texture("quaystone.jpg")
	road_material.albedo_color = Color("b0b8ae")
	road_material.uv1_scale = Vector3.ONE*0.40
	road_material.uv1_world_triplanar = true
	road_material.uv1_triplanar = true
	road_material.roughness = 0.83
	road_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	# Ring road and four routes through the original fortress.
	for x in [-63,-34,34,61]: street(x,0,3.5,96)
	for z in [-42,-27,0,28,44]:
		if z==-27:  # split around the Hall of Orchestration
			street(-40.75,z,53.5,3.65)
			street(28.75,z,29.5,3.65)
		else: street(-12,z,111,3.65)
		street(59,z,15,3.65)
	street(8,-38.5,3.2,16)
	street(19,-24.5,3.6,6.2)  # north gate connector
	street(5.15,43,3.2,23)
	for x in [-72,72]:
		outer_wall(x,0,1.5,104)
		for z in [-52,-26,0,26,52]: bastion(x,z)
	for z in [-52,52]:
		for r in [[-34.5,75.0],[40.5,63.0]]:
			outer_wall(r[0],z,r[1],1.5)
		for x in [-40,2,8,39]: bastion(x,z)
	# Waterfront promenades and six real pedestrian crossings.
	var water = PlaneMesh.new()
	water.size = Vector2(8.0,92.0)
	var basin = MeshInstance3D.new()
	basin.mesh = water
	var shader = Shader.new()
	shader.code = """
shader_type spatial;
uniform sampler2D sky_image : source_color, filter_linear_mipmap, repeat_enable;
varying vec2 surface_pos;
void vertex(){surface_pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;}
void fragment(){
	vec2 p=surface_pos;
	float a=sin(p.x*6.7+p.y*2.1+TIME*1.3)+0.42*sin(p.x*14.2-p.y*6.0+TIME*1.52);
	float b=sin(p.y*8.4-p.x*1.64-TIME*1.26)+0.40*sin(p.y*16.0+p.x*4.0-TIME*.8);
	vec3 view_world=normalize((INV_VIEW_MATRIX*vec4(VIEW,0.)).xyz);
	vec3 n=normalize(vec3(a*.011,1.,b*.016));
	vec3 refl=reflect(-view_world,n);
	vec2 proj=vec2(atan(refl.x,refl.z)/6.283185+0.5,acos(clamp(refl.y,-1.,1.))/3.14159);
	float fres=pow(1.-clamp(dot(n,view_world),0.,1.),5.);
	vec3 reflected=textureLod(sky_image,proj,4.5).rgb;
	ALBEDO=mix(vec3(.017,.095,.088),vec3(.026,.14,.13),0.5+0.5*sin(p.y*.42));
	EMISSION=reflected*(0.025+0.23*fres);
	NORMAL_MAP=vec3(.5+.008*a,.5+.010*b,1.);
	ROUGHNESS=.14;METALLIC=.25;SPECULAR=.6;
}"""
	basin.material_override = ShaderMaterial.new()
	basin.material_override.shader = shader
	basin.material_override.set_shader_parameter("sky_image",w.surfaces.texture("sky.jpg"))
	basin.position = Vector3(48,0.104,0)
	w.add_child(basin)
	for x in [43.5,52.5]:
		street(x,0,3.1,93)
		for z in range(-45,46):
			if near_bridge(z): continue
			w.b(x,0.24,z,0.31,0.45,1.02,"afbfc3")
			if z%2==0: w.b(x,0.59,z,0.065,0.74,0.065,"475b70")
			w.b(x,0.89,z,0.085,0.065,1.02,"77929e")
	for segment in [[-46,-44],[-40,-29],[-25,-15],[-11,-2],[2,12],[16,26],[30,42]]:
		fort.block(Vector3(48,0.55,(segment[0]+segment[1])*0.5),Vector3(8.2,1.1,segment[1]-segment[0]))
	for z in [-42,-27,-13,0,14,28,44]:
		w.b(48,0.105,z,9.8,0.16,3.4,"97a5a3")
		for side in [-1,1]:
			w.b(48,0.64,z+side*1.57,9.4,0.08,0.08,"94afb7")
			for j in 8: w.b(44+j*1.12,0.38,z+side*1.57,0.052,0.64,0.052,"77929e")
	for z in [-34,-19,-7,8,21,36]:
		residence(63,z,4.3,3.5,7.1+posmod(z,5),0)
		if abs(z)>9 and z!=-19: residence(37,z,3.5,3.4,4.1+posmod(z,4),1)
	# Gardens, open colonnades and branching conservatory shells.
	for z in [-33,-12,15,34]:
		dome(-49,z,5.7,3.4)
		residence(-65,z,3.8,3.6,4.4,2)
	for z in [-19,6,23]:
		residence(-38,z,3.8,3.4,5.4,2)
	for x in [-57,-23,-8,21,39,58]:
		residence(x,-36,4.1,3.55,11.8+posmod(x,8),1)
	for x in [-57,-39,-25,-12,16,31,64]:
		residence(x,36,3.85,3.12,5.7+posmod(x,4)*0.74,3)
	for x in [-51,-35,-18,19,37,65]:
		dome(x,48,2.5,1.9)
	for j in 4: arch(38.5,3.9+j*2.45,3.45,4.2)
	for z in [-23,-9,9,23]:
		arch(-53,z,3.0,3.5)
	spire(37,-19)
	make_transit()
	# Clear planting and pedestrian lanes remain between the blocks.
	for z in range(-39,42,7):
		for x in [-56,-30,30,55]:
			plant(x,z,3.1+fposmod(x+z,1.3))
	for z in [-47,-31,31,47]:
		for x in range(-60,62,11):
			if abs(x-5)>3 and abs(x-48)>7: plant(x,z,3.7)
	promenade()
	for k in 4:
		var p = CENTRES[k]
		signpost(p.x-2.8,p.z+1.25,k)
	# Each pair of end points follows a real promenade, away from doors and water.
	var walks = [[34,-24,34,24],[42.6,-20,42.6,26],[54,-37,54,31],[-34,-20,-34,25],[-56.8,-23,-56.8,27],[-63,-8,-63,8],[-60,-27,-16,-27],[-10,-42,30,-42],[8,-47,8,-31],[-25,28,25,28],[-52,43.0,23,43.0],[29,44,41,44]]
	for i in walks.size(): walker(i,walks[i])
	w.groves.grow(w)

func near_bridge(z):
	for cross in [-42,-27,-13,0,14,28,44]:
		if abs(z-cross)<=2: return true
	return false

func street(x,z,width,length):
	var tile = MeshInstance3D.new()
	var plane = PlaneMesh.new()
	plane.size = Vector2(width,length)
	tile.mesh = plane
	tile.material_override = road_material
	tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(tile)
	tile.position = Vector3(x,0.038,z)

func outer_wall(x,z,width,depth):
	w.b(x,0.5,z,width+0.2,1.0,depth+0.2,"4d6572")
	w.b(x,1.6,z,width,2.4,depth,"6d8384")
	w.b(x,2.82,z,width+0.14,0.19,depth+0.14,"afbfc3")
	w.b(x,2.93,z,width+0.16,0.03,depth+0.16,"54ebde")
	fort.block(Vector3(x,1.4,z),Vector3(width,2.8,depth))

func bastion(x,z):
	w.piece(Vector3(x,2.1,z),Vector3(3.55,4.2,3.55),"99978e","smooth")
	w.piece(Vector3(x,4.23,z),Vector3(3.78,0.26,3.78),"afbfc3","smooth")
	w.piece(Vector3(x,4.61,z),Vector3(2.85,0.61,2.85),"344e63","smooth")
	fort.block(Vector3(x,2,z),Vector3(2.7,4,2.7))

func residence(x,z,rx,rz,h,kind):
	var palette = ["647b83","677787","8a9582","ba967d"]
	var trim = ["54ebde","9f91ff","a2bea7","ffab73"][kind]
	var floors = maxi(2,roundi(h/2.35))
	var step = h/floors
	for j in floors:
		var shift = (0.09 if kind%2==0 else -0.16)*j
		var factor = 1.0-j*0.042
		var xx = x+shift
		var y = j*step
		w.piece(Vector3(xx,y+step*0.49,z),Vector3(rx*2*factor,step,rz*2*factor),palette[kind],"smooth")
		w.piece(Vector3(xx,y+step*0.59,z),Vector3(rx*2*factor+0.08,step*0.58,rz*2*factor+0.08),"344e63","smooth")
		w.piece(Vector3(xx,y+step*0.97,z),Vector3(rx*2*factor+0.79,0.26,rz*2*factor+0.79),"d8ded9","smooth")
		w.piece(Vector3(xx,y+step*0.89,z),Vector3(rx*2*factor+0.54,0.055,rz*2*factor+0.54),trim,"smooth")
		for n in 14:
			var a = n*TAU/14+j*0.045
			w.piece(Vector3(xx+cos(a)*(rx*factor+0.075),y+step*0.56,z+sin(a)*(rz*factor+0.075)),Vector3(0.09,step*0.74,0.095),"adc3c7","cyl")
	w.piece(Vector3(x,h+0.51,z),Vector3(rx*1.28,1.03,rz*1.23),"688695","ball")
	round_block(x,z,rx,rz,h)
	# Recessed door and a cantilevered canopy on the promenade side.
	w.b(x,1.08,z+rz,1.16,2.1,0.20,"344657")
	w.piece(Vector3(x,2.25,z+rz+0.27),Vector3(2.37,0.17,1.56),palette[kind],"smooth")

func round_block(x,z,rx,rz,h):
	var shape = ConvexPolygonShape3D.new()
	var points = PackedVector3Array()
	for j in 16:
		var a = TAU*j/16
		for y in [0,h]: points.append(Vector3(rx*cos(a),y,rz*sin(a)))
	shape.points = points
	var col = CollisionShape3D.new()
	col.shape = shape
	fort.terrain.add_child(col)
	col.position = Vector3(x,0,z)

func arch(x,z,r,h):
	for j in 14:
		var a = PI*j/14
		var b = PI*(j+1)/14
		var p = Vector3(x+cos(a)*r,0.14+h*sin(a),z)
		var q = Vector3(x+cos(b)*r,0.14+h*sin(b),z)
		var dir = q-p
		w.piece((p+q)*0.5,Vector3(0.17,dir.length()+0.075,0.34),"b8c7c6","cyl",Quaternion(Vector3.UP,dir.normalized()).get_euler())
	for sign_x in [-1,1]: fort.block(Vector3(x+sign_x*r,0.75,z),Vector3(0.29,1.5,0.39))

func dome(x,z,r,h):
	w.piece(Vector3(x,0.24,z),Vector3(r*2+0.4,0.48,r*1.52+0.44),"afbfc3","smooth")
	w.piece(Vector3(x,0.48,z),Vector3(r*2,h*2,r*1.52),"405f72","dome")
	for k in 7:
		var a = k*PI/7
		for j in 12:
			var b = j*PI/12
			var c = (j+1)*PI/12
			var p = Vector3(x+cos(a)*cos(b)*r,0.50+sin(b)*h,z+sin(a)*cos(b)*r*0.76)
			var q = Vector3(x+cos(a)*cos(c)*r,0.50+sin(c)*h,z+sin(a)*cos(c)*r*0.76)
			var dir = q-p
			w.piece((p+q)*0.5,Vector3(0.085,dir.length()+0.04,0.085),"b7c5c7","cyl",Quaternion(Vector3.UP,dir.normalized()).get_euler())
	round_block(x,z,r,r*0.76,h)

func plant(x,z,h):
	w.groves.put(x,z,h)
	fort.block(Vector3(x,h*0.29,z),Vector3(0.24,h*0.58,0.24))

func signpost(x,z,k):
	w.b(x,1.28,z,0.14,2.56,0.14,"475b70")
	w.b(x,2.44,z,2.78,0.53,0.15,"344657")
	fort.sign_text(NAMES[k],Vector3(x,2.43,z+0.086),0.008)
	fort.sign_text(NAMES[k],Vector3(x,2.43,z-0.086),0.008)
	w.get_child(-1).rotation.y = PI

func make_transit():
	w.b(0,6.2,-30.1,123,0.22,1.66,"77929e")
	for x in range(-60,61,10):
		w.piece(Vector3(x,3.10,-30.1),Vector3(0.58,6.2,0.58),"97a5a3","smooth")
		fort.block(Vector3(x,3.1,-30.1),Vector3(0.5,6.2,0.5))
	train = Node3D.new()
	w.add_child(train)
	for j in 3:
		w.limb(train,Vector3(j*2.07,0,0),Vector3(2.28,1.23,1.40),"d8ded9","ball")
		w.limb(train,Vector3(j*2.07,0.13,0),Vector3(2.24,0.65,1.44),"344e63","ball")
	train.position = Vector3(0,6.96,-30.1)

func walker(i,line):
	var n = Node3D.new()
	w.add_child(n)
	var avatar = preload("res://robot.gd").new().dress(n,1.60+0.035*(i%4),["d9d2bf","a7c4cf","e8bca6","bccec4"][i%4],i*.13)
	locals.append({"node":n,"avatar":avatar,"start":Vector3(line[0],0.11,line[1]),"end":Vector3(line[2],0.11,line[3]),"phase":i*0.093,"name":LOCAL_NAMES[i]})
	place_local(locals[-1],0)

func place_local(a,dt):
	var length = a.start.distance_to(a.end)
	a.phase = fposmod(a.phase+dt*(1.04/(2*length)),1.0)
	var t = 1-abs(a.phase*2-1)
	a.node.position = a.start.lerp(a.end,t)
	var dir = (a.end-a.start)*(1 if a.phase<0.5 else -1)
	a.node.rotation.y = atan2(dir.x,dir.z)
	a.avatar.pose(true,0,dt)

func tick(dt):
	minutes += dt
	train.position.x = -2+sin(minutes*0.052)*56
	for a in locals: place_local(a,dt)


func promenade():
	for x in [41.8,55.9]:
		for z in range(-37,41,7):
			var dir = -1 if x>50 else 1
			w.piece(Vector3(x,1.42,z),Vector3(0.10,2.84,0.10),"475b70","smooth")
			var arm = Vector3(dir*0.46,0.28,0)
			w.piece(Vector3(x,2.84,z)+arm*0.5,Vector3(0.085,arm.length(),0.09),"475b70","smooth",Quaternion(Vector3.UP,arm.normalized()).get_euler())
			w.piece(Vector3(x+dir*0.48,3.1,z),Vector3(0.37,0.10,0.26),"b7c5c7","ball")
			w.piece(Vector3(x+dir*0.48,3.06,z),Vector3(0.28,0.04,0.20),"ffe6a4","ball")
			fort.block(Vector3(x,1.25,z),Vector3(.12,2.5,.12))
	for z in [-22,-7,9,25,39]:
		var x = 57.2
		w.piece(Vector3(x,0.25,z),Vector3(1.08,0.48,3.44),"b7c5c7","rounded")
		for k in 7: w.piece(Vector3(x+0.05*sin(k),0.61,z-1.37+k*.45),Vector3(0.76,0.71,0.70),"769568","ball")
		for k in 5: w.b(x-0.71,0.49,z+(k-2)*0.52,0.50,0.12,0.49,"ad865b")
		fort.block(Vector3(x-0.16,0.25,z),Vector3(1.4,0.5,3.4))
	for z in [-17,18]:
		var x = 33
		w.piece(Vector3(x,1.1,z),Vector3(2.54,2.2,1.88),"58747b","rounded")
		w.piece(Vector3(x,1.39,z+0.94),Vector3(2.10,0.83,0.10),"344e63","rounded")
		w.piece(Vector3(x,2.23,z),Vector3(3.31,0.19,2.87),"d8ded9","rounded")
		w.b(x,1.0,z+1.1,2.36,0.10,0.72,"ad865b")
		fort.block(Vector3(x,1.15,z),Vector3(2.54,2.30,1.94))
		for k in 3:
			var xx = x+(k-1)*0.73
			w.piece(Vector3(xx,0.31,z+1.78),Vector3(0.10,0.62,0.10),"475b70","smooth")
			w.piece(Vector3(xx,0.65,z+1.78),Vector3(0.42,0.10,0.42),"a37c53","smooth")


func spire(x,z):
	# A tapered, twisting observation tower anchors the canal from each bridge.
	var levels = 16
	for j in levels:
		var t = j/float(levels)
		var angle = t*1.34
		var rx = 4.3*(1.0-0.60*t)
		var rz = 2.85*(1.0-0.62*t)
		var center = Vector3(x+1.0*t,j*1.44+0.71,z-0.6*t)
		w.piece(center,Vector3(rx*2,1.43,rz*2),"344e63","smooth",Vector3(0,angle,0))
		w.piece(center+Vector3.UP*.68,Vector3(rx*2+.27,.14,rz*2+.27),"afbfc3","smooth",Vector3(0,angle,0))
		for k in 12:
			var a = k*TAU/12
			var step = Vector3(rx*cos(a),0,rz*sin(a)).rotated(Vector3.UP,angle)
			var step2 = Vector3((rx-.15)*cos(a),1.44,(rz-.09)*sin(a)).rotated(Vector3.UP,angle+1.34/16)
			var dir = step2-step
			w.piece(center-Vector3.UP*.71+(step+step2)*.5,Vector3(.12,dir.length()+.08,.13),"b7c5c7","cyl",Quaternion(Vector3.UP,dir.normalized()).get_euler())
	w.piece(Vector3(x+.94,23.48,z-.55),Vector3(3.5,1.46,2.34),"b7c5c7","ball",Vector3(0,1.34,0))
	w.piece(Vector3(x+1,24.8,z-.6),Vector3(.11,2.55,.11),"54ebde","smooth")
	round_block(x,z,4.3,2.85,22.3)
