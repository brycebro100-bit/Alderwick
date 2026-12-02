extends RefCounted
## The text of a Word document, Excel workbook or Jupyter notebook. Formatting, pictures, charts, comments and
## formulas are dropped; a formula's last saved value is kept.

const KINDS = ["docx","xlsx","ipynb"]
const MAX_FILE = 4194304
# Parsing runs on the game's own thread, and a small archive can claim to unpack into gigabytes.
const MAX_ENTRY = 8388608
const MAX_TOTAL = 16777216
const MAX_SHEETS = 20
const MAX_ROWS = 5000
const MAX_CELLS = 256

## "docx", "xlsx" or "ipynb" when the file should be read as one, else "".
static func kind(path):
	var type = path.get_extension().to_lower()
	if type not in KINDS: return ""
	if type=="ipynb": return type
	var file = FileAccess.open(path,FileAccess.READ)
	# A text file that only carries the name is read as text.
	return type if file and file.get_buffer(2)==PackedByteArray([80,75]) else ""

## {text} or {error}. limit bounds the characters returned.
static func read(path,type,limit):
	var file = FileAccess.open(path,FileAccess.READ)
	if file==null: return {"error":"The document could not be opened."}
	if file.get_length()>MAX_FILE: return {"error":"That document is over 4 MB."}
	var bytes = file.get_buffer(file.get_length())
	if type=="ipynb": return notebook(bytes.get_string_from_utf8(),limit)
	var sizes = entry_sizes(bytes)
	if sizes.is_empty(): return {"error":"That is not a document Alderwick can open."}
	var wanted = ["word/document.xml"] if type=="docx" else ["xl/sharedStrings.xml"]
	var sheets = []
	if type=="xlsx":
		var pattern = RegEx.create_from_string("^xl/worksheets/sheet([0-9]{1,5})\\.xml\\z")
		for name in sizes:
			var found = pattern.search(name)
			if found: sheets.append([int(found.get_string(1)),name])
		sheets.sort_custom(func(a,b): return a[0]<b[0])
		sheets = sheets.slice(0,MAX_SHEETS).map(func(row): return row[1])
		wanted.append_array(sheets)
	var total = 0
	for name in wanted:
		var size = sizes.get(name,0)
		total += size
		if size>MAX_ENTRY or total>MAX_TOTAL: return {"error":"That document unpacks to more than Alderwick will read."}
	if type=="docx" and not sizes.has("word/document.xml") or type=="xlsx" and sheets.is_empty():
		return {"error":"That is not a document Alderwick can open."}
	var archive = ZIPReader.new()
	if archive.open(path)!=OK: return {"error":"The document could not be unpacked."}
	var text = ""
	if type=="docx": text = paragraphs(archive.read_file("word/document.xml"),limit)
	else:
		var shared = shared_strings(archive.read_file("xl/sharedStrings.xml")) if sizes.has("xl/sharedStrings.xml") else []
		for name in sheets:
			if text.length()>limit: break
			text += "[%s]\n%s\n" % [name.get_file().get_basename(),sheet(archive.read_file(name),shared,limit-text.length())]
	archive.close()
	return {"text":text}

## Each entry's declared unpacked size, from the archive's central directory. Empty when it cannot be trusted.
static func entry_sizes(bytes):
	var end = -1
	for at in range(bytes.size()-22,maxi(-1,bytes.size()-65558),-1):
		if bytes.decode_u32(at)==0x06054b50:
			end = at
			break
	if end<0: return {}
	var count = bytes.decode_u16(end+10)
	var length = bytes.decode_u32(end+12)
	var at = bytes.decode_u32(end+16)
	# Zip64 and data placed before the archive are refused rather than guessed at.
	if count==0xffff or at==0xffffffff or at+length!=end: return {}
	var sizes = {}
	for i in count:
		if at+46>end or bytes.decode_u32(at)!=0x02014b50: return {}
		var name_length = bytes.decode_u16(at+28)
		var name = bytes.slice(at+46,at+46+name_length).get_string_from_utf8()
		sizes[name] = maxi(sizes.get(name,0),bytes.decode_u32(at+24))
		at += 46+name_length+bytes.decode_u16(at+30)+bytes.decode_u16(at+32)
	return sizes

static func parser(data):
	var xml = XMLParser.new()
	return xml if not data.is_empty() and xml.open_buffer(data)==OK else null

