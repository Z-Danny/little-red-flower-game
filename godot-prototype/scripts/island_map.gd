extends Control

signal play_requested(level_id: String)
signal back_requested
signal home_requested
signal construction_requested
signal intro_layout_changed(level_id: String)

const IslandInfo = preload("res://scripts/island_info.gd")
const Save = preload("res://scripts/journey_save.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const MapStop = preload("res://scripts/map_level_stop.gd")
const MapPositions = preload("res://scripts/map_positions.gd")
const PositionEditor = preload("res://scripts/map_position_editor.gd")
const WalletIdleMotion = preload("res://scripts/wallet_idle_motion.gd")
const MAP_STOP_SCENE = preload("res://scenes/map_level_stop.tscn")
const DESIGN_WIDTH := 576.0
const CONSTRUCTION_PLOT_HEIGHT := 306.0
const AMBIENCE_FILE := "res://data/map_ambience.json"
const Ambience = preload("res://scripts/map_ambience.gd")

var _catalog: Catalog
var _save: Save
var _test_unlock := false
var _selected: Dictionary = {}
var _buttons: Dictionary = {}
var _first_playable: MapStop
var _map_motion: Tween
var _position_editor: PositionEditor
var _safe_top := 0.0
var _safe_bottom := 0.0
var _capsule := Vector2.ZERO
var _source_size := Vector2i.ZERO
var _source_points: Dictionary = {}
var _source_scale := Vector2.ONE
var _ambience: Ambience
var _ambience_under: Node2D

@onready var _map: ScrollContainer = %Map
@onready var _region := $Region
@onready var _painting: Control = %Painting
@onready var _intro := %Intro as ColorRect
@onready var _hud: Control = $SelectionHud
@onready var _home: TextureButton = $SelectionHud/Home
@onready var _navigation: VBoxContainer = $SelectionHud/Navigation
@onready var _island_button: Button = $SelectionHud/Navigation/ChooseIsland
@onready var _wallet: Control = $SelectionHud/Wallet
@onready var _energy: Button = $SelectionHud/Wallet/Energy
@onready var _flowers: Control = $SelectionHud/Wallet/Flowers
@onready var _flower_count: Label = $SelectionHud/Wallet/Flowers/Count
@onready var _construction_site: TextureButton = %ConstructionSite

func _ready() -> void:
	_home.pressed.connect(_request_tool.bind(home_requested))
	$SelectionHud/Navigation/Community.pressed.connect(_request_tool.bind(construction_requested))
	_island_button.pressed.connect(_request_tool.bind(back_requested))
	var energy_plate: Panel = _energy.get_node("SeedPlate")
	$SelectionHud/Wallet/Flowers/Plate.add_theme_stylebox_override("panel", energy_plate.get_theme_stylebox("panel"))
	var energy_art: TextureRect = _energy.get_node("SeedArt")
	energy_art.position.x = 94.0
	_hud.add_child(WalletIdleMotion.new(
		energy_art, _flowers.get_node("Art"), WalletIdleMotion.prefers_reduced_motion()
	))
	_intro.closed.connect(_dismiss_intro)
	_intro.started.connect(_start_selected)
	_construction_site.pressed.connect(_request_tool.bind(construction_requested))
	_region.level_selected.connect(inspect)
	_region.construction_requested.connect(_request_tool.bind(construction_requested))
	_map.get_v_scroll_bar().value_changed.connect(func(_scroll: float) -> void: _keep_plaques_clear())
	_map.item_rect_changed.connect(_keep_plaques_clear)
	_map.resized.connect(func() -> void: _reflow_map.call_deferred())
	_map.scroll_started.connect(_stop_map_motion)
	resized.connect(_layout_header)
	_layout_header()

func set_header_safe_area(safe_top: float, capsule: Vector2, safe_bottom := 0.0) -> void:
	_safe_top = safe_top
	_safe_bottom = safe_bottom
	_capsule = capsule
	_layout_header()

func _layout_header() -> void:
	var top := maxf(15.0, _safe_top + 6.0)
	_navigation.position.y = top + 98.0
	_wallet.position.y = top + 120.0
	if _wallet.position.x + _wallet.size.x > _capsule.x:
		_wallet.position.y = maxf(_wallet.position.y, _capsule.y + 8.0)
	_home.offset_bottom = -_safe_bottom - 82.0
	_home.offset_top = _home.offset_bottom - 66.0
	_region.layout_hud(top, _safe_bottom)
	_keep_plaques_clear()

func watch_seeds(wallet: RefCounted, profile_id: String) -> void:
	_energy.watch_seeds(wallet, profile_id)

func _scroll_to_bottom() -> void:
	var scrollbar := _map.get_v_scroll_bar()
	_map.scroll_vertical = roundi(scrollbar.max_value - scrollbar.page)

func setup(info: IslandInfo, _index: int, catalogue: Catalog, progress: Save, test_unlock: bool = false, focus_level: String = "", next_level: String = "", planting := false, enable_legacy_editor := true, has_construction := false) -> void:
	_catalog = catalogue
	_save = progress
	_test_unlock = test_unlock
	_island_button.get_node("Caption").text = info.title
	_island_button.accessibility_name = "岛屿选择，当前：" + info.title
	var island_id := String(info.island_id)
	var layout := _catalog.map_for(island_id)
	if layout.is_empty():
		_map.hide()
		refresh_progress()
		return
	if layout.has("region_image"):
		_map.hide()
		_region.setup(layout)
		refresh_progress()
		if not next_level.is_empty():
			_region.open_levels.call_deferred(next_level)
		return
	_source_size = Vector2i(int(layout.width), int(layout.height))
	var map_size := _map_canvas_size()
	_source_scale = map_size / Vector2(_source_size)
	var positions := MapPositions.new()
	_construction_site.visible = has_construction
	%ConstructionPlot.visible = has_construction
	%Art.offset_bottom = -_construction_height()
	_painting.custom_minimum_size = map_size + Vector2(0, _construction_height())
	%Art.texture = load(layout.image) as Texture2D
	_build_ambience(island_id)
	var divider: Dictionary = layout.get("divider", {})
	if not divider.is_empty():
		_add_section_divider(divider)
	for entry: Dictionary in layout.stops:
		var fallback := Vector2i(int(entry.x), int(entry.y))
		var point := positions.position_for(entry.id, fallback)
		if not Rect2i(Vector2i.ZERO, _source_size).has_point(point):
			point = fallback
		_source_points[entry.id] = point
		_add_stop(entry, island_id, Vector2(point) * _source_scale, map_size)
	if OS.has_feature("editor") and enable_legacy_editor:
		_position_editor = PositionEditor.new()
		_position_editor.name = "PositionEditor"
		add_child(_position_editor)
		_position_editor.setup(_map, _painting, _buttons, _source_points, positions, _source_size, _source_scale)
		_position_editor.point_moved.connect(_keep_plaques_clear)
		_position_editor.editing_started.connect(_stop_map_motion)
	refresh_progress()
	var focus := _buttons.get(focus_level) as MapStop
	var next := _buttons.get(next_level) as MapStop
	_arrive.call_deferred(focus if is_instance_valid(focus) else _first_playable, next, planting)

func _construction_height() -> float:
	return CONSTRUCTION_PLOT_HEIGHT if _construction_site.visible else 0.0

func show_construction_site(state: Dictionary, art: Texture2D, plot: Texture2D) -> void:
	if _region.visible:
		_region.set_construction(state, art)
		return
	%ConstructionArt.texture = art
	%ConstructionPlot.texture = plot
	var activity := "  可建造" if state.can_build else ""
	%ConstructionStatus.text = "岛屿建设 %d/%d%s" % [state.stage, state.stage_count, activity]
	_construction_site.accessibility_name = %ConstructionStatus.text
	_construction_site.tooltip_text = %ConstructionStatus.text

func focus_construction() -> void:
	if _region.visible:
		_region.focus_site()
		return
	_stop_map_motion()
	_scroll_to_bottom()

func _add_section_divider(divider: Dictionary) -> void:
	var label := Label.new()
	label.name = "SectionDivider"
	label.text = divider.title
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", 26)
	label.add_theme_color_override("font_color", Color("344833"))
	_painting.add_child(label)
	label.anchor_right = 1.0
	label.anchor_top = float(divider.top) / float(_source_size.y)
	label.anchor_bottom = float(divider.top + divider.height) / float(_source_size.y)

func _map_canvas_size() -> Vector2:
	var width := _map.size.x if _map.size.x > 0.0 else DESIGN_WIDTH
	var natural_height := width * _source_size.y / _source_size.x
	return Vector2(width, maxf(natural_height, _map.size.y))

func _reflow_map() -> void:
	if _source_size.x <= 0 or _source_size.y <= 0:
		return
	var map_size := _map_canvas_size()
	var painting_size := map_size + Vector2(0, _construction_height())
	if _painting.custom_minimum_size.is_equal_approx(painting_size):
		return
	var scroll := _map.get_v_scroll_bar()
	var at_bottom := scroll.value >= scroll.max_value - scroll.page - 1.0
	var source_top := scroll.value / _source_scale.y
	_source_scale = map_size / Vector2(_source_size)
	_painting.custom_minimum_size = painting_size
	_scale_ambience()
	if is_instance_valid(_position_editor):
		_position_editor.set_source_scale(_source_scale)
	for id: String in _buttons:
		var stop: MapStop = _buttons[id]
		stop.move_to_ground(Vector2(_source_points[id]) * _source_scale, map_size)
	_restore_map_view.call_deferred(source_top, at_bottom)

func _restore_map_view(source_top: float, at_bottom: bool) -> void:
	if at_bottom:
		_scroll_to_bottom()
	else:
		_map.scroll_vertical = roundi(source_top * _source_scale.y)
	_keep_plaques_clear()

func _add_stop(entry: Dictionary, island_id: String, ground: Vector2, map_size: Vector2) -> void:
	var stop := MAP_STOP_SCENE.instantiate() as MapStop
	var id := String(entry.id)
	stop.name = "Stop_" + id.replace("-", "_")
	stop.set_meta(&"page_layout_selectable", true)
	%Painting.add_child(stop)
	stop.place(entry, island_id, ground, map_size)
	stop.selected.connect(inspect.bind(id))
	_buttons[id] = stop

## Spendable flowers (earned minus spent on construction). -1 falls back to
## the journey total for callers that have no construction wallet.
var wallet_flowers := -1

func set_wallet_flowers(count: int) -> void:
	wallet_flowers = count
	_show_wallet_flowers(count)

func _show_wallet_flowers(count: int) -> void:
	_flower_count.text = str(count)
	_flowers.accessibility_name = "剩余 %d 朵小红花" % count

func set_map_seeds(count: int) -> void:
	if _region.visible:
		_region.set_seeds(count)

func refresh_progress(progress: Save = null) -> void:
	if progress != null:
		_save = progress
	_show_wallet_flowers(wallet_flowers if wallet_flowers >= 0 else _save.total(_catalog.playable_ids()))
	if _region.visible:
		_region.refresh_progress(_catalog, _save, _test_unlock)
		return
	_first_playable = null
	var first_complete: MapStop
	for id: String in _buttons:
		var status := _catalog.status_for(id, _save, _test_unlock)
		# Signs show real progress; test unlock only lets locked levels start.
		var shown := _catalog.status_for(id, _save)
		var stop: MapStop = _buttons[id]
		stop.set_status(shown, _status_text(shown, id))
		if status == "complete" and not is_instance_valid(first_complete):
			first_complete = stop
		if status == "available" and not is_instance_valid(_first_playable):
			_first_playable = stop
	if not is_instance_valid(_first_playable):
		_first_playable = first_complete

func _build_ambience(island_id: String) -> void:
	var entries: Array = Catalog.read_json(AMBIENCE_FILE).get("maps", {}).get(island_id, [])
	if entries.is_empty():
		return
	_ambience_under = Node2D.new()
	_ambience_under.name = "AmbienceUnder"
	_painting.add_child(_ambience_under)
	_painting.move_child(_ambience_under, %Art.get_index() + 1)
	_ambience = Ambience.new()
	_ambience.name = "Ambience"
	_painting.add_child(_ambience)
	_painting.move_child(_ambience, _ambience_under.get_index() + 1)
	_ambience.build(entries, %Art.texture, _ambience_under)
	_scale_ambience()

func _scale_ambience() -> void:
	for layer: Node2D in [_ambience, _ambience_under]:
		if is_instance_valid(layer):
			layer.scale = _source_scale

func inspect(id: String) -> void:
	if %Intro.visible or _editing_layout():
		return
	_selected = _catalog.entry_for(id)
	if _selected.is_empty() or not _has_level(id):
		return
	var status := _catalog.status_for(id, _save, _test_unlock)
	var requirement := "" if status == "locked" else _status_text(status, id)
	_lock_map_input(true)
	_intro.display(_selected, status, requirement, _catalog.can_play(id, _save, _test_unlock))
	intro_layout_changed.emit(id)

func _lock_map_input(value: bool) -> void:
	for control: Control in [_map, _region, _hud]:
		control.process_mode = Node.PROCESS_MODE_DISABLED if value else Node.PROCESS_MODE_INHERIT
	if is_instance_valid(_position_editor):
		_position_editor.set_entry_visible(not value)

func _start_selected() -> void:
	var id: String = _selected.get("id", "")
	if _has_level(id) and _catalog.can_play(id, _save, _test_unlock):
		play_requested.emit(id)

func _has_level(id: String) -> bool:
	return _region.has_level(id) if _region.visible else _buttons.has(id)

func _request_tool(request: Signal) -> void:
	if not %Intro.visible and not _editing_layout():
		request.emit()

func _scroll_to(stop: MapStop) -> void:
	_stop_map_motion()
	_map.scroll_vertical = _scroll_destination(stop)
	_keep_plaques_clear()

func _scroll_destination(stop: MapStop) -> int:
	var scrollbar := _map.get_v_scroll_bar()
	var limit := maxi(0, roundi(scrollbar.max_value - scrollbar.page))
	if is_instance_valid(stop):
		var along_map := clampf(stop.plaque_top() / maxf(scrollbar.max_value, 1.0), 0.0, 1.0)
		var anchor := lerpf(0.22, 0.89, along_map)
		return clampi(roundi(stop.plaque_top() - _map.size.y * anchor), 0, limit)
	return limit

func _arrive(current: MapStop, next: MapStop, planting: bool) -> void:
	_scroll_to(current)
	if is_instance_valid(current):
		current.focus_plaque()
	if planting and is_instance_valid(current):
		current.animate_plant()
	if not is_instance_valid(next):
		return
	_map_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_map_motion.tween_interval(0.7 if planting else 0.22)
	_map_motion.tween_property(_map, "scroll_vertical", _scroll_destination(next), 0.50 if planting else 0.64)
	if not _test_unlock:
		_map_motion.tween_callback(next.highlight_unlock)

func _stop_map_motion() -> void:
	if is_instance_valid(_map_motion):
		_map_motion.kill()

func _keep_plaques_clear() -> void:
	if _buttons.is_empty():
		return
	# ScrollContainer repositions its child on the next layout pass. Use the
	# live scrollbar value to calculate the world-space toolbar for this frame.
	var hud: Array[Rect2] = []
	for control: Control in [_navigation, _wallet, _home]:
		var bounds := _map_rect(control)
		bounds.position.y += _map.get_v_scroll_bar().value
		hud.append(bounds)
	for stop: MapStop in _buttons.values():
		stop.avoid_hud(hud)

func _map_rect(control: Control) -> Rect2:
	var to_map := _map.get_global_transform_with_canvas().affine_inverse() * control.get_global_transform_with_canvas()
	return to_map * Rect2(Vector2.ZERO, control.size)

func _status_text(status: String, id: String) -> String:
	match status:
		"complete": return "%d 朵小红花" % _save.flowers_for(id)
		"available": return "可以开始"
		"locked": return "尚未解锁"
		"unported": return "旧关 / 待迁移"
		_: return "筹备中 / 暂未开放"

func _back() -> void:
	if _intro.visible:
		_dismiss_intro()
	elif is_instance_valid(_position_editor) and _position_editor.is_editing():
		_position_editor.request_close()
	elif not _region.visible or not _region.dismiss_levels():
		back_requested.emit()

func _dismiss_intro() -> void:
	if not _intro.visible:
		return
	_intro.hide()
	intro_layout_changed.emit("")
	_lock_map_input(false)
	if _region.visible:
		_region.focus_level(_selected.id)
	elif _buttons.has(_selected.get("id", "")):
		_buttons[_selected.id].focus_plaque()

func _editing_layout() -> bool:
	return is_instance_valid(_position_editor) and _position_editor.is_editing()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_back()
