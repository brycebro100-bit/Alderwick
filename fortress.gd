extends RefCounted

var w
var terrain = StaticBody3D.new()
var rng = RandomNumberGenerator.new()
const STONE = ["92918a","99978e","a6a196","8c8c85","98978e"]

func build(world):
	w = world
	rng.seed = 3019
	w.add_child(terrain)
	for obstacle in w.street_obstacles: block(obstacle[0],obstacle[1])
	block(Vector3(0,-0.455,0),Vector3(240,1,240))
	w.b(0,-0.12,0,240,0.12,240,"93a67c")
	w.b(0,-0.025,0,53,0.065,45,"8c9d90")
	w.b(5.15,0.013,26,3.25,0.055,38,"929fa5")
	w.b(0,0.015,13.2,47,0.055,2.15,"929fa5")
	w.b(-1,0.015,-13,45,0.055,2.35,"929fa5")
	for x in [-20.2,20.2]: w.b(x,0.015,0,2.0,0.055,38,"929fa5")
	for z in [-22,22]:
		for x in range(-26,26,2):
			if z==22 and x>=2 and x<8: continue
			# North side: the Hall of Orchestration fills |x|<14 (it adds its own link walls), the gate is x 16-22.
			if z==-22 and (abs(x+1)<14 or (x+1>16 and x+1<22)): continue
			curtain(Vector3(x+1,0,z),false,x)
	for x in [-26,26]:
		for z in range(-22,22,2):
			if abs(z+1)>2.0: curtain(Vector3(x,0,z+1),true,z)
	for x in [-26,26]:
		for z in [-22,22]: tower(x,z,7.1,true)
	for x in [1.4,8.7]: tower(x,22,8.0,true)
	for x in [-14.6,14.6,23.0]: tower(x,-22,7.3,false)
	w.b(5.1,5.27,22,6.2,1.24,1.95,"858681")
	block(Vector3(5.1,5.27,22),Vector3(6.2,1.24,1.95))
	for j in 9: w.b(2.3+j*0.7,4.65,22,0.17,0.7,0.26,"5b5144")
	flag(1.4,8.7,22)
	flag(8.7,8.7,22)
	# The old keep and north cottages made way for the Hall of Orchestration (hall.gd).
	cottage(-20,-17.3,4.2,3.6,2.35,"866656")
	for x in [-20.4,-13.3,14.0,20.8]:
		cottage(x,17.6,4.15,3.35,2.6,"8c6456" if x<0 else "66766b")
	for j in 6:
		var p = w.sites[j]
		block(p+Vector3(0,1.6,0),Vector3([5.4,5.7,4.45,5.1,5.55,5.4][j],3.2,3.5))
		var signp = p+preload("res://arcology.gd").sign_offset(j)
		w.b(signp.x,signp.y,signp.z,1.95,0.52,0.11,"344657")
		w.surfaces.print_panel(w,signp+Vector3(0,0,0.061),Vector2(1.89,0.47),"dept%d.png"%j)
		workbench(j)
	w.fortress = self
	for a in w.agents: equip(a)
	for f in w.townsfolk.folk: equip(f)

	for j in 560:
		var x = rng.randf_range(-104,104)
		var z = rng.randf_range(-104,104)
		if abs(x)<74 and abs(z)<55 or abs(x-5.2)<3.8: continue
		if x>-22 and x<32 and z>50: continue  # Alderwick Works
		if x>-60 and x<-20 and z>52: continue  # StarNet Core
		pine(x,z,rng.randf_range(3.8,7.9))
	# A reachable waystone marks the end of the first stretch of trade road.
	w.b(5.15,0.06,43,5.6,0.15,4.7,"aaa38e")
	w.piece(Vector3(5.1,1.05,44),Vector3(1.28,2.1,0.9),"77877b","cyl")
	w.piece(Vector3(5.1,2.34,44),Vector3(1.42,0.7,1.12),"b8b69e","cone")
	block(Vector3(5.1,1.1,44),Vector3(1.25,2.2,0.9))
	for j in 75:
		var x = rng.randf_range(-23.5,23.5)
		var z = rng.randf_range(-20,20)
		if abs(x)<17 or abs(abs(x)-20.2)<1.2: continue
		w.piece(Vector3(x,0.23,z),Vector3(0.67,0.52,0.72),"80945f","ball")
	street_detail()
	var guide = Vector3(1.55,1.18,10.35)
	w.b(guide.x,guide.y,guide.z,1.18,2.28,0.18,"344657")
	w.b(guide.x,0.14,guide.z,1.36,0.28,0.42,"526779")
	w.surfaces.print_panel(w,guide+Vector3(0,0.02,0.096),Vector2(1.12,1.82),"directory.png")
	block(guide,Vector3(1.18,2.36,0.22))
	for j in 22:
		for side in [-1,1]:
			w.b(5.15+side*1.46,0.046,15.4+j*1.19,0.07,0.013,0.67,"cfd9ce")

	w.boroughs.build(w,self)
	w.flush()
	w.recreation.setup(w,self)

