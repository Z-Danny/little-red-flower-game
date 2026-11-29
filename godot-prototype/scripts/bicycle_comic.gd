extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Catalog = preload("res://scripts/level_catalog.gd")
const ROAD_REPLAY_SHADER = preload("res://assets/bicycle_comic/tragedy/road_replay.gdshader")
const DESIGN := Vector2(576, 1024)
const MAIN_PANEL := Rect2(64, 112, 448, 672)
const CUT_DIRECTIONS := [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP, Vector2.RIGHT]
const CUTS := {"right": Vector2.RIGHT, "left": Vector2.LEFT, "up": Vector2.UP, "down": Vector2.DOWN, "cut": Vector2.ZERO}
const ACTION_HINTS := {"brake": "捏一下刹把", "blind_spot": "横划或点一下，换个角度", "emergency": "按下手机", "bookmark": "把书签移到书页上"}
const HOTSPOT_SIZE := Vector2(108, 104)
const NO_POINTER := -2
const REPRISE_PATH := "res://assets/bicycle_comic/reprise.ogg"
const END_SCENE := "res://scenes/bicycle_comic_end.tscn"
const INK := Color("30252c")
const PAPER := Color("fff3dc")
const WHITE := Color("fffaf0")
const MUTED_INK := Color("67504c")

var audio_muted := true
var _entry: Dictionary
var _story: Dictionary
var _frames: Array = []
var _textures: Array[Texture2D] = []
var _alternates: Dictionary = {}
var _placed_art: Dictionary = {}
var _completed: Dictionary = {}
var _step := 0
var _elapsed := 0.0
var _done := false
var _reduced_motion := false
var _motion: Tween
var _music_unlocked := not OS.has_feature("web")
var _window_active := true
var _frame_rect := Rect2(Vector2.ZERO, MAIN_PANEL.size)
var _bookmark_armed := false
var _gesture_pointer := NO_POINTER
var _gesture_start := Vector2.ZERO
var _normal_track: AudioStream
var _reprise_track: AudioStream

var _design: Control
var _panels: Control
var _accent: ColorRect
var _art: TextureRect
var _outgoing: TextureRect
var _speaker: Label
var _dialogue: Label
var _progress: Label
var _previous: Button
var _advance: Button
var _hotspot: Button
var _target: Button
var _action_hint: Label
var _road_replay := ShaderMaterial.new()
var _bookmark_ghost: Panel
var _call_panel: Control
var _call_body: Label
var _call_close: Button
var _modal: Control
var _modal_title: Label
var _modal_resume: Button
var _modal_restart: Button
var _modal_back: Button

@onready var _music: AudioStreamPlayer = $ComicMusic

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_story = Catalog.read_json(str(_entry.get("content_path", "res://data/bicycle_comic.json")))
	_frames = _story.get("frames", [])
	for index in _frames.size():
		var frame: Dictionary = _frames[index]
		_textures.append(load(frame.art) as Texture2D)
		var action: Dictionary = frame.get("action", {})
		var alternate_path: String = action.get("alternate_art", "")
		if not alternate_path.is_empty():
			_alternates[index] = load(alternate_path) as Texture2D
		var placed_path: String = action.get("after_art", "")
		if not placed_path.is_empty():
			_placed_art[index] = load(placed_path) as Texture2D
	_reduced_motion = bool(_entry.get("reduced_motion", false))
	_build_page()
	_build_modal()
	resized.connect(_layout)
	_layout()
	if _textures.is_empty() or _textures.has(null) or _alternates.values().has(null) or _placed_art.values().has(null):
		set_process(false)
		_modal_title.text = "漫画没能全部载入"
		_modal_resume.hide()
		_modal_restart.hide()
		_modal.show()
		_modal_back.grab_focus()
		return
	var loop_track := _music.stream as AudioStreamOggVorbis
	if loop_track != null:
		loop_track.loop = true
	_normal_track = _music.stream
	if ResourceLoader.exists(REPRISE_PATH):
		_reprise_track = load(REPRISE_PATH) as AudioStream
	_restart()

