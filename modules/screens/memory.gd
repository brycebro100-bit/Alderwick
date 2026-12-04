extends "res://modules/screens/screen.gd"
## A resident's saved memories (the Orchestrator's when resident is -1).

var resident = -1
var index = 0
var records = []

func list_entries(): return records.map(func(row): return str(row.body).replace("\n"," "))
func list_index(): return index
func list_select(value): index = clampi(value,0,maxi(0,records.size()-1))

func keys(): return [KEY_UP,KEY_DOWN,KEY_R]

func open_for(resident_id):
	resident = resident_id
	index = 0
	records = starnet.request_memory(resident_id)
	return open()

func copy():
	var body = "No saved memories."
	var subtitle = "Shared resident memory"
	if not records.is_empty():
		index = clampi(index,0,records.size()-1)
		body = str(records[index].body)
		subtitle += "  ·  %d of %d" % [index+1,records.size()]
	return {"title":starnet.name_of(resident)+" · Memory","subtitle":subtitle,"heading":"Saved memory" if not records.is_empty() else "","meta":starnet.name_of(resident) if not records.is_empty() else "","body":body,
		"hint":"↑ / ↓   Browse     R   Refresh     M / Esc   Close"}

func key(code):
	if code==KEY_R: records = starnet.request_memory(resident)
	else: index = step(index,code,records.size())
