extends "res://modules/screens/screen.gd"
## Everything the player has to opt into, one switchable row each. A new capability is one more row in rows();
## a row's action returns the note to show.

const KIND_NAMES = {"shell":"Shell commands","mcp":"MCP tools","api":"Web API requests","images":"Image service","read":"Read-only data",
	"browser":"Browser","desktop":"Desktop control","gmail":"Gmail","speech":"Speech files"}

var pick = null   # id of the selected row
var start_over_armed = false

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_F]

func open(text=""):
	pick = null
	return super(text)

func feature(id,name,on,detail,action=null,verb=""):
	return {"id":id,"name":name,"on":on,"detail":detail,"action":action,"verb":verb if verb!="" else ("Turn off" if on else "Turn on")}

func rows():
	var planner = starnet.quest_refresh
	var found_rows = [
		feature("webhooks","Webhooks",starnet.ai.webhooks=="on","Other programs on this PC can start scheduled workflows.",starnet.toggle_webhooks),
		feature("read_aloud","Read aloud",starnet.ai.read_aloud=="on","A Windows voice reads finished replies.",starnet.toggle_read_aloud),
		feature("night_shift","Night shift",starnet.night_shift.ready and starnet.night_shift.state.on,("Drafts only · up to %d jobs a day · within your model budget. Turn off to stop." % starnet.night_shift.CAP if starnet.night_shift.ready else "Its saved settings could not be read."),starnet.night_shift.toggle.bind(starnet) if starnet.night_shift.ready else null,"Stop" if starnet.night_shift.state.on else "Turn on"),
		feature("planner","Town planner",planner.ready and planner.state.on,"Suggests quests; each look spends from your model budget." if planner.ready else "Its saved state could not be read.",
			starnet.toggle_auto_quests if planner.ready else null)]
	if not starnet.connectors.readable:
		found_rows.append(feature("connectors","Connectors",false,"The connector settings could not be read."))
	else:
		var found = starnet.connectors.summaries()
		var kinds = ["shell","mcp","api","images","read"]
		for row in found:
			if not starnet.Channels.KINDS.has(row.kind) and row.kind not in kinds: kinds.append(row.kind)
		for kind in kinds:
			var title = KIND_NAMES.get(kind,str(kind).capitalize())
			var matching = found.filter(func(row): return row.kind==kind)
			if matching.is_empty(): found_rows.append(feature("kind-"+kind,title,false,"None added."))
			for row in matching: found_rows.append(connector_feature(row,title))
		var channels = found.filter(func(row): return starnet.Channels.KINDS.has(row.kind))
		if channels.is_empty(): found_rows.append(feature("channels","Message channels",false,"None added."))
		for row in channels:
			found_rows.append(connector_feature(row,starnet.Channels.platform(row.kind)+" channel"))
			if row.has("autoSend"):
				found_rows.append(feature("auto-"+row.id,"Replies by itself · "+row.name,row.enabled,"Up to %d an hour without asking you.%s" % [row.autoSend,"" if row.enabled else " Channel is off."],
					stop_channel_flag.bind(row.id,"auto_send"),"Turn off"))
			if row.get("live",false):
				found_rows.append(feature("live-"+row.id,"Live checking · "+row.name,row.enabled,"Reads the channel every few seconds."+("" if row.enabled else " Channel is off."),
					stop_channel_flag.bind(row.id,"live"),"Turn off"))
	# While remote access is on, its connection details come first so they are on screen.
	var access = access_rows()
	if starnet.remote.running(): found_rows = access+found_rows
	else: found_rows.append_array(access)
	var loops = starnet.wall_schedules.items.filter(func(item): return item.has("loop"))
	if loops.is_empty(): found_rows.append(feature("loops","Loops",false,"None scheduled."))
	for item in loops:
		var over = item.loop.get("over","")
		var detail = "Round %d of %d, $%.2f of $%.2f spent." % [int(item.loop.runs),int(item.loop.max),item.loop.spent,item.loop.usd]
		found_rows.append(feature("loop-%d" % int(item.id),"Loop · "+str(item.name),over=="" and not item.paused,detail+(" Ended: "+over if over!="" else ""),
			toggle_loop.bind(int(item.id),item.paused) if over=="" else null,"Resume" if item.paused else "Pause"))
	return found_rows

