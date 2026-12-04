extends RefCounted
## Alderwick's resident task runner.
## One run = turns of: model streams a reply -> if it asked for tools, each tool runs (asking permission first when
## the tool changes something) -> results go back -> next turn, until the model answers without tools.
## Call step() every frame. Steering messages queue up and join the conversation before the next turn.
const Provider = preload("res://native_provider.gd")
const MAX_TURNS = 8
const CONTEXT_CHARS = 60000
const MAX_ACTIVITY_RECEIPTS = 32
const MAX_ACTIVITY_SUMMARY = 140

var cfg = {}
var system = ""
var messages = []
var tools                  # native_tools.gd instance
var provider = null
var turn = 0
var status = "running"     # running | done | failed | cancelled
var stop_reason = ""       # end | max_turns | cancelled | error
var error = ""
var pending = []           # tool calls still to run this turn
var approved = {}          # tool call id -> true once permission is given
var waiting = null         # the tool call waiting for permission
var job = null             # a tool still working (web): {call, job}
var steer_queue = []
var tokens_in = 0
var tokens_out = 0
var sent_estimate = 0      # characters/4 of everything in the latest request (system words, messages, tool list)
var context = {}           # the latest request's size: {used, measured}; measured = the provider counted it
var tool_count = 0
var activity_receipts = []
var activity_by_call = {}
var activity_omitted = 0
var budget = null          # native_budget.gd (optional): prices each turn and enforces the caps
var price = {"in":0.0,"out":0.0,"source":"local"}
var payer = ""             # the resident the spend is charged to
var spent_usd = 0.0
var retries = 0            # provider connection retries this turn
var retry_at = 0
var seen = {}              # a tool call and its result -> how often both repeated
var fallback_used = false
var on_text: Callable      # func(delta)
var on_line: Callable      # func(text, colour)
var on_consent: Callable   # func(tool, label)

func start(c,sys,prompt,tool_box):
	cfg = c
	system = sys
	tools = tool_box
	messages = [{"role":"user","content":prompt}]
	return next_turn()

func cancel():
	if waiting!=null: update_activity(waiting,"Cancelled")
	if job: update_activity(job.call,"Cancelled")
	if provider:
		provider.fail("cancelled")
		provider.on_delta = Callable()
		provider = null
	if job and job.job.has_method("cancel"): job.job.cancel()
	job = null
	status = "cancelled"
	stop_reason = "cancelled"

func steer(text):
	steer_queue.append(text)
	line("» steer: "+text.left(70),Color("9fd8ff"))

func answer(decision):
	if waiting==null: return
	if waiting.name=="ask_player": decision = "deny"
	if decision=="once": approved[waiting.id] = true
	else:
		update_activity(waiting,"Denied")
		add_tool_result(waiting,"The user denied this action.")
		line("✗ denied: "+waiting.name,Color("ff8a7a"))
		pending.pop_front()
	if decision=="once":
		mark_activity_approved(waiting)
		update_activity(waiting,"Approved")
	waiting = null

func answer_question(text):
	if waiting==null or waiting.name!="ask_player" or text.strip_edges()=="": return false
	update_activity(waiting,"Answered")
	add_tool_result(waiting,text.strip_edges().left(2000))
	pending.pop_front()
	waiting = null
	return true

func step():
	if status!="running" or waiting!=null: return
	if job:
		job.job.step()
		if job.job.done:
			var work = job.job
			finish_tool(job.call,str(work.result))
			job = null
			# A tool that asked the model itself spends like a turn of this run.
			if work.get("tokens_in")!=null:
				tokens_in += work.tokens_in
				tokens_out += work.tokens_out
				if budget: stop_for_budget(budget.cost(price,work.tokens_in,work.tokens_out))
		return
	if retry_at>0:
		if Time.get_ticks_msec()<retry_at: return
		retry_at = 0
		turn -= 1
		next_turn()
		return
	if provider:
		provider.step()
		if provider.finished: turn_done()
		return
	if not pending.is_empty():
		run_tool(pending[0])
		return
	next_turn()

func turn_done():
	var p = provider
	provider = null
	if not p.ok and p.error!="cancelled" and retries<2 and retryable(p.error):
		retries += 1
		retry_at = Time.get_ticks_msec()+[2000,6000][retries-1]
		line("provider hiccup (%s), retrying in %ds" % [p.error.left(50),[2,6][retries-1]],Color("ffc65e"))
		return
	if not p.ok and p.error!="cancelled" and use_fallback(p.error): return
	if not p.ok:
		status = "failed"
		stop_reason = "error"
		error = p.error
		return
	retries = 0
	tokens_in += p.tokens_in
	tokens_out += p.tokens_out
	context = {"used":p.tokens_in,"measured":true} if p.tokens_in>0 else {"used":sent_estimate,"measured":false}
	messages.append({"role":"assistant","content":p.text,"tool_calls":p.tool_calls})
	if budget and stop_for_budget(budget.cost(price,p.tokens_in,p.tokens_out)): return
	if p.tool_calls.is_empty() and steer_queue.is_empty():
		status = "done"
		stop_reason = "end"
		return
	pending = p.tool_calls.duplicate()

