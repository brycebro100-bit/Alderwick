extends SceneTree
## Runs the same resident controller used by the game. The console only relays player input.
## Windows Task Scheduler runs this with "-- --schedule-tick" and no console: it then declines every approval itself.

var directory = ""
var town
var controller
var revision = 0
var shown_card = null
var last_status = ""
var detached = false

func _initialize():
	call_deferred("run")

func run():
	directory = OS.get_environment("ALDERWICK_CONSOLE_SESSION")
	if directory=="" and "--schedule-tick" in OS.get_cmdline_user_args():
		detached = true
		directory = ProjectSettings.globalize_path("user://scheduled-check")
		DirAccess.make_dir_recursive_absolute(directory)
	if directory=="":
		printerr("Use the Alderwick launcher to start a console task.")
		quit(2)
		return
	var request = {"schedule_tick":true,"inbox":"poll"} if detached else read_json("request.json")
	if not request is Dictionary:
		finish("error","The console did not supply a valid task.",2)
		return
	root.set_meta("standalone_tasks",true)
	root.set_meta("unattended",detached or request.get("schedule_tick",false))
	town = load("res://Town.tscn").instantiate()
	root.add_child(town)
	if town.has_meta("workspace_error"):
		# An open game runs due work itself, so a scheduled check has nothing to report.
		finish("error",town.get_meta("workspace_error"),0 if detached else 3)
		return
	controller = town.starnet
	if request.get("schedule_tick",false):
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://core-native"))
		FileAccess.open(town.BACKGROUND_MARK,FileAccess.WRITE)
	if request.has("connector"):
		var command = request.connector
		if not command is Dictionary:
			finish("error","Invalid connector request.",2)
			return
		var error = ""
		var message = "Connector saved."
		match command.get("action"):
			"add": error = controller.save_connector(command.get("definition"))
			"list":
				if controller.connectors.readable: message = JSON.stringify(controller.connectors.summaries())
				else: error = "The saved connector settings could not be read."
			"remove":
				error = controller.remove_connector(command.get("id"))
				message = "Connector removed."
			"enable","disable":
				var enabled = command.action=="enable"
				error = controller.connectors.set_enabled(command.get("id"),enabled)
				message = "Connector enabled." if enabled else "Connector disabled."
			_: error = "Unknown connector request."
		if error!="": finish("error",error,2)
		else:
			write_status({"status":"done","message":message})
			quit(0)
		return
	if request.has("routine"):
		var command = request.routine
		var schedules = controller.wall_schedules
		if not schedules.ready:
			finish("error","The wall-clock schedule file could not be read.",2)
		elif command.get("action")=="list":
			var lines = schedules.entries().map(func(row): return row.id.trim_prefix("wall-")+"  "+row.line)
			write_status({"status":"done","message":"No scheduled workflows." if lines.is_empty() else "\n".join(PackedStringArray(lines))})
			quit(0)
		elif str(command.get("id")).is_valid_int() and schedules.remove(str(command.id).to_int()):
			write_status({"status":"done","message":"Scheduled workflow removed."})
			quit(0)
		else: finish("error","No scheduled workflow with that number was removed.",2)
		return
	if request.get("inbox")=="list":
		if not controller.inbox.readable:
			finish("error","The saved inbox could not be read.",2)
			return
		write_status({"status":"done","message":JSON.stringify(controller.inbox.visible(controller.connectors))})
		quit(0)
		return
	var inbox_notice = ""
	if request.get("inbox")=="poll":
		controller.inbox.begin(controller.connectors)
		while controller.inbox.busy():
			var decision = read_json("decision.json")
			if (decision is Dictionary and decision.get("action")=="cancel") or owner_gone():
				finish("cancelled","",130)
				return
			write_status({"status":"running","text":""})
			await create_timer(0.1).timeout
		var notice = controller.inbox.notice
		var poll_failed = not controller.inbox.errors.is_empty()
		if not request.get("schedule_tick",false):
			write_status({"status":"done","message":notice})
			quit(1 if poll_failed else 0)
			return
		if controller.inbox.added>0 or poll_failed: inbox_notice = notice
	var manifest = request.get("workflow",{"steps":[{"resident":request.get("resident"),"task":request.get("prompt")}]})
	if request.get("schedule_add",false):
		if not controller.WallSchedules.scheduled(manifest):
			finish("error","Add dailyAt, everyMinutes, onceAt, cron, watchFolder or webhook to schedule this workflow.",2)
			return
		var problem = controller.schedule_workflow(manifest)
		if problem!="": finish("error",problem,2)
		else:
			write_status({"status":"done","message":"Workflow scheduled."})
			quit(0)
		return
	var deadline = Time.get_ticks_msec()+12000
	while not controller.connected() and Time.get_ticks_msec()<deadline:
		await process_frame
	if request.get("schedule_tick",false):
		if not controller.wall_schedules.ready:
			finish("error","The wall-clock schedule file could not be read.",2)
			return
		if not controller.start_due_wall_schedule():
			if not await write_drafts(): return
			write_status({"status":"idle","message":inbox_notice})
			quit(0)
			return
	else:
		var error = controller.start_workflow(manifest)
		if error!="":
			finish("error",error,2)
			return
	var flow = controller.workflow
	var check_owner_at = 0
	while flow.status=="running" or flow.busy(controller):
		var now = Time.get_ticks_msec()
		if now>=check_owner_at:
			check_owner_at = now+1000
			if owner_gone():
				flow.cancel(controller)
		var resident = flow.resident()
		var card = flow.record.get("consent") if flow.record!=null else null
		if not is_same(card,shown_card):
			shown_card = card
			revision += 1
		var approval = {}
		if card is Dictionary:
			approval = {"id":revision,"label":str(card.get("journal",card.label)),"question":card.tool=="brief.ask"}
			if card.has("outbound"): approval.message = card.outbound
			if card.has("inbound"): approval.message = "Share up to %d recent messages with the configured model." % card.inbound
			if not flow.group.is_empty(): approval.resident = controller.name_of(resident)
			if card.has("delegate_author"): approval.resident = card.delegate_author
		# Text from branches working at once would interleave, so it is shown when they finish.
		write_status({"status":"running","step":flow.position,"text":flow.record.text if flow.record!=null and flow.group.is_empty() else "",
			"results":flow.results,"approval":approval})
		if detached and card!=null: controller.answer_consent(resident,"deny")
		var decision = read_json("decision.json")
		if decision is Dictionary:
			DirAccess.remove_absolute(directory.path_join("decision.json"))
			match decision.get("action"):
				"cancel": flow.cancel(controller)
				"allow","deny","answer":
					if card!=null and decision.get("id")==revision:
						if decision.action=="answer": controller.answer_question(resident,str(decision.get("text","")),card)
						else: controller.answer_consent(resident,"once" if decision.action=="allow" else "deny")
		await create_timer(0.08).timeout
	if not controller.finish_wall_schedule():
		town.w.save_game()
		finish("error","The workflow ran but its final schedule status could not be saved.",1)
		return
	if request.get("schedule_tick",false) and not await write_drafts(): return
	town.w.save_game()
	var result = {"status":flow.status,"text":"","error":flow.error,"results":flow.results,"step":flow.results.size(),"message":inbox_notice}
	write_status(result)
	# A held job is saved for the player, so it is not an error.
	quit(0 if flow.status in ["done","held","partial"] else (130 if flow.status=="cancelled" else 1))

