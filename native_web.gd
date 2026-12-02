extends RefCounted
## Alderwick Core, native (stage 2, step 3): web tools. Replaces Core's tools/builtin/web.js (search + fetch) and the
## web row of net/safe-egress.js. Searches Mojeek (keyless) with DuckDuckGo as fallback, like Core.
## Safety: only public internet addresses. Every host is resolved first and every address checked; the connection then
## goes to the checked address (TLS still verifies the real hostname), so a DNS answer can't swap in this computer or the
## home network. Redirects are re-checked. Responses are size- and time-capped and HTML is reduced to readable text.
const Web = preload("res://native_web.gd")
const UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AlderwickCore/1.0"
const MAX_BYTES = 4000000
const MAX_TEXT = 8000
const TIMEOUT_MS = 20000
const MAX_REDIRECTS = 4

# ---------- address safety ----------
static func blocked_reason(host):
	var h = host.to_lower().trim_prefix("[").trim_suffix("]")
	if OS.get_environment("ALDERWICK_ALLOW_LOCAL_FETCH")=="1": return ""   # automated tests only
	if h=="" : return "no host"
	if h=="localhost" or h.ends_with(".localhost") or h.ends_with(".local") or h.ends_with(".internal") or h.ends_with(".lan") or h.ends_with(".home") or h.ends_with(".intranet"):
		return "a local network name"
	if h in ["metadata","metadata.google.internal","instance-data"]: return "a cloud metadata address"
	if h.is_valid_int() or h.begins_with("0x"): return "a numeric address in disguise"
	if h.is_valid_ip_address(): return ip_reason(h)
	if not h.contains("."): return "a single-label (intranet) name"
	return ""

static func ip_reason(ip):
	if ip.contains(":"):
		var v = ip.to_lower()
		if v=="::1" or v=="::": return "this computer"
		if v.begins_with("fc") or v.begins_with("fd"): return "a private network (ULA)"
		if v.begins_with("fe8") or v.begins_with("fe9") or v.begins_with("fea") or v.begins_with("feb"): return "a link-local address"
		if v.begins_with("ff"): return "a multicast address"
		if v.begins_with("::ffff:") and v.substr(7).contains("."): return ip_reason(v.substr(7))
		var first = v.get_slice(":",0)
		if first=="" or first.hex_to_int()<0x2000 or first.hex_to_int()>0x3fff:
			return "an address outside global IPv6 unicast"
		if first.hex_to_int()==0x2002: return "an IPv6 transition address"
		return ""
	var o = ip.split(".")
	if o.size()!=4: return "a malformed address"
	var a = int(o[0])
	var b = int(o[1])
	if a==127: return "this computer"
	if a==0: return "an unspecified address"
	if a==10 or (a==172 and b>=16 and b<=31) or (a==192 and b==168): return "your private network"
	if a==169 and b==254: return "a link-local / cloud metadata address"
	if a==100 and b>=64 and b<=127: return "a carrier-grade NAT address"
	if a==192 and b==0 and int(o[2])==0: return "a reserved address"
	if a==198 and (b==18 or b==19): return "a benchmark network address"
	if a>=224: return "a multicast or reserved address"
	return ""

static func parse_url(url):
	var m = RegEx.create_from_string("^(https?)://([^/:?#]+|\\[[^\\]]+\\])(?::(\\d+))?([^#]*)").search(url.strip_edges())
	if m==null: return {}
	var scheme = m.get_string(1).to_lower()
	var p = m.get_string(3)
	var path = m.get_string(4)
	if path=="" or path.begins_with("?"): path = "/"+path
	return {"tls":scheme=="https","host":m.get_string(2).trim_prefix("[").trim_suffix("]"),"port":int(p) if p!="" else (443 if scheme=="https" else 80),"path":path,"scheme":scheme}

# ---------- text extraction ----------
static func html_title(html):
	var m = RegEx.create_from_string("(?is)<title[^>]*>(.*?)</title>").search(html)
	return decode(m.get_string(1)).strip_edges() if m else ""

static func html_to_text(html):
	var s = RegEx.create_from_string("(?is)<(script|style|noscript|svg|head)[^>]*>.*?</\\1>").sub(html,"",true)
	s = RegEx.create_from_string("(?i)<(br|/p|/div|/li|/h[1-6]|/tr|/section|/article)[^>]*>").sub(s,"\n",true)
	s = RegEx.create_from_string("(?s)<[^>]+>").sub(s," ",true)
	s = decode(s)
	s = RegEx.create_from_string("[ \\t\\r\\f]+").sub(s," ",true)
	s = RegEx.create_from_string("\\n\\s*\\n+").sub(s,"\n\n",true)
	return s.strip_edges()

