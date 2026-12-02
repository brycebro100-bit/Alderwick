extends RefCounted
## One temporary resident snapshot per recap, processed on a later game tick.
const LIMIT = 4
const TTL_MS = 10000
var pending = {}

func enqueue(resident: int, resident_name: String, rows: Array, now: int) -> String:
	expire(now)
	if pending.has(resident): return "This resident already has a recap pending."
	if pending.size() >= LIMIT: return "All recap helpers are busy."
	var prompts: Array[String] = []
	for row in rows.slice(0, 3):
		prompts.append(str(row.get("title", "Task")).left(100))
	pending[resident] = {"name": resident_name, "prompts": prompts, "expires": now + TTL_MS}
	return ""

func expire(now: int):
	for resident in pending.keys():
		if pending[resident].expires <= now:
			pending.erase(resident)

func step(now: int) -> String:
	expire(now)
	if pending.is_empty(): return ""
	var resident = pending.keys()[0]
	var copy = pending[resident]
	pending.erase(resident)
	var summary = "No recorded tasks." if copy.prompts.is_empty() else " | ".join(copy.prompts)
	return "%s task recap: %s" % [copy.name, summary]