func _prefers_static_cut() -> bool:
	if _reduced_motion:
		return true
	if not OS.has_feature("web") or not Engine.has_singleton("JavaScriptBridge"):
		return false
	var browser := JavaScriptBridge.get_interface("window")
	if browser == null or browser.matchMedia == null:
		return false
	var preference: JavaScriptObject = browser.matchMedia("(prefers-reduced-motion: reduce)")
	return preference != null and bool(preference.matches)

func _layout() -> void:
	var ratio := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_design.scale = Vector2.ONE * ratio
	_design.position = (size - DESIGN * ratio) * 0.5
	_modal.scale = _design.scale
	_modal.position = _design.position

func _build_page() -> void:
	_road_replay.shader = ROAD_REPLAY_SHADER
	var surround := ColorRect.new()
	surround.color = INK
	surround.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(surround)
	surround.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_design = Control.new()
	_design.name = "Comic"
	add_child(_design)
	_design.size = DESIGN
	_design.mouse_filter = MOUSE_FILTER_IGNORE
	_block(_design, Rect2(Vector2.ZERO, DESIGN), PAPER)
	_block(_design, Rect2(28, 98, 520, 2), INK)
	_block(_design, Rect2(28, 910, 520, 2), INK)

	var back := _button(_design, "Back", Rect2(28, 37, 60, 54), "‹", WHITE)
	back.accessibility_name = "返回地图"
	back.pressed.connect(_leave)
	var pause := _button(_design, "Pause", Rect2(488, 37, 60, 54), "Ⅱ", WHITE)
	pause.accessibility_name = "暂停"
	pause.pressed.connect(_pause)
	var title := _label(_design, "Title", Rect2(101, 34, 374, 58), 37, INK)
	title.text = str(_story.get("story_title", _entry.get("title", "骑行出发检查")))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_panels = Control.new()
	_panels.name = "Panels"
	_panels.mouse_filter = MOUSE_FILTER_IGNORE
	_design.add_child(_panels)
	_accent = _block(_panels, Rect2(MAIN_PANEL.position + Vector2(8, 8), MAIN_PANEL.size), Color("edbc75"))
	var art_window := Control.new()
	art_window.name = "ArtWindow"
	art_window.clip_contents = true
	_place(_panels, art_window, MAIN_PANEL)
	var art_rect := Rect2(Vector2.ZERO, MAIN_PANEL.size)
	_outgoing = _picture(art_window, "OutgoingFrame", art_rect)
	_art = _picture(art_window, "CurrentFrame", art_rect)
	_art.set_meta(&"page_layout_selectable", true)
	for picture in [_outgoing, _art]:
		var edge := Panel.new()
		edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		picture.add_child(edge)
		edge.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		edge.add_theme_stylebox_override("panel", _box(Color.TRANSPARENT, 0, 4))
	_speech_box()
	_block(_panels, Rect2(151, 824, 2, 42), Color("dfc6a5"))
	_speaker = _label(_panels, "Speaker", Rect2(71, 824, 76, 42), 19, MUTED_INK)
	_speaker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dialogue = _label(_panels, "Dialogue", Rect2(164, 807, 334, 77), 23, INK)
	_dialogue.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dialogue.set_meta(&"page_layout_dynamic_text", true)
	_dialogue.set_meta(&"page_layout_selectable", true)

	_previous = _button(_design, "Previous", Rect2(30, 929, 128, 53), "‹  上一格", WHITE, 22)
	_previous.pressed.connect(_go_back)
	_advance = _button(_design, "Advance", Rect2(338, 929, 208, 53), "下一格  ›", Color("f6c470"), 24)
	_advance.pressed.connect(_advance_frame)
	_progress = _label(_design, "Progress", Rect2(202, 941, 172, 28), 19, MUTED_INK)
	_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


	_hotspot = _make_hotspot("StoryAction")
	_hotspot.pressed.connect(_activate_action)
	_hotspot.button_down.connect(func() -> void:
		if _action().get("type") == "brake":
			_hotspot.self_modulate = Color("ffca80")
	)
	_hotspot.button_up.connect(func() -> void: _hotspot.self_modulate = Color.WHITE)
	_target = _make_hotspot("BookmarkTarget")
	_target.accessibility_name = "把书签放到这里"
	_target.text = "＋"
	_target.pressed.connect(_place_bookmark)
	_action_hint = _label(_design, "ActionHint", Rect2(315, 930, 231, 52), 20, MUTED_INK)
	_action_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bookmark_ghost = Panel.new()
	_place(_design, _bookmark_ghost, Rect2(0, 0, 26, 70))
	_bookmark_ghost.add_theme_stylebox_override("panel", _box(Color("e4ae79"), 4, 3))
	var star := _label(_bookmark_ghost, "Star", Rect2(0, 4, 26, 25), 17, INK)
	star.text = "★"
	star.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bookmark_ghost.hide()
	_build_call()

