extends "res://modules/screens/screen.gd"
## The saved external connectors: import, enable or disable, remove, and the catalog of ready-made ones.

var index = 0
var picker: FileDialog
var plugin_path = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_I,KEY_C,KEY_P,KEY_X]

func open(text=""):
	index = 0
	return super(text)

func list_entries(): return starnet.connectors.summaries().map(func(row): return str(row.name))
func list_index(): return index
func list_select(value):
	index = clampi(value,0,maxi(0,starnet.connectors.summaries().size()-1))
	removing = null
	note = ""

## What a connector does, in one line.
func kind(row):
	if row.kind=="mcp": return "MCP local program tools" if row.get("local",false) else "MCP server tools"
	if row.kind=="read": return "Read-only data"
	if row.kind=="images": return "Image service"
	if row.kind=="shell": return "Runs PowerShell commands you approve"
	if row.kind=="api": return "Keyed web requests under %s" % row.base
	if row.kind=="browser": return "Isolated browser for pages and apps you approve"
	if row.kind=="desktop": return "Sees your screen and uses your mouse and keyboard when you approve"
	if row.kind=="speech": return "Speaks text into sound files you approve"
	if row.kind=="gmail": return "Gmail: reads and sends mail you approve"
	var abilities = ("send" if row.send else "")+(" and " if row.send and row.receive else "")+("read" if row.receive else "")
	var automatic = " · replies by itself, up to %d an hour" % row.autoSend if row.has("autoSend") else ""
	return "%s channel (%s)%s%s" % [starnet.Channels.platform(row.kind),abilities," · watched" if row.get("watch",false) else "",automatic]

func copy():
	var rows = starnet.connectors.summaries()
	var heading = ""
	var meta = ""
	var body = "No connectors configured."
	if not starnet.connectors.readable:
		body = "The connector settings could not be read."
	elif not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		var row = rows[index]
		heading = str(row.name)
		meta = "%s · %s · %s" % ["Enabled" if row.enabled else "Disabled",row.id,row.host]
		body = "%s\n\nAllowed residents: %s" % [kind(row),", ".join(PackedStringArray(row.residents))]
	var display_body = with_note(body)
	var legacy_body = with_note((heading+" · "+meta+"\n" if heading!="" else "")+body)
	return {"title":"External connectors","subtitle":"Data and messaging","heading":heading,"meta":meta,"body":legacy_body,"display_body":display_body,
		"hint":"I   Import     C   Catalog     ↑ / ↓   Browse     P   Enable / disable     X   Remove     Esc   Close"}

func key(code):
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			index = step(index,code,starnet.connectors.items.size())
		KEY_I: import_file()
		KEY_C: town.screens.catalog.open()
		KEY_P,KEY_X:
			var rows = starnet.connectors.summaries()
			if rows.is_empty(): return
			var row = rows[clampi(index,0,rows.size()-1)]
			if code==KEY_P:
				note = starnet.connectors.set_enabled(row.id,not row.enabled)
				if note=="": note = "Connector disabled." if row.enabled else "Connector enabled."
			elif removing!=row.id:
				removing = row.id
				note = "Press X again to remove "+row.name+" and its saved messages."
			else:
				removing = null
				note = starnet.remove_connector(row.id)
				if note=="": note = "Connector removed."

func import_file():
	if picker==null:
		picker = FileDialog.new()
		picker.title = "Import an Alderwick connector"
		picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		picker.access = FileDialog.ACCESS_FILESYSTEM
		picker.add_filter("*.json","Connector")
		town.add_child(picker)
		picker.file_selected.connect(func(path):
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null or file.get_length()>65536:
				note = "Choose a readable connector JSON file under 64 KB."
				return
			if path.get_file()=="alderwick-plugin.json":
				ask_plugin(path)
				return
			var definition = JSON.parse_string(file.get_as_text().trim_prefix("﻿"))
			note = starnet.save_connector(definition)
			if note=="": note = "Connector saved."
		)
	picker.popup_centered_ratio(0.7)

func ask_plugin(path):
	plugin_path = path
	ask("This plugin is a program that will run on your PC. Which residents may ask to use it?","")

func entry(text,_tag):
	var chosen = Array(text.split(",",false)).map(func(name): return name.strip_edges()).filter(func(name): return name!="")
	var made = starnet.ResidentConnectors.plugin_definition(plugin_path,chosen,ProjectSettings.globalize_path(starnet.core_dir()).path_join("node.exe"))
	var problem = made.get("error","")
	if problem=="" and starnet.connectors.items.has(str(made.definition.id)): problem = "A connector with that ID exists. Remove it first."
	if problem=="": problem = starnet.connectors.register(made.definition,starnet)
	open("Plugin added." if problem=="" else "Nothing was added. "+problem)
