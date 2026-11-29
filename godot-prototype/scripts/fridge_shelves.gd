extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const FoodStorage = preload("res://scripts/food_storage.gd")
const HEADER = preload("res://assets/find_three/ui/header.webp")
const PAPER = preload("res://assets/find_three/ui/recipe.webp")
const DESIGN := Vector2(576, 1024)
const INK := Color("263f33")
const CREAM := Color("fff8e9")
const CABINET_INK := Color("513627")
const CONTENT := "res://data/fridge_shelves.json"
const SPOILED := "spoiled"
const NONE := -1
const NO_POINTER := -2
const PACK_SOURCE := -3
const SHELF_COUNT := 6
const PACK_BOXES := [Rect2(40, 617, 112, 100), Rect2(180, 617, 112, 100), Rect2(320, 617, 112, 100)]
const BIN_BOX := Rect2(450, 574, 116, 157)
const BIN_LID_BOX := Rect2(466, 624, 84, 29)
const STORAGE_BOXES := {
	"fresh": Rect2(12, 746, 104, 227),
	"chill": Rect2(124, 746, 104, 227),
	"produce": Rect2(236, 746, 104, 227),
	"pantry": Rect2(348, 746, 104, 227),
	"freeze": Rect2(460, 746, 104, 227),
}
const STORAGE_NAMES := {"fresh": "保鲜柜", "chill": "冷藏柜", "produce": "果蔬柜", "pantry": "干货柜", "freeze": "冷冻柜"}
const STORAGE_ART_KEYS := {"fresh": "fresh_art", "chill": "cold_art", "produce": "produce_art", "pantry": "pantry_art", "freeze": "freeze_art"}
const CLOSED_ART_KEYS := {"fresh": "fresh_closed_art", "chill": "cold_closed_art", "produce": "produce_closed_art", "pantry": "pantry_closed_art", "freeze": "freeze_closed_art"}
const STORAGE_NODES := {"fresh": "FreshStorage", "chill": "ColdStorage", "produce": "ProduceStorage", "pantry": "Pantry", "freeze": "Freezer"}
const DEFAULT_HINT := "三件同类合成到盘里，污染食材丢到垃圾桶。"
const PACK_FIRST := "先在同一格凑齐三个同类食材，再整组存放。"
const PACK_GUIDE := "拖动盘里的食材，或先点食材再点储存柜。"
const PACK_FULL := "合成盘满了，先放好盘里的一组。"
const DISCARD_HINT := "沾了生肉汁的食材请丢进垃圾桶。"
const FULL_CABINET := "这柜已装满并上锁。"

var _entry: Dictionary
var _config: Dictionary
var _textures: Dictionary
var _board: Array
var _front: Array[int]
var _slots: Array[Button]
var _slot_focus: Array[TextureRect]
var _food: Array[TextureRect]
var _back_food: Array[TextureRect]
var _warning: Array[Label]
var _packs: Array[String] = ["", "", ""]
var _stored: Dictionary
var _goals: Dictionary
var _storage_buttons: Dictionary
var _storage_counts: Dictionary
var _storage_badges: Dictionary
var _storage_open: Dictionary
var _storage_closed: Dictionary
var _storage_locks: Dictionary
var _limit := 0.0
var _remaining := 0.0
var _elapsed := 0.0
var _chill_bonus := 0.0
var _bonus_notice := 0.0
var _terminal := false
var _failure := ""
var _paused := false
var _hidden := false
var _busy := false
var _reduced_motion := false
var _selected := NONE
var _selected_pack := NONE
var _held := NONE
var _held_pack := NONE
var _pointer := NO_POINTER
var _press := Vector2.ZERO
var _dragging := false
var _animation: Tween

var _design: Control
var _header: Panel
var _clock: Control
var _clock_label: Label
var _bonus_label: Label
var _bar: FoodStorage.LifeBar
var _hint: Label
var _packing: TextureRect
var _pack_buttons: Array[Button]
var _pack_focus: Array[TextureRect]
var _pack_food: Array[TextureRect]
var _pack_ghost: TextureRect
var _merge_food: Array[TextureRect]
var _delivery_box: TextureRect
var _bin: Button
var _bin_lid: TextureRect
var _ghost: TextureRect
var _pause_button: Button
var _pause: Control
var _resume: Button

func configure(entry: Dictionary) -> void:
	_entry = entry.duplicate(true)

func _ready() -> void:
	_config = Catalog.read_json(str(_entry.get("content_path", CONTENT)))
	_design = Control.new()
	_design.name = "Design"
	_design.mouse_filter = MOUSE_FILTER_IGNORE
	_place(self, _design, Rect2(Vector2.ZERO, DESIGN))
	resized.connect(_layout)
	_layout()
	if not _valid_config():
		push_error("Invalid fridge shelf configuration")
		var fallback := _button(_design, Rect2(100, 460, 376, 70), "返回地图")
		fallback.pressed.connect(_leave)
		set_process(false)
		set_process_input(false)
		return
	_reduced_motion = bool(_entry.get("reduced_motion", false))
	_make_scene()
	_reset()