func _make_hotspot(node_name: String) -> Button:
	var hotspot := _button(_design, node_name, Rect2(Vector2.ZERO, HOTSPOT_SIZE), "", WHITE, 27)
	hotspot.pivot_offset = HOTSPOT_SIZE * 0.5
	hotspot.add_theme_stylebox_override("normal", _box(Color("fff3dc26"), 52, 3, WHITE))
	hotspot.add_theme_stylebox_override("hover", _box(Color("fff3dc55"), 52, 4, WHITE))
	hotspot.add_theme_stylebox_override("pressed", _box(Color("fff3dc80"), 52, 4, WHITE))
	hotspot.add_theme_stylebox_override("disabled", _box(Color("fff3dc14"), 52, 2, WHITE))
	for color_name in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		hotspot.add_theme_color_override(color_name, WHITE)
	hotspot.add_theme_color_override("font_outline_color", INK)
	hotspot.add_theme_constant_override("outline_size", 5)
	return hotspot

func _build_call() -> void:
	_call_panel = Control.new()
	_call_panel.name = "SimulatedCall"
	_place(_design, _call_panel, Rect2(Vector2.ZERO, DESIGN))
	var shade := _block(_call_panel, MAIN_PANEL, Color("30252cbb"))
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	var card := Panel.new()
	_place(_call_panel, card, Rect2(82, 216, 412, 431))
	card.add_theme_stylebox_override("panel", _box(PAPER, 22, 3))
	var heading := _label(_call_panel, "CallTitle", Rect2(116, 236, 344, 54), 29, INK)
	heading.text = "120　模拟通话"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_call_body = _label(_call_panel, "CallDialogue", Rect2(112, 302, 352, 229), 23, INK)
	_call_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_call_close = _button(_call_panel, "ContinueAfterCall", Rect2(152, 544, 272, 58), "继续阅读", Color("ead4b8"), 24)
	_call_close.pressed.connect(_close_call)
	_call_panel.hide()

func _build_modal() -> void:
	_modal = Control.new()
	_modal.name = "PauseOverlay"
	add_child(_modal)
	_modal.size = DESIGN
	var shade := _block(_modal, Rect2(Vector2.ZERO, DESIGN), Color("30252caa"))
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	var card := Panel.new()
	_place(_modal, card, Rect2(74, 316, 428, 403))
	card.add_theme_stylebox_override("panel", _box(PAPER, 22, 3))
	_modal_title = _label(_modal, "Title", Rect2(94, 352, 388, 57), 34, INK)
	_modal_title.text = "故事暂停"
	_modal_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_modal_resume = _button(_modal, "Resume", Rect2(132, 435, 312, 63), "继续阅读", Color("f6c470"), 25)
	_modal_resume.pressed.connect(_resume)
	_modal_restart = _button(_modal, "Restart", Rect2(132, 520, 312, 63), "从头看", WHITE, 25)
	_modal_restart.pressed.connect(_restart)
	_modal_back = _button(_modal, "ExitMap", Rect2(132, 605, 312, 63), "返回地图", WHITE, 25)
	_modal_back.pressed.connect(_leave)
	_modal.hide()

