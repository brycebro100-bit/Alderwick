extends RefCounted
## A backup of the town in one zip file: saved town, resident growth, factory, settings, dashboard, memories and personal skills.
## Keys, connectors, channel messages, task history and work files are left out.
## A restore is only requested while the game runs; it is applied at the next start, before anything is loaded.

const FILES = ["alderwick_save.json","alderwick.cfg","factory.json","settings.cfg","core-native/widgets.json","resident_classes.json","resident_names.json","resident_growth.json","town_record.json","core-native/outputs.json"]
const FOLDER = "backups"
const PENDING = "restore_pending.txt"
const MAX_FILE = 2000000
const MAX_ARCHIVE_BYTES = 67108864
const MAX_ARCHIVE_ENTRIES = 512
const MAX_ARCHIVE_CONTENT_BYTES = 33554432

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
		var file = FileAccess.open(root.path_join(entry),FileAccess.READ)
		if file==null or file.get_length()>MAX_FILE:
			good = false
			break
		var length = file.get_length()
		var bytes = file.get_buffer(length)
		if bytes.size()!=length or zip.start_file(entry)!=OK or zip.write_file(bytes)!=OK or zip.close_file()!=OK:
			good = false
			break
	good = zip.close()==OK and good
	if not good or DirAccess.rename_absolute(path+".tmp",path)!=OK:
		DirAccess.remove_absolute(path+".tmp")
		return ""
	return name

## Imports an Alderwick ZIP after checking every entry against the restore allow-list and size limits.
## The archive is copied under a generated local name and installed atomically.
static func import_archive(source,root="user://"):
	if str(source).get_extension().to_lower()!="zip":
		return {"ok":false,"error":"Choose an Alderwick backup ZIP file."}
	var archive = FileAccess.open(source,FileAccess.READ)
	if archive==null or archive.get_length()<=0 or archive.get_length()>MAX_ARCHIVE_BYTES:
		return {"ok":false,"error":"The backup ZIP could not be read or is larger than 64 MB."}
	var source_bytes = archive.get_buffer(archive.get_length())
	var read_ok = archive.get_error()==OK
	archive.close()
	if not read_ok or source_bytes.size()==0 or source_bytes.size()>MAX_ARCHIVE_BYTES:
		return {"ok":false,"error":"The backup ZIP could not be read or is larger than 64 MB."}
	var folder = root.path_join(FOLDER)
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(folder))!=OK:
		return {"ok":false,"error":"Could not create the local backups folder."}
	var stamp = Time.get_datetime_string_from_system().replace(":","").replace("-","")
	var name = "%s-imported.zip" % stamp
	var count = 2
	while FileAccess.file_exists(folder.path_join(name)):
		name = "%s-imported-%d.zip" % [stamp,count]
		count += 1
	var target = folder.path_join(name)
	var temporary = target+".tmp"
	var output = FileAccess.open(temporary,FileAccess.WRITE)
	if output==null: return {"ok":false,"error":"Could not save the imported backup."}
	output.store_buffer(source_bytes)
	output.flush()
	var write_error = output.get_error()
	output.close()
	if write_error!=OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"ok":false,"error":"Could not save the imported backup."}
	var problem = validate_archive(temporary)
	if problem!="":
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"ok":false,"error":problem}
	if DirAccess.rename_absolute(ProjectSettings.globalize_path(temporary),ProjectSettings.globalize_path(target))!=OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temporary))
		return {"ok":false,"error":"Could not install the imported backup."}
	return {"ok":true,"name":name}

static func validate_archive(path):
	var sizes = archive_entry_sizes(path)
	if sizes.is_empty(): return "That ZIP is malformed or exceeds backup limits."
	var reader = ZIPReader.new()
	if reader.open(path)!=OK: return "That file is not a readable ZIP backup."
	var names = reader.get_files()
	if names.is_empty() or names.size()>MAX_ARCHIVE_ENTRIES:
		reader.close()
		return "The backup has no files or contains too many entries."
	var found_files = 0
	for entry in names:
		if entry.ends_with("/"):
			var directory_name = entry.trim_suffix("/")
			var plausible_directory = directory_name in ["core-native","core-native/memory"] or RegEx.create_from_string("^core-native/[a-z0-9 _'-]{1,60}$").search(directory_name)!=null
			if not plausible_directory:
				reader.close()
				return "The backup contains an unexpected directory."
			continue
		if not allowed(entry) or not sizes.has(entry):
			reader.close()
			return "The backup contains an unexpected path."
		var bytes = reader.read_file(entry)
		if bytes.size()!=int(sizes[entry]):
			reader.close()
			return "A backup file could not be read completely."
		found_files += 1
	reader.close()
	return "The backup contains no restorable files." if found_files==0 else ""

