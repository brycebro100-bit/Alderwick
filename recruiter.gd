extends RefCounted
## Who to hire next: the StarNet class not yet on the crew that fits what the player actually asks for.
## It reads the player's own chat messages from the last week, their open and finished quests and the goal they set,
## sorts each into kinds of work by its words, and names a class for the busiest kind nobody on the crew covers.
## The reason quotes the real counts. With fewer than MIN_TASKS matching requests it recommends nothing.

const Catalog = preload("res://starnet_catalog.gd")
const FILE = "recruiter.json"
const WEEK = 7*24*3600
const MIN_TASKS = 3
const DISMISS_DAYS = 7

## Kinds of work. words: what marks a request as this kind ("stem*" matches any word starting with stem, a phrase
## matches whole words in order). classes: the catalog classes that do it, best first. work/who: how the reason
## names the work and the specialist the crew is missing.
const KINDS = [
	{"id":"research","work":"research","who":"a researcher","classes":["researcher","scout","analyst"],
		"words":["research*","investigat*","look up","looking up","find out","sources","fact check*","summari*","report on","latest on"]},
	{"id":"data","work":"data","who":"an analyst","classes":["analyst","harvester"],
		"words":["data","dataset*","spreadsheet*","csv","chart*","graph*","metric*","statistic*","stats","analy*","numbers"]},
	{"id":"code","work":"coding","who":"an engineer","classes":["engineer","reviewer","apptester","deployer","dbhelper"],
		"words":["code","coding","bug*","debug*","refactor*","program*","function*","python","javascript","godot","repo","repository","compile*","deploy*","api","database*","sql","crash*","stack trace"]},
	{"id":"writing","work":"writing","who":"a writer","classes":["ghostwriter","copywriter","writer"],
		"words":["write","writing","wrote","rewrite*","draft*","blog*","article*","essay*","story","stories","proofread*","copy edit*","headline*","newsletter*"]},
	{"id":"marketing","work":"marketing","who":"a marketer","classes":["marketer","optimizer","publisher","steward"],
		"words":["marketing","market","campaign*","audience*","social media","seo","advert*","ads","brand*","followers","instagram","tiktok","content calendar"]},
	{"id":"sales","work":"sales","who":"a salesperson","classes":["prospector","closer","pitchwriter"],
		"words":["sales","sell","selling","leads","prospect*","outreach","pitch*","deal","deals","customer list*","cold email*"]},
	{"id":"design","work":"design","who":"a designer","classes":["designer","webdesigner"],
		"words":["design*","logo*","image*","picture*","illustrat*","mockup*","icon*","poster*","banner*","thumbnail*","landing page*"]},
	{"id":"money","work":"money","who":"someone who handles money","classes":["treasurer","negotiator","broker"],
		"words":["budget*","bill","bills","invoice*","expense*","tax","taxes","subscription*","spending","money","bank*","refund*","price*","pricing"]},
	{"id":"planning","work":"planning","who":"a planner","classes":["strategist","chief","drafter","taskmaster"],
		"words":["plan","plans","planning","roadmap*","priorit*","strategy","strategies","next steps","to-do","todo","milestone*","organize my week"]},
	{"id":"inbox","work":"email","who":"someone minding the inbox","classes":["envoy","support"],
		"words":["email*","inbox","reply","replies","respond to","mail","messages","unread"]},
	{"id":"learning","work":"learning","who":"a teacher","classes":["tutor"],
		"words":["learn*","teach*","explain*","quiz*","lesson*","course*","tutor*","practice","flashcard*"]},
	{"id":"travel","work":"travel","who":"a trip planner","classes":["navigator"],
		"words":["trip*","travel*","flight*","hotel*","itinerar*","vacation*","holiday*","route*"]},
	{"id":"legal","work":"legal","who":"a legal assistant","classes":["paralegal"],
		"words":["contract*","legal","lease*","clause*","terms of service","agreement*","lawyer*","nda"]},
	{"id":"files","work":"file","who":"a file organizer","classes":["curator"],
		"words":["folder*","files","downloads","rename*","tidy","declutter*","duplicates"]},
	{"id":"jobs","work":"job-hunting","who":"a job hunter","classes":["jobhunter"],
		"words":["resume*","cv","cover letter*","job application*","job hunt*","interview*","linkedin"]},
	{"id":"translation","work":"translation","who":"a translator","classes":["translator"],
		"words":["translat*","locali*","spanish","french","german","japanese","chinese","portuguese","italian"]},
	{"id":"health","work":"health","who":"someone tracking health","classes":["medic"],
		"words":["health","doctor*","symptom*","medication*","medicine","prescription*","workout*","diet"]},
	{"id":"video","work":"video","who":"a video producer","classes":["producer","writer"],
		"words":["video*","youtube","script for","episode*","podcast*","shorts","reel*"]},
]

