extends "res://modules/screens/screen.gd"
## A resident's recent runs (the Orchestrator's when resident is -1), with a star rating for each.

var resident = -1
var index = 0
var selected_run = null

func keys(): return [KEY_UP,KEY_DOWN,KEY_0,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_R]

func open_for(resident_id):
	resident = resident_id
	selected_run = null
	index = 0
	return open()

func runs():
	var rows = starnet.run_history(resident).get("runs",[])
	if selected_run!=null and rows.find_custom(func(row): return is_same(row,selected_run))<0: rows.append(selected_run)
	return rows

func list_entries(): return runs().map(func(row): return str(row.get("at","")).replace("T"," ").left(16)+"  "+str(row.get("title","Untitled run")))
func list_index(): return index
func list_select(value):
	index = clampi(value,0,maxi(0,runs().size()-1))
	removing = null
	note = ""

## Stars (1 to 5, or 0 to clear) for the run shown, kept with its saved record.
func rate(stars):
	var rows = runs()
	if rows.is_empty(): return
	var row = rows[clampi(index,0,rows.size()-1)]
	if stars==0: row.erase("rating")
	else: row.rating = float(stars)
	starnet.budget.save_ledger()
	var who = str(row.get("resident",starnet.name_of(resident)))
	var level = starnet.growth.rated(who,str(row.get("ts",row.get("at",""))),stars)
	if level>0: starnet.w.log_event("%s reached level %d." % [who,level])

func key(code):
	if code in [KEY_UP,KEY_DOWN]:
		index = step(index,code,runs().size())
		removing = null
		note = ""
	elif code==KEY_R: rewind()
	else:
		removing = null
		rate(code-KEY_0)

func rewind():
	var rows = runs()
	if rows.is_empty(): return
	var row = rows[clampi(index,0,rows.size()-1)]
	var checkpoint = str(row.get("checkpoint",row.get("runId","")))
	if checkpoint=="":
		note = "This older run has no restore point."
		return
	if starnet.checkpoint_busy(resident):
		note = "Wait until this resident and their helpers finish before rewinding."
		removing = null
		return
	if removing!=checkpoint:
		removing = checkpoint
		note = "Rewind this resident's work files? Press Rewind again to confirm. Current files are saved first."
		return
	removing = null
	var store = starnet.checkpoint_store(resident)
	var workspace = starnet.checkpoint_workspace(resident)
	var done = func(result): finish_rewind(row,result)
	if starnet.checkpoint_async(resident,store.restore.bind(workspace,checkpoint),done,store,true):
		note = "Rewinding work files. Please wait."
	else: note = "Could not start rewinding the work files."

func finish_rewind(row,result):
	if not result is Dictionary or not result.get("ok",false):
		note = result.get("message","Could not rewind the files.") if result is Dictionary else "Could not rewind the files."
		return
	row.checkpoint = result.undo
	starnet.budget.save_ledger()
	var changed = result.changed
	var skipped = result.skipped
	var failed = result.failed
	note = "Rewound files: " + (", ".join(PackedStringArray(changed)) if not changed.is_empty() else "nothing changed") + "."
	if not skipped.is_empty(): note += " Skipped: " + ", ".join(PackedStringArray(skipped)) + "."
	if not failed.is_empty(): note += " Could not change: " + ", ".join(PackedStringArray(failed)) + "."
	note += " Press Rewind twice again to undo this rewind."


func copy():
	var snapshot = starnet.run_history(resident)
	var rows = runs()
	var notice = str(snapshot.get("message",""))
	var heading = ""
	var meta = ""
	var body = notice if notice!="" else "No recent runs."
	if not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		var row = rows[index]
		var engine = row.get("engine","native")
		var reason = str(row.get("end",""))
		var outcome = {"done":"Completed","end":"Completed","error":"Failed","cancelled":"Cancelled",
			"max_turns":"Turn limit","budget":"Budget stop"}.get(reason,reason.capitalize())
		var task = str(row.get("title","")).strip_edges()
		heading = task if task!="" else "Task title unavailable."
		meta = "Run %d of %d · %s · %s" % [index+1,rows.size(),"Native" if engine=="native" else "Node relay",outcome]
		body = ""
		var at = str(row.get("at","")).replace("T"," ")
		var model = str(row.get("model","")).strip_edges()
		body += "\n\n%s%s" % [at,("  ·  "+model) if at!="" and model!="" else model]
		var tokens = int(row.get("in",0))+int(row.get("out",0))
		var cost = "$%.4f" % float(row.get("usd",0))
		if row.get("unmetered",false): cost = "unmetered"
		elif row.get("unpriced",false): cost = "price unavailable"
		elif row.get("usageMissing",false): cost = "at least "+cost
		elif row.get("source")=="estimate": cost = "estimated "+cost
		body += "\n%d tokens  ·  %s" % [tokens,cost]
		body += "\nRating: "+("★".repeat(int(row.rating))+"☆".repeat(5-int(row.rating)) if row.get("rating") is float else "not rated.")
		body += outputs_copy(row)
		var reply = str(row.get("preview","")).strip_edges()
		if reply!="": body += "\n\n"+reply
		if notice!="": body = notice+"\n\n"+body
	var display_body = with_note(body.strip_edges())
	var legacy_body = (meta+"\n\n"+heading+"\n\n"+body.strip_edges()) if heading!="" else body
	if notice!="" and heading!="": legacy_body = notice+"\n\n"+meta+"\n\n"+heading+"\n\n"+body.trim_prefix(notice+"\n\n").strip_edges()
	return {"title":starnet.name_of(resident)+" · Run history","subtitle":starnet.growth.line(starnet.name_of(resident)),"heading":heading,"meta":meta,"body":with_note(legacy_body),"display_body":display_body,
		"hint":"↑ / ↓   Browse runs     1-5   Rate     R   Rewind     J / Esc   Close"}

func outputs_copy(row):
	var sections = PackedStringArray()
	var deliverable = row.get("deliverable")
	if deliverable is Dictionary:
		var title = str(deliverable.get("title","")).strip_edges()
		var summary = str(deliverable.get("summary","")).strip_edges()
		if title!="":
			sections.append("Deliverable note\n"+title+("\n"+summary if summary!="" else ""))
	var artifacts = row.get("artifacts",[])
	if artifacts is Array:
		var outputs = PackedStringArray()
		for artifact in artifacts:
			if not artifact is Dictionary: continue
			var location = str(artifact.get("path",artifact.get("target",""))).strip_edges()
			if location!="":
				outputs.append("• "+location)
		if not outputs.is_empty(): sections.append("Recorded outputs\n"+"\n".join(outputs))
	return "\n\n"+"\n\n".join(sections) if not sections.is_empty() else ""
