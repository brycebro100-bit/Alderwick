extends RefCounted
## Directory, map labels and selection details for the town atlas.

static func draw(t):
	t.rect(Rect2(0,0,t.size.x,t.header),"08141b")
	t.line(Vector2(0,t.header),Vector2(t.size.x,t.header),"2d5a68")
	t.panel(Rect2(22,17,42,42),"12303b",11,"5ef2ff")
	t.emblem(Vector2(43,39),18,"5ef2ff")
	t.chip(Rect2(74,20,156,35),"Home  [F2]","work_home")
	t.line(Vector2(242,23),Vector2(242,53),"24434f")
	t.chip(Rect2(259,21,150,33),"Return to town  [M]","return")
	t.chip(Rect2(420,21,86,33),"Chat","chat")
	var status_x = t.size.x-341
	t.dot(Vector2(status_x,38),4,"b7ca84" if t.w.speed>0 else "dfb77a")
	t.label(status_x+12,43,"Town live" if t.w.speed>0 else "Paused",15,"cfe6ee",t.bold)
	t.line(Vector2(t.size.x-232,24),Vector2(t.size.x-232,52),"24434f")
	t.label(t.size.x-214,43,"DAY %02d" % (1+int((540+t.w.seconds*1.7)/1440)),14,"7d9ba8",t.mono)
	t.label(t.size.x-142,44,t.time_text(t.w.seconds),18,"eaf9ff",t.mono)
	t.chip(Rect2(t.size.x-72,21,50,33),"Ⅱ" if t.w.speed>0 else "▶","pause",false)
	t.rect(Rect2(0,t.header,t.side,t.size.y-t.header-t.footer),t.PAPER)
	t.label(23,t.header+38,"Town desk",29,t.INK,t.serif)
	t.label(24,t.header+64,"6 workplaces   /   %d agents" % t.w.agents.size(),14,t.MUTED)
	var tabs_y = t.header+86
	for i in 4:
		var tw = (t.side-42)/4
		var r = Rect2(21+i*tw,tabs_y,tw,34)
		if t.tab==i: t.panel(r,"18323d",5,"2d5a68")
		t.label(r.position.x+7,r.position.y+22,["Places","People","Journal","Core"][i],14,t.INK if t.tab==i else t.MUTED,t.bold if t.tab==i else t.sans)
		t.tag(r,"tab:%d" % i)
	var y = tabs_y+62
	var systems = starnet_systems(t)
	if t.tab==3:
		var col = {"connected":"6dffb0","searching":"ffc65e","error":"ff8a7a","off":"7d9ba8"}[t.starnet.state]
		t.dot(Vector2(28,y-4),4,col)
		t.label(38,y,"CORE  ·  "+t.starnet.state.to_upper(),12,col,t.mono)
		t.label(24,y+18,t.starnet.detail.left(44),11,t.MUTED)
		t.label(24,y+34,"%d modules  ·  %d systems" % [t.starnet.catalog.get("count",0),systems.size()],11,t.MUTED,t.mono)
		y += 40
	else: t.label(24,y,["WORKPLACE DIRECTORY","RESIDENT DIRECTORY","TOWN JOURNAL",""][t.tab],12,t.MUTED,t.mono)
	y += 13
	var rowh = [56,40,61,46][t.tab]
	t.list_rect = Rect2(12,y,t.side-24,t.size.y-t.footer-63-y-(40 if t.tab==1 else 0))
	var count = [6,t.w.agents.size(),t.w.events.size(),systems.size()][t.tab]
	var capacity = maxi(1,int(t.list_rect.size.y/rowh))
	t.scroll = clampi(t.scroll,0,maxi(0,count-capacity))
	for i in range(t.scroll,mini(count,t.scroll+capacity)):
		var r = Rect2(12,y,t.side-24,rowh-2)
		var id = "%s:%d" % [["place","agent","event","system"][t.tab],i]
		if (t.tab<2 or t.tab==3) and (t.hover==id or (t.selected==i and t.selected_type==["place","agent","event","system"][t.tab])):
			t.panel(r,"16303b",6)
		if t.tab==0:
			t.stamp(Vector2(44,y+26),i)
			t.label(73,y+23,str(i+1)+"  "+t.w.PLACES[i],16,t.INK,t.bold)
			t.label(73,y+42,("Visited" if t.explorer.visited.has(i) else "Not visited")+"  ·  "+t.w.ROLES[i],13,t.MUTED)
			t.label(t.side-40,y+33,"›",21,t.MUTED)
			t.tag(r,id)
		elif t.tab==1:
			t.dot(Vector2(36,y+18),12,t.w.TONES[i%6])
			t.label(32,y+23,t.w.NAMES[i].left(1),13,"ffffff",t.bold)
			t.label(58,y+22,t.w.NAMES[i],15,t.INK,t.bold)
			t.label(t.side-102,y+22,t.w.recreation.VERBS[t.w.agents[i].activity] if t.w.agents[i].leisure=="playing" else ("Walking" if t.w.agents[i].walk else ("At desk" if t.w.agents[i].at_desk else "Working")),13,t.MUTED)
			t.tag(r,id)
		elif t.tab==3:
			var sysname = systems[i][0]
			var st = t.starnet.system_status(sysname)
			t.dot(Vector2(30,y+15),5,st[1].to_html(false))
			t.label(44,y+20,sysname,14,t.INK,t.bold)
			t.label(t.side-60,y+20,str(systems[i][1]),12,t.MUTED,t.mono)
			t.label(44,y+37,st[0].left(36),11,t.MUTED)
			t.tag(r,id)
		else:
			t.label(24,y+16,t.time_text(t.w.events[i][0]),12,t.MUTED,t.mono)
			var msg = t.w.events[i][1]
			var wrap = msg.rfind(" ",30) if msg.length()>32 else -1
			t.label(24,y+34,msg.substr(0,wrap) if wrap>0 else msg,14,t.INK,t.sans,t.side-46)
			if wrap>0: t.label(24,y+51,msg.substr(wrap+1),14)
		y+=rowh
		t.line(Vector2(24,y-1),Vector2(t.side-24,y-1),t.LINE)
	if count>capacity:
		var nav_y = t.size.y-t.footer-54
		t.chip(Rect2(23,nav_y,38,29),"↑","up")
		t.chip(Rect2(66,nav_y,38,29),"↓","down")
		t.label(116,nav_y+20,"%d–%d / %d" % [t.scroll+1,min(count,t.scroll+capacity),count],12,t.MUTED,t.mono)
	else:
		t.dot(Vector2(28,t.size.y-t.footer-29),4,"6dffb0" if t.starnet.connected() else "78966a")
		t.label(40,t.size.y-t.footer-24,"Live Core link" if t.starnet.connected() else "Local simulation",14,t.MUTED)
	if t.tab==1:
		var full = t.w.agents.size()>=t.w.hall.MAX_DESKS
		t.chip(Rect2(23,t.size.y-t.footer-96,t.side-46,32),"Hall is full (48 desks)" if full else "+  Add resident  (interview, then a desk)","addres",false)
	draw_map(t,systems)
	t.rect(Rect2(0,t.size.y-t.footer,t.size.x,t.footer),"08141b")
	t.line(Vector2(0,t.size.y-t.footer),Vector2(t.size.x,t.size.y-t.footer),"2d5a68")
	t.label(24,t.size.y-12,"ALDERWICK  /  TOWN VIEW",12,"7d9ba8",t.mono)
	t.label(t.side+18,t.size.y-12,"Drag to pan    ·    Scroll to zoom    ·    Space to pause    ·    Esc menu",13,"7d9ba8")
	t.label(t.size.x-135,t.size.y-12,"GODOT   /   3D",12,t.MUTED,t.mono)

