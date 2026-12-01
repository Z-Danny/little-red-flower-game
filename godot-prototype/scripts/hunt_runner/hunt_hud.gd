extends Control
## Floating view only. Countdown, silhouettes and captions never change the clock.

const Pack = preload("res://scripts/hunt_runner/hunt_pack.gd")
const Rules = preload("res://scripts/hunt_runner/hunt_rules.gd")
const BACK = preload("res://assets/hunt_runner/shared/ui/back.webp")
const HINT = preload("res://assets/hunt_runner/shared/ui/hint.webp")
const PAUSE = preload("res://assets/hunt_runner/shared/ui/pause.webp")
const RAIL = preload("res://assets/hunt_runner/shared/ui/timer-empty.webp")
const GOLD = preload("res://assets/hunt_runner/shared/ui/timer-full.webp")
const PETAL = preload("res://assets/hunt_runner/shared/ui/petal.webp")
const BATHROOM_ICON = preload("res://assets/hunt_runner/shared/ui/switch-room-bathroom.png")
const BEDROOM_ICON = preload("res://assets/hunt_runner/shared/ui/switch-room-bedroom.png")
const HEADER_HEIGHT := 108.0
const ROOM_ROW_HEIGHT := 64.0
const TRAY_HEIGHT := 174.0
const EXTENDED_TRAY_HEIGHT := 186.0
const ROOM_CAPTION_HEIGHT := 44.0
const ROOM_CAPTION_ROW_HEIGHT := 48.0
const COLLECTION_HINT_HEIGHT := 80.0
const COLLECTION_FEEDBACK_SECONDS := 2.6
const COLLECTION_TIMER_Y := 76.0
const COLLECTION_TIMER_RAIL_WIDTH := 426.0
const COLLECTION_TIMER_GAP := 10.0
const COLLECTION_TIMER_TEXT_WIDTH := 62.0
const COLLECTION_TITLE_MAX_WIDTH := 306.0
const COLLECTION_TITLE_HEIGHT := 40.0
const EXTENDED_TILE_WIDTH := 84.0
const EXTENDED_TILE_HEIGHT := 73.0
const COLLECTION_RAIL_TOP := 12.0
const COLLECTION_ROW_TOP := COLLECTION_RAIL_TOP + 5.0
const COLLECTION_SCROLL_TOP := COLLECTION_ROW_TOP + EXTENDED_TILE_HEIGHT + 2.0
const COLLECTION_SCROLL_HEIGHT := 2.0
const COLLECTION_RAIL_BOTTOM := COLLECTION_SCROLL_TOP + COLLECTION_SCROLL_HEIGHT + 3.0
const COLLECTION_TILE_GAP := 8
const COLLECTION_TILE_PITCH := EXTENDED_TILE_WIDTH + COLLECTION_TILE_GAP
const COLLECTION_DRAG_SLOP := 8.0
const COLLECTION_MOUSE_POINTER := -2
const COLLECTION_NO_POINTER := -1
const PAPER := Color("faefd9")
const PAPER_INK := Color("523429")
const PAPER_EDGE := Color("b97e66")
const COLLECTION_FRAME_INK := Color("39475d")
const COLLECTION_FRAME_TRIM := Color("787d92")
const COLLECTION_FRAME_PAPER := Color("fff2d8")

signal back_requested
signal pause_requested
signal keyboard_target(id: String)
signal room_requested(id: String)

var _header: Label
var _eyebrow: Label
var _countdown: Label
var _back: Button
var _hint: Button
var _pause: Button
var _clues: Container
var _icons: Array[TextureRect] = []
var _tiles: Array[Panel] = []
var _ticks: Array[Label] = []
var _tile_ids: Array[String] = []
var _key_buttons: Array[Button] = []
var _tile_found: Array[bool] = []
var _close_timer: Timer
var _caption_panel: Panel
var _caption: Label
var _pinned := false
var _hovered := false
var _focused := false
var _enabled := true
var _remaining := 1.0
var _resolved := false
var _normal_tile: StyleBoxFlat
var _found_tile: StyleBoxFlat
var _thumbnail_mat_style: StyleBoxFlat
var _pack: Pack
var _collection := false
var _extended_collection := false
var _scene_room_switch := false
var _collection_feedback: Timer
var _collection_header: Control
var _collection_footer: Panel
var _collection_rail: Panel
var _collection_viewport: Control
var _collection_scroll_track: ColorRect
var _collection_scroll_thumb: ColorRect
var _collection_scroll := 0.0
var _collection_run: Rules
var _collection_pointer := COLLECTION_NO_POINTER
var _collection_press_position := Vector2.ZERO
var _collection_press_scroll := 0.0
var _collection_dragged := false
var _collection_thumbnails: Array[TextureRect] = []
var _collection_labels: Array[Label] = []
var _collection_reviews: Array[Button] = []
var _collection_found_count := -1
var _collection_lesson := ""
var _caption_value := ""
var _hints_shown := false
var _room_buttons: Dictionary = {}
var _room_target_counts: Dictionary = {}
var _active_room := ""
var _room_switch: Button
var _next_room := ""
var _room_switch_labels := false
var _room_switch_in_header := false