func _speech_box() -> void:
	var shadow := Panel.new()
	_place(_panels, shadow, Rect2(64, 809, 456, 85))
	shadow.add_theme_stylebox_override("panel", _box(Color("d5a86b"), 17))
	var bubble := Panel.new()
	_place(_panels, bubble, Rect2(59, 802, 456, 85))
	bubble.add_theme_stylebox_override("panel", _box(WHITE, 17, 3))
	bubble.draw.connect(func() -> void:
		bubble.draw_colored_polygon(PackedVector2Array([Vector2(42, 2), Vector2(53, -15), Vector2(68, 2)]), WHITE)
		bubble.draw_polyline(PackedVector2Array([Vector2(42, 2), Vector2(53, -15), Vector2(68, 2)]), INK, 3, true)
	)

func _process(delta: float) -> void:
	if not _done and not _modal.visible:
		_elapsed += delta

func _input(event: InputEvent) -> void:
	if _done or not is_instance_valid(_modal):
		return
	var pressed: bool = (
		(event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed)
		or (event is InputEventScreenTouch and event.pressed)
		or (event is InputEventKey and event.pressed and not event.echo)
	)
	if pressed and not _music_unlocked:
		_music_unlocked = true
		_window_active = true
		_sync_music()
	if not _can_act() or not _hotspot.visible:
		return
	var action_type: String = _action().get("type", "")
	if action_type == "blind_spot" and (event.is_action_pressed(&"ui_left") or event.is_action_pressed(&"ui_right")):
		_activate_action()
		get_viewport().set_input_as_handled()
		return
	if action_type == "blind_spot" or action_type == "bookmark":
		_action_gesture(event, action_type)

func _action_gesture(event: InputEvent, action_type: String) -> void:
	var pointer := NO_POINTER
	var screen_point := Vector2.ZERO
	var is_motion := false
	var pressed := false
	if event is InputEventScreenTouch:
		pointer = event.index
		screen_point = event.position
		pressed = event.pressed
	elif event is InputEventScreenDrag:
		pointer = event.index
		screen_point = event.position
		is_motion = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		pointer = -1
		screen_point = event.position
		pressed = event.pressed
	elif event is InputEventMouseMotion:
		pointer = -1
		screen_point = event.position
		is_motion = true
	else:
		return
	var point := _design.get_global_transform_with_canvas().affine_inverse() * screen_point
	var hotspot := Rect2(_hotspot.position, _hotspot.size)
	if pressed:
		if _gesture_pointer != NO_POINTER:
			return
		if not hotspot.has_point(point) and (action_type != "blind_spot" or not MAIN_PANEL.has_point(point)):
			return
		_gesture_pointer = pointer
		_gesture_start = point
	elif pointer != _gesture_pointer:
		return
	elif is_motion:
		if action_type == "bookmark" and (point - _gesture_start).length() >= 15.0:
			if _placed_art.has(_step):
				_art.texture = _placed_art[_step]
			var inset := _bookmark_ghost.size * 0.5
			_bookmark_ghost.position = point.clamp(MAIN_PANEL.position + inset, MAIN_PANEL.end - inset) - inset
			_bookmark_ghost.show()
	else:
		var movement := point - _gesture_start
		var dragged := _bookmark_ghost.visible
		_cancel_gesture()
		if action_type == "blind_spot":
			if absf(movement.x) > maxf(40.0, absf(movement.y)) or (movement.length() < 18.0 and hotspot.has_point(point)):
				_activate_action()
		elif dragged and Rect2(_target.position, _target.size).has_point(point):
			_complete_action()
		elif movement.length() < 18.0 and hotspot.has_point(point):
			_activate_action()
	get_viewport().set_input_as_handled()

func _cancel_gesture() -> void:
	if _gesture_pointer != NO_POINTER:
		_bookmark_ghost.hide()
		if _placed_art.has(_step) and not _completed.has(_step):
			_art.texture = _textures[_step]
	_gesture_pointer = NO_POINTER

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_window_active = false
		if is_instance_valid(_bookmark_ghost):
			_cancel_gesture()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_window_active = true
	else:
		return
	if is_node_ready() and is_instance_valid(_modal):
		_sync_music()

