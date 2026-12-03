extends RefCounted
## Walking view, factory toolbar, progress panel and crew rail.

const MUTED = "8fb0bd"   # the dimmest text on these dark panels
static var idle_open = false   # the crew rail lists idle residents one by one

## A small key label with its right edge at x. Returns its width.
static func keycap(t,x,cy,label):
	var points = t.fs(11)
	var wide = maxf(24.0,t.bold.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x+14)
	var r = Rect2(x-wide,cy-11,wide,22)
	t.panel(r,"142a34",5,"46727e")
	t.label(r.position.x+7,cy+points*0.36,label,points,"c8e2ea",t.bold)
	return wide

static func field_button(t,r,title,id):
	t.panel(r,"0c1a22e6" if t.hover!=id else "1d3a46",5,"2d5a68" if t.hover!=id else "5ef2ff")
	t.label(r.position.x+12,r.position.y+22,title,14,"eaf9ff",t.bold)
	t.tag(r,id)

static func factory_hud(t,cx,dark,gold,ivory):
	var f = t.w.factory
	var staffed = 0
	var stations = 0
	for c in f.blocks:
		if f.blocks[c].type=="station":
			stations += 1
			if f.blocks[c].get("worker",-1)>=0: staffed += 1
	var r = Rect2(23,242 if t.progress_expanded else 156,257,112)
	t.panel(r,dark,7)
	t.label(r.position.x+16,r.position.y+24,"THE WORKS  /  LIVE",11,gold,t.mono)
	var rows = [["Tasks in",f.received],["Shipped",f.delivered],["In flight",f.items.size()],["Stations staffed","%d / %d" % [staffed,stations]]]
	for i in rows.size():
		t.label(r.position.x+16,r.position.y+48+i*18,rows[i][0],13,"b9cbc3")
		t.label(r.position.x+170,r.position.y+48+i*18,str(rows[i][1]),13,ivory,t.mono)
	if not f.build_mode: return
	# Build toolbar: six block slots, rotation and controls.
	var slot = 98.0
	var total = slot*f.TYPES.size()
	var y = t.size.y-178
	var x0 = cx-total/2
	t.panel(Rect2(x0-12,y-12,total+24,92),"132532f0",9,"3d6170")
	var colours = ["54ebde","8e9ca1","9f91ff","ffab73","c36f4c","ffab73"]
	for i in f.TYPES.size():
		var rr = Rect2(x0+i*slot+4,y,slot-8,58)
		t.tag(rr,"buildslot:%d" % i)
		t.panel(rr,"2d5a68" if f.tool==i else "1b3340",6,"7aebe1" if f.tool==i else "2d4a57")
		t.dot(rr.position+Vector2(16,18),6,colours[i])
		t.label(rr.position.x+28,rr.position.y+22,str(i+1),13,gold,t.mono)
		t.label(rr.position.x+10,rr.position.y+46,f.LABELS[i],13,ivory,t.bold)
	t.button_bar([["Rotate · "+["S","E","N","W"][f.rot],"buildrotate"],["Station role","buildrole"],["Exit build mode","buildexit"]],x0+12,y+61,total-24)
	if f.hover!=null and f.blocks.has(f.hover):
		var b = f.blocks[f.hover]
		var info = f.LABELS[f.TYPES.find(b.type)]+(("  ·  "+t.w.ROLES[b.role]+" role") if b.type=="station" else "")
		var iw = t.bold.get_string_size(info,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+28
		field_button(t,Rect2(cx-iw/2,y-52,iw,32),info,"")

static func activity_target(t):
	var active = null
	for id in t.starnet.runs:
		if t.starnet.runs[id].get("consent")!=null: return id
		if active==null and t.starnet.run_active(id): active = id
	return active

static func field_progress(t):
	var x = 23
	var y = 109
	var header_box = Rect2(x,y,257,34)
	if not t.progress_expanded:
		t.panel(header_box,"10252ef2",7,"45656f")
		t.label(x+15,y+23,"Town progress",t.fs(15),t.INK,t.bold)
		t.label(x+228,y+23,"+",18,"7aebe1",t.bold)
		t.tag(header_box,"progress")
		return
	var task = "Crew idle"
	var detail = ""
	var who = activity_target(t)
	var state = ["idle",MUTED]
	if who!=null:
		state = t.crew_state(who)
		task = t.starnet.name_of(who)+" · "+str(state[0]).capitalize()
		var rec = t.starnet.runs.get(who,{})
		detail = str(rec.get("display_prompt",rec.get("prompt",""))).replace("\n"," ")
	var title = "Explore workplaces"
	var done = t.explorer.visited.size()
	var total = 6
	var plan = t.starnet.quest_refresh.state
	if str(plan.get("goal","")).strip_edges()!="":
		title = plan.goal
		total = plan.steps.size()
		done = plan.steps.filter(func(step): return step.done).size()
	for quest in t.starnet.quests.items:
		if quest.status!="open": continue
		title = quest.title
		total = quest.steps.size()
		done = quest.steps.filter(func(step): return step.done).size()
		break
	t.panel(Rect2(x,y,257,100 if detail=="" else 122),"0c1a22ed",7,"2d5a68")
	t.label(x+15,y+22,"TOWN PROGRESS",11,"7aebe1",t.mono)
	t.label(x+228,y+23,"−",18,"7aebe1",t.bold)
	t.tag(header_box,"progress")
	t.label(x+15,y+46,t.ellipsize(title,t.bold,16,173),16,t.INK,t.bold)
	t.label(x+196,y+45,("%d/%d" % [done,total]) if total else "Open",13,MUTED,t.mono)
	t.rect(Rect2(x+15,y+56,227,4),"29444d")
	if total and done: t.rect(Rect2(x+15,y+56,227.0*done/total,4),"7aebe1")
	if who!=null:
		var target = "activity:%d" % who
		var row = Rect2(x+6,y+64,245,30 if detail=="" else 51)
		t.panel(row,"203f49" if t.hover==target else "122a34",5)
		t.tag(row,target)
		t.label(x+231,y+84,"›",18,"7aebe1",t.bold)
	t.label(x+15,y+84,t.ellipsize(task,t.sans,t.fs(14),205),t.fs(14),state[1],t.sans)
	if detail!="": t.label(x+15,y+106,t.ellipsize(detail,t.sans,13,215),13,MUTED,t.sans)

## StarNet's CREW rail: the Orchestrator and every resident, who is working, on what, for how long, and who needs you.
## A row opens their chat; Recruit opens the class list.
static func crew_order(t):
	var order = range(t.w.agents.size())
	var priority = {"needs you":0,"working":1,"failed":2}
	var ranks = order.map(func(i): return priority.get(t.crew_state(i)[0],3))
	order.sort_custom(func(a,b): return a<b if ranks[a]==ranks[b] else ranks[a]<ranks[b])
	return [-1]+order

## A small "Lv N" badge after a crew member's name; clicking it opens their run history, where growth is explained.
static func level_badge(t,x,y,resident_name,target):
	var text = t.starnet.growth.badge(resident_name)
	var wide = t.mono.get_string_size(text,HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(11)).x+12
	var r = Rect2(x,y,wide,18)
	t.panel(r,"4a3d14" if t.hover==target else "2f2810",4,"d6a640")
	t.tag(r,target)
	t.label(x+6,y+14,text,t.fs(11),"ffe2a8",t.mono)

## What a resident does, in a few words: their class, or their desk role.
static func class_line(t,i):
	if i<0: return "Leads the crew"
	var c = t.starnet.classes.class_of(t.w.NAMES[i])
	return c.name if not c.is_empty() else t.w.ROLES[i%6]

## Name and level on the first line; a second line for the state and time when there is one, then the task.
static func rail_card_height(t,i):
	var height = 46 if t.crew_state(i)[0]=="idle" else 68
	return height+(30 if t.starnet.runs.get(i,{}).get("consent")!=null else 0)

## One working, waiting or failed resident (and the Orchestrator): state, time and task, with Allow / Deny when they ask.
static func rail_card(t,x,y,width,i,pulse):
	var state = t.crew_state(i)
	var rec = t.starnet.runs.get(i,{})
	var ask = rec.get("consent")
	var r = Rect2(x,y,width,rail_card_height(t,i)-4)
	var target = "crewrow:%d" % i
	t.panel(r,"203f49" if t.hover==target else "0c1a22e6",6,"d6a640" if state[0]=="needs you" else "2f5560")
	t.tag(r,target)
	var live = state[0]=="working"
	var tint = MUTED if state[0]=="idle" else state[1]
	t.dot(Vector2(x+13,y+15),(3.5+1.8*pulse) if live else 4.5,tint)
	var title = t.starnet.name_of(i)
	var badge = t.starnet.growth.badge(title)
	var badge_width = t.mono.get_string_size(badge,HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(11)).x+12
	t.label(x+26,y+20,t.ellipsize(title,t.bold,t.fs(14),width-40-badge_width),t.fs(14),t.INK,t.bold)
	level_badge(t,x+width-badge_width-8,y+5,title,"crewlevel:%d" % i)
	var line = ""
	var detail = ""
	if live or ask!=null:
		var seconds = int((Time.get_ticks_msec()-int(rec.get("t0",Time.get_ticks_msec())))/1000.0)
		line = ("needs your OK" if ask!=null else state[0])+"  ·  %d:%02d" % [seconds/60,seconds%60]
		detail = str(rec.get("step","")) if rec.get("step","")!="" else str(rec.get("display_prompt",rec.get("prompt",""))).replace("\n"," ")
	elif state[0] in ["done","failed"]:
		line = state[0]
		detail = str(rec.get("display_prompt",rec.get("prompt",""))).replace("\n"," ")
	else: line = class_line(t,i)
	var line_color = tint if state[0]!="idle" else "b4d0da"
	t.label(x+26,y+39,t.ellipsize(line,t.mono if state[0]!="idle" else t.sans,t.fs(12),width-36),t.fs(12),line_color,t.mono if state[0]!="idle" else t.sans)
	var below = 58
	if detail!="":
		t.label(x+26,y+58,t.ellipsize(detail,t.sans,t.fs(12),width-36),t.fs(12),"b4d0da",t.sans)
		below = 68
	if ask==null: return
	if not t.rail_asks.has(i) or not is_same(t.rail_asks[i][0],ask): t.rail_asks[i] = [ask,Time.get_ticks_msec()]
	if ask.get("tool")=="brief.ask": t.chip(Rect2(x+26,y+below,76,22),"Answer","railask:%d" % i)
	else:
		t.chip(Rect2(x+26,y+below,70,22),"Allow","railallow:%d" % i)
		t.chip(Rect2(x+102,y+below,64,22),"Deny","raildeny:%d" % i)

## One idle resident on a single line.
static func rail_line(t,x,y,width,i):
	var r = Rect2(x,y,width,26)
	var target = "crewrow:%d" % i
	if t.hover==target: t.panel(r,"203f49",6)
	t.dot(Vector2(x+13,y+13),3.5,MUTED)
	var title = t.starnet.name_of(i)
	var detail = class_line(t,i)
	var room = width-110
	t.label(x+26,y+18,title,t.fs(14),"d5e9f0",t.bold,minf(90,room))
	t.label(x+width-8-minf(width-118,t.sans.get_string_size(detail,HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(12)).x),y+18,detail,t.fs(12),MUTED,t.sans,width-118)
	t.tag(r,target)

static func field_crew(t,top,limit):
	var x = 23
	var width = 257
	var working = 0
	var asking = 0
	for i in range(-1,t.w.agents.size()):
		var state = t.crew_state(i)[0]
		if state=="working": working += 1
		elif state=="needs you": asking += 1
	var header = Rect2(x,top,width,34)
	t.panel(header,"10252ef2",7,"45656f")
	t.label(x+14,top+22,"CREW",t.fs(12),"7aebe1",t.mono)
	var summary = ("%d working" % working if working else "all idle")+(" · %d need you" % asking if asking else "")
	t.label(x+60,top+22,summary,t.fs(12),"ffc65e" if asking else "b4d0da",t.sans,166)
	t.label(x+width-28,top+23,"−" if t.crew_expanded else "+",18,"7aebe1",t.bold)
	t.tag(header,"crew_fold")
	if not t.crew_expanded: return
	var y = top+40
	var bottom = limit-40   # room for the recruit button
	var order = crew_order(t)
	var busy = order.filter(func(i): return i<0 or t.crew_state(i)[0]!="idle")
	var idle = order.filter(func(i): return not busy.has(i))
	var pulse = 0.55+0.45*sin(Time.get_ticks_msec()*0.007)
	var hidden = 0
	for i in busy:
		var tall = rail_card_height(t,i)
		if y+tall>bottom:
			hidden += 1
			continue
		rail_card(t,x,y,width,i,pulse)
		y += tall
	# Few idle residents are listed; many fold into one row that opens the full list.
	var listed = idle_open or idle.size()<=3
	if not idle.is_empty() and not listed:
		var fold = Rect2(x,y,width,30)
		t.panel(fold,"203f49" if t.hover=="nav:idle:toggle" else "0f2229e6",6,"2f5560")
		t.label(x+14,y+20,"▸  %d idle" % idle.size(),t.fs(14),"d5e9f0",t.bold)
		t.label(x+width-58,y+20,"Show",t.fs(12),"7aebe1",t.mono)
		t.tag(fold,"nav:idle:toggle")
		y += 34
	elif listed:
		var head = 30 if idle.size()>3 else 0
		var count = mini(idle.size(),maxi(0,int((bottom-y-head)/27)))
		t.panel(Rect2(x,y,width,head+count*27+4),"0c1a22e6",6,"24434f")
		if idle.size()>3:
			var fold = Rect2(x,y,width,28)
			t.label(x+8,y+19,"▾  %d idle" % idle.size(),t.fs(13),"b4d0da",t.bold)
			t.label(x+width-50,y+19,"Hide",t.fs(12),"7aebe1",t.mono)
			t.tag(fold,"nav:idle:toggle")
			y += 30
		for i in idle:
			if y+26>bottom:
				hidden += 1
				continue
			rail_line(t,x,y,width,i)
			y += 27
	if hidden>0:
		t.label(x+10,y+14,"+%d more in Town chat" % hidden,t.fs(12),MUTED,t.sans)
		y += 20
	if t.w.agents.size()<t.w.hall.MAX_DESKS:
		t.chip(Rect2(x,y+4,width,32),"+ Recruit a specialist" if t.w.agents.size() else "+ Recruit your first resident","crew_recruit")

## "N need you" under the compass while anything waits on the player; it opens the Needs you list.
static func needs_chip(t,cx):
	var waiting = t.screens.needs.count()
	if waiting==0: return
	var title = "%d need%s you" % [waiting,"s" if waiting==1 else ""]
	var width = t.bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+40
	var r = Rect2(cx-width/2,68,width,30)
	t.panel(r,"3a2a0cf2" if t.hover!="needs" else "5a4214f2",15,"ffc65e")
	t.dot(Vector2(r.position.x+15,r.get_center().y),4.0,"ffc65e")
	t.label(r.position.x+26,r.position.y+20,title,14,"ffe2a8",t.bold)
	t.tag(r,"needs")

## The keys that matter while walking, as small buttons at the bottom right. Each does what its key does.
static func key_strip(t,right,y):
	var items = [["C","Chat","chat"],["M","Map","map"],["F1","Help","help"],["Esc","Pause","pause"]]
	var widths = items.map(func(item): return t.bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(11)).x+14+t.bold.get_string_size(item[1],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(14)).x+34)
	var x = right
	for n in range(items.size()-1,-1,-1):
		var id = "nav:action:"+items[n][2]
		var r = Rect2(x-widths[n],y,widths[n],36)
		t.panel(r,"1d3a46" if t.hover==id else "0c1a22e6",8,"5ef2ff" if t.hover==id else "2d5a68")
		var cap = keycap(t,r.position.x+12+maxf(24.0,t.bold.get_string_size(items[n][0],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(11)).x+14),r.get_center().y,items[n][0])
		t.label(r.position.x+12+cap+8,r.get_center().y+5,items[n][1],t.fs(14),"f2fbff",t.bold)
		t.tag(r,id)
		x -= widths[n]+6

