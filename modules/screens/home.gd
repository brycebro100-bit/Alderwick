extends "res://modules/screens/screen.gd"
## Read-only starting point; every action reuses an existing work or review screen.
const ACTIONS = ["start", "progress", "needs", "outputs"]
const LATEST_HEIGHT = 56
const QuestRefresh = preload("res://quest_refresh.gd")
const BACKGROUND_TITLES = [QuestRefresh.PROMPT,"A task has finished.","Draft a proposal"]   # town housekeeping, not the player's goals
var index = 0
var sampled_at = -100000
var snapshot = {}

func keys():
	return [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_ENTER,KEY_KP_ENTER,KEY_1,KEY_2,KEY_3,KEY_4,KEY_L,KEY_N]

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
	var schedules = starnet.schedule_entries()
	var paused_schedules = schedules.filter(func(row): return row.get("paused",false)).size()
	var approvals = town.screens.needs.approvals().filter(func(row): return row.kind=="Approval").size()
	var failed_runs = town.screens.needs.failed_runs()
	failed_runs.sort_custom(func(a,b): return a.since>b.since)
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
	snapshot = {"name":starnet.guide.player_name(),"active":active,"schedules":schedules,"paused_schedules":paused_schedules,"approvals":approvals,"failed_runs":failed_runs,"latest":latest_result(),"waiting":town.screens.needs.count(),"outputs":saved,
		"spent":starnet.budget.spent(),"cap":starnet.budget.caps.town_day,
		"readable":starnet.budget.outputs.readable and not starnet.budget.outputs.save_error}
	sampled_at = Time.get_ticks_msec()
	return snapshot

## The newest ended task from the saved run records, or {} when nothing has ended. Quest and proposal housekeeping is skipped.
func latest_result():
	for row in starnet.budget.ledger.get("runs",[]):
		if not row is Dictionary: continue
		var goal = str(row.get("title","")).strip_edges()
		var cut = goal.find("The player now says:\n")
		if cut>=0: goal = goal.substr(cut+21).strip_edges()
		if BACKGROUND_TITLES.any(func(prefix): return goal.begins_with(prefix)): continue
		var who = str(row.get("resident","")).strip_edges()
		var outcome = str(row.get("end",""))
		var result = "Finished"
		if outcome=="cancelled": result = "Cancelled"
		elif starnet.STOPPED_EARLY.has(outcome): result = "Stopped early: "+starnet.STOPPED_EARLY[outcome]
		elif outcome=="error":
			var reason = str(row.get("problem","")).strip_edges().replace("\n"," ")
			result = "Failed: "+(reason.left(80) if reason!="" else "something went wrong")
		goal = goal.replace("\n"," ")
		return {"who":who if who!="" else "Someone","goal":(goal.left(70)+("…" if goal.length()>70 else "")) if goal!="" else "a task",
			"outcome":result,"ts":float(row.get("ts",0))}
	return {}

## "Orchestrator and Mira working" for two or more active tasks; "" otherwise.
func working_caption(active):
	if active.size()<2: return ""
	var names = active.map(func(who): return starnet.name_of(who))
	if names.size()==2: return "%s and %s working" % names
	if names.size()==3: return "%s, %s and %s working" % names
	return "%s, %s and %d more working" % [names[0],names[1],names.size()-2]

func copy():
	var name = summary().name
	return {"title":"Home","subtitle":("Welcome back, "+name+". " if name!="" else "Your town at a glance. ")+"Choose what to do next.",
		"body":"","rows":[],"hint":"N   Next up     1   Start work     2   Check progress     3   Answer requests     4   Open results     L   Latest result     Esc   Return to town"}

## Choose the most useful existing route from the current town state.
func next_recommendation(data):
	if data.approvals>0:
		return {"title":"Review %d approval%s" % [data.approvals,"" if data.approvals==1 else "s"],"action":"needs"}
	if not data.active.is_empty():
		return {"title":"Check %d active task%s" % [data.active.size(),"" if data.active.size()==1 else "s"],"action":"progress"}
	if not data.schedules.is_empty():
		return {"title":"Review %d scheduled routine%s" % [data.schedules.size(),"" if data.schedules.size()==1 else "s"],"action":"progress"}
	if not data.failed_runs.is_empty():
		return {"title":"Review the latest failure","action":"failure"}
	if data.waiting>0:
		return {"title":"Review %d item%s waiting for you" % [data.waiting,"" if data.waiting==1 else "s"],"action":"needs"}
	return {"title":"Start a task","action":"start"}

func key(code):
	if code>=KEY_1 and code<=KEY_4: choose(ACTIONS[code-KEY_1],true)
	elif code==KEY_N: choose("next_up",true)
	elif code==KEY_L: choose("latest",true)
	elif code in [KEY_ENTER,KEY_KP_ENTER]: choose(ACTIONS[index],true)
	elif code in [KEY_LEFT,KEY_RIGHT]: index = clampi(index+(-1 if code==KEY_LEFT else 1),0,3)
	elif code in [KEY_UP,KEY_DOWN]: index = clampi(index+(-2 if code==KEY_UP else 2),0,3)

func close():
	town.reader_body.hide()
	town.reader_body.clear()
	town.explorer.viewing = -1
	town.orch_open = false

