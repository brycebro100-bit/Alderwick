extends RefCounted
## Alderwick Core, native (stage 2, step 1): streaming AI provider clients written in GDScript.
## Three wire formats cover every provider in the registry:
##   chat      - OpenAI chat completions (OpenAI, OpenRouter, Groq, DeepSeek, xAI, Mistral, Together, Fireworks,
##               Cerebras, Perplexity, Ollama, custom/llama.cpp)
##   anthropic - Anthropic Messages
##   gemini    - Google Gemini streamGenerateContent
## Usage: var p = Provider.new(); p.start(cfg, system, messages); then call p.step() every frame until p.finished.
const PROFILES = {
	"openrouter":{"base":"https://openrouter.ai/api/v1","wire":"chat","key":true},
	"openai":{"base":"https://api.openai.com/v1","wire":"chat","key":true},
	"anthropic":{"base":"https://api.anthropic.com/v1","wire":"anthropic","key":true},
	"gemini":{"base":"https://generativelanguage.googleapis.com/v1beta","wire":"gemini","key":true},
	"xai":{"base":"https://api.x.ai/v1","wire":"chat","key":true},
	"grok":{"base":"https://api.x.ai/v1","wire":"chat","key":true},
	"groq":{"base":"https://api.groq.com/openai/v1","wire":"chat","key":true},
	"mistral":{"base":"https://api.mistral.ai/v1","wire":"chat","key":true},
	"deepseek":{"base":"https://api.deepseek.com","wire":"chat","key":true},
	"together":{"base":"https://api.together.ai/v1","wire":"chat","key":true},
	"fireworks":{"base":"https://api.fireworks.ai/inference/v1","wire":"chat","key":true},
	"perplexity":{"base":"https://api.perplexity.ai","wire":"chat","key":true},
	"cerebras":{"base":"https://api.cerebras.ai/v1","wire":"chat","key":true},
	"moonshot":{"base":"https://api.moonshot.ai/v1","wire":"chat","key":true},
	"ollama":{"base":"http://127.0.0.1:11434/v1","wire":"chat","key":false},
	"custom":{"base":"","wire":"chat","key":false},
}
const ANTHROPIC_VERSION = "2023-06-01"
const MAX_TOKENS = 4096
const TIMEOUT_MS = 120000
const CONNECT_TIMEOUT_MS = 6000

var cfg = {}
var wire = "chat"
var client = HTTPClient.new()
var host = ""
var port = 443
var tls = true
var path = ""
var headers = []
var body = ""
var sent = false
var buf = PackedByteArray()
var raw_error = ""
var started_ms = 0
var retried_without_usage = false

var text = ""              # the reply so far
var tool_calls = []        # [{id, name, args}] the model asked for this turn
var _partial = {}          # stream index -> {id, name, json} while tool calls arrive in pieces
var tokens_in = 0
var tokens_out = 0
var finished = false
var ok = false
var error = ""
var finish_reason = ""
var on_delta: Callable     # func(delta: String)

# Messages use one neutral shape for every provider:
#   {role:"user", content}, {role:"assistant", content, tool_calls:[{id,name,args}]}, {role:"tool", tool_call_id, name, content}
# Tools: [{name, description, parameters (JSON schema)}]. Returns "" when started, else why not.
func start(c,system,messages,tools=[]):
	cfg = c
	var prof = PROFILES.get(c.get("provider","openrouter"),PROFILES["custom"])
	wire = prof.wire
	var base = str(c.get("base_url","")).strip_edges()
	if base=="": base = prof.base
	if base=="": return "This provider needs a server URL (Settings > AI setup)."
	if prof.key and str(c.get("key",""))=="": return "Add an API key for "+str(c.get("provider",""))+" in Settings > AI setup."
	if str(c.get("model",""))=="": return "Pick a model in Settings > AI setup."
	var u = parse_url(base)
	if u.is_empty(): return "That server URL doesn't look right: "+base
	host = u.host
	port = u.port
	tls = u.tls
	build(u.path,system,messages,tools)
	started_ms = Time.get_ticks_msec()
	var err = connect_wire()
	if err!=OK: return "Could not open a connection to "+host
	return ""

