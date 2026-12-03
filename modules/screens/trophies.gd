extends "res://modules/screens/screen.gd"
## The trophy case: quests the town finished and recipes it keeps using, each with a real date, above the town's lifetime
## numbers. Reads the lasting record only; an empty case says so.

const TownRecord = preload("res://town_record.gd")

func keys(): return [KEY_R]

func copy():
	var record = starnet.record
	var items = starnet.quests.items
	var shelf = record.trophy_rows(items)
	var recipes = record.recipe_rows()
	var body = ""
	if shelf.is_empty() and recipes.is_empty():
		body = "The case is empty.\n    Nothing has been finished yet. When a quest is finished, or a recipe finishes a run, it is kept here with its date."
	if not shelf.is_empty():
		body += "Quests finished\n"+"\n".join(PackedStringArray(shelf.map(func(row): return "    %s   %s" % [TownRecord.day(row.at),row.title])))
	if not recipes.is_empty():
		body += ("\n\n" if body!="" else "")+"Recipes in use\n"+"\n".join(PackedStringArray(recipes.map(func(row):
			return "    %s   run %s%s" % [row.name,"once" if row.uses==1 else "%d times" % row.uses,", last on "+TownRecord.day(row.last) if row.last>0 else ""])))
	body += "\n\nLifetime record\n    Counts begin when this record was added.\n    Town founded:  %s\n    Tasks finished:  %d\n    Outputs made:  %d\n    Scheduled runs:  %d\n    Time residents spent working:  %s" % [
		TownRecord.day(record.founded),record.tasks,record.outputs,record.scheduled,TownRecord.minutes_text(record.work_ms)]
	return {"title":"Trophy case","subtitle":"%s · %s kept for good" % [TownRecord.plural(shelf.size(),"finished quest"),TownRecord.plural(recipes.size(),"recipe")],
		"body":with_note(body),"hint":"R   Report     Esc   Close"}

func key(code):
	if code==KEY_R: town.screens.report.open()
