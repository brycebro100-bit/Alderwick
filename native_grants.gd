extends RefCounted
## Standing approvals ("Always allow"): a resident + tool pair the player approved once for good.
## Stored in user://core-native/grants.json; an unreadable or invalid file is never overwritten.

const PATH = "user://core-native/grants.json"
const MAX_GRANTS = 100
const MAX_BYTES = 200000
## Tools whose name contains one of these can only ever be approved one call at a time.
const NEVER = ["shell","desktop","delete","web_","send","spend","ask_player","brief.ask","_screen","type_text","press_key","run_command","call_connector","browser_"]

var path = PATH
var entries = []     # {agent_id, resident, tool}
var readable = true
var error = ""

static func refused(tool):
	var low = str(tool).to_lower()
	return NEVER.any(func(word): return low.contains(word))

func load_saved():
	entries = []
	if not FileAccess.file_exists(path): return
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()>MAX_BYTES: return fail("could not be read")
	var data = JSON.parse_string(file.get_as_text())
	if not data is Dictionary or data.get("version")!=1 or not data.get("grants") is Array or data.grants.size()>MAX_GRANTS: return fail("are invalid")
	var seen = {}
	for g in data.grants:
		if not g is Dictionary or not g.get("agent_id") is String or not g.get("resident") is String or not g.get("tool") is String: return fail("are invalid")
		if g.agent_id=="" or g.tool=="" or refused(g.tool) or seen.has(g.agent_id+"|"+g.tool): return fail("are invalid")
		seen[g.agent_id+"|"+g.tool] = true
		entries.append({"agent_id":g.agent_id,"resident":g.resident,"tool":g.tool})

func fail(what):
	entries = []
	readable = false
	error = "Saved approvals %s; the file was left untouched and Always allow is off." % what

func has(agent_id,tool):
	return readable and entries.any(func(g): return g.agent_id==agent_id and g.tool==tool)

## "" when stored, otherwise the reason it was not.
func add(agent_id,resident,tool):
	if refused(tool): return "Always is not available for this action."
	if not readable: return error
	if has(agent_id,tool): return ""
	if entries.size()>=MAX_GRANTS: return "Too many standing approvals. Revoke one first."
	entries.append({"agent_id":agent_id,"resident":resident,"tool":tool})
	if not save():
		entries.pop_back()
		return "Could not save the approval."
	return ""

func revoke(index):
	if index<0 or index>=entries.size(): return false
	var removed = entries.pop_at(index)
	if save(): return true
	entries.insert(index,removed)
	return false

func clear():
	var previous = entries
	entries = []
	if save(): return true
	entries = previous
	return false

func save():
	if not readable: return false
	var json = JSON.stringify({"version":1,"grants":entries})
	var absolute = ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	var file = FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(json)
	file.flush()
	var written = file.get_error()==OK
	file.close()
	return written and DirAccess.rename_absolute(absolute+".tmp",absolute)==OK
