extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Orders = preload("res://scripts/food_storage_orders.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const Rain = preload("res://scripts/food_storage_rain.gd")
const BACKDROP_SHADER = preload("res://assets/find_three/storage-backdrop.gdshader")
const ART_PATH := "res://assets/find_three/"
const SKIN_PATH := "res://data/find_three_skin.json"
const DESIGN := Vector2(576, 1024)
const INK := Color("563a2e")
const EDGE := Color("9c6146")
const PAPER := Color("fff7e6")
const GOLD := Color("f3ca89")
const BAG_COLORS := [Color("9bd8ce"), Color("b6bce7"), Color("f4c16f")]
const PROP_PATH := ART_PATH + "props/%s.webp"
const PIECE_SIZE := Vector2(107, 100)
const COUNTDOWN_WARNING := 12
const TIMED_HEADER_EXTRA := 30.0
const DRAG_AREA := Rect2(0.0, 316.0, 576.0, 622.0)
const DRAG_THRESHOLD := 8.0
const NO_POINTER := -2
const MOUSE_POINTER := -1
# The first four sit on the rear counter. The following rows share the
# foreground worktop and leave both refrigerator doors outside the pile.
const FOOD_POSITIONS := [
	Vector2(58, 453), Vector2(145, 440), Vector2(235, 457), Vector2(323, 449),
	Vector2(81, 560), Vector2(164, 550), Vector2(248, 566), Vector2(343, 554),
	Vector2(60, 625), Vector2(149, 611), Vector2(246, 629), Vector2(338, 620),
	Vector2(76, 679), Vector2(172, 676), Vector2(262, 686), Vector2(369, 674),
	Vector2(56, 748), Vector2(158, 735), Vector2(260, 754), Vector2(374, 747),
	Vector2(91, 807), Vector2(188, 815), Vector2(290, 808), Vector2(403, 813),
]
const TILTS := [-11.0, 9.0, -9.0, 14.0, 12.0, -17.0, 6.0, -10.0]

class LifeBar extends Control:
	const RAIL = preload("res://assets/hunt_runner/shared/ui/timer-empty.webp")
	const GOLD = preload("res://assets/hunt_runner/shared/ui/timer-full.webp")
	const PETAL = preload("res://assets/hunt_runner/shared/ui/petal.webp")

	var _remaining := 1.0
	var _urgent := false

	func set_time(remaining: float, urgent: bool) -> void:
		_remaining = remaining
		_urgent = urgent
		queue_redraw()

	func _draw() -> void:
		draw_texture_rect(RAIL, Rect2(Vector2.ZERO, size), false)
		if _remaining > 0.0:
			var tint := Color("f3a68b") if _urgent else Color.WHITE
			var source := Rect2(GOLD.get_size() * Vector2(0.039, 0.385), GOLD.get_size() * Vector2(0.922 * _remaining, 0.42))
			var fill := Rect2(size * Vector2(0.039, 0.34), size * Vector2(0.922 * _remaining, 0.42))
			draw_texture_rect_region(GOLD, fill, source, tint)
		var boundary := size * Vector2(0.039 + 0.922 * _remaining, 0.55)
		draw_texture_rect(PETAL, Rect2(boundary - Vector2(11.0, 21.0), Vector2(22.0, 23.0)), false)

class BagArt extends Control:
	var paper := Color.WHITE

	func paint(color: Color) -> void:
		paper = color
		queue_redraw()

	func _draw() -> void:
		var outline := paper.darkened(0.58)
		var handle := PackedVector2Array([
			Vector2(62, 31), Vector2(62, 19), Vector2(65, 12), Vector2(71, 8),
			Vector2(86, 8), Vector2(92, 12), Vector2(95, 19), Vector2(95, 31),
		])
		draw_polyline(handle, outline, 9.0, true)
		draw_polyline(handle, paper.lightened(0.17), 4.0, true)
		var silhouette := PackedVector2Array([
			Vector2(29, 29), Vector2(40, 23), Vector2(119, 23), Vector2(130, 29),
			Vector2(140, 82), Vector2(132, 94), Vector2(26, 94), Vector2(19, 83),
		])
		draw_colored_polygon(silhouette, paper)
		draw_colored_polygon(PackedVector2Array([
			Vector2(29, 29), Vector2(46, 32), Vector2(38, 92), Vector2(26, 94), Vector2(19, 83),
		]), paper.darkened(0.17))
		draw_colored_polygon(PackedVector2Array([
			Vector2(119, 24), Vector2(130, 29), Vector2(140, 82), Vector2(132, 94), Vector2(119, 92),
		]), paper.darkened(0.14))
		silhouette.append(silhouette[0])
		draw_polyline(silhouette, outline, 3.0, true)
		draw_line(Vector2(31, 35), Vector2(128, 35), paper.lightened(0.37), 2.5, true)
		draw_line(Vector2(35, 86), Vector2(123, 86), paper.darkened(0.21), 2.0, true)

var _entry: Dictionary
var _content: Dictionary
var _positions: Array[Vector2] = []
var _placements: Dictionary = {}
var _drag_items := false
var _run: Orders
var _background: TextureRect
var _design: Control
var _board: Control
var _notice: Label
var _notice_panel: Panel
var _wrong_badge: Panel
var _wrong_label: Label
var _finish_button: Button
var _pause: ColorRect
var _pause_button: Button
var _resume_button: Button
var _countdown_limit := 0.0
var _countdown_second := -1
var _countdown_clock: Label
var _countdown_bar: LifeBar
var _previous_focus: Control
var _pieces: Dictionary = {}
var _bags: Array[Dictionary] = []
var _slots: Array[Dictionary] = []
var _elapsed := 0.0
var _paused := false
var _terminal := false
var _focused := true
var _pointer := NO_POINTER
var _held: TextureButton
var _press := Vector2.ZERO
var _dragging := false
var _drag_origin := Vector2.ZERO
var _drag_index := 0
var _drag_footprint := Rect2()

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_content = Catalog.read_json(str(_entry.get("content_path", Orders.PATH)))
	_countdown_limit = float(_content.get("time_limit_seconds", 0))
	var skins: Dictionary = Catalog.read_json(str(_entry.get("skin_path", SKIN_PATH))).get("levels", {})
	var skin: Dictionary = skins.get(str(_entry.get("id", "home-food-storage-v1")), {})
	var art_path := str(skin.get("background_path", ART_PATH + str(skin.get("background", "")) + ".webp"))
	_placements = skin.get("placements", {})
	_drag_items = bool(skin.get("drag_items", false))
	set_process_input(_drag_items)
	_positions.assign(FOOD_POSITIONS)
	if skin.has("positions"):
		_positions.clear()
		for point: Array in skin.positions:
			_positions.append(Vector2(float(point[0]), float(point[1])))
	var art := load(art_path) as Texture2D if ResourceLoader.exists(art_path, "Texture2D") else null
	_background = Chrome.image(self, art, Rect2())
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var backdrop := ShaderMaterial.new()
	backdrop.shader = BACKDROP_SHADER
	backdrop.set_shader_parameter("reflect_edges", bool(skin.get("reflect_edges", false)))
	_background.material = backdrop
	_design = Control.new()
	_design.name = "Design"
	_design.mouse_filter = MOUSE_FILTER_IGNORE
	_place(self, _design, Rect2(Vector2.ZERO, DESIGN))
	_build_header()
	_build_pause()
	resized.connect(_layout)
	_layout()
	if not _valid_content():
		push_error("Order data or item art is missing")
		_label(_design, "LoadError", Rect2(30, 108, 516, 70), "物品未加载，请返回地图。", 26)
		_pause_button.hide()
		return
	_run = Orders.new(_content)
	_build_board()
	_build_orders()
	_restart()
	if skin.has("rain"):
		var rain := Rain.new()
		rain.name = "RainBackdrop"
		rain.configure(_background, skin.rain, _rain_active, bool(_entry.get("muted", false)), bool(_entry.get("reduced_motion", false)))
		add_child(rain)

func _rain_active() -> bool:
	return can_process() and not _paused and not _terminal and _focused

func _valid_content() -> bool:
	if _background.texture == null or not Orders.is_valid(_content):
		return false
	if _content.orders.size() != BAG_COLORS.size() or int(_content.slot_limit) > 4:
		return false
	if _content.get("show_order_items", false):
		for order: Dictionary in _content.orders:
			if order.get("required", []).size() != int(_content.slot_limit):
				return false
	var layout_size := _positions.size() if _placements.is_empty() else _placements.size()
	if _content.foods.size() != layout_size:
		return false
	if not _content.get("result") is String or not _content.get("summary") is String:
		return false
	for item: Dictionary in _content.foods:
		if not ResourceLoader.exists(_prop_texture_path(item), "Texture2D"):
			return false
		if not _placements.is_empty() and not _valid_placement(_placements.get(item.id)):
			return false
	return true

func _valid_placement(placement: Variant) -> bool:
	if not placement is Dictionary:
		return false
	var center: Variant = placement.get("center")
	var dimensions: Variant = placement.get("size")
	if not center is Array or center.size() != 2 or not dimensions is Array or dimensions.size() != 2:
		return false
	return float(dimensions[0]) > 0.0 and float(dimensions[1]) > 0.0

func _prop_texture_path(item: Dictionary) -> String:
	return str(item.get("asset", PROP_PATH % item.id))

func _build_header() -> void:
	var timed := _countdown_limit > 0.0
	var controls_height := 56.0 if timed else 63.0
	var header_height := 63.0 + (TIMED_HEADER_EXTRA if timed else 0.0)
	var header := _panel(_design, "Header", Rect2(17, 10, 542, header_height), PAPER, 25)
	var back := _button(header, "Back", Rect2(5, 0, 68, controls_height), "")
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.accessibility_name = back.tooltip_text
	back.pressed.connect(_leave)
	var title_box := Rect2(72, 0, 398, controls_height)
	_label(header, "Title", title_box, str(_entry.get("title", "食材装袋挑战")), 31)
	if timed:
		_build_countdown(header)
	_pause_button = _button(header, "Pause", Rect2(469, 0, 68, controls_height), "")
	Chrome.hud(_pause_button, Chrome.PAUSE, "暂停")
	_pause_button.accessibility_name = _pause_button.tooltip_text
	_pause_button.pressed.connect(_set_pause.bind(true))

func _build_countdown(header: Control) -> void:
	_countdown_bar = LifeBar.new()
	_countdown_bar.name = "LifeBar"
	_countdown_bar.mouse_filter = MOUSE_FILTER_IGNORE
	_place(header, _countdown_bar, Rect2(12, 58, 442, 24.6))
	_countdown_clock = _label(header, "Clock", Rect2(458, 53, 73, 33), "", 25, false)
	_countdown_clock.set_meta(&"page_layout_dynamic_text", true)

func _update_countdown() -> void:
	if _countdown_bar == null:
		return
	var remaining := maxf(0.0, _countdown_limit - _elapsed)
	var second := ceili(remaining)
	var urgent := second <= COUNTDOWN_WARNING
	_countdown_bar.set_time(remaining / _countdown_limit, urgent)
	if second == _countdown_second:
		return
	_countdown_second = second
	_countdown_clock.add_theme_color_override("font_color", Color("a4322e") if urgent else INK)
	_countdown_clock.text = "%02d:%02d" % [floori(second / 60.0), second % 60]

func _build_board() -> void:
	_board = Control.new()
	_board.name = "Tabletop"
	_board.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_design, _board, Rect2(Vector2.ZERO, DESIGN))
	for i in _run.objects.size():
		var item: Dictionary = _run.objects[i]
		var texture := load(_prop_texture_path(item)) as Texture2D
		var piece := TextureButton.new()
		piece.name = "Item_" + item.id
		piece.texture_normal = texture
		piece.ignore_texture_size = true
		piece.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		piece.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var alpha_mask := BitMap.new()
		alpha_mask.create_from_image_alpha(texture.get_image(), 0.27)
		piece.texture_click_mask = alpha_mask
		var placement: Dictionary = _placements.get(item.id, {})
		var piece_size := PIECE_SIZE
		var center: Vector2
		var tilt: float = TILTS[i % TILTS.size()]
		if placement.is_empty():
			center = _positions[i]
		else:
			center = Vector2(float(placement.center[0]), float(placement.center[1]))
			piece_size = Vector2(float(placement.size[0]), float(placement.size[1]))
			tilt = float(placement.get("rotation", tilt))
		var bounds := Rect2(center - piece_size / 2.0, piece_size)
		if _drag_items:
			_place_movable_piece(piece, bounds, tilt)
		else:
			_place(_board, piece, bounds)
			piece.pivot_offset = piece_size / 2.0
			piece.rotation_degrees = tilt
			piece.set_meta(&"page_layout_selectable", true)
		piece.focus_entered.connect(_set_piece_light.bind(piece, true))
		piece.focus_exited.connect(_set_piece_light.bind(piece, false))
		piece.pressed.connect(_pick.bind(item.id))
		_pieces[item.id] = piece
	_wrong_badge = _panel(_board, "StorageHint", Rect2(0, 0, 158, 34), Color("fff0d3"), 14, false)
	_wrong_label = _label(_wrong_badge, "Label", Rect2(4, 0, 150, 34), "", 18, false)

