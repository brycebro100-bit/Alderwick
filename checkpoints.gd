extends RefCounted
## Bounded, per-workspace restore points. Links and oversized files are never followed or overwritten.
const KEEP = 10
const MAX_FILE = 2000000
const MAX_TOTAL = 10000000
const MAX_ENTRIES = 5000
var root

func _init(folder):
 root = folder

func valid_id(id):
 return RegEx.create_from_string('^[a-zA-Z0-9_-]{1,100}$').search(str(id)) != null

func archive(id): return root.path_join(str(id)+'.zip')

func scan(base, relative='', state=null):
 if state == null: state = {'files': [], 'skipped': [], 'bytes': 0, 'entries': 0, 'error': false}
 var path = base.path_join(relative) if relative != '' else base
 var dir = DirAccess.open(path)
 if dir == null:
  if relative != '' or DirAccess.dir_exists_absolute(base): state.error = true
  return state
 dir.list_dir_begin()
 var name = dir.get_next()
 while name != '':
  if name in ['.', '..']:
   name = dir.get_next()
   continue
  state.entries += 1
  if state.entries > MAX_ENTRIES:
   state.error = true
   break
  var rel = relative.path_join(name) if relative != '' else name
  if dir.is_link(name): state.skipped.append(rel)
  elif dir.current_is_dir(): scan(base, rel, state)
  else:
   var file = FileAccess.open(base.path_join(rel), FileAccess.READ)
   if file == null: state.error = true
   elif file.get_length() > MAX_FILE or state.bytes + file.get_length() > MAX_TOTAL:
    state.skipped.append(rel)
   else:
    state.files.append(rel)
    state.bytes += file.get_length()
  if state.error: break
  name = dir.get_next()
 dir.list_dir_end()
 return state

func capture(workspace, id):
 if not valid_id(id) or FileAccess.file_exists(archive(id)): return {'ok': false}
 if DirAccess.make_dir_recursive_absolute(root) != OK: return {'ok': false}
 var state = scan(workspace)
 if state.error: return {'ok': false}
 var tmp = archive(id)+'.tmp'
 var zip = ZIPPacker.new()
 if zip.open(tmp) != OK: return {'ok': false}
 var good = true
 var written = 0
 for rel in state.files:
  var file = FileAccess.open(workspace.path_join(rel), FileAccess.READ)
  if file == null or file.get_length() > MAX_FILE:
   good = false
   break
  var length = file.get_length()
  written += length
  if written > MAX_TOTAL:
   good = false
   break
  var bytes = file.get_buffer(length)
  if bytes.size() != length:
   good = false
   break
  if zip.start_file('files/'+rel) != OK or zip.write_file(bytes) != OK or zip.close_file() != OK:
   good = false
   break
 var metadata = JSON.stringify({'files': state.files, 'skipped': state.skipped}).to_utf8_buffer()
 if good: good = zip.start_file('manifest.json') == OK and zip.write_file(metadata) == OK and zip.close_file() == OK
 good = zip.close() == OK and good
 if not good or DirAccess.rename_absolute(tmp, archive(id)) != OK:
  DirAccess.remove_absolute(tmp)
  return {'ok': false}
 prune(id)
 return {'ok': true, 'skipped': state.skipped}

func prune(new_id):
 var found = Array(DirAccess.get_files_at(root)).filter(func(n): return n.ends_with('.zip'))
 var index_path = root.path_join('index.json')
 var saved = JSON.parse_string(FileAccess.get_file_as_string(index_path)) if FileAccess.file_exists(index_path) else []
 var ordered = []
 if saved is Array:
  for name in saved:
   if name is String and name in found and name not in ordered: ordered.append(name)
 for name in found:
  if name not in ordered and name != str(new_id)+'.zip': ordered.append(name)
 ordered.erase(str(new_id)+'.zip')
 ordered.append(str(new_id)+'.zip')
 while ordered.size() > KEEP:
  var oldest = ordered.pop_front()
  if DirAccess.remove_absolute(root.path_join(oldest)) != OK:
   ordered.push_front(oldest)
   break
 var tmp = index_path+'.tmp'
 var file = FileAccess.open(tmp, FileAccess.WRITE)
 if file:
  file.store_string(JSON.stringify(ordered))
  file.close()
  if DirAccess.rename_absolute(tmp,index_path) != OK: DirAccess.remove_absolute(tmp)

func safe_relative(rel):
 if not rel is String or rel == '' or rel.begins_with('/') or rel.contains('\\') or rel.contains(':'): return false
 for part in rel.split('/'):
  if part in ['', '.', '..']: return false
 return true

func protected_path(rel, skipped):
 for item in skipped:
  if rel == item or rel.begins_with(item+'/') or item.begins_with(rel+'/'): return true
 return false

func restore(workspace, id):
 if not valid_id(id): return {'ok': false, 'message': 'No restore point is available for this run.'}
 var zip = ZIPReader.new()
 if zip.open(archive(id)) != OK: return {'ok': false, 'message': 'This restore point is no longer available.'}
 var manifest = JSON.parse_string(zip.read_file('manifest.json').get_string_from_utf8())
 if not manifest is Dictionary or not manifest.get('files') is Array or not manifest.get('skipped') is Array:
  zip.close()
  return {'ok': false, 'message': 'The restore point could not be read.'}
 var content = {}
 var entries = zip.get_files()
 var total = 0
 for rel in manifest.files:
  if not safe_relative(rel) or not entries.has('files/'+rel) or content.has(rel):
   zip.close()
   return {'ok': false, 'message': 'The restore point contains an unsafe path.'}
  var bytes = zip.read_file('files/'+rel)
  total += bytes.size()
  if bytes.size() > MAX_FILE or total > MAX_TOTAL:
   zip.close()
   return {'ok': false, 'message': 'The restore point is too large.'}
  content[rel] = bytes
 zip.close()
 for rel in manifest.skipped:
  if not safe_relative(rel): return {'ok': false, 'message': 'The restore point contains an unsafe path.'}
 var current = scan(workspace)
 if current.error: return {'ok': false, 'message': 'The current files could not be read.'}
 var undo = 'undo-%d-%s' % [int(Time.get_unix_time_from_system()), Crypto.new().generate_random_bytes(8).hex_encode()]
 var saved = capture(workspace, undo)
 if not saved.get('ok', false): return {'ok': false, 'message': 'Could not save the current files first. Nothing was changed.'}
 var skipped = manifest.skipped + current.skipped
 var changed = []
 var failed = []
 for rel in content:
  if protected_path(rel, skipped):
   if rel not in skipped: skipped.append(rel)
   continue
  var path = workspace.path_join(rel)
  if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
   failed.append(rel)
   continue
  var tmp = path+'.rewind-'+Crypto.new().generate_random_bytes(8).hex_encode()
  var f = FileAccess.open(tmp, FileAccess.WRITE)
  if f == null or not f.store_buffer(content[rel]):
   failed.append(rel)
   continue
  f.close()
  if DirAccess.rename_absolute(tmp, path) != OK:
   DirAccess.remove_absolute(tmp)
   failed.append(rel)
  else: changed.append(rel)
 for rel in current.files:
  if content.has(rel) or protected_path(rel, skipped) or protected_path(rel, failed): continue
  if DirAccess.remove_absolute(workspace.path_join(rel)) == OK: changed.append(rel+' (removed)')
  else: failed.append(rel)
 return {'ok': true, 'undo': undo, 'changed': changed, 'skipped': skipped, 'failed': failed}
