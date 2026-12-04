extends RefCounted
## Alderwick's shared task budget, with price estimates from model IDs or a live OpenRouter quote,
## and each model's context size (how many tokens one request can hold) from the same sources.
## Caps (0 = no cap): per run, per resident per day, whole town per day. The ledger resets each calendar day.
const Web = preload("res://native_web.gd")
const OutputLibrary = preload("res://modules/output_library.gd")
const LEDGER = "user://core-native/ledger.json"
const SETTINGS = "user://core-native/budget.cfg"
const LIVE_FILE = "user://core-native/prices_live.json"
const LIVE_DAYS = 30
const UNKNOWN = {"in":3.0,"out":15.0}
const PRESETS = [0.0,0.05,0.10,0.25,0.50,1.0,2.0,5.0,10.0,25.0,50.0]
const OPENROUTER_PREFIX = {"anthropic":"anthropic","openai":"openai","google":"gemini","x-ai":"xai","mistralai":"mistral",
	"deepseek":"deepseek","meta-llama":"together","qwen":"together","moonshotai":"together","z-ai":"together"}

var table = {}             # family -> model IDs and reference rates
var context_table = {}     # family -> model ID prefixes and their context sizes in tokens
var live = {}              # openrouter model id -> {in, out} per million tokens
var live_job = null
var live_at = 0            # unix time the live list was fetched; 0 = never
var live_norm = {}         # the same prices under ids with dots turned to dashes
var context = {}           # openrouter model id -> context size in tokens
var context_norm = {}      # the same sizes under ids with dots turned to dashes
var caps = {"run":0.50,"resident_day":2.0,"town_day":10.0}
var outputs = OutputLibrary.new()
var ledger = {"day":"","town":0.0,"residents":{},"runs":[]}

func _init():
	var f = FileAccess.open("res://native_prices.json",FileAccess.READ)
	var j = JSON.parse_string(f.get_as_text()) if f else {}
	if j is Dictionary:
		table = j.get("families",{})
		context_table = j.get("context",{})
	var cfg = ConfigFile.new()
	if cfg.load(SETTINGS)==OK:
		for k in caps: caps[k] = float(cfg.get_value("caps",k,caps[k]))
	load_ledger()
	load_live()

func save_caps() -> Error:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://core-native"))
	var cfg = ConfigFile.new()
	for k in caps: cfg.set_value("caps",k,caps[k])
	return cfg.save(SETTINGS)

# ---------- prices ----------
static func is_local(provider,base_url):
	if provider=="ollama": return true
	if provider!="custom": return false
	var u = Web.parse_url(base_url)
	if u.is_empty(): return false
	var h = u.host.to_lower()
	# free = this computer, a private-network address, or a local/intranet name (a server on your own network)
	if h in ["localhost","::1"] or (h.is_valid_ip_address() and Web.ip_reason(h)!=""): return true
	return h.ends_with(".local") or h.ends_with(".lan") or h.ends_with(".home") or h.ends_with(".internal") or not h.contains(".")

func family_for(provider,model):
	if provider in table: return [provider,model]
	if provider=="grok": return ["xai",model]
	if model.contains("/"):
		var org = model.get_slice("/",0).to_lower()
		return [OPENROUTER_PREFIX.get(org,"together"),model.substr(model.find("/")+1)]
	var m = model.to_lower()
	for pair in [["claude","anthropic"],["gemini","gemini"],["grok","xai"],["gpt","openai"],["o1","openai"],["o3","openai"],["o4","openai"],["mistral","mistral"],["deepseek","deepseek"]]:
		if m.begins_with(pair[0]): return [pair[1],model]
	return ["",model]

func price(provider,model,base_url=""):
	if is_local(provider,base_url): return {"in":0.0,"out":0.0,"source":"local"}
	if provider=="openrouter" and live.has(model): return {"in":live[model].in,"out":live[model].out,"source":"live"}
	var fi = family_for(provider,model)
	var hit = live_match(fi)
	if not hit.is_empty(): return {"in":hit.in,"out":hit.out,"source":"live"}
	var rates = table.get(fi[0],{})
	var match_id = longest_prefix(rates,fi[1])
	if match_id!="":
		var rate = rates[match_id]
		return {"in":float(rate[0]),"out":float(rate[1]),"source":"catalog"}
	return {"in":UNKNOWN.in,"out":UNKNOWN.out,"source":"estimate"}

