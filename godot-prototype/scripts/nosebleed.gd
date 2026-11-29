extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const UI = preload("res://scripts/nosebleed_ui.gd")
const Story = preload("res://scripts/nosebleed_story.gd")
const Wound = preload("res://scripts/nosebleed_wound.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const Audio = preload("res://scripts/journey_audio.gd")
const RESULT = preload("res://scenes/nosebleed_result.tscn")
const CONTENT_PATH := "res://data/nosebleed.json"
const CORRECTIONS := {
	"lean": "别仰头，血可能流到喉咙里。\n让小宇坐稳，身体稍微向前倾。",
	"pinch": "要捏的是鼻翼软的地方。\n用嘴呼吸，连续捏十到十五分钟。",
	"wipe": "先用无菌湿巾轻轻擦净伤口周围，\n再用清水冲洗擦伤。",
	"rinse": "先用干净的水冲洗擦伤，\n把脏东西冲掉。",
	"cover": "冲洗、吸干后，\n用无菌敷料盖住擦伤。",
	"place": "把无菌敷料对准擦伤处，\n盖住伤口。",
}

enum Phase { STORY, NOSE, WOUND, COMPLETE }

var _entry: Dictionary
var _copy: Dictionary
var _design: Control
var _backdrop: TextureRect
var _clinic: Control
var _clinic_room: TextureRect
var _clinic_art: TextureRect
var _portrait_frame: Control
var _dressings: Control
var _step_label: Label
var _instruction: Label
var _action: Button
var _wrong_action: Button
var _coach: Control
var _coach_portrait: TextureRect
var _coach_caption: Label
var _coach_continue: Button
var _coach_fade := 0.0
var _voice: AudioStreamPlayer
var _pause_button: Button
var _progress: ProgressBar
var _pause: Control
var _resume: Button
var _story: Story
var _wound: Wound
var _phase := Phase.STORY
var _step := 0
var _pressure_left := 0.0
var _elapsed := 0.0
var _terminal := false
var _paused := false
var _hidden := false
var _reduced := false
var _editing := false
var _treatment_tween: Tween

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_copy = Catalog.read_json(str(_entry.get("content_path", CONTENT_PATH)))
	_reduced = Story.prefers_reduced_motion(_entry.get("reduced_motion") == true)
	_voice = AudioStreamPlayer.new()
	_voice.name = "StoryVoice"
	_voice.bus = Audio.FX
	_voice.playback_type = Audio.playback_type()
	add_child(_voice)

	_backdrop = UI.image(self, Rect2(), UI.UI_ART + "story-background.webp")
	_backdrop.name = "Backdrop"
	_backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_design = UI.canvas(self)
	_design.name = "Design"
	_build_clinic()
	_story = Story.new()
	_story.name = "OpeningStory"
	_design.add_child(_story)
	_story.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_story.finished.connect(_enter_clinic)
	_story.outro_finished.connect(_finish)
	_story.voice_requested.connect(_play_voice)
	_story.voice_stopped.connect(_voice.stop)
	_wound = Wound.new()
	_wound.name = "WoundTreatment"
	_design.add_child(_wound)
	_wound.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_wound.finished.connect(_advance_wounds)
	_wound.correction_requested.connect(_show_coach)
	_build_coach()
	_build_header()
	_build_pause()
	_restart()

func _build_header() -> void:
	var header := UI.panel(_design, Rect2(22, 17, 532, 67), "header")
	header.name = "Header"
	var back := UI.icon_button(header, Rect2(6, 4, 62, 59), Chrome.BACK, "返回地图", _leave)
	back.name = "Back"
	var title := UI.caption(header, Rect2(68, 0, 396, 67), "鼻血与擦伤急救", 27, UI.CREAM)
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_button = UI.icon_button(header, Rect2(464, 4, 62, 59), Chrome.PAUSE, "暂停", _set_pause.bind(true))
	_pause_button.name = "Pause"

func _build_clinic() -> void:
	_clinic = UI.layer(_design)
	_clinic.name = "Clinic"
	_clinic_room = UI.image(self, Rect2(), UI.ASSETS + "clinic-room.webp")
	_clinic_room.name = "ClinicRoom"
	_clinic_room.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_clinic_room.modulate = Color("d5e0d9")
	move_child(_clinic_room, _design.get_index())
	_portrait_frame = Control.new()
	_portrait_frame.mouse_filter = MOUSE_FILTER_IGNORE
	UI.place(_clinic, _portrait_frame, Rect2(175, 188, 226, 710))
	_portrait_frame.name = "PatientFrame"
	_clinic_art = UI.image(_portrait_frame, Rect2(3, 3, 220, 704), "")
	var trim := UI.image(_portrait_frame, Rect2(0, 0, 226, 710), UI.UI_ART + "patient-frame.webp")
	trim.name = "PortraitTrim"
	_clinic_art.name = "Patient"
	_dressings = UI.layer(_portrait_frame)
	_add_dressing(Vector2(25, 424), deg_to_rad(-14))
	_add_dressing(Vector2(198, 610), deg_to_rad(11))
	_dressings.hide()
	var guide := UI.panel(_clinic, Rect2(28, 111, 520, 78), "clinic-step")
	guide.name = "ClinicStep"
	_step_label = UI.caption(guide, Rect2(24, 0, 472, 78), "", 28)
	_step_label.name = "Step"
	_step_label.set_meta(&"page_layout_dynamic_text", true)
	var footer := UI.panel(_clinic, Rect2(28, 817, 520, 184), "clinic-footer")
	footer.name = "ClinicGuide"
	_instruction = UI.caption(footer, Rect2(23, 15, 474, 75), "", 25, UI.CREAM, true)
	_instruction.name = "Instruction"
	_instruction.set_meta(&"page_layout_dynamic_text", true)
	_action = UI.button(footer, Rect2(23, 101, 474, 62), "", _clinic_action, true)
	_action.name = "ClinicAction"
	_action.set_meta(&"page_layout_dynamic_text", true)
	_wrong_action = UI.button(footer, Rect2(23, 101, 228, 62), "", _select_wrong_nose)
	_wrong_action.name = "ClinicWrongAction"
	_wrong_action.set_meta(&"page_layout_dynamic_text", true)
	_wrong_action.hide()
	_progress = ProgressBar.new()
	_progress.name = "PressureProgress"
	_progress.max_value = float(_copy.pressure_seconds)
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("background", UI.texture_style("progress-track", 3))
	_progress.add_theme_stylebox_override("fill", UI.texture_style("progress-fill", 3))
	UI.place(footer, _progress, Rect2(23, 122, 474, 20))

func _add_dressing(center: Vector2, angle: float) -> void:
	var patch := UI.image(_dressings, Rect2(center - Vector2(17, 10), Vector2(34, 20)), UI.ASSETS + "tool-dressing.webp")
	patch.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	patch.pivot_offset = patch.size * 0.5
	patch.rotation = angle

func _build_coach() -> void:
	_coach = UI.shade(_design)
	_coach.name = "Coach"
	_coach_portrait = UI.image(_coach, Rect2(29, 235, 267, 545), Story.MEDIA + "coach.webp")
	_coach_portrait.name = "CoachPortrait"
	_coach_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var footer := UI.panel(_coach, Rect2(26, 766, 524, 233), "story-caption")
	footer.name = "CoachFooter"
	_coach_caption = UI.caption(footer, Rect2(23, 24, 478, 105), "", 26, UI.CREAM, true)
	_coach_caption.name = "CoachCaption"
	_coach_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_coach_continue = UI.button(footer, Rect2(271, 151, 225, 60), "继续练习", _dismiss_coach, true)
	_coach_continue.name = "CoachContinue"
	UI.cycle_focus([_coach_continue])
	_coach.hide()

func _show_coach(reason: String) -> void:
	if _paused or _hidden or _editing or _terminal or _coach.visible or not CORRECTIONS.has(reason):
		return
	_coach_caption.text = str(CORRECTIONS[reason])
	_coach_fade = 1.0 if _reduced else 0.0
	_coach_portrait.modulate.a = _coach_fade
	_coach.show()
	_sync_suspension()
	_coach_continue.grab_focus()
	cue_requested.emit("wrong")
	_play_voice("coach-" + reason)

func _dismiss_coach() -> void:
	_voice.stop()
	_coach.hide()
	_sync_suspension()
	if _phase == Phase.NOSE and _action.visible:
		_action.grab_focus()

func _play_voice(file: String) -> void:
	_voice.stop()
	if bool(_entry.get("muted", false)):
		return
	var path := Story.MEDIA + file + ".mp3"
	if ResourceLoader.exists(path, "AudioStream"):
		_voice.stream = load(path) as AudioStream
		_voice.play()

func _build_pause() -> void:
	_pause = UI.shade(self)
	_pause.name = "PauseOverlay"
	var canvas := UI.canvas(_pause)
	var card := UI.panel(canvas, Rect2(49, 274, 478, 475), "pause-card")
	card.name = "PauseCard"
	UI.image(card, Rect2(17, 17, 444, 139), UI.ASSETS + "pause.webp")
	UI.caption(card, Rect2(27, 166, 424, 66), "练习暂停", 40).name = "Title"
	_resume = UI.button(card, Rect2(27, 245, 424, 58), "继续练习", _set_pause.bind(false), true)
	_resume.name = "Resume"
	var restart := UI.button(card, Rect2(27, 317, 424, 58), "从头练习", _restart)
	restart.name = "Restart"
	var back := UI.button(card, Rect2(27, 389, 424, 58), "返回地图", _leave)
	back.name = "ExitMap"
	UI.cycle_focus([_resume, restart, back])
	_pause.hide()

func _restart() -> void:
	if _terminal:
		return
	_stop_treatment_transition()
	_story.stop()
	_coach.hide()
	_step = 0
	_elapsed = 0.0
	_pressure_left = 0.0
	_phase = Phase.STORY
	_backdrop.texture = UI.ui_texture("story-background")
	_clinic_room.hide()
	_clinic.hide()
	_dressings.hide()
	_wound.hide()
	_story.show()
	_story.start(_reduced, bool(_entry.get("muted", false)))
	_set_pause(false)

func _enter_clinic() -> void:
	_story.hide()
	_phase = Phase.NOSE
	_clinic_room.show()
	_clinic.show()
	_show_nose_step()
	_action.grab_focus()

func _show_nose_step() -> void:
	var card: Dictionary = _copy.nose_steps[_step]
	_set_clinic_art(str(card.art))
	_step_label.text = card.title
	_instruction.text = card.hint
	_action.text = card.action
	_wrong_action.visible = _step < 2
	_wrong_action.text = "让小宇仰头" if _step == 0 else "捏住鼻梁"
	_action.position.x = 266.0 if _wrong_action.visible else 23.0
	_action.size.x = 231.0 if _wrong_action.visible else 474.0
	_action.show()
	_progress.hide()

func _set_clinic_art(art: String) -> void:
	var texture := load(UI.ASSETS + art + ".webp") as Texture2D
	if texture:
		_clinic_art.texture = texture

func _select_wrong_nose() -> void:
	if _phase == Phase.NOSE and _step < 2:
		_show_coach("lean" if _step == 0 else "pinch")

func _clinic_action() -> void:
	if _paused or _hidden or _editing or _terminal or _coach.visible:
		return
	if _phase != Phase.NOSE or _pressure_left > 0.0:
		return
	match _step:
		0:
			_step = 1
			_show_nose_step()
		1:
			_set_clinic_art("pinch")
			_pressure_left = float(_copy.pressure_seconds)
			_action.hide()
			_wrong_action.hide()
			_progress.value = 0
			_progress.show()
			_update_pressure()
		2:
			_set_clinic_art("stopped")
			_step_label.text = "鼻血止住了"
			_instruction.text = "接下来检查膝盖和手肘的擦伤。"
			_action.text = "查看膝盖"
			_step = 3
		3:
			_open_wound("knee")
	cue_requested.emit("correct")

func _update_pressure() -> void:
	var duration := float(_copy.pressure_seconds)
	var minutes := int(_copy.simulated_minutes)
	var elapsed := duration - _pressure_left
	_instruction.text = "用嘴呼吸，持续按压。\n模拟时间 %d / %d 分钟" % [floori(elapsed / duration * minutes), minutes]
	_progress.value = elapsed

func _process(delta: float) -> void:
	if _paused or _hidden or _editing or _terminal or _phase in [Phase.STORY, Phase.COMPLETE]:
		return
	if _coach.visible:
		if _coach_fade < 1.0:
			_coach_fade = minf(1.0, _coach_fade + delta * 4.0)
			_coach_portrait.modulate.a = _coach_fade
		return
	_elapsed += delta
	if _pressure_left > 0.0:
		_pressure_left = maxf(0, _pressure_left - delta)
		_update_pressure()
		if _pressure_left == 0.0:
			_step = 2
			_show_nose_step()

func _stop_treatment_transition() -> void:
	if _treatment_tween != null and _treatment_tween.is_valid():
		_treatment_tween.kill()

func _open_wound(site: String) -> void:
	_phase = Phase.WOUND
	_backdrop.texture = UI.ui_texture("wound-background")
	_clinic_room.hide()
	_clinic.hide()
	_wound.show()
	var focus := Vector2(0.5, 0.61) if site == "elbow" else Vector2(0.5, 0.5)
	_wound.setup(site, _reduced, focus)
	_stop_treatment_transition()
	_wound.modulate.a = 1.0
	if not _reduced:
		_wound.modulate.a = 0.0
		_treatment_tween = create_tween()
		_treatment_tween.tween_property(_wound, "modulate:a", 1.0, 0.28)

func _advance_wounds() -> void:
	if _phase != Phase.WOUND:
		return
	cue_requested.emit("correct")
	if _step == 3:
		_step = 4
		_open_wound("elbow")
	else:
		_wound.hide()
		_clinic_room.hide()
		_clinic.hide()
		_dressings.show()
		_phase = Phase.COMPLETE
		_backdrop.texture = UI.ui_texture("story-background")
		_story.start_outro()

func _finish() -> void:
	if _phase == Phase.COMPLETE and not _terminal:
		_terminal = true
		finished.emit(true, _elapsed)

func _unhandled_input(event: InputEvent) -> void:
	if not _terminal and not _editing and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_set_pause(not _paused)

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_hidden = true
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_hidden = false
		NOTIFICATION_ENABLED:
			_editing = false
		_:
			return
	if is_node_ready():
		_sync_suspension()

func _set_pause(on: bool) -> void:
	_paused = on
	_pause.visible = on
	if on:
		_resume.grab_focus()
	elif _coach.visible:
		_coach_continue.grab_focus()
	elif _phase in [Phase.STORY, Phase.COMPLETE]:
		_story.focus_action()
	elif _phase == Phase.NOSE and _action.visible:
		_action.grab_focus()
	else:
		_pause_button.grab_focus()
	_sync_suspension()

func _sync_suspension() -> void:
	var suspended := _paused or _hidden or _editing or _terminal
	_story.set_suspended(suspended)
	_voice.stream_paused = suspended
	_coach_continue.disabled = suspended
	_action.disabled = suspended or _coach.visible
	_wrong_action.disabled = suspended or _coach.visible
	_wound.set_interaction_paused(suspended or _coach.visible)
	if _treatment_tween != null and _treatment_tween.is_valid():
		if suspended:
			_treatment_tween.pause()
		else:
			_treatment_tween.play()

func prepare_layout_editing() -> void:
	_editing = true
	_sync_suspension()

func _leave() -> void:
	if not _terminal:
		_terminal = true
		_story.stop()
		exited.emit()

func result_detail() -> Dictionary:
	return {
		"title": "急救练习完成",
		"summary": _copy.summary,
		"sources": _copy.sources,
		"result_scene": RESULT,
	}

func prepare_result_backdrop() -> void:
	_story.stop()
	_coach.hide()
	_clinic_room.show()
	_clinic.show()
	if _phase != Phase.COMPLETE:
		_set_clinic_art("seated")
	for child: Node in _design.get_children():
		if child != _clinic and child is Control:
			child.hide()
	for child: Node in _clinic.get_children():
		if child != _portrait_frame and child is Control:
			child.hide()
