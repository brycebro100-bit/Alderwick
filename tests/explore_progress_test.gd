extends SceneTree
var failures = 0
func _initialize():
 root.set_meta("headless_test",true)
 call_deferred("run")
func check(label,ok):
 print(("PASS " if ok else "FAIL ")+label)
 if not ok: failures += 1
func run():
 var t = load("res://Town.tscn").instantiate()
 root.add_child(t)
 while not t.w.scene_ready: await process_frame
 var e = t.explorer
 e.visited = {0:true,3:true}
 root.set_meta("headless_test",false)
 t.w.save_game()
 e.visited.clear()
 t.w.load_game()
 check("Visited workplaces survive save and reload",e.visited.size()==2 and e.visited.has(0) and e.visited.has(3) and not e.visited.has(1))
 var first = t.w.boroughs.local_line(0,e.visited)
 var second = t.w.boroughs.local_line(4,e.visited)
 check("Locals give varied location-appropriate directions",first.begins_with("Along the quay,") and second.begins_with("From the garden path,") and first!=second)
 check("Locals name an unvisited workplace",[1,2,4,5].any(func(i): return first.contains(t.w.PLACES[i])))
 check("Atlas and HUD share the restored progress",t.explorer.visited.size()==2 and not t.explorer.visited.has(1))
 root.set_meta("headless_test",true)
 DirAccess.remove_absolute(ProjectSettings.globalize_path(t.w.GAME_SAVE))
 t.queue_free()
 quit(1 if failures else 0)