func _valid_config() -> bool:
	if not _config.get("shelves") is Array or _config.shelves.size() != SHELF_COUNT or not _config.get("foods") is Dictionary:
		return false
	if float(_config.get("time_limit_seconds", 100)) <= 0.0 or float(_config.get("chill_bonus_seconds", 0)) < 0.0:
		return false
	var art_keys := ["background", "shelf_art", "slot_focus_art", "storage_plate_art", "dialog_art",
		"delivery_box_art", "pollution_badge_art", "bin_art", "bin_lid", "storage_count_art", "storage_complete_art", "storage_lock_art"]
	art_keys.append_array(STORAGE_ART_KEYS.values())
	art_keys.append_array(CLOSED_ART_KEYS.values())
	for key: String in art_keys:
		if not _cache_texture(_config.get(key, "")):
			return false
	var totals := {}
	for layers in _config.shelves:
		if not layers is Array or layers.is_empty():
			return false
		for layer in layers:
			if not layer is Array or layer.size() != 3:
				return false
			for id in layer:
				if not id is String or (not id.is_empty() and not _config.foods.has(id)):
					return false
				if not id.is_empty():
					totals[id] = int(totals.get(id, 0)) + 1
	if totals.is_empty():
		return false
	var group_counts := {}
	for storage: String in STORAGE_BOXES:
		group_counts[storage] = 0
	for id: String in totals:
		var food: Variant = _config.foods[id]
		if not food is Dictionary or not _cache_texture(food.get("art", "")):
			return false
		if id != SPOILED:
			var storage: Variant = food.get("storage", "")
			if int(totals[id]) % 3 != 0 or not group_counts.has(storage):
				return false
			group_counts[storage] += floori(float(totals[id]) / 3.0)
	_goals = group_counts
	return true

func _cache_texture(path: Variant) -> bool:
	if not path is String or not ResourceLoader.exists(path, "Texture2D"):
		return false
	_textures[path] = load(path) as Texture2D
	return _textures[path] != null

