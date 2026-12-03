extends RefCounted
## Per-conversation goal state. A generation invalidates an in-flight judge after player input.
var goals = {}
var generation = 0

func set_goal(id, text):
	generation += 1
	goals[id] = {"text":text.strip_edges().left(2000),"status":"active","turns":0,"cap":20,"fails":0,"reason":"","generation":generation}

func get_goal(id):
	return goals.get(id,{})

func pause(id, reason):
	if goals.has(id) and goals[id].status=="active":
		goals[id].status = "paused"
		goals[id].reason = reason

func clear(id):
	goals.erase(id)

func verdict(raw):
	var match_result = RegEx.create_from_string("(?s)\\{.*?\\}").search(str(raw))
	var data = JSON.parse_string(match_result.get_string()) if match_result else null
	if not data is Dictionary: return "unreadable"
	if data.get("done") is bool: return "done" if data.done else "continue"
	if str(data.get("verdict","")).to_lower() in ["done","continue"]: return str(data.verdict).to_lower()
	return "unreadable"