func connect_wire():
	var relay = int(cfg.get("relay_port",0))
	if relay>0: return client.connect_to_host("127.0.0.1",relay)
	return client.connect_to_host(host,port,TLSOptions.client() if tls else null)

func send_request():
	var relay = int(cfg.get("relay_port",0))
	if relay<=0: return client.request(HTTPClient.METHOD_POST,path,headers,body)
	var url = "%s://%s:%d%s" % ["https" if tls else "http",host,port,path]
	var request = JSON.stringify({"url":url,"headers":headers,"payload":JSON.parse_string(body)})
	var relay_headers = ["Content-Type: application/json","X-Alderwick-Token: "+str(cfg.relay_token)]
	return client.request(HTTPClient.METHOD_POST,"/api/model",relay_headers,request)

static func parse_url(url):
	var m = RegEx.create_from_string("^(https?)://([^/:]+)(?::(\\d+))?(/.*)?\\z").search(url)
	if m==null: return {}
	var scheme = m.get_string(1)
	var p = m.get_string(3)
	return {"tls":scheme=="https","host":m.get_string(2),"port":int(p) if p!="" else (443 if scheme=="https" else 80),"path":m.get_string(4).trim_suffix("/")}

func build(prefix,system,messages,tools=[]):
	var key = str(cfg.get("key",""))
	var model = str(cfg.get("model",""))
	headers = ["Content-Type: application/json","Accept: text/event-stream"]
	var b = {}
	match wire:
		"anthropic":
			path = prefix+"/messages"
			headers.append_array(["x-api-key: "+key,"anthropic-version: "+ANTHROPIC_VERSION])
			b = {"model":model,"max_tokens":MAX_TOKENS,"stream":true,"messages":to_anthropic(messages)}
			if system!="": b["system"] = system
			if not tools.is_empty(): b["tools"] = tools.map(func(t): return {"name":t.name,"description":t.description,"input_schema":t.parameters})
		"gemini":
			path = prefix+"/models/"+model.uri_encode()+":streamGenerateContent?alt=sse"
			headers.append("x-goog-api-key: "+key)
			b = {"contents":to_gemini(messages)}
			if system!="": b["systemInstruction"] = {"parts":[{"text":system}]}
			if not tools.is_empty(): b["tools"] = [{"functionDeclarations":tools.map(func(t): return {"name":t.name,"description":t.description,"parameters":t.parameters})}]
		_:
			path = prefix+"/chat/completions"
			if key!="": headers.append("Authorization: Bearer "+key)
			if cfg.get("provider","")=="openrouter": headers.append_array(["HTTP-Referer: https://alderwick.local","X-Title: Alderwick"])
			var msgs = []
			if system!="": msgs.append({"role":"system","content":system})
			msgs.append_array(to_chat(messages))
			b = {"model":model,"messages":msgs,"stream":true}
			if not tools.is_empty(): b["tools"] = tools.map(func(t): return {"type":"function","function":{"name":t.name,"description":t.description,"parameters":t.parameters}})
			if not retried_without_usage: b["stream_options"] = {"include_usage":true}
	body = JSON.stringify(b)

# ---- neutral messages -> each provider's shape ----
static func to_chat(messages):
	var out = []
	for m in messages:
		match m.role:
			"assistant":
				var a = {"role":"assistant","content":m.get("content","") if m.get("content","")!="" else null}
				if not m.get("tool_calls",[]).is_empty():
					a["tool_calls"] = m.tool_calls.map(func(t): return {"id":t.id,"type":"function","function":{"name":t.name,"arguments":JSON.stringify(t.args)}})
				out.append(a)
			"tool": out.append({"role":"tool","tool_call_id":m.tool_call_id,"content":str(m.content)})
			_:
				var content = str(m.content)
				if m.has("images"):
					content = m.images.map(func(i): return {"type":"image_url","image_url":{"url":"data:%s;base64,%s" % [i.mime,i.data]}})
					content.append({"type":"text","text":str(m.content)})
				out.append({"role":"user","content":content})
	return out

