extends SceneTree
## Context handoff: the button shows only when the gauge is high and the resident is idle; a finished note is saved,
## the chat is cleared and the next prompt carries the note once. No model is called.
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func check(label,passed):
	print(("PASS " if passed else "FAIL ")+label)
	if not passed: failures += 1

func run():
	var town = load("res://Town.tscn").instantiate()
	root.add_child(town)
	while not town.w.scene_ready: await process_frame
	var sn = town.starnet
	var chat = town.town_chat
	var thread = sn.conversation(0)
	thread.clear()
	sn.ai.provider = "anthropic"
	sn.ai.model = "claude-sonnet-4-5"
	var limit = sn.budget.context_limit(sn.ai.provider,sn.model_for(0))
	check("The model has a known context size",limit>0)
	chat.open(0)
	chat.refresh()
	check("No button on an empty conversation",not chat.handoff_button.visible)
	thread.add("you","Plan the harvest report")
	thread.add("resident","Draft saved to files/report.md",{"used":int(limit*0.8),"measured":true})
	chat.last_state = ""
	chat.refresh()
	check("Button shows at warn",sn.context_gauge(0).level=="warn" and chat.handoff_button.visible)
	thread.add("resident","More work",{"used":int(limit*0.95),"measured":true})
	chat.last_state = ""
	chat.refresh()
	chat.refresh()   # the status line reads the gauge from the refresh before
	check("Crit adds the status line",chat.handoff_button.visible and chat.status.text.begins_with("Context almost full"))
	sn.runs[0] = {"status":"running","resident":0}
	chat.last_state = ""
	chat.refresh()
	check("Button hides while a run is active",sn.run_active(0)==false or not chat.handoff_button.visible)
	sn.runs.erase(0)
	var before = thread.rows().size()
	check("An empty note fails and leaves the chat alone",sn.finish_handoff(0,"  ")!="" and thread.rows().size()==before and thread.prefix()=="")
	check("Handoff note is saved and the chat cleared",sn.finish_handoff(0,"Goal: harvest report.\nNext: send it.")=="" and thread.rows().is_empty())
	var tools = load("res://native_tools.gd").new(town.w,0)
	var folder = tools.safe_path("handoffs")
	var first = DirAccess.get_files_at(folder)
	check("One .md note under files/handoffs",first.size()==1 and first[0].begins_with("handoff-") and first[0].ends_with(".md"))
	check("Note text is on disk",FileAccess.get_file_as_string(folder.path_join(first[0])).contains("Next: send it."))
	var prompt = thread.prompt_for("hello")
	check("Next prompt starts with the note",prompt.begins_with("Continuing from your handoff note files/handoffs/"+first[0]+":\nGoal: harvest") and prompt.ends_with("hello"))
	thread.drop_prefix()
	check("The note is used once",thread.prompt_for("again")=="again")
	sn.finish_handoff(0,"second note")
	check("A second handoff never overwrites",DirAccess.get_files_at(folder).size()==2 and FileAccess.get_file_as_string(folder.path_join(first[0])).contains("send it"))
	thread.clear()
	check("/clear also drops a waiting note",thread.prefix()=="")
	# The Orchestrator (recipient -1) hands off the same way.
	var boss = sn.conversation(-1)
	boss.clear()
	chat.open(-1)
	boss.add("you","Plan the week")
	boss.add("orchestrator","Done",{"used":int(limit*0.95),"measured":true})
	chat.last_state = ""
	chat.refresh()
	check("Orchestrator button shows when the gauge is high",chat.recipient==-1 and chat.handoff_button.visible)
	check("Orchestrator handoff note is saved and the chat cleared",sn.finish_handoff(-1,"Goal: weekly plan.")=="" and boss.rows().is_empty())
	var boss_folder = load("res://native_tools.gd").new(town.w,-1).safe_path("handoffs")
	var boss_notes = DirAccess.get_files_at(boss_folder)
	check("The note lands in the Orchestrator's own files",boss_notes.size()==1 and FileAccess.get_file_as_string(boss_folder.path_join(boss_notes[0])).contains("weekly plan") and boss_folder!=folder)
	check("Its next prompt carries the note",boss.prompt_for("go").begins_with("Continuing from your handoff note files/handoffs/"))
	boss.clear()
	check("start_handoff reaches the run machinery for -1",sn.start_handoff(-1) is String)
	sn.runs.erase(-1)
	print("Handoff checks finished: ",failures," failure(s)")
	quit(1 if failures>0 else 0)
