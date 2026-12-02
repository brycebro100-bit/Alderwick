extends RefCounted
## Personal procedures, stored outside the resident's ordinary files folder.
const LIMITS = {"slug":48,"name":80,"description":240,"body":12000}

static func valid(row):
	if not row is Dictionary: return false
	for key in LIMITS:
		var value = row.get(key)
		if not value is String or value.strip_edges()=="" or value.length()>LIMITS[key]: return false
	return RegEx.create_from_string("^[a-z][a-z0-9-]*\\z").search(row.slug)!=null

static func load_rows(root):
	var path = root.path_join("skills.json")
	if not FileAccess.file_exists(path): return []
	var rows = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not rows is Array or not rows.all(valid): return null
	return rows

static func save(root,args,packaged):
	if not valid(args): return "Give a lowercase skill slug, name, description and instructions within the stated limits."
	if packaged.any(func(sk): return sk.slug==args.slug): return "That slug belongs to a packaged skill."
	var rows = load_rows(root)
	if rows==null: return "Could not read your saved skills."
	var row = {"category":"personal"}
	for key in LIMITS: row[key] = args[key].strip_edges()
	var index = rows.find_custom(func(sk): return sk.slug==row.slug)
	if index>=0: rows[index] = row
	elif rows.size()<50: rows.append(row)
	else: return "Your library already contains 50 skills."
	var path = root.path_join("skills.json")
	var file = FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null: return "Could not save the skill."
	file.store_string(JSON.stringify(rows))
	file.flush()
	var error = file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(path+".tmp",path)!=OK: return "Could not save the skill."
	return "Saved personal skill "+row.slug+"."
