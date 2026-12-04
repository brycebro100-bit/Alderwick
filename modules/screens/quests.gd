extends "res://modules/screens/screen.gd"
## The quest log, with the town planner's goal and steps above it.

var index = 0
var shown_id = 0   # the quest on screen, which Enter, N and X act on
var picker: FileDialog
var query = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_I,KEY_S,KEY_F,KEY_B,KEY_G,KEY_R,KEY_T,KEY_A,KEY_ENTER,KEY_KP_ENTER,KEY_N,KEY_X,KEY_SLASH,KEY_C]

func open(text=""):
	index = 0
	return super(text)

func entries():
	var rows = starnet.quests.items.duplicate()
	rows.reverse()
	rows = rows.filter(func(row): return row.status=="proposed")+rows.filter(func(row): return row.status=="open")+rows.filter(func(row): return row.status=="done")
	if query=="": return rows
	var needle = query.to_lower()
	return rows.filter(func(row):
		var searchable = [str(row.get("id","")),str(row.get("title","")),str(row.get("desc","")),str(row.get("status","")),str(row.get("resident","")),str(row.get("by","")),str(row.get("evidence","")),str(row.get("note",""))]
		for item in row.get("steps",[]): searchable.append(str(item.get("key",""))+" "+str(item.get("label",""))+" "+str(item.get("note","")))
		return " ".join(searchable).to_lower().contains(needle))

func list_entries(): return entries().map(func(row): return str(row.title))
func list_index(): return index
func list_select(value):
	index = clampi(value,0,maxi(0,entries().size()-1))
	removing = null
	note = ""

func copy():
	var rows = entries()
	var heading = ""
	var meta = ""
	var body = "No quests yet. Press I to import one, or ask a resident to add one."
	if not starnet.quests.ready: body = "The quest log could not be read."
	var planner = starnet.quest_refresh
	var hint = "/   Search     C   Clear     I   Import quest     T   Goal     A   Planner %s     Esc   Close" % ("off" if planner.state.on else "on")
	var subtitle = "%d open · %d suggested" % [rows.filter(func(row): return row.status=="open").size(),rows.filter(func(row): return row.status=="proposed").size()]
	if query!="": subtitle += " · Search: "+query
	shown_id = 0
	if rows.is_empty() and query!="": body = "No quests match ‘%s’. Press C to clear the search." % query
	if not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		var row = rows[index]
		shown_id = row.id
		subtitle += " · %d of %d" % [index+1,rows.size()]
		var contract = {"run":"a task bound to it ends normally","artifact":"the file files/%s is written" % row.key,"connector":"connector %s is available" % row.key,
			"skill":"skill %s is enabled" % row.key,"attest":"you confirm it","fact":"a resident saves a memory containing \"%s\"" % row.key}[row.type]
		heading = "#%d %s" % [row.id,row.title]
		meta = "%s · for %s · added by %s" % [row.status.capitalize(),row.resident if row.resident!="" else "the town",row.by if row.by!="" else "you"]
		body = "Completes when %s.\n\n%s" % [contract,row.desc]
		for item in row.steps: body += "\n%s %s. %s %s" % ["✓" if item.done else "·",item.key,item.label,item.note]
		if row.pending: body += "\n\nProposed as finished:\n"+row.evidence
		if row.note!="": body += "\n\n"+row.note
		if row.status=="open":
			hint = "↑ / ↓   Browse     X   Dismiss     "+hint
			if row.type=="attest": hint = "Enter   Confirm done     "+("N   Not finished     " if row.pending else "")+hint
		elif row.status=="proposed": hint = "Enter   Accept     X   Decline     ↑ / ↓   Browse     "+hint
	var about = "Town planner: %s" % ("on, each look spends from your budget" if planner.state.on else "off")
	if not planner.ready: about = "The planner's saved state could not be read."
	if planner.state.goal!="":
		about += "\nYour goal: %s" % planner.state.goal
		var steps = planner.state.steps
		if not steps.is_empty():
			var finished = steps.filter(func(item): return item.done).size()
			about += "\n%d of %d steps done (%d%%)" % [finished,steps.size(),finished*100/steps.size()]
			var current = planner.current_step().get("id","")
			for item in steps: about += "\n%s %s" % ["✓" if item.done else ("▶" if item.id==current else "·"),item.text]
	elif planner.state.northStar!="": about += "\nIt guesses your goal is: %s" % planner.state.northStar
	else: about += "\nNo goal yet. Press T to set one."
	if planner.latest()!="": about += "\nLast: "+planner.latest()
	var more = []
	if planner.state.goal!="":
		more.append("S   Set steps")
		if not planner.state.steps.is_empty(): more.append_array(["F   Current step done","B   Take one back"])
	elif planner.state.northStar!="": more.append_array(["G   Yes, that is it","R   No"])
	var display_body = with_note(body+"\n\n"+about)
	var legacy_body = about+("\n"+"     ".join(PackedStringArray(more)) if not more.is_empty() else "")+"\n\n"+(heading+"\n"+meta+"\n" if heading!="" else "")+body
	return {"title":"Quest log","subtitle":subtitle,"heading":heading,"meta":meta,"body":with_note(legacy_body),"display_body":display_body,"hint":hint,"more":"     ".join(PackedStringArray(more))}