func _make_scene() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color("234443")
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	move_child(backdrop, 0)
	Chrome.image(_design, _textures[_config.background], Rect2(Vector2.ZERO, DESIGN))
	_make_hud()
	for shelf in range(SHELF_COUNT):
		_make_shelf(shelf)
	_make_packing()
	_make_bin()
	for storage: String in STORAGE_BOXES:
		_make_storage(storage)
	_ghost = Chrome.image(_design, null, Rect2(0, 0, 67, 67), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	_ghost.name = "MovingFood"
	_ghost.z_index = 5
	_ghost.hide()
	_pack_ghost = Chrome.image(_design, null, Rect2(0, 0, 76, 66), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	_pack_ghost.name = "MovingBundle"
	_pack_ghost.z_index = 5
	_pack_ghost.hide()
	for slot in range(3):
		var piece := Chrome.image(_design, null, Rect2(0, 0, 64, 56), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		piece.z_index = 5
		piece.hide()
		_merge_food.append(piece)
	_delivery_box = Chrome.image(_design, _textures[_config.delivery_box_art], Rect2(0, 0, 68, 53), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	_delivery_box.name = "DeliveryBox"
	_delivery_box.z_index = 5
	_delivery_box.hide()
	_make_pause()

func _make_hud() -> void:
	_header = _paper(_design, Rect2(16, 14, 544, 72), HEADER)
	_header.name = "Header"
	_header.set_meta(&"page_layout_selectable", true)
	var back := _button(_header, Rect2(5, 0, 75, 72), "")
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.accessibility_name = "返回地图"
	back.pressed.connect(_leave)
	var title := _label(_header, Rect2(78, 0, 388, 72), str(_config.get("title", _entry.get("title", "冰箱收纳挑战"))), 28, CREAM)
	title.name = "Title"
	title.set_meta(&"page_layout_selectable", true)
	_pause_button = _button(_header, Rect2(465, 0, 74, 72), "")
	_pause_button.name = "Pause"
	Chrome.hud(_pause_button, Chrome.PAUSE, "暂停")
	_pause_button.accessibility_name = "暂停"
	_pause_button.pressed.connect(_set_paused.bind(true))

	_clock = _paper(_design, Rect2(25, 89, 526, 42), PAPER)
	_clock.name = "Countdown"
	_clock.set_meta(&"page_layout_selectable", true)
	_clock_label = _label(_clock, Rect2(458, 4, 64, 33), "", 24, INK)
	_clock_label.name = "Seconds"
	_clock_label.set_meta(&"page_layout_dynamic_text", true)
	_bar = FoodStorage.LifeBar.new()
	_bar.name = "LifeBar"
	_bar.accessibility_name = "剩余时间"
	_bar.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_clock, _bar, Rect2(12, 11, 442, 24.6))
	_bonus_label = _label(_clock, Rect2(349, 4, 100, 32), "", 20, Color("286343"))
	_bonus_label.name = "TimeBonus"
	_outline_text(_bonus_label)

func _make_shelf(shelf: int) -> void:
	var box := Rect2(30 + (shelf % 2) * 270, 136 + floori(shelf / 2.0) * 135, 246, 125)
	var cabinet := Chrome.image(_design, _textures[_config.shelf_art], box)
	cabinet.name = "Shelf%d" % (shelf + 1)
	for slot in range(3):
		var cell := shelf * 3 + slot
		var left := 8 + slot * 78
		var shadow_food := Chrome.image(cabinet, null, Rect2(left + 15, 7, 44, 41), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		shadow_food.modulate = Color("90b3b17a")
		_back_food.append(shadow_food)
		var button := Button.new()
		button.name = "Slot%d" % (slot + 1)
		button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
		_clear_button_art(button)
		_place(cabinet, button, Rect2(left, 49, 74, 68))
		button.pressed.connect(_tap_cell.bind(cell))
		_slots.append(button)
		var focus := Chrome.image(button, _textures[_config.slot_focus_art], Rect2(1, 8, 72, 59))
		focus.hide()
		_slot_focus.append(focus)
		button.focus_entered.connect(_sync_slot_focus.bind(cell))
		button.focus_exited.connect(_sync_slot_focus.bind(cell))
		var picture := Chrome.image(button, null, Rect2(5, 9, 64, 56), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		_food.append(picture)
		var marker := _label(button, Rect2(32, 9, 40, 22), "污染", 13, Color("fff1d8"))
		marker.add_theme_stylebox_override("normal", _raster_style(_textures[_config.pollution_badge_art]))
		_warning.append(marker)

func _make_packing() -> void:
	_packing = Chrome.image(_design, _textures[_config.storage_plate_art], Rect2(26, 585, 420, 142))
	_packing.name = "PackingTray"
	_hint = _label(_design, Rect2(25, 548, 526, 32), "", 16, CABINET_INK)
	_hint.name = "Feedback"
	_outline_text(_hint)
	for slot in PACK_BOXES.size():
		var button := _button(_design, PACK_BOXES[slot], "")
		button.name = "PackedFood%d" % (slot + 1)
		_clear_button_art(button)
		button.pressed.connect(_tap_pack.bind(slot))
		_pack_buttons.append(button)
		var focus := Chrome.image(button, _textures[_config.slot_focus_art], Rect2(7, 3, 98, 91))
		focus.hide()
		_pack_focus.append(focus)
		button.focus_entered.connect(_sync_pack_focus.bind(slot))
		button.focus_exited.connect(_sync_pack_focus.bind(slot))
		_pack_food.append(Chrome.image(button, null, Rect2(18, 15, 76, 66), TextureRect.STRETCH_KEEP_ASPECT_CENTERED))

func _make_storage(storage: String) -> void:
	var box: Rect2 = STORAGE_BOXES[storage]
	var name_text: String = STORAGE_NAMES[storage]
	var button := _button(_design, box, "")
	button.name = STORAGE_NODES[storage]
	button.accessibility_name = name_text
	_storage_buttons[storage] = button
	_clear_button_art(button)
	button.pressed.connect(_tap_storage.bind(storage))
	var focus := Chrome.image(button, _textures[_config.slot_focus_art], Rect2(1, 28, box.size.x - 2, 148))
	focus.hide()
	button.focus_entered.connect(focus.show)
	button.focus_exited.connect(focus.hide)
	var art_box := Rect2(0, 31, box.size.x, 141)
	_storage_open[storage] = Chrome.image(button, _textures[_config[STORAGE_ART_KEYS[storage]]], art_box, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	var shut := Chrome.image(button, _textures[_config[CLOSED_ART_KEYS[storage]]], art_box, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	shut.name = "ClosedDoor"
	shut.pivot_offset = art_box.size * (Vector2(0.5, 0.86) if storage == "freeze" else Vector2(0.61, 0.5))
	_storage_closed[storage] = shut
	var lock := Chrome.image(button, _textures[_config.storage_lock_art], Rect2((box.size.x - 44) * 0.5, 91, 44, 44), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	lock.name = "StorageLock"
	lock.pivot_offset = lock.size * 0.5
	lock.hide()
	_storage_locks[storage] = lock
	var name_label := _label(button, Rect2(0, 0, box.size.x, 29), name_text, 22, CABINET_INK)
	name_label.name = "CabinetName"
	_outline_text(name_label)
	var badge_box := Rect2(5, 184, box.size.x - 10, 33)
	var progress := Chrome.image(button, _textures[_config.storage_count_art], badge_box)
	progress.name = "ProgressBadge"
	_storage_badges[storage] = progress
	var count := _label(progress, Rect2(Vector2.ZERO, badge_box.size), "", 20, CABINET_INK)
	count.name = STORAGE_NODES[storage] + "Count"
	_storage_counts[storage] = count

func _make_bin() -> void:
	_bin = _button(_design, BIN_BOX, "")
	_bin.name = "Trash"
	_bin.accessibility_name = "垃圾桶"
	_bin.tooltip_text = "丢弃沾污的食材"
	_clear_button_art(_bin)
	_bin.add_theme_stylebox_override("focus", _raster_style(_textures[_config.slot_focus_art]))
	_bin.pressed.connect(_tap_bin)
	Chrome.image(_bin, _textures[_config.bin_art], Rect2(16, 52, 84, 85), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	_bin_lid = Chrome.image(_design, _textures[_config.bin_lid], BIN_LID_BOX)
	_bin_lid.name = "TrashLid"
	_outline_text(_label(_bin, Rect2(8, 4, 100, 26), "垃圾桶", 18, CABINET_INK))

func _make_pause() -> void:
	_pause = Control.new()
	_pause.name = "PauseOverlay"
	_pause.z_index = 6
	_pause.mouse_filter = MOUSE_FILTER_STOP
	_place(_design, _pause, Rect2(Vector2.ZERO, DESIGN))
	var shade := ColorRect.new()
	shade.color = Color("132424ab")
	shade.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_pause, shade, Rect2(Vector2.ZERO, DESIGN))
	var card := _paper(_pause, Rect2(82, 355, 412, 319), _textures[_config.dialog_art])
	_label(card, Rect2(20, 13, 372, 62), "暂停", 32, INK)
	_resume = _button(card, Rect2(40, 85, 332, 62), "继续")
	_resume.name = "Resume"
	_resume.pressed.connect(_set_paused.bind(false))
	var restart := _button(card, Rect2(40, 157, 332, 62), "重来")
	restart.name = "Restart"
	restart.pressed.connect(_reset)
	var back := _button(card, Rect2(40, 229, 332, 62), "返回地图")
	back.pressed.connect(_leave)

func _reset() -> void:
	if _animation != null and _animation.is_valid():
		_animation.kill()
	_animation = null
	_board = _config.shelves.duplicate(true)
	_front.clear()
	_front.resize(_board.size())
	_front.fill(0)
	_packs.fill("")
	for storage: String in STORAGE_BOXES:
		_stored[storage] = 0
		_storage_buttons[storage].disabled = false
		_storage_locks[storage].hide()
		_storage_open[storage].hide()
		var door: TextureRect = _storage_closed[storage]
		door.show()
		door.scale = Vector2.ONE
		door.modulate.a = 1.0
		_storage_badges[storage].texture = _textures[_config.storage_count_art]
		_update_storage_count(storage)
	_limit = float(_config.get("time_limit_seconds", 100))
	_remaining = _limit
	_elapsed = 0.0
	_chill_bonus = float(_config.get("chill_bonus_seconds", 0))
	_bonus_notice = 0.0
	_bonus_label.hide()
	_terminal = false
	_failure = ""
	_busy = false
	_paused = false
	_selected = NONE
	_selected_pack = NONE
	_bin_lid.position = BIN_LID_BOX.position
	_bin_lid.scale = Vector2.ONE
	_cancel_pointer()
	_ghost.hide()
	_pack_ghost.hide()
	_delivery_box.hide()
	for piece: TextureRect in _merge_food:
		piece.hide()
	_pause.hide()
	for shelf in range(_board.size()):
		_reveal(shelf)
	_hint.text = DEFAULT_HINT
	_sync_board()
	_sync_packing()
	_update_time()

func _reveal(shelf: int) -> bool:
	var previous := _front[shelf]
	while _front[shelf] + 1 < _board[shelf].size() and _layer(shelf).count("") == 3:
		_front[shelf] += 1
	return _front[shelf] != previous

func _layer(shelf: int) -> Array:
	return _board[shelf][_front[shelf]]

func _item(cell: int) -> String:
	return _layer(_shelf(cell))[cell % 3]

func _set_item(cell: int, id: String) -> void:
	_layer(_shelf(cell))[cell % 3] = id

func _shelf(cell: int) -> int:
	return floori(cell / 3.0)

func _sync_board() -> void:
	for cell in range(_slots.size()):
		var shelf := _shelf(cell)
		var id := _item(cell)
		var next := ""
		if _front[shelf] + 1 < _board[shelf].size():
			next = _board[shelf][_front[shelf] + 1][cell % 3]
		_set_food_texture(_food[cell], id)
		_set_food_texture(_back_food[cell], next)
		_food[cell].scale = Vector2.ONE
		_food[cell].modulate = Color.WHITE
		_warning[cell].visible = id == SPOILED
		var button := _slots[cell]
		button.accessibility_name = "第 %d 格：%s" % [shelf + 1, "空位" if id.is_empty() else _food_label(id)]
		button.tooltip_text = "" if id.is_empty() else _food_label(id)
		_sync_slot_focus(cell)

func _sync_slot_focus(cell: int) -> void:
	_slot_focus[cell].visible = cell == _selected or _slots[cell].has_focus()

func _set_food_texture(picture: TextureRect, id: String) -> void:
	picture.texture = null if id.is_empty() else _textures[_config.foods[id].art]
	picture.visible = not id.is_empty()

func _food_label(id: String) -> String:
	return str(_config.foods[id].get("label", id))

func _find_cell(point: Vector2) -> int:
	for cell in range(_slots.size()):
		if _cell_box(cell).has_point(point):
			return cell
	return NONE

func _cell_box(cell: int) -> Rect2:
	var slot := _slots[cell]
	return Rect2(slot.get_parent().position + slot.position, slot.size)

func _can_act() -> bool:
	return not (_paused or _hidden or _terminal or _busy) and process_mode != Node.PROCESS_MODE_DISABLED and is_instance_valid(_bar)

func _input(event: InputEvent) -> void:
	if not _can_act():
		return
	var handled := false
	if event is InputEventScreenTouch:
		handled = _point_event(event.index, _point(event.position), event.pressed, event.canceled)
	elif event is InputEventScreenDrag and event.index == _pointer:
		handled = _drag_to(_point(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		handled = _point_event(-1, _point(event.position), event.pressed)
	elif event is InputEventMouseMotion and _pointer == -1:
		handled = _drag_to(_point(event.position))
	if handled:
		get_viewport().set_input_as_handled()

func _point(point: Vector2) -> Vector2:
	return _design.get_global_transform_with_canvas().affine_inverse() * point

func _point_event(pointer: int, point: Vector2, down: bool, canceled: bool = false) -> bool:
	if down:
		if _pointer != NO_POINTER:
			return true
		var pack := _box_at(point, PACK_BOXES)
		var source := _find_cell(point)
		if pack != NONE and not _packs[pack].is_empty():
			source = PACK_SOURCE
		if source == NONE:
			return false
		_pointer = pointer
		_held = source
		_held_pack = pack if source == PACK_SOURCE else NONE
		_press = point
		return true
	if pointer != _pointer:
		return false
	var held := _held
	var pack := _held_pack
	var drag := _dragging
	_cancel_pointer()
	if canceled:
		return true
	if held == PACK_SOURCE:
		if drag:
			_store(pack, _storage_at(point), point)
		else:
			_tap_pack(pack)
	elif drag:
		if BIN_BOX.has_point(point):
			_discard(held, point)
		elif not _storage_at(point).is_empty():
			_reject(DISCARD_HINT if _item(held) == SPOILED else PACK_FIRST)
		else:
			var target := _find_cell(point)
			if target != held:
				_move(held, target, point)
	else:
		_tap_cell(held)
	return true

func _box_at(point: Vector2, boxes: Array) -> int:
	for index in boxes.size():
		if boxes[index].has_point(point):
			return index
	return NONE

func _drag_to(point: Vector2) -> bool:
	if _held == NONE or (_held != PACK_SOURCE and _item(_held).is_empty()):
		return true
	if not _dragging and _press.distance_to(point) > 7.0:
		_dragging = true
		_selected = NONE
		_selected_pack = NONE
		_sync_board()
		_sync_packing()
		if _held == PACK_SOURCE:
			_pack_buttons[_held_pack].hide()
			_show_moving_bundle(_packs[_held_pack], point)
		else:
			_food[_held].modulate.a = 0.28
			_set_food_texture(_ghost, _item(_held))
			_ghost.scale = Vector2.ONE
		cue_requested.emit("pickup")
	if _dragging:
		var moving := _pack_ghost if _held == PACK_SOURCE else _ghost
		moving.position = point - moving.size * 0.5
	return true

func _cancel_pointer() -> void:
	if _held >= 0 and not _food.is_empty():
		_food[_held].modulate.a = 1.0
	if _held == PACK_SOURCE and _dragging:
		_pack_ghost.hide()
		_pack_buttons[_held_pack].show()
	_pointer = NO_POINTER
	_held = NONE
	_held_pack = NONE
	if _dragging:
		_ghost.hide()
	_dragging = false

func _tap_cell(cell: int) -> void:
	if not _can_act():
		return
	var item := _item(cell)
	_selected_pack = NONE
	if _selected == cell:
		_selected = NONE
	elif not item.is_empty():
		_selected = cell
		_hint.text = DISCARD_HINT if item == SPOILED else "已选%s，点一个空位放下。" % _food_label(item)
		cue_requested.emit("pickup")
	elif _selected != NONE:
		_move(_selected, cell, _cell_box(_selected).get_center())
		return
	_sync_board()
	_sync_packing()

func _tap_bin() -> void:
	if not _can_act():
		return
	if _selected != NONE:
		_discard(_selected, _cell_box(_selected).get_center())
	elif _selected_pack != NONE:
		_hint.text = PACK_GUIDE

func _move(from: int, to: int, pointer: Vector2) -> void:
	var id := _item(from)
	if id == SPOILED:
		_reject(DISCARD_HINT)
		return
	if to == NONE or not _item(to).is_empty():
		_reject("把食材放到前排的空位。")
		return
	var source := _shelf(from)
	var target := _shelf(to)
	if source != target and _layer(target).count(id) == 2 and _packs.find("") == NONE:
		_reject(PACK_FULL)
		return
	_begin_action(from, id, pointer)
	_set_item(from, "")
	_set_item(to, id)
	var landing := _cell_box(to).get_center() - _ghost.size * 0.5
	_animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_animation.tween_property(_ghost, "position", landing, _motion(0.17))
	_animation.tween_callback(_land.bind(source, target, id))

func _begin_action(cell: int, id: String, pointer: Vector2) -> void:
	_selected = NONE
	_selected_pack = NONE
	_busy = true
	_sync_board()
	_sync_packing()
	_food[cell].hide()
	_warning[cell].hide()
	_set_food_texture(_ghost, id)
	_ghost.scale = Vector2.ONE
	_ghost.position = pointer - _ghost.size * 0.5

func _land(source: int, target: int, id: String) -> void:
	_ghost.hide()
	_sync_board()
	if _layer(target).count(id) != 3:
		cue_requested.emit("tap")
		_finish_action(source, target, "")
		return
	var tray_slot := _packs.find("")
	var pack_box: Rect2 = PACK_BOXES[tray_slot]
	var center := pack_box.position + _pack_food[tray_slot].get_rect().get_center()
	_animation = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	for index in _merge_food.size():
		var cell := target * 3 + index
		var piece := _merge_food[index]
		_food[cell].hide()
		_set_food_texture(piece, id)
		piece.position = _cell_box(cell).get_center() - piece.size * 0.5
		piece.scale = Vector2.ONE
		piece.pivot_offset = piece.size * 0.5
		_animation.tween_property(piece, "position", center - piece.size * 0.5, _motion(0.30))
		_animation.tween_property(piece, "scale", Vector2(0.7, 0.7), _motion(0.30))
	_animation.chain().tween_callback(_merge_matches.bind(source, target, id, tray_slot, center))

func _merge_matches(source: int, target: int, id: String, tray_slot: int, center: Vector2) -> void:
	for piece: TextureRect in _merge_food:
		piece.hide()
	_layer(target).fill("")
	_packs[tray_slot] = id
	cue_requested.emit("put-together")
	_show_moving_bundle(id, center)
	_pack_ghost.pivot_offset = _pack_ghost.size * 0.5
	_pack_ghost.scale = Vector2(0.7, 0.7)
	_animation = create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animation.tween_property(_pack_ghost, "scale", Vector2.ONE, _motion(0.14))
	_animation.tween_callback(_finish_match.bind(source, target))

func _finish_match(source: int, target: int) -> void:
	_pack_ghost.hide()
	_finish_action(source, target, PACK_FULL if _packs.find("") == NONE else PACK_GUIDE)

func _discard(cell: int, pointer: Vector2) -> void:
	if _item(cell) != SPOILED:
		_reject("这份食材可以整理存放。")
		return
	_begin_action(cell, SPOILED, pointer)
	_set_item(cell, "")
	var inside := BIN_LID_BOX.get_center() - _ghost.size * 0.25 + Vector2(0, 2)
	_animation = create_tween().set_trans(Tween.TRANS_QUAD)
	_animation.tween_property(_bin_lid, "position", BIN_LID_BOX.position - Vector2(0, 16), _motion(0.16))
	_animation.parallel().tween_property(_bin_lid, "scale:y", 0.75, _motion(0.16))
	_animation.tween_property(_ghost, "position", inside, _motion(0.22)).set_ease(Tween.EASE_IN)
	_animation.parallel().tween_property(_ghost, "scale", Vector2(0.5, 0.5), _motion(0.22))
	_animation.tween_callback(func() -> void:
		_ghost.hide()
		cue_requested.emit("discard")
	)
	_animation.tween_property(_bin_lid, "position", BIN_LID_BOX.position, _motion(0.22)).set_ease(Tween.EASE_IN)
	_animation.parallel().tween_property(_bin_lid, "scale:y", 1.0, _motion(0.22))
	_animation.tween_callback(_finish_action.bind(_shelf(cell), _shelf(cell), "沾污的食材已丢弃。"))

func _motion(seconds: float) -> float:
	return seconds * (0.18 if _reduced_motion else 1.0)

func _storage_at(point: Vector2) -> String:
	for storage: String in STORAGE_BOXES:
		var box: Rect2 = STORAGE_BOXES[storage]
		if box.has_point(point):
			return storage
	return ""

func _sync_packing() -> void:
	for slot in PACK_BOXES.size():
		var id := _packs[slot]
		var button := _pack_buttons[slot]
		button.show()
		button.disabled = id.is_empty()
		button.accessibility_name = "合成盘空位" if id.is_empty() else _food_label(id)
		_set_food_texture(_pack_food[slot], id)
		_sync_pack_focus(slot)

func _sync_pack_focus(slot: int) -> void:
	_pack_focus[slot].visible = not _packs[slot].is_empty() and (slot == _selected_pack or _pack_buttons[slot].has_focus())

func _tap_pack(slot: int) -> void:
	if not _can_act() or _packs[slot].is_empty():
		return
	_selected = NONE
	_selected_pack = NONE if _selected_pack == slot else slot
	_hint.text = PACK_GUIDE
	if _selected_pack != NONE:
		var situation := str(_config.foods[_packs[slot]].get("storage_situation", "")).strip_edges()
		if not situation.is_empty():
			_hint.text = situation
		cue_requested.emit("pickup")
	_sync_board()
	_sync_packing()

func _tap_storage(storage: String) -> void:
	if not _can_act():
		return
	if _selected_pack != NONE:
		var pack_box: Rect2 = PACK_BOXES[_selected_pack]
		_store(_selected_pack, storage, pack_box.get_center())
	elif _packs.count("") == PACK_BOXES.size():
		var contaminated := _selected != NONE and _item(_selected) == SPOILED
		_reject(DISCARD_HINT if contaminated else PACK_FIRST)
	else:
		_reject("先点一下盘里要存放的那组食材。")

func _show_moving_bundle(id: String, point: Vector2) -> void:
	_set_food_texture(_pack_ghost, id)
	_pack_ghost.position = point - _pack_ghost.size * 0.5
	_pack_ghost.pivot_offset = Vector2.ZERO
	_pack_ghost.scale = Vector2.ONE

func _store(slot: int, storage: String, pointer: Vector2) -> void:
	var id := _packs[slot]
	if id.is_empty():
		return
	if storage.is_empty():
		_reject("请把这组食材放进合适的储存柜。")
		return
	if int(_stored[storage]) >= int(_goals[storage]):
		_reject(FULL_CABINET)
		return
	var food: Dictionary = _config.foods[id]
	if storage != food.storage:
		var hint := str(food.get("storage_hint", "这组食材应该放进%s。" % STORAGE_NAMES[food.storage]))
		_reject(hint)
		return
	_busy = true
	_selected = NONE
	_selected_pack = NONE
	_sync_board()
	_pack_buttons[slot].hide()
	_show_moving_bundle(id, pointer)
	var box: Rect2 = STORAGE_BOXES[storage]
	var destination := box.position + Vector2(box.size.x * 0.5, 98) - _pack_ghost.size * 0.22
	_storage_open[storage].show()
	var door: TextureRect = _storage_closed[storage]
	var open_scale := Vector2(1.0, 0.78) if storage == "freeze" else Vector2(0.72, 1.0)
	_animation = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_animation.tween_property(door, "modulate:a", 0.0, _motion(0.18)).set_ease(Tween.EASE_OUT)
	_animation.tween_property(door, "scale", open_scale, _motion(0.18)).set_ease(Tween.EASE_OUT)
	_animation.chain().tween_property(_pack_ghost, "position", destination, _motion(0.22))
	_animation.parallel().tween_property(_pack_ghost, "scale", Vector2(0.44, 0.44), _motion(0.22))
	_animation.chain().tween_callback(_finish_storage.bind(slot, storage))

func _finish_storage(slot: int, storage: String) -> void:
	_pack_ghost.hide()
	var feedback := "%s已放进%s。" % [_food_label(_packs[slot]), STORAGE_NAMES[storage]]
	_packs[slot] = ""
	_stored[storage] += 1
	_update_storage_count(storage)
	_sync_packing()
	if storage == "chill" and _chill_bonus > 0.0:
		_remaining += _chill_bonus
		_bonus_notice = 1.1
		_bonus_label.text = "+%d 秒" % roundi(_chill_bonus)
		_bonus_label.show()
		_update_time()
	cue_requested.emit("correct")
	if int(_stored[storage]) == int(_goals[storage]):
		_pack_cabinet(storage)
	else:
		_close_storage(storage, feedback)

func _update_storage_count(storage: String) -> void:
	var saved := int(_stored[storage])
	var label: Label = _storage_counts[storage]
	label.text = "%d / %d 份" % [saved, int(_goals[storage])]
	var button: Button = _storage_buttons[storage]
	button.accessibility_name = "%s，%s" % [STORAGE_NAMES[storage], label.text]

func _pack_cabinet(storage: String) -> void:
	_hint.text = "%s装满，正在打包。" % STORAGE_NAMES[storage]
	var box: Rect2 = STORAGE_BOXES[storage]
	_delivery_box.pivot_offset = _delivery_box.size * 0.5
	_delivery_box.position = box.position + Vector2(box.size.x * 0.5, 119) - _delivery_box.size * 0.5
	_delivery_box.scale = Vector2(0.48, 0.48)
	_delivery_box.modulate.a = 0.0
	_delivery_box.show()
	_animation = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_animation.tween_property(_delivery_box, "scale", Vector2.ONE, _motion(0.22))
	_animation.tween_property(_delivery_box, "modulate:a", 1.0, _motion(0.12))
	_animation.chain().tween_property(_delivery_box, "position:y", _delivery_box.position.y - 27.0, _motion(0.26))
	_animation.parallel().tween_property(_delivery_box, "scale", Vector2(0.55, 0.55), _motion(0.26))
	_animation.parallel().tween_property(_delivery_box, "modulate:a", 0.0, _motion(0.26))
	_animation.chain().tween_callback(_close_storage.bind(storage, "%s已装满并上锁。" % STORAGE_NAMES[storage]))

func _close_storage(storage: String, feedback: String) -> void:
	_delivery_box.hide()
	var door: TextureRect = _storage_closed[storage]
	_animation = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_animation.tween_property(door, "modulate:a", 1.0, _motion(0.26))
	_animation.tween_property(door, "scale", Vector2.ONE, _motion(0.26))
	_animation.chain().tween_callback(_finish_cabinet.bind(storage, feedback))

func _finish_cabinet(storage: String, feedback: String) -> void:
	_storage_open[storage].hide()
	cue_requested.emit("close")
	if int(_stored[storage]) < int(_goals[storage]):
		_resolve(feedback)
		return
	_storage_badges[storage].texture = _textures[_config.storage_complete_art]
	var button: Button = _storage_buttons[storage]
	button.disabled = true
	button.accessibility_name += "，已上锁"
	var lock: TextureRect = _storage_locks[storage]
	lock.scale = Vector2(0.45, 0.45)
	lock.modulate.a = 0.0
	lock.show()
	_animation = create_tween().set_parallel(true)
	_animation.tween_property(lock, "scale", Vector2.ONE, _motion(0.23)).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_animation.tween_property(lock, "modulate:a", 1.0, _motion(0.14))
	_animation.chain().tween_callback(_resolve.bind(feedback))

func _finish_action(source: int, target: int, message: String) -> void:
	var revealed := _reveal(source)
	if target != source:
		revealed = _reveal(target) or revealed
	_resolve("%s后排已露出。" % message if revealed else message)

func _resolve(message: String) -> void:
	_animation = null
	_busy = false
	_sync_board()
	_sync_packing()
	if _is_clear():
		_hint.text = message if not message.is_empty() else "食材都收纳好了。"
		_busy = true
		_animation = create_tween()
		_animation.tween_interval(_motion(0.45))
		_animation.tween_callback(func() -> void:
			_animation = null
			_busy = false
			_end("")
		)
		return
	if not message.is_empty():
		_hint.text = message
	elif _packs.find("") == NONE:
		_hint.text = PACK_FULL
	elif _packs.count("") != PACK_BOXES.size():
		_hint.text = PACK_GUIDE
	elif not _has_space():
		_hint.text = "空位用完了，可以从暂停菜单重来。"
	else:
		_hint.text = DEFAULT_HINT

func _is_clear() -> bool:
	if _packs.count("") != PACK_BOXES.size():
		return false
	for shelf in range(_board.size()):
		if _layer(shelf).count("") < 3 or _front[shelf] + 1 < _board[shelf].size():
			return false
	for storage: String in STORAGE_BOXES:
		if int(_stored[storage]) != int(_goals[storage]):
			return false
	return true

func _has_space() -> bool:
	for shelf in range(_board.size()):
		if _layer(shelf).has("") or _layer(shelf).has(SPOILED):
			return true
	return false

func _reject(message: String) -> void:
	_hint.text = message
	_sync_board()
	cue_requested.emit("wrong")

func _process(delta: float) -> void:
	if not _can_act():
		return
	var spent := minf(delta, _remaining)
	_elapsed += spent
	_remaining -= spent
	if _bonus_notice > 0.0:
		_bonus_notice = maxf(0.0, _bonus_notice - spent)
		_bonus_label.visible = _bonus_notice > 0.0
	_update_time()
	if _remaining <= 0.0:
		_end("timeout")

func _update_time() -> void:
	var whole := ceili(_remaining)
	var urgent := whole <= 12
	_bar.set_time(minf(_remaining / _limit, 1.0), urgent)
	var display := "%02d:%02d" % [floori(whole / 60.0), whole % 60]
	if _clock_label.text != display:
		_clock_label.text = display
		_clock_label.add_theme_color_override("font_color", Color("a4322e") if urgent else INK)

func _end(reason: String) -> void:
	if _terminal:
		return
	_cancel_pointer()
	_terminal = true
	_failure = reason
	finished.emit(reason.is_empty(), _elapsed)

func _leave() -> void:
	if _terminal:
		return
	_cancel_pointer()
	_terminal = true
	if _animation != null and _animation.is_valid():
		_animation.kill()
	_animation = null
	exited.emit()

func result_detail() -> Dictionary:
	var details := {
		"title": str(_config.get("result", "冰箱整理好了")),
		"summary": str(_config.get("knowledge", "")),
	}
	if _config.get("sources") is Array:
		details["sources"] = _config.sources
	if _failure == "timeout":
		details["kind"] = "timeout"
		details["title"] = "整理时间到"
		details["reason"] = "还有食材没分好或没放进储存柜。"
		details["hint"] = str(_config.get("knowledge", ""))
	return details

func prepare_result_backdrop() -> void:
	_header.hide()
	_clock.hide()
	_hint.hide()
	_packing.hide()
	for button: Button in _pack_buttons:
		button.hide()
	_bin.hide()
	_bin_lid.hide()
	_pause.hide()

func prepare_layout_editing() -> void:
	_cancel_pointer()
	if _animation != null and _animation.is_valid():
		_animation.pause()

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_pause) and not _terminal and event.is_action_pressed(&"ui_cancel"):
		_set_paused(not _paused)
		get_viewport().set_input_as_handled()

func _set_paused(paused: bool) -> void:
	if _terminal:
		return
	_paused = paused
	_pause.visible = paused
	_cancel_pointer()
	_sync_suspension()
	if paused:
		_resume.grab_focus()
	else:
		_pause_button.grab_focus()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_hidden = true
			_cancel_pointer()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_hidden = false
		NOTIFICATION_ENABLED, NOTIFICATION_DISABLED:
			pass
		_:
			return
	_sync_suspension()

func _sync_suspension() -> void:
	if _animation == null or not _animation.is_valid():
		return
	if _paused or _hidden or process_mode == Node.PROCESS_MODE_DISABLED:
		_animation.pause()
	else:
		_animation.play()

func _layout() -> void:
	var factor := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_design.position = (size - DESIGN * factor) * 0.5
	_design.scale = Vector2(factor, factor)

func _place(parent: Control, node: Control, box: Rect2) -> void:
	parent.add_child(node)
	node.position = box.position
	node.size = box.size

func _label(parent: Control, box: Rect2, text: String, pixels: int, ink: Color) -> Label:
	var label := Label.new()
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.clip_text = true
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", ink)
	label.text = text
	_place(parent, label, box)
	return label

func _outline_text(label: Label) -> void:
	label.add_theme_color_override("font_outline_color", Color("fff3da"))
	label.add_theme_constant_override("outline_size", 3)

func _button(parent: Control, box: Rect2, text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.add_theme_font_size_override("font_size", 22)
	Chrome.action(button)
	var focus_art := _textures.get(_config.get("slot_focus_art")) as Texture2D
	if focus_art != null:
		button.add_theme_stylebox_override("focus", _raster_style(focus_art))
	_place(parent, button, box)
	return button

func _paper(parent: Control, box: Rect2, art: Texture2D) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", _raster_style(art))
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	_place(parent, panel, box)
	return panel

func _clear_button_art(button: Button) -> void:
	var clear := StyleBoxEmpty.new()
	for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed", "focus"]:
		button.add_theme_stylebox_override(state, clear)

func _raster_style(art: Texture2D) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = art
	return style
