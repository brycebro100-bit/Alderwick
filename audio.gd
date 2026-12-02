extends RefCounted
## All game audio, synthesized in code (no sound files): UI, footsteps, robot chirps, factory and hall
## ambience, and a generative music loop. Long loops are built on a worker thread and cached in user://.
const RATE = 22050
const CACHE = "user://audio_cache_v1/"
var town
var w
var sounds = {}
var music: AudioStreamPlayer
var ambience: AudioStreamPlayer
var ui_player: AudioStreamPlayer
var step_player: AudioStreamPlayer
var chirp3d: AudioStreamPlayer3D
var event3d: AudioStreamPlayer3D
var hum3d: AudioStreamPlayer3D
var choir3d: AudioStreamPlayer3D
var last_step = 0
var chirp_clock = 3.0
var last_shipped = 0
var chime_clock = 0.0
var rng = RandomNumberGenerator.new()

func setup(t):
	town = t
	w = t.w
	for bus in ["Music","SFX"]:
		if AudioServer.get_bus_index(bus)<0:
			AudioServer.add_bus()
			var i = AudioServer.bus_count-1
			AudioServer.set_bus_name(i,bus)
			AudioServer.set_bus_send(i,"Master")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CACHE))
	# Short effects: cheap, built now.
	sounds["click"] = wav(synth(0.05,func(t): return (sin(TAU*1800*t)*exp(-t*90)+0.4*sin(TAU*2700*t)*exp(-t*120))*0.5))
	sounds["hover"] = wav(synth(0.03,func(t): return sin(TAU*1300*t)*exp(-t*150)*0.25))
	sounds["open"] = wav(synth(0.25,func(t): return sin(TAU*(300+1200*t)*t)*sin(PI*t/0.25)*0.35))
	sounds["close"] = wav(synth(0.25,func(t): return sin(TAU*(900-1200*t)*t)*sin(PI*t/0.25)*0.35))
	var lp = [0.0]
	sounds["step"] = wav(synth(0.13,func(t):
		lp[0] += (randf_range(-1,1)-lp[0])*0.18
		return (lp[0]*1.6*exp(-t*38)+sin(TAU*85*t)*exp(-t*45)*0.7)*0.55))
	sounds["place"] = wav(synth(0.32,func(t): return (sin(TAU*(140-120*t)*t)*exp(-t*18)+randf_range(-1,1)*exp(-t*70)*0.35+sin(TAU*2200*t)*exp(-t*200)*0.3)*0.6))
	sounds["remove"] = wav(synth(0.28,func(t): return sin(TAU*(650-1700*t)*t)*exp(-t*9)*0.4))
	sounds["chime"] = wav(synth(0.9,func(t): return (sin(TAU*880*t)+0.6*sin(TAU*1318.5*t)+0.3*sin(TAU*1760*t))*exp(-t*4.5)*0.22))
	sounds["chirps"] = []
	for v in 4:
		var notes = [rng.randf_range(900,2400),rng.randf_range(900,2400),rng.randf_range(900,2400)]
		sounds["chirps"].append(wav(synth(0.24,func(t):
			var k = mini(int(t/0.08),2)
			var lt = t-k*0.08
			var f = notes[k]*(1.0+0.35*lt/0.08*(1 if k%2==0 else -1))
			return sin(TAU*f*t)*sin(PI*minf(lt/0.08,1.0))*0.28)))
	music = player(false,"Music",-5.0)
	ambience = player(false,"SFX",-15.0)
	ui_player = player(false,"SFX",-6.0)
	step_player = player(false,"SFX",-9.0)
	chirp3d = player(true,"SFX",-2.0)
	event3d = player(true,"SFX",0.0)
	hum3d = player(true,"SFX",-4.0)
	hum3d.position = Vector3(5,4,72)
	hum3d.unit_size = 14
	hum3d.max_distance = 70
	choir3d = player(true,"SFX",-6.0)
	choir3d.position = Vector3(0,7,-21)
	choir3d.unit_size = 12
	choir3d.max_distance = 50
	# Long loops: generated off the main thread, cached to disk for the next launch.
	WorkerThreadPool.add_task(build_loops)

func player(positional,bus,db):
	var p = AudioStreamPlayer3D.new() if positional else AudioStreamPlayer.new()
	p.bus = bus
	p.volume_db = db
	if positional: w.add_child(p)
	else: town.add_child(p)
	return p

func synth(seconds,f):
	var n = int(seconds*RATE)
	var a = PackedFloat32Array()
	a.resize(n)
	for i in n: a[i] = f.call(i/float(RATE))
	return a

func wav(a,loop=false,bytes=null):
	if bytes==null:
		bytes = PackedByteArray()
		bytes.resize(a.size()*2)
		for i in a.size(): bytes.encode_s16(i*2,int(clampf(a[i],-1.0,1.0)*32767.0))
	var s = AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = bytes
	if loop:
		s.loop_mode = AudioStreamWAV.LOOP_FORWARD
		s.loop_begin = 0
		s.loop_end = bytes.size()/2
	return s

# Crossfade the tail into the head so noise-based loops repeat without a click.
func seamless(a,fade):
	var n = a.size()-fade
	var out = PackedFloat32Array()
	out.resize(n)
	for i in n: out[i] = a[i]
	for i in fade:
		var k = i/float(fade)
		out[i] = a[n+i]*(1.0-k)+a[i]*k
	return out