## Reads trusted uncompressed sizes from the ZIP central directory before ZIPReader allocates entry data.
static func archive_entry_sizes(path):
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null: return {}
	var length = file.get_length()
	if length<22 or length>MAX_ARCHIVE_BYTES: return {}
	var tail_length = mini(length,65557)
	file.seek(length-tail_length)
	var tail = file.get_buffer(tail_length)
	var eocd = -1
	for offset in range(tail_length-22,-1,-1):
		if tail.decode_u32(offset)==0x06054b50 and offset+22+tail.decode_u16(offset+20)==tail_length:
			eocd = offset
			break
	if eocd<0 or tail.decode_u16(eocd+4)!=0 or tail.decode_u16(eocd+6)!=0: return {}
	var count = tail.decode_u16(eocd+10)
	if count==0 or count>MAX_ARCHIVE_ENTRIES or tail.decode_u16(eocd+8)!=count: return {}
	var directory_size = tail.decode_u32(eocd+12)
	var directory_offset = tail.decode_u32(eocd+16)
	var directory_end = length-tail_length+eocd
	if directory_offset+directory_size!=directory_end or directory_size>1048576: return {}
	file.seek(directory_offset)
	var directory = file.get_buffer(directory_size)
	if directory.size()!=directory_size: return {}
	var sizes = {}
	var total = 0
	var offset = 0
	for _i in count:
		if offset+46>directory.size() or directory.decode_u32(offset)!=0x02014b50: return {}
		var flags = directory.decode_u16(offset+8)
		var method = directory.decode_u16(offset+10)
		var compressed = directory.decode_u32(offset+20)
		var size = directory.decode_u32(offset+24)
		var name_length = directory.decode_u16(offset+28)
		var extra_length = directory.decode_u16(offset+30)
		var comment_length = directory.decode_u16(offset+32)
		var disk = directory.decode_u16(offset+34)
		var local_offset = directory.decode_u32(offset+42)
		var next = offset+46+name_length+extra_length+comment_length
		if next>directory.size() or name_length==0 or flags&1 or method not in [0,8] or disk!=0 or compressed==0xffffffff or size==0xffffffff: return {}
		var name = directory.slice(offset+46,offset+46+name_length).get_string_from_utf8()
		if name=="" or name.to_utf8_buffer().size()!=name_length or sizes.has(name): return {}
		if name.ends_with("/"):
			var directory_name = name.trim_suffix("/")
			var plausible = directory_name in ["core-native","core-native/memory"] or RegEx.create_from_string("^core-native/[a-z0-9 _'-]{1,60}$").search(directory_name)!=null
			if not plausible or size!=0: return {}
		else:
			if not allowed(name) or size>MAX_FILE: return {}
			total += size
			if total>MAX_ARCHIVE_CONTENT_BYTES: return {}
		if local_offset+30>directory_offset: return {}
		file.seek(local_offset)
		var local = file.get_buffer(30)
		if local.size()!=30 or local.decode_u32(0)!=0x04034b50 or local.decode_u16(6)!=flags or local.decode_u16(8)!=method: return {}
		var local_name_length = local.decode_u16(26)
		var local_extra_length = local.decode_u16(28)
		if local_name_length!=name_length or local_offset+30+local_name_length+local_extra_length+compressed>directory_offset: return {}
		if file.get_buffer(local_name_length)!=directory.slice(offset+46,offset+46+name_length): return {}
		if not (flags&8) and (local.decode_u32(18)!=compressed or local.decode_u32(22)!=size): return {}
		if compressed==0 and size>0: return {}
		sizes[name] = size
		offset = next
	if offset!=directory.size(): return {}
	return sizes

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
	var backup_path = root.path_join(FOLDER).path_join(name)
	var validation = validate_archive(backup_path)
	if validation!="": return "That backup is invalid. Nothing was changed. "+validation
	var zip = ZIPReader.new()
	if zip.open(backup_path)!=OK: return "That backup could not be opened. Nothing was changed."
	var contents = {}
	var total = 0
	for entry in zip.get_files():
		if entry.ends_with("/"): continue   # folder entries are added by the packer
		var bytes = zip.read_file(entry) if allowed(entry) else PackedByteArray()
		if not allowed(entry) or bytes.size()>MAX_FILE:
			zip.close()
			return "That backup holds an unexpected file. Nothing was changed."
		total += bytes.size()
		if total>MAX_ARCHIVE_CONTENT_BYTES:
			zip.close()
			return "That backup is too large. Nothing was changed."
		contents[entry] = bytes
	zip.close()
	if contents.is_empty(): return "That backup is empty. Nothing was changed."
	var safety_copy = ""
	if not present(root).is_empty():
		safety_copy = make(root,"before-restore")
		if safety_copy=="": return "The current town could not be copied aside. Nothing was changed."
	var suffix = ".restore-"+Crypto.new().generate_random_bytes(16).hex_encode()
	var staged = []
	for entry in contents:
		var path = root.path_join(entry)
		staged.append(path)
		if not stage_file(path+suffix,contents[entry]):
			remove_staged(staged,suffix)
			return "The backup could not be written. Nothing was changed."

	var installed = []
	for path in staged:
		if DirAccess.dir_exists_absolute(path): break
		# Keep the live file in place until its staged replacement is ready.
		if FileAccess.file_exists(path) and DirAccess.copy_absolute(path,path+suffix+".old")!=OK: break
		if DirAccess.rename_absolute(path+suffix,path)!=OK: break
		installed.append(path)

	if installed.size()!=staged.size():
		var recovered = true
		for path in installed:
			var previous = path+suffix+".old"
			var error = DirAccess.rename_absolute(previous,path) if FileAccess.file_exists(previous) else DirAccess.remove_absolute(path)
			if error!=OK: recovered = false
		remove_staged(staged,suffix)
		# Preserve recovery copies if the filesystem refused a rollback.
		if recovered:
			remove_staged(staged,suffix+".old")
			return "Restore cancelled. The earlier town files were preserved."
		return "Restore interrupted. Some files could not be rolled back."+(" Recovery backup: "+safety_copy if safety_copy!="" else "")

	remove_staged(staged,suffix+".old")
	var message = "Restored %d files from %s." % [installed.size(),name]
	return message+(" Recovery backup: "+safety_copy if safety_copy!="" else "")

static func stage_file(path,bytes):
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir())!=OK: return false
	var file = FileAccess.open(path,FileAccess.WRITE)
	if file==null or not file.store_buffer(bytes): return false
	file.flush()
	return file.get_error()==OK

static func remove_staged(paths,suffix):
	for path in paths:
		if FileAccess.file_exists(path+suffix): DirAccess.remove_absolute(path+suffix)