static func to_anthropic(messages):
	var out = []
	for m in messages:
		match m.role:
			"assistant":
				var blocks = []
				if str(m.get("content",""))!="": blocks.append({"type":"text","text":str(m.content)})
				for t in m.get("tool_calls",[]): blocks.append({"type":"tool_use","id":t.id,"name":t.name,"input":t.args})
				out.append({"role":"assistant","content":blocks})
			"tool":
				var block = {"type":"tool_result","tool_use_id":m.tool_call_id,"content":str(m.content)}
				# consecutive tool results travel in one user turn
				if not out.is_empty() and out[-1].role=="user" and typeof(out[-1].content)==TYPE_ARRAY: out[-1].content.append(block)
				else: out.append({"role":"user","content":[block]})
			_:
				var content = str(m.content)
				if m.has("images"):
					content = m.images.map(func(i): return {"type":"image","source":{"type":"base64","media_type":i.mime,"data":i.data}})
					content.append({"type":"text","text":str(m.content)})
				out.append({"role":"user","content":content})
	return out

static func to_gemini(messages):
	var out = []
	for m in messages:
		match m.role:
			"assistant":
				var parts = []
				if str(m.get("content",""))!="": parts.append({"text":str(m.content)})
				for t in m.get("tool_calls",[]): parts.append({"functionCall":{"name":t.name,"args":t.args}})
				out.append({"role":"model","parts":parts})
			"tool":
				var part = {"functionResponse":{"name":m.name,"response":{"result":str(m.content)}}}
				if not out.is_empty() and out[-1].role=="user" and out[-1].parts[0].has("functionResponse"): out[-1].parts.append(part)
				else: out.append({"role":"user","parts":[part]})
			_:
				var parts = m.get("images",[]).map(func(i): return {"inlineData":{"mimeType":i.mime,"data":i.data}})
				parts.append({"text":str(m.content)})
				out.append({"role":"user","parts":parts})
	return out

func collect_tool_calls():
	var keys = _partial.keys()
	keys.sort()
	for k in keys:
		var t = _partial[k]
		var args = JSON.parse_string(t.json) if t.json.strip_edges()!="" else {}
		tool_calls.append({"id":t.id if t.id!="" else "call-%d" % k,"name":t.name,"args":args if typeof(args)==TYPE_DICTIONARY else {}})
	_partial.clear()

func fail(why):
	finished = true
	ok = false
	error = why
	client.close()

func step():
	if finished: return
	if Time.get_ticks_msec()-started_ms>TIMEOUT_MS:
		fail("The model took too long to answer.")
		return
	client.poll()
	var st = client.get_status()
	if not sent and st in [HTTPClient.STATUS_CONNECTING,HTTPClient.STATUS_RESOLVING] and Time.get_ticks_msec()-started_ms>CONNECT_TIMEOUT_MS:
		fail("Could not reach "+host+(":"+str(port) if not tls else "")+" (no answer)")
		return
	match st:
		HTTPClient.STATUS_CANT_CONNECT,HTTPClient.STATUS_CANT_RESOLVE,HTTPClient.STATUS_CONNECTION_ERROR:
			fail("Could not reach "+host+(":"+str(port) if not tls else ""))
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			fail("Secure connection to "+host+" failed.")
		HTTPClient.STATUS_CONNECTED:
			if not sent:
				sent = true
				if send_request()!=OK: fail("Could not send the model request.")
			elif client.has_response() or raw_error!="":
				done_body()
		HTTPClient.STATUS_BODY:
			var chunk = client.read_response_body_chunk()
			if chunk.size()==0: return
			if client.get_response_code()!=200:
				raw_error += chunk.get_string_from_utf8()
				return
			buf.append_array(chunk)
			var start = 0
			var newline = buf.find(10)
			while newline>=0:
				line(buf.slice(start,newline).get_string_from_utf8().strip_edges())
				start = newline+1
				newline = buf.find(10,start)
			if start>0: buf = buf.slice(start)
		HTTPClient.STATUS_DISCONNECTED:
			if sent: done_body()
			else: fail("Could not reach "+host+(":"+str(port) if not tls else ""))

