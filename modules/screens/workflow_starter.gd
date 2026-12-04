extends "res://modules/screens/screen.gd"
## Builds a reviewed two-resident workflow, or reviews an imported JSON manifest before it runs.

const TaskWorkflow = preload("res://task_workflow.gd")
const NativeBudget = preload("res://native_budget.gd")
const ReviewPanel = preload("res://panel.gd")
const WORKFLOW_LIBRARY_PATH = "user://core-native/workflow-library.json"
const WORKFLOW_LIBRARY_LIMIT = 20
const WORKFLOW_LIBRARY_FILE_LIMIT = 1048576
const WORKFLOW_MANIFEST_LIMIT = 262144
const WORKFLOW_NAME_LIMIT = 48
const PATTERNS = ["Research then review", "Draft then edit", "Custom handoff sequence", "Saved workflows", "Review panel"]
const GOALS = [
	["Research this goal using current, reliable sources. Cross-check important claims and produce a concise brief with links. Goal: ",
		"Review the handed-off research for factual support, source quality, missing context, and clarity. Check important claims against the supplied links where possible, then return an improved brief and note unresolved uncertainty. Goal: "],
	["Create a useful first draft for this goal. Choose a clear structure and audience, note any assumptions, and deliver the complete draft. Goal: ",
		"Edit the handed-off draft for correctness, completeness, clarity, and fit for its audience. Preserve strong material, improve weak sections, and return the polished version with a short change note. Goal: "]
]

var stage = "pattern"
var pattern_index = 0
var resident_choice = 0
var first_resident = -1
var second_resident = -1
var goal = ""
var max_usd = 0.0
var budget_return_stage = "review"
var custom_steps = []
var custom_resident = -1
var custom_choice = 0
var imported_manifest = {}
var imported_problem = ""
var imported = false
var started = false
var library = []
var library_readable = true
var library_problem = ""
var saved_index = 0
var saved_manifest = {}
var saved_problem = ""
var pending_delete_index = -1
var delete_return_stage = "saved_list"
var schedule_choice = 0
var scheduled_manifest = {}
var scheduled_trigger_label = ""
var schedule_added = false
var panel_members = []
var panel_purpose = 0
var panel_question = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_I,KEY_B,KEY_P,KEY_S,KEY_A,KEY_D,KEY_Y,KEY_N,KEY_T]

func open(text=""):
	stage = "pattern"
	pattern_index = 0
	resident_choice = 0
	first_resident = -1
	second_resident = -1
	goal = ""
	max_usd = maxf(0.0,float(starnet.budget.caps.run)*2.0)
	budget_return_stage = "review"
	custom_steps = []
	custom_resident = -1
	custom_choice = 0
	imported_manifest = {}
	imported_problem = ""
	imported = false
	started = false
	load_workflow_library()
	saved_index = 0
	saved_manifest = {}
	saved_problem = ""
	pending_delete_index = -1
	scheduled_manifest = {}
	scheduled_trigger_label = ""
	schedule_added = false
	panel_members = []
	panel_purpose = 0
	panel_question = ""
	return super(text)

func resident_ids():
	return range(town.w.agents.size())

func available_for_second():
	return resident_ids().filter(func(id): return id!=first_resident)

func review_manifest(manifest):
	stage = "import_review"
	imported = true
	started = false
	imported_manifest = manifest.duplicate(true) if manifest is Dictionary else {}
	var candidate = TaskWorkflow.new()
	imported_problem = candidate.prepare(imported_manifest,starnet)
	note = "Review the imported workflow. It will not run until you press Start."
	town.show_screen(self)

func import_problem(message):
	stage = "import_review"
	imported = true
	started = false
	imported_manifest = {}
	imported_problem = message
	note = "The selected file could not be loaded."
	town.show_screen(self)

func ask_goal():
	stage = "goal"
	ask("What should this two-resident workflow accomplish? Up to 10,000 characters.",goal,"goal")

func ask_panel_question():
	stage = "panel_question"
	ask("What should the panel answer? Up to 10,000 characters.",panel_question,"panel_question")

func start_panel():
	var problem = starnet.panel.start(starnet,panel_members,ReviewPanel.PURPOSES.keys()[panel_purpose],panel_question)
	note = problem if problem!="" else "ReviewPanel started: every member answers alone, then reads the others and votes."

