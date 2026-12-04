extends "res://modules/screens/screen.gd"
## A resident's saved memories (the Orchestrator's when resident is -1).

var resident = -1
var index = 0
var records = []
var query = ""
var storage_error = ""
var editing_storage_index = -1
var forget_armed = -1

func visible_records():
	if query=="": return records
	var needle = query.to_lower()
	return records.filter(func(row): return str(row.get("body","")).to_lower().contains(needle))

func list_entries(): return visible_records().map(func(row): return str(row.body).replace("\n"," "))
func list_index(): return index
func list_select(value):
	index = clampi(value,0,maxi(0,visible_records().size()-1))
	forget_armed = -1

func keys(): return [KEY_UP,KEY_DOWN,KEY_R,KEY_S,KEY_C,KEY_A,KEY_E,KEY_X]

func refresh():
	records = starnet.request_memory(resident)
	storage_error = starnet.memory_storage_error(resident)
	index = clampi(index,0,maxi(0,visible_records().size()-1))

func open_for(resident_id):
	resident = resident_id
	index = 0
	query = ""
	forget_armed = -1
	editing_storage_index = -1
	refresh()
	return open()

func selected_record():
	var rows = visible_records()
	return rows[index] if not rows.is_empty() and index>=0 and index<rows.size() else {}

func copy():
	var rows = visible_records()
	var body = "No saved memories."
	var subtitle = "Shared resident memory · %d facts" % records.size()
	if query!="": subtitle += " · Search: "+query
	if storage_error!="": body = storage_error
	elif rows.is_empty() and query!="": body = "No memories match ‘%s’. Press C to clear the search." % query
	elif not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		body = str(rows[index].body)
		subtitle += "  ·  %d of %d shown" % [index+1,rows.size()]
		if forget_armed>=0 and forget_armed==int(rows[index].get("storage_index",-1)): body += "\n\nPress X again to forget this memory."
	return {"title":starnet.name_of(resident)+" · Memory","subtitle":subtitle,"heading":"Saved memory" if not rows.is_empty() else "","meta":starnet.name_of(resident) if not rows.is_empty() else "","body":with_note(body),
		"hint":"↑ / ↓   Browse     A   Add fact     S   Search     C   Clear     E   Edit     X   Forget%s     R   Refresh     M / Esc   Close" % (" (press twice to confirm)" if forget_armed>=0 else "")}

func key(code):
	var rows = visible_records()
	if code in [KEY_UP,KEY_DOWN]:
		index = step(index,code,rows.size())
		forget_armed = -1
		note = ""
	elif code==KEY_R:
		refresh()
		forget_armed = -1
		note = "Memory refreshed."
	elif code==KEY_S:
		ask("Search saved memories. Leave blank to show all.",query,"search")
	elif code==KEY_C:
		query = ""
		index = 0
		forget_armed = -1
		note = "Search cleared."
	elif code==KEY_A:
		if storage_error!="": note = storage_error
		else: ask("Add a lasting fact for this resident (up to 500 characters). Press Enter to save.","","add")
	elif code==KEY_E:
		var row = selected_record()
		if row.is_empty(): note = "Select a memory to edit."
		elif storage_error!="": note = storage_error
		elif not row.has("storage_index"): note = "This memory is not stored on this PC, so it cannot be edited here."
		else:
			editing_storage_index = int(row.storage_index)
			ask("Edit this memory (up to 500 characters). Leave non-empty, then press Enter to save.",str(row.body),"edit")
	elif code==KEY_X:
		var row = selected_record()
		if row.is_empty(): note = "Select a memory to forget."
		elif storage_error!="": note = storage_error
		elif not row.has("storage_index"): note = "This memory is not stored on this PC, so it cannot be forgotten here."
		else:
			var memory_index = int(row.storage_index)
			if forget_armed!=memory_index:
				forget_armed = memory_index
				note = "Press X again to forget this saved memory."
			else:
				note = starnet.forget_memory(resident,memory_index)
				refresh()
				forget_armed = -1

func entry(text,tag):
	if tag=="search":
		query = text.strip_edges()
		index = 0
		forget_armed = -1
		note = "%d matching memor%s." % [visible_records().size(),"y" if visible_records().size()==1 else "ies"] if query!="" else "Showing all saved memories."
	elif tag=="edit":
		var problem = starnet.update_memory(resident,editing_storage_index,text)
		note = problem
		refresh()
		forget_armed = -1
		editing_storage_index = -1
	elif tag=="add":
		note = starnet.add_memory(resident,text)
		refresh()
		index = 0
