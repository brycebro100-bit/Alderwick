extends RefCounted
## The Town menu: a small launcher in the corner that opens one grouped panel. Groups sit in a rail on the left;
## the chosen group's actions are one tidy list on the right, with the key that does the same thing as a keycap.

const FieldHud = preload("res://field_hud.gd")
const GROUPS = {
	"Explore": [["Town map","map"],["Town chat","chat"],["Home screen","work_home"],["Change camera","camera"],["Return to ward","home"],["Field post","post"],["Help","help"]],
	"Crew": [["Recruit","recruit"],["Recipes","recipes"],["Resident desk","resident"],["Custom resident","new"],["Orchestrator","console"],["Memory","memory"],["Run history","history"],["Skills","skills"],["Second brain","brain"]],
	"Work": [["Quest log","quests"],["Job board","jobs"],["Dashboard","dashboard"],["Town report","report"],["Outputs","outputs"],["Resident files","files"],["Crew helpers","helpers"],["Workflow builder","workflow"],["Layout gallery","layouts"]],
	"Connect": [["Companion","companion"],["Inbox","inbox"],["Connections","connections"],["Catalog","catalog"],["Media files","media"],["Phone link","phone"]],
	"System": [["Settings","settings"],["AI connection","ai"],["Setup guide","setup"],["Features","features"],["Approvals","grants"],["Save game","save"],["Pause menu","pause"]]
}
## The key that does the same thing, shown on the row.
const HINTS = {"map":"M","chat":"C","home":"H","post":"R","help":"F1","console":"O","pause":"Esc"}
const WIDTH = 440
const RAIL = 128
const ROW = 34

var expanded = false
var group = "Explore"
## The resident chat and desk buttons go to: the one you stand next to.
func contact(t):
	return t.explorer.nearest_agent

func draw(t):
	var y = 22
	if not expanded:
		var launcher = Rect2(t.size.x-170-22,y,170,40)
		var on = t.hover=="nav:fold"
		t.panel(launcher,"1d3a46f2" if on else "0c1a22ee",9,"5ef2ff" if on else "45707b")
		t.label(launcher.position.x+18,y+27,"Town menu",t.fs(16),"f2fbff",t.bold)
		t.label(launcher.end.x-32,y+27,"▾",t.fs(15),"5ef2ff",t.bold)
		t.tag(launcher,"nav:fold")
		return
	var rows = 0
	for section in GROUPS: rows = maxi(rows,GROUPS[section].size())
	var x = t.size.x-WIDTH-22
	var surface = Rect2(x,y,WIDTH,68+maxi(rows*ROW,GROUPS["Explore"].size()*ROW+66)+20)
	t.panel(surface,"0c1a22f7",12,"3d6d7a")
	t.tag(surface,"nav:background")
	t.label(x+22,y+36,"Town menu",t.fs(22),"eaf9ff",t.serif)
	var close = Rect2(surface.end.x-48,y+9,36,36)
	t.panel(close,"1d3a46" if t.hover=="nav:fold" else "112530",8,"5ef2ff" if t.hover=="nav:fold" else "2d5a68")
	t.label(close.position.x+13,close.position.y+25,"×",t.fs(20),"f2fbff",t.bold)
	t.tag(close,"nav:fold")
	t.line(Vector2(x+14,y+56),Vector2(surface.end.x-14,y+56),"24434f")
	var ry = y+68
	for section in GROUPS:
		var r = Rect2(x+12,ry,RAIL-8,38)
		var active = section==group
		var id = "nav:section:"+section
		if active or t.hover==id: t.panel(r,"163744f2",8)
		if active: t.panel(Rect2(r.position.x,r.position.y+8,3,r.size.y-16),"5ef2ff",2)
		t.label(r.position.x+16,r.position.y+26,section,t.fs(16),"f2fbff" if active or t.hover==id else "b4d0da",t.bold)
		t.tag(r,id)
		ry += 42
	t.line(Vector2(x+RAIL+10,y+68),Vector2(x+RAIL+10,surface.end.y-16),"24434f")
	content(t,x+RAIL+22,y+68,WIDTH-RAIL-34)

func content(t,x,y,width):
	var actions = GROUPS[group]
	for i in actions.size():
		var r = Rect2(x,y+i*ROW,width,ROW-2)
		var id = "nav:action:"+actions[i][1]
		var on = t.hover==id
		if on:
			t.panel(r,"163744f2",7)
			t.panel(Rect2(r.position.x,r.position.y+7,3,r.size.y-14),"5ef2ff",2)
		t.label(r.position.x+14,r.position.y+23,actions[i][0],t.fs(15),"f2fbff" if on else "d5e9f0",t.sans,width-70)
		if HINTS.has(actions[i][1]): FieldHud.keycap(t,r.end.x-8,r.get_center().y,HINTS[actions[i][1]])
		else: t.label(r.end.x-22,r.position.y+24,"›",t.fs(16),"4f7a86" if not on else "7aebe1",t.bold)   # no key: a quiet arrow keeps the right edge even
		t.tag(r,id)
	if group!="Explore": return
	# Mouse-only walking: hold one of these to move.
	var base = y+actions.size()*ROW+8
	t.label(x,base+14,"HOLD TO MOVE",t.fs(11),"7aebe1",t.mono)
	var names = ["Turn left","Walk","Turn right"]
	var gap = 6.0
	var each = (width-2*gap)/3
	for i in 3:
		t.chip(Rect2(x+i*(each+gap),base+22,each,32),names[i],"nav:move:"+["left","walk","right"][i])

func activate(t,id):
	var value = id.get_slice(":",2)
	match id.get_slice(":",1):
		"move": t.explorer.mouse_travel = value
		"fold": expanded = not expanded
		"section": group = value
		"idle": FieldHud.idle_open = not FieldHud.idle_open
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
		"memory","history": t.screens[id].open_for(resident)
		"files": t.screens.files.open()
		"work_home": t.screens.home.open()
		"dashboard": t.screens.widgets.open()
		"companion","skills","brain","report","outputs","layouts","media","phone","inbox","catalog","quests","jobs","features","grants": t.screens[id].open()
		"connections": t.screens.connectors.open()
		"setup": t.open_setup()
		"save":
			t.w.save_game()
			t.menu.say("Game saved")
		"pause": t.menu.open("pause")
		"settings":
			t.menu.back_to = "close"
			t.menu.open("settings")
		"ai":
			t.menu.back_to = "close"
			t.menu.open("settings")
			t.menu.open_ai()