func _sync_music() -> void:
	var mode := str(_frames[_step].get("music", "normal")) if _step < _frames.size() else "silent"
	if mode == "silent":
		_music.stop()
		return
	var track := _reprise_track if mode == "reprise" and _reprise_track != null else _normal_track
	if _music.stream != track:
		_music.stop()
		_music.stream = track
	_music.volume_db = {"quiet": -16.0, "reprise": -2.0}.get(mode, -1.5)
	var active := _music_unlocked and _window_active and not _done and not _modal.visible
	if active and track != null and not _music.playing:
		_music.play()
	if _music.playing:
		_music.stream_paused = not active

func _unhandled_input(event: InputEvent) -> void:
	if _done or _textures.is_empty() or _textures.has(null) or not event.is_action_pressed(&"ui_cancel"):
		return
	if _modal.visible:
		_resume()
	else:
		_pause()
	get_viewport().set_input_as_handled()

func _restart() -> void:
	_stop_motion()
	_step = 0
	_elapsed = 0.0
	_done = false
	_completed.clear()
	_bookmark_armed = false
	_call_panel.hide()
	_modal.hide()
	_design.process_mode = Node.PROCESS_MODE_INHERIT
	_music.stop()
	_render()

func _action() -> Dictionary:
	var frame: Dictionary = _frames[_step]
	if frame.has("brake_center"):
		return {"type": "brake", "center": frame.brake_center}
	return frame.get("action", {})

func _action_pending() -> bool:
	return not _completed.has(_step) and ACTION_HINTS.has(_action().get("type"))

func _render(direction := Vector2.ZERO) -> void:
	var frame: Dictionary = _frames[_step]
	var action := _action()
	var previous_art := _art.texture
	var previous_material := _art.material
	var previous_rect := Rect2(_art.position, _art.size)
	_frame_rect = Rect2(Vector2.ZERO, MAIN_PANEL.size)
	if frame.get("layout") == "wide":
		_frame_rect = Rect2(0, 178, MAIN_PANEL.size.x, 316)
	_set_art_rect(_art, _frame_rect)
	var alternate: bool = action.get("type") == "blind_spot" and _completed.has(_step) and _alternates.has(_step)
	_art.texture = _alternates[_step] if alternate else _textures[_step]
	_art.material = _road_replay if frame.get("monochrome", false) else null
	if _completed.has(_step) and _placed_art.has(_step):
		_art.texture = _placed_art[_step]
	var dialogue := str(frame.dialogue)
	if _completed.has(_step):
		if alternate:
			dialogue = str(action.get("alternate_dialogue", dialogue))
		elif action.get("type") != "emergency":
			dialogue = str(action.get("after_dialogue", dialogue))
	_art.accessibility_name = "%s。%s" % [frame.speaker, dialogue]
	_speaker.text = str(frame.speaker)
	_dialogue.text = dialogue
	_accent.color = Color(str(frame.get("accent", "edbc75")))
	_accent.position = MAIN_PANEL.position + _frame_rect.position + Vector2(8, 8)
	_accent.size = _frame_rect.size
	_progress.text = "%d / %d" % [_step + 1, _frames.size()]
	_previous.visible = _step > 0
	_advance.text = "合上漫画  ›" if _step == _frames.size() - 1 else "下一格  ›"
	_hotspot.self_modulate = Color.WHITE
	_sync_music()
	if direction != Vector2.ZERO and not _prefers_static_cut() and previous_art != null:
		_hide_actions()
		_previous.disabled = true
		_advance.disabled = true
		_animate_cut(previous_art, previous_material, previous_rect, direction)
	else:
		_show_frame_controls()

func _set_art_rect(picture: TextureRect, bounds: Rect2) -> void:
	picture.position = bounds.position
	picture.size = bounds.size
	picture.pivot_offset = bounds.size * 0.5

func _art_point(coordinates: Array) -> Vector2:
	var art_size := _art.texture.get_size()
	var cover_scale := maxf(_frame_rect.size.x / art_size.x, _frame_rect.size.y / art_size.y)
	var art_extent := art_size * cover_scale
	var offset := (_frame_rect.size - art_extent) * 0.5
	var point := offset + art_extent * Vector2(coordinates[0], coordinates[1])
	var inset := HOTSPOT_SIZE * 0.5
	return MAIN_PANEL.position + _frame_rect.position + point.clamp(inset, _frame_rect.size - inset)