## Remote access, dictation, files from channels and connector sign-in.
func access_rows():
	var remote = starnet.remote
	var found_rows = [feature("setup_guide","Setup guide",starnet.guide.done(),"Name, AI, a few questions, a job for each resident and a first task. Safe to run again.",open_guide,"Open guide"),
		feature("start_over","Start over",false,"Saves a backup, then clears the town at the next start and runs the guide again. Keys and spending history stay.",start_over,"Start over"),
		feature("remote","Remote access",remote.running(),"Anyone with the token who can reach it can start tasks and approve actions.",remote.toggle),
		feature("remote_network","Remote access on your network",remote.network,"Off: this PC only. Change it while remote access is off.",remote.toggle_network,"This PC only" if remote.network else "Use network")]
	found_rows.append(feature("remote_anywhere","Remote access from anywhere (Tailscale)",remote.anywhere,"Needs Tailscale on this PC and on your phone, signed in to the same account. Only your own devices can connect. Change it while remote access is off.",remote.toggle_anywhere,"Stop using Tailscale" if remote.anywhere else "Use Tailscale"))
	found_rows.append(feature("phone","Phone link (QR code)",remote.phone_link()!="","Scan it with your phone's camera. The code holds the token, so show it only to yourself.",town.screens.phone.open,"Show QR code"))
	# The token and certificate fingerprint must be readable in full, so each long one gets its own rows.
	for line in remote.details():
		var half = 60
		for start in range(0,line.length(),half):
			found_rows.append(feature("remote-info-%d" % found_rows.size(),"Connect with" if start==0 else "…",true,line.substr(start,half)))
	found_rows.append(feature("dictation","Dictation",starnet.ai.get("dictation","")=="on","Hold F9 in a text box. The words go into the box for you to send.",starnet.dictation.toggle))
	var saved = starnet.media_files().size()
	found_rows.append(feature("media","Files from channels",saved>0,"%d saved. Residents get one only when you copy it." % saved,town.screens.media.open if saved>0 else null,"Open"))
	if not starnet.connectors.readable: return found_rows
	for row in starnet.connectors.summaries():
		if not row.get("oauth",false): continue
		var done = starnet.signed_in(row.id)
		found_rows.append(feature("signin-"+row.id,"Sign-in · "+row.name,done,"Signed in." if done else "Not signed in.",starnet.start_sign_in.bind(row.id),"Sign in again" if done else "Sign in"))
	var status = starnet.sign_in_status()
	if not status.is_empty():
		var waiting = status.state=="waiting"
		found_rows.append(feature("signin-status","Sign-in progress",waiting,str(status.message)+(" At "+str(status.server) if waiting else ""),starnet.open_sign_in if waiting else null,"Open browser"))
		if waiting: found_rows.append(feature("signin-cancel","Stop signing in",true,"Closes the waiting sign-in.",starnet.cancel_sign_in,"Cancel"))
	return found_rows

func connector_feature(row,title):
	return feature("connector-"+row.id,title+" · "+row.name,row.enabled,"For "+", ".join(PackedStringArray(row.residents))+".",
		func():
			var problem = starnet.connectors.set_enabled(row.id,not row.enabled)
			return problem if problem!="" else ("Connector disabled." if row.enabled else "Connector enabled."))

## Removes one automatic behaviour from a saved channel. Importing its file again is the only way to turn it back on.
func stop_channel_flag(id,flag):
	if not starnet.connectors.items.has(id): return "Unknown connector."
	var updated = starnet.connectors.items.duplicate()
	updated[id] = updated[id].duplicate()
	updated[id].erase(flag)
	var problem = starnet.connectors.save(updated)
	if problem!="": return problem
	if flag=="auto_send":
		for item in starnet.drafts.items.duplicate():
			if item.connector==id and item.get("auto",false): starnet.drafts.update(item.id,{"auto":false})
	return "Turned off. Import the connector file again to turn it back on."

