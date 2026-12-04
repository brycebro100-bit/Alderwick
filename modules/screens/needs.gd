extends "res://modules/screens/screen.gd"
## Needs you: everything waiting on the player in one list, gathered live from where each wait already lives
## (approval cards, reply drafts, held jobs, second-brain proposals, quests and failed runs). Nothing is stored here
## except which failed runs the player has already looked at, which is kept on the run's own record.
## Every row opens the screen that holds it; the only direct actions are the ones those screens already offer.

const SecondBrainLine = preload("res://second_brain.gd")
const KEEP_FAILED_MS = 3*86400000   # an older failure is history, not a to-do
const ENDS = {"error":"failed","max_turns":"stopped at its turn limit","budget":"was stopped by the budget"}

var pick = null      # id of the selected row
var asked_at = {}    # resident -> [approval card, unix ms when it was first seen]
var counted = [0,-100000]   # [waits, ticks] so the field chip does not re-read files every frame

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER]

func open(text=""):
	pick = null
	return super(text)

## How many things are waiting, re-counted at most once a second.
func count():
	if Time.get_ticks_msec()-counted[1]>=1000: counted = [rows().size(),Time.get_ticks_msec()]
	return counted[0]

static func now_ms():
	return Time.get_unix_time_from_system()*1000.0

## One wait: kind is what it is, who and what say who asks for what, since is unix ms (0 when unknown),
## open shows it where it is answered (its button says verb), and actions are the direct [verb, Callable] pairs.
func wait(id,kind,who,what,since,open_call,actions=[],verb="Open",tone="ffc65e"):
	return {"id":id,"kind":kind,"who":who,"what":what,"since":since,"open":open_call,"verb":verb,"actions":actions,"tone":tone}

## Every wait, the ones stopping a running task first (oldest first), then the rest (oldest first, unknown ages last),
## then what failed (newest first).
func rows():
	var asks = approvals()
	var others = drafts()+night_drafts()+held_jobs()+proposals()+quests()
	others.sort_custom(func(a,b): return (a.since>0 and (b.since==0 or a.since<b.since)))
	asks.sort_custom(func(a,b): return a.since<b.since)
	return asks+others+failed_runs()

func approvals():
	var found = []
	for who in starnet.runs:
		var card = starnet.runs[who].get("consent")
		# The Orchestrator's copy of a helper's request is listed once, as the helper's own.
		if card!=null and card.has("delegated_request") and is_same(starnet.runs.get(card.child,{}).get("consent"),card.get("child_permission")): card = null
		if card==null:
			asked_at.erase(who)
			continue
		if not asked_at.has(who) or not is_same(asked_at[who][0],card): asked_at[who] = [card,now_ms()]
		var words = starnet.remote.card_text(card)
		var name = starnet.name_of(who)
		if card.tool=="brief.ask":
			found.append(wait("ask-%d" % who,"Question",name,"asks: "+words.body,asked_at[who][1],show_chat.bind(who),[],"Answer"))
		else:
			var what = words.title if words.title!="Approval needed" else "wants to "+str(card.get("label",card.tool))
			found.append(wait("ask-%d" % who,"Approval",name,what,asked_at[who][1],show_desk.bind(who),
				[["Allow",answer.bind(who,card,"once")]]+([["Always",answer.bind(who,card,"always")]] if not starnet.grants.refused(card.tool) else [])+[["Deny",answer.bind(who,card,"deny")]]))
	return found

func drafts():
	var found = []
	var listed = town.screens.inbox.entries()
	for row in listed:
		if not row.has("status") or row.status not in ["ready","failed"]: continue
		var what = "wrote a reply to check before it is sent: "+str(row.title) if row.status=="ready" else "could not send a reply: "+str(row.title)
		found.append(wait("draft-%d" % int(row.id),"Reply draft",str(row.resident),what,0,show_draft.bind(int(row.id))))
	return found

func night_drafts():
	var found = []
	for row in starnet.drafts.local_items:
		found.append(wait("night-"+row.id,"Saved proposal" if row.kept else "Proposal","Night shift",row.title,row.at,show_night_draft.bind(row.id)))
	return found

func show_night_draft(id):
	var screen = town.screens.night_drafts
	screen.open()
	screen.index = maxi(0,starnet.drafts.local_items.find_custom(func(row): return row.id==id))
	return ""

func held_jobs():
	var found = []
	for row in starnet.line_jobs.items:
		if row.status!="held": continue
		var who = str(row.steps[-1].resident) if not row.steps.is_empty() else "A workflow"
		found.append(wait("job-%d" % int(row.id),"Held job",who,"needs your review on \"%s\"" % row.name,0,show_job.bind(int(row.id))))
	return found

