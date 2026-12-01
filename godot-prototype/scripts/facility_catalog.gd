extends ColorRect

signal closed

const Construction = preload("res://scripts/island_construction.gd")
const Painted = preload("res://scripts/painted_chrome.gd")

const Slot = preload("res://scenes/facility_catalog_slot.tscn")
const ARROW := preload("res://assets/island_construction/catalog/page-arrow.png")
const MUTED_SHADER := preload("res://assets/map_ui/map_muted_art.gdshader")
const FACILITIES_PER_PAGE := 3
const LEVEL_NAMES := ["一级", "二级", "三级"]
const FACILITY_NAME_WIDTH := 112.0
const COLUMN_GAP := 7

var _facilities: Array[Dictionary] = []
var _page_count := 0
var _page_index := 0
var _turn: Tween
var _gray := ShaderMaterial.new()

func _ready() -> void:
	_gray.shader = MUTED_SHADER
	_gray.set_shader_parameter("saturation", 0.0)
	_gray.set_shader_parameter("brightness", 0.77)
	for button: Button in [%Previous, %Next]:
		Painted.action(button, Painted.ENTRY_BUTTON, Color("3b2413"))
		var arrow := Painted.image(button, ARROW, Rect2(16, 9, 28, 28), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		arrow.name = "Arrow"
		arrow.flip_h = button == %Previous
	%Previous.pressed.connect(_flip.bind(-1))
	%Next.pressed.connect(_flip.bind(1))
	var headings: HBoxContainer = %LevelHeaders
	headings.add_theme_constant_override("separation", COLUMN_GAP)
	var spacing := Control.new()
	spacing.custom_minimum_size.x = FACILITY_NAME_WIDTH
	spacing.mouse_filter = MOUSE_FILTER_IGNORE
	headings.add_child(spacing)
	for index in LEVEL_NAMES.size():
		var heading := HBoxContainer.new()
		heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		heading.alignment = BoxContainer.ALIGNMENT_CENTER
		heading.mouse_filter = MOUSE_FILTER_IGNORE
		heading.add_theme_constant_override("separation", 3)
		headings.add_child(heading)
		var caption := _caption(LEVEL_NAMES[index], 20)
		caption.name = "LevelName"
		heading.add_child(caption)
		var badge := Painted.image(heading, Construction.level_badge(index + 1), Rect2(), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		badge.custom_minimum_size = Vector2(45, 24)

func show_facilities(facilities: Array[Dictionary]) -> void:
	_facilities = facilities
	_page_count = ceili(float(_facilities.size()) / FACILITIES_PER_PAGE)
	_page_index = 0
	_render_page()

func _render_page() -> void:
	for row in %FacilityRows.get_children():
		row.free()
	%LevelHeaders.visible = _page_count > 0
	%Previous.disabled = _page_index == 0
	%Next.disabled = _page_index + 1 >= _page_count
	for button: Button in [%Previous, %Next]:
		button.get_node("Arrow").modulate.a = 0.42 if button.disabled else 1.0
	%PageNumber.text = "" if _page_count == 0 else "%d / %d" % [_page_index + 1, _page_count]
	if _page_count == 0:
		return
	# Spread a partial set across the pages so the final page can still compare facilities.
	var rows_per_page := floori(float(_facilities.size()) / _page_count)
	var extra_rows := _facilities.size() % _page_count
	var first := _page_index * rows_per_page + mini(_page_index, extra_rows)
	var count := rows_per_page + int(_page_index < extra_rows)
	for index in range(first, first + count):
		_add_facility(_facilities[index])

func _add_facility(facility: Dictionary) -> void:
	var facility_name: String = facility.facility if facility.expansion_first else facility.site_label
	var row := HBoxContainer.new()
	row.name = String(facility.island_id)
	row.mouse_filter = MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", COLUMN_GAP)
	%FacilityRows.add_child(row)
	var name_label := _caption(facility_name, 20)
	name_label.name = "Name"
	name_label.custom_minimum_size.x = FACILITY_NAME_WIDTH
	row.add_child(name_label)
	var unlocked_level: int = facility.facility_level
	for index in LEVEL_NAMES.size():
		var level := index + 1
		var unlocked := level <= unlocked_level
		var holder := CenterContainer.new()
		holder.name = "Level%d" % level
		holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		holder.mouse_filter = MOUSE_FILTER_IGNORE
		row.add_child(holder)
		var tile := Slot.instantiate() as Panel
		holder.add_child(tile)
		var art: TextureRect = tile.get_node("Art")
		art.texture = Construction.art_for(facility.island_id, level + int(facility.expansion_first))
		art.material = null if unlocked else _gray
		art.accessibility_name = "%s，%s，%s" % [facility_name, LEVEL_NAMES[index], "已解锁" if unlocked else "未解锁"]
		tile.get_node("Locked").visible = not unlocked

func _caption(value: String, font_size: int) -> Label:
	var caption := Label.new()
	caption.text = value
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_color_override("font_color", Color("422a17"))
	caption.add_theme_font_size_override("font_size", font_size)
	caption.mouse_filter = MOUSE_FILTER_IGNORE
	return caption

func _flip(direction: int) -> void:
	if _turn != null and _turn.is_running():
		return
	var next_index := _page_index + direction
	if next_index < 0 or next_index >= _page_count:
		return
	var page: Control = %Page
	var origin := page.position
	_turn = create_tween()
	_turn.tween_property(page, "modulate:a", 0.0, 0.10)
	_turn.parallel().tween_property(page, "position:x", origin.x - direction * 12.0, 0.10)
	_turn.tween_callback(func() -> void:
		_page_index = next_index
		_render_page()
		page.position.x = origin.x + direction * 12.0
	)
	_turn.tween_property(page, "modulate:a", 1.0, 0.18)
	_turn.parallel().tween_property(page, "position:x", origin.x, 0.18)
	_turn.tween_callback(func() -> void:
		var arrow: Button = %Next if direction > 0 else %Previous
		if arrow.disabled:
			arrow = %Previous if direction > 0 else %Next
		arrow.grab_focus()
	)

func _gui_input(event: InputEvent) -> void:
	var released := false
	if event is InputEventMouseButton:
		released = event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	elif event is InputEventScreenTouch:
		released = not event.pressed and not event.canceled
	if released and not $Book.get_rect().has_point(event.position):
		accept_event()
		closed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()