func choose(action,run):
	if action=="next_up":
		if run: choose(next_recommendation(summary()).action,true)
		return
	if action=="failure":
		if run:
			var failures = summary().failed_runs
			town.screens.needs.open()
			if not failures.is_empty(): town.screens.needs.pick = failures[0].id
		return
	if action=="latest":
		if run: open_latest()
		return
	if action not in ACTIONS: return
	index = ACTIONS.find(action)
	if not run: return
	match action:
		"start":
			close()
			town.town_chat.open(-1)
		"progress":
			sampled_at = -100000
			var fresh = summary()
			var active = fresh.active
			if active.is_empty() and fresh.schedules.is_empty(): town.screens.jobs.open()
			else:
				close()
				# With several tasks the Orchestrator console shows the whole crew board; one task opens straight to it.
				if active.is_empty() or active.size()>1 or active[0]==-1:
					town.orch_open = true
					town.explorer.viewing = -1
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

## Takes the player to where the full answer lives: the chat with whoever did the work.
func open_latest():
	var latest = summary().latest
	if latest.is_empty(): return
	var who = starnet.find_resident(latest.who)
	if who<-1:
		town.screens.outputs.open("%s has left the town. Saved work stays in Results." % latest.who)
		return
	close()
	town.town_chat.open(who)

func draw_rows(r,_rows,top,bottom):
	var t = town
	var data = summary()
	var x = r.position.x+24
	var width = r.size.x-48
	var spent = "$%.2f spent today" % data.spent
	spent += " / $%.2f daily cap" % data.cap if data.cap>0 else " / no daily cap"
	t.panel(Rect2(x,top,width,44),"0b1d26",7,"2d4a54")
	var budget_width = minf(380,width*0.44)
	t.label(x+14,top+28,spent,t.fs(13),"bfe4d9",t.mono,budget_width-24)
	var recommendation = next_recommendation(data)
	var next_box = Rect2(x+budget_width,top+3,width-budget_width-3,38)
	var next_hover = t.hover=="toggle:next_up"
	t.panel(next_box,"1b3a43" if next_hover else "102832",6,"7aebe1" if next_hover else "2d4a54")
	t.tag(next_box,"toggle:next_up")
	t.label(next_box.position.x+12,next_box.position.y+13,"NEXT UP",t.fs(10),"7aebe1",t.mono,76)
	t.label(next_box.position.x+88,next_box.position.y+25,recommendation.title,t.fs(13),t.INK,t.bold,next_box.size.x-126)
	t.label(next_box.end.x-34,next_box.position.y+24,"N  ›",t.fs(11),"bfe4d9",t.mono,28)
	top += 58
	var gap = 12
	var card_width = (width-gap)/2
	# Room for the latest-result strip is reserved first; the strip then sits right under the cards.
	var card_height = minf(137,floorf((bottom-LATEST_HEIGHT-gap-top-12)/2))
	var strip = Rect2(x,top+2*card_height+2*gap,width,LATEST_HEIGHT)
	var active = data.active.size()
	var titles = ["Start work","Check progress","Answer requests","Open results"]
	var schedule_count = data.schedules.size()
	var paused_count = data.paused_schedules
	var progress_detail = "%d active task%s" % [active,"" if active==1 else "s"]
	if schedule_count>0:
		progress_detail += " · %d scheduled" % schedule_count
		if paused_count>0: progress_detail += " · %d paused" % paused_count
	var details = ["Give the Orchestrator a goal.",progress_detail,
		"%d waiting for you" % data.waiting,"%d saved output%s" % [data.outputs,"" if data.outputs==1 else "s"]]
	var no_active_caption = ("Open the Orchestrator to review or pause scheduled work." if schedule_count>0 else "No active tasks. View workflow jobs.")
	var captions = ["Describe what you want done.",no_active_caption if active==0 else ("Open the Orchestrator and crew board." if active>1 else "Open the live task and crew console."),
		"All clear. Nothing needs a decision." if data.waiting==0 else "Review approvals, replies and held work.","No saved files yet. Notes and files from tasks appear here; chat answers stay in chat." if data.outputs==0 else "Review notes and files from completed work."]
	if not data.readable:
		details[3] = "Output library needs attention"
		captions[3] = "Open results to see the saved-data warning."
	if active>1: captions[1] = working_caption(data.active)
	elif active==1:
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
	draw_latest(strip,data.latest)

func draw_latest(box,latest):
	var t = town
	var hover = t.hover=="toggle:latest"
	t.panel(box,"1b3a43" if hover else "0b1d26",8,"7aebe1" if hover else "2d4a54")
	if latest.is_empty():
		t.label(box.position.x+16,box.position.y+23,"Latest result",t.fs(14),t.INK,t.bold,box.size.x-32)
		t.label(box.position.x+16,box.position.y+44,"Nothing has finished yet. Results appear here.",t.fs(13),t.MUTED,t.sans,box.size.x-32)
		return
	t.tag(box,"toggle:latest")
	var age = town.screens.needs.age(latest.ts)
	var tone = "ff8a7a" if latest.outcome.begins_with("Failed") else ("ffc65e" if latest.outcome.begins_with("Stopped early") else "9fe8c0")
	t.label(box.position.x+16,box.position.y+23,"Latest result  ·  %s  ·  %s" % [latest.who,age] if age!="" else "Latest result  ·  "+latest.who,t.fs(14),t.INK,t.bold,box.size.x-32)
	t.label(box.position.x+16,box.position.y+44,"%s  —  %s   (L to open)" % [latest.outcome,latest.goal],t.fs(13),tone,t.sans,box.size.x-32)