func build(pack: Pack, title: String) -> void:
	name = "HUD"
	mouse_filter = MOUSE_FILTER_IGNORE
	_pack = pack
	_collection = bool(pack.presentation.get("collectionTray", false))
	var target_count: int = pack.rules["targets"].size()
	_scene_room_switch = _collection and bool(pack.presentation.get("sceneRoomSwitch", false)) and pack.room_ids().size() > 1
	var framed_collection := target_count > 5 or bool(pack.presentation.get("extendedCollection", false))
	_extended_collection = _scene_room_switch or (_collection and framed_collection and pack.room_ids().is_empty())
	_normal_tile = box_style(COLLECTION_FRAME_PAPER, COLLECTION_FRAME_INK, 10) if _collection else box_style(Color("fff1d6ed"), Color("fff8e9"), 14)
	_found_tile = box_style(Color("f9ddd3"), Color("e7796b"), 14)
	if _collection:
		_thumbnail_mat_style = box_style(Color("dacfba"), COLLECTION_FRAME_TRIM, 7)
		_thumbnail_mat_style.set_border_width_all(1)
		_collection_header = Control.new()
		_collection_header.name = "HeaderBackground"
		_collection_header.mouse_filter = MOUSE_FILTER_STOP
		add_child(_collection_header)
		_collection_footer = Panel.new()
		_collection_footer.name = "CollectionFooter"
		_collection_footer.set_meta(&"page_layout_selectable", true)
		_collection_footer.mouse_filter = MOUSE_FILTER_STOP
		var footer_style := box_style(PAPER, PAPER_EDGE, 0)
		footer_style.set_border_width_all(0)
		_collection_footer.add_theme_stylebox_override("panel", footer_style)
		add_child(_collection_footer)
		_collection_rail = Panel.new()
		_collection_rail.name = "CollectionRail"
		_collection_rail.mouse_filter = MOUSE_FILTER_IGNORE
		_collection_rail.add_theme_stylebox_override("panel", box_style(Color("faf0dc"), COLLECTION_FRAME_INK, 9))
		_collection_footer.add_child(_collection_rail)
		var rail_trim := Panel.new()
		rail_trim.name = "InnerRule"
		rail_trim.mouse_filter = MOUSE_FILTER_IGNORE
		var rail_trim_style := box_style(Color.TRANSPARENT, COLLECTION_FRAME_TRIM, 6)
		rail_trim_style.draw_center = false
		rail_trim_style.set_border_width_all(1)
		rail_trim.add_theme_stylebox_override("panel", rail_trim_style)
		_collection_rail.add_child(rail_trim)
		rail_trim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_KEEP_SIZE, 3)
	_eyebrow = _header_text("Eyebrow", "找隐患", 15, Color("f7da9a"))
	_header = _header_text("Title", title, 28, Color("fff5df"))
	_header.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _extended_collection:
		_countdown = _header_text("Countdown", "", 22, PAPER_INK)
		_countdown.set_meta(&"page_layout_dynamic_text", true)
		_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_countdown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_countdown.add_theme_constant_override("outline_size", 0)
	_back = _icon_button("Back", BACK, "返回地图")
	_hint = _icon_button("Hint", HINT, "线索剪影（H）")
	_pause = _icon_button("Pause", PAUSE, "暂停（Esc）")
	if _collection:
		_style_collection_controls()
		if _scene_room_switch:
			_room_switch_labels = bool(pack.presentation.get("roomSwitchLabels", false))
			_room_switch_in_header = bool(pack.presentation.get("roomSwitchInHeader", false))
			_room_switch = _room_navigation_button("RoomSwitch") if _room_switch_labels else Button.new()
			_room_switch.name = "RoomSwitch"
			_room_switch.set_meta(&"page_layout_selectable", true)
			_room_switch.mouse_default_cursor_shape = CURSOR_POINTING_HAND
			_room_switch.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_room_switch.expand_icon = true
			_room_switch.add_theme_constant_override("icon_max_width", 54)
			if _room_switch_labels:
				_room_switch.add_theme_font_size_override("font_size", 17)
				_room_switch.set_meta(&"page_layout_dynamic_text", true)
			else:
				var empty_style := StyleBoxEmpty.new()
				for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
					_room_switch.add_theme_stylebox_override(state, empty_style)
			_room_switch.add_theme_color_override("icon_hover_color", Color(1.12, 1.12, 1.12))
			_room_switch.add_theme_color_override("icon_focus_color", Color(1.22, 1.22, 1.22))
			_room_switch.add_theme_color_override("icon_pressed_color", Color(0.8, 0.8, 0.8))
			_room_switch.add_theme_color_override("icon_hover_pressed_color", Color(0.8, 0.8, 0.8))
			_room_switch.disabled = true
			_room_switch.pressed.connect(func() -> void: room_requested.emit(_next_room))
			add_child(_room_switch)
		else:
			for id in pack.room_ids():
				_add_room_button(id)
	_back.pressed.connect(func() -> void: back_requested.emit())
	_pause.pressed.connect(func() -> void: pause_requested.emit())
	_hint.pressed.connect(toggle_hints)
	_hint.mouse_entered.connect(_hover_open)
	_hint.mouse_exited.connect(_hover_close)
	_hint.focus_entered.connect(func() -> void:
		if Input.is_action_pressed(&"ui_focus_next") or Input.is_action_pressed(&"ui_focus_prev"):
			_focused = true
			_sync_hints()
	)
	_hint.focus_exited.connect(func() -> void:
		_focused = false
		_sync_hints()
	)
	_close_timer = Timer.new()
	_close_timer.one_shot = true
	_close_timer.wait_time = 0.22
	_close_timer.timeout.connect(func() -> void:
		_hovered = false
		_sync_hints()
	)
	add_child(_close_timer)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_BEGIN if _extended_collection else BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", COLLECTION_TILE_GAP)
	_clues = row
	_clues.name = "Clues"
	_clues.set_meta(&"page_layout_selectable", true)
	_clues.mouse_filter = MOUSE_FILTER_IGNORE if _extended_collection else MOUSE_FILTER_STOP
	if not _collection:
		_clues.mouse_entered.connect(_hover_open)
		_clues.mouse_exited.connect(_hover_close)
	_clues.visible = _collection
	if _extended_collection:
		_build_collection_viewport()
	else:
		add_child(_clues)
	for target: Dictionary in pack.rules["targets"]:
		var room_id := pack.room_for_target(target["id"])
		_add_clue(pack.room_pack(room_id), target)
		if not _room_buttons.is_empty():
			_room_target_counts[room_id] = int(_room_target_counts.get(room_id, 0)) + 1
	_caption_panel = Panel.new()
	_caption_panel.name = "Caption"
	_caption_panel.set_meta(&"page_layout_selectable", true)
	_caption_panel.mouse_filter = MOUSE_FILTER_IGNORE
	_caption_panel.add_theme_stylebox_override("panel", box_style(Color("20342df4"), Color("f0dca36a"), 16))
	_caption = Label.new()
	_caption.name = "Text"
	_caption.set_meta(&"page_layout_selectable", true)
	_caption.set_meta(&"page_layout_dynamic_text", true)
	_caption.mouse_filter = MOUSE_FILTER_IGNORE
	_caption.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_caption.add_theme_color_override("font_color", Color("fff1d4"))
	_caption.add_theme_font_size_override("font_size", 22)
	if _collection:
		_caption_panel.add_theme_stylebox_override("panel", box_style(Color("fff8e9"), Color("e4c8a3"), 12))
		_caption.add_theme_color_override("font_color", PAPER_INK)
		_caption.add_theme_font_size_override("font_size", 20)
		_caption.add_theme_constant_override("line_spacing", 0)
		_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if _scene_room_switch else HORIZONTAL_ALIGNMENT_LEFT
	if _extended_collection and not _scene_room_switch:
		var notice_style := box_style(Color("fff7e3"), COLLECTION_FRAME_INK, 10)
		notice_style.shadow_color = Color("28374944")
		notice_style.shadow_size = 2
		notice_style.shadow_offset = Vector2(0.0, 2.0)
		_caption_panel.add_theme_stylebox_override("panel", notice_style)
		_caption.add_theme_color_override("font_color", COLLECTION_FRAME_INK)
		_caption.add_theme_font_size_override("font_size", 18)
		_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_collection_feedback = Timer.new()
		_collection_feedback.name = "CollectionFeedbackTimer"
		_collection_feedback.one_shot = true
		_collection_feedback.wait_time = COLLECTION_FEEDBACK_SECONDS
		_collection_feedback.timeout.connect(func() -> void: set_caption(""))
		add_child(_collection_feedback)
	_caption_panel.add_child(_caption)
	add_child(_caption_panel)
	_caption_panel.hide()
	for target: Dictionary in pack.rules["targets"]:
		_add_key_button(target)
	resized.connect(_layout)
	_layout()