func ask_budget(return_stage="review"):
	budget_return_stage = return_stage
	stage = "budget"
	ask("Workflow spend limit in USD. Enter 0 for no additional workflow cap; daily and per-run caps still apply.",str(max_usd),"budget")

func entry(text,tag):
	if tag=="save_workflow":
		save_guided_workflow(text)
	elif tag=="goal":
		goal = text.strip_edges()
		if goal=="":
			stage = "goal"
			note = "Enter a goal before reviewing the workflow."
			return
		if goal.length()>10000:
			stage = "goal"
			note = "Keep the goal to 10,000 characters so both generated steps fit the workflow limit."
			return
		ask_budget()
	elif tag=="panel_question":
		panel_question = text.strip_edges()
		stage = "panel_review" if panel_question!="" else "panel_question"
		note = "Review the panel. Starting spends each member's normal run budget twice." if panel_question!="" else "Enter a question first."
	elif tag=="budget":
		var value = text.strip_edges()
		if not RegEx.create_from_string("^\\$?\\d+(?:\\.\\d{1,4})?$").search(value):
			stage = "budget"
			note = "Enter a non-negative amount such as 0, 0.50, or 2.00."
			return
		var amount = value.trim_prefix("$").to_float()
		if not is_finite(amount) or amount>1000000.0:
			stage = "budget"
			note = "Enter a finite spend limit no greater than 1,000,000 USD."
			return
		max_usd = amount
		stage = budget_return_stage
		note = "Review the steps and spending limits. Starting requires a separate confirmation."
	elif tag=="custom_task":
		var task = text.strip_edges()
		if task=="":
			stage = "custom_task"
			note = "Enter a task for this workflow step."
			return
		if task.length()>10000:
			stage = "custom_task"
			note = "Keep each step under 10,000 characters."
			return
		custom_steps.append({"resident":starnet.name_of(custom_resident),"task":task})
		custom_choice = 0
		stage = "custom_step"
		note = "Step %d added. Each following step receives the prior result." % custom_steps.size()
	elif tag=="schedule_daily":
		var value = text.strip_edges()
		if RegEx.create_from_string("^(?:[01][0-9]|2[0-3]):[0-5][0-9]\\z").search(value)==null:
			stage = "saved_schedule_daily"
			note = "Enter a local 24-hour time such as 09:30."
			return
		build_schedule_review("dailyAt",value)
	elif tag=="schedule_interval":
		var value = text.strip_edges()
		if not value.is_valid_int() or int(value)<5 or int(value)>10080:
			stage = "saved_schedule_interval"
			note = "Enter a whole interval from 5 to 10,080 minutes."
			return
		build_schedule_review("everyMinutes",int(value))