func proposals():
	var found = []
	var now = Time.get_unix_time_from_datetime_string(Time.get_datetime_string_from_system())
	for row in starnet.brain.pending():
		var key = fact_key(row)
		var at = str(row.get("at",""))
		var since = now_ms()-(now-Time.get_unix_time_from_datetime_string(at))*1000.0 if at!="" else 0.0
		found.append(wait("fact-"+key.md5_text(),"Fact to keep",str(row.get("by","A resident")),"suggests: "+SecondBrainLine.sentence(row),since,
			show_fact.bind(key),[["Dismiss",dismiss_fact.bind(key)]]))
	return found

static func fact_key(row):
	return "%s|%s|%s" % [row.get("subject",""),row.get("predicate",""),row.get("object","")]

func quests():
	var found = []
	for row in starnet.quests.items:
		var who = row.by if row.by!="" else (row.resident if row.resident!="" else "The town planner")
		if row.status=="proposed":
			found.append(wait("quest-%d" % row.id,"Suggested quest",who,"suggests the quest \"%s\"" % row.title,0,show_quest.bind(row.id),
				[["Accept",quest_act.bind(row.id,"accept")]]))
		elif row.status=="open" and row.type=="attest" and row.pending:
			found.append(wait("done-%d" % row.id,"Quest done?",row.resident if row.resident!="" else who,"says \"%s\" is done" % row.title,0,show_quest.bind(row.id),
				[["Confirm",quest_act.bind(row.id,"confirm")],["Not yet",quest_act.bind(row.id,"not yet")]]))
	return found

func failed_runs():
	var found = []
	var now = now_ms()
	for row in starnet.budget.ledger.get("runs",[]):
		if not row is Dictionary or not ENDS.has(row.get("end")) or row.get("seen",false): continue
		var at = float(row.get("ts",0))
		if at<=0 or now-at>KEEP_FAILED_MS: continue
		var title = str(row.get("title","")).strip_edges().replace("\n"," ")
		found.append(wait("run-%d-%s" % [int(at),str(row.resident).md5_text().left(6)],"Failed run",str(row.resident),
			"%s: %s" % [ENDS[row.end],title if title!="" else "a task"],at,show_run.bind(row),[["Dismiss",dismiss_run.bind(row)]],"Open","ff8a7a"))
	return found

# ---------- where each wait is answered ----------

func close():
	town.reader_body.hide()
	town.reader_mode = ""

func show_desk(who):
	close()
	if who<0: town.orch_open = true
	else: town.explorer.viewing = who
	town.explorer.release_mouse()
	town.explorer.active = false
	return ""

func show_chat(who):
	close()
	town.town_chat.open(who)
	return ""

## Allows or denies the card that was listed, never one that replaced it.
func answer(who,card,decision):
	if not is_same(starnet.runs.get(who,{}).get("consent"),card): return "That request was already answered."
	var problem = starnet.answer_consent(who,decision)
	if problem is String and problem!="": return problem
	return {"once":"Allowed once.","always":"Always allowed."}.get(decision,"Denied.")

func show_draft(id):
	var screen = town.screens.inbox
	screen.open()
	screen.index = maxi(0,screen.entries().find_custom(func(row): return row.has("status") and int(row.id)==id))
	return ""

func show_job(id):
	var screen = town.screens.jobs
	screen.open()
	var listed = starnet.line_jobs.items.duplicate()
	listed.reverse()
	screen.index = maxi(0,listed.find_custom(func(row): return int(row.id)==id))
	return ""

func show_fact(key):
	var screen = town.screens.brain
	screen.view = "proposals"
	screen.open()
	screen.index = maxi(0,starnet.brain.pending().find_custom(func(row): return fact_key(row)==key))
	return ""

func dismiss_fact(key):
	var index = starnet.brain.pending().find_custom(func(row): return fact_key(row)==key)
	if index<0: return "That suggestion is gone already."
	starnet.brain.discard(index)
	return "Suggestion dismissed."

func show_quest(id):
	var screen = town.screens.quests
	screen.open()
	screen.index = maxi(0,screen.entries().find_custom(func(row): return row.id==id))
	return ""

func quest_act(id,what):
	match what:
		"accept": return "Quest accepted." if starnet.quests.accept(id) else "That quest is no longer waiting."
		"confirm": return "Quest completed." if starnet.quests.confirm(id,true) else "That quest is no longer waiting."
	return "Marked as not finished." if starnet.quests.confirm(id,false) else "That quest is no longer waiting."

