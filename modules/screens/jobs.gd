extends "res://modules/screens/screen.gd"
## Workflow jobs; one held for review can be approved, sent back with a note, or dropped.

var index = 0
var shown_id = 0   # the job on screen
var held_job = 0   # the job being sent back while its note is typed

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_B,KEY_X]

func open(text=""):
	index = 0
	return super(text)

func copy():
	var rows = starnet.line_jobs.items.duplicate()
	rows.reverse()
	var body = "No workflow has run yet."
	if not starnet.line_jobs.ready: body = "The job records could not be read."
	var hint = "Esc   Close"
	var subtitle = "%d waiting for you" % rows.filter(func(row): return row.status=="held").size()
	shown_id = 0
	if not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		var row = rows[index]
		shown_id = row.id
		subtitle += " · %d of %d" % [index+1,rows.size()]
		body = "%s · %s\n%s" % [row.name,row.status.capitalize(),row.note]
		for i in row.steps.size(): body += "\n%d. %s · %s · $%.4f" % [i+1,row.steps[i].resident,row.steps[i].status,float(row.steps[i].usd)]
		if row.carry!="": body += "\n\nWork:\n"+row.carry
		if row.status=="held":
			body += "\n\nReviewer:\n"+row.feedback
			hint = "Enter   Approve and continue     B   Send back     X   Drop     ↑ / ↓   Browse     Esc   Close"
		else: hint = "↑ / ↓   Browse     Esc   Close"
	return {"title":"Workflow jobs","subtitle":subtitle,"body":with_note(body),"hint":hint}

func key(code):
	var held = starnet.line_jobs.find(shown_id).get("status")=="held"
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			note = ""
			index = maxi(0,index+(-1 if code==KEY_UP else 1))
		KEY_ENTER,KEY_KP_ENTER:
			if held:
				note = starnet.decide_job(shown_id,"approve")
				if note=="": note = "Approved."
		KEY_B:
			if held:
				held_job = shown_id
				ask("What should change? Press Enter to send the work back","")
		KEY_X:
			var mark = "job-%d" % shown_id
			if removing!=mark:
				removing = mark
				note = "Press X again to drop this job."
			else:
				removing = null
				note = starnet.decide_job(shown_id,"drop")
				if note=="": note = "Job dropped."

func entry(text,_tag):
	var problem = starnet.decide_job(held_job,"back",text)
	open(problem if problem!="" else "Sent back.")