static var WORD = RegEx.create_from_string("[a-z0-9]+(?:[-'][a-z0-9]+)*")

## The kinds of work a piece of text is about, as kind ids.
static func kinds_of(text):
	var found = WORD.search_all(str(text).to_lower()).map(func(m): return m.get_string())
	var spaced = " "+" ".join(PackedStringArray(found))+" "
	var out = []
	for row in KINDS:
		for word in row.words:
			var hit = false
			if word.contains(" "): hit = spaced.contains(" "+word.trim_suffix("*")+("" if word.ends_with("*") else " "))
			elif word.ends_with("*"): hit = found.any(func(w): return w.begins_with(word.trim_suffix("*")))
			else: hit = word in found
			if hit:
				out.append(row.id)
				break
	return out

static func kind(id):
	for row in KINDS:
		if row.id==id: return row
	return {}

## The one class to recommend, or {} when there is too little evidence or the crew already covers the work.
## asks: the player's requests, [{text, at}] with at a "YYYY-MM-DDTHH:MM:SS" time; quests and goal: texts;
## crew: class ids already on the crew; hidden: class ids the player dismissed; now: seconds, same clock as at.
## Returns {class_id, kind, asked, quests, goal (bool), reason}.
static func pick(asks,quests,goal,crew,hidden,now):
	var asked = {}
	for row in asks:
		if not row is Dictionary: continue
		if now-Time.get_unix_time_from_datetime_string(str(row.get("at","")))>WEEK: continue
		for id in kinds_of(row.get("text","")): asked[id] = asked.get(id,0)+1
	var goal_kinds = kinds_of(goal)
	var best = {}
	for row in KINDS:
		var count = asked.get(row.id,0)
		if count<MIN_TASKS: continue
		if row.classes.any(func(id): return id in crew): continue
		var open = row.classes.filter(func(id): return id not in hidden)
		if open.is_empty(): continue
		var in_quests = quests.filter(func(q): return row.id in kinds_of(q)).size()
		var in_goal = row.id in goal_kinds
		var score = count+in_quests+(2 if in_goal else 0)
		if best.is_empty() or score>best.score:
			best = {"class_id":open[0],"kind":row.id,"asked":count,"quests":in_quests,"goal":in_goal,"score":score}
	if best.is_empty(): return {}
	var named = kind(best.kind)
	var reason = "You asked for %d %s tasks this week and nobody on the crew is %s." % [best.asked,named.work,named.who]
	if best.goal: reason += " It fits the goal you set, too."
	if best.quests==1: reason += " One of your quests is about it as well."
	elif best.quests>1: reason += " %d of your quests are about it as well." % best.quests
	best.reason = reason
	best.erase("score")
	return best

# ---------- dismissed picks ----------

var home = "user://"

func _init(home_folder="user://"):
	home = home_folder

static func clock():
	return Time.get_unix_time_from_datetime_string(Time.get_datetime_string_from_system())

func saved():
	var path = home.path_join(FILE)
	var data = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary and data.get("dismissed") is Dictionary else {"dismissed":{}}

## Class ids the player said "not now" to and that are still hidden.
func hidden(now=-1):
	if now<0: now = clock()
	var dismissed = saved().dismissed
	return dismissed.keys().filter(func(id): return float(dismissed[id])>now)

## Hide a recommended class for DISMISS_DAYS.
func dismiss(class_id,now=-1):
	if now<0: now = clock()
	var data = saved()
	data.dismissed[class_id] = now+DISMISS_DAYS*86400
	for id in data.dismissed.keys():
		if float(data.dismissed[id])<=now: data.dismissed.erase(id)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(home))
	var file = FileAccess.open(home.path_join(FILE),FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(data))

## The recommendation for a town right now, from the player's saved chats, quests and goal; adds "row", the class.
## sn is the resident task controller (town.starnet); crew is the residents' names.
func for_town(sn,crew):
	var asks = []
	for i in range(-1,crew.size()):
		asks += sn.conversation(i).rows().filter(func(row): return row.who=="you")
	var quests = sn.quests.items.filter(func(q): return q.get("status") in ["open","done"]).map(func(q): return "%s %s" % [q.get("title",""),q.get("desc","")])
	var goal = str(sn.quest_refresh.state.get("goal",""))
	var crew_classes = crew.map(func(n): return sn.classes.class_of(n).get("id",""))
	var now = clock()
	var best = pick(asks,quests,goal,crew_classes,hidden(now),now)
	if best.is_empty(): return {}
	best.row = Catalog.find("classes",best.class_id)
	return best if not best.row.is_empty() else {}
