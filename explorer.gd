extends CharacterBody3D

enum View { CHASE, EYES, ATLAS }
const SPAWN = Vector3(4.4,0.1,14.35)
var mode = View.EYES
var w
var model = Node3D.new()
var person
var yaw = 0.22
var pitch = -0.12
var distance = 4.3
var phase = 0.0
var bob = 0.0
var sensitivity = 0.003
var fov = 72.0
var bob_enabled = true
var nearest_neighbor = -1
var nearest_agent = -1
var mouse_travel = ""
var nearest_site = -1
var nearest_desk = -1
var viewing = -1  # resident whose PC is open full-screen
var interaction = ""
var detail = ""
var visited = {}
var dispatched = false
var mail_read = false
var message_time = 0.0
var active = true
var looking = false
var sky_material = PanoramaSkyMaterial.new()
var previous_night = false

func setup(world):
	w = world
	w.add_child(self)
	position = Vector3(53.5,0.065,23.0)
	yaw = 0.37
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.26
	capsule.height = 1.48
	var shape = CollisionShape3D.new()
	shape.shape = capsule
	add_child(shape)
	shape.position.y = 0.74
	add_child(model)
	avatar()
	var sky = Sky.new()
	sky_material.panorama = w.surfaces.texture("sky.jpg")
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.sky_material = sky_material
	var e = w.env
	e.sky = sky
	e.background_mode = Environment.BG_SKY
	e.ambient_light_source = Environment.REFLECTION_SOURCE_SKY
	e.ambient_light_sky_contribution = 0.85
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.05
	e.ssao_enabled = RenderingServer.get_current_rendering_method()=="forward_plus"
	e.ssao_radius = 1.4
	e.ssao_intensity = 2.2
	e.ssao_detail = 0.6
	e.ssil_enabled = RenderingServer.get_current_rendering_method()=="forward_plus"
	e.ssil_radius = 4.0
	e.ssr_enabled = RenderingServer.get_current_rendering_method()=="forward_plus"
	e.ssr_max_steps = 48
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_bloom = 0.04
	e.glow_hdr_threshold = 1.1
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	e.sdfgi_use_occlusion = true
	e.sdfgi_cascades = 4
	e.sdfgi_min_cell_size = 0.25
	e.sdfgi_energy = 0.9
	e.fog_enabled = true
	e.fog_light_color = Color("b9cbc3")
	e.fog_density = 0.0016
	e.fog_aerial_perspective = 0.35
	e.fog_sky_affect = 0.03
	e.volumetric_fog_density = 0.006
	e.volumetric_fog_albedo = Color("dfe6ea")
	e.volumetric_fog_anisotropy = 0.6
	e.volumetric_fog_length = 90
	e.volumetric_fog_ambient_inject = 0.25
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.06
	e.adjustment_saturation = 1.08
	w.sun.light_angular_distance = 0.6
	w.sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	w.sun.directional_shadow_blend_splits = true
	w.sun.shadow_bias = 0.03
	w.sun.shadow_normal_bias = 0.9
	update_sky()
	w.camera.near = 0.045
	w.camera.far = 280
	set_mode(View.EYES)

func avatar():
	model.rotation.y = PI+yaw

func update_sky():
	previous_night = w.night
	sky_material.energy_multiplier = 0.34 if w.night else 1.08

func set_mode(value):
	mode = value
	var ground = mode!=View.ATLAS
	w.env.fog_enabled = ground
	# GI and volumetrics are tuned for street level; the orthographic atlas camera sits ~220 m up.
	apply_env()
	w.sun.directional_shadow_max_distance = 140 if ground else 67
	w.follow = -1
	w.exploring = mode!=View.ATLAS
	model.visible = mode!=View.EYES
	w.camera.projection = Camera3D.PROJECTION_ORTHOGONAL if mode==View.ATLAS else Camera3D.PROJECTION_PERSPECTIVE
	w.camera.fov = fov if mode==View.EYES else 57
	if mode==View.ATLAS:
		w.zoom = 1.0
		w.target_focus = Vector3.ZERO
		w.focus = Vector3.ZERO
		w.update_camera(1)
	else: camera_pose()
	release_mouse()

func release_mouse():
	looking = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func turn(delta):
	yaw -= delta.x*sensitivity
	pitch = clampf(pitch-delta.y*sensitivity,-1.0,0.65)

func camera_pose():
	var aim = Basis(Vector3.UP,yaw)*Basis(Vector3.RIGHT,pitch)
	var forward = -aim.z
	var pivot = global_position+Vector3.UP*(1.48 if mode==View.EYES else 1.35)
	if mode==View.EYES:
		# Gentle head bob while walking.
		w.camera.global_position = pivot+(Vector3.UP*sin(phase*2.0)*0.035*bob+aim.x*cos(phase)*0.02*bob)*float(bob_enabled)
	else:
		var desired = pivot-forward*distance+Vector3.UP*0.52
		var query = PhysicsRayQueryParameters3D.create(pivot,desired)
		query.exclude = [get_rid()]
		var hit = get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty(): desired = hit.position+(pivot-desired).normalized()*0.22
		w.camera.global_position = desired
	w.camera.look_at(w.camera.global_position+forward,Vector3.UP)

