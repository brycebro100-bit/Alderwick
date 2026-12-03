extends RefCounted
## The town's lasting record, kept in town_record.json so it outlives the run ledger's newest 200 runs:
##   trophies   every quest the player's town finished, with the real date it finished
##   recipes    each recipe that finished a run, and how often
##   counters   tasks finished, outputs made, scheduled runs started and minutes of resident work
##   founded    the day the town's record began (or its oldest known run, when that is earlier)
## Display only. Nothing is ever invented: a quest finished before this record existed shows "date unknown".

const FILE = "town_record.json"

var home = ""   # folder of the saved file; "" keeps the record in memory only (test runs never touch the player's save)
var founded = 0                  # unix seconds; 0 until the town is founded
var tasks = 0                    # runs that finished normally
var outputs = 0                  # files and documents residents made
var scheduled = 0                # scheduled runs started
var work_ms = 0                  # real time residents spent on runs
var trophies = []                # [{id, title, at}] a finished quest; at is unix seconds, 0 when unknown
var recipes = {}                 # recipe name -> {uses, last}

## Reads the saved file in folder. A missing or damaged file starts an empty record.
func load_from(folder):
	home = folder
	apply({})
	var path = home.path_join(FILE)
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if saved is Dictionary: apply(saved)

func apply(saved):
	founded = maxi(-1,int(saved.get("founded",0)))
	tasks = maxi(0,int(saved.get("tasks",0)))
	outputs = maxi(0,int(saved.get("outputs",0)))
	scheduled = maxi(0,int(saved.get("scheduled",0)))
	work_ms = maxi(0,int(saved.get("work_ms",0)))
	trophies = []
	for item in saved.get("trophies",[]) if saved.get("trophies") is Array else []:
		if item is Dictionary and str(item.get("title","")).strip_edges()!="":
			trophies.append({"id":int(item.get("id",0)),"title":str(item.title).left(120),"at":maxi(0,int(item.get("at",0)))})
	recipes = {}
	var rows = saved.get("recipes",{}) if saved.get("recipes") is Dictionary else {}
	for name in rows:
		if rows[name] is Dictionary and int(rows[name].get("uses",0))>0:
			recipes[str(name)] = {"uses":int(rows[name].uses),"last":maxi(0,int(rows[name].get("last",0)))}

func save():
	if home=="": return true
	var target = ProjectSettings.globalize_path(home.path_join(FILE))
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var file = FileAccess.open(target+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify({"founded":founded,"tasks":tasks,"outputs":outputs,"scheduled":scheduled,"work_ms":work_ms,
		"trophies":trophies,"recipes":recipes}))
	file.close()
	return DirAccess.rename_absolute(target+".tmp",target)==OK

# ---------- what is recorded ----------

## Stamps the founding day once. earliest is the oldest run the town knows of (unix seconds, 0 for none); it wins when older.
func found(now,earliest=0):
	var day = int(now) if earliest<=0 else mini(int(now),int(earliest))
	if founded==0 or (earliest>0 and day<founded):
		founded = day
		save()

## A resident's run ended. finished = it completed normally; recipe = the recipe it ran ("" for none);
## made = files and documents it produced; started_ms and ended_ms are real clock times in milliseconds.
func run_ended(finished,recipe,made,started_ms,ended_ms,now):
	found(now)
	if finished:
		tasks += 1
		if recipe!="":
			var row = recipes.get(recipe,{"uses":0,"last":0})
			row.uses += 1
			row.last = int(now)
			recipes[recipe] = row
	outputs += maxi(0,int(made))
	work_ms += maxi(0,int(ended_ms-started_ms))
	save()

func scheduled_started(now):
	found(now)
	scheduled += 1
	save()

## A quest finished. Counted once, however many ways report it.
func quest_done(quest,now):
	var id = int(quest.get("id",0))
	var title = str(quest.get("title","")).left(120)
	if title=="" or trophies.any(func(item): return item.id==id and item.title==title): return
	found(now)
	trophies.append({"id":id,"title":title,"at":int(now)})
	save()

# ---------- what the player reads ----------

## Finished quests, newest first. Quests the log shows as done but this record never saw finish come last, dated unknown.
func trophy_rows(quest_items):
	var rows = trophies.duplicate()
	for quest in quest_items:
		if str(quest.get("status",""))=="done" and not rows.any(func(item): return item.id==int(quest.get("id",0)) and item.title==str(quest.get("title","")).left(120)):
			rows.append({"id":int(quest.id),"title":str(quest.title).left(120),"at":0})
	rows.sort_custom(func(a,b): return a.at>b.at if a.at!=b.at else a.id>b.id)
	return rows

## Recipes that finished a run, most used first.
func recipe_rows():
	var names = recipes.keys()
	names.sort_custom(func(a,b): return recipes[a].uses>recipes[b].uses if recipes[a].uses!=recipes[b].uses else a<b)
	return names.map(func(name): return {"name":name,"uses":recipes[name].uses,"last":recipes[name].last})

func empty(quest_items): return trophy_rows(quest_items).is_empty() and recipes.is_empty()

## A day as the player's own calendar date, or "date unknown".
static func day(unix):
	if int(unix)<=0: return "date unknown"
	return Time.get_datetime_string_from_unix_time(int(unix)+int(Time.get_time_zone_from_system().bias)*60).left(10)

static func plural(count,word): return "%d %s%s" % [count,word,"" if count==1 else "s"]

## Minutes of resident work in words.
static func minutes_text(ms):
	var minutes = int(ms/60000)
	if ms<=0: return "none yet"
	return "under a minute" if minutes<1 else plural(minutes,"minute")