func _animate_cut(previous_art: Texture2D, previous_material: Material, previous_rect: Rect2, direction: Vector2) -> void:
	var travel := MAIN_PANEL.size * direction
	var axis := direction.abs()
	_outgoing.texture = previous_art
	_outgoing.material = previous_material
	_set_art_rect(_outgoing, previous_rect)
	_outgoing.show()
	_art.position = _frame_rect.position + travel
	_art.scale = Vector2.ONE - axis * 0.10
	_motion = create_tween().set_parallel()
	_motion.tween_property(_outgoing, "position", previous_rect.position - travel, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_motion.tween_property(_outgoing, "scale", Vector2.ONE - axis * 0.17, 0.30).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_motion.tween_property(_art, "position", _frame_rect.position - travel * 0.025, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.tween_property(_art, "scale", Vector2.ONE + axis * 0.06, 0.30).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.chain().tween_property(_art, "position", _frame_rect.position, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.parallel().tween_property(_art, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.chain().tween_callback(_finish_cut)

func _finish_cut() -> void:
	_motion = null
	_reset_cut()
	_show_frame_controls()

func _hide_actions() -> void:
	_hotspot.hide()
	_target.hide()
	_action_hint.hide()
	_cancel_gesture()

func _show_frame_controls() -> void:
	_previous.disabled = false
	_advance.disabled = false
	var pending := _action_pending()
	var action := _action()
	_advance.visible = not pending
	_hotspot.visible = pending
	_action_hint.visible = pending
	_target.visible = pending and action.get("type") == "bookmark"
	_target.disabled = not _bookmark_armed
	if action.get("type") == "bookmark" and _completed.has(_step):
		_bookmark_ghost.position = _art_point(action.get("target", [0.68, 0.55])) - _bookmark_ghost.size * 0.5
		_bookmark_ghost.show()
	if pending:
		var action_type: String = action.type
		var hint := str(action.get("hint", ACTION_HINTS[action_type]))
		_action_hint.text = "现在把书签放到书页上" if _bookmark_armed else hint
		if action_type == "blind_spot":
			_action_hint.text = "横划画面或点按"
		_hotspot.accessibility_name = hint
		_hotspot.text = str(action.get("label", {"blind_spot": "↔", "emergency": "青榆路", "bookmark": "▮"}.get(action_type, "")))
		_hotspot.position = _art_point(action.get("center", [0.5, 0.5])) - _hotspot.size * 0.5
		if _target.visible:
			_target.position = _art_point(action.get("target", [0.68, 0.55])) - _target.size * 0.5
	_focus_current_action()

func _focus_current_action() -> void:
	if _call_panel.visible:
		_call_close.grab_focus()
	elif _target.visible and not _target.disabled:
		_target.grab_focus()
	elif _hotspot.visible:
		_hotspot.grab_focus()
	elif _advance.visible and not _advance.disabled:
		_advance.grab_focus()

func _activate_action() -> void:
	if not _can_act() or not _hotspot.visible:
		return
	var action := _action()
	match action.get("type"):
		"brake":
			_complete_action()
			if not action.has("after_dialogue"):
				_advance_frame()
		"blind_spot":
			_complete_action()
		"emergency":
			_show_call(action)
		"bookmark":
			_bookmark_armed = true
			_show_frame_controls()

func _show_call(action: Dictionary) -> void:
	_hide_actions()
	_previous.disabled = true
	var question := str(action.get("operator_dialogue", "你在哪里？发生了什么？"))
	var report := str(action.get("after_dialogue", "我看一下街牌，马上告诉你。"))
	_call_body.text = "接线员：%s\n\n你：%s" % [question, report]
	_call_panel.show()
	_call_close.grab_focus()

func _close_call() -> void:
	if not _call_panel.visible or _modal.visible:
		return
	_call_panel.hide()
	_complete_action()

func _place_bookmark() -> void:
	if _can_act() and _target.visible and _bookmark_armed:
		_complete_action()

func _complete_action() -> void:
	_completed[_step] = true
	_bookmark_armed = false
	_cancel_gesture()
	_render()

func _advance_frame() -> void:
	if not _can_act() or _action_pending():
		return
	if _step == _frames.size() - 1:
		_done = true
		_music.stop()
		finished.emit(true, _elapsed)
	else:
		_flip_to(_step + 1)

func _go_back() -> void:
	if not _can_act() or _step == 0:
		return
	_flip_to(_step - 1)

func _flip_to(next_step: int) -> void:
	_stop_motion()
	var index := mini(_step, next_step)
	var entering: Dictionary = _frames[index + 1]
	var direction: Vector2 = CUTS.get(entering.get("transition"), CUT_DIRECTIONS[index % CUT_DIRECTIONS.size()])
	if next_step < _step:
		direction = -direction
	_step = next_step
	_bookmark_armed = false
	if str(_frames[_step].get("music", "normal")) == "normal":
		cue_requested.emit("tap")
	_render(direction)

func _can_act() -> bool:
	return not _done and not _modal.visible and not _call_panel.visible and (_motion == null or not _motion.is_running())

func _stop_motion() -> void:
	if _motion != null:
		_motion.kill()
		_motion = null
	_cancel_gesture()
	_bookmark_ghost.hide()
	_reset_cut()

func _reset_cut() -> void:
	_outgoing.hide()
	_outgoing.texture = null
	_outgoing.position = Vector2.ZERO
	_outgoing.scale = Vector2.ONE
	_art.position = _frame_rect.position
	_art.scale = Vector2.ONE

func _pause() -> void:
	if _done or _modal.visible:
		return
	if _motion != null and _motion.is_running():
		_motion.pause()
	_cancel_gesture()
	_design.process_mode = Node.PROCESS_MODE_DISABLED
	_modal.show()
	_sync_music()
	_modal_resume.grab_focus()

func _resume() -> void:
	_modal.hide()
	_sync_music()
	_design.process_mode = Node.PROCESS_MODE_INHERIT
	if _motion != null and _motion.is_valid():
		_motion.play()
	_focus_current_action()

func _leave() -> void:
	if not _done:
		_done = true
		_stop_motion()
		_music.stop()
		exited.emit()

func result_detail() -> Dictionary:
	var detail := {"summary": _story.summary, "sources": _story.sources, "safe_art": _textures[maxi(0, _textures.size() - 2)]}
	if ResourceLoader.exists(END_SCENE, "PackedScene"):
		detail["result_scene"] = load(END_SCENE) as PackedScene
	return detail

func _place(parent: Control, node: Control, rect: Rect2) -> void:
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(node)
	node.position = rect.position
	node.size = rect.size

func _block(parent: Control, rect: Rect2, color: Color) -> ColorRect:
	var block := ColorRect.new()
	block.color = color
	_place(parent, block, rect)
	return block

func _picture(parent: Control, node_name: String, rect: Rect2) -> TextureRect:
	var picture := TextureRect.new()
	picture.name = node_name
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_place(parent, picture, rect)
	return picture

func _label(parent: Control, node_name: String, rect: Rect2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = node_name
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(parent, label, rect)
	return label

func _button(parent: Control, node_name: String, rect: Rect2, copy: String, fill: Color, font_size := 31) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = copy
	button.add_theme_font_size_override("font_size", font_size)
	for state in ["normal", "hover", "pressed", "focus"]:
		button.add_theme_color_override("font_color" if state == "normal" else "font_" + state + "_color", INK)
	button.add_theme_stylebox_override("normal", _box(fill, 17, 2))
	button.add_theme_stylebox_override("hover", _box(fill.lightened(0.17), 17, 2))
	button.add_theme_stylebox_override("pressed", _box(fill.darkened(0.12), 17, 2))
	button.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, 17, 3, Color("a66138")))
	_place(parent, button, rect)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return button

func _box(fill: Color, corner: int, border := 0, stroke := INK) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = stroke
	style.set_border_width_all(border)
	style.set_corner_radius_all(corner)
	return style
