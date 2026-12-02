extends RefCounted

const GROUPS = {
	"Explore": [["Town map","map"],["Town chat","chat"],["Change camera","camera"],["Return home","home"],["Field post","post"],["Help","help"]],
	"Crew": [["Recruit","recruit"],["Recipes","recipes"],["Chat","chat"],["Resident desk","resident"],["Custom resident","new"],["Orchestrator","console"],["Memory","memory"],["Run history","history"],["Skills","skills"],["Second brain","brain"]],
	"Work": [["Quest log","quests"],["Job board","jobs"],["Dashboard","dashboard"],["Town report","report"],["Crew helpers","helpers"],["Workflows","workflow"],["Layout gallery","layouts"]],
	"Connect": [["Inbox","inbox"],["Connections","connections"],["Catalog","catalog"],["Media files","media"],["Phone link","phone"]],
	"Settings": [],
	"System": [["Setup guide","setup"],["Features","features"],["Save game","save"],["Pause menu","pause"]]
}

var expanded = true
var group = "Explore"
var settings_tab = 0
## The resident chat and desk buttons go to: the one you stand next to.
func contact(t):
	return t.explorer.nearest_agent

func draw(t):
	var width = 320
	var x = t.size.x-width-22
	var y = 22
	var header = Rect2(x,y,width if expanded else 162,44)
	if not expanded: header.position.x = t.size.x-header.size.x-22
	if expanded:
		var extra = 0
		if group=="Settings":
			var category = t.menu.SETTING_GROUPS[settings_tab]
			extra = 104+(category[2]-category[1])*38
		elif GROUPS.has(group):
			extra = ceili(GROUPS[group].size()/2.0)*35+3+(60 if group=="Explore" else 0)
		var surface = Rect2(x-6,y-6,width+12,60+GROUPS.size()*37+extra)
		t.panel(surface,"0d2029f5",10,"385760")
		t.tag(surface,"nav:background")
	t.panel(header,"112c35f5",7,"447079")
	t.label(header.position.x+16,y+29,"Town menu",t.fs(19),t.INK,t.serif)
	t.label(header.end.x-32,y+29,"−" if expanded else "+",20,"82e3d5",t.bold)
	t.tag(header,"nav:fold")
	if not expanded: return
	y += 48
	for section in GROUPS:
		var active = section==group
		var r = Rect2(x,y,width,34)
		var id = "nav:section:"+section
		t.panel(r,"23454e" if active or t.hover==id else "10252ef2",5,"45656f")
		t.label(x+14,y+23,section,t.fs(15),t.INK,t.bold)
		t.label(r.end.x-28,y+24,"−" if active else "+",17,"84d8ce",t.bold)
		t.tag(r,id)
		y += 37
		if active: y = content(t,x,y,width)

func content(t,x,y,width):
	if group=="Settings":
		for i in t.menu.SETTING_GROUPS.size():
			var r = Rect2(x+(i%2)*(width/2),y+floori(i/2.0)*32,width/2-3,29)
			t.chip(r,t.menu.SETTING_GROUPS[i][0],"nav:settings:%d" % i,i==settings_tab)
		y += 66
		var category = t.menu.SETTING_GROUPS[settings_tab]
		for i in range(category[1],category[2]):
			var row = t.menu.ROWS[i]
			t.panel(Rect2(x,y,width,36),"10252ef5",4)
			t.label(x+8,y+23,row[1],t.fs(13),t.INK,t.sans,130)
			var value = t.menu.setting_value(row)
			var key = row[0]
			if row[2]=="list":
				t.chip(Rect2(x+141,y+2,width-148,31),value+"  ▾","nav:choose:"+key)
			else:
				t.chip(Rect2(x+141,y+2,36,31),"−","nav:less:"+key)
				t.label(x+188,y+23,value,t.fs(14),t.INK,t.bold)
				t.chip(Rect2(x+width-44,y+2,36,31),"+","nav:more:"+key)
			y += 38
		t.chip(Rect2(x,y,width,32),"AI connection & budget","nav:action:ai")
		return y+38
	var actions = GROUPS[group]
	for i in actions.size():
		var r = Rect2(x+(i%2)*(width/2),y+floori(i/2.0)*35,width/2-3,32)
		t.chip(r,actions[i][0],"nav:action:"+actions[i][1])
	y += ceili(actions.size()/2.0)*35+3
	if group=="Explore":
		t.panel(Rect2(x,y,width,57),"10252ef2",5)
		t.label(x+10,y+18,"Hold to move",t.fs(12),t.MUTED,t.sans)
		for i in 3:
			t.chip(Rect2(x+5+i*104,y+23,101,30),["Turn left","Walk","Turn right"][i],"nav:move:"+["left","walk","right"][i])
		y += 60
	return y

func activate(t,id):
	var value = id.get_slice(":",2)
	match id.get_slice(":",1):
		"move": t.explorer.mouse_travel = value
		"fold": expanded = not expanded
		"section": group = "" if group==value else value
		"settings": settings_tab = int(value)
		"choose": t.menu.choose_setting(value)
		"less": t.menu.change(value,-1)
		"more": t.menu.change(value,1)
		"action": open_action(t,value)
	t.ui.queue_redraw()

func open_action(t,id):
	var explorer = t.explorer
	var resident = contact(t)
	match id:
		"map": t.change_view(explorer.View.ATLAS)
		"chat": t.town_chat.open(resident)
		"camera": t.change_view(explorer.View.CHASE if explorer.mode==explorer.View.EYES else explorer.View.EYES)
		"home": explorer.recall()
		"post": explorer.read_mail()
		"help":
			t.help_open = true
			explorer.active = false
		"resident":
			if t.w.agents.is_empty():
				t.starnet_panel.open("classes","No residents yet. Recruit one to give them a desk.")
				return
			explorer.viewing = maxi(0,resident)
			explorer.active = false
		"new": t.begin_new_resident()
		"recruit": t.starnet_panel.open("classes")
		"recipes": t.starnet_panel.open("recipes")
		"console","helpers","workflow":
			t.orch_open = true
			explorer.active = false
			if id=="helpers": t.open_helper_panel(-1)
			if id=="workflow": t.open_workflow_picker()
		"memory": t.open_memory(resident)
		"history": t.open_history(resident)
		"skills": t.open_skills()
		"brain": t.open_brain()
		"quests","jobs": t.open_log(id)
		"dashboard": t.open_dashboard()
		"report": t.open_report()
		"layouts": t.open_layouts()
		"inbox": t.open_inbox()
		"connections": t.open_connectors()
		"catalog": t.open_catalog()
		"media": t.open_media()
		"phone": t.open_phone()
		"setup": t.open_setup()
		"features": t.open_features()
		"save":
			t.w.save_game()
			t.menu.say("Game saved")
		"pause": t.menu.open("pause")
		"ai":
			t.menu.back_to = "close"
			t.menu.open("settings")
			t.menu.open_ai()
