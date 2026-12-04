extends "res://modules/screens/screen.gd"
## Workflow jobs; one held for review can be approved, sent back with a note, or dropped.

var index = 0
var shown_id = 0   # the job on screen
var held_job = 0   # the job being sent back while its note is typed
var query = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_B,KEY_X,KEY_S,KEY_C,KEY_R]

func open(text=""):
	index = 0
	query = ""
	return super(text)

func rows():
	var rows = starnet.line_jobs.items.duplicate()
	rows.reverse()
	if query=="": return rows
	var needle = query.to_lower()
	return rows.filter(func(row):
		var searchable = [str(row.get("name","")),str(row.get("status","")),str(row.get("note","")),str(row.get("carry","")),str(row.get("feedback",""))]
		var manifest = row.get("manifest",{})
		if manifest is Dictionary:
			searchable.append(str(manifest.get("name","")))
			var manifest_steps = manifest.get("steps",[])
			if manifest_steps is Array:
				for step in manifest_steps:
					if step is Dictionary:
						searchable.append(str(step.get("resident","")))
						searchable.append(str(step.get("task","")))
						var branches = step.get("branches",[])
						if branches is Array:
							for branch in branches:
								if branch is Dictionary:
									searchable.append(str(branch.get("resident","")))
									searchable.append(str(branch.get("task","")))
		var saved_steps = row.get("steps",[])
		if saved_steps is Array:
			for step in saved_steps:
				if step is Dictionary:
					searchable.append(str(step.get("resident","")))
					searchable.append(str(step.get("status","")))
					searchable.append(str(step.get("text","")))
		return " ".join(PackedStringArray(searchable)).to_lower().contains(needle))

func retryable(row):
	return row is Dictionary and row.get("status","") in ["done","failed","partial","cancelled","interrupted"] and row.get("manifest") is Dictionary and row.manifest.get("steps") is Array

func retry_job(row):
	if not retryable(row):
		note = "Only completed, interrupted, or stopped jobs can be retried."
		return
	var manifest = row.manifest.duplicate(true)
	var problem = starnet.start_workflow(manifest)
	if problem!="":
		note = problem
		return
	# TaskWorkflow quotes this as data in the first step; it is not interpreted as workflow control.
	starnet.workflow.input = str(row.get("input",""))
	removing = null
	note = "Retry started from the beginning: %s." % str(row.get("name","Workflow"))

func copy():
	var found = rows()
	var body = "No workflow has run yet."
	if query!="" and found.is_empty(): body = "No workflow jobs match ‘%s’. Press C to clear." % query
	if not starnet.line_jobs.ready: body = "The job records could not be read."
	var hint = "S   Search     C   Clear search     Esc   Close"
	shown_id = 0
	var all_rows = starnet.line_jobs.items
	var subtitle = "%d waiting for you · %d shown · Search: %s" % [all_rows.filter(func(row): return row.get("status","")=="held").size(),found.size(),query if query!="" else "all"]
	if not found.is_empty():
		index = clampi(index,0,found.size()-1)
		var row = found[index]
		shown_id = row.id
		subtitle += " · %d of %d" % [index+1,found.size()]
		body = "%s · %s\n%s" % [row.name,row.status.capitalize(),row.note]
		var steps = row.get("steps",[])
		if steps is Array:
			for i in steps.size():
				var step = steps[i]
				if step is Dictionary: body += "\n%d. %s · %s · $%.4f" % [i+1,step.get("resident","?"),step.get("status","unknown"),float(step.get("usd",0))]
		if row.carry!="": body += "\n\nWork:\n"+row.carry
		if retryable(row) and removing=="retry-%d" % int(row.id):
			body += "\n\nPress R again to retry from the first step."
			if str(row.manifest.get("sendTo",""))!="": body += " The result may queue %s again." % str(row.manifest.sendTo)
			if str(row.manifest.get("deliverTo",""))!="": body += " The result may create another reply draft in the Inbox."
		if row.status=="held":
			body += "\n\nReviewer:\n"+row.feedback
			hint += "     Enter   Approve     B   Send back     X   Drop"
		elif retryable(row): hint += "     R   Retry from beginning"
		hint += "     ↑ / ↓   Browse"
	return {"title":"Workflow jobs","subtitle":subtitle,"body":with_note(body),"hint":hint}

func key(code):
	var selected = starnet.line_jobs.find(shown_id)
	var held = selected.get("status")=="held"
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			note = ""
			index = clampi(index+(-1 if code==KEY_UP else 1),0,maxi(0,rows().size()-1))
		KEY_S:
			ask("Search workflow jobs by name, status, resident, task, result, or note. Leave blank to show all jobs.",query,"search")
		KEY_C:
			query = ""
			index = 0
			removing = null
			note = "Search cleared."
		KEY_R:
			if retryable(selected):
				var mark = "retry-%d" % shown_id
				if removing!=mark:
					removing = mark
					note = "Press R again to restart this workflow from its first step."
				else: retry_job(selected)
			else: note = "This workflow cannot be retried."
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

func entry(text,tag):
	if tag=="search":
		query = text.strip_edges()
		index = 0
		removing = null
		note = "%d matching job%s." % [rows().size(),"" if rows().size()==1 else "s"] if query!="" else "Showing all jobs."
		return
	var problem = starnet.decide_job(held_job,"back",text)
	open(problem if problem!="" else "Sent back.")