## Opening a failed run counts as having seen it, as Dismiss does.
func show_run(row):
	dismiss_run(row)
	var who = starnet.find_resident(str(row.resident))
	if who<-1: return "That resident has left the town."
	var screen = town.screens.history
	screen.open_for(who)
	screen.index = maxi(0,screen.runs().find_custom(func(run): return is_same(run,row)))
	return ""

func dismiss_run(row):
	row.seen = true
	starnet.budget.save_ledger()
	return "Dismissed. It stays in the resident's run history."

# ---------- the panel ----------

static func age(since):
	if since<=0: return ""
	var seconds = int(maxf(0,now_ms()-since)/1000.0)
	if seconds<60: return "just now"
	if seconds<3600: return "%d min ago" % (seconds/60)
	if seconds<86400: return "%d h ago" % (seconds/3600)
	return "%d days ago" % (seconds/86400) if seconds>=172800 else "1 day ago"

func selected(found):
	if found.is_empty(): return -1
	var index = found.map(func(row): return row.id).find(pick)
	return maxi(0,index)

## A click on a row selects it; a click on one of its buttons ("<row>@<n>", 0 = open) also runs that action.
func choose(id,run):
	var row_id = id.get_slice("@",0)
	pick = row_id
	note = ""
	if not run: return
	for row in rows():
		if row.id!=row_id: continue
		var action = int(id.get_slice("@",1))
		var done = row.open.call() if action==0 else row.actions[action-1][1].call()
		note = str(done)
		counted[1] = -100000
		return

func key(code):
	var found = rows()
	var index = selected(found)
	if code in [KEY_UP,KEY_DOWN]:
		note = ""
		if index>=0: pick = found[step(index,code,found.size())].id
	elif index>=0: choose(found[index].id+"@0",true)

func copy():
	var found = rows()
	counted = [found.size(),Time.get_ticks_msec()]
	var subtitle = "%d waiting on you" % found.size() if not found.is_empty() else "All clear"
	if found.is_empty():
		return {"title":"Needs you","subtitle":subtitle,"body":with_note("Nothing is waiting on you right now. Approvals, replies to check, held jobs, suggestions and failed runs show up here when they need you."),"hint":"Esc   Close"}
	return {"title":"Needs you","subtitle":subtitle,"body":"","rows":found,"hint":"↑ / ↓   Select     Enter   Open selected     Esc   Close"}

func draw_rows(r,found,top,bottom):
	var t = town
	if note!="": t.label(r.position.x+30,top+t.fs(14),note,t.fs(14),"ffc65e",null,r.size.x-60)
	top += t.fs(14)+14
	var row_height = t.fs(15)+t.fs(13)+20
	var fit = maxi(1,int((bottom-top)/row_height))
	var index = selected(found)
	var first = clampi(index-fit+1,0,maxi(0,found.size()-fit))
	for i in range(first,mini(first+fit,found.size())):
		var row = found[i]
		var box = Rect2(r.position.x+20,top+(i-first)*row_height,r.size.x-40,row_height-4)
		t.panel(box,"16303b" if i==index or t.hover=="pick:"+row.id else "10232d",6,"5ef2ff" if i==index else "")
		t.tag(box,"pick:"+row.id)
		var buttons = [[row.verb,"toggle:%s@0" % row.id]]
		for n in row.actions.size(): buttons.append([row.actions[n][0],"toggle:%s@%d" % [row.id,n+1]])
		var width = buttons.reduce(func(sum,item): return sum+t.bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(14)).x+24,0.0)+8
		t.label(box.position.x+12,box.position.y+t.fs(15)+5,row.kind,t.fs(13),row.tone,t.bold,130)
		var since = age(row.since)
		if since!="": t.label(box.position.x+12,box.position.y+t.fs(15)+t.fs(13)+11,since,t.fs(12),t.MUTED,t.mono,130)
		var room = box.size.x-width-170
		t.label(box.position.x+150,box.position.y+t.fs(15)+5,row.who,t.fs(15),t.INK,t.bold,room)
		t.label(box.position.x+150,box.position.y+t.fs(15)+t.fs(13)+11,row.what.replace("\n"," "),t.fs(13),t.MUTED,t.sans,room)
		t.button_bar(buttons,box.end.x-width,box.position.y+(box.size.y-t.fs(14)-14)/2,width)
	if found.size()>fit:
		t.label(r.position.x+30,bottom+t.fs(12)-2,"Rows %d–%d of %d" % [first+1,mini(first+fit,found.size()),found.size()],t.fs(12),t.MUTED,t.mono)
