extends "res://modules/screens/screen.gd"
## Messages collected from watched channels, and reply drafts waiting to be sent.

var index = 0
var displayed = {}   # {draft} or {row, resident}: what Enter and X act on

func keys(): return [KEY_UP,KEY_DOWN,KEY_R,KEY_X,KEY_ENTER,KEY_KP_ENTER]

func open(text=""):
	starnet.replies.note = ""
	index = 0
	displayed = {}
	return super(text)

func entries():
	return starnet.drafts.visible(starnet.connectors)+starnet.inbox.visible(starnet.connectors)

func list_entries(): return entries().map(func(row): return str(row.get("title",row.get("author",row.get("name","Message"))))+(" · "+str(row.get("timestamp","")).replace("T"," ").left(16) if row.has("timestamp") else ""))
func list_index(): return index
func list_select(value):
	index = clampi(value,0,maxi(0,entries().size()-1))
	displayed = {}
	removing = null
	note = ""
	starnet.replies.note = ""

func copy():
	var rows = entries()
	var heading = ""
	var meta = ""
	var body = "No messages collected yet."
	var hint = "R   Check watched channels     Esc   Close"
	var subtitle = starnet.inbox.notice
	if not starnet.inbox.readable: body = "The saved inbox could not be read."
	displayed = {}
	if not rows.is_empty():
		index = clampi(index,0,rows.size()-1)
		var row = rows[index]
		if row.has("status"):
			var entry = starnet.connectors.items[row.connector]
			displayed = {"draft":row.id}
			subtitle = "%s draft · %d of %d" % [entry.name,index+1,rows.size()]
			var state = {"waiting":"Waiting to be written","writing":"Being written","ready":"Ready for review","sending":"Sending","failed":"Not sent"}[row.status]
			heading = str(row.title)
			meta = "%s · by %s · To %s %s" % [state,row.resident,"everyone in the Signal group" if starnet.Channels.is_group(entry) else starnet.Channels.platform(entry.kind),entry.channel_id]
			body = (row.note+"\n\n" if row.note!="" else "")+row.text
			hint = "↑ / ↓   Browse     X   Discard     R   Check channels     Esc   Close"
			if row.status=="ready": hint = "↑ / ↓   Browse     Enter   Send exactly this     X   Discard     Esc   Close"
		else:
			var assigned = starnet.inbox_resident(row)
			displayed = {"row":row,"resident":assigned}
			subtitle = "%s · %d of %d" % [row.name,index+1,rows.size()]
			var from = row.author
			if row.get("sender","") not in ["",row.author]: from += " (sender ID %s)" % row.sender
			heading = str(row.get("title",row.name))
			meta = "%s · %s" % [from,row.timestamp]
			body = row.text
			hint = "↑ / ↓   Browse     R   Check channels     Esc   Close"
			if assigned>=-1:
				body += "\n\nSummarizing shares this text with the configured model for %s." % starnet.name_of(assigned)
				hint = "↑ / ↓   Browse     Enter   Summarize     R   Check channels     Esc   Close"
	var display_body = body
	if not rows.is_empty():
		if rows[index].has("status"):
			var row = rows[index]
			var entry = starnet.connectors.items[row.connector]
			var state = {"waiting":"Waiting to be written","writing":"Being written","ready":"Ready for review","sending":"Sending","failed":"Not sent"}[row.status]
			body = "%s · by %s\n%s%s\nTo %s %s\n\n%s" % [row.title,row.resident,state,": "+row.note if row.note!="" else "", "everyone in the Signal group" if starnet.Channels.is_group(entry) else starnet.Channels.platform(entry.kind),entry.channel_id,row.text]
		else: body = meta+"\n\n"+body
	var shown = note if note!="" else starnet.replies.note
	if shown!="":
		body = shown+"\n\n"+body
		display_body = shown+"\n\n"+display_body
	return {"title":"Channel inbox","subtitle":subtitle,"heading":heading,"meta":meta,"body":body,"display_body":display_body,"hint":hint}

func key(code):
	match code:
		KEY_UP,KEY_DOWN:
			removing = null
			note = ""
			displayed = {}
			starnet.replies.note = ""
			index = step(index,code,entries().size())
		KEY_R:
			note = ""
			starnet.inbox.begin(starnet.connectors)
		KEY_X:
			if not displayed.has("draft"): return
			var mark = "draft-%d" % int(displayed.draft)
			if removing!=mark:
				removing = mark
				note = "Press X again to discard this draft."
			elif starnet.drafts.find(displayed.draft).get("status") in ["writing","sending"]:
				note = "Wait for this draft to finish first."
			else:
				removing = null
				note = "Draft discarded." if starnet.drafts.discard(displayed.draft) else "Could not discard the draft."
		KEY_ENTER,KEY_KP_ENTER:
			if displayed.has("draft"):
				note = starnet.replies.send(displayed.draft)
				if note=="": note = "Sending…"
				starnet.replies.note = ""
			elif not displayed.is_empty():
				note = starnet.summarize_inbox(displayed.row,displayed.resident)
				if note=="": note = "Summary task started."
