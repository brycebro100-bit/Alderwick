extends RefCounted

var sites = []
var conifers = []

func put(x,z,h):
	sites.append(Vector3(x,h,z))

func grow(w):
	var leaf = ShaderMaterial.new()
	leaf.shader = Shader.new()
	leaf.shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D leaf_map : source_color,filter_linear_mipmap_anisotropic;
varying float shade;
void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	shade = fract(sin(float(INSTANCE_ID)*12.9898)*43758.5453);
	float gust = 0.6+0.4*sin(TIME*0.35+root.x*0.05);
	VERTEX.x += sin(TIME*1.9+root.x*0.7+root.z*0.4)*0.07*gust;
	VERTEX.y += cos(TIME*2.3+root.z*0.9)*0.04*gust;
}
void fragment() {
	vec4 c = texture(leaf_map,UV);
	ALBEDO = c.rgb*vec3(0.88,0.95,0.74)*mix(vec3(0.78,0.9,0.72),vec3(1.12,1.06,0.86),shade);
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.39;
	BACKLIGHT = vec3(0.32,0.38,0.12);
	ROUGHNESS = 0.82;
	SPECULAR = 0.25;
}"""
	leaf.set_shader_parameter("leaf_map",w.surfaces.texture("leafspray.png"))
	var mat = w.mat("6a5646")
	var trunks = []
	var sprays = []
	var rng = RandomNumberGenerator.new()
	rng.seed = 310831
	for p in sites:
		var base = Vector3(p.x,0,p.z)
		var h = p.y
		var fork = base+Vector3(0.035*h,h*0.42,-0.015*h)
		segment(trunks,base,fork,h*0.058)
		for j in 9:
			var a = j*2.4+rng.randf_range(-0.24,0.24)
			var reach = (0.24+0.12*(1-j/9.0))*h
			var d = Vector3(cos(a),0,sin(a))
			var tip = base + d*reach+Vector3.UP*h*(0.53+j*0.048)
			segment(trunks,fork,tip,h*.021)
			for k in 4:
				var dir = d.rotated(Vector3.UP,(k-1.5)*0.64)
				var bud = tip+dir*h*(0.073+k*0.013)+Vector3.UP*h*(0.08+rng.randf_range(0,0.08))
				segment(trunks,tip,bud,h*0.008)
				for l in 5:
					var rot = Vector3(rng.randf_range(-0.87,0.64),a+k*.7+l*1.25,rng.randf_range(-0.6,0.6))
					var width = h*rng.randf_range(0.30,0.42)
					var pos = bud+Vector3.UP*width*0.21
					sprays.append(Transform3D(Basis.from_euler(rot).scaled_local(Vector3(width,width,1)),pos))
	var stem = CylinderMesh.new()
	stem.radial_segments = 7
	stem.rings = 0
	stem.top_radius = 0.36
	stem.bottom_radius = 0.5
	stem.height = 1
	batch(w,stem,mat,trunks)
	batch(w,QuadMesh.new(),leaf,sprays)
	var pine_mat = StandardMaterial3D.new()
	pine_mat.albedo_texture = w.surfaces.texture("pine.png")
	pine_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	pine_mat.alpha_scissor_threshold = 0.45
	pine_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	pine_mat.billboard_keep_scale = true
	pine_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var far_trees = []
	for p in conifers:
		far_trees.append(Transform3D(Basis.IDENTITY.scaled(Vector3(p.y*0.79,p.y,1)),Vector3(p.x,p.y/2,p.z)))
	batch(w,QuadMesh.new(),pine_mat,far_trees)

func segment(arr,a,b,width):
	var d = b-a
	arr.append(Transform3D(Basis(Quaternion(Vector3.UP,d.normalized())).scaled_local(Vector3(width,d.length(),width)),(a+b)*0.5))

func batch(w,mesh,mat,items):
	if items.is_empty(): return
	var mm = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = items.size()
	for i in items.size(): mm.set_instance_transform(i,items[i])
	var n = MultiMeshInstance3D.new()
	n.multimesh = mm
	n.material_override = mat
	w.add_child(n)

