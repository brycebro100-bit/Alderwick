extends RefCounted
## The look of Town chat and the Recruit / Recipes screens: dark teal glass, cyan focus, one filled primary button.
## Use theme_type_variation "PrimaryButton" for the one main action and "DangerButton" for stop / deny.

const INK = Color("eaf9ff")
const EDGE = Color("3f6872")
const CYAN = Color("5ef2ff")

## A point size that stays at least `floor_px` tall on the real screen at the current window scale.
static func px(town,points,floor_px=12):
	var scale = maxf(town.get_viewport().get_final_transform().get_scale().x,0.01)
	return maxi(points,ceili(floor_px/scale))

static func box(bg,edge,radius=8,vertical=8,horizontal=14,width=1):
	var s = StyleBoxFlat.new()
	s.bg_color = Color(bg)
	s.border_color = Color(edge)
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = horizontal
	s.content_margin_right = horizontal
	s.content_margin_top = vertical
	s.content_margin_bottom = vertical
	return s

static func focus_ring(radius=8,vertical=8,horizontal=14):
	var s = box("00000000","5ef2ff",radius,vertical,horizontal,2)
	s.draw_center = false
	return s

static func colours(theme,kind,normal,hover,disabled):
	for state in ["font_color","font_hover_color","font_pressed_color","font_focus_color","font_hover_pressed_color"]:
		theme.set_color(state,kind,hover if state!="font_color" else normal)
	theme.set_color("font_disabled_color",kind,disabled)

static func make(font,size=16):
	var theme = Theme.new()
	theme.default_font = font
	theme.default_font_size = size
	theme.set_color("font_color","Label",Color("d5e9f0"))
	for kind in ["Button","OptionButton"]:
		theme.set_stylebox("normal",kind,box("1a3540",EDGE))
		theme.set_stylebox("hover",kind,box("25505a","5ef2ff"))
		theme.set_stylebox("pressed",kind,box("1f7f8e","86e4d7"))
		theme.set_stylebox("hover_pressed",kind,box("2a8d9c","9df1e6"))
		theme.set_stylebox("disabled",kind,box("142329","2a444d"))
		theme.set_stylebox("focus",kind,focus_ring())
		colours(theme,kind,Color("e6f6fb"),Color("ffffff"),Color("9bb8c3"))
	theme.set_stylebox("normal","LineEdit",box("0a141a","3d6c7a"))
	theme.set_stylebox("focus","LineEdit",box("0a141a","5ef2ff"))
	theme.set_stylebox("read_only","LineEdit",box("0a141a","2a444d"))
	theme.set_color("font_color","LineEdit",INK)
	theme.set_color("font_placeholder_color","LineEdit",Color("8fb0bd"))
	theme.set_type_variation("PrimaryButton","Button")
	theme.set_stylebox("normal","PrimaryButton",box("22636b","5fc9c0"))
	theme.set_stylebox("hover","PrimaryButton",box("2c8790","9df1e6"))
	theme.set_stylebox("pressed","PrimaryButton",box("1b535a","9df1e6"))
	theme.set_stylebox("disabled","PrimaryButton",box("16282e","2a444d"))
	colours(theme,"PrimaryButton",Color("f2fbff"),Color("ffffff"),Color("9bb8c3"))
	theme.set_type_variation("DangerButton","Button")
	theme.set_stylebox("normal","DangerButton",box("2a1a1f","a05a5a"))
	theme.set_stylebox("hover","DangerButton",box("4a2229","ff8a7a"))
	theme.set_stylebox("pressed","DangerButton",box("5a2a31","ff8a7a"))
	colours(theme,"DangerButton",Color("ffc9c0"),Color("ffffff"),Color("9bb8c3"))
	return theme

## A short ease-out fade each time a panel opens. Never blocks input.
static func fade_in(panel):
	panel.modulate.a = 0.0
	panel.create_tween().tween_property(panel,"modulate:a",1.0,0.16).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
