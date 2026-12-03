extends RefCounted
const LIMIT = 4
const HISTORY = 16
const LIFETIME_MS = 120000
var active = {}
var finished = {}
var next_id = 1

func start(controller, resident, task):
	task = task.strip_edges()
	if task.is_empty() or task.length() > 4000: return "Enter a task of 1 to 4000 characters."
	if active.size() >= LIMIT: return "All four helpers are busy."
	var id = next_id
	var problem = controller.launch_run(resident, task, false, controller.persona(resident) + " Complete the assigned task independently using the supplied text. You have no tools.", id)
	if problem != "": return problem
	next_id += 1
	return "Started helper #%d." % id

func attach(id, stream):
	active[id] = {"stream":stream, "deadline":Time.get_ticks_msec() + LIFETIME_MS}

func cancel(id):
	if not active.has(id): return "Choose an active helper."
	var stream = active[id].stream
	stream.runner.cancel()
	stream.step()
	return "Cancelled helper #%d." % id

## A running helper takes one tool-free request, so new direction restarts it with the note added.
func steer(controller, id, note):
	note = note.strip_edges()
	if not active.has(id) or note.is_empty(): return "Choose an active helper and write the new direction."
	var rec = active[id].stream.rec
	var task = rec.prompt + "\nFurther direction: " + note
	if task.length() > 4000: return "The task with this direction would pass 4000 characters."
	var resident = rec.resident
	var stream = active[id].stream
	if not stream.ready:
		# No request has started yet. Reuse its in-flight pre-run snapshot for the revised task.
		var cancelled = rec.duplicate(true)
		cancelled.status = "cancelled"
		complete(id,cancelled)
		var replacement = next_id
		next_id += 1
		rec.helper_id = replacement
		rec.prompt = task
		attach(replacement,stream)
		return "Restarted with your direction. Started helper #%d." % replacement
	cancel(id)
	var answer = start(controller, resident, task)
	return "Restarted with your direction. " + answer if answer.begins_with("Started") else answer

func step(now):
	for id in active.keys():
		if now >= active[id].deadline: cancel(id)
		else: active[id].stream.step()

func complete(id, record):
	active.erase(id)
	finished[id] = record
	if finished.size() > HISTORY: finished.erase(finished.keys()[0])

func describe(resident):
	var lines = PackedStringArray()
	for jobs in [active, finished]:
		for id in jobs:
			var rec = jobs[id].stream.rec if jobs == active else jobs[id]
			if rec.resident == resident:
				lines.append("#%d  %s  %s\n%s" % [id, rec.status, rec.prompt, rec.error if rec.error != "" else rec.text])
	return "\n\n".join(lines) if lines.size() else "No helpers for this resident."