static func decode(s):
	s = s.replace("&nbsp;"," ").replace("&amp;","&").replace("&lt;","<").replace("&gt;",">").replace("&quot;","\"").replace("&#39;","'").replace("&#x27;","'").replace("&apos;","'")
	var re = RegEx.create_from_string("&#(x?)([0-9a-fA-F]+);")
	for m in re.search_all(s):
		var code = m.get_string(2).hex_to_int() if m.get_string(1)!="" else int(m.get_string(2))
		s = s.replace(m.get_string(0),String.chr(code) if code>0 and code<0x110000 else "")
	return s

# ---------- one HTTP GET/POST, pinned to a checked address ----------
class Fetch:
	var done = false
	var result = ""            # text for the model
	var ok = false
	var status = 0
	var body = PackedByteArray()
	var ctype = ""
	var url = ""
	var method = HTTPClient.METHOD_GET
	var form = ""
	var redirects = 0
	var client = HTTPClient.new()
	var u = {}
	var sent = false
	var started = 0
	var location = ""
	var options = {}
	var headers = {}           # response headers, lower-case names

	func _init(target,post_form="",request_options={}):
		url = target
		form = post_form
		options = request_options
		method = request_options.get("method",HTTPClient.METHOD_POST if post_form!="" else HTTPClient.METHOD_GET)
		begin()

	func finish(text,good=false):
		done = true
		ok = good
		result = text
		client.close()

	func begin():
		started = Time.get_ticks_msec()
		sent = false
		body = PackedByteArray()
		u = Web.parse_url(url)
		if u.is_empty():
			finish("That is not a web address (it must start with http:// or https://).")
			return
		# Only code for a service the player set up on this computer asks for loopback, and only the literal address.
		var local = options.get("loopback",false) and u.host=="127.0.0.1"
		var why = "" if local else Web.blocked_reason(u.host)
		if why!="":
			finish("Blocked: %s is %s. Web tools only reach the public internet." % [u.host,why])
			return
		var ip = u.host
		if not u.host.is_valid_ip_address():
			var addrs = IP.resolve_hostname_addresses(u.host)
			if addrs.is_empty():
				finish("Could not find %s (DNS lookup failed)." % u.host)
				return
			for a in addrs:
				var bad = "" if OS.get_environment("ALDERWICK_ALLOW_LOCAL_FETCH")=="1" else Web.ip_reason(a)
				if bad!="":
					finish("Blocked: %s points at %s (%s). Web tools only reach the public internet." % [u.host,a,bad])
					return
			ip = addrs[0]
		var tls = TLSOptions.client(null,u.host) if u.tls else null
		if client.connect_to_host(ip,u.port,tls)!=OK: finish("Could not connect to "+u.host)

	func step():
		if done: return
		if Time.get_ticks_msec()-started>int(options.get("timeout",Web.TIMEOUT_MS)):
			finish("Timed out loading "+u.host)
			return
		client.poll()
		match client.get_status():
			HTTPClient.STATUS_CANT_CONNECT,HTTPClient.STATUS_CONNECTION_ERROR,HTTPClient.STATUS_CANT_RESOLVE:
				finish("Could not connect to "+u.host)
			HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
				finish("Secure connection to %s failed (certificate did not match)." % u.host)
			HTTPClient.STATUS_CONNECTED:
				if not sent:
					sent = true
					var h = ["Host: "+u.host,"User-Agent: "+Web.UA,"Accept: "+str(options.get("accept","text/html,text/plain,application/json;q=0.9,*/*;q=0.5")),"Accept-Language: en"]
					if form!="" or options.has("raw"): h.append("Content-Type: "+str(options.get("content_type","application/x-www-form-urlencoded")))
					h.append_array(options.get("headers",[]))
					# "raw" is a binary body, which text would corrupt.
					var failed = client.request_raw(method,u.path,h,options.raw) if options.has("raw") else client.request(method,u.path,h,form)
					if failed!=OK: finish("Could not send the request.")
				elif client.has_response(): wrap_up()
			HTTPClient.STATUS_BODY:
				var chunk = client.read_response_body_chunk()
				var limit = int(options.get("limit",Web.MAX_BYTES))
				if body.size()+chunk.size()>limit:
					if options.has("limit"):
						finish("The connector response exceeded its size limit.")
						return
					body.append_array(chunk.slice(0,Web.MAX_BYTES-body.size()))
					wrap_up()
					return
				body.append_array(chunk)
				if options.has("until") and options.until.call(body): wrap_up()
			HTTPClient.STATUS_DISCONNECTED:
				if sent: wrap_up()
				else: finish("Could not connect to "+u.host)

	func wrap_up():
		if done: return
		status = client.get_response_code()
		var hdr = client.get_response_headers_as_dictionary()
		for k in hdr:
			headers[k.to_lower()] = str(hdr[k])
			if k.to_lower()=="content-type": ctype = str(hdr[k]).to_lower()
			if k.to_lower()=="location": location = str(hdr[k])
		client.close()
		if status in [301,302,303,307,308] and location!="":
			if not options.get("redirects",true):
				finish("The connector returned a redirect. Update its saved endpoint.")
				return
			redirects += 1
			if redirects>Web.MAX_REDIRECTS:
				finish("Too many redirects.")
				return
			if not location.begins_with("http"):
				var default_port = 443 if u.tls else 80
				var hostport = u.host+(":"+str(u.port) if u.port!=default_port else "")
				location = "%s://%s%s" % [u.scheme,hostport,location if location.begins_with("/") else "/"+location]
			url = location
			if status==303:
				method = HTTPClient.METHOD_GET
				form = ""
			client = HTTPClient.new()
			begin()
			return
		done = true
		ok = status>=200 and status<300
		result = ""

