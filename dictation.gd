extends Node
## Push-to-talk dictation. Hold F9 in a text box: the microphone records until the key is released or the time limit,
## Windows transcribes a temporary file offline, the file is deleted and the words go into the box. Nothing is sent.

const Shell = preload("res://shell_job.gd")
const KEY = KEY_F9
const LIMIT_SECONDS = 30
const FOLDER = "user://dictation"

## The real microphone. Created only when the player presses the key; tests put a stand-in in its place.
class Microphone:
	var player: AudioStreamPlayer
	var effect: AudioEffectRecord
	func begin(parent):
		if DisplayServer.get_name()=="headless" or not ProjectSettings.get_setting("audio/driver/enable_input",false): return false
		var bus = AudioServer.bus_count
		AudioServer.add_bus()
		AudioServer.set_bus_name(bus,"AlderwickDictation")
		AudioServer.set_bus_mute(bus,true)   # recorded, never played back
		effect = AudioEffectRecord.new()
		AudioServer.add_bus_effect(bus,effect)
		player = AudioStreamPlayer.new()
		player.stream = AudioStreamMicrophone.new()
		player.bus = "AlderwickDictation"
		parent.add_child(player)
		player.play()
		effect.set_recording_active(true)
		return true
	func end():
		var recording = effect.get_recording()
		effect.set_recording_active(false)
		player.stop()
		player.queue_free()
		var bus = AudioServer.get_bus_index("AlderwickDictation")
		if bus>0: AudioServer.remove_bus(bus)
		return recording

var controller
var capture = Microphone.new()
var recording = false
var started = 0
var job = null
var box: LineEdit = null     # where the words will go
var box_hint = ""
var note = ""
var note_until = 0
var indicator: Label

func _ready():
	var layer = CanvasLayer.new()
	layer.layer = 100
	add_child(layer)
	indicator = Label.new()
	indicator.position = Vector2(12,28)
	indicator.add_theme_color_override("font_outline_color",Color.BLACK)
	indicator.add_theme_constant_override("outline_size",6)
	layer.add_child(indicator)
	remove_wav()   # left over if the game was closed mid-way

func enabled():
	return controller.ai.get("dictation","")=="on"

func toggle():
	var previous = controller.ai.get("dictation","")
	controller.ai.dictation = "" if previous=="on" else "on"
	if controller.persist_ai()!=OK:
		controller.ai.dictation = previous
		return "Could not save the dictation setting."
	if not enabled():
		cancel()
		return "Dictation is off."
	return "Dictation is on. Hold F9 in a task box and speak; check the words before you send them."

func wav_path():
	return ProjectSettings.globalize_path(FOLDER).path_join("speech.wav")

func remove_wav():
	if FileAccess.file_exists(wav_path()): DirAccess.remove_absolute(wav_path())

func say(text):
	note = text
	note_until = Time.get_ticks_msec()+8000

func status_line():
	if recording: return "● RECORDING %d / %d s · release F9 to finish" % [(Time.get_ticks_msec()-started)/1000,LIMIT_SECONDS]
	if job: return "Transcribing on this computer…"
	return note if Time.get_ticks_msec()<note_until else ""

func press(target: LineEdit):
	if not enabled() or recording or job or target==null or not target.editable: return false
	if not capture.begin(self):
		say("The microphone could not be started.")
		return false
	box = target
	box_hint = target.placeholder_text
	recording = true
	started = Time.get_ticks_msec()
	return true

func release():
	if not recording: return
	recording = false
	var audio = capture.end()
	if audio==null or audio.get_length()<0.3:
		say("Nothing was recorded. Hold F9 while you speak.")
		return
	transcribe(audio)

func transcribe(audio: AudioStreamWAV):
	var folder = ProjectSettings.globalize_path(FOLDER)
	var core = ProjectSettings.globalize_path(controller.core_dir())
	var script = FileAccess.get_file_as_string(core.path_join("transcribe.ps1"))
	if script=="" or DirAccess.make_dir_recursive_absolute(folder)!=OK or audio.save_to_wav(wav_path())!=OK:
		remove_wav()
		say("Could not prepare the recording for transcription.")
		return
	# The existing command runner gives a clean environment, a time limit and a full stop on cancel.
	job = Shell.new(core,script,folder,[])

func cancel():
	if recording:
		recording = false
		capture.end()
	if job:
		job.cancel()
		job = null
	remove_wav()

## Puts the words into the box the player was in, if it is still the same one. It never submits.
func deliver(output):
	var found = RegEx.create_from_string("(?s)<<TEXT>>(.*)<<END>>").search(output)
	if output.contains("<<NORECOGNIZER>>"):
		say("Windows has no offline speech recognizer installed, so dictation cannot work.")
		return
	if found==null:
		say("The recording could not be transcribed.")
		return
	var words = RegEx.create_from_string("[\\p{C}\\s]+").sub(found.get_string(1)," ",true).strip_edges().left(1000)
	if words=="":
		say("No speech was recognised. Check that Windows allows apps to use the microphone.")
	elif not is_instance_valid(box) or not box.is_visible_in_tree() or box.placeholder_text!=box_hint:
		say("The text box was closed, so the words were dropped.")
	else:
		var before = box.text.left(box.caret_column)
		if before!="" and not before.ends_with(" "): words = " "+words
		box.insert_text_at_caret(words)
		say("Check the words, then press Enter to send.")

func _input(event):
	if not event is InputEventKey or event.keycode!=KEY or event.echo or not enabled(): return
	if event.pressed:
		var focus = get_viewport().gui_get_focus_owner()
		if focus is LineEdit and press(focus): get_viewport().set_input_as_handled()
	elif recording:
		release()
		get_viewport().set_input_as_handled()

func _notification(what):
	# The key release is lost when another window takes over.
	if what==NOTIFICATION_APPLICATION_FOCUS_OUT: release()

func _process(_dt):
	if recording and Time.get_ticks_msec()-started>=LIMIT_SECONDS*1000: release()
	if job:
		job.step()
		if job.done:
			var output = job.result
			job = null
			remove_wav()
			deliver(output)
	# A stopped helper can hold the file for a moment.
	elif not recording: remove_wav()
	if indicator:
		indicator.text = status_line()
		indicator.modulate = Color("ff8a7a") if recording else Color("9fd8ff")

func _exit_tree():
	cancel()
