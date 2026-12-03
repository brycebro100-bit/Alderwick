extends RefCounted
## Plain-text reports built only from saved records: what ran, what it cost, and what waits for the player.
## No model call.

const SEEN = "user://last_seen.txt"

## Runs newer than since (milliseconds), grouped. rows are the budget ledger's run records.
static func totals(rows,since=0.0):
	var out = {"runs":0,"usd":0.0,"in":0,"out":0,"unfinished":0,"residents":{},"models":{}}
	for row in rows:
		if not row is Dictionary or float(row.get("ts",0))<since: continue
		var usd = float(row.get("usd",0.0))
		out.runs += 1
		out.usd += usd
		out["in"] += int(row.get("in",0))
		out.out += int(row.get("out",0))
		if str(row.get("end","")) not in ["end","done"]: out.unfinished += 1
		for pair in [["residents",str(row.get("resident",""))],["models",str(row.get("model",""))]]:
			var group = out[pair[0]].get(pair[1],[0,0.0])
			out[pair[0]][pair[1]] = [group[0]+1,group[1]+usd]
	return out

static func table(group):
	var names = group.keys()
	names.sort_custom(func(a,b): return group[a][1]>group[b][1] if group[a][1]!=group[b][1] else group[a][0]>group[b][0])
	return "\n".join(PackedStringArray(names.slice(0,12).map(func(name): return "    %s:  %d run%s, $%.4f" % [name if name!="" else "unknown",group[name][0],"" if group[name][0]==1 else "s",group[name][1]])))

## Average stars each resident's rated runs earned, from the ratings the player gave in run history.
static func ratings(rows):
	var by = {}
	for row in rows:
		if row is Dictionary and row.get("rating") is float and row.rating>=1 and row.rating<=5:
			var group = by.get(str(row.get("resident","")),[0,0.0])
			by[str(row.get("resident",""))] = [group[0]+1,group[1]+row.rating]
	if by.is_empty(): return ""
	return "Rated work\n"+"\n".join(PackedStringArray(by.keys().map(func(name): return "    %s:  %.1f of 5 across %d run%s" % [name,by[name][1]/by[name][0],by[name][0],"" if by[name][0]==1 else "s"])))

static func usage(rows,now_ms):
	var parts = PackedStringArray()
	for span in [["Last 24 hours",86400000.0],["Last 7 days",604800000.0],["All saved runs (newest 200)",0.0]]:
		var sum = totals(rows,now_ms-span[1] if span[1]>0 else 0.0)
		parts.append("%s\n    %d runs, %d unfinished, $%.4f, %d tokens in, %d out" % [span[0],sum.runs,sum.unfinished,sum.usd,sum["in"],sum.out])
	var all = totals(rows)
	if all.runs>0: parts.append("By resident\n%s\n\nBy model\n%s" % [table(all.residents),table(all.models)])
	if ratings(rows)!="": parts.append(ratings(rows))
	return "\n\n".join(parts)

## "While you were away": what the records show since the game was last closed. waiting is [[count,words],...].
static func away(rows,since_ms,waiting):
	var lines = PackedStringArray()
	if since_ms>0:
		var sum = totals(rows,since_ms)
		if sum.runs>0: lines.append("%d task%s ran, %d unfinished, $%.4f spent." % [sum.runs,"" if sum.runs==1 else "s",sum.unfinished,sum.usd])
	for item in waiting:
		if item[0]>0: lines.append("%d %s." % [item[0],item[1]])
	return "\n".join(lines)

const ENDINGS = {"max_turns":"it reached its turn limit before finishing","budget":"it reached its spending limit",
	"no_progress":"it kept repeating itself, so it was stopped","cancelled":"it was stopped before it finished"}

## Why a saved run did not finish, in plain words. "" when it finished.
static func reason(row):
	var code = str(row.get("end",""))
	if code in ["end","done"]: return ""
	var problem = str(row.get("problem","")).strip_edges()
	if code=="cancelled" or problem=="cancelled": return ENDINGS.cancelled
	if ENDINGS.has(code): return ENDINGS[code]
	if problem!="": return "the AI service said: "+problem
	return "the AI service returned an error" if code=="error" else "it did not finish"

## The first readable line of a reply: no headings, rules or markdown marks, at most limit characters.
static func excerpt(text,limit=140):
	var marks = RegEx.create_from_string("^(?:[-*+>]\\s+|\\d+[.)]\\s+)+|[*_`]{1,3}")
	var letters = RegEx.create_from_string("\\p{L}")
	for raw in str(text).split("\n",false):
		var line = raw.strip_edges()
		if line.begins_with("#") or line.begins_with("```") or line.begins_with("|"): continue
		line = marks.sub(line,"",true).strip_edges()
		if letters.search(line)==null: continue
		return line if line.length()<=limit else line.left(limit-1).strip_edges()+"…"
	return ""

