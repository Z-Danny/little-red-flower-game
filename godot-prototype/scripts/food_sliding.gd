extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Board = preload("res://scripts/food_sliding_board.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const BAG_ART := preload("res://assets/find_three/food-sliding-skin/tiger-cloth-bag.webp")
const OUTLET_ART := preload("res://assets/find_three/food-sliding-skin/vending-pickup-hatch.webp")
const DESIGN := Vector2(576, 1024)
const CELL := 96.0
const BOARD_ORIGIN := Vector2(48, 292)
const PAPER := Color("fff5df")
const INK := Color("57392c")
const WOOD := Color("91674d")
const GREEN := Color("426c56")
const GATE := Color("f5bf66")
const SLIDE_HINT := "沿空格滑动，把清单食材送到取货口。"
const NO_POINTER := -2
const MOUSE_POINTER := -1

var _entry: Dictionary
var _content: Dictionary
var _model: Board
var _round := 0
var _elapsed := 0.0
var _finished := false
var _busy := false
var _paused := false
var _has_focus := true
var _background: TextureRect
var _design: Control
var _board: Control
var _slide_layer: Control
var _order_name: Label
var _order_count: Label
var _notice: Label
var _gate_cell: Panel
var _gate_sign: TextureRect
var _gate_title: Label
var _reset_button: Button
var _next_button: Button
var _pause_overlay: ColorRect
var _resume_button: Button
var _pause_button: Button
var _slots: Array[Dictionary] = []
var _tiles: Dictionary = {}
var _art: Dictionary = {}
var _pointer := NO_POINTER
var _held := ""
var _press := Vector2.ZERO
var _direction := Vector2i.ZERO
var _available := 0
var _exit_drag := false
var _visual_travel := 0.0

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_content = Catalog.read_json(str(_entry.get("content_path", "")))
	var art_path: String = _content.get("background", "")
	var backdrop := load(art_path) as Texture2D if ResourceLoader.exists(art_path, "Texture2D") else null
	_background = Chrome.image(self, backdrop, Rect2(Vector2.ZERO, DESIGN), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_design = Control.new()
	_design.name = "Design"
	_design.mouse_filter = MOUSE_FILTER_IGNORE
	_place(self, _design, Rect2(Vector2.ZERO, DESIGN))
	_build_header()
	resized.connect(_fit_screen)
	_fit_screen()
	if not _load_rules():
		_label(_design, "DataError", Rect2(36, 108, 504, 60), "棋盘未加载，请返回地图。", 26)
		_pause_button.hide()
		return
	_build_order_card()
	_build_tray()
	_build_footer()
	_build_pause()
	_open_round(0)

func _load_rules() -> bool:
	var rounds: Variant = _content.get("boards")
	var items: Variant = _content.get("items")
	if not rounds is Array or rounds.size() != 3 or not items is Dictionary or _background.texture == null:
		return false
	for order: Variant in rounds:
		if not order is Dictionary or not Board.is_valid(order, items):
			return false
	for id: String in items:
		var item: Variant = items[id]
		if not item is Dictionary or not item.get("name") is String or not item.get("asset") is String:
			return false
		if not ResourceLoader.exists(item.asset, "Texture2D"):
			return false
		_art[id] = load(item.asset) as Texture2D
	return true

func _fit_screen() -> void:
	var zoom := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	if zoom > 0.0:
		_design.scale = Vector2.ONE * zoom
		_design.position = (size - DESIGN * zoom) * 0.5

func _build_header() -> void:
	var header := _panel(_design, "Header", Rect2(17, 12, 542, 62), PAPER, WOOD, 24)
	var back := _button(header, "Back", Rect2(3, 0, 68, 62), "")
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.accessibility_name = back.tooltip_text
	back.pressed.connect(_leave)
	_label(header, "Title", Rect2(72, 0, 398, 62), str(_entry.get("title", "食材装袋挑战")), 31)
	_pause_button = _button(header, "Pause", Rect2(471, 0, 68, 62), "")
	Chrome.hud(_pause_button, Chrome.PAUSE, "暂停")
	_pause_button.accessibility_name = _pause_button.tooltip_text
	_pause_button.pressed.connect(_set_pause.bind(true))

func _build_order_card() -> void:
	var order := _panel(_design, "OrderCard", Rect2(25, 94, 526, 163), PAPER, WOOD, 20)
	_order_name = _label(order, "CurrentOrder", Rect2(19, 4, 300, 41), "", 24, HORIZONTAL_ALIGNMENT_LEFT)
	_order_count = _label(order, "Progress", Rect2(330, 4, 176, 41), "", 23, HORIZONTAL_ALIGNMENT_RIGHT)
	for index in 3:
		var slot := _bag(order, "Request%d" % (index + 1), Rect2(14 + 169 * index, 47, 160, 102))
		var icon := Chrome.image(slot, null, Rect2(43, 11, 74, 55), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		var tag := _panel(slot, "NameTag", Rect2(13, 67, 134, 24), PAPER, WOOD, 8)
		var label := _label(tag, "FoodName", Rect2(1, 0, 132, 24), "", 18)
		var stamp := _panel(slot, "Check", Rect2(104, 5, 50, 28), Color("d6e8ca"), GREEN, 10)
		_label(stamp, "Label", Rect2(1, 0, 48, 28), "已取", 15)
		_slots.append({"icon": icon, "label": label, "tag": tag, "stamp": stamp})

func _build_tray() -> void:
	_panel(_design, "TrayFrame", Rect2(37, 281, 502, 591), WOOD, INK, 20)
	_board = Control.new()
	_board.name = "Grid"
	_board.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_design, _board, Rect2(BOARD_ORIGIN, Vector2(Board.GRID) * CELL))
	for row in Board.GRID.y:
		for col in Board.GRID.x:
			var cell := Vector2i(col, row)
			var outlet := cell == Board.EXIT
			var base_color := GATE if outlet else Color("d9b48b")
			var grid_cell := _panel(_board, "Cell%d_%d" % [col, row], _tile_rect(Rect2i(cell, Vector2i.ONE)), base_color, WOOD, 10)
			if outlet:
				_gate_cell = grid_cell
			else:
				grid_cell.set_meta(&"page_layout_selectable", false)
	var outlet_width := 276.0
	var outlet_height := outlet_width * OUTLET_ART.get_height() / OUTLET_ART.get_width()
	var outlet_center := BOARD_ORIGIN + (Vector2(Board.EXIT) + Vector2(0.5, 1.0)) * CELL
	var outlet_box := Rect2(outlet_center - Vector2(outlet_width * 0.5, 4), Vector2(outlet_width, outlet_height))
	_gate_sign = Chrome.image(_design, OUTLET_ART, outlet_box)
	_gate_sign.name = "PickupGate"
	_gate_sign.z_index = 2
	_gate_title = _label(_gate_sign, "GateLabel", Rect2(0, 13, outlet_width, 29), "取货口", 19)
	_gate_title.add_theme_color_override("font_color", Color("ffdd98"))
	_gate_title.set_meta(&"page_layout_dynamic_text", true)
	_slide_layer = Control.new()
	_slide_layer.name = "Slides"
	_slide_layer.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_board, _slide_layer, Rect2(Vector2.ZERO, _board.size))
	# The hatch sits above the sliding pieces so a collected bag drops beneath its rim.
	_board.z_index = 1

func _build_footer() -> void:
	var footer := _panel(_design, "Footer", Rect2(17, 932, 542, 75), PAPER, WOOD, 19)
	_reset_button = _button(footer, "ResetBoard", Rect2(9, 10, 137, 55), "重摆本袋")
	_reset_button.add_theme_font_size_override("font_size", 20)
	_reset_button.pressed.connect(_reset_round)
	_notice = _label(footer, "Instructions", Rect2(160, 4, 369, 67), "", 21)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.set_meta(&"page_layout_dynamic_text", true)
	_next_button = _button(footer, "ContinueOrder", Rect2(139, 9, 264, 57), "下一袋")
	_next_button.pressed.connect(_continue)

func _build_pause() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.color = Color("2a201bbb")
	_pause_overlay.mouse_filter = MOUSE_FILTER_STOP
	_pause_overlay.z_index = 5
	_place(_design, _pause_overlay, Rect2(Vector2.ZERO, DESIGN))
	var dialog := _panel(_pause_overlay, "PauseCard", Rect2(99, 348, 378, 317), PAPER, WOOD, 25)
	_label(dialog, "Title", Rect2(15, 16, 348, 59), "暂停", 32)
	_resume_button = _button(dialog, "Resume", Rect2(34, 80, 310, 60), "继续")
	_resume_button.pressed.connect(_set_pause.bind(false))
	var restart := _button(dialog, "Restart", Rect2(34, 150, 310, 60), "从第一袋重来")
	restart.pressed.connect(_restart)
	var back := _button(dialog, "Leave", Rect2(34, 221, 310, 60), "返回地图")
	back.pressed.connect(_leave)
	_pause_overlay.hide()

func _open_round(index: int) -> void:
	_cancel_slide()
	_round = index
	var order: Dictionary = _content.boards[index]
	_model = Board.new(order)
	for tile: Button in _tiles.values():
		_slide_layer.remove_child(tile)
		tile.queue_free()
	_tiles.clear()
	for id: String in _model.pieces:
		_add_piece(id)
	_order_name.text = "%s  （%d / %d）" % [order.name, index + 1, _content.boards.size()]
	_notice.text = SLIDE_HINT
	_refresh_order()

func _add_piece(id: String) -> void:
	var piece: Rect2i = _model.pieces[id]
	var button := Button.new()
	button.name = "Piece_" + id
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.set_meta(&"food_piece_id", id)
	_place(_slide_layer, button, _tile_rect(piece))
	var dimensions := button.size
	_bag(button, "BagCloth", Rect2(Vector2.ZERO, dimensions))
	Chrome.image(button, _art[id], Rect2(8, 10, dimensions.x - 16, dimensions.y - 36), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	var tag_width := minf(dimensions.x - 6.0, 126.0)
	var tag := _panel(button, "NameTag", Rect2((dimensions.x - tag_width) * 0.5, dimensions.y - 26, tag_width, 22), PAPER, WOOD, 7)
	var caption := _label(tag, "FoodName", Rect2(0, 0, tag_width, 21), _item_name(id), 15)
	caption.set_meta(&"page_layout_selectable", false)
	button.pressed.connect(_take_or_hint.bind(id))
	_tiles[id] = button
	_style_piece(id)

func _style_piece(id: String) -> void:
	var target := id in _model.required
	var ready := _model.can_take(id)
	var tile: Button = _tiles[id]
	var fill := Color("ffe2a3") if ready else (Color("e4eed3") if target else PAPER)
	var line := GREEN if target else WOOD
	var tag: Panel = tile.get_node("NameTag")
	tag.add_theme_stylebox_override("panel", _style(fill, line, 7, 2))
	var cloth: NinePatchRect = tile.get_node("BagCloth")
	cloth.modulate = Color(1.25, 1.16, 0.94) if ready else Color.WHITE
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		tile.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	var focus := _style(Color.TRANSPARENT, Color("315c48"), 12, 3)
	tile.add_theme_stylebox_override("focus", focus)
	tile.accessibility_name = "取出%s" % _item_name(id) if ready else "滑动%s" % _item_name(id)

func _refresh_order() -> void:
	for index in _slots.size():
		var slot := _slots[index]
		var id := _model.required[index]
		var taken: bool = id in _model.collected
		var icon: TextureRect = slot.icon
		icon.texture = _art[id]
		icon.modulate.a = 0.62 if taken else 1.0
		slot.label.text = _item_name(id)
		slot.stamp.visible = taken
		slot.tag.add_theme_stylebox_override("panel", _style(Color("dce9c9") if taken else PAPER, GREEN if taken else WOOD, 8, 2))
	_order_count.text = "%d / %d 件" % [_model.collected.size(), _model.required.size()]
	var done := _model.is_done()
	_notice.visible = not done
	_reset_button.visible = not done
	_next_button.visible = done
	_next_button.text = "完成装袋" if _round + 1 == _content.boards.size() else "下一袋"
	if done:
		_next_button.grab_focus()
	_refresh_gate()

func _refresh_gate() -> void:
	var ready := false
	for id: String in _model.required:
		if _model.can_take(id):
			ready = true
			break
	var fill := Color("f9a747") if ready else GATE
	_gate_cell.add_theme_stylebox_override("panel", _style(fill, WOOD, 10, 2))
	_gate_sign.modulate = Color(1.16, 1.14, 1.05) if ready else Color.WHITE
	_gate_title.text = "可取货" if ready else "取货口"

func _item_name(id: String) -> String:
	return _content.items[id].name

func _tile_rect(piece: Rect2i) -> Rect2:
	return Rect2(Vector2(piece.position) * CELL + Vector2(4, 4), Vector2(piece.size) * CELL - Vector2(8, 8))

func _input(event: InputEvent) -> void:
	if _model == null or _finished or _paused or _busy or not _has_focus or _model.is_done():
		return
	var handled := false
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			handled = _pointer != NO_POINTER or not _piece_at(_board_point(event.position)).is_empty()
	elif event is InputEventScreenTouch:
		handled = _point_event(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		handled = _point_event(MOUSE_POINTER, event.position, event.pressed)
	elif event is InputEventScreenDrag and event.index == _pointer:
		_drag_to(event.position)
		handled = true
	elif event is InputEventMouseMotion and _pointer == MOUSE_POINTER:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_drag_to(event.position)
		else:
			_cancel_slide()
		handled = true
	elif event is InputEventKey and event.pressed:
		handled = _keyboard_slide(event)
	if handled:
		get_viewport().set_input_as_handled()

func _board_point(point: Vector2) -> Vector2:
	return _board.get_global_transform_with_canvas().affine_inverse() * point

func _piece_at(point: Vector2) -> String:
	if not Rect2(Vector2.ZERO, _board.size).has_point(point):
		return ""
	var cell := Vector2i(floori(point.x / CELL), floori(point.y / CELL))
	for id: String in _model.pieces:
		var piece: Rect2i = _model.pieces[id]
		if piece.has_point(cell):
			return id
	return ""

func _point_event(pointer: int, point: Vector2, down: bool, canceled := false) -> bool:
	if down:
		if _pointer != NO_POINTER:
			return true
		var local := _board_point(point)
		var id := _piece_at(local)
		if id.is_empty():
			return false
		_pointer = pointer
		_held = id
		_press = local
		_tiles[id].grab_focus()
		return true
	if _pointer != pointer:
		return false
	if canceled:
		_cancel_slide()
		return true
	_drag_to(point)
	var id := _held
	var direction := _direction
	var was_exit_drag := _exit_drag
	var travel := _visual_travel
	_cancel_slide()
	if direction == Vector2i.ZERO:
		if _piece_at(_board_point(point)) == id:
			_take_or_hint(id)
	elif was_exit_drag and travel >= CELL * 0.35:
		_take_or_hint(id)
	elif not was_exit_drag:
		var steps := floori(travel / CELL + 0.64)
		if steps > 0:
			_slide(id, direction, steps)
		elif _model.max_steps(id, direction) == 0:
			_notice.text = "这边没有空位，试着挪开别的滑块。"
	return true

func _drag_to(point: Vector2) -> void:
	var offset := _board_point(point) - _press
	if _direction == Vector2i.ZERO:
		if offset.length() < 12.0:
			return
		_direction = Vector2i(signi(int(offset.x)), 0) if absf(offset.x) >= absf(offset.y) else Vector2i(0, signi(int(offset.y)))
		_exit_drag = _direction == Vector2i.DOWN and _model.can_take(_held)
		_available = _model.max_steps(_held, _direction)
	var cap := CELL * 0.63 if _exit_drag else _available * CELL
	_visual_travel = clampf(offset.dot(Vector2(_direction)), 0.0, cap)
	_tiles[_held].position = _tile_rect(_model.pieces[_held]).position + Vector2(_direction) * _visual_travel

func _cancel_slide() -> void:
	if not _held.is_empty() and _tiles.has(_held) and _model.pieces.has(_held):
		_tiles[_held].position = _tile_rect(_model.pieces[_held]).position
	_pointer = NO_POINTER
	_held = ""
	_direction = Vector2i.ZERO
	_available = 0
	_exit_drag = false
	_visual_travel = 0.0

func _keyboard_slide(event: InputEventKey) -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or not focus.has_meta(&"food_piece_id") or _pointer != NO_POINTER:
		return false
	var id: String = focus.get_meta(&"food_piece_id")
	var direction := Vector2i.ZERO
	match event.keycode:
		KEY_LEFT: direction = Vector2i.LEFT
		KEY_RIGHT: direction = Vector2i.RIGHT
		KEY_UP: direction = Vector2i.UP
		KEY_DOWN: direction = Vector2i.DOWN
	if direction == Vector2i.ZERO:
		return false
	if direction == Vector2i.DOWN and _model.can_take(id):
		_take_or_hint(id)
	else:
		_slide(id, direction, 1)
	return true

func _slide(id: String, direction: Vector2i, steps: int) -> void:
	if not _model.move(id, direction, steps):
		_notice.text = "这边没有空位，试着挪开别的滑块。"
		return
	_tiles[id].position = _tile_rect(_model.pieces[id]).position
	_style_piece(id)
	_refresh_gate()
	_notice.text = "点一下食材，或再向下滑，就能取出。" if _model.can_take(id) else SLIDE_HINT

func _take_or_hint(id: String) -> void:
	if _busy or _paused or _finished or not _model.pieces.has(id):
		return
	if not _model.take(id):
		_notice.text = "这件食材不在清单上，先滑开它。" if id not in _model.required else "先把%s滑到金色取货格。" % _item_name(id)
		return
	_busy = true
	var tile: Button = _tiles[id]
	tile.release_focus()
	cue_requested.emit("pickup")
	if not bool(_entry.get("reduced_motion", false)):
		var exit_motion := create_tween().set_parallel(true)
		exit_motion.tween_property(tile, "position:y", tile.position.y + CELL * 0.72, 0.20).set_ease(Tween.EASE_IN)
		exit_motion.tween_property(tile, "modulate:a", 0.0, 0.20)
		await exit_motion.finished
	_slide_layer.remove_child(tile)
	tile.queue_free()
	_tiles.erase(id)
	_busy = false
	_refresh_order()
	if _model.is_done():
		cue_requested.emit("confirm")
	else:
		_notice.text = "已取出%s，继续找清单上的食材。" % _item_name(id)
		_focus_first_piece()

func _focus_first_piece() -> void:
	for id: String in _model.required:
		if _tiles.has(id):
			_tiles[id].grab_focus()
			return

func _reset_round() -> void:
	if not _busy and not _finished:
		_open_round(_round)
		cue_requested.emit("button")

func _continue() -> void:
	if _busy or _paused or _finished or not _model.is_done():
		return
	if _round + 1 < _content.boards.size():
		_open_round(_round + 1)
		return
	_finished = true
	finished.emit(true, _elapsed)

func _restart() -> void:
	_set_pause(false)
	_elapsed = 0.0
	_open_round(0)

func _set_pause(value: bool) -> void:
	if _model == null or _finished or _paused == value or _busy:
		return
	_cancel_slide()
	_paused = value
	_pause_overlay.visible = value
	_pause_overlay.process_mode = Node.PROCESS_MODE_INHERIT if value else Node.PROCESS_MODE_DISABLED
	for node: Control in [_board, _notice.get_parent(), _pause_button.get_parent()]:
		node.process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT
	if value:
		_resume_button.grab_focus()
	else:
		_pause_button.grab_focus()

func _process(delta: float) -> void:
	if _model != null and not _paused and not _finished and _has_focus:
		_elapsed += delta

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and _model != null and not _finished:
		_set_pause(not _paused)
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_has_focus = false
		_cancel_slide()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_has_focus = true

func prepare_layout_editing() -> void:
	_cancel_slide()

func _leave() -> void:
	_cancel_slide()
	_finished = true
	exited.emit()

func result_detail() -> Dictionary:
	return {"title": "三份食材都装好了", "summary": _content.get("summary", "按清单逐件核对品名和数量。"), "safe_art": _background.texture}

func _place(parent: Control, child: Control, bounds: Rect2) -> void:
	parent.add_child(child)
	child.position = bounds.position
	child.size = bounds.size

func _label(parent: Control, id: String, bounds: Rect2, value: String, font_px: int, horizontal := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := Label.new()
	label.name = id
	label.text = value
	label.horizontal_alignment = horizontal
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", font_px)
	_place(parent, label, bounds)
	return label

func _panel(parent: Control, id: String, bounds: Rect2, tint: Color, border: Color, radius: int) -> Panel:
	var panel := Panel.new()
	panel.name = id
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(tint, border, radius, 2, 3))
	_place(parent, panel, bounds)
	return panel

func _button(parent: Control, id: String, bounds: Rect2, value: String) -> Button:
	var button := Button.new()
	button.name = id
	button.text = value
	button.add_theme_font_size_override("font_size", 24)
	_place(parent, button, bounds)
	Chrome.action(button)
	return button

func _bag(parent: Control, id: String, bounds: Rect2) -> NinePatchRect:
	var cloth := NinePatchRect.new()
	cloth.name = id
	cloth.texture = BAG_ART
	cloth.mouse_filter = MOUSE_FILTER_IGNORE
	cloth.patch_margin_left = 18
	cloth.patch_margin_right = 18
	cloth.patch_margin_top = 24
	cloth.patch_margin_bottom = 15
	_place(parent, cloth, bounds)
	return cloth

func _style(tint: Color, border: Color, radius: int, width: int, shadow := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color("643e3159")
	style.shadow_size = shadow
	style.shadow_offset = Vector2(0, 2)
	return style
