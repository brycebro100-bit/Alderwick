extends RefCounted
## A backup of the town in one zip file: saved town, factory, settings, dashboard, memories and personal skills.
## Keys, connectors, channel messages, task history and work files are left out.
## A restore is only requested while the game runs; it is applied at the next start, before anything is loaded.

const FILES = ["alderwick_save.json","alderwick.cfg","factory.json","settings.cfg","core-native/widgets.json","resident_classes.json","resident_names.json"]
const FOLDER = "backups"
const PENDING = "restore_pending.txt"
const MAX_FILE = 2000000

static func allowed(name):
	return name in FILES or RegEx.create_from_string("^core-native/(memory/[a-z0-9 _'-]{1,60}\\.json|[a-z0-9 _'-]{1,60}/skills\\.json)\\z").search(name)!=null

static func present(root):
	var names = FILES.filter(func(name): return FileAccess.file_exists(root.path_join(name)))
	var memories = root.path_join("core-native/memory")
	for file in (DirAccess.get_files_at(memories) if DirAccess.dir_exists_absolute(memories) else PackedStringArray()):
		names.append("core-native/memory/"+file)
	for folder in DirAccess.get_directories_at(root.path_join("core-native")):
		if FileAccess.file_exists(root.path_join("core-native/%s/skills.json" % folder)): names.append("core-native/%s/skills.json" % folder)
	return names.filter(func(name): return allowed(name))

## Newest first.
static func list(root="user://"):
	if not DirAccess.dir_exists_absolute(root.path_join(FOLDER)): return []
	var found = Array(DirAccess.get_files_at(root.path_join(FOLDER))).filter(func(name): return name.ends_with(".zip"))
	found.sort()
	found.reverse()
	return found

## The new file's name, or "" if nothing could be written.
static func make(root="user://",label="town"):
	DirAccess.make_dir_recursive_absolute(root.path_join(FOLDER))
	var stamp = Time.get_datetime_string_from_system().replace(":","").replace("-","")
	var name = "%s-%s.zip" % [stamp,label]
	var count = 2
	while FileAccess.file_exists(root.path_join(FOLDER).path_join(name)):
		name = "%s-%s-%d.zip" % [stamp,label,count]
		count += 1
	var path = root.path_join(FOLDER).path_join(name)
	var zip = ZIPPacker.new()
	if zip.open(path+".tmp")!=OK: return ""
	var good = true
	for entry in present(root):
		var bytes = FileAccess.get_file_as_bytes(root.path_join(entry))
		if bytes.size()>MAX_FILE: good = false
		good = good and zip.start_file(entry)==OK and zip.write_file(bytes)==OK and zip.close_file()==OK
	zip.close()
	if not good or DirAccess.rename_absolute(path+".tmp",path)!=OK:
		DirAccess.remove_absolute(path+".tmp")
		return ""
	return name

static func request(name,root="user://"):
	if name not in list(root): return false
	var file = FileAccess.open(root.path_join(PENDING),FileAccess.WRITE)
	if file==null: return false
	file.store_string(name)
	return true

## Applies a requested restore. Returns "" when none was asked for, else what happened.
static func apply_pending(root="user://"):
	var marker = root.path_join(PENDING)
	if not FileAccess.file_exists(marker): return ""
	var name = FileAccess.get_file_as_string(marker).strip_edges()
	# Removed first, so a bad backup cannot be retried at every start.
	if DirAccess.remove_absolute(marker)!=OK or name not in list(root): return "The requested backup was not restored."
	var zip = ZIPReader.new()
	if zip.open(root.path_join(FOLDER).path_join(name))!=OK: return "That backup could not be opened. Nothing was changed."
	var contents = {}
	for entry in zip.get_files():
		if entry.ends_with("/"): continue   # folder entries are added by the packer
		var bytes = zip.read_file(entry) if allowed(entry) else PackedByteArray()
		if not allowed(entry) or bytes.size()>MAX_FILE:
			zip.close()
			return "That backup holds an unexpected file. Nothing was changed."
		contents[entry] = bytes
	zip.close()
	if contents.is_empty(): return "That backup is empty. Nothing was changed."
	if not present(root).is_empty() and make(root,"before-restore")=="": return "The current town could not be copied aside. Nothing was changed."
	var written = []
	for entry in contents:
		var path = root.path_join(entry)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file = FileAccess.open(path+".restore",FileAccess.WRITE)
		if file: file.store_buffer(contents[entry])
		if file==null or file.get_error()!=OK:
			for done in written: DirAccess.remove_absolute(done+".restore")
			return "The backup could not be written. Nothing was changed."
		file.close()
		written.append(path)
	for path in written:
		if DirAccess.rename_absolute(path+".restore",path)!=OK:
			return "The restore stopped part way. The earlier town is in the newest before-restore backup."
	return "Restored %d files from %s. The earlier town was saved as a before-restore backup." % [written.size(),name]
