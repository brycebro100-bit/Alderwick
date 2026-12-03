extends RefCounted

const PAPER = "10242d"
const INK = "dcefff"
const MUTED = "a9c7d1"
const TEAL = "68d8df"
const BORDER = "45626a"
const STAGES = ["Welcome","AI connection","Your Orchestrator","About you","First task","Finish"]
const RESIDENT_STAGES = ["Identity","Work and voice","Rules and boundaries","Delivery","First task"]
var t
var page
var x
var width
var bottom
var editing
var resident
var active_choice = ""

func key(code):
	return "key:%d" % code

func draw(town):
	t = town
	resident = t.reader_mode=="newres"
	editing = t.task_edit.visible and t.input_prior_orch!=null
	t.hits.clear()
	t.reader_body.size = Vector2.ZERO
	t.reader_body.position = Vector2(-10,-10)
	t.reader_body.text = ""
	t.rect(Rect2(Vector2.ZERO,t.size),"081b23f7")
	var step = t.starnet.guide.step() if not resident else resident_step()
	var compact = not resident and step in [0,1,4,5]
	var size = Vector2(minf(1090,t.size.x-48),minf(540 if compact else 690,t.size.y-40))
	page = Rect2((t.size-size)/2,size)
	var rail = 232 if size.x>960 else 198
	t.panel(page,"16343a",14,"68837b")
	t.panel(Rect2(page.position+Vector2(rail,0),size-Vector2(rail,0)),PAPER,13)
	x = page.position.x+rail+35
	width = page.end.x-x-35
	bottom = page.end.y-26
	var stages = RESIDENT_STAGES if resident else STAGES
	var sx = page.position.x+24
	var sy = page.position.y
	t.emblem(Vector2(sx+13,sy+44),15,"abcead")
	t.label(sx+39,sy+50,"Alderwick",24,"edf0df",t.serif)
	t.line(Vector2(sx,sy+75),Vector2(page.position.x+rail-24,sy+75),"53756b")
	t.label(sx,sy+114,"Resident interview" if resident else "Town setup",22,"f5f2e4",t.serif)
	for i in stages.size():
		var y = sy+142+i*42
		var stage_id = "guide_stage:%d" % i
		var color = "eff4de" if i==step else "b5cbbd"
		if i==step or (i<step and not editing and t.hover==stage_id):
			t.panel(Rect2(sx-9,y-4,rail-30,34),"31594e",6)
		if i<step and not editing and (not resident or t.nr_joined==""):
			t.tag(Rect2(sx-9,y-4,rail-30,34),stage_id)
		t.dot(Vector2(sx+5,y+13),4,"d6b87f" if i==step else ("84bd9c" if i<step else "64837a"))
		t.label(sx+20,y+19,stages[i],t.fs(15),color,t.bold if i==step else t.sans)
	t.label(sx,bottom-10,"Step %d of %d" % [step+1,stages.size()],t.fs(14),"c9d9c8",t.sans)
	t.rect(Rect2(sx,bottom,rail-48,3),"42695d")
	t.rect(Rect2(sx,bottom,(rail-48)*(step+1.0)/stages.size(),3),"dbbb81")
	if not editing:
		if t.explorer.mode!=t.explorer.View.ATLAS:
			button(Rect2(page.end.x-205,sy+19,100,32),"Minimize","minimize_reader")
		button(Rect2(page.end.x-98,sy+19,73,32),"Close",key(KEY_ESCAPE))
	var y = sy+88
	if resident:
		if t.nr_joined!="":
			y = heading(y,"Resident ready",t.nr_joined+" has joined the Hall")
			y = paragraph(y,"Their desk and saved brief are ready. You can find them in Town chat.")
			if t.nr_answers.has("first"):
				y = paragraph(y,str(t.nr_answers.first.text))
			var start = t.nr_answers.has("first") and t.starnet.native_ready()
			footer([],["Start first task" if start else "Return to town",key(KEY_ENTER if start else KEY_ESCAPE)])
		else:
			var q = t.Dossier.QUESTIONS[t.nr_q]
			question(y,q,t.nr_q,t.Dossier.QUESTIONS.size(),str(t.nr_answers.get(q[0],{}).get("text","")))
	else:
		draw_setup(y,step)
	var note = t.nr_note if resident else t.setup_note
	if note!="":
		paragraph(bottom-89,note,15,TEAL)

func resident_step():
	if t.nr_joined!="" or t.nr_q>=10: return 4
	if t.nr_q>=7: return 3
	if t.nr_q>=4: return 2
	return 0 if t.nr_q==0 else 1

