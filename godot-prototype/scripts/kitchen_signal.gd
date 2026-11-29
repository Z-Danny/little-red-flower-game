extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Art = preload("res://scripts/kitchen_sign_art.gd")
const KitchenPaddle = preload("res://scripts/kitchen_paddle.gd")
const Painted = preload("res://scripts/painted_chrome.gd")
const IntroClip = preload("res://scripts/safety_choices_clip.gd")
const PauseModal = preload("res://scripts/hunt_runner/hunt_modal.gd")
const INTRO_SCENE := preload("res://scenes/safety_choices_clip.tscn")
const STORY_GREEN := preload("res://assets/settlement_ui/failure/secondary-button.webp")
const RULES_CARD := preload("res://assets/kitchen_signal/rules-card.webp")
const WRONG_CARD := preload("res://assets/kitchen_signal/wrong-card.webp")
const COUNTDOWN_ART := preload("res://assets/kitchen_signal/countdown-chibi.webp")
const TIMEOUT_CARD := preload("res://assets/kitchen_signal/timeout-card.webp")
const RETRY_ART := preload("res://assets/kitchen_signal/timeout-retry.webp")
const CHOICE_SLIDE_SECONDS := 0.26
const PADDLE_FEEDBACK_SECONDS := 0.23
const KITCHEN_TOP := 94.0
const WRONG_PANEL_TOP := 680.0
const TIMEOUT_PANEL_TOP := 590.0
const CONTENT_PATH := "res://data/kitchen_signal.json"
const INK := Color("38291e")
const PAPER := Color("fcf1da")
const DARK := Color("433124")
const CREAM := Color("fff1d1")
const GREEN := Color("275a40")
const RED := Color("9f332d")
const HEADER_FILL := Color("30413bef")
const HEADER_EDGE := Color("a38d68")

enum Phase { START, ENTER, DECIDE, ACTION, FAILED, DONE }

class RuleMark extends Control:
	var allow := false

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.46
		draw_circle(center, radius, GREEN if allow else RED, true, -1, true)
		var points := PackedVector2Array([center + Vector2(-7, -6), center + Vector2(7, 6)])
		if allow:
			points = PackedVector2Array([center + Vector2(-8, 0), center + Vector2(-3, 5), center + Vector2(8, -6)])
		draw_polyline(points, Color.WHITE, 3.4, true)
		if not allow:
			draw_line(center + Vector2(-7, 6), center + Vector2(7, -6), Color.WHITE, 3.4, true)

var _entry: Dictionary = {}
var _content: Dictionary = {}
var _rounds: Array = []
var _phase := Phase.START
var _round_index := 0
var _elapsed := 0.0
var _deadline_msec := 0
var _paused_at_msec := 0
var _duration := 0.0
var _paused := false
var _last_focus: Control
var _transition: Tween
var _choice_target_x := Vector2.ZERO

var _interface: Control
var _art: Art
var _clock: TextureProgressBar
var _heading: Label
var _line: Label
var _red_card: Button
var _green_card: Button
var _action: Button
var _pause: Button
var _overlay: PauseModal
var _rules_window: ColorRect
var _rules_panel: Control
var _failure_window: ColorRect
var _failure_panel: Control
var _wrong_skin: TextureRect
var _timeout_skin: TextureRect
var _failure_title: Label
var _failure_reason: Label
var _retry: Button
var _intro_window: ColorRect

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_content = _read_content(str(_entry.get("content_path", CONTENT_PATH)))
	_rounds = _content.get("rounds", [])
	_build_interface()
	_show_start()
	if _rounds.is_empty():
		_heading.text = "暂时无法开始"
		_line.text = "这关的备餐情节未能载入。"
		_action.hide()
		_pause.hide()
		return
	_open_intro(_content.get("intro"))

func _open_intro(clip: Variant) -> void:
	if not IntroClip.is_valid(clip):
		return
	_action.hide()
	_intro_window = ColorRect.new()
	_intro_window.color = Color.TRANSPARENT
	_place(_intro_window, "Opening", Rect2(0, 0, 576, 1024), _interface, false)
	var intro := INTRO_SCENE.instantiate() as IntroClip
	var opening: Dictionary = clip.duplicate()
	opening["scene_stage"] = true
	intro.configure(opening, bool(_entry.get("muted", false)))
	intro.finished.connect(_finish_intro, CONNECT_ONE_SHOT)
	intro.name = "OpeningClip"
	_intro_window.add_child(intro)

func _finish_intro() -> void:
	_intro_window.hide()
	_intro_window.queue_free()
	_intro_window = null
	_action.show()
	_action.grab_focus()