func _style_collection_controls() -> void:
	_eyebrow.set_meta(&"page_layout_dynamic_text", true)
	for label in [_eyebrow, _header]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_color_override("font_color", PAPER_INK)
		label.add_theme_constant_override("outline_size", 0)
	if _extended_collection:
		_style_framed_title()
	_eyebrow.add_theme_font_size_override("font_size", 18)
	var focus := box_style(Color.TRANSPARENT, PAPER_EDGE, 12)
	focus.draw_center = false
	for button in [_back, _hint, _pause]:
		button.add_theme_stylebox_override("focus", focus)
	_style_collection_hint()

func _style_collection_hint() -> void:
	var large := _extended_collection
	_hint.text = "提示"
	_hint.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hint.alignment = HORIZONTAL_ALIGNMENT_LEFT if large else HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	_hint.add_theme_constant_override("icon_max_width", 37 if large else 26)
	_hint.add_theme_constant_override("h_separation", 10 if large else 6)
	_hint.add_theme_font_size_override("font_size", 28 if large else 20)
	var ink := Color("503018")
	for state_color in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color"]:
		_hint.add_theme_color_override(state_color, ink)
	_hint.add_theme_color_override("font_disabled_color", Color("745e45"))
	var radius := 19 if large else 14
	var focus := box_style(Color.TRANSPARENT, ink, radius)
	focus.draw_center = false
	focus.set_expand_margin_all(3.0)
	_hint.add_theme_stylebox_override("focus", focus)
	var fills := {"normal": Color("ffcb56"), "hover": Color("ffd875"), "pressed": Color("efb346"), "disabled": Color("d7bb86")}
	for state in ["normal", "hover", "pressed", "disabled"]:
		var pressed: bool = state == "pressed"
		var edge := Color("947956") if state == "disabled" else Color("995217")
		var style := box_style(fills[state], edge, radius)
		style.border_width_bottom = 4 if pressed else (8 if large else 6)
		style.shadow_color = Color("71471a54")
		style.shadow_size = 2
		style.shadow_offset = Vector2(0.0, 1.0 if pressed else 3.0)
		style.expand_margin_top = -4.0 if pressed else 0.0
		style.content_margin_left = 73.0 if large else 12.0
		style.content_margin_right = 20.0 if large else 10.0
		style.content_margin_top = 9.0 if pressed else 3.0
		style.content_margin_bottom = 5.0 if pressed else 9.0
		_hint.add_theme_stylebox_override(state, style)

	var rim := Panel.new()
	rim.mouse_filter = MOUSE_FILTER_IGNORE
	var rim_style := box_style(Color.TRANSPARENT, Color("fff3bf"), radius - 5)
	rim_style.draw_center = false
	rim_style.set_border_width_all(1)
	rim_style.border_width_top = 2
	rim.add_theme_stylebox_override("panel", rim_style)
	_hint.add_child(rim)
	rim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rim.offset_left = 5.0
	rim.offset_top = 5.0
	rim.offset_right = -5.0
	rim.offset_bottom = -10.0 if large else -8.0
	_hint.button_down.connect(func() -> void: rim.offset_top = 9.0)
	_hint.button_up.connect(func() -> void: rim.offset_top = 5.0)

func _style_framed_title() -> void:
	var face := box_style(Color("fff7e3"), Color("39475d"), 8)
	face.shadow_color = Color("5234293a")
	face.shadow_size = 2
	face.shadow_offset = Vector2(0.0, 2.0)
	face.content_margin_left = 17.0
	face.content_margin_right = 17.0
	_header.add_theme_stylebox_override("normal", face)
	_header.add_theme_color_override("font_color", Color("283749"))
	_header.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var inner_rule := Panel.new()
	inner_rule.name = "FrameRule"
	inner_rule.mouse_filter = MOUSE_FILTER_IGNORE
	var rule_style := box_style(Color.TRANSPARENT, Color("9ba1aa"), 4)
	rule_style.draw_center = false
	rule_style.set_border_width_all(1)
	inner_rule.add_theme_stylebox_override("panel", rule_style)
	_header.add_child(inner_rule)
	inner_rule.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner_rule.offset_left = 4.0
	inner_rule.offset_top = 4.0
	inner_rule.offset_right = -4.0
	inner_rule.offset_bottom = -4.0