func equip(a):
	var prop = Node3D.new()
	a.person.hand.add_child(prop)
	prop.position = Vector3(0,0,0.035)
	for j in 6:
		var tool = Node3D.new()
		prop.add_child(tool)
		if j==1:
			w.limb(tool,Vector3(0,0.08,0.07),Vector3(0.045,0.35,0.05),"475b70")
			w.limb(tool,Vector3(0,0.25,0.07),Vector3(0.23,0.11,0.11),"586564")
		elif j==4:
			w.limb(tool,Vector3(0,0.13,0),Vector3(0.04,0.30,0.04),"a16c46")
			w.limb(tool,Vector3(0,0.29,0),Vector3(0.07,0.10,0.07),"a75a4f")
		else:
			w.limb(tool,Vector3(0,0,0.05),Vector3(0.21,0.055,0.29),["ebdfbb","","dacfa8","344657","","475b70"][j])
		tool.visible = j==a.place and not a.walk
	a["tool"] = prop

func block(p,s):
	var col = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = s
	col.shape = box
	terrain.add_child(col)
	col.position = p

func curtain(p,along_z,idx):
	# Futuristic rampart: dark plinth, panelled cladding with seams, light line along the cap.
	var basis = Basis(Vector3.UP, PI/2 if along_z else 0.0)
	var rot = Vector3(0, PI/2 if along_z else 0.0,0)
	w.piece(p+Vector3.UP*0.55,Vector3(2.02,1.1,1.16),"4d6572","box",rot)
	w.piece(p+Vector3.UP*2.35,Vector3(2.02,2.5,0.92),"6d8384","box",rot)
	w.piece(p+basis*Vector3(1.0,2.35,0),Vector3(0.05,2.5,0.96),"344657","box",rot)
	w.piece(p+Vector3.UP*1.75,Vector3(2.03,0.05,0.95),"344657","box",rot)
	w.piece(p+Vector3.UP*3.7,Vector3(2.03,0.22,1.18),"afbfc3","box",rot)
	w.piece(p+Vector3.UP*3.83,Vector3(2.03,0.04,1.2),"54ebde","box",rot)
	w.piece(p+Vector3.UP*4.2,Vector3(2.03,0.75,0.4),"526779","box",rot)
	block(p+Vector3.UP*2.1,Vector3(0.98,4.2,2.0) if along_z else Vector3(2.0,4.2,0.98))
	if idx%8==0:
		w.piece(p+Vector3.UP*1.9,Vector3(0.5,3.8,1.5),"475b70","box",rot)
		w.piece(p+basis*Vector3(0,1.9,0.76),Vector3(0.06,3.2,0.04),"54ebde","box",rot)
		w.piece(p+basis*Vector3(0,1.9,-0.76),Vector3(0.06,3.2,0.04),"54ebde","box",rot)

