extends "res://modules/screens/screen.gd"
## Bundled skill preferences and the crew's personal skill libraries.
const ResidentSkills = preload("res://resident_skills.gd")
const NativeTools = preload("res://native_tools.gd")
const Memory = preload("res://native_memory.gd")

var index = 0
var list_cache = []
var personal_mode = false
var personal_rows = []
var personal_query = ""
var share_review = {}

func list_entries(): return list_cache
func list_index(): return index
func list_select(value):
	if index != value:
		share_review = {}
		removing = null
	index = clampi(value,0,maxi(0,list_cache.size()-1))

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_L,KEY_X,KEY_S,KEY_A,KEY_C]

func open(text=""):
	index = 0
	personal_mode = false
	personal_query = ""
	share_review = {}
	return super(text)

func crew_skills():
	var result = []
	var owners = [-1]
	for agent in town.w.agents: owners.append(int(agent.id))
	for owner in owners:
		var who = "Orchestrator" if owner<0 else town.w.NAMES[owner]
		var tools = NativeTools.new(town.w,owner)
		var rows = ResidentSkills.load_rows(tools.root)
		if rows == null:
			result.append({"owner":owner,"who":who,"invalid":true})
		else:
			for row in rows: result.append({"owner":owner,"who":who,"row":row})
	return result

func refresh():
	if personal_mode:
		personal_rows = crew_skills()
		if personal_query!="":
			var terms = Memory.words(personal_query)
			personal_rows = personal_rows.filter(func(item):
				var row = item.get("row",{})
				var haystack = str(item.who)+" "+str(row.get("name",""))+" "+str(row.get("slug",""))+" "+str(row.get("description",""))+" "+str(row.get("body",""))
				var words = Memory.words(haystack)
				return terms.all(func(term): return words.has(term)))
		list_cache = personal_rows.map(func(item):
			if item.get("invalid",false): return item.who+" · saved skills unreadable"
			return item.who+" · "+item.row.name)
	else:
		list_cache = starnet.packaged_skills().map(func(skill): return str(skill.name))
	index = clampi(index,0,maxi(0,list_cache.size()-1))

func copy():
	refresh()
	if personal_mode:
		var hint = "↑ / ↓   Browse     L   Bundled skills     S   Search     C   Clear     X   Delete     A   Share"
		if share_review.size()>0:
			return {"title":"Review skill share","subtitle":"Confirm the copy","body":with_note(share_review.preview),"hint":"A   Confirm share     C   Cancel"}
		if personal_rows.is_empty(): return {"title":"Personal skills","subtitle":"Crew libraries","body":with_note("No personal skills match this search." if personal_query!="" else "No personal skills are saved."),"hint":hint+"     Esc   Close"}
		var selected = personal_rows[index]
		if selected.get("invalid",false):
			return {"title":selected.who+" skills","subtitle":"Unreadable storage","body":with_note("This resident's skill file is malformed. It is protected from changes."),"hint":"↑ / ↓   Browse     L   Bundled skills     Esc   Close"}
		var row = selected.row
		var body = row.description+"\n\n"+row.body.left(1800)
		return {"title":row.name,"subtitle":"%s · %s · %d of %d" % [selected.who,row.slug,index+1,personal_rows.size()],"body":with_note(body),"hint":hint+"     Esc   Close"}
	var skills = starnet.packaged_skills()
	if skills.is_empty(): return {"title":"Skills","subtitle":"","body":"No bundled skills were found.","hint":"L   Personal skills     Esc   Close"}
	var skill = skills[index]
	var enabled = starnet.skill_preference(skill)
	var subtitle = "%s  ·  %d of %d  ·  %s" % [skill.category,index+1,skills.size(),starnet.skill_preference_source()]
	var needs = ", ".join(PackedStringArray(skill.get("requires",[])))
	var body = skill.description+"\n\n"+("Enabled" if enabled else "Disabled")
	if needs!="": body += "\nRequired station gear: "+needs
	if not starnet.NativeTools.skill_fits(skill,true): body += "\nThis skill requires gear unavailable to Alderwick's native runner."
	elif not starnet.connected(): body += "\nConnect Alderwick Core to change this setting."
	if starnet.skill_edit_note!="": body += "\n\n"+starnet.skill_edit_note
	var hint = "↑ / ↓   Browse     L   Personal skills     Esc   Close"
	if starnet.can_toggle_skill(skill): hint += "     Enter   "+("Disable" if enabled else "Enable")
	return {"title":skill.name,"subtitle":subtitle,"body":with_note(body),"hint":hint}

func key(code):
	if code==KEY_L:
		personal_mode = not personal_mode
		index = 0
		personal_query = ""
		share_review = {}
		removing = null
		note = ""
		return
	if code==KEY_S:
		ask("Search personal skills by owner, name, slug, instructions, or description. Leave blank to show all.",personal_query,"skill_search")
		return
	if code==KEY_C:
		if share_review.size()>0:
			share_review = {}
			note = "Share cancelled."
		else:
			personal_query = ""
			index = 0
			note = "Showing all personal skills."
		return
	if code in [KEY_UP,KEY_DOWN]:
		share_review = {}
		removing = null
		index = step(index,code,list_cache.size())
		return
	if not personal_mode:
		var skills = starnet.packaged_skills()
		if code in [KEY_ENTER,KEY_KP_ENTER] and not skills.is_empty(): starnet.toggle_skill(skills[clampi(index,0,skills.size()-1)])
		return
	refresh()
	if index>=personal_rows.size(): return
	var item = personal_rows[index]
	if item.get("invalid",false): return
	var row = item.row
	if code==KEY_X:
		if removing==row.slug:
			var root = NativeTools.new(town.w,item.owner).root
			note = ResidentSkills.delete(root,row.slug,starnet.packaged_skills())
			removing = null
			refresh()
		else:
			removing = row.slug
			note = "Press X again to permanently delete %s's '%s' skill." % [item.who,row.name]
	elif code==KEY_S:
		var choices = town.w.NAMES.slice(0,town.w.agents.size())
		ask("Resident name to share with",", ".join(PackedStringArray(choices)),"skill_share")
	elif code==KEY_A and share_review.size()>0:
		var source = NativeTools.new(town.w,int(share_review.owner))
		var plan = source.plan_share({"slug":share_review.slug,"resident":share_review.target})
		if plan.has("error"):
			note = str(plan.error)
		else:
			note = ResidentSkills.copy_new(plan.root,plan.row,starnet.packaged_skills())
		share_review = {}
		refresh()

func entry(text,tag):
	if tag=="skill_search":
		personal_query = text.strip_edges()
		index = 0
		note = "Search updated." if personal_query!="" else "Showing all personal skills."
		return
	if tag!="skill_share": return
	refresh()
	if index>=personal_rows.size() or personal_rows[index].get("invalid",false): return
	var item = personal_rows[index]
	var source = NativeTools.new(town.w,int(item.owner))
	var plan = source.plan_share({"slug":item.row.slug,"resident":text})
	if plan.has("error"):
		note = str(plan.error)
		return
	share_review = {"owner":item.owner,"slug":item.row.slug,"target":text,"preview":plan.preview}
	note = ""
