extends Control

signal draw_requested
signal box_ready
signal keep_requested
signal restart_requested
signal closed

const MACHINE_CARTON_START := Vector2(258, 476)
const MACHINE_OUTLET := Vector2(252, 665)
const INK := Color("162b3e")
const TEAL := Color("0b544f")
const CREAM := Color("fff4cb")
const AMBER := Color("ffcf52")
const PALE := Color("f5f1df")

enum Phase { HIDDEN, MACHINE, DRAWING, PRIZE }

var _phase := Phase.HIDDEN
var _carton_art: Texture2D
var _carton: TextureRect
var _draw_button: Button
var _close_button: Button
var _keep_button: Button
var _restart_button: Button
var _tween: Tween
var _suspended := false
var _request_sent := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _phase == Phase.HIDDEN:
		hide()


func open_machine(machine: Texture2D, carton: Texture2D, price: int) -> void:
	reset()
	_phase = Phase.MACHINE
	_carton_art = carton
	_background(Color(0.025, 0.075, 0.10, 0.80))
	_surface("MachinePanel", Rect2(34, 140, 508, 776), CREAM, TEAL, 26)
	_surface("MachineMount", Rect2(57, 230, 462, 559), Color("f9dfa0"), Color("d3ac66"), 17, 2)
	_label("StageNotice", "三款等概率，外盒都一样。", Rect2(82, 158, 375, 50), 24, TEAL)
	_texture("MachineArt", machine, Rect2(65, 236, 446, 546))
	_label("StageTitle", "文具盲盒机", Rect2(128, 279, 320, 52), 33, TEAL)
	_close_button = _button("CloseMachine", "×", Rect2(488, 157, 46, 48), Color("e6efc9"), TEAL)
	_close_button.accessibility_name = "关闭盲盒机"
	_close_button.pressed.connect(_close_machine)
	_draw_button = _button("DrawOne", "抽 1 盒   %d 元" % price, Rect2(122, 811, 332, 78), AMBER, INK)
	_draw_button.pressed.connect(_request_draw)
	show()
	_sync_controls()
	focus_action()


func play_draw(reduced_motion: bool) -> void:
	if _phase != Phase.MACHINE:
		return
	_phase = Phase.DRAWING
	_sync_controls()
	_carton = _texture("DroppingCarton", _carton_art, Rect2(MACHINE_CARTON_START, Vector2(65, 79)))
	_carton.pivot_offset = _carton.size * 0.5
	_tween = create_tween()
	if reduced_motion:
		_carton.position = MACHINE_OUTLET
		_tween.tween_interval(0.12)
	else:
		_tween.tween_property(_carton, "rotation_degrees", -10.0, 0.12)
		_tween.tween_property(_carton, "rotation_degrees", 10.0, 0.12)
		_tween.tween_property(_carton, "rotation_degrees", 0.0, 0.10)
		_tween.tween_property(_carton, "position", MACHINE_OUTLET, 0.42).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_tween.tween_interval(0.13)
	_tween.tween_callback(_finish_draw)
	if _suspended:
		_tween.pause()


func show_prize(photo: Texture2D, item_name: String, won: bool, remaining: int) -> void:
	reset()
	_phase = Phase.PRIZE
	_background(Color("091820"))
	_spotlight()
	_label("StageTitle", "打开盲盒", Rect2(92, 113, 392, 69), 45, CREAM)
	_texture("PrizePhoto", photo, Rect2(126, 257, 324, 334))
	_label("PrizeName", item_name, Rect2(41, 631, 494, 62), 36, CREAM)
	var result := "抽到了目标款，零钱还剩 %d 元。" if won else "这次没抽到目标款，零钱还剩 %d 元。"
	var detail := _label("PrizeHint", result % remaining, Rect2(49, 711, 478, 52), 23, PALE)
	detail.set_meta(&"page_layout_dynamic_text", true)
	_keep_button = _button("KeepPrize", "收下", Rect2(39, 823, 212, 74), AMBER, INK)
	_keep_button.pressed.connect(_request_keep)
	_restart_button = _button("StartAgain", "接着再抽", Rect2(324, 823, 212, 74), Color("0e403c"), CREAM)
	_restart_button.pressed.connect(_request_restart)
	_label("RestartNote", "接着再抽会重开本轮", Rect2(306, 904, 248, 44), 19, Color("bccfc5"))
	show()
	_sync_controls()
	focus_action()


func reset() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween = null
	_phase = Phase.HIDDEN
	_request_sent = false
	_carton_art = null
	_carton = null
	_draw_button = null
	_close_button = null
	_keep_button = null
	_restart_button = null
	for child: Control in get_children():
		if child.is_queued_for_deletion():
			continue
		child.name = "RetiredStage_%d" % child.get_instance_id()
		child.hide()
		child.queue_free()
	hide()