func _build_collection_viewport() -> void:
	_collection_viewport = Control.new()
	_collection_viewport.name = "CollectionScroll"
	_collection_viewport.set_meta(&"page_layout_selectable", true)
	_collection_viewport.clip_contents = true
	_collection_viewport.mouse_filter = MOUSE_FILTER_STOP
	_collection_viewport.mouse_force_pass_scroll_events = false
	_collection_viewport.gui_input.connect(_on_collection_input)
	add_child(_collection_viewport)
	_collection_viewport.add_child(_clues)
	_collection_viewport.mouse_default_cursor_shape = CURSOR_DRAG
	_collection_scroll_track = ColorRect.new()
	_collection_scroll_track.name = "ScrollTrack"
	_collection_scroll_track.color = Color("ead2b1")
	_collection_scroll_track.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_collection_scroll_track)
	_collection_scroll_thumb = ColorRect.new()
	_collection_scroll_thumb.name = "ScrollThumb"
	_collection_scroll_thumb.color = PAPER_EDGE
	_collection_scroll_thumb.mouse_filter = MOUSE_FILTER_IGNORE
	_collection_scroll_track.add_child(_collection_scroll_thumb)


func _set_collection_scroll(offset: float) -> void:
	if not _extended_collection:
		return
	var maximum := maxf(0.0, _clues.size.x - _collection_viewport.size.x)
	_collection_scroll = clampf(offset, 0.0, maximum)
	_clues.position.x = -_collection_scroll
	_collection_scroll_track.visible = maximum > 0.0
	if maximum > 0.0:
		var thumb_width := _collection_scroll_track.size.x * _collection_viewport.size.x / _clues.size.x
		var left := (_collection_scroll_track.size.x - thumb_width) * _collection_scroll / maximum
		_place(_collection_scroll_thumb, left, 0.0, thumb_width, _collection_scroll_track.size.y)

func _ensure_collection_slot_visible(index: int) -> void:
	if not _extended_collection or index < 0:
		return
	var left := index * COLLECTION_TILE_PITCH
	var right := left + EXTENDED_TILE_WIDTH
	var visible_right := _collection_scroll + _collection_viewport.size.x
	if left < _collection_scroll:
		_set_collection_scroll(left)
	elif right > visible_right:
		_set_collection_scroll(right - _collection_viewport.size.x)