static func or_else(text,fallback):
	return text.strip_edges() if text.strip_edges()!="" else fallback

## One briefing row. open is [screen id, what to show there].
static func item(id,kind,title,detail,open):
	return {"id":id,"kind":kind,"title":title,"detail":detail,"open":open}

static func plural(count,word):
	return "%d %s%s" % [count,word,"" if count==1 else "s"]

## Everything that happened since since_ms, one item each, in the order the player needs it: what waits for them,
## what failed, what finished, workflow runs, then spending. rows are ledger runs, jobs workflow job records,
## drafts the visible reply drafts. Each item's open says where it lives: [screen id, what to show there].
static func briefing(rows,jobs,drafts,since_ms,night=[],local_drafts=[],night_reason=""):
	if since_ms<=0: return []
	var waiting = []
	var failed = []
	var finished = []
	var workflows = []
	for job in jobs:
		if not job is Dictionary or float(job.get("ended",0))<since_ms: continue
		var scheduled = job.get("scheduled",false)
		var how = "Ran on its schedule" if scheduled else "Workflow"
		var make = func(kind,detail): return item("job-%d" % int(job.id),kind,str(job.get("name","Workflow")),how+" · "+detail,["jobs",int(job.id)])
		match str(job.get("status","")):
			"held": waiting.append(make.call("Waiting","held for your review. Approve it, send it back or drop it."))
			"done": workflows.append(make.call("Scheduled" if scheduled else "Workflow",or_else(excerpt(job.get("carry","")),"finished.")))
			_: failed.append(make.call("Failed","did not finish: "+or_else(str(job.get("note","")),"it stopped early.")))
	for draft in drafts:
		if draft is Dictionary and draft.get("status")=="ready" and float(draft.get("at",0))>=since_ms:
			waiting.append(item("draft-%d" % int(draft.id),"Waiting",or_else(str(draft.get("title","")),"Reply draft"),
				"Reply draft by %s · ready for you to check and send." % str(draft.get("resident","a resident")),["inbox",int(draft.id)]))
	var spent = 0.0
	var count = 0
	var by = {}
	for i in rows.size():
		var row = rows[i]
		if not row is Dictionary or float(row.get("ts",0))<since_ms: continue
		count += 1
		spent += float(row.get("usd",0.0))
		var who = or_else(str(row.get("resident","")),"Unknown")
		by[who] = by.get(who,0.0)+float(row.get("usd",0.0))
		var id = "run-%d-%d" % [int(row.get("ts",0)),i]
		var task = or_else(str(row.get("title","")),"A task")
		var why = reason(row)
		if why!="":
			failed.append(item(id,"Stopped" if why==ENDINGS.cancelled else "Failed",task,"%s · did not finish: %s." % [who,why],["history",row]))
			continue
		var deliverable = row.get("deliverable") if row.get("deliverable") is Dictionary else {}
		var said = or_else(excerpt(deliverable.get("summary","")),or_else(excerpt(row.get("preview","")),"finished, with no reply text."))
		finished.append(item(id,"Done",or_else(str(deliverable.get("title","")),task),who+" · "+said,["history",row]))
	var night_count = 0
	for row in night:
		if not row is Dictionary or float(row.get("at",0))<since_ms: continue
		if row.get("outcome","")=="declined":
			failed.append(item("night-%s-%d" % [row.at,night_count],"Stopped","Night shift declined a job",str(row.reason),["features",null]))
			night_count += 1
		elif row.get("outcome","")=="drafted":
			finished.append(item("night-done-%s-%d" % [row.at,night_count],"Done","Night shift drafted a proposal",str(row.reason),["night",null]))
			night_count += 1
	for row in local_drafts:
		if float(row.get("at",0))>=since_ms:
			waiting.append(item("night-draft-"+str(row.id),"Waiting",str(row.title),"Local proposal · open to review.",["night",row.id]))
			night_count += 1
	if night_count==0 and night_reason!="": failed.append(item("night-none","Stopped","Night shift did nothing",night_reason,["features",null]))
	var items = waiting+failed+finished+workflows
	if count>0:
		var names = by.keys()
		names.sort_custom(func(a,b): return by[a]>by[b])
		var split = ", ".join(PackedStringArray(names.slice(0,3).map(func(name): return "%s $%.4f" % [name,by[name]])))
		items.append(item("spending","Spent","$%.4f across %s" % [spent,plural(count,"run")],
			split+(" and others" if names.size()>3 else "")+". Open the report for the full picture.",["report",null]))
	return items

static func last_seen(path=SEEN):
	return FileAccess.get_file_as_string(path).to_float() if FileAccess.file_exists(path) else 0.0

static func mark_seen(now_ms,path=SEEN):
	var file = FileAccess.open(path,FileAccess.WRITE)
	if file: file.store_string("%.0f" % now_ms)
