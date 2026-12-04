extends SceneTree
## Standing approvals: storage, deny-list, auto-approval and the Approvals screen. Needs an isolated APPDATA.
const Grants = preload("res://native_grants.gd")
var failures = 0

func _initialize():
	root.set_meta("headless_test",true)
	call_deferred("run")

func check(label,passed):
	print(("PASS " if passed else "FAIL ")+label)
	if not passed: failures += 1

func run():
	var town = load("res://Town.tscn").instantiate()
	root.add_child(town)
	while not town.w.scene_ready: await process_frame
	var sn = town.starnet
	var path = "user://core-native/grants-test.json"
	var g = Grants.new()
	g.path = path
	check("Missing file starts empty and usable",g.load_saved()==null and g.entries.is_empty() and g.readable)
	check("Add stores a grant",g.add("res-mira","Mira","write_file")=="" and g.has("res-mira","write_file") and not g.has("res-juno","write_file"))
	var again = Grants.new()
	again.path = path
	again.load_saved()
	check("Save and load round trip",again.entries==g.entries and again.readable)
	for tool in ["run_command","shell_send","click_screen","delete_file","web_request","send_mail","send_channel","web_fetch","ask_player","brief.ask"]:
		check("Always refused for "+tool,Grants.refused(tool) and g.add("res-mira","Mira",tool)!="")
	check("Ordinary tool not refused",not Grants.refused("write_file") and not Grants.refused("schedule_task"))
	var bad = FileAccess.open(path,FileAccess.WRITE)
	bad.store_string('{"version":1,"grants":[{"agent_id":"res-a","resident":"A","tool":"shell_send"}]}')
	bad.close()
	var broken = Grants.new()
	broken.path = path
	broken.load_saved()
	check("Invalid file disables grants with an error",not broken.readable and broken.error!="" and broken.add("res-a","A","write_file")!="")
	check("Invalid file is left untouched",FileAccess.get_file_as_string(path).contains("shell_send"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# The town's own store drives the consent path.
	var rid = 0
	var who = sn.agent_id_of(rid)
	check("No grant: the card is shown",not sn.granted_call(rid,"write_file"))
	check("Add via town store",sn.grants.add(who,sn.name_of(rid),"write_file")=="")
	var before = town.w.events.size()
	check("Grant auto-approves",sn.granted_call(rid,"write_file") and town.w.events.size()==before+1 and str(town.w.events[0][1]).contains("(always allowed)"))
	check("Grant is per tool",not sn.granted_call(rid,"edit_file"))
	check("Grant is per resident",not sn.granted_call(1,"write_file"))
	town.walking_menu.open_action(town,"grants")
	check("Menu opens Approvals",town.reader_mode=="grants" and ["Approvals","grants"] in town.walking_menu.GROUPS.System)
	var screen = town.screens.grants
	check("Screen lists the grant",screen.copy().body.contains("write_file"))
	screen.key(KEY_X)
	check("First X only arms",sn.grants.entries.size()==1)
	screen.key(KEY_X)
	check("Second X revokes",sn.grants.entries.is_empty() and not sn.granted_call(rid,"write_file"))
	sn.grants.add(who,"A","write_file")
	sn.grants.add(who,"A","edit_file")
	screen.key(KEY_C)
	check("First C only arms",sn.grants.entries.size()==2)
	screen.key(KEY_C)
	check("Second C clears all",sn.grants.entries.is_empty())
	check("Hint matches the button format",screen.copy().hint.contains("X   Revoke selected (twice)     C   "))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(sn.grants.path))
	quit(1 if failures>0 else 0)
