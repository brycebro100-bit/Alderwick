extends RefCounted

const NAMES = ["Flux Basin","Arc Range","Relay Court"]
const VERBS = ["Fishing","Archery","Playing Hex"]
const X = [-8.0,14.0,-1.0]
var w
var sessions = {}
var displays = []
var floats = []
var pulses = []
var counters = []
var rigs = {}
var last_used = [-1.0,-1.0,-1.0]  # when each venue last opened, so a ready pair gets the venue unused longest
var beam
var tokens = []

func setup(world,fort):
	w = world
	for c in ["54ebde","ffab73","9f91ff"]:
		var material = w.mat(c)
		material.emission_enabled = true
		material.emission = Color(c)
		material.emission_energy_multiplier = 1.0
	for a in w.agents: idle(a)
	for f in w.townsfolk.folk: prepare(f)
	build_venues(fort)

# AI residents never take breaks here. They only carry the inert state other screens read.
func idle(a):
	a["leisure"] = ""
	a["activity"] = -1

# Townsfolk take the breaks: any two who are ready pair up at a free venue.
func prepare(a):
	if true:
		var group = Node3D.new()
		a.body.add_child(group)
		rigs[a.id] = group
		var rod = Node3D.new()
		group.add_child(rod)
		var stick = w.limb(rod,Vector3(-0.29,1.08,0.56),Vector3(0.035,0.035,1.18),"d0e8df")
		stick.rotation.x = -0.78
		var line_mesh = w.limb(rod,Vector3(-0.29,0.74,1.0),Vector3(0.013,1.38,0.013),"9de6e5")
		line_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bow = Node3D.new()
		group.add_child(bow)
		for part in [-1,1]:
			var arc = w.limb(bow,Vector3(-0.22,0.93+part*0.23,0.45),Vector3(0.047,0.51,0.06),"9f91ff")
			arc.rotation.x = -part*0.48
		w.limb(bow,Vector3(-0.22,0.93,0.33),Vector3(0.012,0.90,0.012),"54ebde")
		group.visible = false

func build_venues(fort):
	for k in 3:
		var x = X[k]
		w.b(x,0.054,13.1,5.6,0.10,3.6,"4c6575")
		w.b(x,0.112,14.82,5.48,0.025,0.06,"54ebde")
		var pos = Vector3(x-2.55,1.48,13.3)
		w.b(pos.x,0.79,pos.z,0.12,1.56,0.12,"475b70")
		w.b(pos.x,pos.y,pos.z,1.55,0.45,0.085,"243d52")
		fort.sign_text(NAMES[k],pos+Vector3(0,0,0.05),0.0055)
		fort.sign_text(NAMES[k],pos-Vector3(0,0,0.05),0.0055)
		w.get_child(-1).rotation.y = PI
	# Raised aquaculture basin with a visible rim and floating markers.
	w.b(X[0],0.27,11.92,4.38,0.46,1.55,"3b6072")
	var water = PlaneMesh.new()
	water.size = Vector2(4.17,1.37)
	var pool = MeshInstance3D.new()
	pool.mesh = water
	pool.material_override = water_surface()
	pool.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	w.add_child(pool)
	pool.position = Vector3(X[0],0.51,11.92)
	fort.block(Vector3(X[0],0.26,11.92),Vector3(4.38,0.52,1.55))
	for j in 2:
		var f = w.limb(w,Vector3(X[0]+(-0.83 if j==0 else 1.35),0.56,12.06),Vector3(0.11,0.16,0.11),"ffab73","ball")
		floats.append(f)
	# Two projected sports targets; light pulses are a purely visual game effect.
	for j in 2:
		var x = X[1]+(-1.05 if j==0 else 1.05)
		w.b(x,0.7,11.46,0.10,1.4,0.15,"435569")
		for ring in 3:
			var d = 1.10-0.32*ring
			w.piece(Vector3(x,1.36,11.46+ring*0.044),Vector3(d,0.045,d),["53667e","9f91ff","31465d"][ring],"cyl",Vector3(PI/2,0,0))
		counters.append(w.limb(w,Vector3(x,1.36,11.64),Vector3.ONE*0.18,"ffab73","ball"))
		pulses.append(w.limb(w,Vector3.ZERO,Vector3(0.045,0.045,0.42),"54ebde"))
	w.b(X[2],0.72,13.25,1.1,0.12,1.28,"43576c")
	w.b(X[2],0.38,13.25,0.34,0.76,0.42,"536477")
	fort.block(Vector3(X[2],0.38,13.25),Vector3(1.1,0.76,1.28))
	for j in 9:
		w.b(X[2]+(j%3-1)*0.26,0.79,13.25+(floori(j/3.0)-1)*0.29,0.23,0.025,0.25,"7892a1")
	for j in 2: tokens.append(w.limb(w,Vector3.ZERO,Vector3(0.14,0.11,0.14),["54ebde","ffab73"][j],"cyl"))
	w.flush()
	var crew = w.townsfolk.folk
	for k in 2:  # two venues open the day busy; the third fills as the first hands finish a trade
		if crew.size()>2*k+1: start(k,[crew[2*k],crew[2*k+1]],true)

func station(k,seat):
	return Vector3(X[k]+(-1.05 if seat==0 else 1.05),0.115,13.25)

func log_event(s):
	w.events.push_front([w.seconds,s])
	if w.events.size()>64: w.events.pop_back()

func path_to(a,k):
	var p = w.entrance(a.place)
	var aisle = w.townsfolk.aisle(a)
	var cross = -5.25 if p.x<0 else 5.25
	return [p+Vector3(aisle,0,0),Vector3(p.x+aisle,0.1,w.lane(a.place)),Vector3(cross,0.1,w.lane(a.place)),Vector3(cross,0.1,14.25),Vector3(station(k,a.seat).x,0.1,14.25),station(k,a.seat)]