func _on_collection_input(event: InputEvent) -> void:
	_collection_viewport.accept_event()
	# The native touch owns a swipe or tap, just as it does in the scene.
	if not _enabled or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_handle_collection_press(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_move_collection_press(event.index, event.position)
	elif event is InputEventMouseMotion:
		_move_collection_press(COLLECTION_MOUSE_POINTER, event.position)
	elif event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_handle_collection_press(COLLECTION_MOUSE_POINTER, event.position, event.pressed, event.canceled)
			MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					_set_collection_scroll(_collection_scroll - COLLECTION_TILE_PITCH)
			MOUSE_BUTTON_WHEEL_RIGHT, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					_set_collection_scroll(_collection_scroll + COLLECTION_TILE_PITCH)

func _handle_collection_press(pointer: int, point: Vector2, pressed: bool, canceled: bool) -> void:
	if pressed and not canceled:
		if _collection_pointer == COLLECTION_NO_POINTER:
			_collection_pointer = pointer
			_collection_press_position = point
			_collection_press_scroll = _collection_scroll
			_collection_dragged = false
		elif _collection_pointer != pointer:
			_collection_dragged = true
		return
	if _collection_pointer != pointer:
		return
	_move_collection_press(pointer, point)
	_collection_pointer = COLLECTION_NO_POINTER
	if canceled or _collection_dragged or not Rect2(Vector2.ZERO, _collection_viewport.size).has_point(point):
		return
	var local := point - _clues.position
	for i in _tiles.size():
		if _tiles[i].get_rect().has_point(local) and _collection_reviews[i].visible and not _collection_reviews[i].disabled:
			_collection_reviews[i].pressed.emit()
			return

func _move_collection_press(pointer: int, point: Vector2) -> void:
	if _collection_pointer != pointer:
		return
	var distance := point - _collection_press_position
	_collection_dragged = _collection_dragged or distance.length() > COLLECTION_DRAG_SLOP
	if _collection_dragged:
		_set_collection_scroll(_collection_press_scroll - distance.x)

func _room_navigation_button(id: String) -> Button:
	var button := Button.new()
	button.name = id
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.set_meta(&"page_layout_selectable", true)
	button.set_meta(&"page_layout_dynamic_text", true)
	button.add_theme_font_size_override("font_size", 21)
	for color_name in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color", "font_disabled_color"]:
		button.add_theme_color_override(color_name, PAPER_INK)
	button.add_theme_stylebox_override("normal", box_style(Color("f4e4ca"), Color("d2a987"), 13))
	button.add_theme_stylebox_override("hover", box_style(Color("fff6e3"), PAPER_EDGE, 13))
	button.add_theme_stylebox_override("pressed", box_style(Color("fff8e9"), Color("a34c3d"), 13))
	button.add_theme_stylebox_override("hover_pressed", box_style(Color("fff8e9"), Color("a34c3d"), 13))
	button.add_theme_stylebox_override("disabled", box_style(Color("f4e4ca"), Color("d2a987"), 13))
	var focus := box_style(Color.TRANSPARENT, Color("a34c3d"), 13)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	return button

func _add_room_button(id: String) -> void:
	var button := _room_navigation_button(("Room_" + id).validate_node_name())
	button.toggle_mode = true
	button.pressed.connect(func() -> void:
		button.set_pressed_no_signal(id == _active_room)
		room_requested.emit(id)
	)
	add_child(button)
	_room_buttons[id] = button

func show_room(id: String) -> void:
	if _scene_room_switch:
		var rooms := _pack.room_ids()
		_next_room = rooms[(rooms.find(id) + 1) % rooms.size()]
		var returning: bool = _next_room == rooms.front()
		var action := "回" if returning else "去"
		var destination := action + _pack.room_title(_next_room)
		var destination_icon := _pack.texture("roomSwitch:" + _next_room)
		_room_switch.flat = destination_icon != null and bool(_pack.presentation.get("roomSwitchFlatIcon", false))
		if destination_icon != null:
			_room_switch.text = ""
			_room_switch.icon = destination_icon
		elif _room_switch_labels:
			_room_switch.icon = null
			_room_switch.text = destination
		else:
			_room_switch.icon = BEDROOM_ICON if returning else BATHROOM_ICON
		_room_switch.accessibility_name = destination
		for i in _tile_ids.size():
			_key_buttons[i].visible = _pack.room_for_target(_tile_ids[i]) == id
		_collection_pointer = COLLECTION_NO_POINTER
		close_hints()
		return
	if _room_buttons.is_empty():
		return
	_active_room = id
	for room_id: String in _room_buttons:
		_room_buttons[room_id].set_pressed_no_signal(room_id == id)
	for i in _tile_ids.size():
		var local := _pack.room_for_target(_tile_ids[i]) == id
		_tiles[i].visible = local
		_key_buttons[i].visible = local
	_collection_found_count = -1
	_collection_lesson = ""
	close_hints()

func _header_text(id: String, value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.name = id
	label.set_meta(&"page_layout_selectable", true)
	label.text = value
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color("162a22"))
	label.add_theme_constant_override("outline_size", 4)
	add_child(label)
	return label

func _icon_button(id: String, image: Texture2D, tip: String) -> Button:
	var button := Button.new()
	button.name = id
	button.icon = image
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.expand_icon = true
	button.tooltip_text = tip
	button.accessibility_name = tip
	for state in ["normal", "hover", "pressed", "disabled"]:
		var fill := Color(1.0, 0.91, 0.65, 0.0)
		if state == "hover" or state == "pressed":
			fill.a = 0.16 if state == "hover" else 0.28
		var style := box_style(fill, Color.TRANSPARENT, 12)
		style.set_content_margin_all(5.0)
		button.add_theme_stylebox_override(state, style)
	var focus := box_style(Color.TRANSPARENT, Color("fff2bf"), 12)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	add_child(button)
	return button

func _add_clue(pack: Pack, target: Dictionary) -> void:
	var id: String = target["id"]
	var tile := Panel.new()
	tile.name = ("Clue_" + id).validate_node_name()
	tile.set_meta(&"page_layout_selectable", true)
	tile.custom_minimum_size = Vector2(67.0, 70.0)
	tile.mouse_filter = MOUSE_FILTER_IGNORE
	tile.accessibility_name = str(target["name"])
	tile.add_theme_stylebox_override("panel", _normal_tile)
	if _collection:
		tile.custom_minimum_size = Vector2(EXTENDED_TILE_WIDTH, EXTENDED_TILE_HEIGHT) if _extended_collection else Vector2(0.0, 91.0)
		tile.size_flags_horizontal = SIZE_FILL if _extended_collection else SIZE_EXPAND_FILL
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.set_meta(&"page_layout_selectable", true)
	icon.texture = pack.texture("icon:" + id)
	icon.mouse_filter = MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.modulate = Color(0.0, 0.0, 0.0, 0.8)
	tile.add_child(icon)
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 7.0
	icon.offset_top = 7.0
	icon.offset_right = -7.0
	icon.offset_bottom = -7.0
	if _collection:
		icon.hide()
		icon.offset_bottom = -24.0 if _extended_collection else -35.0
		_add_collection_details(pack, target, tile)
	else:
		var check_mark := Label.new()
		check_mark.text = "✓"
		check_mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		check_mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		check_mark.mouse_filter = MOUSE_FILTER_IGNORE
		check_mark.add_theme_font_size_override("font_size", 36)
		check_mark.add_theme_color_override("font_color", Color("dc4f43"))
		tile.add_child(check_mark)
		check_mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		check_mark.hide()
		_ticks.append(check_mark)
	_clues.add_child(tile)
	_tile_ids.append(id)
	_tiles.append(tile)
	_icons.append(icon)
	_tile_found.append(false)

func _add_collection_details(pack: Pack, target: Dictionary, tile: Panel) -> void:
	var id: String = target["id"]
	var scene := pack.texture("scene")
	var name_height := 27.0 if _extended_collection else 33.0
	var mat := Panel.new()
	mat.name = "Mat"
	mat.mouse_filter = MOUSE_FILTER_IGNORE
	mat.add_theme_stylebox_override("panel", _thumbnail_mat_style)
	tile.add_child(mat)
	tile.move_child(mat, 0)
	mat.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_KEEP_SIZE, 3)

	var thumbnail_art := pack.texture("collection:" + id)
	if thumbnail_art == null:
		var crop := AtlasTexture.new()
		crop.atlas = scene
		crop.region = pack.art_texture_region(pack.bounds(id).grow(12.0)).intersection(Rect2(Vector2.ZERO, scene.get_size()))
		crop.filter_clip = true
		thumbnail_art = crop
	var thumbnail := TextureRect.new()
	thumbnail.name = "Thumbnail"
	thumbnail.texture = thumbnail_art
	thumbnail.mouse_filter = MOUSE_FILTER_IGNORE
	thumbnail.clip_contents = true
	thumbnail.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumbnail.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if _extended_collection else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tile.add_child(thumbnail)
	thumbnail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thumbnail.offset_left = 6.0
	thumbnail.offset_top = 5.0
	thumbnail.offset_right = -6.0
	thumbnail.offset_bottom = -name_height
	thumbnail.hide()
	_collection_thumbnails.append(thumbnail)

	var label := Label.new()
	label.name = "ShortName"
	label.text = str(target.get("shortName", target["name"]))
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.add_theme_font_size_override("font_size", 15 if _extended_collection else 18)
	label.add_theme_color_override("font_color", PAPER_INK)
	tile.add_child(label)
	label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	label.offset_left = 4.0
	label.offset_right = -4.0
	label.offset_top = -name_height
	label.offset_bottom = -4.0
	label.hide()
	_collection_labels.append(label)

	var review := Button.new()
	review.name = "Review"
	review.accessibility_name = "查看%s的说明" % label.text
	review.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "disabled"]:
		review.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var focus := box_style(Color.TRANSPARENT, COLLECTION_FRAME_INK, 12)
	focus.draw_center = false
	review.add_theme_stylebox_override("focus", focus)
	if _extended_collection:
		# The clipped viewport handles both taps and swipes across filled slots.
		review.mouse_filter = MOUSE_FILTER_IGNORE
		review.focus_entered.connect(func() -> void: _ensure_collection_slot_visible(_tiles.find(tile)))
	review.pressed.connect(func() -> void:
		close_hints()
		_collection_lesson = str(target["lesson"])
		set_caption(_collection_lesson if _collection_feedback != null else "")
	)
	tile.add_child(review)
	review.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	review.hide()
	_collection_reviews.append(review)

