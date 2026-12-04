extends "res://modules/screens/screen.gd"
## The town report: time away, spending, prices and backups. Reads saved records only.

const TownReport = preload("res://town_report.gd")
const TownBackup = preload("res://town_backup.gd")
var index = 0
var backup_index = 0
var backup_picker: FileDialog
const SECTIONS = ["Since your last visit","Usage","Prices","Backups"]

func list_entries(): return SECTIONS
func list_index(): return index
func list_select(value):
	index = clampi(value,0,SECTIONS.size()-1)
	removing = null

func keys(): return [KEY_B,KEY_R,KEY_P,KEY_G,KEY_W,KEY_T,KEY_O,KEY_I,KEY_E,KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT]

func away_text():
	var waiting = [[starnet.drafts.visible(starnet.connectors).filter(func(item): return item.status=="ready").size(),"reply draft(s) waiting for you"],
		[starnet.inbox.rows.size(),"saved channel message(s) in the inbox"]]
	return TownReport.away(starnet.budget.ledger.get("runs",[]),town.away_since,waiting)

func copy():
	var saved = TownBackup.list()
	var away = away_text()
	var since = "Since you last closed Alderwick\n    "+(away.replace("\n","\n    ") if away!="" else "Nothing new.")
	var usage = TownReport.usage(starnet.budget.ledger.get("runs",[]),Time.get_unix_time_from_system()*1000.0)
	var budget = starnet.budget
	var prices = "Prices\n    "+("Live list from %s (%d models)." % [Time.get_datetime_string_from_unix_time(int(budget.live_at)).replace("T"," "),budget.live.size()] if budget.live_at>0 else "Built-in list. Fetch OpenRouter's public price list without sending your data.")
	if budget.live_job!=null: prices += "\n    Fetching…"
	var backups = "Backups\n    "+("None yet." if saved.is_empty() else "%d saved. Newest: %s" % [saved.size(),saved[0]])
	backup_index = clampi(backup_index,0,maxi(0,saved.size()-1))
	if not saved.is_empty():
		backups += "\n\nSelected backup %d of %d\n    %s" % [backup_index+1,saved.size(),saved[backup_index]]
		backups += "\n    Use ← / → to choose a snapshot, then R twice to request its restore."
	backups += "\n    Import a backup ZIP from another device with I; open this folder on both devices to copy it: E."
	backups += "\n    A backup holds the town, factory, settings, dashboard, memories and personal skills and outputs library. Not keys, connectors, history, work files or rewind points.\n    Folder: "+ProjectSettings.globalize_path("user://backups")
	var body = [since,usage,prices,backups][index]
	var restore_hint = "R   Restore selected (press twice)     ← / →   Choose backup" if index==3 else "R   Restore selected backup"
	var backup_hint = "I   Import ZIP     E   Open backups folder     " if index==3 else ""
	return {"title":"Report","subtitle":"From saved records · no model is asked","body":with_note(body),"hint":"T   Trophy case     O   Outputs     W   While you were away     B   Back up now     "+backup_hint+restore_hint+"     P   Fetch live prices     G   Layout gallery     Esc   Close"}

func key(code):
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			index = step(index,code,SECTIONS.size())
		KEY_LEFT,KEY_RIGHT:
			if index==3:
				var saved = TownBackup.list()
				if not saved.is_empty():
					backup_index = clampi(backup_index+(-1 if code==KEY_LEFT else 1),0,saved.size()-1)
					removing = null
					note = "Selected backup %d of %d." % [backup_index+1,saved.size()]
		KEY_T: town.screens.trophies.open()
		KEY_O: town.screens.outputs.open()
		KEY_G: town.screens.layouts.open()
		KEY_W: town.screens.briefing.open()
		KEY_P:
			starnet.budget.want_live(true)
			note = "Fetching prices…"
		KEY_I:
			if index==3: import_backup()
			else: note = "Choose the Backups section first."
		KEY_E:
			if index==3:
				var folder = ProjectSettings.globalize_path("user://backups")
				DirAccess.make_dir_recursive_absolute(folder)
				note = "Opened the backups folder." if OS.shell_open(folder)==OK else "Could not open the backups folder."
		KEY_B:
			removing = null
			var made = TownBackup.make()
			backup_index = 0
			note = "Backed up to "+made+"." if made!="" else "The backup could not be written."
		KEY_R:
			var saved = TownBackup.list()
			if saved.is_empty(): note = "There is no backup yet."
			else:
				backup_index = clampi(backup_index,0,saved.size()-1)
				var selected = saved[backup_index]
				if str(removing)!="restore-"+selected:
					removing = "restore-"+selected
					note = "Press R again to restore %s the next time Alderwick starts." % selected
				else:
					removing = null
					note = "Close and reopen Alderwick to restore it." if TownBackup.request(selected) else "The restore could not be requested."

func import_backup():
	if backup_picker==null:
		backup_picker = FileDialog.new()
		backup_picker.title = "Import an Alderwick backup ZIP"
		backup_picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		backup_picker.access = FileDialog.ACCESS_FILESYSTEM
		backup_picker.add_filter("*.zip","Alderwick backup ZIP")
		town.add_child(backup_picker)
		backup_picker.file_selected.connect(func(path):
			var result = TownBackup.import_archive(path)
			if result.get("ok",false):
				backup_index = 0
				removing = null
				note = "Imported %s. Select it and press R twice to restore at next launch." % str(result.get("name","backup"))
			else: note = str(result.get("error","The backup could not be imported."))
		)
	backup_picker.popup_centered_ratio(0.7)