func key(code):
	if code==KEY_I:
		town.open_workflow_json_picker()
		return
	if started: return
	if imported:
		if code==KEY_B:
			open()
		elif code in [KEY_S,KEY_ENTER,KEY_KP_ENTER]:
			start_imported()
		return
	if stage=="delete_confirm":
		if code==KEY_Y: delete_saved_workflow()
		elif code in [KEY_N,KEY_B]:
			stage = delete_return_stage
			pending_delete_index = -1
			note = "Workflow kept."
		return
	match stage:
		"pattern":
			if code in [KEY_UP,KEY_DOWN]: pattern_index = posmod(pattern_index+(-1 if code==KEY_UP else 1),PATTERNS.size())
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				if pattern_index==3:
					stage = "saved_list"
					saved_index = 0
					load_workflow_library()
				elif resident_ids().is_empty(): note = "Recruit at least one resident to build a workflow."
				elif (pattern_index<2 or pattern_index==4) and resident_ids().size()<2: note = "Recruit at least two residents for the selected workflow pattern."
				elif pattern_index==4:
					panel_members = []
					stage = "panel_pick"
					resident_choice = 0
				elif pattern_index==2:
					custom_steps = []
					custom_choice = 0
					begin_custom_step()
				else:
					stage = "first_resident"
					resident_choice = 0
		"first_resident":
			var people = resident_ids()
			if code in [KEY_UP,KEY_DOWN]: resident_choice = clampi(resident_choice+(-1 if code==KEY_UP else 1),0,people.size()-1)
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				first_resident = people[resident_choice]
				stage = "second_resident"
				resident_choice = 0
			elif code==KEY_B: stage = "pattern"
		"second_resident":
			var people = available_for_second()
			if code in [KEY_UP,KEY_DOWN]: resident_choice = clampi(resident_choice+(-1 if code==KEY_UP else 1),0,people.size()-1)
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				second_resident = people[resident_choice]
				ask_goal()
			elif code==KEY_B:
				stage = "first_resident"
				resident_choice = maxi(0,resident_ids().find(first_resident))
		"goal":
			if code in [KEY_ENTER,KEY_KP_ENTER]: ask_goal()
			elif code==KEY_B: stage = "second_resident"
		"budget":
			if code in [KEY_ENTER,KEY_KP_ENTER]: ask_budget()
			elif code==KEY_B: stage = "custom_step" if budget_return_stage=="custom_review" else "goal"
		"review":
			if code==KEY_S: start_guided()
			elif code==KEY_A: ask_save_workflow()
			elif code==KEY_B: ask_budget()
		"panel_pick":
			var people = resident_ids()
			if code in [KEY_UP,KEY_DOWN]: resident_choice = clampi(resident_choice+(-1 if code==KEY_UP else 1),0,people.size()-1)
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				if panel_members.has(people[resident_choice]): panel_members.erase(people[resident_choice])
				elif panel_members.size()<3: panel_members.append(people[resident_choice])
			elif code==KEY_S:
				if panel_members.size()<2: note = "Mark 2 or 3 residents with Enter first."
				else: stage = "panel_purpose"
			elif code==KEY_B: stage = "pattern"
		"panel_purpose":
			if code in [KEY_UP,KEY_DOWN]: panel_purpose = posmod(panel_purpose+(-1 if code==KEY_UP else 1),ReviewPanel.PURPOSES.size())
			elif code in [KEY_ENTER,KEY_KP_ENTER]: ask_panel_question()
			elif code==KEY_B: stage = "panel_pick"
		"panel_question":
			if code in [KEY_ENTER,KEY_KP_ENTER]: ask_panel_question()
			elif code==KEY_B: stage = "panel_purpose"
		"panel_review":
			if code==KEY_S: start_panel()
			elif code==KEY_B: ask_panel_question()
		"custom_resident":
			var people = resident_ids()
			if code in [KEY_UP,KEY_DOWN]: resident_choice = clampi(resident_choice+(-1 if code==KEY_UP else 1),0,people.size()-1)
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				custom_resident = people[resident_choice]
				stage = "custom_task"
				ask("Task for %s · step %d of up to 20. Up to 10,000 characters." % [starnet.name_of(custom_resident),custom_steps.size()+1],"","custom_task")
			elif code==KEY_B:
				stage = "pattern" if custom_steps.is_empty() else "custom_step"
		"custom_task":
			if code==KEY_ENTER: ask("Task for %s · step %d of up to 20." % [starnet.name_of(custom_resident),custom_steps.size()+1],"","custom_task")
			elif code==KEY_B: stage = "custom_resident"
		"custom_step":
			if code in [KEY_UP,KEY_DOWN]: custom_choice = posmod(custom_choice+(-1 if code==KEY_UP else 1),2)
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				if custom_choice==0 and custom_steps.size()<20: begin_custom_step()
				else: ask_budget("custom_review")
			elif code==KEY_B:
				custom_steps.pop_back()
				if custom_steps.is_empty(): stage = "pattern"
				else: stage = "custom_step"
		"custom_review":
			if code==KEY_S: start_guided()
			elif code==KEY_A: ask_save_workflow()
			elif code==KEY_B: ask_budget("custom_review")
		"saved_list":
			if code in [KEY_UP,KEY_DOWN]: saved_index = clampi(saved_index+(-1 if code==KEY_UP else 1),0,maxi(0,library.size()-1))
			elif code in [KEY_ENTER,KEY_KP_ENTER] and not library.is_empty(): open_saved_review(saved_index)
			elif code==KEY_D and not library.is_empty(): request_delete_saved(saved_index)
			elif code==KEY_B: stage = "pattern"
		"saved_review":
			if code==KEY_S: start_saved_workflow()
			elif code==KEY_T and not schedule_added: begin_saved_schedule()
			elif code==KEY_D: request_delete_saved(saved_index)
			elif code==KEY_B: stage = "saved_list"
		"saved_schedule_type":
			if code in [KEY_UP,KEY_DOWN]: schedule_choice = posmod(schedule_choice+(-1 if code==KEY_UP else 1),2)
			elif code in [KEY_ENTER,KEY_KP_ENTER]:
				if schedule_choice==0:
					stage = "saved_schedule_daily"
					ask("Run this workflow every day at local time HH:MM (24-hour format).","09:00","schedule_daily")
				else:
					stage = "saved_schedule_interval"
					ask("Run this workflow every N minutes (5 to 10,080).","60","schedule_interval")
			elif code==KEY_B: stage = "saved_review"
		"saved_schedule_daily", "saved_schedule_interval":
			if code==KEY_ENTER:
				if stage=="saved_schedule_daily": ask("Daily local time HH:MM (24-hour format).","09:00","schedule_daily")
				else: ask("Every N minutes (5 to 10,080).","60","schedule_interval")
			elif code==KEY_B: stage = "saved_schedule_type"
		"saved_schedule_review":
			if code==KEY_A: add_saved_schedule()
			elif code==KEY_B: stage = "saved_schedule_type"
			elif code==KEY_D: request_delete_saved(saved_index)

