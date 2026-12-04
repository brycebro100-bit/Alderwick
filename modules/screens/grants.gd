extends "res://modules/screens/screen.gd"
## Standing approvals: the resident and tool pairs that no longer ask first.

var index = 0
var clear_armed = false

func keys(): return [KEY_UP,KEY_DOWN,KEY_X,KEY_C]

func rows(): return starnet.grants.entries

func open(text=""):
	index = 0
	clear_armed = false
	return super(text)

func key(code):
	var list = rows()
	if code in [KEY_UP,KEY_DOWN]:
		index = step(index,code,list.size())
		removing = null
		clear_armed = false
		note = ""
	elif code==KEY_X:
		clear_armed = false
		if list.is_empty(): note = "No standing approvals."
		elif removing==index:
			note = "Revoked." if starnet.grants.revoke(index) else "Could not save the change."
			removing = null
			index = clampi(index,0,maxi(0,rows().size()-1))
		else:
			removing = index
			note = "Press X again to revoke this approval."
	elif code==KEY_C:
		removing = null
		if list.is_empty(): note = "No standing approvals."
		elif clear_armed:
			note = "All approvals revoked." if starnet.grants.clear() else "Could not save the change."
			clear_armed = false
			index = 0
		else:
			clear_armed = true
			note = "Press C again to revoke all %d approvals." % list.size()

func copy():
	var list = rows()
	index = clampi(index,0,maxi(0,list.size()-1))
	var body = "Nothing is always allowed. Choose Always on an approval card to let a resident use one tool without asking."
	if not list.is_empty():
		var lines = []
		for i in list.size(): lines.append("%s %s uses %s" % [">" if i==index else " ",list[i].resident,list[i].tool])
		body = "\n".join(lines)
	if starnet.grants.error!="": body += "\n\n"+starnet.grants.error
	return {"title":"Approvals","subtitle":"%d standing approval%s" % [list.size(),"" if list.size()==1 else "s"],
		"body":with_note(body),"hint":"↑ / ↓   Select     X   Revoke selected (twice)     C   Revoke all (twice)     Esc   Close"}