func _add_key_button(target: Dictionary) -> void:
	var button := Button.new()
	var id: String = target["id"]
	button.name = "Keyboard_" + id
	button.text = "圈出" + str(target["name"])
	button.mouse_filter = MOUSE_FILTER_IGNORE
	button.modulate.a = 0.0
	button.focus_entered.connect(func() -> void: button.modulate.a = 1.0)
	button.focus_exited.connect(func() -> void: button.modulate.a = 0.0)
	button.pressed.connect(func() -> void: keyboard_target.emit(id))
	add_child(button)
	_key_buttons.append(button)

func set_interactive(value: bool) -> void:
	_enabled = value
	_back.disabled = not value
	_hint.disabled = not value
	_pause.disabled = not value
	if _extended_collection:
		_collection_pointer = COLLECTION_NO_POINTER
	if _collection_feedback != null:
		_collection_feedback.paused = not value
	if not value:
		close_hints()
		for button in _key_buttons:
			button.disabled = true
		for button in _collection_reviews:
			button.disabled = true
		for id: String in _room_buttons:
			_room_buttons[id].disabled = true
		if _room_switch != null:
			_room_switch.disabled = true

func set_caption(value: String) -> void:
	_caption_value = value
	if _collection_feedback != null:
		if value.is_empty():
			_collection_feedback.stop()
		else:
			_collection_feedback.start()
	_refresh_caption()

func _refresh_caption() -> void:
	var value := _caption_value
	if _collection and _collection_feedback == null and value.is_empty():
		value = _collection_lesson if not _collection_lesson.is_empty() else "点出画面里的隐患。"
	_caption.text = value
	_caption_panel.visible = not value.is_empty()
	if _caption_panel.visible:
		_layout_caption()
		_layout_caption.call_deferred() # Label recomputes minimum height after its width is assigned.

func update_run(run: Rules) -> void:
	if _extended_collection and _collection_run != run:
		_collection_run = run
		_collection_pointer = COLLECTION_NO_POINTER
		_set_collection_scroll(0.0)
	var is_resolved := run.phase in [Rules.Phase.REVEAL, Rules.Phase.COMPLETE]
	update_progress(run.found, run.duration_ms, run.duration_ms - run.elapsed_ms,
		run.phase == Rules.Phase.PLAYING, is_resolved, not run.marking_id.is_empty())
	var can_switch := _enabled and (run.phase == Rules.Phase.PLAYING or run.phase == Rules.Phase.REVEAL) and not run.final_mark_pending()
	for id: String in _room_buttons:
		_room_buttons[id].disabled = not can_switch
	if _room_switch != null:
		_room_switch.disabled = not can_switch

func update_progress(found_ids: Array[String], duration_ms: float, remaining_ms: float,
		playing: bool, resolved: bool, marking: bool) -> void:
	var left := clampf(remaining_ms, 0.0, duration_ms)
	_remaining = left / duration_ms if duration_ms > 0.0 and (not resolved or _countdown != null) else 0.0
	if _countdown != null:
		_update_collection_timer(left)
	_resolved = resolved
	var is_playing := _enabled and playing
	_hint.disabled = not is_playing
	for i in range(_tile_ids.size()):
		var found := found_ids.has(_tile_ids[i])
		if _tile_found[i] != found:
			_tile_found[i] = found
			if _collection:
				_collection_thumbnails[i].visible = found
				_collection_labels[i].visible = found
				_collection_reviews[i].visible = found
				_icons[i].visible = _hints_shown and not found
			else:
				_tiles[i].add_theme_stylebox_override("panel", _found_tile if found else _normal_tile)
				_icons[i].modulate.a = 0.2 if found else 0.8
				_ticks[i].visible = found
		if _collection:
			_collection_reviews[i].disabled = not is_playing or not found
		_key_buttons[i].disabled = not is_playing or found or marking
	if _collection and _collection_found_count != found_ids.size():
		_collection_found_count = found_ids.size()
		_eyebrow.text = "已找到 %d / %d" % [_collection_found_count, _tile_ids.size()]
		_collection_lesson = ""
		if _room_buttons.is_empty():
			if not found_ids.is_empty():
				var latest: String = found_ids.back()
				_collection_lesson = _pack.target_text(latest, "lesson")
				_ensure_collection_slot_visible(_tile_ids.find(latest))
		else:
			var room_found := {}
			for id in found_ids:
				var room := _pack.room_for_target(id)
				room_found[room] = int(room_found.get(room, 0)) + 1
				if room == _active_room:
					_collection_lesson = _pack.target_text(id, "lesson")
			for id: String in _room_buttons:
				var button: Button = _room_buttons[id]
				var title := _pack.room_title(id)
				var found: int = room_found.get(id, 0)
				button.text = "%s  %d/%d" % [title, found, _room_target_counts[id]]
				button.accessibility_name = "%s，已找到 %d 处，共 %d 处" % [title, found, _room_target_counts[id]]
		_refresh_caption()
	queue_redraw()

