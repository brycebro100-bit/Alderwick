extends "res://modules/screens/screen.gd"
## The town report: time away, spending, prices and backups. Reads saved records only.

const TownReport = preload("res://town_report.gd")
const TownBackup = preload("res://town_backup.gd")
var index = 0
const SECTIONS = ["Since your last visit","Usage","Prices","Backups"]

func list_entries(): return SECTIONS
func list_index(): return index
func list_select(value):
	index = clampi(value,0,SECTIONS.size()-1)
	removing = null

func keys(): return [KEY_B,KEY_R,KEY_P,KEY_G,KEY_W,KEY_T,KEY_O,KEY_UP,KEY_DOWN]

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
	backups += "\n    A backup holds the town, factory, settings, dashboard, memories and personal skills and outputs library. Not keys, connectors, history, work files or rewind points.\n    Folder: "+ProjectSettings.globalize_path("user://backups")
	var body = [since,usage,prices,backups][index]
	return {"title":"Report","subtitle":"From saved records · no model is asked","body":with_note(body),"hint":"T   Trophy case     O   Outputs     W   While you were away     B   Back up now     R   Restore newest     P   Fetch live prices     G   Layout gallery     Esc   Close"}

func key(code):
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			index = step(index,code,SECTIONS.size())
		KEY_T: town.screens.trophies.open()
		KEY_O: town.screens.outputs.open()
		KEY_G: town.screens.layouts.open()
		KEY_W: town.screens.briefing.open()
		KEY_P:
			starnet.budget.want_live(true)
			note = "Fetching prices…"
		KEY_B:
			removing = null
			var made = TownBackup.make()
			note = "Backed up to "+made+"." if made!="" else "The backup could not be written."
		KEY_R:
			var saved = TownBackup.list()
			if saved.is_empty(): note = "There is no backup yet."
			elif str(removing)!="restore-"+saved[0]:
				removing = "restore-"+saved[0]
				note = "Press R again to restore %s the next time Alderwick starts." % saved[0]
			else:
				removing = null
				note = "Close and reopen Alderwick to restore it." if TownBackup.request(saved[0]) else "The restore could not be requested."
