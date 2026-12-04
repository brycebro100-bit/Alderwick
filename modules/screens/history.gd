extends "res://modules/screens/screen.gd"
## A resident's recent runs (the Orchestrator's when resident is -1), with a star rating for each.

var resident = -1
var index = 0
var selected_run = null
var query = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_0,KEY_1,KEY_2,KEY_3,KEY_4,KEY_5,KEY_R,KEY_S,KEY_C,KEY_P,KEY_E]

func open_for(resident_id):
	resident = resident_id
	selected_run = null
	index = 0
	query = ""
	return open()

func runs():
	var rows = starnet.run_history(resident).get("runs",[])
	if selected_run!=null and rows.find_custom(func(row): return is_same(row,selected_run))<0: rows.append(selected_run)
	if query=="": return rows
	var needle = query.to_lower()
	return rows.filter(func(row):
		var searchable = [str(row.get("title","")),str(row.get("preview","")),str(row.get("model","")),
			str(row.get("end","")),str(row.get("at","")),str(row.get("resident",starnet.name_of(resident)))]
		var activity = row.get("activity",[])
		if activity is Array:
			for receipt in activity:
				if receipt is Dictionary: searchable.append(str(receipt.get("tool",""))+" "+str(receipt.get("summary",""))+" "+str(receipt.get("status",""))+(" approved" if receipt.get("approved",false) else ""))
		var artifacts = row.get("artifacts",[])
		if artifacts is Array:
			for artifact in artifacts:
				if artifact is Dictionary: searchable.append(str(artifact.get("path",artifact.get("target",""))))
		return " ".join(PackedStringArray(searchable)).to_lower().contains(needle))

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
	if code==KEY_E: learn()
	elif code==KEY_P:
		reuse_prompt()
	elif code==KEY_S:
		ask("Search past runs by task, result, model or output path. Leave blank to show all runs.",query,"search")
	elif code==KEY_C:
		query = ""
		index = 0
		note = "Search cleared."
	elif code in [KEY_UP,KEY_DOWN]:
		index = step(index,code,runs().size())
		removing = null
		note = ""
	elif code==KEY_R: rewind()
	else:
		removing = null
		rate(code-KEY_0)

func time_seconds(value):
	if value is int or value is float: return int(float(value)/1000.0) if float(value)>100000000000.0 else int(value)
	var text = str(value).strip_edges()
	return Time.get_unix_time_from_datetime_string(text) if text!="" else 0

## Recover the original player message when it can be matched to the saved ledger title.
## The ledger intentionally keeps only the first 160 characters of each prompt.
func conversation_prompt(row,title):
	var saved = starnet.conversation(resident).rows()
	# Chat and ledger `at` values use the same local ISO timestamp. Prefer them over
	# the ledger's UTC epoch so candidate ordering stays correct in every time zone.
	var run_at = time_seconds(row.get("at",row.get("ts","")))
	var best = ""
	var best_score = 0
	var best_distance = 2147483647
	var marker = title.find("The player now says:\n")
	var title_message = title.substr(marker+21).strip_edges() if marker>=0 else title
	var lower_title = title.to_lower().replace("\n"," ").strip_edges()
	var lower_message = title_message.to_lower().replace("\n"," ").strip_edges()
	for message in saved:
		if message.get("who","")!="you": continue
		var candidate = str(message.get("text","")).strip_edges()
		if candidate=="": continue
		var candidate_at = time_seconds(message.get("at",""))
		var distance = absi(run_at-candidate_at) if run_at>0 and candidate_at>0 else 2147483647
		if run_at>0 and candidate_at>0 and (candidate_at>run_at or run_at-candidate_at>14*86400): continue
		var lower_candidate = candidate.to_lower().replace("\n"," ").strip_edges()
		var score = 0
		if lower_title.contains(lower_candidate) and lower_candidate.length()>=12: score = 3
		if lower_candidate.contains(lower_title) and lower_title.length()>=32: score = 4
		if lower_message.contains(lower_candidate) and lower_candidate.length()>=12: score = maxi(score,4)
		if lower_candidate.contains(lower_message) and lower_message.length()>=24: score = maxi(score,4)
		if score>best_score or (score==best_score and score>0 and distance<best_distance):
			best = candidate
			best_score = score
			best_distance = distance
	return best