func _update_collection_timer(remaining_ms: float) -> void:
	var seconds := ceili(remaining_ms / 1000.0)
	var value := "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if _countdown.text != value:
		_countdown.text = value

func toggle_hints() -> void:
	if not _enabled or _hint.disabled:
		return
	_close_timer.stop()
	_pinned = not _pinned
	_hovered = false
	_focused = false
	_sync_hints()

func close_hints() -> void:
	_close_timer.stop()
	_pinned = false
	_hovered = false
	_focused = false
	_sync_hints()

func hints_visible() -> bool:
	return _hints_shown if _collection else _clues.visible

func _hover_open() -> void:
	if _enabled and not _hint.disabled:
		_close_timer.stop()
		_hovered = true
		_sync_hints()

func _hover_close() -> void:
	if _hovered:
		_close_timer.start()

func _sync_hints() -> void:
	_hints_shown = _enabled and (_pinned or _hovered or _focused)
	if _collection:
		_hint.text = ("收起" if _collection_feedback != null else "收起提示") if _hints_shown else "提示"
		for i in range(_icons.size()):
			_icons[i].visible = _hints_shown and not _tile_found[i]
	else:
		_clues.visible = _hints_shown

func _layout() -> void:
	var navigation_y := 13.0 if _scene_room_switch else (21.0 if _extended_collection else 43.0)
	_place(_back, 14.0, navigation_y, 54.0, 54.0)
	_place(_pause, size.x - 68.0, navigation_y, 54.0, 54.0)
	if _collection:
		_layout_collection()
	else:
		_place(_eyebrow, 78.0, 43.0, maxf(0.0, size.x - 215.0), 20.0)
		_place(_header, 78.0, 61.0, maxf(0.0, size.x - 215.0), 36.0)
		_place(_hint, size.x - 127.0, 43.0, 54.0, 54.0)
		var clue_width := float(_tiles.size() * 67 + maxi(0, _tiles.size() - 1) * 8)
		_place(_clues, (size.x - clue_width) * 0.5, 106.0, clue_width, 70.0)
	for button in _key_buttons:
		_place(button, maxf(0.0, (size.x - 400.0) * 0.5), size.y - 82.0, minf(400.0, size.x), 52.0)
	_layout_caption()
	queue_redraw()

func _layout_collection() -> void:
	var title_width := maxf(0.0, size.x - 144.0)
	_place(_collection_header, 0.0, 0.0, size.x, header_height())
	if _extended_collection:
		var frame_width := minf(title_width, COLLECTION_TITLE_MAX_WIDTH)
		var frame_x := (size.x - frame_width) * 0.5
		if _room_switch_in_header:
			frame_width = minf(frame_width, maxf(0.0, title_width - 76.0))
			frame_x = minf((size.x - frame_width) * 0.5, size.x - 150.0 - frame_width)
		_place(_header, frame_x, 10.0, frame_width, COLLECTION_TITLE_HEIGHT)
		_place(_eyebrow, 72.0, 53.0, title_width, 23.0)
	else:
		_place(_header, 72.0, 42.0, title_width, 36.0)
		_place(_eyebrow, 72.0, 77.0, title_width, 23.0)
	var tray_height := footer_height()
	var tray_y := size.y - tray_height
	var content_width := minf(544.0, size.x - 32.0)
	var left := (size.x - content_width) * 0.5
	if _room_switch_in_header:
		_place(_room_switch, size.x - 142.0, 13.0, 68.0, 54.0)
	elif _scene_room_switch:
		var switch_inset := 68.0 if _pack.skin.has("photoHeads") else 80.0
		_place(_room_switch, size.x - switch_inset, header_height() + 12.0, 64.0, 64.0)
	if not _room_buttons.is_empty():
		var tab_width := (content_width - 8.0 * (_room_buttons.size() - 1)) / _room_buttons.size()
		var index := 0
		for id: String in _room_buttons:
			_place(_room_buttons[id], left + float(index) * (tab_width + 8.0), HEADER_HEIGHT, tab_width, ROOM_ROW_HEIGHT - 10.0)
			index += 1
	_place(_collection_footer, 0.0, tray_y, size.x, tray_height)
	if _extended_collection:
		var caption_space := ROOM_CAPTION_ROW_HEIGHT if _scene_room_switch else 0.0
		_place(_collection_rail, left - 6.0, COLLECTION_RAIL_TOP + caption_space, content_width + 12.0, COLLECTION_RAIL_BOTTOM - COLLECTION_RAIL_TOP)
		_place(_collection_viewport, left, tray_y + COLLECTION_ROW_TOP + caption_space, content_width, EXTENDED_TILE_HEIGHT)
		var strip_width := _tiles.size() * COLLECTION_TILE_PITCH - COLLECTION_TILE_GAP
		_place(_clues, 0.0, 0.0, strip_width, EXTENDED_TILE_HEIGHT)
		_place(_collection_scroll_track, left, tray_y + COLLECTION_SCROLL_TOP + caption_space, content_width, COLLECTION_SCROLL_HEIGHT)
		_set_collection_scroll(_collection_scroll)
		var rail := _countdown_rect(COLLECTION_TIMER_Y)
		_place(_countdown, rail.end.x + COLLECTION_TIMER_GAP, COLLECTION_TIMER_Y - 1.0, COLLECTION_TIMER_TEXT_WIDTH, 26.0)
		var hint_width := minf(250.0, content_width * 0.62)
		_place(_hint, (size.x - hint_width) * 0.5, tray_y + caption_space + COLLECTION_RAIL_BOTTOM + 4.0, hint_width, COLLECTION_HINT_HEIGHT)
	else:
		_place(_collection_rail, left - 6.0, 7.0, content_width + 12.0, 99.0)
		_place(_clues, left, tray_y + 11.0, content_width, 91.0)
		_place(_hint, left + content_width - 144.0, tray_y + 112.0, 144.0, 50.0)

