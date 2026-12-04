extends RefCounted
## A review panel: 2 or 3 residents answer one question on their own (round 1), read each other's answers and
## give a final position ending "VERDICT: approved|revise|blocked" (round 2), then a report is saved.
## Stepped from resident_tasks _process; each answer is an ordinary run, so budget caps and approvals apply.

const TaskWorkflow = preload("res://task_workflow.gd")
const NativeTools = preload("res://native_tools.gd")
const PURPOSES = {
	"Red team: find problems": ["Act as a red team. Find the problems, risks and weak points.","approved means no serious problem remains, revise means it needs changes, blocked means do not go ahead"],
	"Brainstorm: best ideas": ["Brainstorm. Give your best ideas, strongest first.","approved means the panel's ideas are good enough to act on, revise means they need more work, blocked means none are usable"],
	"Decide: pick an option": ["Decide. Pick one option and say why.","approved means you agree with the option most of the panel picked, revise or blocked means you do not"]
}

var state = "idle"    # idle, running, done, failed
var round = 0
var members = []      # resident ids
var names = []
var purpose = ""
var question = ""
var answers = []      # the latest answer from each member, "" until it arrives
var first = []        # round 1 answers
var recs = []         # the run behind each member's current answer
var verdicts = []
var note = ""
var report = ""       # files/ path of the saved report
var launcher = Callable()   # test hook: func(resident,prompt) -> error text
var controller = null

func active(): return state=="running"

func status_line():
	match state:
		"running": return "Panel: round %d, %d of %d answered" % [round,answers.filter(func(a): return a!="").size(),members.size()]
		"done","failed": return note
	return ""

func start(who,ids,chosen,text):
	if active() or who.workflow_active(): return "A workflow or review panel is already running."
	if ids.size()<2 or ids.size()>3 or ids.any(func(id): return ids.count(id)>1 or id<0 or id>=who.w.agents.size()): return "Choose 2 or 3 different residents."
	if not PURPOSES.has(chosen): return "Choose a purpose."
	if text.strip_edges()=="" or text.length()>10000: return "Enter a question of up to 10,000 characters."
	if ids.any(func(id): return who.run_active(id)): return "A chosen resident is busy."
	controller = who
	members = ids.duplicate()
	names = members.map(func(id): return who.name_of(id))
	purpose = chosen
	question = text.strip_edges()
	report = ""
	note = ""
	return launch(1,func(i): return "%s\n\nQuestion: %s\n\nAnswer on your own, in a few short paragraphs." % [PURPOSES[purpose][0],question])

## Starts every member's run for this round. A refusal cancels the ones already started and ends the panel.
func launch(next,make_prompt):
	round = next
	state = "running"
	answers = members.map(func(_id): return "")
	verdicts = members.map(func(_id): return "")
	recs = members.map(func(_id): return null)
	for i in members.size():
		var problem = launcher.call(members[i],make_prompt.call(i)) if launcher.is_valid() else controller.start_run(members[i],make_prompt.call(i))
		if problem!="":
			for j in i:
				if recs[j]: controller.cancel_run(members[j])
			return fail("%s could not start: %s" % [names[i],problem])
		if not launcher.is_valid():
			recs[i] = controller.runs[members[i]]
			recs[i].aloud = false
	return ""

func step():
	if not active(): return
	for i in members.size():
		var rec = recs[i]
		if state=="running" and answers[i]=="" and rec!=null and rec.status!="running":
			member_finished(i,str(rec.get("work",rec.text)),TaskWorkflow.completed(rec),str(rec.text),rec.error if rec.error!="" else str(rec.get("stopReason",rec.status)))

## Takes one member's finished answer. tail is the end of the reply, where a verdict would be.
func member_finished(i,text,ok=true,tail="",why=""):
	if not active() or i<0 or i>=members.size() or answers[i]!="": return
	if not ok or text.strip_edges()=="":
		fail("%s's round %d answer failed (%s)." % [names[i],round,why if why!="" else "no answer"])
		return
	answers[i] = text.strip_edges()
	if round==2: verdicts[i] = TaskWorkflow.verdict(tail if tail!="" else text)
	if answers.any(func(a): return a==""): return
	if round==1:
		first = answers.duplicate()
		launch(2,round_two)
	else: finish()

func round_two(i):
	var others = ""
	for j in members.size():
		if j!=i: others += "%s answered:\n%s\n\n" % [names[j],first[j].left(3000)]
	return "%s\n\nQuestion: %s\n\nYour answer was:\n%s\n\nThe others answered:\n%s\nGive your final position in a short reply. End with a line VERDICT: approved, revise or blocked (%s)." % [PURPOSES[purpose][0],question,first[i].left(3000),others,PURPOSES[purpose][1]]

func fail(why):
	state = "failed"
	note = "Review panel stopped: "+why
	for i in members.size():
		if recs[i]!=null and recs[i].status=="running": controller.cancel_run(members[i])
	controller.w.log_event(note)
	return why

func tally():
	var parts = []
	for word in ["approved","revise","blocked",""]:
		var count = verdicts.count(word)
		if count>0: parts.append("%d %s" % [count,word if word!="" else "no verdict"])
	return " · ".join(parts)

func build_report():
	var text = "# Review panel\n\nPurpose: %s\n\nQuestion: %s\n\nTally: %s\n\n" % [purpose,question,tally()]
	var dissent = []
	for i in members.size():
		if verdicts[i]!="approved": dissent.append("%s (%s)" % [names[i],verdicts[i] if verdicts[i]!="" else "no verdict"])
		var answer = str(first[i]) if i<first.size() else ""
		text += "## %s · %s\n\nAnswer:\n%s\n\nFinal position:\n%s\n\n" % [names[i],verdicts[i] if verdicts[i]!="" else "no verdict",answer.left(800),answers[i].left(800)]
	return text+"Dissent: "+(", ".join(dissent) if not dissent.is_empty() else "none")+"\n"

## Saves the report as files/panels/panel-<stamp>.md in the Orchestrator's folder; never replaces a file. Returns the files/ path or "".
func save_report(stamp=""):
	if stamp=="": stamp = Time.get_datetime_string_from_system().replace(":","-")
	var tools = NativeTools.new(controller.w,-1)
	var folder = tools.safe_path("panels")
	if folder=="" or DirAccess.make_dir_recursive_absolute(folder)!=OK: return ""
	var path = folder.path_join("panel-%s.md" % stamp)
	for n in range(2,100):
		if not FileAccess.file_exists(path): break
		path = folder.path_join("panel-%s-%d.md" % [stamp,n])
	if FileAccess.file_exists(path): return ""
	var file = FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null: return ""
	file.store_string(build_report())
	var good = file.get_error()==OK
	file.close()
	if not good or DirAccess.rename_absolute(path+".tmp",path)!=OK: return ""
	return "files/panels/"+path.get_file()

func finish():
	state = "done"
	report = save_report()
	note = "Review panel finished: %s.%s" % [tally()," Report: "+report if report!="" else " The report could not be saved."]
	controller.w.log_event("Review panel finished: %s." % tally())
	# A zero-cost ledger run is how the Outputs library learns about a file.
	if report!="":
		var title = "Review panel: "+question.replace("\n"," ").left(60)
		controller.budget.record_run("Orchestrator","panel",0,0,0.0,"panel","end",title,tally(),"native",[{"path":report}],{"title":title,"summary":tally()})
