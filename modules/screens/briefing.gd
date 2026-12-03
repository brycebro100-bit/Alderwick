extends "res://modules/screens/screen.gd"
## While you were away: what waits for the player, what failed, what finished and what it cost since the game was
## last closed. Each row opens the screen where that thing lives. Reads saved records only.

const TownReport = preload("res://town_report.gd")
const COLORS = {"Waiting":"ffc65e","Failed":"ff7b72","Stopped":"ff9e64","Done":"6dffb0","Workflow":"5ef2ff","Scheduled":"5ef2ff","Spent":"c9b8ff"}

var pick = null   # id of the selected row

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER]

func items():
	var night_reason = ""
	if starnet.night_shift.state.on:
		night_reason = town.night_away_reason if town.night_away_reason!="" else "No night shift job was recorded while Alderwick was closed."
	return TownReport.briefing(starnet.budget.ledger.get("runs",[]),starnet.line_jobs.items,
		starnet.drafts.visible(starnet.connectors),town.away_since,starnet.night_shift.state.ledger,starnet.drafts.local_items,night_reason)

## Opens the briefing when something happened while the player was away; otherwise does nothing.
func greet():
	if not items().is_empty(): open()

func open(text=""):
	pick = null
	return super(text)

func since_text():
	return Time.get_datetime_string_from_unix_time(int(town.away_since/1000.0)+int(Time.get_time_zone_from_system().bias)*60).replace("T"," ").left(16)

func copy():
	var found = items()
	if found.is_empty():
		var body = "Nothing happened while you were away.\n\nNo tasks ran, nothing failed and nothing new is waiting for you."
		return {"title":"While you were away","subtitle":"Since you last closed Alderwick","body":with_note(body),"hint":"Esc   Close"}
	return {"title":"While you were away","subtitle":"Since %s · %s · click one to open it" % [since_text(),TownReport.plural(found.size(),"thing")],
		"body":"","rows":found,"hint":"↑ / ↓   Select     Enter   Open selected     Esc   Close"}

func selected(found):
	if found.is_empty(): return -1
	return maxi(0,found.map(func(row): return row.id).find(pick))

func key(code):
	var found = items()
	var index = selected(found)
	if index<0: return
	if code in [KEY_UP,KEY_DOWN]: pick = found[step(index,code,found.size())].id
	else: show_item(found[index])

## A click on a row opens it (town.gd sends pick: and toggle: clicks here).
func choose(id,_run):
	pick = id
	for row in items():
		if row.id==id: show_item(row)

## Opens the screen that holds this item, with the item on show.
func show_item(row):
	var what = row.open[1]
	match row.open[0]:
		"history":
			var history = town.screens.history
			history.open_for(resident_id(str(what.get("resident",""))))
			history.index = maxi(0,history.runs().find_custom(func(run): return run.get("ts")==what.get("ts") and run.get("title")==what.get("title")))
		"jobs":
			var jobs = town.screens.jobs
			jobs.open()
			var ids = starnet.line_jobs.items.map(func(job): return job.id)
			jobs.index = maxi(0,ids.size()-1-ids.find(what))
		"inbox":
			var inbox = town.screens.inbox
			inbox.open()
			inbox.index = maxi(0,inbox.entries().find_custom(func(entry): return entry.has("status") and int(entry.id)==what))
		"report": town.screens.report.open()
		"night":
			var screen = town.screens.night_drafts
			screen.open()
			screen.index = maxi(0,starnet.drafts.local_items.find_custom(func(row): return row.id==what))
		"features": town.screens.features.open()

## The resident with this name; the Orchestrator (-1) when nobody in town has it.
func resident_id(name):
	for i in town.w.agents.size():
		if starnet.name_of(i)==name: return i
	return -1

func draw_rows(r,found,top,bottom):
	var t = town
	if note!="":
		t.label(r.position.x+30,top+t.fs(14),note,t.fs(14),"ffc65e",null,r.size.x-60)
		top += t.fs(14)+14
	var row_height = t.fs(15)+t.fs(13)+20
	var fit = maxi(1,int((bottom-top)/row_height))
	var index = selected(found)
	var first = clampi(index-fit+1,0,maxi(0,found.size()-fit))
	var kind_width = t.bold.get_string_size("Scheduled",HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(14)).x+24
	var button_width = t.bold.get_string_size("Open",HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(14)).x+30
	for i in range(first,mini(first+fit,found.size())):
		var row = found[i]
		var box = Rect2(r.position.x+20,top+(i-first)*row_height,r.size.x-40,row_height-4)
		t.panel(box,"16303b" if i==index or t.hover=="toggle:"+row.id else "10232d",6,"5ef2ff" if i==index else "")
		t.tag(box,"toggle:"+row.id)
		t.label(box.position.x+12,box.position.y+box.size.y/2+t.fs(14)*0.35,row.kind,t.fs(14),COLORS.get(row.kind,t.MUTED),t.bold)
		var room = box.size.x-kind_width-button_width-40
		t.label(box.position.x+kind_width,box.position.y+t.fs(15)+5,row.title,t.fs(15),t.INK,t.bold,room)
		t.label(box.position.x+kind_width,box.position.y+t.fs(15)+t.fs(13)+11,row.detail,t.fs(13),t.MUTED,t.sans,room)
		t.button_bar([["Open","toggle:"+row.id]],box.end.x-button_width-8,box.position.y+(box.size.y-t.fs(14)-14)/2,button_width)
	if found.size()>fit:
		t.label(r.position.x+30,bottom+t.fs(12)-2,"Rows %d–%d of %d" % [first+1,mini(first+fit,found.size()),found.size()],t.fs(12),t.MUTED,t.mono)
