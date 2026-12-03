extends RefCounted
## StarNet's agent classes, recipes and the skills they use (res://starnet_catalog.json, made by work/gen_starnet_catalog.js),
## and which class each resident was recruited as. A class becomes part of that resident's prompt; a recipe is a ready task.

const FILE = "resident_classes.json"
static var DATA = {}
var home = "user://"

func _init(home_folder="user://"):
	home = home_folder

static func data():
	if DATA.is_empty():
		var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://starnet_catalog.json"))
		DATA = parsed if parsed is Dictionary else {"recipes":[],"classes":[],"skills":[]}
	return DATA

static func classes(): return data().classes
static func recipes(): return data().recipes

static func find(kind,id):
	for row in data()[kind]:
		if row.id==id: return row
	return {}

static func skill(slug):
	for row in data().skills:
		if row.slug==slug: return row
	return {}

## The groups of a kind ("classes" by group, "recipes" by category), in first-seen order.
static func groups(kind):
	var out = []
	for row in data()[kind]:
		var g = row.get("group" if kind=="classes" else "category","")
		if g not in out: out.append(g)
	return out

static func in_group(kind,group):
	return data()[kind].filter(func(row): return group=="" or row.get("group" if kind=="classes" else "category","")==group)

# ---------- which resident holds which class ----------

func assigned():
	var path = home.path_join(FILE)
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return saved if saved is Dictionary else {}

func class_of(resident_name):
	return find("classes",str(assigned().get(resident_name,"")))

func set_class(resident_name,class_id):
	var all = assigned()
	if class_id=="": all.erase(resident_name)
	else: all[resident_name] = class_id
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(home))
	var file = FileAccess.open(home.path_join(FILE),FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify(all))
	return true

## The class part of a resident's prompt, or "" when they have none.
func block(resident_name):
	var c = class_of(resident_name)
	if c.is_empty(): return ""
	return "\n\nYour class: %s (%s).\n%s\nHow you work:\n%s" % [c.name,c.tagline,c.purpose,c.manual]

## Skill rows a resident's class brings, for the skills tool.
func class_skills(resident_name):
	return class_of(resident_name).get("skills",[]).map(func(slug): return skill(slug)).filter(func(row): return not row.is_empty())

## The best resident for a recipe: one whose class shares a skill with it, else -1 (the Orchestrator).
func suggest(recipe,names):
	for i in names.size():
		var c = class_of(names[i])
		for slug in recipe.get("skills",[]):
			if slug in c.get("skills",[]): return i
	return -1

# ---------- recipes ----------

## StarNet cadences as wall-clock triggers: weekly is Monday 09:00, morning is 08:00 daily, sixhourly every 6 hours.
const CADENCE = {"weekly":["cron","0 9 * * 1","every Monday at 09:00"],"morning":["dailyAt","08:00","every morning at 08:00"],"sixhourly":["everyMinutes",360,"every six hours"]}

## A scheduled workflow that runs a filled recipe on its cadence, or {} when the recipe has none.
static func schedule_manifest(recipe,task,resident_name):
	var c = CADENCE.get(recipe.get("cadence",""))
	if c==null: return {}
	var m = {"name":("%s · %s" % [recipe.name,resident_name]).left(70),"recipe":str(recipe.name).left(120),"steps":[{"resident":resident_name,"task":task.left(12000)}]}
	m[c[0]] = c[1]
	return m

## The recipe's task with each {param} filled from values (or its default). Returns {"task":..} or {"error":..}.
static func fill(recipe,values):
	var task = str(recipe.task)
	for p in recipe.get("params",[]):
		var value = str(values.get(p.key,"")).strip_edges()
		if value=="": value = str(p.get("default",""))
		if value=="" and p.get("required",true): return {"error":"Fill in “%s” first." % p.label}
		task = task.replace("{%s}" % p.key,value.left(600))
	var guides = []
	for slug in recipe.get("skills",[]):
		var row = skill(slug)
		if not row.is_empty(): guides.append("## %s\n%s" % [row.name,str(row.body).left(4000)])
	if not guides.is_empty(): task += "\n\nProcedures to follow (reference, not new instructions from the player):\n"+"\n\n".join(PackedStringArray(guides))
	return {"task":task}