func start(k,pair,seeded):
	sessions[k] = {"who":pair,"elapsed":0.0,"round":0}
	last_used[k] = w.seconds
	for j in 2:
		var a = pair[j]
		a.seat = j
		a.partner = pair[1-j]
		a.break_wait = 0.0
		a.break_ready = false
		a.activity = k
		a.path = path_to(a,k)
		a.walk = not seeded
		a.leisure = "going"
		if seeded:
			a.node.position = station(k,j)
			a.path.clear()
			arrive(a)

func arrive(a):
	if a.leisure=="returning":
		a.leisure = ""
		a.activity = -1
		a.wait = 7.0+a.slot%5
		a.node.rotation.y = 0
	else:
		a.leisure = "playing"
		a.node.rotation.y = PI if a.activity!=2 else (PI/2 if a.seat==0 else -PI/2)
		rigs[a.id].visible = true
		rigs[a.id].get_child(0).visible = a.activity==0
		rigs[a.id].get_child(1).visible = a.activity==1

func update(dt):
	# Townsfolk waiting too long for a free venue give up and go back to the labs.
	var ready = []
	for r in w.townsfolk.folk:
		if r.break_ready and r.works==null:
			r.break_wait += dt
			if r.break_wait>25.0:
				r.break_ready = false
				r.break_wait = 0.0
				w.townsfolk.next_job(r)
			else: ready.append(r)
	while ready.size()>=2:
		var open = [0,1,2].filter(func(k): return not sessions.has(k))
		if open.is_empty(): break
		open.sort_custom(func(x,y): return last_used[x]<last_used[y])
		start(open[0],[ready[0],ready[1]],false)
		ready = ready.slice(2)
	for k in 3:
		if not sessions.has(k): continue
		var s = sessions[k]
		var a = s.who[0]
		var partner = s.who[1]
		if a.leisure!="playing" or partner.leisure!="playing": continue
		s.elapsed += dt
		var cycle = fmod(s.elapsed,4.0)/4.0
		for j in 2:
			var actor = a if j==0 else partner
			var wave = sin(s.elapsed*2.6+j)
			actor.person.pose(false,0.78+wave*0.27,0)

			if k==0:
				floats[j].position.y = 0.58+wave*0.055
				rigs[actor.id].get_child(0).rotation.x = sin(s.elapsed*1.7+j)*0.08
			elif k==1:
				var t = fposmod(cycle+0.5*j,1.0)
				pulses[j].visible = t>0.47 and t<0.70
				pulses[j].position = Vector3(station(k,j).x,1.17+0.19*clampf((t-0.47)/0.23,0,1),lerpf(12.88,11.69,clampf((t-0.47)/0.23,0,1)))
				counters[j].scale = Vector3.ONE*(0.30 if t>=0.70 and t<0.81 else 0.16)
			else:
				tokens[j].position = Vector3(X[k]+(j-0.5)*0.51,0.87+0.08*abs(wave),13.25+0.27*sin(s.elapsed*0.8+j*PI))
		var round_id = int(s.elapsed/6.0)
		if round_id>s.round:
			s.round = round_id
			var who = (a if round_id%2 else partner).name
			var other = (partner if round_id%2 else a).name
			log_event(["Townsfolk "+who+" showed "+other+" a silverfin catch.","Townsfolk "+who+" scored. "+other+" took the next turn.","Townsfolk "+who+" passed the turn to "+other+"."][k])
		if s.elapsed>=19:
			for actor in [a,partner]:
				rigs[actor.id].visible = false
				actor.leisure = "returning"
				actor.path = path_to(actor,k)
				actor.path.reverse()
				actor.path.append(w.townsfolk.stand(actor,actor.place))
				actor.walk = true
			if k==1:
				for pulse in pulses: pulse.visible = false
			sessions.erase(k)

func describe(a):
	if a.leisure=="playing": return VERBS[a.activity]+" with "+w.NAMES[a.partner]+" at "+NAMES[a.activity]
	if a.leisure=="going": return "Walking to "+NAMES[a.activity]+" to meet "+w.NAMES[a.partner]
	if a.leisure=="returning": return "Returning to "+w.PLACES[a.place]
	if a.get("at_desk",false): return w.JOBS[a.place]+" at desk %d in the Hall" % (a.id+1)
	if a.walk and a.get("heading","")=="desk": return "Walking to the Hall of Orchestration"
	return "Walking to "+w.PLACES[a.dest] if a.walk else w.JOBS[a.place]+" at "+w.PLACES[a.place]


func water_surface():
	var shader = Shader.new()
	shader.code = """
shader_type spatial;
void fragment(){
	vec2 p=UV*vec2(4.17,1.37);
	float a=sin(p.x*9.0+p.y*13.0+TIME*1.6);
	float b=sin(p.y*21.0-p.x*3.6-TIME*1.2);
	float crest=smoothstep(1.50,1.96,a+b);
	float edge=min(min(UV.x,1.0-UV.x)*4.17,min(UV.y,1.0-UV.y)*1.37);
	ALBEDO=mix(vec3(0.026,0.22,0.23),vec3(0.09,0.42,0.38),exp(-5.0*edge))+crest*vec3(0.12,0.18,0.16);
	NORMAL_MAP=vec3(0.50+0.055*a,0.50+0.045*b,1.0);
	ROUGHNESS=0.23;
	SPECULAR=0.56;
}
"""
	var material = ShaderMaterial.new()
	material.shader = shader
	return material

