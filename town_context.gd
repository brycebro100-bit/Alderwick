extends RefCounted

static func clock(seconds) -> String:
	var minutes = 540+int(seconds*1.7)
	return "%02d:%02d" % [int(minutes/60.0)%24,minutes%60]

static func status(world) -> String:
	var lines = PackedStringArray(["Alderwick, %s. %d residents." % [clock(world.seconds),world.agents.size()]])
	for agent in world.agents:
		lines.append("- %s (%s): %s" % [world.NAMES[agent.id],world.ROLES[agent.id%6],world.life.describe(agent)])
	return "\n".join(lines)

static func resident_info(world,agent) -> String:
	return "%s: %s resident, desk %d in the Hall. Now: %s. Tasks done today: %d." % [
		world.NAMES[agent.id],world.ROLES[agent.id%6],agent.id+1,world.life.describe(agent),agent.get("done",0)]

static func post_journal(world,author,text) -> bool:
	var message = str(text).strip_edges().left(140)
	if message=="": return false
	world.log_event("%s: %s" % [author,message])
	return true

static func journal(world,count) -> String:
	var lines = PackedStringArray()
	# Townsfolk trades are field-log ambience; they would push the crew's real work out of a resident's view.
	for event in world.events.filter(func(e): return not str(e[1]).begins_with("Townsfolk ")).slice(0,count):
		lines.append("%s  %s" % [clock(event[0]),event[1]])
	return "\n".join(lines) if not lines.is_empty() else "The journal is empty."