## The longest key of rows that names this model or a family it belongs to ("gpt-4o" for "gpt-4o-mini"), or "".
static func longest_prefix(rows,model):
	var model_id = str(model).to_lower()
	var match_id = ""
	for prefix in rows:
		if prefix.length()<=match_id.length(): continue
		if model_id==prefix or (model_id.begins_with(prefix) and model_id.substr(prefix.length(),1) in ["-",".",":"]):
			match_id = prefix
	return match_id

## How many tokens one request to this model can hold: OpenRouter's list first, then the built-in sizes of known
## families. 0 when unknown (Ollama and unrecognised models, whose size depends on how they were set up).
func context_limit(provider,model):
	if provider=="ollama" or model=="": return 0
	if provider=="openrouter" and context.has(model): return context[model]
	var fi = family_for(provider,model)
	if fi[0]=="": return 0
	var name = str(fi[1]).to_lower().replace(".","-")
	for org in OPENROUTER_PREFIX:
		if OPENROUTER_PREFIX[org]==fi[0] and context_norm.has(org+"/"+name): return context_norm[org+"/"+name]
	var sizes = context_table.get(fi[0],{})
	var match_id = longest_prefix(sizes,fi[1])
	return int(sizes[match_id]) if match_id!="" else 0

static func cost(p,tokens_in,tokens_out):
	return (tokens_in*p.in+tokens_out*p.out)/1000000.0

## The live price for a family and model from OpenRouter's list (ids differ only by dots and dashes), or {}.
func live_match(fi):
	if live_norm.is_empty() or fi[0]=="": return {}
	var name = str(fi[1]).to_lower().replace(".","-")
	for org in OPENROUTER_PREFIX:
		if OPENROUTER_PREFIX[org]==fi[0] and live_norm.has(org+"/"+name): return live_norm[org+"/"+name]
	return {}

func index_live():
	live_norm = {}
	for id in live: live_norm[str(id).to_lower().replace(".","-")] = live[id]
	context_norm = {}
	for id in context: context_norm[str(id).to_lower().replace(".","-")] = context[id]

func load_live():
	var saved = JSON.parse_string(FileAccess.get_file_as_string(LIVE_FILE)) if FileAccess.file_exists(LIVE_FILE) else null
	if not saved is Dictionary or not saved.get("prices") is Dictionary or not saved.get("at") is float: return
	if Time.get_unix_time_from_system()-saved.at>LIVE_DAYS*86400: return
	for id in saved.prices:
		var row = saved.prices[id]
		if row is Dictionary and row.get("in") is float and row.get("out") is float and row.in>=0 and row.out>=0: live[str(id)] = {"in":row.in,"out":row.out}
	var sizes = saved.get("context")   # missing from lists saved before context sizes were kept
	if not sizes is Dictionary: sizes = {}
	for id in sizes:
		if sizes[id] is float and sizes[id]>0: context[str(id)] = int(sizes[id])
	live_at = saved.at
	index_live()

# OpenRouter publishes per-token prices and context sizes for every model (public, no key). Fetched once when
# OpenRouter is used, and again when a list saved by an older Alderwick has no context sizes.
func want_live(force=false):
	if (force or live.is_empty() or context.is_empty()) and live_job==null: live_job = Web.FetchTool.new("https://openrouter.ai/api/v1/models")

func step():
	if live_job==null: return
	live_job.step()
	if not live_job.done: return
	var text = live_job.f.body.get_string_from_utf8() if live_job.f.ok else ""
	var j = JSON.parse_string(text) if text.begins_with("{") else null
	if typeof(j)==TYPE_DICTIONARY:
		for m in j.get("data",[]):
			var pr = m.get("pricing",{})
			if typeof(pr)==TYPE_DICTIONARY and pr.has("prompt"):
				live[str(m.get("id",""))] = {"in":float(pr.prompt)*1000000.0,"out":float(pr.get("completion","0"))*1000000.0}
			var size = m.get("context_length")
			if (size is float or size is int) and size>0: context[str(m.get("id",""))] = int(size)
	live_job = null
	if not live.is_empty():
		live_at = Time.get_unix_time_from_system()
		index_live()
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://core-native"))
		var out = FileAccess.open(LIVE_FILE,FileAccess.WRITE)
		if out: out.store_string(JSON.stringify({"at":live_at,"prices":live,"context":context}))

