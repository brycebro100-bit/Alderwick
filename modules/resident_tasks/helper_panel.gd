extends AcceptDialog
var controller
var resident
var results = TextEdit.new()
var notice = Label.new()

func open_for(owner_controller, id):
	controller = owner_controller
	resident = id
	title = "%s · background helpers" % controller.name_of(id)
	exclusive = true
	var layout = VBoxContainer.new()
	add_child(layout)
	var task = LineEdit.new()
	task.placeholder_text = "Enter a task for a temporary copy, then press Enter"
	task.max_length = 4000
	layout.add_child(task)
	task.text_submitted.connect(func(value):
		notice.text = controller.helpers.start(controller, resident, value)
		if notice.text.begins_with("Started"): task.clear())
	results.editable = false
	results.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	results.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(results)
	var choice = LineEdit.new()
	choice.placeholder_text = "Helper number to cancel, or number and new direction (restarts it, a new paid run)"
	layout.add_child(choice)
	choice.text_submitted.connect(func(value):
		var id_to_cancel = value.get_slice(" ",0).to_int()
		var note = value.substr(value.get_slice(" ",0).length()).strip_edges()
		var job = controller.helpers.active.get(id_to_cancel)
		if job and job.stream.rec.resident == resident: notice.text = controller.helpers.cancel(id_to_cancel) if note=="" else controller.helpers.steer(controller,id_to_cancel,note)
		else: notice.text = "Choose one of this resident's active helpers.")
	layout.add_child(notice)
	visibility_changed.connect(func():
		if not visible: queue_free())
	popup_centered(Vector2i(540, 360))
	task.grab_focus()

func _process(_dt):
	if controller and visible:
		var body = controller.helpers.describe(resident)
		if results.text != body: results.text = body
