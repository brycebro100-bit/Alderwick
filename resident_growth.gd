extends RefCounted
## How each resident has grown, kept per resident name so it outlasts the run ledger's newest 200 runs.
##   level / XP   earned from finished runs and from 4 or 5 star ratings. XP never goes down, so a level is never lost.
##   confidence   the player's star ratings, the newest counting most. "Calibrating" until there are enough ratings.
##   reliability  finished runs out of attempted ones. Runs the player stopped are left out. Same calibration rule.
## Display only: nothing is ever locked behind a level.

const FILE = "resident_growth.json"
const LEVEL_K = 25             # XP to reach level n is LEVEL_K*n*(n-1): level 2 at 50, 3 at 150, 4 at 300, 5 at 500
const FINISH_XP = 10           # a run that finished normally
const PRAISE_XP = {4:25,5:50}  # once per run, the first time it is rated 4 or 5 stars
const ALPHA = 0.25             # how far the newest rating moves confidence
const MIN_RATINGS = 3          # confidence is "calibrating" below this many rated runs
const MIN_RUNS = 3             # reliability is "calibrating" below this many attempted runs
const KEEP_RATINGS = 200       # older ratings no longer move confidence and no longer exist in run history

var home = ""   # folder of the saved file; "" keeps growth in memory only (test runs never touch the player's save)
var all = {}    # resident name -> {xp, attempted, finished, ratings: [{run, stars, paid}]}

## Reads the saved file in folder. A missing or older save gives every resident zeros.
func load_from(folder):
	home = folder
	all = {}
	var path = home.path_join(FILE)
	var saved = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	if not saved is Dictionary: return
	for name in saved:
		if saved[name] is Dictionary: all[str(name)] = clean(saved[name])

static func clean(row):
	var ratings = []
	for item in row.get("ratings",[]) if row.get("ratings") is Array else []:
		if item is Dictionary and item.has("run"):
			ratings.append({"run":str(item.run),"stars":clampi(int(item.get("stars",0)),0,5),"paid":bool(item.get("paid",false))})
	var attempted = maxi(0,int(row.get("attempted",0)))
	return {"xp":maxi(0,int(row.get("xp",0))),"attempted":attempted,"finished":clampi(int(row.get("finished",0)),0,attempted),
		"ratings":ratings.slice(-KEEP_RATINGS)}

func save():
	if home=="": return true
	var target = ProjectSettings.globalize_path(home.path_join(FILE))
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var file = FileAccess.open(target+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify(all))
	file.close()
	return DirAccess.rename_absolute(target+".tmp",target)==OK

## A resident's counters; a resident with none yet reads as zeros.
func of(resident_name): return all.get(resident_name,clean({}))

func entry(resident_name):
	if not all.has(resident_name): all[resident_name] = clean({})
	return all[resident_name]

# ---------- what earns growth ----------

## A resident's run ended. finished = it completed normally; stopped = the player cancelled it (not counted).
## Returns the new level when this run raised it, else 0.
func run_ended(resident_name,finished,stopped=false):
	if stopped: return 0
	var row = entry(resident_name)
	var before = level(row.xp)
	row.attempted += 1
	if finished:
		row.finished += 1
		row.xp += FINISH_XP
	save()
	return level(row.xp) if level(row.xp)>before else 0

## The player rated a run 1 to 5 stars, or cleared it with 0. run is a key for that run in the ledger.
## A run pays XP once, the first time it reaches 4 or 5 stars; lowering or clearing the rating takes nothing back.
## Returns the new level when this rating raised it, else 0.
func rated(resident_name,run,stars):
	var row = entry(resident_name)
	var before = level(row.xp)
	var found = row.ratings.filter(func(item): return item.run==str(run))
	var item = found[0] if not found.is_empty() else {"run":str(run),"stars":0,"paid":false}
	if found.is_empty():
		row.ratings.append(item)
		if row.ratings.size()>KEEP_RATINGS: row.ratings = row.ratings.slice(-KEEP_RATINGS)
	item.stars = clampi(int(stars),0,5)
	if not item.paid and PRAISE_XP.has(item.stars):
		item.paid = true
		row.xp += PRAISE_XP[item.stars]
	save()
	return level(row.xp) if level(row.xp)>before else 0

# ---------- the numbers ----------

static func level(xp): return maxi(1,int(floor((1.0+sqrt(1.0+4.0*maxi(0,xp)/LEVEL_K))/2.0)))
static func xp_for(lvl): return LEVEL_K*lvl*(lvl-1)

func level_of(resident_name): return level(of(resident_name).xp)

## [rated runs, confidence 0-100]. Ratings are folded oldest first, so the newest moves it most.
func confidence(resident_name):
	var rated_runs = of(resident_name).ratings.filter(func(item): return item.stars>0)
	if rated_runs.is_empty(): return [0,0.0]
	var value = (rated_runs[0].stars-1)*25.0
	for item in rated_runs.slice(1): value += ALPHA*((item.stars-1)*25.0-value)
	return [rated_runs.size(),value]

## The short badge for the crew rail.
func badge(resident_name): return "Lv %d" % level_of(resident_name)

## One line: level, XP to the next level, confidence and reliability.
func line(resident_name):
	var row = of(resident_name)
	var lvl = level(row.xp)
	var parts = PackedStringArray(["Level %d" % lvl,"%d XP to next" % (xp_for(lvl+1)-row.xp)])
	var conf = confidence(resident_name)
	if conf[0]>=MIN_RATINGS: parts.append("Confidence %d%%" % roundi(conf[1]))
	else: parts.append("Confidence: calibrating, %d of %d ratings" % [conf[0],MIN_RATINGS])
	if row.attempted>=MIN_RUNS: parts.append("Reliability %d%% (%d of %d runs)" % [roundi(100.0*row.finished/row.attempted),row.finished,row.attempted])
	else: parts.append("Reliability: calibrating, %d of %d runs" % [row.attempted,MIN_RUNS])
	return " · ".join(parts)
