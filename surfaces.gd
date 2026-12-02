extends RefCounted

const GROUPS = {
	"pavers":["8e9ca1","91a5a9","929fa5","4c6575","aaa38e","97a5a3","b5aa8e"],
	"stone":["92918a","99978e","a6a196","8c8c85","98978e","93938a","aaa598","a39e90","b4afa1","75868e","829397","7d8b91"],
	"turf":["93a67c","8a9d8d","8c9d90","83956c"],
	"alloy":["58747b","727282","697589","758a81","78798d","6d8384","526779","4d6572","536477","43576c","b7c5c7","4e5148","d8ded9","344657","475b70","344c65","afbfc3"],
	"glazing":["344e63","405f72","354f65","6c8983"],
	"grain":["a37c53","ad865b","946f4d","9d7855","846a4d","786750","775c44","6a5646"],
	"weave":["405971","455e71","537464","45695d","4e5653","485653","c36f4c","668a91","bb9550","8d9875","b78389","679689"]
}
const METRES = {"pavers":2.4,"stone":1.9,"turf":2.6,"alloy":2.6,"glazing":1.85,"grain":1.6,"weave":1.0}
var family = {}
var textures = {}
var beveled: ArrayMesh

func _init():
	for group in GROUPS:
		for color in GROUPS[group]: family[color] = group

func texture(file):
	if textures.has(file): return textures[file]
	var img = Image.new()
	var data = FileAccess.get_file_as_bytes("res://art/"+file)
	var err = img.load_jpg_from_buffer(data) if file.ends_with(".jpg") else img.load_png_from_buffer(data)
	if err!=OK:
		push_error("Unable to load artwork "+file)
		return null
	img.generate_mipmaps()
	var tex = ImageTexture.create_from_image(img)
	textures[file] = tex
	return tex

func finish(m,c):
	if not family.has(c): return
	var group = family[c]
	m.albedo_texture = texture(group+".png")
	m.normal_enabled = true
	m.normal_texture = texture(group+"_n.png")
	m.normal_scale = 0.52 if group=="pavers" else 0.35
	m.uv1_triplanar = true
	m.uv1_world_triplanar = group!="weave"
	m.uv1_triplanar_sharpness = 8.0
	m.uv1_scale = Vector3.ONE/METRES[group]
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if group in ["glazing","alloy"]:
		m.roughness = 0.22 if group=="glazing" else 0.52
		m.metallic = 0.31 if group=="glazing" else 0.28
		m.metallic_specular = 0.48
	elif group=="pavers":
		m.roughness = 0.86
		m.metallic_specular = 0.18

func print_panel(parent,p,dimensions,file):
	var q = QuadMesh.new()
	q.size = dimensions
	var m = StandardMaterial3D.new()
	m.albedo_texture = texture(file)
	m.emission_enabled = true
	m.emission_texture = m.albedo_texture
	m.emission_energy_multiplier = 0.32
	m.roughness = 0.6
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var instance = MeshInstance3D.new()
	instance.mesh = q
	instance.material_override = m
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	instance.position = p

func character_mesh():
	if beveled: return beveled
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var grid = [-0.5,-0.39,0.39,0.5]
	for normal in [Vector3.RIGHT,Vector3.LEFT,Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK]:
		var u = Vector3.UP if abs(normal.y)<0.5 else Vector3.RIGHT
		var v = u.cross(normal)
		for x in 3:
			for y in 3:
				for corner in [Vector2i(0,0),Vector2i(1,0),Vector2i(1,1),Vector2i(0,0),Vector2i(1,1),Vector2i(0,1)]:
					var uv = Vector2(grid[x+corner.x],grid[y+corner.y])
					var point = normal*0.5+u*uv.x+v*uv.y
					var core = point.clamp(Vector3.ONE*-0.39,Vector3.ONE*0.39)
					var n = (point-core).normalized()
					st.set_normal(n)
					st.set_uv(uv+Vector2.ONE*0.5)
					st.add_vertex(core+n*0.11)
	st.index()
	st.generate_tangents()
	beveled = st.commit()
	return beveled

var batch_library = {}
var mapped_shader: Shader
const SPECIAL = ["54ebde","ffab73","9f91ff","ffe6a4","3faaa9","cde8ff","ffd27a","6f8fe0"]

