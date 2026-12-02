extends RefCounted
## Dashboard readouts filled from a read connector whose file asks for it ("sample"), while the game is open.
## The player's connector file is the permission: each sample is one GET of its address, with no model call.

const Connectors = preload("res://resident_connectors.gd")

var due = {}        # connector id -> ticks when it may be read again
var current = {}    # {id,lookup,entry}

## The value at a dotted path such as "data.items.0.count", or null.
static func pick(data,path):
	if path=="": return data
	for part in path.split("."):
		if data is Dictionary and data.has(part): data = data[part]
		elif data is Array and part.is_valid_int() and int(part)>=0 and int(part)<data.size(): data = data[int(part)]
		else: return null
	return data

## What a finished read shows on the dashboard.
static func readout(id,entry,text):
	var body = text.substr(text.find("\n\n")+2) if text.begins_with("External data from ") else null
	var value = null
	if body!=null:
		var json = JSON.new()
		if entry.sample.field=="": value = body.strip_edges().get_slice("\n",0)
		# shortcut: a JSON answer over 16,000 characters arrives cut off and shows as unavailable.
		elif json.parse(body)==OK: value = pick(json.data,entry.sample.field)
	if value is float and value==floorf(value) and absf(value)<1e15: value = int(value)
	var row = {"id":("feed-"+id).left(24),"label":entry.sample.label}
	if value is String and value!="" or value is int or value is float: row.value = value
	else: row.merge({"value":"unavailable","tone":"warn"})
	return row

func step(controller,now=Time.get_ticks_msec()):
	if not current.is_empty():
		current.lookup.step()
		if not current.lookup.done: return
		var entry = controller.connectors.items.get(current.id,{})
		# Turned off, removed or changed while it was being read: show nothing.
		if entry==current.entry and entry.enabled:
			controller.widgets.apply(readout(current.id,entry,current.lookup.result),"Feed",[entry.bearer])
		current = {}
		return
	for id in controller.connectors.items:
		var entry = controller.connectors.items[id]
		if not entry.enabled or not entry.has("sample") or now<due.get(id,0): continue
		due[id] = now+int(entry.sample.every)*60000
		current = {"id":id,"entry":entry.duplicate(true),"lookup":Connectors.Lookup.new(entry)}
		return