func done_body():
	if finished: return
	var code = client.get_response_code()
	if code!=200:
		# Some OpenAI-compatible servers reject stream_options; retry once without it.
		if wire=="chat" and code==400 and raw_error.contains("stream_options") and not retried_without_usage:
			retried_without_usage = true
			var b = JSON.parse_string(body)
			b.erase("stream_options")
			body = JSON.stringify(b)
			raw_error = ""
			sent = false
			client.close()
			if connect_wire()!=OK: fail("Could not reconnect to the model.")
			return
		fail(explain(code,raw_error))
		return
	var last_line = buf.get_string_from_utf8().strip_edges()
	if last_line!="": line(last_line)
	collect_tool_calls()
	finished = true
	ok = true
	client.close()

func explain(code,raw):
	var msg = raw.strip_edges()
	var j = JSON.parse_string(msg) if msg.begins_with("{") else null
	if typeof(j)==TYPE_DICTIONARY:
		var e = j.get("error",j)
		msg = str(e.get("message",e)) if typeof(e)==TYPE_DICTIONARY else str(e)
	var hint = {401:"the API key was refused",403:"access denied",404:"model or endpoint not found",429:"rate limited — try again soon"}.get(code,"")
	return "Provider error %d%s: %s" % [code,(" ("+hint+")" if hint!="" else ""),msg.left(200)]

func push_delta(delta):
	if delta=="": return
	text += delta
	if on_delta.is_valid(): on_delta.call(delta)

# One server-sent-event line.
func line(l):
	if not l.begins_with("data:"): return
	var data = l.substr(5).strip_edges()
	if data=="[DONE]": return
	var j = JSON.parse_string(data)
	if typeof(j)!=TYPE_DICTIONARY: return
	match wire:
		"anthropic":
			match j.get("type",""):
				"content_block_start":
					var cb = j.get("content_block",{})
					if cb.get("type","")=="tool_use": _partial[int(j.get("index",0))] = {"id":str(cb.get("id","")),"name":str(cb.get("name","")),"json":""}
				"content_block_delta":
					var d = j.get("delta",{})
					if d.get("type","")=="text_delta": push_delta(str(d.get("text","")))
					elif d.get("type","")=="input_json_delta" and _partial.has(int(j.get("index",0))): _partial[int(j.index)].json += str(d.get("partial_json",""))
				"message_start":
					tokens_in = int(j.get("message",{}).get("usage",{}).get("input_tokens",0))
				"message_delta":
					tokens_out = int(j.get("usage",{}).get("output_tokens",tokens_out))
					finish_reason = str(j.get("delta",{}).get("stop_reason",finish_reason))
				"error":
					fail("Provider error: "+str(j.get("error",{}).get("message","stream error")))
		"gemini":
			for c in j.get("candidates",[]):
				for part in c.get("content",{}).get("parts",[]):
					if part.has("text") and not part.get("thought",false): push_delta(str(part.text))
					if part.has("functionCall"):
						var n = _partial.size()
						_partial[n] = {"id":"gem-%d" % n,"name":str(part.functionCall.get("name","")),"json":JSON.stringify(part.functionCall.get("args",{}))}
				if c.has("finishReason"): finish_reason = str(c.finishReason)
			var u = j.get("usageMetadata",{})
			if not u.is_empty():
				tokens_in = int(u.get("promptTokenCount",tokens_in))
				tokens_out = int(u.get("candidatesTokenCount",tokens_out))
		_:
			for c in j.get("choices",[]):
				push_delta(str(c.get("delta",{}).get("content","") if c.get("delta",{}).get("content")!=null else ""))
				var tcs = c.get("delta",{}).get("tool_calls")
				for tc in (tcs if tcs is Array else []):
					var k = int(tc.get("index",0))
					if not _partial.has(k): _partial[k] = {"id":"","name":"","json":""}
					if tc.get("id")!=null: _partial[k].id = str(tc.id)
					var fn = tc.get("function",{})
					if typeof(fn)==TYPE_DICTIONARY:
						if fn.get("name")!=null: _partial[k].name += str(fn.name)
						if fn.get("arguments")!=null: _partial[k].json += str(fn.arguments)
				if c.get("finish_reason")!=null: finish_reason = str(c.finish_reason)
			var u = j.get("usage")
			if typeof(u)==TYPE_DICTIONARY:
				tokens_in = int(u.get("prompt_tokens",tokens_in))
				tokens_out = int(u.get("completion_tokens",tokens_out))