func _place_movable_piece(piece: TextureButton, bounds: Rect2, tilt: float) -> void:
	# Keep the editor's item path and authored placement fixed. Only the
	# sprite inside it moves during a run, so draft offsets never drift.
	var layer := Control.new()
	layer.name = piece.name
	layer.mouse_filter = MOUSE_FILTER_IGNORE
	layer.set_meta(&"page_layout_selectable", true)
	layer.set_meta(&"page_layout_tint_children", true)
	_place(_board, layer, bounds)
	layer.pivot_offset = bounds.size / 2.0
	layer.rotation_degrees = tilt
	piece.name = "Sprite"
	layer.add_child(piece)
	piece.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _set_piece_light(piece: TextureButton, focused: bool) -> void:
	piece.modulate = Color(1.16, 1.10, 0.86) if focused else Color.WHITE

func _build_orders() -> void:
	var offset := TIMED_HEADER_EXTRA if _countdown_limit > 0.0 else 0.0
	var card := _panel(_design, "OrderCard", Rect2(17, 83 + offset, 542, 203), PAPER, 29)
	for i in _run.orders.size():
		var bag := BagArt.new()
		bag.name = "Bag%d" % (i + 1)
		bag.mouse_filter = MOUSE_FILTER_IGNORE
		_place(card, bag, Rect2(20 + 172 * i, 5, 158, 100))
		bag.set_meta(&"page_layout_selectable", true)
		var name_label := _label(bag, "Name", Rect2(20, 37, 118, 31), "", 24, false)
		var count_card := _panel(bag, "Weight", Rect2(12, 74, 134, 34), GOLD, 14, false)
		var count_label := _label(count_card, "Value", Rect2(1, 0, 132, 34), "", 20, false)
		_bags.append({"art": bag, "name": name_label, "pill": count_card, "count": count_label})
	var slot_start := 24.0 + (4 - _run.slot_limit) * 63.5
	for i in _run.slot_limit:
		var slot := _button(card, "Slot%d" % (i + 1), Rect2(slot_start + 127 * i, 121, 112, 73), "")
		var icon_x := 11 if _run.unit == "克" else 32
		var icon := Chrome.image(slot, null, Rect2(icon_x, 2, 49, 57), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		var weight := _label(slot, "Weight", Rect2(52, 7, 58, 35), "", 18, false)
		var item_name := _label(slot, "FoodName", Rect2(3, 49, 106, 22), "", 17, false)
		slot.pressed.connect(_put_back.bind(i))
		_slots.append({"button": slot, "icon": icon, "weight": weight, "name": item_name})
	_notice_panel = _panel(_design, "Feedback", Rect2(20, 298 + offset, 374, 65), Color("f3e5cf"), 15, false)
	_notice = _label(_notice_panel, "Notice", Rect2(9, 0, 356, 65), "", 19)
	_notice.set_meta(&"page_layout_dynamic_text", true)
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_finish_button = _button(card, "FinishPractice", Rect2(44, 126, 454, 57), str(_content.get("finish_button", "完成巡查")))
	_finish_button.pressed.connect(_finish)

func _build_pause() -> void:
	_pause = ColorRect.new()
	_pause.name = "PauseOverlay"
	_pause.color = Color("32231e85")
	_pause.mouse_filter = MOUSE_FILTER_STOP
	add_child(_pause)
	_pause.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dialog := _panel(_pause, "Card", Rect2(-190, -147, 380, 294), PAPER, 27)
	dialog.set_anchors_preset(Control.PRESET_CENTER, true)
	_label(dialog, "Title", Rect2(15, 14, 350, 53), "暂停", 31)
	_resume_button = _button(dialog, "Resume", Rect2(25, 77, 330, 56), "继续")
	_resume_button.pressed.connect(_set_pause.bind(false))
	var restart := _button(dialog, "Restart", Rect2(25, 144, 330, 56), "重来")
	restart.pressed.connect(_restart)
	var back := _button(dialog, "ExitMap", Rect2(25, 211, 330, 56), "返回地图")
	back.pressed.connect(_leave)
	_pause.hide()

func _layout() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var zoom := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_design.position = (size - DESIGN * zoom) / 2.0
	_design.scale = Vector2(zoom, zoom)
	# Match the background to the design coordinates so piles stay on the
	# worktop even when the platform supplies a non-portrait window.
	var backdrop := _background.material as ShaderMaterial
	backdrop.set_shader_parameter("scene_fraction", DESIGN * zoom / size)

func _restart() -> void:
	_reset_moved_items()
	_elapsed = 0.0
	_run = Orders.new(_content)
	_set_pause(false)
	_update_countdown()
	_wrong_badge.hide()
	_refresh()
	_feedback(str(_run.current_order().clue))

func _process(delta: float) -> void:
	if _run != null and not _paused and not _terminal and _focused and (_countdown_limit > 0.0 or not _run.is_done()):
		_elapsed += delta
		_check_timeout()

func _check_timeout() -> void:
	if _countdown_limit <= 0.0:
		return
	_update_countdown()
	if _elapsed >= _countdown_limit:
		_cancel_pointer()
		_terminal = true
		finished.emit(false, _countdown_limit)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_focused = false
		_cancel_pointer()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_focused = true

func prepare_layout_editing() -> void:
	_reset_moved_items()

func _input(event: InputEvent) -> void:
	if not _drag_items or _run == null or _run.is_done() or _paused or _terminal or not _focused:
		return
	var handled := false
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		# Engine-generated mouse events should still reach ordinary HUD
		# buttons. Items are already handled by their real pointer events.
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			handled = _pointer != NO_POINTER or _piece_at(event.position) != null
	elif event is InputEventScreenTouch:
		handled = _point_event(event.index, event.position, event.pressed, event.canceled)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		handled = _point_event(MOUSE_POINTER, event.position, event.pressed)
	elif event is InputEventScreenDrag and event.index == _pointer:
		handled = _move_pointer(event.position)
	elif event is InputEventMouseMotion and _pointer == MOUSE_POINTER:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			handled = _move_pointer(event.position)
		else:
			_cancel_pointer()
			handled = true
	if handled:
		get_viewport().set_input_as_handled()

func _point_event(pointer: int, point: Vector2, down: bool, canceled := false) -> bool:
	if down:
		if _pointer != NO_POINTER:
			return true
		var piece := _piece_at(point)
		if piece == null:
			return false
		_pointer = pointer
		_held = piece
		_press = _board.get_global_transform_with_canvas().affine_inverse() * point
		_drag_origin = piece.position
		_drag_index = piece.get_parent().get_index()
		_drag_footprint = _piece_bounds(piece)
		piece.grab_focus()
		return true
	if _pointer != pointer:
		return false
	if canceled:
		_cancel_pointer()
		return true
	_move_pointer(point)
	var tapped := not _dragging and _piece_at(point) == _held
	var id := String(_held.get_parent().name).trim_prefix("Item_")
	_clear_pointer()
	if tapped:
		_pick(id)
	return true

func _move_pointer(point: Vector2) -> bool:
	var board_from_canvas := _board.get_global_transform_with_canvas().affine_inverse()
	var travel := board_from_canvas * point - _press
	var layer := _held.get_parent() as Control
	if not _dragging and travel.length() >= DRAG_THRESHOLD:
		_dragging = true
		_board.move_child(layer, _board.get_child_count() - 2)
		_wrong_badge.hide()
	if _dragging:
		var motion := travel.clamp(DRAG_AREA.position - _drag_footprint.position, DRAG_AREA.end - _drag_footprint.end)
		var board_from_layer := board_from_canvas * layer.get_global_transform_with_canvas()
		_held.position = _drag_origin + board_from_layer.affine_inverse().basis_xform(motion)
	return true

func _piece_at(point: Vector2) -> TextureButton:
	if not DRAG_AREA.has_point(_board.get_global_transform_with_canvas().affine_inverse() * point):
		return null
	for index in range(_board.get_child_count() - 1, -1, -1):
		var layer := _board.get_child(index)
		if not String(layer.name).begins_with("Item_"):
			continue
		var piece := layer.get_child(0) as TextureButton
		if not piece.is_visible_in_tree() or piece.disabled:
			continue
		var local := piece.get_global_transform_with_canvas().affine_inverse() * point
		var texture_size := piece.texture_normal.get_size()
		var fit := minf(piece.size.x / texture_size.x, piece.size.y / texture_size.y)
		var image_size := texture_size * fit
		var image := Rect2((piece.size - image_size) * 0.5, image_size)
		if image.has_point(local) and piece.texture_click_mask.get_bitv(Vector2i((local - image.position) / fit)):
			return piece
	return null

func _piece_bounds(piece: TextureButton) -> Rect2:
	var transform := _board.get_global_transform_with_canvas().affine_inverse() * piece.get_global_transform_with_canvas()
	var bounds := Rect2(transform.origin, Vector2.ZERO)
	for corner: Vector2 in [Vector2(piece.size.x, 0), piece.size, Vector2(0, piece.size.y)]:
		bounds = bounds.expand(transform * corner)
	return bounds

func _clear_pointer() -> void:
	_pointer = NO_POINTER
	_held = null
	_dragging = false

func _cancel_pointer() -> void:
	if _dragging and is_instance_valid(_held):
		_held.position = _drag_origin
		_board.move_child(_held.get_parent(), _drag_index)
	_clear_pointer()

func _reset_moved_items() -> void:
	_cancel_pointer()
	if not _drag_items:
		return
	for id: String in _pieces:
		var piece: TextureButton = _pieces[id]
		piece.position = Vector2.ZERO
		_board.move_child(piece.get_parent(), _board.get_child_count() - 2)

func _unhandled_input(event: InputEvent) -> void:
	if _run != null and not _terminal and event.is_action_pressed(&"ui_cancel"):
		_set_pause(not _paused)
		get_viewport().set_input_as_handled()

func _set_pause(value: bool) -> void:
	if _run == null or _terminal or _paused == value:
		return
	_paused = value
	if value:
		_cancel_pointer()
		_previous_focus = get_viewport().gui_get_focus_owner()
		_design.process_mode = Node.PROCESS_MODE_DISABLED
		_pause.show()
		_resume_button.grab_focus()
	else:
		_pause.hide()
		_design.process_mode = Node.PROCESS_MODE_INHERIT
		if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
			_previous_focus.grab_focus()
		else:
			_pause_button.grab_focus()

func _pick(id: String) -> void:
	if _paused or _terminal or not _focused:
		return
	var item: Dictionary = _run.items[id]
	var result := _run.pick(id)
	match result.status:
		"wrong":
			cue_requested.emit("wrong")
			_refresh()
			var penalty := int(_content.get("wrong_pick_penalty_seconds", 0))
			_show_wrong(item, penalty)
			if penalty > 0:
				_elapsed += penalty
				_check_timeout()
		"picked":
			cue_requested.emit("pickup")
			_wrong_badge.hide()
			_refresh()
			_pick_feedback(item)
		"reserved":
			_wrong_badge.hide()
			_feedback("剩余空位留给%s。" % "、".join(_run.missing_items()), true)
		"full":
			_pick_feedback(item)
		"ordered", "finished":
			cue_requested.emit(str(_content.get("completion_cue", "confirm")))
			_wrong_badge.hide()
			_refresh()
			if _run.is_done():
				_feedback(str(_content.get("complete_notice", "三袋已装好，请按包装说明保存。")))
				_finish_button.grab_focus()
			else:
				_feedback("%s装好了。%s" % [result.order.name, _run.current_order().clue])
			_bounce_bag(_run.order_index - 1)

func _pick_feedback(item: Dictionary) -> void:
	var full: bool = _run.selected.size() == _run.slot_limit
	var missing := _run.missing_items()
	if _run.total_amount >= Orders.target(_run.current_order()) and not missing.is_empty():
		var correction := "还缺%s。" % "、".join(missing)
		_feedback(correction + ("点卡位换一件。" if full else ""), true)
	elif full:
		_feedback("暂存格满了，重量还不够。点卡位放回一件。", true)
	else:
		_feedback("已选%s。点卡位可放回。" % item.name)

func _put_back(index: int) -> void:
	if _paused or _terminal:
		return
	var id: String = _slots[index].selected_id
	if not id.is_empty() and _run.unpick(id):
		cue_requested.emit("putback")
		_wrong_badge.hide()
		_refresh()
		_feedback("已把%s放回原处。" % _run.items[id].name)
		_pieces[id].grab_focus()

func _show_wrong(item: Dictionary, penalty: int) -> void:
	var piece: TextureButton = _pieces[item.id]
	var center := _piece_bounds(piece).get_center() if _drag_items else piece.position + piece.size / 2.0
	_wrong_label.text = item.storage_label
	var top := center.y + 22.0
	if top + _wrong_badge.size.y > DESIGN.y - 10.0:
		top = center.y - 22.0 - _wrong_badge.size.y
	_wrong_badge.position = Vector2(clampf(center.x - 79.0, 10.0, 408.0), top)
	_wrong_badge.show()
	var notice := str(item.hint)
	if penalty > 0:
		notice = "扣%d秒　%s　%s" % [penalty, item.name, item.storage_label]
	_feedback(notice, true)

func _refresh() -> void:
	for item: Dictionary in _run.objects:
		var piece: TextureButton = _pieces[item.id]
		piece.visible = not _run.selected.has(item.id) and not _run.consumed.has(item.id)
		piece.disabled = _run.is_done()
		piece.tooltip_text = item.name
		if _run.unit == "克":
			piece.tooltip_text += " · %d 克" % Orders.amount(item)
		if _run.revealed.has(item.id):
			piece.tooltip_text += " · " + str(item.storage_label)
		piece.accessibility_name = piece.tooltip_text
	for i in _bags.size():
		_refresh_bag(i)
	var order_items: Array = _run.current_order().get("required", []) if _content.get("show_order_items", false) else []
	for i in _slots.size():
		var slot: Dictionary = _slots[i]
		var requested: String = order_items[i] if i < order_items.size() else ""
		var selected := requested if _run.selected.has(requested) else ""
		if order_items.is_empty() and i < _run.selected.size():
			selected = _run.selected[i]
		var filled := not selected.is_empty()
		var id := selected if filled else requested
		slot.selected_id = selected
		slot.button.visible = not _run.is_done()
		slot.button.disabled = not filled
		slot.button.focus_mode = FOCUS_ALL if filled else FOCUS_NONE
		slot.icon.visible = not id.is_empty()
		slot.icon.modulate.a = 1.0 if filled else 0.45
		slot.weight.text = ""
		slot.name.text = ""
		slot.button.tooltip_text = ""
		slot.button.accessibility_name = "空卡位"
		if not id.is_empty():
			var item: Dictionary = _run.items[id]
			slot.icon.texture = _pieces[id].texture_normal
			if _run.unit == "克":
				slot.weight.text = "%d 克" % Orders.amount(item)
			slot.name.text = item.name
			slot.button.tooltip_text = ("放回%s" if filled else "需要%s一件") % item.name
			slot.button.accessibility_name = slot.button.tooltip_text
	_finish_button.visible = _run.is_done()

func _refresh_bag(index: int) -> void:
	var bag: Dictionary = _bags[index]
	var order: Dictionary = _run.orders[index]
	var tint := Color("dfd9ce")
	var pill := Color("eee8db")
	var name_text := "待开启"
	var count_text := ""
	if index <= _run.order_index:
		tint = BAG_COLORS[index]
		name_text = order.name
		if index == _run.order_index:
			pill = Color("ffdf92")
			count_text = "%d / %d %s" % [_run.total_amount, Orders.target(order), _run.unit]
		else:
			pill = Color("d9e9b4")
			count_text = "已装好"
	bag.art.paint(tint)
	bag.name.text = name_text
	bag.name.add_theme_font_size_override("font_size", 21 if name_text.length() > 4 else 24)
	bag.pill.visible = not count_text.is_empty()
	bag.pill.add_theme_stylebox_override("panel", _style(pill, 14, 0))
	bag.count.text = count_text

func _bounce_bag(index: int) -> void:
	var art: Control = _bags[index].art
	art.pivot_offset = Vector2(79, 62)
	var motion := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	motion.tween_property(art, "scale", Vector2(1.09, 1.08), 0.14)
	motion.tween_property(art, "scale", Vector2.ONE, 0.23)

func _feedback(value: String, needs_attention := false) -> void:
	var tint := Color("f8e0ce") if needs_attention else Color("f3e5cf")
	_notice_panel.add_theme_stylebox_override("panel", _style(tint, 15, 0))
	_notice.text = value

func _finish() -> void:
	if _paused or _terminal or not _run.is_done():
		return
	_cancel_pointer()
	_terminal = true
	finished.emit(true, _elapsed)

func _leave() -> void:
	if _terminal:
		return
	_cancel_pointer()
	_terminal = true
	exited.emit()

func result_detail() -> Dictionary:
	if _countdown_limit > 0.0 and _elapsed >= _countdown_limit:
		return {
			"kind": "timeout",
			"title": _content.get("timeout_title", "应急包演练超时"),
			"progress": "已装好 %d / %d 袋" % [_run.order_index, _run.orders.size()],
			"reason": _content.get("timeout_reason", "未在限时内装齐三个应急袋并确认。"),
			"hint": _content.summary,
		}
	return {"title": _content.result, "summary": _content.summary, "safe_art": _background.texture}

func _label(parent: Control, id: String, box: Rect2, value: String, px: int, selectable := true) -> Label:
	var label := Label.new()
	label.name = id
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", px)
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_IGNORE
	_place(parent, label, box)
	label.set_meta(&"page_layout_selectable", selectable)
	return label

func _panel(parent: Control, id: String, box: Rect2, tint: Color, radius: int, shadow := true) -> Panel:
	var panel := Panel.new()
	panel.name = id
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(tint, radius, 4 if shadow else 0))
	_place(parent, panel, box)
	panel.set_meta(&"page_layout_selectable", true)
	return panel

func _button(parent: Control, id: String, box: Rect2, value: String) -> Button:
	var button := Button.new()
	button.name = id
	button.text = value
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 25)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_stylebox_override("normal", _style(GOLD, 17, 1))
	button.add_theme_stylebox_override("hover", _style(Color("ffe3ac"), 17, 1))
	button.add_theme_stylebox_override("pressed", _style(Color("edb47a"), 17, 0))
	button.add_theme_stylebox_override("disabled", _style(Color("f6e6cd"), 17, 0))
	_place(parent, button, box)
	button.set_meta(&"page_layout_selectable", true)
	return button

func _style(tint: Color, radius: int, shadow: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.border_color = EDGE
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	style.shadow_color = Color("72422a64")
	style.shadow_size = shadow
	style.shadow_offset = Vector2(0, 3)
	return style

func _place(parent: Control, child: Control, box: Rect2) -> void:
	parent.add_child(child)
	child.position = box.position
	child.size = box.size