func reusable_prompt(row):
	var prompt = str(row.get("prompt","" )).strip_edges()
	if prompt!="": return {"text":prompt,"source":"saved prompt"}
	var title = str(row.get("title","" )).strip_edges()
	if title=="": return {}
	var matched = conversation_prompt(row,title)
	if matched!="": return {"text":matched,"source":"conversation"}
	var marker = title.find("The player now says:\n")
	if marker>=0: title = title.substr(marker+21).strip_edges()
	if title=="": return {}
	return {"text":title,"source":"saved title" if str(row.get("title","")).length()<160 else "saved title may be shortened"}

func reuse_prompt():
	var rows = runs()
	if rows.is_empty():
		note = "There is no run selected to reuse."
		return
	var row = rows[clampi(index,0,rows.size()-1)]
	var prompt = reusable_prompt(row)
	if prompt.is_empty():
		note = "This run has no saved prompt to reuse."
		return
	var name = str(row.get("resident",starnet.name_of(resident)))
	var target = starnet.find_resident(name)
	if target==-2:
		note = "%s is no longer in the crew, so this prompt cannot be opened in their chat." % name
		return
	town.town_chat.open(target)
	town.town_chat.composer.text = prompt.text
	town.town_chat.composer.caret_column = prompt.text.length()
	town.town_chat.feedback = ""
	town.town_chat.update_send()
	town.town_chat.composer.grab_focus()
	if prompt.source=="conversation": note = "Loaded the matching original message into %s's composer. It has not been sent." % name
	elif prompt.source=="saved title may be shortened": note = "Loaded the saved task title into %s's composer. This older record may contain only the first 160 characters. It has not been sent." % name
	else: note = "Loaded the saved task text into %s's composer. It has not been sent." % name

func can_learn(row):
	return row.get("end","")=="error" or str(row.get("problem",""))!="" or (row.get("rating") is float and row.rating>0 and row.rating<=2)

## Asks the resident once what to do differently; the lessons wait in the Second Brain for the player.
func learn():
	var rows = runs()
	if rows.is_empty(): return
	var row = rows[clampi(index,0,rows.size()-1)]
	note = starnet.learn_from_run(row,func(text): note = text)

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

func entry(text,tag):
	if tag=="search":
		query = text.strip_edges()
		index = 0
		removing = null
		note = "%d matching run%s." % [runs().size(),"" if runs().size()==1 else "s"] if query!="" else "Showing all runs."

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
	var body = notice if notice!="" else ("No runs match ‘%s’. Press C to clear the search." % query if query!="" else "No recent runs.")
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
		var activity = row.get("activity",[])
		if activity is Array and not activity.is_empty():
			body += "\n\nTool activity"
			for receipt in activity.slice(0,32):
				if not receipt is Dictionary: continue
				var label = str(receipt.get("tool","tool")).replace("_"," ").capitalize()
				var summary = str(receipt.get("summary","")).strip_edges()
				var status = str(receipt.get("status","")).strip_edges()
				var approval = " · approved by you" if receipt.get("approved",false) else ""
				body += "\n• %s%s%s%s" % [label,(" — "+summary) if summary!="" else "",(" · "+status.to_lower()) if status!="" else "",approval]
			var omitted = int(row.get("activityOmitted",0))
			if omitted>0: body += "\n… and %d more tool calls" % omitted
		elif int(row.get("toolCount",0))>0:
			body += "\n\nTool activity was not saved for this older run."
		var reply = str(row.get("preview","")).strip_edges()
		if reply!="": body += "\n\n"+reply
		if notice!="": body = notice+"\n\n"+body
	var display_body = with_note(body.strip_edges())
	var legacy_body = (meta+"\n\n"+heading+"\n\n"+body.strip_edges()) if heading!="" else body
	if notice!="" and heading!="": legacy_body = notice+"\n\n"+meta+"\n\n"+heading+"\n\n"+body.trim_prefix(notice+"\n\n").strip_edges()
	return {"title":starnet.name_of(resident)+" · Run history","subtitle":starnet.growth.line(starnet.name_of(resident)),"heading":heading,"meta":meta,"body":with_note(legacy_body),"display_body":display_body,
		"hint":"↑ / ↓   Browse     P   Reuse prompt     %sS   Search%s     1-5   Rate     R   Rewind     J / Esc   Close" % ["E   Learn from this     " if not rows.is_empty() and can_learn(rows[index]) and not rows[index].get("lessons",false) else "",(" · C   Clear" if query!="" else "")]}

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
