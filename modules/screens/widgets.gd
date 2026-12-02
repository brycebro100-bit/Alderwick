extends "res://modules/screens/screen.gd"
## The dashboard: figures residents report with set_widget.

var index = 0

func keys(): return [KEY_UP,KEY_DOWN,KEY_X]

func open(text=""):
	index = 0
	return super(text)

func copy():
	var board = starnet.widgets
	var body = "Nothing on the dashboard yet. Ask a resident to show a figure there."
	if not board.ready: body = "The dashboard file could not be read."
	elif not board.items.is_empty():
		index = clampi(index,0,board.items.size()-1)
		body = board.describe(index,int(Time.get_unix_time_from_system()))
	return {"title":"Dashboard","subtitle":"%d readouts · reported by residents" % board.items.size(),"body":with_note(body),"hint":"↑ / ↓   Select     X   Remove     Esc   Close"}

func key(code):
	var items = starnet.widgets.items
	if code in [KEY_UP,KEY_DOWN]:
		removing = null
		note = ""
		index = step(index,code,items.size())
	elif not items.is_empty():
		var widget = items[clampi(index,0,items.size()-1)].id
		if removing!="widget-"+widget:
			removing = "widget-"+widget
			note = "Press X again to remove this readout."
		else:
			removing = null
			note = "Removed." if starnet.widgets.remove(widget) else "Could not remove it."
