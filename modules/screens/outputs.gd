extends "res://modules/screens/screen.gd"
## A library of the output notes and recorded files in the saved run ledger.
const Memory = preload("res://native_memory.gd")
const SAFE_OPEN_EXTENSIONS = ["txt","md","csv","json","jsonl","log","yaml","yml","toml","pdf","docx","xlsx","pptx","odt","ods","odp","png","jpg","jpeg","gif","webp","bmp","tif","tiff"]
var query = ""
var resident_filter = "All residents"
var status_filter = "All statuses"
var index = 0

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_S,KEY_R,KEY_F,KEY_K,KEY_D,KEY_O,KEY_V]

func rows():
 var result = []
 for run in starnet.budget.outputs.runs:
  if not run is Dictionary: continue
  var who = str(run.get("resident",""))
  var note_data = run.get("deliverable",{})
  if note_data is Dictionary and not note_data.is_empty():
   add_row(result,run,"note",who,str(note_data.get("title","Output note")),str(note_data.get("summary","")),"")
  var artifacts = run.get("artifacts",[])
  if artifacts is Array:
   for n in artifacts.size():
    var item = artifacts[n]
    if not item is Dictionary: continue
    var path = str(item.get("path",item.get("target","")))
    if path!="": add_row(result,run,"file-%d" % n,who,path.get_file(),str(run.get("preview","")),path)
 return result

func add_row(result,run,id,who,title,excerpt,path):
 var decisions = run.get("output_decisions",{})
 if not decisions is Dictionary: decisions = {}
 var decision = str(decisions.get(id,"pending"))
 var status = {"pending":"Needs a decision","kept":"Kept","discarded":"Discarded"}.get(decision,"Needs a decision")
 if resident_filter!="All residents" and resident_filter!=who: return
 if status_filter!="All statuses" and status_filter!=status: return
 var text = (who+" "+title+" "+excerpt+" "+path+" "+str(run.get("title",""))).to_lower()
 if query!="" and not text.contains(query.to_lower()): return
 result.append({"id":str(result.size()),"run":run,"output_id":id,"who":who,"title":title,"excerpt":excerpt.replace("\n"," ").left(140),"path":path,"status":status})

func entry(text,tag):
 if tag=="search": query = text.strip_edges(); index = 0

func decide(row,decision):
 var run = row.run
 if not run.get("output_decisions") is Dictionary: run.output_decisions = {}
 var previous = run.output_decisions.duplicate(true)
 run.output_decisions[row.output_id] = decision
 if not starnet.budget.outputs.save():
  run.output_decisions = previous
  note = "The decision could not be saved."
  return
 note = "Kept." if decision=="kept" else "Discarded from your decisions; the file stays on disk."
 index = 0

func show_run(row):
 var who = starnet.find_resident(row.who)
 if who < -1: note = "That resident has left the town."; return
 var history = town.screens.history
 history.open_for(who)
 var source = history.runs().filter(func(run): return starnet.budget.outputs.key_for(run)==row.run.output_key)
 history.selected_run = source[0] if not source.is_empty() else row.run
 history.index = maxi(0,history.runs().find_custom(func(run): return is_same(run,history.selected_run)))

func open_folder(row):
 var path = row.path.replace("\\","/")
 if not path.begins_with("files/") or path.contains(":"): note = "There is no local file folder for this output."; return
 for part in path.split("/"):
  if part=="..": note = "This file path cannot be opened."; return
 if row.who.contains("/") or row.who.contains("\\") or row.who.contains(":") or row.who in [".",".."]: note = "This resident path cannot be opened."; return
 var base = OS.get_user_data_dir().path_join("core-native").path_join(Memory.resident_key("" if row.who=="Orchestrator" else row.who)).path_join("files")
 var relative = path.trim_prefix("files/")
 var parent = base
 for component in relative.split("/",false):
  var directory = DirAccess.open(parent)
  if directory==null or directory.is_link(component): note = "This file path cannot be opened."; return
  parent = parent.path_join(component)
 var folder = base.path_join(relative).get_base_dir().simplify_path()
 if not DirAccess.dir_exists_absolute(folder): note = "This file folder is no longer available."; return
 OS.shell_open(folder)

func open_output_file(row):
 var path = str(row.path).replace("\\","/")
 if not path.begins_with("files/") or path.contains(":"):
  note = "There is no local file for this output."
  return
 if not SAFE_OPEN_EXTENSIONS.has(path.get_extension().to_lower()):
  note = "Direct opening is limited to document, text, and image files. Use Folder to inspect this output."
  return
 if row.who.contains("/") or row.who.contains("\\") or row.who.contains(":") or row.who in [".",".."]:
  note = "This resident path cannot be opened."
  return
 var base = OS.get_user_data_dir().path_join("core-native").path_join(Memory.resident_key("" if row.who=="Orchestrator" else row.who)).path_join("files")
 var user_root = DirAccess.open(OS.get_user_data_dir())
 var native_root = DirAccess.open(base.get_base_dir().get_base_dir())
 if user_root==null or user_root.is_link("core-native") or native_root==null or native_root.is_link(Memory.resident_key("" if row.who=="Orchestrator" else row.who)):
  note = "This output path cannot be opened."
  return
 var root_parent = DirAccess.open(base.get_base_dir())
 if root_parent==null or root_parent.is_link("files"):
  note = "This output path cannot be opened."
  return
 var relative = path.trim_prefix("files/")
 var components = relative.split("/",false)
 if components.is_empty() or components.any(func(part): return part in [".",".."] or part==""):
  note = "This output path cannot be opened."
  return
 var parent = base
 for component in components:
  var directory = DirAccess.open(parent)
  if directory==null or directory.is_link(component):
   note = "This output path cannot be opened."
   return
  parent = parent.path_join(component)
 var file_path = base.path_join(relative).simplify_path()
 if not FileAccess.file_exists(file_path):
  note = "This output file is no longer available."
  return
 if OS.shell_open(file_path)!=OK:
  note = "Could not open this output file."
 else:
  note = "Opened %s." % path.get_file()