static func draw(t):
	# A full-screen panel owns the screen: the HUD steps back instead of bleeding through.
	if t.town_chat.visible or t.starnet_panel.visible:
		t.rect(Rect2(Vector2.ZERO,t.size),"02080cb8")
		return
	var gold = "7aebe1"
	var ivory = "eaf9ff"
	var dark = "0c1a22e6"
	var cx = t.size.x*0.5
	t.panel(Rect2(23,22,257,77),dark,7)
	t.emblem(Vector2(53,56),18,gold)
	t.line(Vector2(80,35),Vector2(80,85),"2d5a68")
	t.label(94,47,"ALDERWICK  /  HOME",12,gold,t.mono)
	t.tag(Rect2(23,22,257,77),"work_home")
	t.label(93,78,t.explorer.district(),24,ivory,t.serif)
	# A heading strip displays the compass bearing of the camera.
	t.panel(Rect2(cx-112,23,224,39),"0c1a22e6",5,"2d5a68")
	var bearing = fposmod(-rad_to_deg(t.explorer.yaw),360)
	for i in 24:
		var offset = wrapf(i*15-bearing,-180,180)
		if abs(offset)>44: continue
		var x = cx+offset*2.25
		if i%3==0:
			var letter = ["N","NE","E","SE","S","SW","W","NW"][int(i/3.0)]
			t.label(x-5,48,letter,14,ivory,t.mono)
		else: t.line(Vector2(x,38),Vector2(x,43),"7d9ba8")
	t.ui.draw_colored_polygon(PackedVector2Array([Vector2(cx-4,58),Vector2(cx+4,58),Vector2(cx,52)]),Color(gold))
	var left_y = (241 if t.progress_expanded else 156)+(125 if t.w.factory.inside(t.explorer.position) else 0)
	if t.explorer.dispatched and not t.explorer.mail_read:
		field_button(t,Rect2(23,left_y,222,35),"Read Dispatch Hall post","mail")
		left_y += 45
	if t.explorer.mode==t.explorer.View.EYES: t.dot(t.size*0.5,2.3,"f5eed4ca")
	var foot = t.size.y-78
	t.panel(Rect2(23,foot,313,54),dark,7)
	t.dot(Vector2(43,foot+18),3.2,"6dffb0")
	t.label(54,foot+22,"HABITAT  /  LIVE",11,gold,t.mono)
	var leisure = 0
	var working = 0
	for a in t.w.agents:
		if a.leisure=="playing": leisure+=1
		elif not a.walk: working+=1
	t.label(38,foot+42,"%d work   /   %d walk   /   %d play" % [working,t.w.agents.size()-working-leisure,leisure],15,ivory)
	t.label(259,foot+35,t.time_text(t.w.seconds),14,gold,t.mono)
	field_progress(t)
	field_crew(t,left_y,foot-10)
	needs_chip(t,cx)
	key_strip(t,t.size.x-22,t.size.y-60)
	if not t.minimized_panel.is_empty():
		field_button(t,Rect2(t.size.x-224,t.size.y-106,202,35),"Reopen "+str(t.minimized_panel.title),"resume_reader")
	if t.w.factory.inside(t.explorer.position): factory_hud(t,cx,dark,gold,ivory)
	var prompt = ""
	if t.w.factory.build_mode: pass
	elif t.w.factory.inside(t.explorer.position) and t.explorer.nearest_agent<0: prompt = "B   Build mode"
	elif t.w.core.inside(t.explorer.position) and t.w.core.nearest_unit(t.w.camera.global_position,-t.w.camera.global_basis.z)>=0:
		prompt = "E   Read module  "+t.w.core.units[t.w.core.nearest_unit(t.w.camera.global_position,-t.w.camera.global_basis.z)][0].name
	elif t.explorer.nearest_desk>=0: prompt = "E   Read "+t.w.NAMES[t.explorer.nearest_desk]+"'s screen"
	elif t.explorer.nearest_agent>=0: prompt = "E   Speak to "+t.w.NAMES[t.explorer.nearest_agent]
	elif t.explorer.nearest_neighbor>=0: prompt = "E   Speak to "+t.w.boroughs.locals[t.explorer.nearest_neighbor].name
	elif t.explorer.nearest_site>=0: prompt = "E   Inspect "+t.w.PLACES[t.explorer.nearest_site]
	elif t.explorer.position.distance_to(Vector3(5.1,0,44))<4: prompt = "E   Read waystone"
	if prompt!="":
		var key = prompt.get_slice("   ",0)
		var words = prompt.substr(key.length()).strip_edges()
		var width = t.bold.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(15)).x+70
		var r = Rect2(cx-width/2,t.size.y-131,width,38)
		var id = "build" if prompt=="B   Build mode" else "interact"
		t.panel(r,"1d3a46" if t.hover==id else "0c1a22ec",8,"5ef2ff")
		keycap(t,r.position.x+38,r.get_center().y,key)
		t.label(r.position.x+50,r.get_center().y+5,words,t.fs(15),"f2fbff",t.bold)
		t.tag(r,id)
	if t.explorer.message_time>0:
		var width = minf(620,t.size.x-55)
		var r = Rect2(cx-width/2,t.size.y-238,width,88)
		t.panel(r,"0c1a22f2",7,"2d5a68")
		t.label(r.position.x+20,r.position.y+32,t.explorer.interaction,23,t.INK,t.serif)
		t.label(r.position.x+20,r.position.y+60,t.explorer.detail,15,MUTED,t.sans,width-36)
	if t.w.seconds<16 and t.explorer.message_time<=0 and not t.help_open and prompt=="" and not t.orch_open and not t.reader_body.visible:
		t.panel(Rect2(cx-181,t.size.y-124,362,30),"0c1a22d9",5)
		t.label(cx-167,t.size.y-104,"WASD to walk    ·    Hold right mouse to look",15,ivory)
	if not t.help_open and not t.reader_body.visible and not t.orch_open and t.explorer.viewing<0 and not t.town_chat.visible and not t.starnet_panel.visible:
		t.walking_menu.draw(t)
	if t.help_open:
		t.hits.clear()
		t.rect(Rect2(Vector2.ZERO,t.size),"02080ca0")
		var r = Rect2(cx-231,t.size.y*0.5-175,462,350)
		t.panel(r,"0c1a22f5",9,"2d5a68")
		t.label(r.position.x+25,r.position.y+42,"Field controls",27,t.INK,t.serif)
		var rows = [["W A S D  /  Shift","Walk / run"],["Right mouse  /  arrows","Look around"],["M","Town desk (map)"],["E","Talk, inspect, read a PC screen"],["B","Build mode in the Works"],["H","Return to Southgate Ward"],["R","Read a field message"],["O","Orchestrator console"],["Esc","Pause menu  /  close"]]
		for j in rows.size():
			var y = r.position.y+78+j*29
			t.label(r.position.x+25,y,rows[j][0],14,"7aebe1",t.mono)
			t.label(r.position.x+229,y,rows[j][1],14,t.INK)
		t.label(r.position.x+25,r.end.y-15,"Workplaces visited   %d / 6" % t.explorer.visited.size(),13,MUTED)
		field_button(t,Rect2(r.end.x-100,r.position.y+12,80,32),"Close","help")