func toggle_loop(id,paused):
	starnet.toggle_schedule({"id":"wall-%d" % id,"paused":paused})
	return starnet.routine_edit_note

func open_guide():
	town.open_setup()
	return ""

func start_over():
	if not start_over_armed:
		start_over_armed = true
		return "This saves a backup of your town, then clears it the next time Alderwick starts: the town, factory, dashboard, memories, skills, second brain and jobs. Your keys, connectors, spending history, the residents' work files and their rewind points stay. Choose Start over again to confirm."
	start_over_armed = false
	return "Close and reopen Alderwick to start over. A backup is saved first, and the setup guide runs again." if starnet.guide.request_fresh() else "It could not be requested."

## Runs the action of the row with this id.
func toggle(id):
	for row in rows():
		if row.id==id and row.action!=null:
			note = str(row.action.call())
			return

## A click on a row selects it; a click on its button also runs it.
func choose(id,run):
	pick = id
	note = ""
	if run: toggle(id)

func selected(found):
	if found.is_empty(): return -1
	if pick==null: return 0
	return found.map(func(row): return row.id).find(pick)

func key(code):
	if code==KEY_F:
		town.reader_body.hide()
		town.reader_body.clear()
		return
	var found = rows()
	var index = selected(found)
	if code in [KEY_UP,KEY_DOWN]:
		note = ""
		start_over_armed = false
		if not found.is_empty(): pick = found[clampi(index+(-1 if code==KEY_UP else 1),0,found.size()-1)].id
	elif index>=0:
		pick = found[index].id
		toggle(pick)

func copy():
	var found = rows()
	return {"title":"Features","subtitle":"%d of %d on · nothing here is needed to play" % [found.filter(func(row): return row.on).size(),found.size()],
		"body":"","rows":found,"hint":"↑ / ↓   Select     Enter   Switch selected     Esc   Close"}

func draw_rows(r,found,top,bottom):
	var t = town
	if note!="":
		t.label(r.position.x+30,top+t.fs(14),note,t.fs(14),"ffc65e",null,r.size.x-60)
	top += t.fs(14)+14
	# Wide enough for the longest verb on any row.
	var button_width = found.reduce(func(widest,row): return maxf(widest,t.bold.get_string_size(row.verb,HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(14)).x),0.0)+30
	var room = r.size.x-40-button_width-110
	var max_lines = 1
	for row in found: max_lines = maxi(max_lines,t.wrapped_lines(row.detail,room,t.fs(13)).size())
	var row_height = t.fs(15)+max_lines*(t.fs(13)+4)+20
	var fit = maxi(1,int((bottom-top)/row_height))
	var index = selected(found)
	var first = clampi(index-fit+1,0,maxi(0,found.size()-fit))
	for i in range(first,mini(first+fit,found.size())):
		var row = found[i]
		var box = Rect2(r.position.x+20,top+(i-first)*row_height,r.size.x-40,row_height-4)
		t.panel(box,"16303b" if i==index or t.hover=="pick:"+row.id else "10232d",6,"5ef2ff" if i==index else "")
		t.tag(box,"pick:"+row.id)
		t.label(box.position.x+12,box.position.y+box.size.y/2+t.fs(15)*0.35,"ON" if row.on else "OFF",t.fs(15),"6dffb0" if row.on else t.MUTED,t.bold)
		t.label(box.position.x+76,box.position.y+t.fs(15)+5,row.name,t.fs(15),t.INK,t.bold,room)
		var detail_lines = t.wrapped_lines(row.detail,room,t.fs(13))
		for line_index in detail_lines.size():
			t.label(box.position.x+76,box.position.y+t.fs(15)+t.fs(13)+11+line_index*(t.fs(13)+4),detail_lines[line_index],t.fs(13),t.MUTED,t.sans,room)
		if row.action!=null: t.button_bar([[row.verb,"toggle:"+row.id]],box.end.x-button_width,box.position.y+(box.size.y-t.fs(14)-14)/2,button_width)
	if found.size()>fit:
		t.label(r.position.x+30,bottom+t.fs(12)-2,"Rows %d–%d of %d" % [first+1,mini(first+fit,found.size()),found.size()],t.fs(12),t.MUTED,t.mono)