func text_lines(value,font,points,w):
	var result = []
	var line = ""
	for word in str(value).split(" ",false):
		var candidate = word if line=="" else line+" "+word
		if line!="" and font.get_string_size(candidate,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x>w:
			result.append(line)
			line = word
		else: line = candidate
	if line!="": result.append(line)
	return result

func heading(y,context,title):
	t.label(x,y,context.to_upper(),t.fs(13),TEAL,t.bold)
	y += 43
	for line in text_lines(title,t.serif,34,width):
		t.label(x,y,line,34,INK,t.serif,width)
		y += 39
	return y-7

func paragraph(y,value,points=17,color=MUTED):
	for line in text_lines(value,t.sans,t.fs(points),width):
		t.label(x,y,line,t.fs(points),color,t.sans,width)
		y += t.fs(points)+7
	return y+9

func button(r,title,id,primary=false,selected=false):
	var hot = id==t.hover
	t.panel(r,"1f7f8e" if primary else ("1d3a46" if hot or selected else "112530"),7,"5ef2ff" if primary or selected or hot else BORDER)
	var points = t.fs(15)
	var tw = t.bold.get_string_size(title,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x
	t.label(r.position.x+maxf(9,(r.size.x-tw)/2),r.get_center().y+points*0.34,title,points,"ffffff" if primary else INK,t.bold,r.size.x-16)
	t.tag(r,id)

func footer(actions,primary):
	t.line(Vector2(x,bottom-56),Vector2(x+width,bottom-56),"39535a")
	var left = x
	if editing: actions = [["Cancel","entry_cancel"]]
	for item in actions:
		var w = t.bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(15)).x+24
		button(Rect2(left,bottom-40,w,40),item[0],item[1])
		left += w+7
	if not primary.is_empty():
		var w = maxf(140,t.bold.get_string_size(primary[0],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(15)).x+32)
		button(Rect2(x+width-w,bottom-40,w,40),primary[0],primary[1],true)

func entry(y,label,value,placeholder,code=KEY_ENTER):
	t.label(x,y+12,label,t.fs(15),INK,t.bold)
	var r = Rect2(x,y+24,width,46)
	if editing:
		t.task_edit.position = r.position
		t.task_edit.size = r.size
	else:
		t.panel(r,"0c1a22",7,TEAL if t.hover==key(code) else BORDER)
		t.label(x+15,r.get_center().y+6,value if value!="" else placeholder,t.fs(17),INK if value!="" else MUTED,t.sans,width-30)
		t.tag(r,key(code))
	return r.end.y+20

func tiles(y,rows):
	var w = (width-10)/2
	for i in rows.size():
		var item = rows[i]
		button(Rect2(x+(i%2)*(w+10),y+floori(i/2.0)*50,w,43),item[0],item[1],false,item[1]==active_choice)
	return y+ceili(rows.size()/2.0)*50+13

func question(y,q,index,count,saved):
	var hint = str(q[2])
	y = heading(y,"Question %d of %d" % [index+1,count],q[1])
	if hint!="": y = paragraph(y,hint)
	active_choice = ""
	var rows = []
	for i in q[3].size():
		var option = q[3][i]
		rows.append([option[0],key(KEY_1+i)])
		if option[1]==saved: active_choice = key(KEY_1+i)
	if not rows.is_empty(): y = tiles(y,rows)
	entry(y,"Your answer" if rows.is_empty() else "In your own words",saved,"Click to type an answer")
	var actions = []
	if not resident or index>0: actions.append(["Back",key(KEY_B)])
	actions.append(["Skip",key(KEY_S)])
	if resident: actions.append(["Add now",key(KEY_A)])
	footer(actions,["Save & continue","entry_submit"] if editing else (["Write answer",key(KEY_ENTER)] if rows.is_empty() else []))

func draw_setup(y,step):
	var guide = t.starnet.guide
	match t.TownSetup.STEPS[step]:
		"welcome":
			y = heading(y,"Welcome","What should the residents call you?")
			y = paragraph(y,"Choose the name your crew will use when they talk to you.")
			entry(y+12,"Your name",guide.player_name(),"Click to enter your name")
			footer([["Skip",key(KEY_S)],["Don’t show again",key(KEY_X)]],["Save & continue","entry_submit"] if editing else ["Enter name",key(KEY_ENTER)])
		"connect":
			y = heading(y,"AI connection","Connect your town’s AI")
			var ready = t.starnet.native_ready()
			y = paragraph(y,"Residents use your model to reply in chat and carry out tasks. You can connect one now or continue exploring.")
			t.panel(Rect2(x,y,width,62),"19343b",7,BORDER)
			t.dot(Vector2(x+18,y+31),5,TEAL if ready else "9c7a38")
			t.label(x+34,y+38,str(t.starnet.ai.model) if ready else "No model connected",t.fs(17),INK,t.bold,width-50)
			footer([["Back",key(KEY_B)],["Skip",key(KEY_S)]],["Continue" if ready else "Open AI settings",key(KEY_ENTER)])
		"about":
			var q = t.TownSetup.QUESTIONS[t.setup_q]
			question(y,q,t.setup_q,t.TownSetup.QUESTIONS.size(),guide.answer(q[0]))
		"orchestrator":
			y = heading(y,"Your Orchestrator","Meet the one who runs your town")
			y = paragraph(y,"Tell the Orchestrator what you want. It plans the work and hands parts to specialists. Your town starts with no residents, so recruit specialists when you need them.",16)
			t.label(x,y+4,"How should it lead?",t.fs(15),INK,t.bold)
			y += 16
			var style = guide.answer("orch_style")
			var rows = []
			active_choice = ""
			for i in t.TownSetup.ORCH_STYLES.size():
				rows.append([t.TownSetup.ORCH_STYLES[i][0],"guide_style:%d" % i])
				if t.TownSetup.ORCH_STYLES[i][1]==style: active_choice = "guide_style:%d" % i
			y = tiles(y,rows)
			t.label(x,y+4,"Recruit specialists now (optional, up to 3)",t.fs(15),INK,t.bold)
			y += 16
			var picked = guide.starter_classes()
			var cw = (width-20)/3
			for i in t.TownSetup.STARTER_CLASSES.size():
				var c = t.starnet.classes.find("classes",t.TownSetup.STARTER_CLASSES[i])
				button(Rect2(x+(i%3)*(cw+10),y+floori(i/3.0)*50,cw,43),"%s %s" % [c.emoji,c.name],"guide_class:%d" % i,false,c.id in picked)
			y += ceili(t.TownSetup.STARTER_CLASSES.size()/3.0)*50+16
			paragraph(y,"More classes: Town menu › Crew › Recruit.",14)
			footer([["Back",key(KEY_B)],["Skip",key(KEY_S)]],["Recruit %d and continue" % picked.size() if not picked.is_empty() else "Continue",key(KEY_ENTER)])
		"crew":
			var who = t.setup_names()[t.setup_pick]
			y = heading(y,"Resident roles","Choose a job for "+who)
			y = paragraph(y,"Resident %d of %d" % [t.setup_pick+1,t.setup_names().size()])
			var job = guide.jobs().get(who,[])
			if editing: entry(y,"Custom job","","Job title and description",KEY_E)
			else:
				button(Rect2(x,y,144,36),"Previous",key(KEY_UP))
				button(Rect2(x+152,y,144,36),"Next resident",key(KEY_DOWN))
				if not job.is_empty(): button(Rect2(x+304,y,144,36),"Use default","guide_default")
				y += 54
				active_choice = ""
				var rows = []
				for i in t.TownSetup.PRESETS.size():
					var preset = t.TownSetup.PRESETS[i]
					var id = "guide_job:%d" % i
					rows.append([preset[0],id])
					if job==preset: active_choice = id
				y = tiles(y,rows)
				entry(y,"Custom job",guide.job_for(who),"Write a job for "+who,KEY_E)
			footer([["Back",key(KEY_B)],["Assign starter crew",key(KEY_A)]],["Save job","entry_submit"] if editing else ["Continue",key(KEY_ENTER)])
		"first":
			y = heading(y,"First task","What should your Orchestrator do first?")
			if editing: entry(y,"Task details","","Describe what you need")
			else:
				var rows = []
				active_choice = "guide_task:%d" % t.setup_task
				for i in t.TownSetup.FIRST_TASKS.size(): rows.append([t.TownSetup.FIRST_TASKS[i][0],"guide_task:%d" % i])
				y = tiles(y,rows)
				paragraph(y,"Add your notes or instructions before sending the task.")
			footer([["Back",key(KEY_B)],["Skip",key(KEY_S)]],["Send task","entry_submit"] if editing else ["Add details",key(KEY_ENTER)])
		"done":
			y = heading(y,"Setup complete","Your town is ready"+(", "+guide.player_name() if guide.player_name()!="" else ""))
			y = paragraph(y,"Your Orchestrator is ready, with %d resident%s." % [t.w.agents.size(),"" if t.w.agents.size()==1 else "s"])
			paragraph(y,"The crew list on the left shows who is working. Click anyone to chat. Recruit specialists and run recipes from Town menu › Crew.")
			footer([["Back",key(KEY_B)]],["Enter town",key(KEY_ENTER)])
