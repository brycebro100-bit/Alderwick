extends RefCounted
## One full-screen reader panel (Report, Dashboard, ...). town.gd draws the frame and the buttons, sends this screen
## the keys listed in keys(), and handles the rest itself (Esc, M, K, J and L close it).

var town
var id = ""          # the town's reader_mode while this screen is open
var note = ""        # shown above the body until the next action
var removing = null  # what a second press of the same key removes
var starnet:
	get: return town.starnet

func _init(owner,screen_id):
	town = owner
	id = screen_id

func keys(): return []
## {title, subtitle, body, hint} and optionally more (extra hint buttons) and rows.
func copy(): return {}
## Optional compact list for readers that browse a selected record.
func list_entries(): return []
func list_index(): return 0
func list_select(_index): pass
func key(_code): pass
## The line typed after ask(); tag says which question it answers.
func entry(_text,_tag): pass
## Draws extra content at the right of the panel and returns the width it took.
func aside(_r,_top): return 0

## Shows this screen. Returns "" so it can be a Features row action.
func open(text=""):
	removing = null
	note = text
	town.show_screen(self)
	return ""

func ask(placeholder,text,tag="",secret=false):
	town.ask_text(self,placeholder,text,tag,secret)

func with_note(body):
	return body if note=="" else note+"\n\n"+body

## Moves an index by the arrow key in code, within count rows.
static func step(index,code,count):
	return clampi(index+(-1 if code==KEY_UP else 1),0,maxi(0,count-1))