func key(code):
	var planner = starnet.quest_refresh
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			note = ""
			index = maxi(0,index+(-1 if code==KEY_UP else 1))
		KEY_I: import_file()
		KEY_SLASH: ask("Search quests by title, description, resident, status, step or evidence. Leave blank to show all.",query,"search")
		KEY_C:
			query = ""
			index = 0
			note = "Search cleared."
		KEY_S:
			if planner.state.goal=="": note = "Press T to set a goal first."
			else: ask("Up to 8 steps toward your goal, separated by ;  then press Enter","; ".join(PackedStringArray(planner.state.steps.map(func(item): return item.text))),"steps")
		KEY_F: note = "Step marked done." if planner.mark_step(true) else ""
		KEY_B: note = "Step reopened." if planner.mark_step(false) else ""
		KEY_G: note = "Goal confirmed." if planner.confirm_goal() else ""
		KEY_R: note = "Guess rejected." if planner.reject_goal() else ""
		KEY_T: ask("What are you working toward? Press Enter to save, or save it empty to clear it",planner.state.goal if planner.state.goal!="" else planner.state.northStar,"goal")
		KEY_A: note = starnet.toggle_auto_quests()
		KEY_ENTER,KEY_KP_ENTER:
			if starnet.quests.accept(shown_id): note = "Quest accepted."
			else: note = "Quest completed." if starnet.quests.confirm(shown_id,true) else ""
		KEY_N: note = "Marked as not finished." if starnet.quests.confirm(shown_id,false) else ""
		KEY_X:
			var mark = "quest-%d" % shown_id
			if removing!=mark:
				removing = mark
				note = "Press X again to dismiss this quest."
			else:
				removing = null
				note = "Quest dismissed." if starnet.quests.dismiss(shown_id) else ""

func entry(text,tag):
	var planner = starnet.quest_refresh
	if tag=="search": query = text.strip_edges(); index = 0
	elif tag=="steps": open("Steps saved." if planner.set_steps(text) else "Could not save the steps.")
	else: open(("Goal cleared." if text.strip_edges()=="" else "Goal saved.") if planner.set_goal(text) else "Could not save the goal.")

func import_file():
	if picker==null:
		picker = FileDialog.new()
		picker.title = "Import a quest"
		picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		picker.access = FileDialog.ACCESS_FILESYSTEM
		picker.add_filter("*.json","Quest")
		town.add_child(picker)
		picker.file_selected.connect(func(path):
			var file = FileAccess.open(path,FileAccess.READ)
			if file==null or file.get_length()>65536:
				note = "Choose a readable quest JSON file under 64 KB."
				return
			var definition = JSON.parse_string(file.get_as_text().trim_prefix("﻿"))
			if not definition is Dictionary:
				note = "Choose a quest JSON object."
				return
			var resident = str(definition.get("resident",""))
			if resident!="":
				var found = starnet.find_resident(resident)
				if found<-1:
					note = "Resident not found."
					return
				resident = starnet.name_of(found)
			definition.type = definition.get("contract","attest")
			var made = starnet.quests.mint(definition,resident,"")
			note = made.get("error","Quest added.")
		)
	picker.popup_centered_ratio(0.7)
