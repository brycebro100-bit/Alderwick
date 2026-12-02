extends RefCounted

# Completed mutations are replayable within this server session for ten minutes.
const WINDOW_MS = 600000
const CAPACITY = 2048
var entries = {}

func execute(headers,scope,body,action):
	if not headers.has("idempotency-key"): return action.call()
	var key = headers["idempotency-key"]
	if not RegEx.create_from_string("^[!-~]{1,128}\\z").search(key):
		return ["400 Bad Request",JSON.stringify({"error":"Invalid Idempotency-Key."})]
	var now = Time.get_ticks_msec()
	for slot in entries.keys():
		if entries[slot].expires<=now: entries.erase(slot)
	var slot = JSON.stringify([scope,key]).sha256_text()
	var hash_context = HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	if not body.is_empty(): hash_context.update(body)
	var digest = hash_context.finish()
	if entries.has(slot):
		if entries[slot].digest!=digest: return ["409 Conflict",JSON.stringify({"error":"Idempotency-Key already used with another body."})]
		return entries[slot].reply
	if entries.size()>=CAPACITY: return ["429 Too Many Requests",JSON.stringify({"error":"Retry later."})]
	var reply = action.call()
	if reply[0].begins_with("2"):
		entries[slot] = {"expires":now+WINDOW_MS,"digest":digest,"reply":reply}
	return reply
