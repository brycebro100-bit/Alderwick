extends "res://modules/screens/screen.gd"
## Files saved from message channels. Alderwick never opens them; the player can copy one to a resident.

var index = 0
var pick = {}   # the file being copied

func keys(): return [KEY_UP,KEY_DOWN,KEY_C,KEY_X]

func open(text=""):
	index = 0
	return super(text)

func copy():
	var rows = starnet.media_files()
	var body = "No files have been saved from channels."
	if not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		var lines = PackedStringArray()
		# The selected file is first, so the one an action touches is always in view.
		for i in rows.size():
			var row = rows[(index+i)%rows.size()]
			lines.append("%s %s · %d KB · from %s" % ["›" if i==0 else " ",row.file,row.bytes/1024+1,row.connector])
		body = "\n".join(lines)+"\n\nFiles from other people are not checked for malware. Alderwick never opens or runs them."
	return {"title":"Files from channels","subtitle":"%d saved" % rows.size(),"body":with_note(body),"hint":"↑ / ↓   Select     C   Copy to a resident     X   Delete     Esc   Close"}

func key(code):
	var rows = starnet.media_files()
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		note = ""
		index = step(index,code,rows.size())
		return
	if rows.is_empty(): return
	var row = rows[clampi(index,0,rows.size()-1)]
	if code==KEY_C:
		pick = row
		ask("Which resident gets %s? Type a name, then press Enter" % row.file,"")
	elif removing!="media-"+row.file:
		removing = "media-"+row.file
		note = "Press X again to delete this file."
	else:
		removing = null
		var problem = starnet.delete_media(row.connector,row.file)
		note = "Deleted." if problem=="" else problem

func entry(text,_tag):
	var problem = starnet.copy_media(pick.connector,pick.file,text.strip_edges())
	var chosen = index
	open("Copied into that resident's files." if problem=="" else problem)
	index = chosen