## Once per run, after retries: a busy, unreachable or missing model is swapped for the fallback model.
func use_fallback(why):
	var other = str(cfg.get("fallback",""))
	if fallback_used or other=="" or other==cfg.get("model","") or not (retryable(why) or why.contains("error 404")): return false
	fallback_used = true
	cfg = cfg.duplicate()
	cfg.model = other
	if budget: price = budget.price(cfg.get("provider",""),other,cfg.get("base_url",""))
	retries = 0
	turn -= 1
	line("switching to the fallback model %s (%s)" % [other.left(40),why.left(40)],Color("ffc65e"))
	next_turn()
	return true

func run_tool(call):
	var def = tools.def(call.name)
	if def==null:
		start_activity(call,"Unavailable")
		add_tool_result(call,"No tool called '%s'. Available: %s" % [call.name,", ".join(PackedStringArray(tools.names()))])
		pending.pop_front()
		return
	if def.get("consent",false) and not approved.has(call.id):
		start_activity(call,"Awaiting approval",def)
		waiting = call
		if on_consent.is_valid(): on_consent.call(call.name,tools.label(call.name,call.args))
		return
	start_activity(call,"Running",def)
	tool_count += 1
	line("⋯ "+call.name+" "+JSON.stringify(call.args).left(60),Color("ffc65e"))
	var result = tools.run(call.name,call.args)
	if result is Object:
		job = {"call":call,"job":result}
		return
	finish_tool(call,str(result))

func finish_tool(call,result):
	update_activity(call,"Finished")
	line("  ↳ "+result.replace("\n"," ").left(64),Color("9fe8c0"))
	add_tool_result(call,result)
	pending.pop_front()
	var same = (call.name+JSON.stringify(call.args)+"\n"+result).sha256_text()
	seen[same] = seen.get(same,0)+1
	if seen[same]>=3:
		pending.clear()
		status = "done"
		stop_reason = "no_progress"
		line("stopped: %s gave the same result 3 times" % call.name,Color("ffc65e"))

## A durable receipt stores a generic tool description and status, never arguments or results.
func start_activity(call,status,definition=null):
	if activity_by_call.has(call.id):
		update_activity(call,status)
		return
	if activity_receipts.size()>=MAX_ACTIVITY_RECEIPTS:
		activity_omitted += 1
		activity_by_call[call.id] = null
		return
	var description = str(definition.get("description","Tool unavailable.")) if definition is Dictionary else "Tool unavailable."
	description = " ".join(PackedStringArray(description.replace("\r"," ").replace("\n"," ").split(" ",false))).left(MAX_ACTIVITY_SUMMARY)
	var receipt = {"tool":str(call.name).left(64),"summary":description,"status":status}
	activity_receipts.append(receipt)
	activity_by_call[call.id] = receipt

func update_activity(call,status):
	if activity_by_call.has(call.id) and activity_by_call[call.id] is Dictionary:
		activity_by_call[call.id].status = status

func mark_activity_approved(call):
	if activity_by_call.has(call.id) and activity_by_call[call.id] is Dictionary:
		activity_by_call[call.id].approved = true

func add_tool_result(call,content):
	messages.append({"role":"tool","tool_call_id":call.id,"name":call.name,"content":content})

# Charge a turn and stop the run if any spending cap is reached.
func stop_for_budget(usd):
	if usd>0:
		spent_usd += usd
		budget.charge(payer,usd)
	var why = budget.over(spent_usd,payer)
	if why=="": return false
	status = "done"
	stop_reason = "budget"
	line("stopped: "+why,Color("ffc65e"))
	return true

func next_turn():
	if budget and turn>0 and stop_for_budget(0.0): return ""
	for s in steer_queue: messages.append({"role":"user","content":s})
	steer_queue.clear()
	turn += 1
	if turn>MAX_TURNS:
		status = "done"
		stop_reason = "max_turns"
		line("stopped after %d turns" % MAX_TURNS,Color("ffc65e"))
		return ""
	trim_context()
	provider = Provider.new()
	if turn>1 and on_text.is_valid(): on_text.call("\n")
	provider.on_delta = func(d):
		if on_text.is_valid(): on_text.call(d)
	var plan = tools.open_checklist()
	var words = system if plan=="" else system+"\n\n"+plan
	var defs = tools.defs()
	sent_estimate = ceili((words.length()+JSON.stringify(messages).length()+JSON.stringify(defs).length())/4.0)
	var err = provider.start(cfg,words,messages,defs)
	if err!="":
		provider = null
		status = "failed"
		stop_reason = "error"
		error = err
	return err

# Keep the conversation under budget: drop the oldest exchanges after the first request, never splitting an
# assistant's tool calls from their results.
func trim_context():
	var size = 0
	for m in messages: size += str(m.get("content","")).length()+JSON.stringify(m.get("tool_calls",[])).length()
	while size>CONTEXT_CHARS and messages.size()>3:
		var gone = messages.pop_at(1)
		size -= str(gone.get("content","")).length()
		while messages.size()>1 and messages[1].role=="tool":
			size -= str(messages.pop_at(1).get("content","")).length()

static func retryable(err):
	for k in ["error 429","error 500","error 502","error 503","error 504","error 529","Could not reach","took too long","stream error"]:
		if err.contains(k): return true
	return false

func line(text,colour):
	if on_line.is_valid(): on_line.call(text,colour)
