extends SceneTree
## Learning from failed or badly rated runs. The model call is replaced by an injected reply, so nothing leaves this PC.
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
	var Brain = load("res://second_brain.gd")
	var brain = sn.brain
	var who = sn.name_of(1)
	var reply = "LESSON: Harbor report | should_include | 2026 figures | the draft missed them\nLESSON: bad line\nchatter\nlesson: Bram | should_ask | before deleting | it was unwanted\nLESSON: a | b | c\nLESSON: d | e | f"
	check("Only well-formed LESSON lines are read, at most 3",Brain.parse_reflection(reply,"LESSON:",3).size()==3 and Brain.parse_reflection("LESSON: a | b | c\n".repeat(9),"LESSON:",3).size()==3 and Brain.parse_reflection("FACT: a | b | c","LESSON:",3).is_empty())
	check("The prompt carries the rating and the task",Brain.lesson_prompt("Plan it","oops",2).contains("rated 2 of 5") and Brain.lesson_prompt("Plan it","oops",0).contains("failed"))

	var good = {"resident":who,"end":"done","title":"Fine run","preview":"ok","rating":4.0}
	var unrated = {"resident":who,"end":"done","title":"Unrated","preview":"ok"}
	var low = {"resident":who,"end":"done","title":"Poor run","preview":"meh","rating":2.0}
	var failed = {"resident":who,"end":"error","title":"Broken run","preview":"","problem":"The tool crashed."}
	for row in [good,unrated,low,failed]: sn.budget.ledger.runs.push_front(row)
	var screen = town.screens.history
	check("Good, unrated runs offer no E",not screen.can_learn(good) and not screen.can_learn(unrated) and sn.learn_from_run(good,Callable(),"LESSON: x | y | z").begins_with("Only"))
	check("Failed and low-rated runs offer E",screen.can_learn(low) and screen.can_learn(failed))
	check("E is handled by the screen",KEY_E in screen.keys())

	var note = sn.learn_from_run(low,Callable(),reply)
	check("Lessons wait as proposals for the player, never kept",note.begins_with("3 lessons waiting") and brain.pending().size()==3 and brain.pending()[0].by=="failure-review: "+who)
	check("A second E on the same run is refused",sn.learn_from_run(low,Callable(),reply)=="Already asked about this run." and brain.pending().size()==3 and low.lessons)
	var again = {"resident":who,"end":"error","title":"Another","problem":"x"}
	check("A repeated lesson is not proposed twice",sn.learn_from_run(again,Callable(),"LESSON: HARBOR report | should_include | 2026 FIGURES | again")=="No new lessons to keep." and brain.pending().size()==3)
	print("Lessons checks finished: ",failures," failure(s)")
	quit(1 if failures>0 else 0)