func header_height() -> float:
	return HEADER_HEIGHT if _room_buttons.is_empty() else HEADER_HEIGHT + ROOM_ROW_HEIGHT

func footer_height() -> float:
	if not _collection:
		return 0.0
	if _scene_room_switch:
		return EXTENDED_TRAY_HEIGHT + ROOM_CAPTION_ROW_HEIGHT
	return EXTENDED_TRAY_HEIGHT if _extended_collection else TRAY_HEIGHT

func uses_inset_playfield() -> bool:
	return _extended_collection

func _layout_caption() -> void:
	if _caption.text.is_empty() or size.x <= 62.0:
		return
	if _scene_room_switch:
		var panel_width := _collection_viewport.size.x
		_place(_caption_panel, _collection_viewport.position.x, _collection_footer.position.y + 4.0, panel_width, ROOM_CAPTION_HEIGHT)
		_place(_caption, 14.0, 4.0, panel_width - 28.0, ROOM_CAPTION_HEIGHT - 8.0)
		return
	if _extended_collection:
		var font := _caption.get_theme_font("font")
		var font_size := _caption.get_theme_font_size("font_size")
		var width_max := minf(430.0, size.x - 36.0)
		var text_width := ceilf(font.get_string_size(_caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
		var width := clampf(text_width + 34.0, minf(180.0, width_max), width_max)
		var ink_width := width - 28.0
		var ink_height := ceilf(font.get_multiline_string_size(_caption.text, HORIZONTAL_ALIGNMENT_CENTER, ink_width, font_size, -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE).y)
		var height := maxf(36.0, ink_height + 14.0)
		_place(_caption_panel, (size.x - width) * 0.5, _collection_footer.position.y - height - 9.0, width, height)
		_place(_caption, 14.0, 7.0, ink_width, height - 14.0)
		return
	if _collection:
		var left := _clues.position.x
		var width := maxf(0.0, _hint.position.x - left - 10.0)
		_place(_caption_panel, left, _hint.position.y - 7.0, width, 64.0)
		_place(_caption, 10.0, 2.0, maxf(0.0, width - 20.0), 60.0)
		return
	var font := _caption.get_theme_font("font")
	var text_width := ceilf(font.get_string_size(_caption.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x)
	var width := minf(516.0, minf(size.x - 26.0, maxf(190.0, text_width + 39.0)))
	var ink_width := width - 36.0
	var ink_height := ceilf(font.get_multiline_string_size(_caption.text, HORIZONTAL_ALIGNMENT_CENTER, ink_width, 22, -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE).y)
	var height := maxf(30.0, ink_height) + 22.0
	_place(_caption_panel, (size.x - width) * 0.5, size.y - height - 23.0, width, height)
	_place(_caption, 18.0, 11.0, ink_width, height - 22.0)

func _draw() -> void:
	if _header == null or size.x <= 28.0:
		return
	if _collection:
		draw_rect(Rect2(0.0, 0.0, size.x, header_height()), PAPER)
		draw_rect(Rect2(0.0, header_height() - 3.0, size.x, 3.0), PAPER_EDGE)
	else:
		var pts := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0.0), Vector2(size.x, 123.0), Vector2(0.0, 123.0)])
		var shade := Color(0.08, 0.14, 0.13, 0.9)
		var clear := Color(0.08, 0.14, 0.13, 0.0)
		draw_polygon(pts, PackedColorArray([shade, shade, clear, clear]))
	_draw_countdown(_countdown_rect(COLLECTION_TIMER_Y if _extended_collection else 9.0))

func _countdown_rect(y: float) -> Rect2:
	var label_space := COLLECTION_TIMER_GAP + COLLECTION_TIMER_TEXT_WIDTH if _countdown != null else 0.0
	var cap := COLLECTION_TIMER_RAIL_WIDTH if _countdown != null else 494.0
	var available := size.x - label_space - 28.0
	var rail_width := minf(available, cap) if _extended_collection else available
	var left := (size.x - rail_width - label_space) * 0.5
	return Rect2(left, y, rail_width, rail_width * RAIL.get_height() / RAIL.get_width())

func _draw_countdown(rail: Rect2) -> void:
	draw_texture_rect(RAIL, rail, false)
	if _remaining > 0.0:
		var tint := Color("f3a68b") if _remaining <= 0.20 else Color.WHITE
		var src := Rect2(GOLD.get_width() * 0.039, GOLD.get_height() * (0.34 + 0.045), GOLD.get_width() * 0.922 * _remaining, GOLD.get_height() * 0.42)
		var dest := Rect2(rail.position + rail.size * Vector2(0.039, 0.34), rail.size * Vector2(0.922 * _remaining, 0.42))
		draw_texture_rect_region(GOLD, dest, src, tint)
	if not _resolved:
		var boundary := rail.position + rail.size * Vector2(0.039 + 0.922 * _remaining, 0.55)
		var petal_offset := Vector2(10.0, 17.0) if _extended_collection else Vector2(13.0, 25.5)
		var petal_size := Vector2(20.0, 21.0) if _extended_collection else Vector2(26.0, 27.0)
		draw_texture_rect(PETAL, Rect2(boundary - petal_offset, petal_size), false)

static func _place(control: Control, x: float, y: float, w: float, h: float) -> void:
	control.position = Vector2(x, y)
	control.size = Vector2(w, h)

static func box_style(fill: Color, edge: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	return style
