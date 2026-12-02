extends "res://modules/screens/screen.gd"
## Factory layouts shared through the gallery folder.

const LayoutGallery = preload("res://layout_gallery.gd")

var names = []
var index = 0

func keys(): return [KEY_UP,KEY_DOWN,KEY_ENTER,KEY_KP_ENTER,KEY_P]

func core():
	return ProjectSettings.globalize_path(starnet.core_dir())

func open(text=""):
	names = LayoutGallery.list(core())
	index = clampi(index,0,maxi(0,names.size()-1))
	return super(text)

func copy():
	var body = "No layouts in the gallery yet. Press P to publish your factory's layout.\n\nFolder: "+LayoutGallery.folder()
	var subtitle = "Factory layouts"
	if not names.is_empty():
		var name = names[index]
		subtitle = "%d of %d" % [index+1,names.size()]
		body = "%s\n%s\n\nEnter installs it the next time Alderwick starts. Your current layout is kept as factory-before-gallery.json.\nFolder: %s" % [name,LayoutGallery.describe(name),LayoutGallery.folder()]
	return {"title":"Layout gallery","subtitle":subtitle,"body":with_note(body),"hint":"↑ / ↓   Browse     Enter   Install at next start     P   Publish your layout     Esc   Close"}

func key(code):
	if code in [KEY_UP,KEY_DOWN]:
		note = ""
		index = step(index,code,names.size())
	elif code==KEY_P:
		var name = "layout-"+Time.get_datetime_string_from_system().replace(":","").replace("-","").replace("T","-")
		var problem = LayoutGallery.publish(core(),name)
		open("Published as %s." % name if problem=="" else "Not published. "+problem)
	elif not names.is_empty():
		var problem = LayoutGallery.request(core(),names[index])
		note = "Close and reopen Alderwick to use %s." % names[index] if problem=="" else "Not installed. "+problem
