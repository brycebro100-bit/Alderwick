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

static func last_seen(path=SEEN):
	return FileAccess.get_file_as_string(path).to_float() if FileAccess.file_exists(path) else 0.0

static func mark_seen(now_ms,path=SEEN):
	var file = FileAccess.open(path,FileAccess.WRITE)
	if file: file.store_string("%.0f" % now_ms)