func tower(x,z,h,roof):
	var width = 2.86
	w.piece(Vector3(x,0.4,z),Vector3(width+0.4,0.8,width+0.4),"4d6572","smooth")
	w.piece(Vector3(x,h/2,z),Vector3(width,h,width),"526779","smooth")
	block(Vector3(x,h/2,z),Vector3(width*0.87,h,width*0.87))
	for j in 4:
		var y = 1.2+j*(h-1.2)/4
		w.piece(Vector3(x,y,z),Vector3(width+0.16,0.18,width+0.16),"afbfc3","smooth")
		if j%2==1: w.piece(Vector3(x,y+0.12,z),Vector3(width+0.18,0.04,width+0.18),"54ebde","smooth")
	w.piece(Vector3(x,h,z),Vector3(3.24,0.6,3.24),"d8ded9","smooth")
	w.piece(Vector3(x,h+0.31,z),Vector3(3.26,0.04,3.26),"54ebde","smooth")
	for face in [-1,1]:
		w.b(x,h*0.62,z+face*1.42,0.2,1.1,0.05,"cde8ff")
		w.b(x+face*1.42,h*0.62,z,0.05,1.1,0.2,"cde8ff")
	if roof:
		w.piece(Vector3(x,h+0.32,z),Vector3(2.7,1.7,2.7),"405f72","dome")
		w.piece(Vector3(x,h+1.25,z),Vector3(0.1,0.9,0.1),"afbfc3","smooth")
		w.piece(Vector3(x,h+1.75,z),Vector3(0.22,0.22,0.22),"54ebde","ball")
	else:
		for j in 8:
			var a = TAU*j/8
			w.piece(Vector3(x+cos(a)*1.3,h+0.75,z+sin(a)*1.3),Vector3(0.22,1.0,0.5),"afbfc3","box",Vector3(0,-a,0.3*1))
		w.piece(Vector3(x,h+0.9,z),Vector3(0.35,0.35,0.35),"54ebde","ball")

func flag(x,y,z):
	w.b(x,y+1.0,z,0.07,2.15,0.07,"475b70")
	w.b(x+0.63,y+1.63,z,1.25,0.61,0.045,"1f5f6c")
	w.b(x+0.63,y+1.63,z+0.03,1.2,0.05,0.02,"54ebde")
	w.b(x+0.18,y+1.63,z+0.03,0.10,0.59,0.028,"54ebde")

func pennant(p,c):
	w.b(p.x,p.y,p.z,0.91,2.08,0.075,"1f5f6c")
	w.b(p.x,p.y+0.19,p.z+0.047,0.18,0.73,0.03,"54ebde")

func cottage(x,z,width,d,h,roof):
	# Residence pod: stone plinth, rounded shell with a ribbon window, light seam and glass dome roof.
	block(Vector3(x,h/2,z),Vector3(width,h,d))
	w.piece(Vector3(x,0.1,z),Vector3(width+0.4,0.2,d+0.4),"99978e","rounded")
	w.piece(Vector3(x,0.2+h*0.45,z),Vector3(width,h*0.9,d),"d8ded9","rounded")
	w.piece(Vector3(x,0.2+h*0.9,z),Vector3(width+0.06,0.05,d+0.06),"54ebde","rounded")
	for face in [-1,1]:
		var f = z+face*d*0.5
		w.piece(Vector3(x,h*0.6,f),Vector3(width-0.9,0.62,0.1),"344e63","rounded")
		w.b(x,0.85,f+face*0.02,0.8,1.5,0.06,"344657")
	w.piece(Vector3(x,0.2+h*0.9,z),Vector3(width*0.9,1.4,d*0.85),roof if roof in ["677575","66766b"] else "405f72","dome")
	w.piece(Vector3(x+1.3,h+0.55,z-0.44),Vector3(0.1,1.1,0.1),"475b70","smooth")
	w.piece(Vector3(x+1.3,h+1.12,z-0.44),Vector3(0.14,0.14,0.14),"54ebde","ball")

