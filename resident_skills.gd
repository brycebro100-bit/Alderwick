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

static func save_rows(root,rows):
	if not rows is Array or rows.size()>50 or not rows.all(valid): return "Saved skills are invalid."
	var path = root.path_join("skills.json")
	if DirAccess.make_dir_recursive_absolute(root)!=OK: return "Could not create the skill folder."
	var file = FileAccess.open(path+".tmp",FileAccess.WRITE)
	if file==null: return "Could not save personal skills."
	file.store_string(JSON.stringify(rows))
	file.flush()
	var error = file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(path+".tmp",path)!=OK:
		DirAccess.remove_absolute(path+".tmp")
		return "Could not save personal skills."
	return ""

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
	var problem = save_rows(root,rows)
	if problem!="": return "Could not save the skill. "+problem
	return "Saved personal skill "+row.slug+"."

## Deletes only a validated personal skill and never modifies packaged skills.
static func delete(root,slug,packaged):
	if packaged.any(func(sk): return str(sk.get("slug",""))==slug): return "Packaged skills cannot be removed."
	var rows = load_rows(root)
	if rows==null: return "Could not read the resident's saved skills; no changes were made."
	var index = rows.find_custom(func(sk): return str(sk.get("slug",""))==slug)
	if index<0: return "That personal skill is no longer available."
	rows.remove_at(index)
	var problem = save_rows(root,rows)
	return problem if problem!="" else "Personal skill removed."

## Adds a shared copy but refuses to replace any skill already in the recipient's library.
static func copy_new(root,row,packaged):
	if not valid(row): return "This personal skill is invalid."
	if packaged.any(func(sk): return str(sk.get("slug",""))==str(row.slug)): return "That slug belongs to a packaged skill."
	var rows = load_rows(root)
	if rows==null: return "Could not read the recipient's saved skills; no changes were made."
	if rows.any(func(sk): return str(sk.get("slug",""))==str(row.slug)): return "The recipient already has a skill with this slug."
	if rows.size()>=50: return "The recipient's personal skill library is full."
	var personal = {"category":"personal"}
	for key in LIMITS: personal[key] = str(row[key]).strip_edges()
	rows.append(personal)
	var problem = save_rows(root,rows)
	return problem if problem!="" else "Personal skill shared."