func _physics_process(dt):
	if not w: return
	if previous_night!=w.night: update_sky()
	if mode==View.ATLAS: return
	if not get_window().has_focus() and looking: release_mouse()
	var axis = Vector2.ZERO
	if not active or not get_window().has_focus() or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		mouse_travel = ""
	if active and get_window().has_focus():
		axis = Vector2(float(Input.is_physical_key_pressed(KEY_D))-float(Input.is_physical_key_pressed(KEY_A)),float(Input.is_physical_key_pressed(KEY_S))-float(Input.is_physical_key_pressed(KEY_W))).limit_length()
		yaw += (float(Input.is_key_pressed(KEY_LEFT))-float(Input.is_key_pressed(KEY_RIGHT)))*dt*1.7
		if mouse_travel=="walk": axis.y = -1
		elif mouse_travel=="left": yaw += dt*1.7
		elif mouse_travel=="right": yaw -= dt*1.7
		pitch = clampf(pitch+(float(Input.is_key_pressed(KEY_UP))-float(Input.is_key_pressed(KEY_DOWN)))*dt,-1,0.65)
	walk(axis,dt,Input.is_key_pressed(KEY_SHIFT))
	camera_pose()
	check_nearby()
	message_time = maxf(0,message_time-dt)
	if position.z>26 and not dispatched:
		dispatched = true
		w.events.push_front([w.seconds,"Dispatch Hall sent a field message."])

func walk(axis,dt,sprint):
	var motion = Basis(Vector3.UP,yaw)*Vector3(axis.x,0,axis.y)
	var pace = 5.6 if sprint else 3.1
	velocity.x = motion.x*pace
	velocity.z = motion.z*pace
	velocity.y -= 15*dt
	move_and_slide()
	position.x = clampf(position.x,-88,88)
	position.z = clampf(position.z,-88,88)
	if position.y< -3: recall()
	bob = move_toward(bob,1.0 if motion.length()>0.03 else 0.0,dt*4)
	if motion.length()>0.01:
		model.rotation.y = lerp_angle(model.rotation.y,atan2(motion.x,motion.z),minf(1,dt*12))
		phase += dt*pace*3.2

func check_nearby():
	nearest_agent = -1
	var best = 2.7
	for a in w.agents:
		var d = position.distance_to(a.node.position)
		if d<best:
			best = d
			nearest_agent = a.id
	nearest_neighbor = -1
	for i in w.boroughs.locals.size():
		var d = position.distance_to(w.boroughs.locals[i].node.position)
		if d<best:
			best = d
			nearest_agent = -1
			nearest_neighbor = i
	nearest_desk = -1
	if w.hall.inside(position):
		var close = 1.7
		for i in w.hall.info.desks.size():
			var d = position.distance_to(w.hall.info.desks[i]+Vector3(0,0,0.9))
			if d<close:
				close = d
				nearest_desk = i
	nearest_site = -1
	best = 3.1
	for i in 6:
		var d = position.distance_to(w.entrance(i))
		if d<best:
			best = d
			nearest_site = i

func district():
	if w.hall.inside(position): return "Hall of Orchestration"
	if w.factory.inside(position): return "Alderwick Works"
	if w.core.inside(position): return "Alderwick Core"
	if position.z>52: return "The South Road"
	if abs(position.x)>72 or position.z< -52: return "The Outskirts"
	if position.x>26: return "Meridian Quay"
	if position.x< -26: return "Glass Gardens"
	if position.z< -22: return "Relay Heights"
	if position.z>22: return "Lantern Ward"
	if position.z>10: return "Southgate Ward"
	if position.z< -11: return "Citadel Court"
	if abs(position.x)>17: return "The Ramparts"
	return "The Common"

func inspect():
	check_nearby()
	if w.core.inside(position):
		var u = w.core.nearest_unit(w.camera.global_position,-w.camera.global_basis.z)
		if u>=0:
			var m = w.core.units[u][0]
			interaction = m.name+"  ·  "+m.system
			var st = w.starnet.system_status(m.system)[0] if m.loaded else "runs as its own process (not inside the station)"
			detail = "["+st+"]  "+m.desc
			message_time = 10
			return
	if nearest_desk>=0:
		viewing = nearest_desk
		release_mouse()
		return
	elif nearest_agent>=0:
		var a = w.agents[nearest_agent]
		interaction = w.NAMES[a.id]+"  ·  "+w.ROLES[a.id%6]
		detail = w.recreation.describe(a)+"."
		if not a.walk and a.leisure=="": visited[a.place] = true
	elif nearest_neighbor>=0:
		interaction = w.boroughs.locals[nearest_neighbor].name+"  ·  "+district()
		detail = ["The bridges lead across the canal to the waterfront residences.","The old common is through the western gate.","I like this walk when the train is passing overhead."][nearest_neighbor%3]
	elif nearest_site>=0:
		interaction = w.PLACES[nearest_site]
		detail = w.JOBS[nearest_site]+". Assigned residents: "+w.NAMES[nearest_site]+" and "+w.NAMES[nearest_site+6]+"."
		visited[nearest_site] = true
	elif position.distance_to(Vector3(5.1,0,44))<4:
		interaction = "South Road waystone"
		detail = "Alderwick lies north. Follow the road back through the twin towers."
	else: return
	message_time = 7

func read_mail():
	if not dispatched: return
	mail_read = true
	interaction = "Field post  ·  Dispatch Hall"
	detail = "The shift is underway. Open the town desk to check our work from the road."
	message_time = 8

func recall():
	position = SPAWN
	velocity = Vector3.ZERO
	yaw = 0.22
	pitch = -0.12
	model.rotation.y = PI+yaw
	camera_pose()








# GI and volumetrics only at street level, and only on Ultra/High quality.
func apply_env():
	var ground = mode!=View.ATLAS
	var rich = RenderingServer.get_current_rendering_method()=="forward_plus" and (w.get("quality")==null or w.quality<=1)
	w.env.sdfgi_enabled = ground and rich
	w.env.volumetric_fog_enabled = ground and rich