# ---------- ledger ----------
func load_ledger():
	var f = FileAccess.open(LEDGER,FileAccess.READ)
	var j = JSON.parse_string(f.get_as_text()) if f else null
	if typeof(j)==TYPE_DICTIONARY: ledger = j
	outputs.seed(ledger.get("runs",[]))
	rollover()

func save_ledger():
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://core-native"))
	var f = FileAccess.open(LEDGER,FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(ledger))

func rollover():
	var today = Time.get_date_string_from_system()
	if ledger.get("day","")!=today:
		ledger = {"day":today,"town":0.0,"residents":{},"runs":ledger.get("runs",[]).slice(0,200)}
		save_ledger()

func spent(resident_name=""):
	rollover()
	if resident_name=="": return float(ledger.town)
	return float(ledger.residents.get(resident_name,0.0))

func charge(resident_name,usd):
	if usd<=0: return
	rollover()
	ledger.town = float(ledger.town)+usd
	ledger.residents[resident_name] = float(ledger.residents.get(resident_name,0.0))+usd
	save_ledger()

## problem: what went wrong, in the provider's words, when the run failed.
func record_run(resident_name,model,tokens_in,tokens_out,usd,source,reason,task,reply,engine="native",artifacts=[],deliverable={},problem="",run_id="",activity=[],activity_omitted=0,tool_count=0):
	var receipts = []
	if activity is Array:
		for receipt in activity:
			if receipts.size()>=32: break
			if not receipt is Dictionary: continue
			var tool = str(receipt.get("tool","" )).strip_edges()
			var summary = str(receipt.get("summary","" )).strip_edges()
			var status = str(receipt.get("status","" )).strip_edges()
			if tool=="" or status not in ["Awaiting approval","Approved","Denied","Running","Finished","Answered","Unavailable","Cancelled"]: continue
			var saved = {"tool":tool.left(64),"summary":summary.left(140),"status":status}
			if receipt.get("approved",false)==true: saved.approved = true
			receipts.append(saved)
	ledger.runs.push_front({"at":Time.get_datetime_string_from_system(),"ts":int(Time.get_unix_time_from_system()*1000),
		"resident":resident_name,"model":model,"engine":engine,
		"in":tokens_in,"out":tokens_out,"usd":snappedf(usd,0.000001),"source":source,"end":reason,
		"title":task.strip_edges().left(160),"preview":reply.strip_edges().left(2000),
		"artifacts":artifacts,"deliverable":deliverable})
	ledger.runs[0].output_key = Crypto.new().generate_random_bytes(16).hex_encode()
	if run_id!="": ledger.runs[0].runId = run_id
	if not receipts.is_empty(): ledger.runs[0].activity = receipts
	if activity_omitted>0: ledger.runs[0].activityOmitted = mini(activity_omitted,1000000)
	if tool_count>0: ledger.runs[0].toolCount = mini(tool_count,1000000)
	if problem.strip_edges()!="": ledger.runs[0].problem = problem.strip_edges().left(300)
	outputs.seed([ledger.runs[0]])
	if ledger.runs.size()>200: ledger.runs.resize(200)
	save_ledger()

# ---------- caps ----------
static func money(v): return "no cap" if v<=0 else "$%.2f" % v

func refuse_start(resident_name):
	if caps.town_day>0 and spent()>=caps.town_day: return "The town's daily budget (%s) is used up. Raise it in Settings > AI setup." % money(caps.town_day)
	if caps.resident_day>0 and spent(resident_name)>=caps.resident_day: return "%s's daily budget (%s) is used up." % [resident_name,money(caps.resident_day)]
	return ""

func over(run_usd,resident_name):
	if caps.run>0 and run_usd>=caps.run: return "per-run cap %s reached" % money(caps.run)
	if caps.resident_day>0 and spent(resident_name)>=caps.resident_day: return "%s's daily cap %s reached" % [resident_name,money(caps.resident_day)]
	if caps.town_day>0 and spent()>=caps.town_day: return "the town's daily cap %s reached" % money(caps.town_day)
	return ""
