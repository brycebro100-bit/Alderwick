extends RefCounted
## Small readouts residents keep up to date for the player's dashboard. A value is only what that resident reported,
## when it reported it, so both are shown with it. Residents may request player approval to read these reports.

const PATH = "user://core-native/widgets.json"
const KEEP = 12
const TONES = ["ok","warn","bad"]

var items = []   # {id,by,at,label,value,sub,list,tone,progress}
var ready = true

func load_saved():
	if not FileAccess.file_exists(PATH): return
	var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if not data is Array or not data.all(func(item): return item is Dictionary and item.has_all(["id","by","at","label","value","sub","list","tone","progress"]) and item.list is Array):
		ready = false
		return
	items = data

func save(updated):
	if not ready: return false
	var target = ProjectSettings.globalize_path(PATH)
	if DirAccess.make_dir_recursive_absolute(target.get_base_dir())!=OK: return false
	var file = FileAccess.open(target+".tmp",FileAccess.WRITE)
	if file==null: return false
	file.store_string(JSON.stringify(updated))
	file.flush()
	var error = file.get_error()
	file.close()
	if error!=OK or DirAccess.rename_absolute(target+".tmp",target)!=OK: return false
	items = updated
	return true

## One line of plain text with saved keys hidden, cut to the limit.
static func clean(value,limit,secrets):
	if not (value is String or value is float or value is int): return ""
	var text = str(value)
	# Hidden before cutting, so a cut key is not left half showing.
	for secret in secrets:
		if secret.length()>=6: text = text.replace(secret,"[redacted]")
	return RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]+").sub(text," ",true).strip_edges().left(limit)

func find(id):
	for item in items:
		if item.id==id: return item
	return {}

## A resident may only change its own readouts.
func apply(args,who,secrets):
	if not ready: return "The dashboard file could not be read."
	var id = args.get("id")
	if not id is String or RegEx.create_from_string("^[a-z0-9][a-z0-9-]{0,23}\\z").search(id)==null:
		return "id is 1 to 24 lowercase letters, digits or hyphens."
	var old = find(id)
	if not old.is_empty() and old.by!=who: return "That readout belongs to %s." % old.by
	var others = items.filter(func(item): return item.id!=id)
	if args.get("clear")==true:
		if old.is_empty(): return "There is no readout with that id."
		return "Removed." if save(others) else "Could not save the dashboard."
	if old.is_empty() and items.size()>=KEEP: return "The dashboard is full (%d readouts). Reuse or clear one." % KEEP
	var lines = args.get("list") if args.get("list") is Array else []
	lines = lines.slice(0,5).map(func(line): return clean(line,90,secrets)).filter(func(line): return line!="")
	var progress = args.get("progress")
	progress = clampf(progress,0.0,100.0) if progress is float or progress is int else -1.0
	var item = {"id":id,"by":who,"at":int(Time.get_unix_time_from_system()),"label":clean(args.get("label",id),28,secrets),
		"value":clean(args.get("value",""),24,secrets),"sub":clean(args.get("sub",""),28,secrets),"list":lines,
		"tone":args.get("tone") if args.get("tone") in TONES else "","progress":progress}
	if item.value=="" and lines.is_empty() and progress<0: return "Give a value, a list, or progress."
	# Keep comparable samples only. A switch from percentage to raw units starts a new series.
	var series = "progress" if item.progress>=0 else "value"
	var sample = item.progress if series=="progress" else str(item.value).to_float()
	if series=="progress" or str(item.value).is_valid_float():
		if is_finite(sample):
			item.series = series
			var samples = old.get("samples",[]) if old.get("series")==series else []
			item.samples = samples.slice(-15) if samples is Array else []
			item.samples.append(sample)
	var updated = others
	updated.append(item)
	updated.sort_custom(func(a,b): return a.id<b.id)
	return "Shown on the dashboard." if save(updated) else "Could not save the dashboard."

func remove(id):
	if find(id).is_empty(): return false
	return save(items.filter(func(item): return item.id!=id))

static func age(seconds):
	if seconds<60: return "just now"
	if seconds<3600: return "%d min ago" % (seconds/60)
	if seconds<86400: return "%d h ago" % (seconds/3600)
	return "%d days ago" % (seconds/86400)

## The dashboard as text. It starts at the selected readout, so the one X would remove is always in view.
func describe(selected,now):
	var blocks = PackedStringArray()
	for i in items.size():
		var item = items[(selected+i)%items.size()]
		var text = "%s %s" % ["›" if i==0 else " ",item.label if item.label!="" else item.id]
		if item.value!="": text += ":  "+item.value
		if item.sub!="": text += "  "+item.sub
		if item.tone!="": text += "  [%s]" % item.tone
		for line in item.list: text += "\n    · "+str(line)
		if float(item.progress)>=0:
			var filled = int(round(float(item.progress)/10.0))
			text += "\n    %s%s %d%%" % ["■".repeat(filled),"□".repeat(10-filled),int(item.progress)]
		var samples = item.get("samples",[])
		if samples is Array and samples.size()>1:
			var low = float(samples.min())
			var high = float(samples.max())
			var trend = ""
			for sample in samples:
				var ratio = inverse_lerp(low,high,float(sample)) if high>low else 0.5
				trend += "▁▂▃▄▅▆▇█"[clampi(roundi(ratio*7),0,7)]
			text += "\n    " + trend + "  (%s to %s)" % [samples.front(),samples.back()]
		text += "\n    reported by %s · %s" % [item.by,age(maxi(0,now-int(item.at)))]
		blocks.append(text)
	return "\n\n".join(blocks)
