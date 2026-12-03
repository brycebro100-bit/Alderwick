extends Control
## A resident's live PC. paint() draws the whole UI into any CanvasItem/rect, so the same screen renders
## on the 3D desk monitor (via a SubViewport) and full-screen in the viewer overlay.
## Designed at 640x360 and scaled.
static var mono: SystemFont
static var sans: SystemFont
static var bold: SystemFont
static var boxes = {}
var w
var agent_id = 0

const BG = Color("08131b")
const PANEL = Color("0e1f2a")
const EDGE = Color("1d4251")
const TEXT = Color("dff6ff")
const MUTED = Color("6f95a3")
const CYAN = Color("5ef2ff")
const AMBER = Color("ffc65e")
const GREEN = Color("6dffb0")
const VIOLET = Color("b49bff")

static func fonts():
	if mono: return
	mono = SystemFont.new()
	mono.font_names = PackedStringArray(["Consolas","Cascadia Mono","DejaVu Sans Mono"])
	sans = SystemFont.new()
	sans.font_names = PackedStringArray(["Segoe UI","DejaVu Sans"])
	bold = SystemFont.new()
	bold.font_names = sans.font_names
	bold.font_weight = 700

func _draw():
	if w and agent_id<w.agents.size(): paint(self,Rect2(Vector2.ZERO,size),w,w.agents[agent_id])

static func state(a):
	if a.get("works")!=null: return ["IN THE WORKS",Color("ff9b5e")]
	if a.get("leisure","")=="playing": return ["ON BREAK",VIOLET]
	if a.walk: return ["EN ROUTE",AMBER]
	if a.get("at_desk",false): return ["AT DESK",GREEN]
	return ["ON SITE",CYAN]

static func rbox(ci,r,fill,radius,edge=Color(0,0,0,0)):
	var key = str(fill)+str(radius)+str(edge)
	if not boxes.has(key):
		var sb = StyleBoxFlat.new()
		sb.bg_color = fill
		sb.set_corner_radius_all(radius)
		sb.anti_aliasing = true
		if edge.a>0:
			sb.border_color = edge
			sb.set_border_width_all(1)
		boxes[key] = sb
	ci.draw_style_box(boxes[key],r)

static func clock(seconds):
	var m = 540+int(seconds*1.7)
	return "%02d:%02d" % [int(m/60.0)%24,m%60]

