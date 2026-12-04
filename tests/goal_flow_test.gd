extends SceneTree
## Isolated integration check: no model or network request is started.
var stage = SubViewport.new()
var t
var failures = 0

func _initialize():
 root.set_meta("headless_test",true)
 call_deferred("run")

func check(label,ok):
 print(("PASS " if ok else "FAIL ")+label)
 if not ok: failures += 1

func run():
 stage.size = Vector2i(1280,720)
 root.add_child(stage)
 t = load("res://Town.tscn").instantiate()
 stage.add_child(t)
 while not t.w.scene_ready: await process_frame
 for i in 8: await process_frame
 var sn = t.starnet
 var home = t.screens.home
 sn.engine_overrides[sn.agent_id_of(-1)] = "native"
 check("Isolated APPDATA",OS.get_user_data_dir().replace("\\","/").contains("home-test-data"))
 for outcome in ["done","failed","cancelled"]:
  var problem = sn.talk("Prepare the weekly report: "+outcome,-1)
  print("Start result: ",problem)
  check(outcome+" chat starts a run",problem=="" and sn.runs.has(-1))
  if problem!="" or not sn.runs.has(-1): continue
  var rec = sn.runs[-1]
  var stream = sn.streams[-1]
  # Stop the asynchronous checkpoint callback before it can start the model.
  stream.finished = true
  home.open()
  check(outcome+" active across run, Home and crew",sn.run_active(-1) and home.summary().active.has(-1) and t.crew_state(-1)[0]=="working")
  check(outcome+" player message saved",str(sn.conversation(-1).rows()[-1].text).contains(outcome))
  rec.consent = {"promptId":"fixture","tool":"write_file","label":"write the report"}
  check(outcome+" approval appears in Needs You",t.screens.needs.approvals().size()==1)
  rec.status = outcome
  stream.runner.messages = [{"role":"assistant","content":"Report ready"}] if outcome=="done" else []
  rec.text = "Report ready" if outcome=="done" else ""
  var quest = sn.quests.mint({"title":"Report "+outcome,"type":"run"},"","")
  check(outcome+" quest attaches",quest.has("id") and sn.quests.start(quest.get("id",-1),"Orchestrator",rec.runId)=="")
  var before_tasks = sn.record.tasks
  var before_growth = sn.growth.of("Orchestrator").duplicate(true)
  sn.on_stream_end(stream,outcome!="failed","Provider unavailable" if outcome=="failed" else "")
  home.open()
  var last = sn.conversation(-1).rows()[-1]
  check(outcome+" conversation receives result",str(last.text)==("Report ready" if outcome=="done" else "That did not finish: "+("Provider unavailable" if outcome=="failed" else "cancelled")))
  check(outcome+" run and Home settle",not sn.run_active(-1) and not home.summary().active.has(-1) and rec.consent==null)
  var settled = sn.quests.find(quest.get("id",-1))
  check(outcome+" quest settles",settled.get("run","missing")=="" and settled.get("status")==("done" if outcome=="done" else "open"))
  check(outcome+" town record settles",sn.record.tasks==before_tasks+(1 if outcome=="done" else 0))
  var growth = sn.growth.of("Orchestrator")
  check(outcome+" growth settles",growth.attempted==before_growth.attempted+(0 if outcome=="cancelled" else 1) and growth.finished==before_growth.finished+(1 if outcome=="done" else 0))
  # Wait for checkpoint cleanup before the next chat turn; finished prevents model start.
  while sn.checkpoint_jobs.has(sn.checkpoint_key(-1)): await process_frame
 sn.budget.outputs.runs = [{"output_key":"fixture","resident":"Orchestrator","deliverable":{"title":"Weekly report","summary":"Ready"},"artifacts":[]}]
 home.open()
 check("Produced deliverable appears in Outputs and Home",t.screens.outputs.rows().any(func(row): return row.title=="Weekly report") and home.summary().outputs==1)
 sn.budget.ledger.runs = [{"resident":"Orchestrator","title":"Prepare the weekly report","end":"end","ts":Time.get_unix_time_from_system()*1000.0}]
 home.open()
 check("Latest result finds chat-only completion",home.summary().latest.goal=="Prepare the weekly report" and home.summary().latest.outcome=="Finished")
 home.key(KEY_L)
 check("Latest result opens the conversation",t.town_chat.visible and t.town_chat.recipient==-1)
 t.town_chat.dismiss()
 sn.runs[-1] = {"resident":-1,"status":"running","consent":null}
 sn.runs[0] = {"resident":0,"status":"running","consent":null}
 home.open()
 check("Multiple tasks name both workers",home.working_caption(home.summary().active)=="Orchestrator and %s working" % sn.name_of(0))
 home.key(KEY_2)
 check("Multiple tasks open the crew console",t.orch_open and t.explorer.viewing==-1)
 check("Empty successful reply is explained",sn.chat_reply({"status":"done"},"").contains("no written answer"))
 check("Finish log points to Home",sn.end_message("Orchestrator",{"status":"done","prompt":"Prepare report"}).contains("See Home (F2)"))
 t.orch_open = false
 sn.runs.clear()
 print("Goal flow checks finished: ",failures," failure(s)")
 stage.queue_free()
 for i in 3: await process_frame
 quit(1 if failures else 0)