func pine(x,z,h):
	w.groves.conifers.append(Vector3(x,h,z))
	if abs(x)<74 and abs(z)<74: block(Vector3(x,h*0.23,z),Vector3(0.35,h*0.46,0.35))

func sign_text(value,p,scale_value):
	var label = Label3D.new()
	label.text = value
	label.font_size = 24
	label.pixel_size = scale_value
	label.outline_size = 0
	label.modulate = Color("fae9bd")
	w.add_child(label)
	label.position = p

func workbench(i):
	var p = w.entrance(i)+Vector3(0,0,0.48)
	# Floating work console: pedestal, rounded top and a glowing edge strip.
	w.piece(Vector3(p.x,0.28,p.z),Vector3(0.5,0.56,0.22),"475b70","rounded")
	w.piece(Vector3(p.x,0.58,p.z),Vector3(1.48,0.1,0.42),"d8ded9","rounded")
	w.piece(Vector3(p.x,0.535,p.z+0.2),Vector3(1.4,0.025,0.03),preload("res://arcology.gd").TRIM[i],"rounded")
	block(Vector3(p.x,0.31,p.z),Vector3(1.5,0.62,0.4))
	if i==1:
		w.b(p.x,0.74,p.z,0.45,0.23,0.24,"636a66")
	elif i==5:
		for j in 4: w.piece(p+Vector3(-0.4+j*0.22,0.6,0),Vector3(0.19,0.18,0.19),"c28b5c","ball")
	else:
		w.b(p.x-0.18,0.66,p.z,0.5,0.04,0.28,"eaddb8")
		w.b(p.x+0.4,0.74,p.z,0.12,0.21,0.12,"556b69")


func mountain(base,h,index):
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var layers = []
	var shift = Vector3(rng.randf_range(-7,7),0,rng.randf_range(-8,8))
	for ring in 3:
		var verts = []
		var radius = [31,18,7][ring]
		for i in 9:
			var a = i*TAU/9
			var r = radius*rng.randf_range(0.77,1.26)
			verts.append(Vector3(cos(a)*r,h*([0,0.39,0.74][ring]+rng.randf_range(-0.10,0.07)),sin(a)*r)+shift*ring*0.5)
		layers.append(verts)
	var peak = shift+Vector3(3,h,1)
	for i in 9:
		var next = (i+1)%9
		for ring in 2:
			for p in [layers[ring][i],layers[ring][next],layers[ring+1][i],layers[ring][next],layers[ring+1][next],layers[ring+1][i]]:
				st.set_color(Color("8b9994").lerp(Color("d5e0dc"),smoothstep(0.57,0.93,p.y/h)).srgb_to_linear())
				st.add_vertex(p)
		for p in [layers[2][i],layers[2][next],peak]:
			st.set_color(Color("8b9994").lerp(Color("e3eae5"),smoothstep(0.57,0.93,p.y/h)).srgb_to_linear())
			st.add_vertex(p)
	st.generate_normals()
	var node = MeshInstance3D.new()
	node.mesh = st.commit()
	var material = w.mat(["f2f6f7","e1eaf0","ebf1ef"][index%3])
	material.vertex_color_use_as_albedo = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(node)
	node.position = base

func street_detail():
	# Clusters of meadow grass, stone chips and wildflowers break up the verges.
	for j in 1250:
		var x = rng.randf_range(-61,61)
		var z = rng.randf_range(-59,61)
		if abs(x)<72.8 and abs(z)<52.6: continue
		if abs(x-5.15)<1.85 and z>10 and z<46: continue
		if z>54 and x>-56 and x<29: continue  # inside the StarNet Core and the Works
		for k in 3:
			var pos = Vector3(x+rng.randf_range(-0.3,0.3),0.07,z+rng.randf_range(-0.3,0.3))
			w.piece(pos,Vector3(0.14,rng.randf_range(0.19,0.39),0.12),"778f67" if k%2==0 else "8b9e6b","cone")
		if j%7==0: w.piece(Vector3(x,0.17,z),Vector3(0.15,0.13,0.15),"d2b17c","ball")