func choose(id,run_action):
 var found = rows()
 var selected = int(id.get_slice("@",0))
 if selected<0 or selected>=found.size(): return
 index = selected
 if not run_action: show_run(found[index]); return
 match int(id.get_slice("@",1)):
  0: show_run(found[index])
  1: decide(found[index],"kept")
  2: decide(found[index],"discarded")
  3: open_folder(found[index])
  4: open_output_file(found[index])

func key(code):
 var found = rows()
 if code in [KEY_UP,KEY_DOWN]: index = step(index,code,found.size())
 elif code==KEY_S: ask("Search outputs",query,"search")
 elif code==KEY_R:
  var residents = ["All residents"]
  for run in starnet.budget.outputs.runs:
   if run is Dictionary and str(run.get("resident",""))!="" and not residents.has(run.resident): residents.append(run.resident)
  resident_filter = residents[(maxi(0,residents.find(resident_filter))+1)%residents.size()]; index = 0
 elif code==KEY_F:
  var statuses = ["All statuses","Needs a decision","Kept","Discarded"]
  status_filter = statuses[(statuses.find(status_filter)+1)%statuses.size()]; index = 0
 elif code==KEY_V and not found.is_empty():
  index = clampi(index,0,found.size()-1)
  if SAFE_OPEN_EXTENSIONS.has(found[index].path.get_extension().to_lower()): open_output_file(found[index])
  else: note = "Select a document, text, or image output to open it."
 elif not found.is_empty():
  index = clampi(index,0,found.size()-1)
  match code:
   KEY_ENTER: show_run(found[index])
   KEY_K: decide(found[index],"kept")
   KEY_D: decide(found[index],"discarded")
   KEY_O: open_folder(found[index])

func copy():
 var found = rows()
 index = clampi(index,0,maxi(0,found.size()-1))
 var subtitle = "%d outputs · %s · %s · Search: %s" % [found.size(),resident_filter,status_filter,query if query!="" else "all"]
 subtitle += " · Newest 500 runs or 2 MB"
 if not starnet.budget.outputs.readable: subtitle = "Saved outputs could not be read; no changes will be saved."
 elif starnet.budget.outputs.save_error: subtitle = "Some outputs could not be saved."
 return {"title":"Outputs library","subtitle":subtitle,"body":with_note("No outputs match these filters."),"rows":found,"hint":"S   Search     R   Resident     F   Status     V   View file     ↑ / ↓   Select     Enter   Open run     Esc   Close"}

func draw_rows(r,found,top,bottom):
 var t = town
 if note!="": t.label(r.position.x+30,top+t.fs(14),note,t.fs(14),"ffc65e",null,r.size.x-60)
 top += t.fs(14)+14
 var height = t.fs(15)+t.fs(13)+24
 var fit = maxi(1,int((bottom-top)/height))
 var first = clampi(index-fit+1,0,maxi(0,found.size()-fit))
 for i in range(first,mini(first+fit,found.size())):
  var row = found[i]
  var box = Rect2(r.position.x+20,top+(i-first)*height,r.size.x-40,height-4)
  t.panel(box,"16303b" if i==index else "10232d",6,"5ef2ff" if i==index else "")
  t.tag(box,"pick:"+row.id)
  var buttons = [["Open","toggle:%s@0" % row.id],["Keep","toggle:%s@1" % row.id],["Discard","toggle:%s@2" % row.id]]
  if row.path.begins_with("files/"):
   buttons.append(["Folder","toggle:%s@3" % row.id])
   if SAFE_OPEN_EXTENSIONS.has(row.path.get_extension().to_lower()): buttons.append(["View file","toggle:%s@4" % row.id])
  var width = buttons.reduce(func(sum,item): return sum+t.bold.get_string_size(item[0],HORIZONTAL_ALIGNMENT_LEFT,-1,t.fs(14)).x+24,0.0)+8
  var room = box.size.x-width-24
  t.label(box.position.x+12,box.position.y+t.fs(15)+5,row.who+" · "+row.title+" · "+row.status,t.fs(15),t.INK,t.bold,room)
  t.label(box.position.x+12,box.position.y+t.fs(15)+t.fs(13)+11,row.excerpt,t.fs(13),t.MUTED,t.sans,room)
  t.button_bar(buttons,box.end.x-width,box.position.y+(box.size.y-t.fs(14)-14)/2,width)
 if found.is_empty(): t.label(r.position.x+30,top+t.fs(15),"No outputs match these filters.",t.fs(15),t.MUTED,null,r.size.x-60)