static func paint(ci,r,w,a,content_bottom=INF):
	fonts()
	var s = r.size.x/640.0
	var o = r.position
	var P = func(x,y): return o+Vector2(x,y)*s
	var R = func(x,y,ww,hh): return Rect2(o+Vector2(x,y)*s,Vector2(ww,hh)*s)
	var fs = func(px): return maxi(6,int(px*s))
	var t = Time.get_ticks_msec()*0.001
	var hall = w.hall
	var st = state(a)
	# A resident's current task takes over the screen while it runs and briefly after.
	var sn = w.starnet
	var run = sn.runs.get(a.id) if sn else null
	if run and not (run.status in ["starting","running"]) and w.seconds-run.started>900: run = null
	if run:
		var live = run.status in ["starting","running"]
		st = ["TASK " + ("RUN" if live else run.status.to_upper().left(6)), GREEN if live else (CYAN if run.status in ["done","completed"] else Color("ff8a7a"))]
	var linked = sn.agent_for(a.id) if sn and sn.native_ready() else null
	var tone = Color(w.TONES[a.id%6])
	var name = w.NAMES[a.id]
	# Background, grid and header band.
	ci.draw_rect(r,BG)
	for gx in range(0,641,32): ci.draw_line(P.call(gx,46),P.call(gx,360),Color(0.1,0.25,0.32,0.18),1)
	for gy in range(46,361,32): ci.draw_line(P.call(0,gy),P.call(640,gy),Color(0.1,0.25,0.32,0.18),1)
	ci.draw_rect(R.call(0,0,640,46),Color("0c1d28"))
	ci.draw_line(P.call(0,46),P.call(640,46),Color(CYAN,0.45),maxf(1,s))
	ci.draw_circle(P.call(26,23),15*s,tone)
	ci.draw_arc(P.call(26,23),18*s,0,TAU,40,Color(st[1],0.9),2*s,true)
	ci.draw_string(bold,P.call(20.5,29),name.left(1),HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(16),Color.WHITE)
	ci.draw_string(bold,P.call(52,22),name,HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(17),TEXT)
	ci.draw_string(mono,P.call(52,38),("%s  //  DESK %02d" % [w.ROLES[a.id%6].to_upper(),a.id+1])+("  //  CORE: "+str(linked.get("name","agent")).to_upper() if linked else ""),HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(10),MUTED)
	rbox(ci,R.call(430,12,112,22),Color(st[1],0.16),int(11*s),Color(st[1],0.8))
	var pulse = 0.55+0.45*sin(t*4.0)
	ci.draw_circle(P.call(443,23),4*s,Color(st[1],pulse))
	ci.draw_string(bold,P.call(453,28),st[0],HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(11),st[1])
	ci.draw_string(mono,P.call(556,29),clock(w.seconds),HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(15),TEXT)
	# Current task card with progress ring.
	rbox(ci,R.call(14,56,300,142),PANEL,int(8*s),EDGE)
	ci.draw_string(mono,P.call(26,74),"CURRENT TASK",HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(10),MUTED)
	var job = w.JOBS[a.place]
	if a.get("works")!=null:
		var fb = w.factory.blocks.get(a.works)
		job = "Running the "+(w.ROLES[fb.role] if fb else "")+" workstation"
	elif a.get("leisure","")=="playing": job = w.recreation.VERBS[a.activity]+" with "+w.NAMES[a.partner]
	elif a.walk: job = "Heading to "+("the Hall of Orchestration" if a.get("heading","")=="desk" else w.PLACES[a.dest])
	if run: job = run.prompt
	ci.draw_multiline_string(bold,P.call(26,96),job,HORIZONTAL_ALIGNMENT_LEFT,190*s,fs.call(15),2,TEXT)
	var where = "Hall of Orchestration · desk %d" % (a.id+1) if a.get("at_desk",false) else w.PLACES[a.place]
	ci.draw_string(sans,P.call(26,140),where,HORIZONTAL_ALIGNMENT_LEFT,200*s,fs.call(11),MUTED)
	var p = 0.0
	if not a.walk and a.get("leisure","")=="": p = clampf(1.0-a.wait/maxf(a.get("wait_total",12.0),0.1),0,1)
	if run: p = 1.0 if not (run.status in ["starting","running"]) else 0.15+0.1*sin(t*3.0)
	var eta = 0 if a.walk else int(maxf(a.wait,0)*1.7)
	var eta_text = ("ETA  %02d:%02d" % [eta/60,eta%60]) if p>0 else "ETA  --:--"
	if run: eta_text = "SPEND  $%.4f" % run.usd
	ci.draw_string(mono,P.call(26,162),eta_text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(11),AMBER)
	ci.draw_string(mono,P.call(26,182),"DONE TODAY  %d" % a.get("done",0),HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(11),TEXT)
	var c = P.call(262,128)
	ci.draw_arc(c,36*s,0,TAU,48,Color(CYAN,0.12),7*s,true)
	if p>0.001: ci.draw_arc(c,36*s,-PI/2,-PI/2+TAU*p,48,CYAN,7*s,true)
	ci.draw_arc(c,44*s,t*1.5,t*1.5+0.9,16,Color(CYAN,0.5),1.5*s,true)
	var pct = "%d%%" % int(p*100)
	var pw = bold.get_string_size(pct,HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(18)).x
	ci.draw_string(bold,c+Vector2(-pw/2,7*s),pct,HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(18),TEXT)
	# Throughput graph.
	rbox(ci,R.call(326,56,300,142),PANEL,int(8*s),EDGE)
	ci.draw_string(mono,P.call(338,74),"THROUGHPUT",HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(10),MUTED)
	var hist = hall.history.get(a.id,[])
	var now = hist[-1] if hist.size()>0 else 0.0
	ci.draw_string(bold,P.call(538,78),"%d ops/s" % int(now),HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(13),st[1])
	var g = R.call(338,86,276,84)
	for k in 4: ci.draw_line(Vector2(g.position.x,g.position.y+g.size.y*k/3.0),Vector2(g.end.x,g.position.y+g.size.y*k/3.0),Color(MUTED,0.18),1)
	if hist.size()>1:
		var pts = PackedVector2Array()
		for k in hist.size():
			pts.append(Vector2(g.position.x+g.size.x*k/float(hall.HISTORY-1),g.end.y-g.size.y*clampf(hist[k]/100.0,0,1)))
		var area = pts.duplicate()
		area.append(Vector2(pts[-1].x,g.end.y))
		area.append(Vector2(pts[0].x,g.end.y))
		ci.draw_colored_polygon(area,Color(st[1],0.14))
		ci.draw_polyline(pts,st[1],2*s,true)
		ci.draw_circle(pts[-1],3.5*s,Color.WHITE)
	var focus = 0.0
	for v in hist: focus += v
	focus = focus/maxf(hist.size(),1)
	ci.draw_string(mono,P.call(338,188),"AVG %d" % int(focus),HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(10),MUTED)
	ci.draw_string(mono,P.call(420,188),"UPLINK ORCHESTRATOR",HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(10),Color(GREEN,0.8))
	# Live console.
	var console_bottom = minf(P.call(0,332).y,content_bottom)
	if console_bottom>P.call(0,208).y:
		rbox(ci,Rect2(P.call(14,208),Vector2(612*s,console_bottom-P.call(0,208).y)),Color("050c11"),int(8*s),EDGE)
	if P.call(0,225).y<console_bottom: ci.draw_string(mono,P.call(26,225),"%s@alderwick:~/desk%02d$ live" % [name.to_lower(),a.id+1],HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(10),Color(GREEN,0.85))
	var lines = hall.consoles.get(a.id,[])
	if run:
		lines = []
		for l in run.lines: lines.append(["live",l[0],l[1]])
		var said = run.text.strip_edges().replace("\n"," ")
		while said.length()>0 and lines.size()<40:
			lines.append(["ai",said.left(70),TEXT])
			said = said.substr(70)
		if run.status in ["starting","running"] and run.text=="" and run.lines.is_empty(): lines.append(["...","waiting for "+str(run.agent)+" on the Core station",MUTED])
		lines.append(["$","%s  ·  $%.4f  ·  %d tool calls" % [run.status,run.usd,run.tools],AMBER])
	var y = 244
	for k in range(maxi(0,lines.size()-6),lines.size()):
		if P.call(0,y+4).y>console_bottom: break
		var line = lines[k]
		ci.draw_string(mono,P.call(26,y),line[0],HORIZONTAL_ALIGNMENT_LEFT,-1,fs.call(11),AMBER)
		ci.draw_string(mono,P.call(74,y),line[1],HORIZONTAL_ALIGNMENT_LEFT,540*s,fs.call(11),line[2])
		y += 15
	if fmod(t,1.0)<0.55 and P.call(0,y+1).y<console_bottom: ci.draw_rect(R.call(74,y-11,7,12),GREEN)
	# Footer ticker.
	if content_bottom>=r.end.y:
		ci.draw_rect(R.call(0,340,640,20),Color("0c1d28"))
		var ticker = "ORCHESTRATOR LINK SECURE   |   HALL OF ORCHESTRATION   |   %d RESIDENTS ONLINE   |   NODE %s-%02d   |   " % [w.agents.size(),w.ROLES[a.id%6].left(3).to_upper(),a.id+1]
		var idx = int(t*7.0)%ticker.length()
		ci.draw_string(mono,P.call(8,354),ticker.substr(idx)+ticker.left(idx),HORIZONTAL_ALIGNMENT_LEFT,624*s,fs.call(10),Color(CYAN,0.7))
