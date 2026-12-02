extends "res://modules/screens/screen.gd"
## Ready-made MCP connectors. Adding one asks who may use it, then its key when it needs one. Nothing is contacted.

var entries = []
var index = 0
var pick = {}   # the entry being added, with the residents chosen for it

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER]

func open(text=""):
	if entries.is_empty():
		var saved = JSON.parse_string(FileAccess.get_file_as_string("res://connector_catalog.json"))
		if saved is Array: entries = saved
	return super(text)

func copy():
	var body = "The catalog could not be read."
	var subtitle = ""
	if not entries.is_empty():
		index = clampi(index,0,entries.size()-1)
		var row = entries[index]
		subtitle = "%d of %d" % [index+1,entries.size()]
		body = "%s · %s%s\n%s\n\n%s\n%s\n\nThe service receives what you approve sending in each call." % [row.name,row.category,
			" · already added" if starnet.connectors.items.has(row.id) else "",row.about,row.url,
			"Needs an API key from the service." if row.key else ("Needs you to sign in. Use Settings > Sign-in after adding it." if row.get("oauth",false) else "No key needed.")]
	return {"title":"Connector catalog","subtitle":subtitle,"body":with_note(body),"hint":"Enter   Add     ↑ / ↓   Browse     Esc   Close"}

func key(code):
	if code in [KEY_UP,KEY_DOWN]:
		note = ""
		index = maxi(0,index+(-1 if code==KEY_UP else 1))
		return
	if entries.is_empty(): return
	var row = entries[index]
	if starnet.connectors.items.has(row.id):
		note = "%s is already added. Remove it first to set it up again." % row.name
		return
	pick = row.duplicate()
	ask("Who may use %s? Resident names or Orchestrator, separated by commas" % row.name,"Orchestrator","residents")

func entry(text,tag):
	if tag=="residents":
		pick.residents = Array(text.split(",",false)).map(func(name): return name.strip_edges()).filter(func(name): return name!="")
		if pick.residents.is_empty() or not pick.residents.all(func(name): return starnet.find_resident(name)>=-1):
			open("Nothing was added. Use resident names or Orchestrator.")
			return
		if pick.key:
			ask("Paste the %s API key, then press Enter" % pick.name,"","key",true)
			return
		text = ""
	var problem = "No key was entered."
	if not pick.key or text.strip_edges()!="":
		problem = "It was added meanwhile." if starnet.connectors.items.has(pick.id) else starnet.connectors.register({"id":pick.id,"kind":"mcp",
			"name":pick.name,"url":pick.url,"residents":pick.residents,"bearer":text.strip_edges(),
			"oauth":pick.get("oauth",false),"keyHeader":pick.get("keyHeader","")},starnet)
	open("%s added." % pick.name if problem=="" else "Nothing was added. "+problem)
