extends "res://modules/screens/screen.gd"
## The skills bundled with Alderwick, each on or off.

var index = 0
var list_cache = []

func list_entries(): return list_cache
func list_index(): return index
func list_select(value): index = clampi(value,0,maxi(0,list_cache.size()-1))

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER]

func copy():
	var skills = starnet.packaged_skills()
	list_cache = skills.map(func(skill): return str(skill.name))
	var hint = "↑ / ↓   Browse skills      K / Esc   Close"
	if skills.is_empty():
		return {"title":"Skills","subtitle":"","body":"No bundled skills were found.","hint":hint}
	var skill = skills[index]
	var enabled = starnet.skill_preference(skill)
	var subtitle = "%s  ·  %d of %d  ·  %s" % [skill.category,index+1,skills.size(),starnet.skill_preference_source()]
	var needs = ", ".join(PackedStringArray(skill.get("requires",[])))
	var body = skill.description+"\n\n"+("Enabled" if enabled else "Disabled")
	if needs!="": body += "\nRequired station gear: "+needs
	if not starnet.NativeTools.skill_fits(skill,true): body += "\nThis skill requires gear unavailable to Alderwick's native runner."
	elif not starnet.connected(): body += "\nConnect Alderwick Core to change this setting."
	if starnet.skill_edit_note!="": body += "\n\n"+starnet.skill_edit_note
	if starnet.can_toggle_skill(skill):
		hint += "      Enter   " + ("Disable" if enabled else "Enable")
	return {"title":skill.name,"subtitle":subtitle,"body":body,"hint":hint}

func key(code):
	var skills = starnet.packaged_skills()
	if code in [KEY_UP,KEY_DOWN]: index = step(index,code,skills.size())
	elif not skills.is_empty(): starnet.toggle_skill(skills[index])
