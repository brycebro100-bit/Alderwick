extends RefCounted
## One approved image request to a player-configured OpenAI-style "images/generations" endpoint, or to the
## "images/edits" endpoint beside it with one picture from the resident's work folder.
## The new picture comes back inside the answer (b64_json) and is saved in the resident's work folder.

const Web = preload("res://native_web.gd")
const FOLDER = "images"
const KINDS = ["png","jpg","webp"]
const MAX_SOURCE = 4000000
const TYPES = {"png":"image/png","jpg":"image/jpeg","webp":"image/webp"}

## {id,prompt,name} when the request can be shown in full and saved safely, else empty.
static func parse_call(args):
	var prompt = args.get("prompt")
	var name = args.get("name")
	if not prompt is String or not name is String: return {}
	prompt = prompt.strip_edges()
	if prompt=="" or prompt.length()>600 or RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]").search(prompt): return {}
	if RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9_-]{0,59}\\z").search(name)==null: return {}
	return {"prompt":prompt,"name":name}

## parse_call plus the picture to change.
static func parse_edit(args):
	var call = parse_call(args)
	var source = args.get("source")
	if call.is_empty() or not source is String or source=="" or source.length()>100 or RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]").search(source): return {}
	call.source = source
	var mask = args.get("mask","")
	if not mask is String or mask.length()>100 or RegEx.create_from_string("[\\p{Cc}\\p{Cf}\\p{Zl}\\p{Zp}]").search(mask): return {}
	if mask!="": call.mask = mask
	return call

## The edits address that belongs to a saved generations address, or "".
static func edit_url(url):
	if not url.ends_with("/images/generations"): return ""
	return url.trim_suffix("generations")+"edits"

## {bytes,kind,hash} of a picture that can be uploaded, or {error}.
static func source_picture(path):
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null: return {"error":"No such picture in your work folder."}
	if file.get_length()>MAX_SOURCE: return {"error":"That picture is over 4 MB. Use a smaller one."}
	var bytes = file.get_buffer(file.get_length())
	var kind = extension(bytes)
	if kind=="": return {"error":"Only PNG, JPEG, and WebP pictures can be edited."}
	var hashing = HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(bytes)
	return {"bytes":bytes,"kind":kind,"hash":hashing.finish().hex_encode()}

## A multipart/form-data body. The file name is fixed, so a work-folder name never reaches a header.
static func multipart(boundary,fields,picture,mask={}):
	var body = PackedByteArray()
	for field in fields:
		body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"%s\"\r\n\r\n%s\r\n" % [boundary,field,fields[field]]).to_utf8_buffer())
	body.append_array(("--%s\r\nContent-Disposition: form-data; name=\"image\"; filename=\"image.%s\"\r\nContent-Type: %s\r\n\r\n" % [boundary,picture.kind,TYPES[picture.kind]]).to_utf8_buffer())
	body.append_array(picture.bytes)
	if not mask.is_empty():
		body.append_array(("\r\n--%s\r\nContent-Disposition: form-data; name=\"mask\"; filename=\"mask.png\"\r\nContent-Type: image/png\r\n\r\n" % boundary).to_utf8_buffer())
		body.append_array(mask.bytes)
	body.append_array(("\r\n--%s--\r\n" % boundary).to_utf8_buffer())
	return body

static func preview(request,entry,picture={},mask={}):
	if not picture.is_empty():
		var also = "" if mask.is_empty() else "Also sends the mask files/%s (%d bytes).\n" % [request.mask,mask.bytes.size()]
		return also+"Sends files/%s (%d bytes) to %s\nModel: %s\nPrompt: %s\nSaves files/%s/%s. The service may charge for it; Alderwick's budget does not count it." % [request.source,picture.bytes.size(),edit_url(entry.url),entry.model,request.prompt,FOLDER,request.name]
	return "Sends to %s\nModel: %s\nPrompt: %s\nSaves files/%s/%s. The service may charge for it; Alderwick's budget does not count it." % [entry.url,entry.model,request.prompt,FOLDER,request.name]

static func extension(bytes):
	if bytes.size()<12: return ""
	if bytes.slice(0,8)==PackedByteArray([137,80,78,71,13,10,26,10]): return "png"
	if bytes.slice(0,3)==PackedByteArray([255,216,255]): return "jpg"
	if bytes.slice(0,4).get_string_from_ascii()=="RIFF" and bytes.slice(8,12).get_string_from_ascii()=="WEBP": return "webp"
	return ""

var request
var entry
var path           # destination without its extension
var shown          # the same, as the resident sees it
var saved          # list that records the written file
var done = false
var result = ""

func _init(connector,call,folder,outputs,picture={},mask={}):
	entry = connector
	path = folder.path_join(call.name)
	shown = "files/%s/%s" % [FOLDER,call.name]
	saved = outputs
	if KINDS.any(func(kind): return FileAccess.file_exists(path+"."+kind)):
		done = true
		result = "A picture called %s already exists. Choose another name." % call.name
		return
	var headers = [] if entry.bearer=="" else ["Authorization: Bearer "+entry.bearer]
	var options = {"headers":headers,"content_type":"application/json","accept":"application/json","redirects":false,"limit":12582912,"timeout":180000}
	if picture.is_empty():
		request = Web.Fetch.new(entry.url,JSON.stringify({"model":entry.model,"prompt":call.prompt,"n":1}),options)
		return
	var boundary = "alderwick-"+Crypto.new().generate_random_bytes(16).hex_encode()
	# shortcut: Godot sends a request body in one blocking write, so the game pauses while a picture uploads.
	options.merge({"method":HTTPClient.METHOD_POST,"content_type":"multipart/form-data; boundary="+boundary,
		"raw":multipart(boundary,{"model":entry.model,"prompt":call.prompt},picture,mask)},true)
	request = Web.Fetch.new(edit_url(entry.url),"",options)

func step():
	if done: return
	request.step()
	if not request.done: return
	done = true
	if request.result!="":
		result = request.result+" The service may still have made and charged for a picture."
		return
	if not request.ok:
		var detail = request.body.get_string_from_utf8()
		if entry.bearer!="": detail = detail.replace(entry.bearer,"[redacted]")
		result = "The image service answered HTTP %d. %s" % [request.status,detail.left(400)]
		return
	var parsed = JSON.parse_string(request.body.get_string_from_utf8())
	var rows = parsed.get("data") if parsed is Dictionary else null
	var text = rows[0].get("b64_json") if rows is Array and not rows.is_empty() and rows[0] is Dictionary else null
	# Checked before decoding, which would print an engine error for other text.
	if not text is String or text.length()%4!=0 or RegEx.create_from_string("^[A-Za-z0-9+/]+={0,2}\\z").search(text)==null:
		result = "The image service returned no picture data. Alderwick needs an answer with data[0].b64_json."
		return
	var bytes = Marshalls.base64_to_raw(text)
	var kind = extension(bytes)
	if kind=="":
		result = "The returned data was not a PNG, JPEG, or WebP picture."
		return
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var file = FileAccess.open(path+"."+kind,FileAccess.WRITE)
	if file==null:
		result = "Could not save the picture."
		return
	file.store_buffer(bytes)
	var problem = file.get_error()
	file.close()
	if problem!=OK:
		result = "Could not finish saving the picture."
		return
	saved.append({"path":shown+"."+kind})
	result = "Saved %s.%s (%d bytes)." % [shown,kind,bytes.size()]

func cancel():
	if request: request.finish("Image request cancelled.")