func set_suspended(suspended: bool) -> void:
	if _suspended == suspended:
		return
	_suspended = suspended
	if _tween != null and _tween.is_valid():
		if suspended:
			_tween.pause()
		else:
			_tween.play()
	_sync_controls()


func focus_action() -> void:
	if _suspended:
		return
	if _phase == Phase.MACHINE and is_instance_valid(_draw_button) and not _draw_button.disabled:
		_bind_focus_cycle(_draw_button, _close_button)
		_draw_button.grab_focus()
	elif _phase == Phase.PRIZE and is_instance_valid(_keep_button) and not _keep_button.disabled:
		_bind_focus_cycle(_keep_button, _restart_button)
		_keep_button.grab_focus()


func _bind_focus_cycle(first: Button, second: Button) -> void:
	for button: Button in [first, second]:
		var peer := second if button == first else first
		var address := button.get_path_to(peer)
		button.focus_next = address
		button.focus_previous = address


func _sync_controls() -> void:
	if is_instance_valid(_draw_button):
		_draw_button.disabled = _suspended or _request_sent or _phase != Phase.MACHINE
	if is_instance_valid(_close_button):
		_close_button.disabled = _suspended or _request_sent or _phase != Phase.MACHINE
	if is_instance_valid(_keep_button):
		_keep_button.disabled = _suspended or _request_sent
	if is_instance_valid(_restart_button):
		_restart_button.disabled = _suspended or _request_sent


func _request_draw() -> void:
	if _phase != Phase.MACHINE or _request_sent or _suspended:
		return
	_request_sent = true
	_sync_controls()
	draw_requested.emit()


func _close_machine() -> void:
	if _phase != Phase.MACHINE or _request_sent or _suspended:
		return
	reset()
	closed.emit()


func _finish_draw() -> void:
	_tween = null
	box_ready.emit()


func _request_keep() -> void:
	if _phase != Phase.PRIZE or _request_sent or _suspended:
		return
	_request_sent = true
	_sync_controls()
	keep_requested.emit()


func _request_restart() -> void:
	if _phase != Phase.PRIZE or _request_sent or _suspended:
		return
	_request_sent = true
	_sync_controls()
	restart_requested.emit()


func _background(color: Color) -> void:
	var backdrop := ColorRect.new()
	backdrop.color = color
	_place(backdrop, "StageShade", Rect2(0, 0, 576, 1024))
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP


func _spotlight() -> void:
	var stops := Gradient.new()
	stops.offsets = PackedFloat32Array([0.0, 0.33, 0.70, 1.0])
	stops.colors = PackedColorArray([
		Color(0.95, 0.82, 0.55, 0.69),
		Color(0.53, 0.54, 0.41, 0.60),
		Color(0.20, 0.38, 0.37, 0.37),
		Color(0.09, 0.20, 0.20, 0.0),
	])
	var glow := GradientTexture2D.new()
	glow.gradient = stops
	glow.width = 384
	glow.height = 384
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(0.5, 0.0)
	_texture("Spotlight", glow, Rect2(28, 171, 520, 520))


func _surface(node_name: String, bounds: Rect2, fill: Color, border: Color, radius: int, stroke := 4) -> void:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", _style(fill, border, radius, stroke))
	_place(panel, node_name, bounds)


func _texture(node_name: String, art: Texture2D, bounds: Rect2) -> TextureRect:
	var view := TextureRect.new()
	view.texture = art
	view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_place(view, node_name, bounds)
	return view


func _label(node_name: String, caption: String, bounds: Rect2, font_size: int, ink: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", ink)
	label.add_theme_font_size_override("font_size", font_size)
	_place(label, node_name, bounds)
	return label


func _button(node_name: String, caption: String, bounds: Rect2, fill: Color, ink: Color) -> Button:
	var button := Button.new()
	button.text = caption
	button.add_theme_font_size_override("font_size", 27)
	for state in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_disabled_color", ink.lerp(fill, 0.38))
	button.add_theme_stylebox_override("normal", _style(fill, TEAL, 19, 3))
	button.add_theme_stylebox_override("hover", _style(fill.lightened(0.12), TEAL, 19, 3))
	button.add_theme_stylebox_override("pressed", _style(fill.darkened(0.09), TEAL, 19, 3))
	button.add_theme_stylebox_override("disabled", _style(fill.darkened(0.12), TEAL, 19, 3))
	button.add_theme_stylebox_override("focus", _style(Color.TRANSPARENT, Color("fdf4df"), 19, 2))
	_place(button, node_name, bounds)
	button.mouse_filter = Control.MOUSE_FILTER_STOP
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return button


func _style(fill: Color, border: Color, radius: int, stroke: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(stroke)
	style.set_corner_radius_all(radius)
	return style


func _place(node: Control, node_name: String, bounds: Rect2) -> void:
	node.name = node_name
	node.position = bounds.position
	node.size = bounds.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.set_meta(&"page_layout_selectable", true)
	add_child(node)
