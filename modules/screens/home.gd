extends "res://modules/screens/screen.gd"
## Read-only starting point; every action reuses an existing work or review screen.
const ACTIONS = ["start", "progress", "needs", "outputs"]
var index = 0
var sampled_at = -100000
var snapshot = {}

func keys():
	return [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_ENTER,KEY_KP_ENTER,KEY_1,KEY_2,KEY_3,KEY_4]

func open(text=""):
	index = 0
	sampled_at = -100000
	town.explorer.release_mouse()
	return super(text)

## Collect saved records at most once a second, rather than on every draw.
func summary():
	if Time.get_ticks_msec()-sampled_at<1000 and not snapshot.is_empty(): return snapshot
	var active = []
	for who in starnet.runs:
		if starnet.run_active(who): active.append(who)
	active.sort()
	var saved = 0
	for run in starnet.budget.outputs.runs:
		if not run is Dictionary: continue
		var decisions = run.get("output_decisions",{})
		if not decisions is Dictionary: decisions = {}
		var note_data = run.get("deliverable",{})
		if note_data is Dictionary and not note_data.is_empty() and decisions.get("note","")!="discarded": saved += 1
		var artifacts = run.get("artifacts",[])
		if not artifacts is Array: continue
		for n in artifacts.size():
			var item = artifacts[n]
			if item is Dictionary and str(item.get("path",item.get("target","")))!="" and decisions.get("file-%d" % n,"")!="discarded": saved += 1
	snapshot = {"name":starnet.guide.player_name(),"active":active,"waiting":town.screens.needs.count(),"outputs":saved,
		"spent":starnet.budget.spent(),"cap":starnet.budget.caps.town_day,
		"readable":starnet.budget.outputs.readable and not starnet.budget.outputs.save_error}
	sampled_at = Time.get_ticks_msec()
	return snapshot

func copy():
	var name = summary().name
	return {"title":"Home","subtitle":("Welcome back, "+name+". " if name!="" else "Your town at a glance. ")+"Choose what to do next.",
		"body":"","rows":[],"hint":"1   Start work     2   Check progress     3   Answer requests     4   Open results     Esc   Return to town"}

func key(code):
	if code>=KEY_1 and code<=KEY_4: choose(ACTIONS[code-KEY_1],true)
	elif code in [KEY_ENTER,KEY_KP_ENTER]: choose(ACTIONS[index],true)
	elif code in [KEY_LEFT,KEY_RIGHT]: index = clampi(index+(-1 if code==KEY_LEFT else 1),0,3)
	elif code in [KEY_UP,KEY_DOWN]: index = clampi(index+(-2 if code==KEY_UP else 2),0,3)

func close():
	town.reader_body.hide()
	town.reader_body.clear()
	town.explorer.viewing = -1
	town.orch_open = false

func choose(action,run):
	if action not in ACTIONS: return
	index = ACTIONS.find(action)
	if not run: return
	match action:
		"start":
			close()
			town.town_chat.open(-1)
		"progress":
			sampled_at = -100000
			var active = summary().active
			if active.is_empty(): town.screens.jobs.open()
			else:
				close()
				if active[0]==-1: town.orch_open = true
				else: town.explorer.viewing = active[0]
				town.explorer.active = false
		"needs": town.screens.needs.open()
		"outputs":
			var library = town.screens.outputs
			library.query = ""
			library.resident_filter = "All residents"
			library.status_filter = "All statuses"
			library.index = 0
			library.open()

func draw_rows(r,_rows,top,bottom):
	var t = town
	var data = summary()
	var x = r.position.x+24
	var width = r.size.x-48
	var spent = "$%.2f spent today" % data.spent
	spent += " / $%.2f daily cap" % data.cap if data.cap>0 else " / no daily cap"
	t.panel(Rect2(x,top,width,44),"0b1d26",7,"2d4a54")
	t.label(x+14,top+28,spent,t.fs(14),"bfe4d9",t.mono,width-28)
	top += 58
	var gap = 12
	var card_width = (width-gap)/2
	var card_height = minf(137,floorf((bottom-top-12)/2))
	var active = data.active.size()
	var titles = ["Start work","Check progress","Answer requests","Open results"]
	var details = ["Give the Orchestrator a goal.","%d active task%s" % [active,"" if active==1 else "s"],
		"%d waiting for you" % data.waiting,"%d saved output%s" % [data.outputs,"" if data.outputs==1 else "s"]]
	var captions = ["Describe what you want done.","No active tasks. View workflow jobs." if active==0 else "Open the live task and crew console.",
		"All clear. Nothing needs a decision." if data.waiting==0 else "Review approvals, replies and held work.","No saved outputs yet. Finished work appears here." if data.outputs==0 else "Review notes and files from completed work."]
	if not data.readable:
		details[3] = "Output library needs attention"
		captions[3] = "Open results to see the saved-data warning."
	if active>0:
		var who = data.active[0]
		var rec = starnet.runs[who]
		captions[1] = starnet.name_of(who)+": "+str(rec.get("display_prompt",rec.get("prompt","Working"))).replace("\n"," ")
	for i in ACTIONS.size():
		var box = Rect2(x+(i%2)*(card_width+gap),top+floori(i/2.0)*(card_height+gap),card_width,card_height)
		var target = "toggle:"+ACTIONS[i]
		var tone = "ffc65e" if i==2 and data.waiting>0 else "7aebe1"
		var focused = i==index or t.hover==target
		t.panel(box,"1b3a43" if focused else "102832",10,tone if focused else "2c4c56")
		t.tag(box,target)
		t.label(box.position.x+18,box.position.y+28,str(i+1)+"  "+titles[i],t.fs(20),t.INK,t.bold,card_width-36)
		t.label(box.position.x+18,box.position.y+55,details[i],t.fs(14),tone,t.mono,card_width-36)
		t.ui.draw_multiline_string(t.sans,box.position+Vector2(18,79),captions[i],HORIZONTAL_ALIGNMENT_LEFT,card_width-36,t.fs(13),2,Color(t.MUTED))
