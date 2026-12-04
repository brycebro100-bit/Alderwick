extends SceneTree
## Review panel: member counts, round 1 -> 2, tally and dissent, report saving, one panel at a time, failures. Needs an isolated APPDATA.
const ReviewPanel = preload("res://panel.gd")
const NativeTools = preload("res://native_tools.gd")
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
	var prompts = []
	var p = ReviewPanel.new()
	p.launcher = func(id,prompt):
		prompts.append(prompt)
		return ""
	var Q = "Red team: find problems"
	check("Fixture has three residents",town.w.agents.size()>=3)
	check("One member is refused",p.start(sn,[0],Q,"Ship it?")!="" and not p.active())
	check("Four members are refused",p.start(sn,[0,1,2,3],Q,"Ship it?")!="" and not p.active())
	check("The same resident twice is refused",p.start(sn,[0,0],Q,"Ship it?")!="")
	check("An empty question is refused",p.start(sn,[0,1],Q," ")!="")
	check("Three members start round 1",p.start(sn,[0,1,2],Q,"Ship it?")=="" and p.round==1 and prompts.size()==3 and prompts[0].contains("Ship it?"))
	check("A second panel is refused",p.start(sn,[0,1],Q,"Again?")!="")
	check("A workflow-blocked start message exists",sn.start_workflow({"steps":[]})!="")
	p.member_finished(0,"Looks risky.")
	p.member_finished(1,"Fine by me.")
	check("Round 2 waits for every member",p.round==1 and prompts.size()==3)
	p.member_finished(2,"Needs tests.")
	check("Round 2 starts when all answered",p.round==2 and prompts.size()==6 and prompts[3].contains("Needs tests.") and prompts[3].contains("VERDICT"))
	p.member_finished(0,"I stay cautious.\nVERDICT: revise")
	p.member_finished(1,"Agreed it is ok.\nVERDICT: approved")
	check("Not done until the last final answer",p.active())
	p.member_finished(2,"Ship it.\nVERDICT: approved")
	check("Panel is done",p.state=="done" and not p.active())
	check("Tally is right",p.tally()=="2 approved · 1 revise")
	var text = p.build_report()
	check("Report names the dissenter and question",text.contains("Dissent: %s (revise)" % p.names[0]) and text.contains("Ship it?"))
	check("Report was saved",p.report.begins_with("files/panels/panel-") and FileAccess.file_exists(OS.get_user_data_dir().path_join("core-native").path_join(NativeTools.new(sn.w,-1).who()).path_join(p.report)))
	var listed = sn.budget.outputs.runs.filter(func(r): return r.get("title","")!="" and str(r.get("deliverable",{}).get("title","")).begins_with("Review panel: Ship it?") and r.artifacts.any(func(a): return a.path==p.report))
	check("The saved report is in the outputs library",listed.size()==1 and listed[0].deliverable.summary=="2 approved · 1 revise" and listed[0].resident=="Orchestrator")
	var shown = town.screens.outputs.rows().filter(func(row): return row.path==p.report)
	check("The Outputs screen lists it as a viewable file",shown.size()==1 and shown[0].who=="Orchestrator")
	var one = p.save_report("same")
	var two = p.save_report("same")
	check("Saving twice does not overwrite",one!="" and two!="" and one!=two)
	check("A finished panel lets a new one start",p.start(sn,[0,1],"Decide: pick an option","A or B?")=="" and p.round==1)
	p.member_finished(1,"",false,"","timed out")
	check("A failed answer ends the panel with a note",p.state=="failed" and p.note.contains(p.names[1]) and p.note.contains("timed out") and not p.active())
	print("FAILURES=%d" % failures)
	quit(1 if failures>0 else 0)
