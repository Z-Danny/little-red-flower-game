extends Control

signal placed(correct: bool)

const UI = preload("res://scripts/nosebleed_ui.gd")
const Layout = preload("res://scripts/scene_layout.gd")
const CARD := Rect2(22, 106, 532, 625)
const PHOTO_AREA := Rect2(43, 145, 490, 550)
const TOOL := Rect2(183, 865, 210, 112)
const TOOL_PICTURE := Rect2(254, 874, 68, 68)
const GHOST_SIZE := Vector2(76, 76)
const NO_POINTER := -2
const MOUSE_POINTER := -1

var _photo: AtlasTexture
var _photo_rect := Rect2()
var _chest := Rect2()
var _abdomen := Rect2()
var _tool: Texture2D
var _card: Texture2D
var _frame: Texture2D
var _tray: Texture2D
var _corners: Texture2D
var _halo: Texture2D
var _tool_button: Button
var _chest_button: Button
var _abdomen_button: Button
var _pointer := NO_POINTER
var _cursor := Vector2.ZERO
var _keyboard_selected := false

func _ready() -> void:
	name = "HandPlacement"
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_card = UI.ui_texture("wound-card")
	_frame = UI.ui_texture("wound-photo-frame")
	_tray = UI.ui_texture("tool-active")
	_corners = UI.ui_texture("focus-corners")
	_halo = UI.ui_texture("cursor-halo")
	set_active(false)

func configure(skin: Dictionary, world: Transform2D) -> void:
	_tool = Layout.texture(skin.icons.hands)
	var hand_targets: Dictionary = skin.get("handTargets", {})
	var anchor := Layout.point(skin.handsAnchor)
	var chest := Layout.rect(hand_targets.chest) if hand_targets.has("chest") else Rect2(anchor - Vector2(50, 34), Vector2(100, 68))
	var abdomen := Layout.rect(hand_targets.abdomen) if hand_targets.has("abdomen") else Rect2(anchor + Vector2(62, -28), Vector2(104, 68))
	if skin.has("handsView"):
		var region := Layout.rect(skin.handsView)
		var source := Layout.texture(skin.get("handsScene", skin.scene))
		if source != null and region.has_area():
			_photo = AtlasTexture.new()
			_photo.atlas = source
			_photo.region = region
			_photo.filter_clip = true
			var ratio := minf(PHOTO_AREA.size.x / region.size.x, PHOTO_AREA.size.y / region.size.y)
			_photo_rect.size = region.size * ratio
			_photo_rect.position = PHOTO_AREA.get_center() - _photo_rect.size * 0.5
			world = Transform2D(Vector2(ratio, 0), Vector2(0, ratio), _photo_rect.position - region.position * ratio)
	_chest = world * chest
	_abdomen = world * abdomen
	_tool_button = _focus_button(TOOL, "双手掌根，拾起后选择放置部位", _select_keyboard)
	_tool_button.name = "PickUpHands"
	_tool_button.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_chest_button = _focus_button(_chest, "胸部中央", _place_keyboard.bind(true))
	_chest_button.name = "ChestTarget"
	_abdomen_button = _focus_button(_abdomen, "腹部", _place_keyboard.bind(false))
	_abdomen_button.name = "AbdomenTarget"
	UI.cycle_focus([_tool_button, _chest_button, _abdomen_button])
	_reset_input()
	var label := UI.caption(self, Rect2(191, 944, 194, 26), "双手掌根", 21, UI.INK)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	queue_redraw()

func set_active(active: bool) -> void:
	if visible == active:
		return
	visible = active
	set_process_input(active)
	if not active:
		_reset_input()

func _focus_button(box: Rect2, description: String, action: Callable) -> Button:
	var button := Button.new()
	button.mouse_filter = MOUSE_FILTER_IGNORE
	button.focus_mode = FOCUS_ALL
	button.accessibility_name = description
	button.tooltip_text = description
	for state in ["normal", "hover", "pressed", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	button.add_theme_stylebox_override("focus", UI.focus_style())
	UI.place(self, button, box)
	button.pressed.connect(action)
	return button

func _reset_input() -> void:
	_pointer = NO_POINTER
	_keyboard_selected = false
	if _chest_button != null:
		_chest_button.disabled = true
		_abdomen_button.disabled = true
	queue_redraw()

func _select_keyboard() -> void:
	_keyboard_selected = true
	_chest_button.disabled = false
	_abdomen_button.disabled = false
	_chest_button.grab_focus()
	queue_redraw()

func _place_keyboard(correct: bool) -> void:
	if _keyboard_selected:
		_reset_input()
		placed.emit(correct)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _tool_button == null:
		return
	if event is InputEventScreenTouch:
		_touch_or_mouse(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_move(event.index, event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.device != InputEvent.DEVICE_ID_EMULATION:
		_touch_or_mouse(MOUSE_POINTER, event.position, event.pressed)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION:
		if _pointer == MOUSE_POINTER and not (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
			_reset_input()
		else:
			_move(MOUSE_POINTER, event.position)

func _touch_or_mouse(id: int, viewport_point: Vector2, pressed: bool, canceled := false) -> void:
	var point := get_global_transform_with_canvas().affine_inverse() * viewport_point
	if pressed:
		if _pointer == NO_POINTER and TOOL.has_point(point):
			_reset_input()
			_pointer = id
			_cursor = point
			queue_redraw()
			get_viewport().set_input_as_handled()
	elif id == _pointer:
		_reset_input()
		get_viewport().set_input_as_handled()
		if not canceled:
			if _chest.has_point(point):
				placed.emit(true)
			elif _abdomen.has_point(point):
				placed.emit(false)

func _move(id: int, viewport_point: Vector2) -> void:
	if id == _pointer:
		_cursor = get_global_transform_with_canvas().affine_inverse() * viewport_point
		queue_redraw()
		get_viewport().set_input_as_handled()

func _draw() -> void:
	if _photo != null:
		draw_texture_rect(_card, CARD, false)
		draw_texture_rect(_frame, _photo_rect.grow(9), false)
		draw_texture_rect(_photo, _photo_rect, false)
	var dragging := _pointer != NO_POINTER
	if _chest.has_area():
		var focus := 1.0 if dragging and _chest.has_point(_cursor) else .8
		draw_texture_rect(_corners, _chest, false, Color(1, 1, 1, focus))
		var warning := .95 if dragging and _abdomen.has_point(_cursor) else .47
		draw_texture_rect(_corners, _abdomen, false, Color(1, 1, 1, warning))
	if _tool != null:
		draw_texture_rect(_tray, TOOL, false)
		if dragging:
			draw_texture_rect(_halo, Rect2(_cursor - GHOST_SIZE / 2.0, GHOST_SIZE), false)
			draw_texture_rect(_tool, Rect2(_cursor - GHOST_SIZE / 2.0, GHOST_SIZE), false)
		else:
			draw_texture_rect(_tool, TOOL_PICTURE, false, Color(1, 1, 1, .62 if _keyboard_selected else 1.0))
