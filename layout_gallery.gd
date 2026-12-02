extends RefCounted
## Factory layouts shared as small JSON files in one folder. core/layout-gallery.js checks every file (cells, types, size)
## before it is listed, published or fetched. Installing waits for the next start, like a backup restore, and the
## layout being replaced is kept beside it as factory-before-gallery.json.

const FOLDER = "layout_gallery"
const PENDING = "factory_pending.json"
const FACTORY = "factory.json"

static func run(core_folder,args,root="user://"):
	var node = core_folder.path_join("node.exe")
	var script = core_folder.path_join("layout-gallery.js")
	if not FileAccess.file_exists(node) or not FileAccess.file_exists(script): return {"ok":false,"text":"Alderwick's layout helper is missing."}
	var output = []
	var code = OS.execute(node,[script]+args,output,true)
	return {"ok":code==0,"text":str(output[0]).strip_edges() if not output.is_empty() else ""}

static func folder(root="user://"):
	return ProjectSettings.globalize_path(root.path_join(FOLDER))

static func list(core_folder,root="user://"):
	if not DirAccess.dir_exists_absolute(folder(root)): return []
	var result = run(core_folder,["list",folder(root)],root)
	if not result.ok or result.text=="Gallery is empty.": return []
	return Array(result.text.split("\n",false)).map(func(name): return name.strip_edges())

## A short description from the checked file: how many of each kind of block it holds.
static func describe(name,root="user://"):
	var rows = JSON.parse_string(FileAccess.get_file_as_string(folder(root).path_join(name+".json")))
	if not rows is Array: return "Could not be read."
	var counts = {}
	for row in rows: counts[row.type] = counts.get(row.type,0)+1
	return "%d blocks: %s" % [rows.size(),", ".join(PackedStringArray(counts.keys().map(func(kind): return "%d %s" % [counts[kind],kind])))]

## Publishes the saved layout under a new name. "" when it worked, else why not.
static func publish(core_folder,name,root="user://"):
	var source = ProjectSettings.globalize_path(root.path_join(FACTORY))
	if not FileAccess.file_exists(source): return "Nothing is saved to publish yet. Open the factory and build something first."
	var result = run(core_folder,["publish",folder(root),name,source],root)
	return "" if result.ok else result.text

## Gets one layout checked and ready for the next start. "" when it worked, else why not.
static func request(core_folder,name,root="user://"):
	var temp = ProjectSettings.globalize_path(root.path_join("gallery_fetch.tmp"))
	DirAccess.remove_absolute(temp)
	var result = run(core_folder,["get",folder(root),name,temp],root)
	if not result.ok: return result.text
	var from = FileAccess.open(temp,FileAccess.READ)
	var to = FileAccess.open(root.path_join(PENDING),FileAccess.WRITE)
	if from==null or to==null: return "The layout could not be saved for the next start."
	to.store_string(from.get_as_text())
	DirAccess.remove_absolute(temp)
	return ""

## Called before the factory loads. Returns a note for the log, or "".
static func apply_pending(root="user://"):
	var pending = root.path_join(PENDING)
	if not FileAccess.file_exists(pending): return ""
	var text = FileAccess.get_file_as_string(pending)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(pending))
	if not JSON.parse_string(text) is Array: return "The chosen layout could not be read, so the factory was left as it was."
	var current = root.path_join(FACTORY)
	if FileAccess.file_exists(current): DirAccess.copy_absolute(current,root.path_join("factory-before-gallery.json"))
	var out = FileAccess.open(current,FileAccess.WRITE)
	if out==null: return "The chosen layout could not be installed."
	out.store_string(text)
	return "Installed the layout you chose. The earlier one is saved as factory-before-gallery.json."