func begin_custom_step():
	if custom_steps.size()>=20:
		ask_budget("custom_review")
		return
	stage = "custom_resident"
	resident_choice = 0

func ask_save_workflow():
	if not library_readable:
		note = "Saved workflow library is unreadable and is protected from being overwritten."
		return
	ask("Name this saved workflow. Saving an existing name replaces that entry.","","save_workflow")

func valid_workflow_name(value):
	return value is String and not value.strip_edges().is_empty() and value.strip_edges().length()<=WORKFLOW_NAME_LIMIT

## Keep library validation structural: a once-valid resident name may no longer exist in this town.
func valid_saved_manifest(manifest):
	if not manifest is Dictionary or not manifest.get("steps") is Array or manifest.steps.is_empty() or manifest.steps.size()>20:
		return false
	for key in manifest.keys():
		if key not in ["name","handoff","steps","maxUsd"]: return false
	if not manifest.get("name","") is String or str(manifest.get("name","")).strip_edges().is_empty() or str(manifest.get("name","")).length()>70: return false
	if not manifest.get("handoff",true) is bool or not manifest.get("handoff",true): return false
	if manifest.has("maxUsd") and (not (manifest.maxUsd is int or manifest.maxUsd is float) or not is_finite(float(manifest.maxUsd)) or float(manifest.maxUsd)<=0.0): return false
	for step in manifest.steps:
		if not step is Dictionary or not step.get("resident") is String or not step.get("task") is String: return false
		if step.resident.strip_edges().is_empty() or step.task.strip_edges().is_empty() or step.task.length()>12000: return false
		for key in step.keys():
			if key not in ["resident","task"]: return false
	return true

func fail_library_read(message="Saved workflow library could not be read. It is protected from being overwritten."):
	library.clear()
	library_readable = false
	library_problem = message

func load_workflow_library():
	library.clear()
	library_readable = true
	library_problem = ""
	if not FileAccess.file_exists(WORKFLOW_LIBRARY_PATH): return
	var file = FileAccess.open(WORKFLOW_LIBRARY_PATH,FileAccess.READ)
	if file==null or file.get_length()>WORKFLOW_LIBRARY_FILE_LIMIT:
		fail_library_read()
		return
	var data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or data.get("version")!=1 or not data.get("workflows") is Array or data.workflows.size()>WORKFLOW_LIBRARY_LIMIT:
		fail_library_read()
		return
	var seen = {}
	for row in data.workflows:
		if not row is Dictionary or not valid_workflow_name(row.get("name")) or not valid_saved_manifest(row.get("manifest")):
			fail_library_read()
			return
		var manifest_json = JSON.stringify(row.manifest)
		if manifest_json.to_utf8_buffer().size()>WORKFLOW_MANIFEST_LIMIT:
			fail_library_read()
			return
		var name = str(row.name).strip_edges()
		var key = name.to_lower()
		if seen.has(key):
			fail_library_read()
			return
		seen[key] = true
		library.append({"name":name,"manifest":row.manifest.duplicate(true)})

