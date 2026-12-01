extends "res://scripts/nosebleed.gd"

const ART := "res://assets/sprain_practice/"
var photograph: TextureRect
var pack: TextureRect
var dragging := false
var drag_delta := Vector2.ZERO
var dock := Vector2(65, 660)
var target := Rect2(144, 486, 149, 145)

func _ready() -> void:
	_copy = Catalog.read_json(_entry.content_path).levels[_entry.id]
	_voice = AudioStreamPlayer.new()
	add_child(_voice)
	_design = UI.canvas(self)
	_design.name = "Design"
	_clinic = UI.layer(_design)
	photograph = UI.image(_clinic, Rect2(10, 186, 556, 625), "")
	photograph.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var guide := UI.panel(_clinic, Rect2(28, 101, 520, 78), "clinic-step")
	_step_label = UI.caption(guide, Rect2(24, 0, 472, 78), "", 28)
	var footer := UI.panel(_clinic, Rect2(28, 817, 520, 184), "clinic-footer")
	_instruction = UI.caption(footer, Rect2(23, 10, 474, 80), "", 24, UI.CREAM, true)
	_wrong_action = UI.button(footer, Rect2(23, 101, 222, 62), "", _correction)
	_action = UI.button(footer, Rect2(253, 101, 244, 62), "", _advance, true)
	pack = UI.image(_clinic, Rect2(dock, Vector2(126,126)), ART+"cold-pack.webp")
	pack.mouse_filter = MOUSE_FILTER_STOP
	pack.mouse_default_cursor_shape = CURSOR_DRAG
	pack.gui_input.connect(_grab_pack)
	_build_coach()
	_coach_portrait.texture = preload("res://assets/photo_story/coach.webp")
	_build_header()
	_design.get_node("Header/Title").text = _entry.title
	_build_pause()
	_restart()

func _restart() -> void:
	_step = 0
	_elapsed = 0
	_terminal = false
	_phase = Phase.NOSE
	_coach.hide()
	_set_pause(false)
	_render()

func _render() -> void:
	var stage: Dictionary = _copy.steps[_step]
	_step_label.text = stage.title
	_instruction.text = stage.hint
	_action.text = stage.action
	_wrong_action.text = stage.wrong
	photograph.texture = load(ART + stage.art + ".webp")
	pack.visible = _step == 1
	pack.position = dock
	dragging = false
	_action.grab_focus()

func _advance() -> void:
	if _paused or _terminal or _coach.visible: return
	if _step == 1:
		_instruction.text = "把左下角包好布的冷袋拖到脚踝上。"
		pack.modulate = Color.WHITE
		return
	_next_step()

func _next_step() -> void:
	cue_requested.emit("correct")
	_step += 1
	if _step == _copy.steps.size():
		_phase = Phase.COMPLETE
		_finish()
	else:
		_render()

func _correction() -> void:
	dragging = false
	pack.position = dock
	_coach_caption.text = _copy.steps[_step].feedback
	_coach_fade = 1.0
	_coach.show()
	_sync_suspension()
	_coach_continue.grab_focus()
	cue_requested.emit("wrong")

func _grab_pack(event: InputEvent) -> void:
	if _paused or _terminal or _coach.visible or _step != 1: return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			drag_delta = _design.get_local_mouse_position() - pack.position
			dragging = true
		elif dragging:
			dragging = false
			if target.has_point(_design.get_local_mouse_position()):
				_next_step()
			else:
				pack.position = dock
				_instruction.text = "冷袋还没贴到脚踝。隔着布，对准脚踝再放。"
		pack.accept_event()
	elif event is InputEventMouseMotion and dragging:
		pack.position = _design.get_local_mouse_position() - drag_delta
		pack.accept_event()

func _sync_suspension() -> void:
	var suspended := _paused or _hidden or _terminal or _editing
	if suspended:
		dragging = false
		pack.position = dock
	_coach_continue.disabled = suspended
	_action.disabled = suspended or _coach.visible
	_wrong_action.disabled = suspended or _coach.visible

func _leave() -> void:
	_terminal = true
	exited.emit()

func result_detail() -> Dictionary:
	return {"title":"扭伤现场救护完成", "summary":_copy.summary, "sources":_copy.sources,"safe_art":photograph.texture}

func prepare_result_backdrop() -> void:
	_design.hide()