# ---------- the two tools ----------
class FetchTool:
	var done = false
	var result = ""
	var f
	func _init(url):
		f = Fetch.new(url)
	func step():
		if done: return
		f.step()
		if not f.done: return
		done = true
		if f.result!="":
			result = f.result
			return
		if not f.ok:
			result = "The page answered HTTP %d." % f.status
			return
		var text = f.body.get_string_from_utf8()
		if f.ctype.contains("html") or text.strip_edges().begins_with("<"):
			var title = Web.html_title(text)
			result = ("Title: "+title+"\n" if title!="" else "")+"URL: "+f.url+"\n\n"+Web.html_to_text(text).left(Web.MAX_TEXT)
		elif f.ctype.contains("json") or f.ctype.contains("text") or f.ctype=="":
			result = "URL: "+f.url+"\n\n"+text.left(Web.MAX_TEXT)
		else:
			result = "That address returned %s, which is not text." % f.ctype

class SearchTool:
	var done = false
	var result = ""
	var query = ""
	var f
	var engine = "mojeek"
	func _init(q):
		query = q
		var base = OS.get_environment("ALDERWICK_SEARCH_URL")   # tests point this at a local page
		f = Fetch.new((base if base!="" else "https://www.mojeek.com/search")+"?q="+q.uri_encode())
	func step():
		if done: return
		f.step()
		if not f.done: return
		var hits = []
		if f.ok:
			var html = f.body.get_string_from_utf8()
			hits = Web.parse_mojeek(html) if engine=="mojeek" else Web.parse_ddg(html)
		if hits.is_empty() and engine=="mojeek" and OS.get_environment("ALDERWICK_SEARCH_URL")=="":
			engine = "duckduckgo"
			f = Fetch.new("https://html.duckduckgo.com/html/","q="+query.uri_encode())
			return
		done = true
		if hits.is_empty():
			result = "No results for \"%s\"%s." % [query,"" if f.ok else " (search engine answered HTTP %d)" % f.status]
			return
		var out = ["Search results for \"%s\" (%s):" % [query,engine]]
		for i in hits.size():
			out.append("%d. %s\n   %s\n   %s" % [i+1,hits[i].title,hits[i].url,hits[i].snippet])
		result = "\n".join(out)

static func parse_mojeek(html):
	var out = []
	var re = RegEx.create_from_string("(?is)<a[^>]*class=\"title\"[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>")
	for m in re.search_all(html):
		if out.size()>=8: break
		var url = decode(m.get_string(1))
		var title = html_to_text(m.get_string(2))
		if not url.begins_with("http") or title=="": continue
		var tail = html.substr(m.get_start(),3000)
		var sm = RegEx.create_from_string("(?is)<p[^>]*class=\"s\"[^>]*>(.*?)</p>").search(tail)
		out.append({"title":title,"url":url,"snippet":html_to_text(sm.get_string(1)).left(240) if sm else ""})
	return out

static func parse_ddg(html):
	var out = []
	var re = RegEx.create_from_string("(?is)<a[^>]*class=\"result__a\"[^>]*href=\"([^\"]+)\"[^>]*>(.*?)</a>")
	for m in re.search_all(html):
		if out.size()>=8: break
		var href = decode(m.get_string(1))
		var real = RegEx.create_from_string("uddg=([^&]+)").search(href)
		var url = real.get_string(1).uri_decode() if real else href
		if url.begins_with("//"): url = "https:"+url
		out.append({"title":html_to_text(m.get_string(2)),"url":url,"snippet":""})
	return out