func _read_content(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or not data.get("rounds") is Array or data.rounds.size() != 6:
		return {}
	for round_data: Variant in data.rounds:
		if not round_data is Dictionary or not round_data.get("safe") is bool:
			return {}
		for key: String in ["title", "line", "lesson"]:
			if not round_data.get(key) is String or round_data[key].is_empty():
				return {}
		var seconds: Variant = round_data.get("seconds")
		if not (seconds is float or seconds is int) or float(seconds) <= 0.0:
			return {}
		var action_seconds: Variant = round_data.get("action_seconds", 0.7)
		if not (action_seconds is float or action_seconds is int) or float(action_seconds) <= PADDLE_FEEDBACK_SECONDS:
			return {}
	return data

func _show_start() -> void:
	_heading.text = ""
	_line.text = ""
	_clock.hide()
	_action.text = "开始举牌"
	_action.show()
	_update_controls(false, true)
	_art.present(0, 0.0, "")

func _start_round(slide_choices := false) -> void:
	var round_data: Dictionary = _rounds[_round_index]
	_duration = float(round_data.seconds)
	_heading.text = ""
	_line.text = round_data.line
	_failure_window.hide()
	_action.hide()
	_update_timer(_duration)
	_position_clock()
	_clock.show()
	if slide_choices:
		_slide_round_choices()
	else:
		_begin_decision()

func _slide_round_choices() -> void:
	_phase = Phase.ENTER
	_choice_target_x = Vector2(_red_card.position.x, _green_card.position.x)
	_red_card.position.x = -_red_card.size.x
	_green_card.position.x = _interface.size.x
	_update_controls(false, true)
	_transition = create_tween().set_parallel()
	_transition.set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
	_transition.tween_property(_red_card, "position:x", _choice_target_x.x, CHOICE_SLIDE_SECONDS)
	_transition.tween_property(_green_card, "position:x", _choice_target_x.y, CHOICE_SLIDE_SECONDS)
	_transition.finished.connect(_begin_decision, CONNECT_ONE_SHOT)

func _begin_decision() -> void:
	_transition = null
	_phase = Phase.DECIDE
	_deadline_msec = Time.get_ticks_msec() + roundi(_duration * 1000.0)
	_update_controls(true, true)

func _process(_delta: float) -> void:
	if _paused or _phase != Phase.DECIDE:
		return
	var remaining := _remaining()
	if remaining <= 0.0:
		_judge(false, true)
	else:
		_update_timer(remaining)

func _remaining() -> float:
	return maxf(0.0, float(_deadline_msec - Time.get_ticks_msec()) / 1000.0)

func _update_timer(remaining: float) -> void:
	_clock.value = clampf(remaining / _duration, 0.0, 1.0)
	_art.present(_round_index, 1.0 - _clock.value, "")

func _position_clock() -> void:
	var center := _art.get_transform() * _art.countdown_anchor()
	_clock.position = center - _clock.size * 0.5

func _raise_card(allow: bool, from_keyboard := false) -> void:
	if _phase != Phase.DECIDE or _paused:
		return
	var timed_out := _remaining() <= 0.0
	if from_keyboard and not timed_out:
		var chosen := _green_card if allow else _red_card
		(chosen.get_node("Paddle") as KitchenPaddle).raise_sign()
	_judge(allow, timed_out)

func _judge(allow: bool, timed_out: bool) -> void:
	var round_data: Dictionary = _rounds[_round_index]
	_elapsed += _duration - _remaining()
	if not timed_out and allow == round_data.safe:
		cue_requested.emit("correct")
		_play_correct_action(allow, float(round_data.get("action_seconds", 0.7)))
		return

	_phase = Phase.FAILED
	if timed_out:
		_clock.value = 0.0
		_art.present(_round_index, 1.0, "")
	_art.present(_round_index, 0.0, "fail")
	_clock.visible = timed_out
	_update_controls(false, false)
	_heading.text = ""
	_line.text = ""
	var panel_top := TIMEOUT_PANEL_TOP if timed_out else WRONG_PANEL_TOP
	_failure_panel.position.y = panel_top - _failure_window.position.y
	_wrong_skin.visible = not timed_out
	_timeout_skin.visible = timed_out
	_failure_title.position = Vector2(138, 12) if timed_out else Vector2(105, 20)
	_failure_title.size = Vector2(275, 55) if timed_out else Vector2(262, 55)
	_failure_reason.position = Vector2(37, 85) if timed_out else Vector2(28, 94)
	_failure_reason.add_theme_font_size_override("font_size", 18 if timed_out else 20)
	_failure_reason.size = Vector2(398, 62) if timed_out else Vector2(416, 56)
	_retry.position.y = 149.0 if timed_out else 158.0
	_failure_title.text = "时间到了" if timed_out else "举错牌了"
	var reason: String = round_data.lesson
	if timed_out:
		reason = "倒计时结束前没举牌。" + reason
	else:
		reason = reason.replace("。", "。\n").strip_edges()
	_failure_reason.text = reason
	_failure_window.show()
	_retry.grab_focus()
	cue_requested.emit("wrong")

func _proceed() -> void:
	if not _paused and not is_instance_valid(_intro_window) and _phase in [Phase.START, Phase.FAILED]:
		_start_round()

func _restart_level() -> void:
	if _transition != null:
		_transition.kill()
		_transition = null
	if _phase == Phase.ENTER:
		_red_card.position.x = _choice_target_x.x
		_green_card.position.x = _choice_target_x.y
	_round_index = 0
	_elapsed = 0.0
	_set_paused(false)
	_start_round()

func _play_correct_action(allow: bool, seconds: float) -> void:
	_phase = Phase.ACTION
	_line.text = ""
	_clock.hide()
	_art.present(_round_index, 0.0, "correct")
	_update_controls(false, false)
	var chosen := _green_card if allow else _red_card
	chosen.show()
	_transition = create_tween()
	_transition.tween_interval(PADDLE_FEEDBACK_SECONDS)
	_transition.tween_callback(chosen.hide)
	_transition.tween_interval(seconds - PADDLE_FEEDBACK_SECONDS)
	_transition.finished.connect(_advance_round, CONNECT_ONE_SHOT)

func _advance_round() -> void:
	_transition = null
	_round_index += 1
	if _round_index == _rounds.size():
		_phase = Phase.DONE
		finished.emit(true, _elapsed)
	else:
		_start_round(true)

func _update_controls(choosing: bool, shown: bool) -> void:
	for card: Button in [_red_card, _green_card]:
		card.visible = shown
		card.disabled = not choosing

func result_detail() -> Dictionary:
	return {
		"title": "安全备餐完成，准备开饭",
		"summary": _content.get("summary", _entry.get("knowledge", "")),
		"safe_art": Art.ROOM,
	}

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and is_node_ready() and _phase in [Phase.ENTER, Phase.DECIDE, Phase.ACTION]:
		_set_paused(true)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE:
			_set_paused(not _paused)
		KEY_A:
			_raise_card(false, true)
		KEY_D:
			_raise_card(true, true)
		_:
			return
	get_viewport().set_input_as_handled()

func _set_paused(value: bool, showing_rules := false) -> void:
	if _paused == value or _phase == Phase.DONE or _rounds.is_empty() or is_instance_valid(_intro_window):
		return
	var now := Time.get_ticks_msec()
	if value:
		_last_focus = get_viewport().gui_get_focus_owner()
		_paused_at_msec = now
	elif _phase == Phase.DECIDE:
		_deadline_msec += now - _paused_at_msec
	_paused = value
	if _transition != null:
		if value:
			_transition.pause()
		else:
			_transition.play()
	if value and not showing_rules:
		_overlay.show_pause("计时已暂停。")
	else:
		_overlay.hide()
	_rules_window.visible = value and showing_rules
	_art.process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT
	if value and showing_rules:
		_rules_panel.grab_focus()
	elif not value and is_instance_valid(_last_focus) and _last_focus.is_visible_in_tree():
		_last_focus.grab_focus()

func _build_interface() -> void:
	var base := ColorRect.new()
	base.color = Color("372b22")
	base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(base)
	base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	_interface = Control.new()
	_interface.name = "Interface"
	_interface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_interface.clip_contents = true
	add_child(_interface)
	_interface.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_interface.offset_left = -288.0
	_interface.offset_top = -512.0
	_interface.offset_right = 288.0
	_interface.offset_bottom = 512.0

	_add_panel("Paper", Rect2(0, 0, 576, 1024), PAPER, 0)
	_art = Art.new()
	_place(_art, "Kitchen", Rect2(0, KITCHEN_TOP, 576, 810), _interface)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gradient("SubtitleShade", Rect2(0, 552, 576, 352), Color("35221100"), Color("352211ee"))

	_heading = _label("Heading", Rect2(30, 586, 516, 44), 32, CREAM)
	_line = _label("Line", Rect2(32, 633, 512, 60), 25, CREAM)
	for caption: Label in [_heading, _line]:
		caption.add_theme_color_override("font_outline_color", Color("24170fe6"))
		caption.add_theme_constant_override("outline_size", 5)
	_red_card = _paddle("Stop", Rect2(109, 807, 166, 176), false, RED, "等一下")
	_green_card = _paddle("Go", Rect2(301, 807, 166, 176), true, GREEN, "可以继续")
	_red_card.pressed.connect(_raise_card.bind(false))
	_green_card.pressed.connect(_raise_card.bind(true))
	_action = _button("Continue", Rect2(143, 720, 290, 63), "", Color.TRANSPARENT, CREAM)
	_story_action(_action, STORY_GREEN, CREAM)
	_action.pressed.connect(_proceed)
	_build_failure()
	_build_hud()
	_build_pause()
	_build_rules()

func _build_hud() -> void:
	var header := _add_panel("Header", Rect2(12, 12, 552, 76), HEADER_FILL, 18, HEADER_EDGE)
	header.set_meta(&"page_layout_selectable", true)
	var title := _label("Title", Rect2(78, 7, 396, 62), 31, CREAM, header)
	title.text = _entry.get("title", "开饭前的安全检查")
	var back := _button("Back", Rect2(12, 9, 62, 58), "", PAPER, INK, header)
	Painted.hud(back, Painted.BACK, "返回地图")
	back.pressed.connect(func() -> void: exited.emit())
	_pause = _button("Pause", Rect2(478, 9, 62, 58), "", PAPER, INK, header)
	Painted.hud(_pause, Painted.PAUSE, "暂停举牌")
	_pause.pressed.connect(_set_paused.bind(true))

	_clock = TextureProgressBar.new()
	_clock.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock.texture_under = COUNTDOWN_ART
	_clock.texture_progress = COUNTDOWN_ART
	_clock.tint_under = Color(0.48, 0.42, 0.33, 0.60)
	# The remaining arc ends at twelve, so the empty gap advances clockwise.
	_clock.fill_mode = TextureProgressBar.FILL_COUNTER_CLOCKWISE
	_clock.nine_patch_stretch = true
	_clock.max_value = 1.0
	_clock.step = 0.0
	_place(_clock, "RoundClock", Rect2(0, 0, 48, 48), _interface, false)
	_art.resized.connect(_position_clock)
	var rules := _button("Rules", Rect2(416, 117, 136, 46), "规则", PAPER, DARK, _interface, 23)
	rules.icon = Painted.HINT
	rules.expand_icon = true
	rules.add_theme_constant_override("icon_max_width", 27)
	rules.add_theme_constant_override("h_separation", 7)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var style := rules.get_theme_stylebox(state)
		style.content_margin_left = 19.0
		style.content_margin_right = 17.0
	rules.pressed.connect(_set_paused.bind(true, true))


func _build_pause() -> void:
	_overlay = PauseModal.new()
	_overlay.build()
	_place(_overlay, "Modal", Rect2(0, 0, 576, 1024), _interface)
	_overlay.resumed.connect(_set_paused.bind(false))
	_overlay.restarted.connect(_restart_level)

func _build_rules() -> void:
	_rules_window = ColorRect.new()
	_rules_window.color = Color("261a1194")
	_place(_rules_window, "RulesOverlay", Rect2(0, 0, 576, 1024), _interface)
	_rules_window.gui_input.connect(_tap_outside_rules)
	_rules_panel = Control.new()
	_place(_rules_panel, "RulesPanel", Rect2(170, 176, 380, 176), _rules_window, false)
	_rules_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_rules_panel.focus_mode = Control.FOCUS_CLICK
	Painted.image(_rules_panel, RULES_CARD, Rect2(0, 0, 380, 176)).name = "Frame"
	var lead := _label("RulesLead", Rect2(18, 11, 344, 39), 19, INK, _rules_panel)
	lead.text = "倒计时结束前，判断妈妈的做法。"
	_rules_row(false, 51, "做法不安全，马上制止。")
	_rules_row(true, 87, "做法安全，快速放行。")
	var ending := _label("RulesDeadline", Rect2(16, 124, 348, 40), 18, INK, _rules_panel)
	ending.text = "举错牌或时间用完，这一步要重试。"
	_rules_window.hide()

func _rules_row(allow: bool, y: float, label: String) -> void:
	var mark := RuleMark.new()
	mark.allow = allow
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var id := "Pass" if allow else "Stop"
	_place(mark, id + "Mark", Rect2(41, y, 33, 33), _rules_panel, false)
	var caption := _label(id + "Meaning", Rect2(86, y, 267, 33), 20, GREEN if allow else RED, _rules_panel)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	caption.text = label

func _tap_outside_rules(event: InputEvent) -> void:
	var mouse_up: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	var touch_up: bool = event is InputEventScreenTouch and not event.pressed
	if mouse_up or touch_up:
		_rules_window.accept_event()
		_set_paused(false)

func _build_failure() -> void:
	_failure_window = ColorRect.new()
	_failure_window.color = Color("261a115a")
	_place(_failure_window, "FailureOverlay", Rect2(0, KITCHEN_TOP, 576, 1024 - KITCHEN_TOP), _interface)
	_failure_panel = Control.new()
	_failure_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(_failure_panel, "FailurePanel", Rect2(52, WRONG_PANEL_TOP - _failure_window.position.y, 472, 231), _failure_window)
	_wrong_skin = Painted.image(_failure_panel, WRONG_CARD, Rect2(0, 0, 472, 231))
	_wrong_skin.name = "WrongSkin"

	_timeout_skin = Painted.image(_failure_panel, TIMEOUT_CARD, Rect2(0, -20, 472, 225))
	_timeout_skin.name = "TimeoutSkin"
	_timeout_skin.hide()
	_failure_title = _label("FailureTitle", Rect2(105, 20, 262, 55), 31, CREAM, _failure_panel)
	_failure_reason = _label("FailureReason", Rect2(28, 94, 416, 56), 20, INK, _failure_panel)
	_retry = _button("Retry", Rect2(108, 158, 256, 50), "重试这一步", Color.TRANSPARENT, CREAM, _failure_panel, 26)
	_story_action(_retry, RETRY_ART, CREAM, 12)
	_retry.pressed.connect(_proceed)
	_failure_window.hide()

func _paddle(id: String, rect: Rect2, allow: bool, ink: Color, text: String) -> Button:
	var button := _button(id, rect, "", Color.TRANSPARENT, ink)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.tooltip_text = text
	button.accessibility_name = text
	var mark := KitchenPaddle.new()
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.allow = allow
	_place(mark, "Paddle", Rect2(0, 0, 166, 151), button, false)
	button.button_down.connect(mark.press_down)
	button.button_up.connect(mark.release_press)
	var label := _label("Caption", Rect2(4, 148, 158, 27), 23, ink, button)
	label.text = text
	return button

func _story_action(button: Button, art: Texture2D, text_color: Color, corner := 23) -> void:
	Painted.action(button, art, text_color)
	var focus := _box(Color.TRANSPARENT, corner, Color("f4df9e"))
	focus.draw_center = false
	focus.set_expand_margin_all(2)
	button.add_theme_stylebox_override("focus", focus)

func _gradient(id: String, rect: Rect2, top: Color, bottom: Color) -> void:
	var blend := Gradient.new()
	blend.set_color(0, top)
	blend.set_color(1, bottom)
	var texture := GradientTexture2D.new()
	texture.gradient = blend
	texture.fill_to = Vector2(0, 1)
	var picture := TextureRect.new()
	picture.texture = texture
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_place(picture, id, rect, _interface, false)

func _button(id: String, rect: Rect2, text: String, fill: Color, ink: Color, parent: Control = null, points := 28) -> Button:
	var button := Button.new()
	button.text = text
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", points)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
		var tone := fill
		if state == "hover":
			tone = fill.lightened(0.12)
		elif state in ["pressed", "hover_pressed"]:
			tone = fill.darkened(0.12)
		var skin := _box(tone, 23, ink)
		if state == "focus":
			skin.draw_center = false
			skin.border_color = Color("185d83")
			skin.set_border_width_all(4)
		button.add_theme_stylebox_override(state, skin)
		var font_key := "font_color" if state == "normal" else "font_%s_color" % state
		button.add_theme_color_override(font_key, ink)
	_place(button, id, rect, _interface if parent == null else parent)
	return button

func _label(id: String, rect: Rect2, points: int, ink: Color, parent: Control = null) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", ink)
	_place(label, id, rect, _interface if parent == null else parent)
	return label

func _add_panel(id: String, rect: Rect2, fill: Color, radius: int, border := Color.TRANSPARENT, parent: Control = null) -> Panel:
	var panel := Panel.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _box(fill, radius, border))
	_place(panel, id, rect, _interface if parent == null else parent, false)
	return panel

func _place(control: Control, id: String, rect: Rect2, parent: Control, selectable := true) -> void:
	control.name = id
	if selectable:
		control.set_meta(&"page_layout_selectable", true)
	parent.add_child(control)
	control.position = rect.position
	control.size = rect.size

func _box(fill: Color, radius: int, border: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var skin := StyleBoxFlat.new()
	skin.bg_color = fill
	skin.set_corner_radius_all(radius)
	skin.border_color = border
	skin.set_border_width_all(2 if border.a > 0.0 else 0)
	return skin
