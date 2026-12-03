extends "res://modules/screens/screen.gd"
## Local proposals have no channel or send action.
var index = 0
func keys(): return [KEY_UP,KEY_DOWN,KEY_K,KEY_X]
func open(text=""):
 index = 0
 return super(text)
func copy():
 var found = starnet.drafts.local_items
 index = clampi(index,0,maxi(0,found.size()-1))
 var body = "No night shift proposals yet."
 var subtitle = "%d saved" % found.size()
 if not found.is_empty():
  var row = found[index]
  body = "%s\n\n%s\n\n%s" % [row.title,row.text,"Kept" if row.kept else "Waiting for your review"]
  subtitle = "%d of %d · saved on this device" % [index+1,found.size()]
 return {"title":"Night shift proposals","subtitle":subtitle,"body":with_note(body),"hint":"↑ / ↓   Browse     K   Keep     X   Discard     Esc   Close"}
func key(code):
 var found = starnet.drafts.local_items
 if code in [KEY_UP,KEY_DOWN]:
  index = step(index,code,found.size())
  note = ""
 elif not found.is_empty() and code in [KEY_K,KEY_X]:
  var ok = starnet.drafts.update_local(found[index].id,code==KEY_K)
  note = ("Kept on this device." if code==KEY_K else "Discarded.") if ok else "Could not save your choice."
