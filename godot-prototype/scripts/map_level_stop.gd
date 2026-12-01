extends Control
## The stop's origin is the catalog ground contact. Only its plaque moves to clear the HUD.

signal selected

const WOOD_NATURE = preload("res://assets/map_ui/map_plaque_nature.webp")
const WOOD_HOME = preload("res://assets/map_ui/map_plaque_home.webp")
const BUD = preload("res://assets/map_ui/map_bud.webp")
const FLOWER = preload("res://assets/map_ui/map_flower.webp")
const STAMP = preload("res://assets/map_ui/map_plaque_stamp.svg")
const LOCK = preload("res://assets/map_ui/map_lock.svg")
const HUD_GAP := 12.0
const HUD_APPROACH := 48.0

@export var plaque_rim: StyleBoxFlat
@export var plaque_shadow: StyleBoxFlat
@export var locked_wood: ShaderMaterial

@onready var _plaque: Button = %Plaque
@onready var _plant: TextureButton = %Plant
@onready var _face: TextureRect = %Face
@onready var _title: Label = %Title
@onready var _title_rest_position := _title.position
@onready var _title_rest_right := _title.offset_right
@onready var _title_font_size := _title.get_theme_font_size("font_size")
var _plaque_home_x := 0.0
var _ground_x := 0.0
var _map_width := 0.0

func _ready() -> void:
	_plaque.pressed.connect(selected.emit)
	_plant.pressed.connect(selected.emit)
	for button: BaseButton in [_plaque, _plant]:
		button.button_down.connect(_show_press.bind(true))
		button.button_up.connect(_show_press.bind(false))

func place(entry: Dictionary, island_id: String, ground: Vector2, map_size: Vector2) -> void:
	_title.text = entry.title
	%Number.text = "%02d" % int(entry.number)
	_face.texture = WOOD_HOME if island_id == "home" else WOOD_NATURE
	var motif: TextureRect = %Motif
	var motif_path := "res://assets/map_ui/motifs/map_%s.svg" % String(entry.id)
	if ResourceLoader.exists(motif_path, "Texture2D"):
		motif.texture = load(motif_path) as Texture2D
	move_to_ground(ground, map_size)

func move_to_ground(ground: Vector2, map_size: Vector2) -> void:
	position = ground
	_ground_x = ground.x
	_map_width = map_size.x
	_plaque_home_x = clampf(ground.x - _plaque.size.x * 0.5, 8.0, map_size.x - _plaque.size.x - 8.0)
	_plaque.position = Vector2(_plaque_home_x, clampf(ground.y + 12.0, 8.0, map_size.y - _plaque.size.y - 8.0)) - ground

func contains_point(point: Vector2) -> bool:
	return _plaque.get_global_rect().has_point(point) or _plant.get_global_rect().has_point(point)

func set_status(status: String, caption: String) -> void:
	var complete := status == "complete"
	var available := status == "available"
	_plant.texture_normal = FLOWER if complete else BUD
	%Rim.add_theme_stylebox_override("panel", plaque_rim if available else plaque_shadow)
	var locked := status == "locked"
	_face.material = locked_wood if locked else null
	%StateMark.texture = STAMP if complete else LOCK if locked else null
	_layout_caption("" if complete or available or locked else caption, locked)
	_plaque.accessibility_name = "%s，%s" % [_title.text, caption]
	_plant.accessibility_name = _plaque.accessibility_name
	_plaque.tooltip_text = _title.text
	_plant.tooltip_text = _title.text

func _layout_caption(caption: String, locked: bool) -> void:
	var status_label: Label = %Status
	status_label.text = caption
	status_label.visible = not caption.is_empty()
	_title.position.y = _title_rest_position.y if status_label.visible else (_plaque.size.y - _title.size.y) * 0.5

	var motif: TextureRect = %Motif
	var mark: TextureRect = %StateMark
	var right := _title_rest_right
	if motif.texture != null:
		right = minf(right, motif.offset_left - 4.0)
	if locked:
		right = minf(right, mark.offset_left - 4.0)
	_title.offset_right = right
	var font := _title.get_theme_font("font")
	var text_width := font.get_string_size(_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, _title_font_size).x
	var fitted_size := floori(_title_font_size * _title.size.x / text_width) if text_width > _title.size.x else _title_font_size
	_title.add_theme_font_size_override("font_size", fitted_size)

func avoid_hud(hud: Array[Rect2]) -> void:
	# Recompute from the authored position so scroll reversals restore the sign.
	var max_x := _map_width - _plaque.size.x - 8.0
	var home_x := clampf(_plaque_home_x + position.x - _ground_x, 8.0, max_x)
	var min_safe_x := 8.0
	var max_safe_x := max_x
	var badge: Label = %Number
	var badge_origin := position + _plant.position + Vector2(51.0, badge.position.y)
	var right_badge := Rect2(badge_origin, badge.size)
	var left_badge := Rect2(badge_origin - Vector2(50.0, 0.0), badge.size)
	var right_blocked := false
	var left_blocked := false
	for bounds: Rect2 in hud:
		var clearance_rect := bounds.grow(HUD_GAP)
		var vertical_gap := maxf(clearance_rect.position.y - plaque_top() - _plaque.size.y, plaque_top() - clearance_rect.end.y)
		var clearance := 1.0 - smoothstep(0.0, HUD_APPROACH, vertical_gap)
		if home_x < clearance_rect.end.x and home_x + _plaque.size.x > clearance_rect.position.x:
			if bounds.get_center().x < _map_width * 0.5:
				min_safe_x = maxf(min_safe_x, lerpf(home_x, minf(clearance_rect.end.x, max_x), clearance))
			else:
				max_safe_x = minf(max_safe_x, lerpf(home_x, maxf(8.0, clearance_rect.position.x - _plaque.size.x), clearance))
		right_blocked = right_blocked or right_badge.intersects(clearance_rect)
		left_blocked = left_blocked or left_badge.intersects(clearance_rect)
	_plaque.position.x = roundf(clampf(home_x, min_safe_x, maxf(min_safe_x, max_safe_x)) - position.x)
	badge.position.x = 1.0 if right_blocked and not left_blocked else 51.0

func plaque_top() -> float:
	return position.y + _plaque.position.y

func focus_plaque() -> void:
	_plaque.grab_focus()

func highlight_unlock() -> void:
	var glow := create_tween()
	glow.tween_property(_face, "self_modulate", Color(1.38, 1.28, 1.08), 0.24)
	glow.tween_property(_face, "self_modulate", Color.WHITE, 0.46)

func bloom_position() -> Vector2:
	return _plant.get_global_transform_with_canvas() * (_plant.size * Vector2(0.5, 0.28))

func animate_plant() -> void:
	_plant.texture_normal = BUD
	_plant.pivot_offset = Vector2(_plant.size.x * 0.5, _plant.size.y)
	_plant.scale = Vector2(0.7, 0.55)
	var growth := create_tween()
	growth.tween_interval(0.20)
	growth.tween_property(_plant, "scale", Vector2.ONE, 0.50).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	growth.tween_callback(func() -> void: _plant.texture_normal = FLOWER)
	growth.tween_property(_plant, "scale", Vector2(1.13, 1.13), 0.10)
	growth.tween_property(_plant, "scale", Vector2.ONE, 0.10)

func _show_press(pressed: bool) -> void:
	_face.self_modulate = Color(0.88, 0.88, 0.88) if pressed else Color.WHITE