func batch_style(c):
	if c in SPECIAL: return "#"+c
	if c in ["778f67","8b9e6b","d2b17c"]: return "groundcover"
	return family.get(c,"plain")

func batch_material(style):
	if batch_library.has(style): return batch_library[style]
	if not METRES.has(style):
		var plain = StandardMaterial3D.new()
		plain.vertex_color_use_as_albedo = true
		plain.roughness = 0.93
		plain.metallic_specular = 0.09
		batch_library[style] = plain
		return plain
	if not mapped_shader:
		mapped_shader = Shader.new()
		mapped_shader.code = """
shader_type spatial;
uniform sampler2D surface_map : source_color,filter_linear_mipmap_anisotropic,repeat_enable;
uniform sampler2D normal_map : hint_normal,filter_linear_mipmap_anisotropic,repeat_enable;
uniform float tiling = 1.0;
uniform float gloss = 0.8;
uniform float metal = 0.0;
uniform float relief = 0.6;
varying vec2 surface_uv;
varying vec3 world_pos;
varying vec3 world_n;
void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz;
	world_n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	vec3 n = abs(world_n);
	surface_uv = (n.y > max(n.x,n.z) ? world_pos.xz : (n.x > n.z ? world_pos.zy : world_pos.xy)) * tiling;
}
void fragment() {
	vec3 base = texture(surface_map,surface_uv).rgb;
	// Low-frequency resample breaks up visible tiling; height fade adds ground-contact grime.
	float macro = texture(surface_map,surface_uv*0.11+0.37).g;
	float grime = mix(0.72,1.0,smoothstep(0.0,1.1,world_pos.y));
	ALBEDO = base * COLOR.rgb * mix(0.86,1.1,macro) * grime;
	// Perturb in world space along the projection axes (mesh tangents don't match world UVs).
	vec2 d = (texture(normal_map,surface_uv).xy*2.0-1.0)*relief;
	vec3 n = abs(world_n);
	vec3 wn = world_n;
	if (n.y > max(n.x,n.z)) wn += vec3(d.x,0.0,d.y);
	else if (n.x > n.z) wn += vec3(0.0,d.y,d.x);
	else wn += vec3(d.x,d.y,0.0);
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(wn),0.0)).xyz);
	ROUGHNESS = clamp(gloss + (1.0-base.g)*0.15,0.0,1.0);
	METALLIC = metal;
	SPECULAR = 0.4;
}
"""
	var material = ShaderMaterial.new()
	material.shader = mapped_shader
	material.set_shader_parameter("tiling",1.0/METRES[style])
	material.set_shader_parameter("surface_map",texture(style+".png"))
	material.set_shader_parameter("normal_map",texture(style+"_n.png"))
	if style in ["alloy","glazing"]:
		material.set_shader_parameter("gloss",0.24 if style=="glazing" else 0.52)
		material.set_shader_parameter("metal",0.64 if style=="glazing" else 0.22)
	batch_library[style] = material
	return material

func rounded_block():
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var perimeter = []
	for j in 4:
		var center = Vector2([0.30,-0.30,-0.30,0.30][j],[0.30,0.30,-0.30,-0.30][j])
		for k in 7:
			var angle = (j+k/6.0)*PI*0.5
			perimeter.append(center+Vector2(cos(angle),sin(angle))*0.20)
	for j in perimeter.size():
		var a = perimeter[j]
		var b = perimeter[(j+1)%perimeter.size()]
		var aa = Vector3(a.x,-0.5,a.y)
		var bb = Vector3(b.x,-0.5,b.y)
		var topa = aa+Vector3.UP
		var topb = bb+Vector3.UP
		for p in [aa,bb,topb,aa,topb,topa]:
			var edge = Vector2(p.x,p.z)
			var n = (edge-edge.clamp(Vector2.ONE*-0.30,Vector2.ONE*0.30)).normalized()
			st.set_normal(Vector3(n.x,0,n.y))
			st.add_vertex(p)
		for p in [Vector3.UP*0.5,topa,topb]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
		for p in [Vector3.DOWN*0.5,bb,aa]:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(p)
	return st.commit()

