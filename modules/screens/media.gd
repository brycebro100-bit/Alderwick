extends "res://modules/screens/screen.gd"
## Files saved from message channels. Alderwick never opens them; the player can copy one to a resident.

var index = 0
var pick = {}   # the file being copied
var query = ""

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_S,KEY_C,KEY_X]

func open(text=""):
	index = 0
	query = ""
	pick = {}
	return super(text)

func rows():
	var all = starnet.media_files()
	if query=="": return all
	var needle = query.to_lower()
	return all.filter(func(row):
		var size = int(row.get("bytes",0))
		var searchable = "%s %s %s %d %d kb %d bytes" % [str(row.get("file","")),str(row.get("connector","")),str(row.get("name","")),size,int(ceil(size/1024.0)),size]
		return searchable.to_lower().contains(needle))

func copy():
	var found = rows()
	var body = "No files have been saved from channels."
	if found.is_empty() and query!="": body = "No saved files match ‘%s’. Press C to clear the search." % query
	if not found.is_empty():
		index = clampi(index,0,found.size()-1)
		var lines = PackedStringArray()
		# The selected file is first, so the one an action touches is always in view.
		for i in found.size():
			var row = found[(index+i)%found.size()]
			lines.append("%s %s · %d KB · from %s" % ["›" if i==0 else " ",row.file,row.bytes/1024+1,row.connector])
		body = "\n".join(lines)+"\n\nFiles from other people are not checked for malware. Alderwick never opens or runs them."
	var subtitle = "%d shown · %d saved" % [found.size(),starnet.media_files().size()]
	if query!="": subtitle += " · Search: "+query
	return {"title":"Files from channels","subtitle":subtitle,"body":with_note(body),"hint":"↑ / ↓   Select     Enter   Copy to a resident     S   Search     C   Clear     X   Delete     Esc   Close"}

func key(code):
	var found = rows()
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		note = ""
		index = step(index,code,found.size())
		return
	if code==KEY_S:
		ask("Search saved files by filename, connector, or size (bytes or KB). Leave blank to show all.",query,"search")
		return
	if code==KEY_C:
		query = ""
		index = 0
		removing = null
		note = "Search cleared."
		return
	if found.is_empty(): return
	var row = found[clampi(index,0,found.size()-1)]
	if code in [KEY_ENTER,KEY_KP_ENTER]:
		pick = row
		ask("Which resident gets %s? Type a name, then press Enter" % row.file,"")
	elif code==KEY_X and removing!="media-"+row.connector+"-"+row.file:
		removing = "media-"+row.connector+"-"+row.file
		note = "Press X again to delete this file."
	elif code==KEY_X:
		removing = null
		var problem = starnet.delete_media(row.connector,row.file)
		note = "Deleted." if problem=="" else problem
		index = clampi(index,0,maxi(0,rows().size()-1))

func entry(text,tag):
	if tag=="search":
		query = text.strip_edges()
		index = 0
		removing = null
		note = "%d matching file%s." % [rows().size(),"" if rows().size()==1 else "s"] if query!="" else "Showing all saved files."
		return
	var problem = starnet.copy_media(pick.connector,pick.file,text.strip_edges())
	note = "Copied into that resident's files." if problem=="" else problem
	pick = {}