static func paragraphs(data,limit):
	var xml = parser(data)
	if xml==null: return ""
	var parts = PackedStringArray()
	var length = 0
	var inside = false
	var empty_space = false
	while length<=limit and xml.read()==OK:
		var type = xml.get_node_type()
		var add = ""
		if type==XMLParser.NODE_ELEMENT:
			match xml.get_node_name():
				"w:t":
					inside = not xml.is_empty()
					# The parser drops text that is only spaces, so a preserved run starts out as one.
					empty_space = inside and xml.get_named_attribute_value_safe("xml:space")=="preserve"
				"w:tab":
					if not xml.has_attribute("w:val"): add = "\t"
				"w:br","w:cr": add = "\n"
				"w:p":
					if xml.is_empty(): add = "\n"
		elif type==XMLParser.NODE_TEXT and inside:
			add = xml.get_node_data()
			empty_space = false
		elif type==XMLParser.NODE_ELEMENT_END:
			if xml.get_node_name()=="w:t":
				if empty_space: add = " "
				inside = false
				empty_space = false
			elif xml.get_node_name()=="w:p": add = "\n"
		if add!="":
			parts.append(add)
			length += add.length()
	return "".join(parts)

static func shared_strings(data):
	var xml = parser(data)
	var strings = []
	if xml==null: return strings
	var current = ""
	var inside = false
	var phonetic = false
	while xml.read()==OK:
		var type = xml.get_node_type()
		if type==XMLParser.NODE_ELEMENT:
			match xml.get_node_name():
				"si":
					current = ""
					if xml.is_empty(): strings.append("")
				"t": inside = not xml.is_empty() and not phonetic
				"rPh": phonetic = not xml.is_empty()
		elif type==XMLParser.NODE_TEXT and inside: current += xml.get_node_data()
		elif type==XMLParser.NODE_ELEMENT_END:
			match xml.get_node_name():
				"si": strings.append(current)
				"t": inside = false
				"rPh": phonetic = false
	return strings

## One line per row: cell=value, tab separated.
static func sheet(data,shared,limit):
	var xml = parser(data)
	if xml==null: return ""
	var lines = PackedStringArray()
	var cells = PackedStringArray()
	var length = 0
	var cell = ""
	var type = ""
	var value = ""
	var inside = false
	while lines.size()<MAX_ROWS and length<=limit and xml.read()==OK:
		var node = xml.get_node_type()
		if node==XMLParser.NODE_ELEMENT:
			match xml.get_node_name():
				"c":
					cell = xml.get_named_attribute_value_safe("r")
					type = xml.get_named_attribute_value_safe("t")
					value = ""
				"v","t": inside = not xml.is_empty()
		elif node==XMLParser.NODE_TEXT and inside: value += xml.get_node_data()
		elif node==XMLParser.NODE_ELEMENT_END:
			match xml.get_node_name():
				"v","t": inside = false
				"c":
					if type=="s": value = shared[int(value)] if value.is_valid_int() and int(value)>=0 and int(value)<shared.size() else ""
					if value!="" and cells.size()<MAX_CELLS: cells.append(cell+"="+value)
				"row":
					if not cells.is_empty():
						lines.append("\t".join(cells))
						length += lines[-1].length()
						cells = PackedStringArray()
	return "\n".join(lines)

## Cell sources and text output.
static func notebook(text,limit):
	var parsed = JSON.new()
	if parsed.parse(text.trim_prefix("﻿"))!=OK or not parsed.data is Dictionary or not parsed.data.get("cells") is Array:
		return {"error":"That is not a notebook Alderwick can read."}
	var joined = func(value): return "".join(PackedStringArray(value.map(func(part): return str(part)))) if value is Array else str(value)
	var result = ""
	for cell in parsed.data.cells:
		if result.length()>limit: break
		if not cell is Dictionary: continue
		result += "[%s cell]\n%s\n" % [str(cell.get("cell_type","unknown")),joined.call(cell.get("source",""))]
		var outputs = cell.get("outputs")
		if not outputs is Array: continue
		for output in outputs:
			if not output is Dictionary: continue
			var shown = output.get("text")
			if shown==null and output.get("data") is Dictionary: shown = output.data.get("text/plain")
			if shown!=null: result += "[output]\n%s\n" % joined.call(shown).left(4000)
	return {"text":result}