func persist_workflow_library():
	if not library_readable or library.size()>WORKFLOW_LIBRARY_LIMIT: return false
	var json = JSON.stringify({"version":1,"workflows":library})
	if json.to_utf8_buffer().size()>WORKFLOW_LIBRARY_FILE_LIMIT: return false
	var directory = ProjectSettings.globalize_path(WORKFLOW_LIBRARY_PATH.get_base_dir())
	if DirAccess.make_dir_recursive_absolute(directory)!=OK and not DirAccess.dir_exists_absolute(directory): return false
	var temp_path = ProjectSettings.globalize_path(WORKFLOW_LIBRARY_PATH+".tmp")
	var dest_path = ProjectSettings.globalize_path(WORKFLOW_LIBRARY_PATH)
	var file = FileAccess.open(WORKFLOW_LIBRARY_PATH+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(json)
	file.flush()
	var written = file.get_error()==OK
	file.close()
	if not written: return false
	return DirAccess.rename_absolute(temp_path,dest_path)==OK

func save_guided_workflow(value):
	var name = str(value).strip_edges()
	if not valid_workflow_name(name):
		stage = "custom_review" if pattern_index==2 else "review"
		note = "Enter a workflow name of 1 to %d characters." % WORKFLOW_NAME_LIMIT
		return
	if not library_readable:
		stage = "custom_review" if pattern_index==2 else "review"
		note = library_problem
		return
	var manifest = guided_manifest()
	manifest.name = name
	if not valid_saved_manifest(manifest):
		stage = "custom_review" if pattern_index==2 else "review"
		note = "This workflow could not be saved because its steps are invalid."
		return
	var encoded = JSON.stringify(manifest)
	if encoded.to_utf8_buffer().size()>WORKFLOW_MANIFEST_LIMIT:
		stage = "custom_review" if pattern_index==2 else "review"
		note = "This workflow is too large to save in the local library."
		return
	var key = name.to_lower()
	var old = library.duplicate(true)
	var existing = library.find_custom(func(row): return str(row.name).to_lower()==key)
	if existing>=0: library[existing] = {"name":name,"manifest":manifest}
	else:
		if library.size()>=WORKFLOW_LIBRARY_LIMIT:
			stage = "custom_review" if pattern_index==2 else "review"
			note = "The saved workflow library is full (%d). Delete an entry before saving another." % WORKFLOW_LIBRARY_LIMIT
			return
		library.append({"name":name,"manifest":manifest})
	if not persist_workflow_library():
		library = old
		stage = "custom_review" if pattern_index==2 else "review"
		note = "Could not save the workflow. The previous library is still available."
		return
	stage = "custom_review" if pattern_index==2 else "review"
	note = "Saved “%s” on this PC%s." % [name," (replaced the entry with that name)" if existing>=0 else ""]

func open_saved_review(index):
	if index<0 or index>=library.size(): return
	saved_index = index
	saved_manifest = library[index].manifest.duplicate(true)
	var candidate = TaskWorkflow.new()
	saved_problem = candidate.prepare(saved_manifest,starnet)
	schedule_added = false
	stage = "saved_review"
	note = "Review saved workflow “%s”. It will not run until you press Start." % library[index].name
	if saved_problem!="": note = "This saved workflow needs attention: %s" % saved_problem

func begin_saved_schedule():
	if schedule_added:
		note = "A schedule for this saved workflow was already added."
		return
	if saved_problem!="":
		note = "This saved workflow cannot be scheduled: %s" % saved_problem
		return
	schedule_choice = 0
	stage = "saved_schedule_type"
	note = "Choose how often this saved workflow should run. It will not be scheduled until you confirm Add schedule."

func build_schedule_review(trigger,value):
	if saved_index<0 or saved_index>=library.size():
		stage = "saved_list"
		return
	scheduled_manifest = saved_manifest.duplicate(true)
	scheduled_manifest[trigger] = value
	var suffix = "daily"
	if trigger=="dailyAt": scheduled_trigger_label = "Daily at %s local time" % value
	else:
		suffix = "every %d min" % int(value)
		scheduled_trigger_label = "Every %d minutes" % int(value)
	scheduled_manifest.name = "%s · %s" % [str(library[saved_index].name).left(48),suffix]
	stage = "saved_schedule_review"
	note = "Review the schedule. Nothing is added until you press A to confirm."

func add_saved_schedule():
	if scheduled_manifest.is_empty():
		note = "Choose a schedule trigger first."
		return
	var problem = starnet.schedule_workflow(scheduled_manifest)
	if problem!="":
		note = problem
		return
	schedule_added = true
	stage = "saved_review"
	note = "Added schedule: %s." % scheduled_trigger_label

func start_saved_workflow():
	if saved_problem!="":
		note = "This saved workflow cannot start: %s" % saved_problem
		return
	var problem = starnet.start_workflow(saved_manifest)
	if problem!="": note = problem
	else:
		started = true
		note = "Saved workflow started. The next step receives the previous result as handoff."

func request_delete_saved(index):
	if not library_readable or index<0 or index>=library.size(): return
	delete_return_stage = "saved_review" if stage=="saved_review" else "saved_list"
	pending_delete_index = index
	stage = "delete_confirm"
	note = "Delete “%s”? Press Y to confirm or N to keep it." % library[index].name

func delete_saved_workflow():
	if not library_readable or pending_delete_index<0 or pending_delete_index>=library.size():
		stage = "saved_list"
		pending_delete_index = -1
		return
	var old = library.duplicate(true)
	var deleted_name = str(library[pending_delete_index].name)
	library.remove_at(pending_delete_index)
	if not persist_workflow_library():
		library = old
		note = "Could not delete the workflow. The previous library is still available."
	else:
		note = "Deleted “%s”." % deleted_name
	saved_index = clampi(pending_delete_index,0,maxi(0,library.size()-1))
	pending_delete_index = -1
	saved_manifest = {}
	saved_problem = ""
	stage = "saved_list"

func guided_manifest():
	if pattern_index==2:
		var custom_name = custom_steps[0].task.left(42).replace("\n"," ")
		var custom = {"name":"Custom · %s" % custom_name,"handoff":true,"steps":custom_steps.duplicate(true)}
		if max_usd>0: custom.maxUsd = max_usd
		return custom
	var plan = GOALS[pattern_index]
	var manifest = {"name":"%s · %s" % [PATTERNS[pattern_index],goal.left(42)],"handoff":true,
		"steps":[{"resident":starnet.name_of(first_resident),"task":plan[0]+goal},
			{"resident":starnet.name_of(second_resident),"task":plan[1]+goal}]}
	if max_usd>0: manifest.maxUsd = max_usd
	return manifest

func start_guided():
	var problem = starnet.start_workflow(guided_manifest())
	if problem!="": note = problem
	else:
		started = true
		note = "Custom workflow started. Each step receives the previous step's result as handoff." if pattern_index==2 else "Workflow started. The second resident receives the first resident's result as handoff."

func start_imported():
	if imported_problem!="":
		note = imported_problem
		return
	var problem = starnet.schedule_workflow(imported_manifest) if starnet.WallSchedules.scheduled(imported_manifest) else starnet.start_workflow(imported_manifest)
	if problem!="": note = problem
	else:
		started = true
		note = "Workflow scheduled." if starnet.WallSchedules.scheduled(imported_manifest) else "Workflow started."

func budget_line(cap):
	var extra = "No workflow-specific cap" if float(cap)<=0 else "Workflow cap %s" % NativeBudget.money(float(cap))
	return "%s · per-run cap %s · resident daily cap %s · town daily cap %s" % [extra,
		NativeBudget.money(float(starnet.budget.caps.run)),NativeBudget.money(float(starnet.budget.caps.resident_day)),
		NativeBudget.money(float(starnet.budget.caps.town_day))]

func imported_summary():
	var manifest = imported_manifest
	if imported_problem!="": return "Import issue:\n%s\n\nChoose another JSON file with I, or return to the guided builder with B." % imported_problem
	return manifest_summary(manifest)

func manifest_summary(manifest):
	var body = "Name: %s\n" % str(manifest.get("name","Workflow"))
	if starnet.WallSchedules.scheduled(manifest):
		var trigger = ["dailyAt","everyMinutes","onceAt","cron","watchFolder","webhook"].filter(func(key): return manifest.has(key))
		if trigger.is_empty(): return "Import issue:\nThe schedule trigger is invalid.\n\nChoose another JSON file with I, or return to the guided builder with B."
		body += "Action: add a schedule (%s = %s)\n" % [trigger[0],str(manifest[trigger[0]])]
	else: body += "Action: start the workflow now\n"
	body += "Handoff: %s\n" % ("on" if manifest.get("handoff",false) else "off")
	body += "Spend: %s\n\n" % budget_line(manifest.get("maxUsd",0))
	for i in manifest.get("steps",[]):
		if i is Dictionary and i.get("branches") is Array:
			body += "Parallel group:\n"
			for branch in i.branches: body += "  · %s — %s\n" % [str(branch.get("resident","?")),str(branch.get("task","")).left(180).replace("\n"," ")]
		elif i is Dictionary:
			body += "· %s%s — %s\n" % [str(i.get("resident","?"))," · reviewer" if i.has("gate") else "",str(i.get("task","")).left(180).replace("\n"," ")]
	return body.strip_edges()+"\n\nStarting requires the explicit Start action."

func copy():
	if imported:
		var hint = "I   Choose another JSON     B   Guided builder     S   Start workflow     Esc   Close"
		if started: hint = "I   Choose another JSON     B   Guided builder     Esc   Close"
		return {"title":"Review workflow import","subtitle":"Imported JSON · no work starts before Start","body":with_note(imported_summary()),"hint":hint}
	var body = ""
	var hint = ""
	match stage:
		"pattern":
			body = "Choose a workflow pattern. Results pass to the next resident in sequence.\n\n"
			for i in PATTERNS.size(): body += "%s %s\n" % ["▶" if i==pattern_index else "·",PATTERNS[i]]
			if pattern_index<3 and resident_ids().is_empty(): body += "\nRecruit a resident before building a workflow."
			elif pattern_index<2 and resident_ids().size()<2: body += "\nRecruit at least two residents for either preset pattern."
			hint = "↑ / ↓   Choose pattern     Enter   Continue     I   Import JSON     Esc   Close"
		"first_resident", "second_resident":
			var second = stage=="second_resident"
			var people = available_for_second() if second else resident_ids()
			body = "Choose %s resident%s work.\n\n" % ["the second" if second else "the first",("; the first is %s" % starnet.name_of(first_resident)) if second else ""]
			for i in people.size(): body += "%s %s\n" % ["▶" if i==resident_choice else "·",starnet.name_of(people[i])]
			hint = "↑ / ↓   Choose resident     Enter   Continue     B   Back     I   Import JSON"
		"goal":
			body = "Pattern: %s\nFirst: %s\nSecond: %s\n\nEnter the shared goal. Each resident receives a task tailored to this pattern." % [PATTERNS[pattern_index],starnet.name_of(first_resident),starnet.name_of(second_resident)]
			hint = "Enter   Enter goal     B   Back     I   Import JSON"
		"budget":
			body = "Workflow cap: %s\n\nThis limit is checked before each next step. A step already running can finish above it. Per-run, resident daily, and town daily caps still apply." % NativeBudget.money(max_usd)
			hint = "Enter   Set spending limit     B   Back     I   Import JSON"
		"review":
			var manifest = guided_manifest()
			body = "Pattern: %s\nGoal: %s\n\n1. %s\n   %s\n\n2. %s receives step 1's result\n   %s\n\nBudget: %s\n\nThe first task's cost can bring total workflow spend above the workflow cap. Existing per-run and daily caps remain active." % [PATTERNS[pattern_index],goal,starnet.name_of(first_resident),manifest.steps[0].task,starnet.name_of(second_resident),manifest.steps[1].task,budget_line(max_usd)]
			hint = "I   Import JSON     Esc   Close" if started else "A   Save     S   Start workflow     B   Change budget     I   Import JSON"
		"panel_pick":
			var people = resident_ids()
			body = "Mark 2 or 3 residents for the panel.\n\n"
			for i in people.size(): body += "%s [%s] %s\n" % ["▶" if i==resident_choice else "·","x" if panel_members.has(people[i]) else " ",starnet.name_of(people[i])]
			hint = "↑ / ↓   Choose resident     Enter   Mark     S   Continue     B   Back"
		"panel_purpose":
			body = "What is the panel for?\n\n"
			for i in ReviewPanel.PURPOSES.size(): body += "%s %s\n" % ["▶" if i==panel_purpose else "·",ReviewPanel.PURPOSES.keys()[i]]
			hint = "↑ / ↓   Choose     Enter   Continue     B   Back"
		"panel_question":
			body = "Enter the question for the panel."
			hint = "Enter   Enter question     B   Back"
		"panel_review":
			body = "Review panel · %s\nMembers: %s\n\nQuestion: %s\n\n%s\n\n%s" % [ReviewPanel.PURPOSES.keys()[panel_purpose],", ".join(panel_members.map(func(id): return starnet.name_of(id))),panel_question,starnet.panel.status_line(),budget_line(0)]
			hint = "S   Start panel     B   Change question     Esc   Close"
		"custom_resident":
			var people = resident_ids()
			body = "Choose a resident for step %d of up to 20.\n\n" % (custom_steps.size()+1)
			for i in people.size(): body += "%s %s\n" % ["▶" if i==resident_choice else "·",starnet.name_of(people[i])]
			hint = "↑ / ↓   Choose resident     Enter   Continue     B   Back     I   Import JSON"
		"custom_task":
			body = "Custom sequence · step %d\nResident: %s\n\nEnter the task. Results from earlier steps will be included as handoff context." % [custom_steps.size()+1,starnet.name_of(custom_resident)]
			hint = "Enter   Add task     B   Choose resident     I   Import JSON"
		"custom_step":
			body = "Custom handoff sequence · %d step%s\n\n" % [custom_steps.size(),"" if custom_steps.size()==1 else "s"]
			for i in custom_steps.size(): body += "%d. %s — %s\n" % [i+1,custom_steps[i].resident,custom_steps[i].task.left(140).replace("\n"," ")]
			var options = ["Add another step" if custom_steps.size()<20 else "20-step limit reached","Review workflow and spending cap"]
			for i in options.size(): body += "%s %s\n" % ["▶" if i==custom_choice else "·",options[i]]
			hint = "↑ / ↓   Choose     Enter   Continue     B   Remove last step     I   Import JSON"
		"custom_review":
			var manifest = guided_manifest()
			body = "Custom handoff sequence · %d steps\n\n" % manifest.steps.size()
			for i in manifest.steps.size(): body += "%d. %s receives the prior result%s\n   %s\n\n" % [i+1,manifest.steps[i].resident,"" if i==0 else " as context",manifest.steps[i].task]
			body += "Budget: %s\n\nThe step already running can finish above the workflow cap. Per-run and daily caps still apply." % budget_line(max_usd)
			hint = "Esc   Close" if started else "A   Save     S   Start workflow     B   Change budget     I   Import JSON"
		"saved_list":
			body = library_problem if not library_readable else ("No saved workflows yet. Build a preset or custom sequence, then use A on its review screen to save it." if library.is_empty() else "Choose a saved workflow to review before it runs.\n\n")
			for i in library.size(): body += "%s %s\n" % ["▶" if i==saved_index else "·",library[i].name]
			hint = "↑ / ↓   Choose     Enter   Review     D   Delete…     B   Back"
		"saved_review":
			body = ("Validation issue: %s\n\n" % saved_problem if saved_problem!="" else "")+manifest_summary(saved_manifest)
			if started: hint = "Esc   Close"
			else: hint = "S   Start now     %sD   Delete…     B   Back" % ("T   Schedule     " if not schedule_added else "")
		"saved_schedule_type":
			body = "Choose when “%s” should run. Schedules use this PC's local time for daily runs.\n\n" % str(library[saved_index].name if saved_index>=0 and saved_index<library.size() else "this workflow")
			var options = ["Every day at a local time","At a repeating interval"]
			for i in options.size(): body += "%s %s\n" % ["▶" if i==schedule_choice else "·",options[i]]
			hint = "↑ / ↓   Choose     Enter   Set trigger     B   Back"
		"saved_schedule_daily":
			body = "Enter the daily local time in 24-hour HH:MM format. The trigger will be shown for review before it is added."
			hint = "Enter   Set time     B   Back"
		"saved_schedule_interval":
			body = "Enter a repeating interval from 5 to 10,080 minutes. The trigger will be shown for review before it is added."
			hint = "Enter   Set interval     B   Back"
		"saved_schedule_review":
			body = "%s\n\n%s\n\nThis schedule will not be added until you explicitly confirm." % [scheduled_trigger_label,manifest_summary(scheduled_manifest)]
			hint = "A   Add schedule     B   Change trigger"
		"delete_confirm":
			var name = str(library[pending_delete_index].name) if pending_delete_index>=0 and pending_delete_index<library.size() else "this workflow"
			body = "Delete the saved workflow “%s”? This removes its local saved entry." % name
			hint = "Y   Confirm delete     N / B   Keep workflow"
	return {"title":"Build a workflow","subtitle":"Guided workflows · review before starting","body":with_note(body),"hint":hint}