## Writes reply drafts that are waiting. Nothing is sent. Returns false after a cancellation.
func write_drafts():
	controller.replies.collect()
	if not controller.replies.busy(): return true
	controller.replies.in_console = true
	while controller.replies.busy():
		var decision = read_json("decision.json")
		if (decision is Dictionary and decision.get("action")=="cancel") or owner_gone():
			if not controller.replies.writing.is_empty(): controller.cancel_run(controller.replies.writing.resident)
			finish("cancelled","",130)
			return false
		write_status({"status":"running","text":""})
		await create_timer(0.1).timeout
	town.w.save_game()
	return true

## The console touches this file while it is alive.
func owner_gone():
	return not detached and Time.get_unix_time_from_system()-FileAccess.get_modified_time(directory.path_join("owner.alive"))>10

func read_json(name):
	var path = directory.path_join(name)
	return JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null

func write_status(data):
	var text = JSON.stringify(data)
	if text==last_status: return
	var temporary = directory.path_join("status.tmp")
	var file = FileAccess.open(temporary,FileAccess.WRITE)
	if file==null: return
	file.store_string(text)
	file.close()
	if DirAccess.rename_absolute(temporary,directory.path_join("status.json"))==OK: last_status = text

func finish(status,message,code):
	write_status({"status":status,"error":message})
	quit(code)
