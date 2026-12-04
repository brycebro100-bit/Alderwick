extends RefCounted
## The conversation with the Orchestrator: what the player said and what it answered, kept between sessions.
## Each new message goes to the Orchestrator together with the last few turns, so it can follow the thread.

const FILE = "core-native/orchestrator_chat.json"
const MAX = 40        # messages kept
const TURNS = 8       # earlier messages sent along with a new one
const LIMIT = 700     # characters of one earlier message that are sent

var home = "user://"

var resident = -1
var speaker = "the Orchestrator"

func _init(home_folder="user://", resident_id=-1, display_name="the Orchestrator"):
	home = home_folder
	resident = resident_id
	speaker = display_name

func path():
	return home.path_join(FILE if resident<0 else "core-native/resident_chat_%d.json" % resident)

## [{who: "you" or "orchestrator", text, at}], oldest first. A reply may also carry ctx: {used, measured}, the
## size of the request that produced it (see context_gauge.gd).
func rows():
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path())) if FileAccess.file_exists(path()) else null
	return saved.filter(func(row): return row is Dictionary and row.get("who") in ["you","orchestrator","resident"]) if saved is Array else []

func save(list):
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path().get_base_dir()))
	var file = FileAccess.open(path(),FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(list.slice(maxi(0,list.size()-MAX))))

func add(who,text,ctx={}):
	text = str(text).strip_edges()
	if text=="": return
	var list = rows()
	list.append({"who":who,"text":text.left(4000),"at":Time.get_datetime_string_from_system()})
	if not ctx.is_empty(): list[-1].ctx = ctx
	save(list)

func clear():
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path()))
	drop_prefix()

## A handoff note waiting to open the next prompt (Town chat, Hand off). Kept beside the thread until one message uses it.
func prefix_path(): return path().get_basename()+".handoff.txt"

func prefix():
	return FileAccess.get_file_as_string(prefix_path()) if FileAccess.file_exists(prefix_path()) else ""

func set_prefix(text):
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path().get_base_dir()))
	var file = FileAccess.open(prefix_path(),FileAccess.WRITE)
	if file: file.store_string(text)

func drop_prefix():
	DirAccess.remove_absolute(ProjectSettings.globalize_path(prefix_path()))

## The words sent to the Orchestrator for a new message.
func prompt_for(message):
	var earlier = rows().slice(-TURNS)
	var note = prefix()
	if earlier.is_empty(): return note+"\n\n"+message if note!="" else message
	var lines = earlier.map(func(row): return "%s: %s" % ["The player" if row.who=="you" else "You (%s)" % speaker,str(row.text).left(LIMIT).replace("\n"," ")])
	return "%sEarlier in this conversation, for context only:\n%s\n\nThe player now says:\n%s" % [note+"\n\n" if note!="" else "","\n".join(PackedStringArray(lines)),message]