static func system_panel(t,systems,left,y,wide):
	if t.selected>=systems.size(): return
	var sysname = systems[t.selected][0]
	var st = t.starnet.system_status(sysname)
	t.label(left+15,y+21,"CORE SYSTEM  /  %d MODULES" % systems[t.selected][1],12,t.MUTED,t.mono)
	t.label(left+15,y+48,sysname,23,t.INK,t.serif)
	t.label(left+wide-26,y+24,"×",21,t.MUTED)
	t.tag(Rect2(left+wide-43,y,43,39),"close")
	t.label(left+15,y+70,st[0].left(46),13,st[1].to_html(false))
	var names = []
	for m in t.starnet.catalog.get("modules",[]):
		if m.system==sysname: names.append(m.name)
	t.label(left+15,y+92,", ".join(PackedStringArray(names.slice(0,6))).left(52)+("…" if names.size()>6 else ""),12,t.MUTED,t.mono)

static func starnet_systems(t):
	var out = []
	var sys = t.starnet.catalog.get("systems",{})
	for k in sys: out.append([k,int(sys[k])])
	out.sort_custom(func(a,b): return a[1]>b[1])
	return out

static func draw_map(t,systems):
	var left = t.side+21
	var top = t.header+19
	t.panel(Rect2(left,top,167,58),"0d1a22e6",8,"2d5a68")
	t.label(left+15,top+19,"TOWN ATLAS",11,t.MUTED,t.mono)
	t.label(left+15,top+44,"Alderwick",23,t.INK,t.serif)
	t.chip(Rect2(t.size.x-200,top,86,32),"Labels","labels",t.labels)
	t.chip(Rect2(t.size.x-105,top,84,32),"Dusk" if not t.w.night else "Daylight","light",t.w.night)
	if t.labels:
		for k in 5:
			var center = Vector3.ZERO if k==4 else t.w.boroughs.CENTRES[k]
			var name_text = "The Common" if k==4 else t.w.boroughs.NAMES[k]
			var point = t.project(center)
			var wide = t.bold.get_string_size(name_text,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+24
			var box = Rect2(point-Vector2(wide/2,16),Vector2(wide,27))
			if t.map_rect.encloses(box) and box.position.y>top+65 and box.end.y<t.map_rect.end.y-68 and (k!=4 or t.w.zoom<1.7):
				t.panel(box,"213d45f5",5)
				t.label(box.position.x+12,box.position.y+19,name_text,14,"f6f1de",t.bold)
				t.tag(box,"district:%d" % k)
		for i in 6:
			var p = t.project(t.w.sites[i]+Vector3(0,0.1,2.82))
			if t.w.zoom<1.7:
				var marker_box = Rect2(p-Vector2(9,9),Vector2(18,18))
				if t.map_rect.encloses(marker_box) and marker_box.position.y>top+62 and marker_box.end.y<t.map_rect.end.y-66:
					t.panel(marker_box,"405a4b" if t.explorer.visited.has(i) else "8a5d1f",5,"d8ded9")
					t.label(marker_box.position.x+5,marker_box.position.y+14,str(i+1),12,"ffffff",t.bold)
					t.tag(marker_box,"place:%d" % i)
				continue
			var title = ("✓ " if t.explorer.visited.has(i) else "○ ")+t.w.PLACES[i]
			var tw = t.bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,13).x
			var r = Rect2(p-Vector2(tw*0.5+12,0),Vector2(tw+24,24))
			if not t.map_rect.encloses(r) or r.position.y<top+62 or r.end.y>t.map_rect.end.y-66: continue
			t.panel(r,"1f7f8e" if t.selected_type=="place" and t.selected==i else "0d1a22e6",6,"2d5a68")
			t.dot(r.position+Vector2(8,12),2.8,"78966a" if t.explorer.visited.has(i) else "ffc65e")
			t.label(r.position.x+15,r.position.y+17,title,13,"ffffff" if t.selected_type=="place" and t.selected==i else t.INK,t.bold)
			t.tag(r,"place:%d" % i)
	var marker = t.project(t.explorer.position+Vector3.UP*1.86)
	if t.map_rect.grow(-42).has_point(marker) and marker.y>top+70:
		t.dot(marker,7,"5ef2ff")
		t.dot(marker,4,"08141b")
		t.label(marker.x+11,marker.y+4,"You",13,t.INK,t.bold)
	var bottom = t.map_rect.end.y-50
	t.chip(Rect2(left,bottom,44,32),"−","minus")
	t.chip(Rect2(left+48,bottom,44,32),"+","plus")
	t.chip(Rect2(left+96,bottom,65,32),"Home","home")
	t.chip(Rect2(t.size.x-83,bottom,61,32),str(int(t.playing))+"×","speed")
	t.bottom_panel = Rect2()
	if t.selected>=0:
		var wide = minf(370,t.map_rect.size.x-40)
		t.bottom_panel = Rect2(left,bottom-123,wide,111)
		t.panel(t.bottom_panel,"0d1a22f2",9,"2d5a68")
		var y = t.bottom_panel.position.y
		if t.selected_type=="system":
			system_panel(t,systems,left,y,wide)
			return
		var who = t.selected_type=="agent"
		var idx = t.selected%6
		t.label(left+15,y+21,t.w.ROLES[idx].to_upper()+"  /  "+("RESIDENT" if who else "WORKPLACE"),12,t.MUTED,t.mono)
		t.label(left+15,y+48,t.w.NAMES[t.selected] if who else t.w.PLACES[t.selected],23,t.INK,t.serif)
		t.label(left+wide-26,y+24,"×",21,t.MUTED)
		t.tag(Rect2(left+wide-43,y,43,39),"close")
		if who:
			var a = t.w.agents[t.selected]
			t.label(left+15,y+71,t.w.recreation.describe(a),14)
			t.chip(Rect2(left+15,y+77,105,28),"Unfollow" if t.w.follow==t.selected else "Follow agent","follow",t.w.follow==t.selected)
			t.chip(Rect2(left+126,y+77,92,28),"View PC","viewpc")
		else:
			t.label(left+15,y+70,t.w.JOBS[t.selected],14)
			for j in 2:
				var id = t.selected+6*j
				if id>=t.w.agents.size(): break
				t.chip(Rect2(left+15+j*96,y+77,87,28),t.w.NAMES[id]+"  ›","agent:%d" % id)