func cached(name,make):
	var path = CACHE+name+".pcm"
	if FileAccess.file_exists(path): return wav(null,true,FileAccess.get_file_as_bytes(path))
	var s = wav(make.call(),true)
	var f = FileAccess.open(path,FileAccess.WRITE)
	if f: f.store_buffer(s.data)
	return s

func build_loops():
	var amb = cached("town_ambience",func():
		var brown = [0.0]  # array: lambdas capture locals by value
		var a = synth(6.5,func(t):
			brown[0] = clampf(brown[0]*0.995+randf_range(-1,1)*0.04,-1,1)
			return brown[0]*(0.6+0.4*sin(TAU*t/6.0))*0.8+sin(TAU*2400*t)*0.004*sin(TAU*0.5*t))
		return seamless(a,int(0.5*RATE)))
	var hum = cached("factory_hum",func():
		var lp = [0.0]
		var a = synth(4.5,func(t):
			lp[0] += (randf_range(-1,1)-lp[0])*0.08
			var clack = randf_range(-1,1)*exp(-fmod(t,1.0/6.0)*90.0)*0.18
			return (0.24*sin(TAU*50*t)+0.15*sin(TAU*100*t)+0.07*sin(TAU*150*t)+lp[0]*0.35+clack)*0.7)
		return seamless(a,int(0.5*RATE)))
	var choir = cached("hall_choir",func():
		var notes = [110.0,164.81,220.0,277.18,329.63]
		var a = synth(9.0,func(t):
			var v = 0.0
			for k in notes.size():
				var f = notes[k]*(1.0+0.003*sin(TAU*(4.6+k*0.3)*t))
				v += (sin(TAU*f*t)+0.25*sin(TAU*2*f*t))*(0.6+0.4*sin(TAU*t/9.0*(k+1)))
			return v*0.07)
		return seamless(a,int(1.0*RATE)))
	var song = cached("music",func():
		# Four slow pad chords (Am, F, C, G) with soft bell arpeggios; indexes wrap so the loop is seamless.
		var chords = [[110.0,130.81,164.81],[87.31,110.0,130.81],[130.81,164.81,196.0],[98.0,123.47,146.83]]
		var seg = 6.0
		var total = int(seg*4*RATE)
		var a = PackedFloat32Array()
		a.resize(total)
		for c in 4:
			var start = int(c*seg*RATE)
			var span = int((seg+2.0)*RATE)
			for i in span:
				var t = i/float(RATE)
				var env = minf(t/2.0,1.0)*minf((seg+2.0-t)/2.0,1.0)
				var v = 0.0
				for f in chords[c]:
					v += sin(TAU*f*t)+0.35*sin(TAU*2.0*f*t+0.5)+0.12*sin(TAU*3.0*f*t)
				a[(start+i)%total] += v*env*0.05
			for b in 8:
				var bell = chords[c][(b*2+c)%3]*4.0
				var at = int((c*seg+b*0.75)*RATE)
				for i in int(1.2*RATE):
					var t = i/float(RATE)
					a[(at+i)%total] += sin(TAU*bell*t)*exp(-t*3.2)*0.035
		return a)
	call_deferred("start_loops",amb,hum,choir,song)

func start_loops(amb,hum,choir,song):
	ambience.stream = amb
	hum3d.stream = hum
	choir3d.stream = choir
	music.stream = song
	for p in [ambience,hum3d,choir3d,music]: p.play()

func ui(name):
	if not sounds.has(name): return
	ui_player.stream = sounds[name]
	ui_player.play()

func at(name,pos,pitch=1.0):
	event3d.stream = sounds[name]
	event3d.global_position = pos
	event3d.pitch_scale = pitch
	event3d.play()

func update(dt):
	var e = town.explorer
	# Footsteps on every stride while walking at street level.
	if e.mode!=e.View.ATLAS and e.bob>0.4:
		var step = int(e.phase/PI)
		if step!=last_step:
			last_step = step
			step_player.stream = sounds.step
			step_player.pitch_scale = rng.randf_range(0.85,1.15)
			step_player.play()
	# Robots near the camera chirp now and then.
	chirp_clock -= dt
	if chirp_clock<=0:
		chirp_clock = rng.randf_range(2.5,6.0)
		var cam = w.camera.global_position
		var near = w.agents.filter(func(a): return a.node.global_position.distance_to(cam)<9.0)
		if not near.is_empty():
			var a = near[rng.randi()%near.size()]
			chirp3d.stream = sounds.chirps[rng.randi()%sounds.chirps.size()]
			chirp3d.global_position = a.node.global_position+Vector3.UP*1.4
			chirp3d.pitch_scale = rng.randf_range(0.9,1.15)
			chirp3d.play()
	# A chime when the Works ships a task (at most once a second).
	chime_clock -= dt
	if w.factory.delivered!=last_shipped:
		last_shipped = w.factory.delivered
		if chime_clock<=0 and w.factory.inside(w.camera.global_position):
			chime_clock = 1.0
			for c in w.factory.blocks:
				if w.factory.blocks[c].type=="outbox":
					at("chime",w.factory.center(c)+Vector3.UP)
					break
	# Outdoor ambience ducks inside the Hall and the Works.
	var indoors = w.hall.inside(w.camera.global_position) or w.factory.inside(w.camera.global_position)
	ambience.volume_db = move_toward(ambience.volume_db,-26.0 if indoors else -15.0,dt*12)
