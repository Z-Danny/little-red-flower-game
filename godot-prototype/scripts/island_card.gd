extends TextureButton

const IslandInfo = preload("res://scripts/island_info.gd")
const WalletIdleMotion = preload("res://scripts/wallet_idle_motion.gd")
const FILLED_STAR = preload("res://assets/ui/archipelago/island-progress-star-full.webp")
const EMPTY_STAR = preload("res://assets/ui/island-progress-star-empty.webp")
const MAX_PROGRESS_STARS := 14
const NAME_FACE = preload("res://assets/map_ui/zcool-island-names.woff2")
const NAME_INK := Color("264338")

@onready var _name_plaque: TextureRect = $IslandNamePlaque
@onready var _name_label: Control = $IslandNamePlaque/IslandName
@onready var _progress: Control = $Progress
@onready var _stars: HBoxContainer = $Progress/ProgressStars

var _name_font: FontVariation
var _title := ""
var _lit_stars := 0
var _star_pulse: Tween

func _ready() -> void:
	_name_font = FontVariation.new()
	_name_font.base_font = NAME_FACE
	_name_font.fallbacks = [_name_label.get_theme_font("font", "Label")]
	_name_label.draw.connect(_draw_island_name)
	_name_label.resized.connect(_name_label.queue_redraw)
	for index in MAX_PROGRESS_STARS:
		var star := TextureRect.new()
		star.mouse_filter = Control.MOUSE_FILTER_IGNORE
		star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		star.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		star.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		star.hide()
		_stars.add_child(star)

func display(island: IslandInfo, counts: Vector2i) -> void:
	texture_normal = island.art
	_title = island.title
	_name_label.queue_redraw()
	_name_label.accessibility_name = island.title
	accessibility_name = "进入%s，已完成 %d 关，共 %d 关" % [island.title, counts.x, counts.y]
	var visible_stars := mini(counts.y, MAX_PROGRESS_STARS)
	_lit_stars = mini(counts.x, visible_stars)
	if is_instance_valid(_star_pulse):
		_star_pulse.kill()
	var star_size := 24.0
	var row_space := _stars.size.x - maxi(0, visible_stars - 1) * _stars.get_theme_constant("separation")
	if visible_stars > 9:
		star_size = minf(19.0, floorf(row_space / visible_stars))
	var earned_space := row_space - (visible_stars - _lit_stars) * star_size
	var earned_size := clampf(earned_space / maxi(1, _lit_stars), star_size, star_size * 1.125)
	for index in MAX_PROGRESS_STARS:
		var star: TextureRect = _stars.get_child(index)
		var earned := index < _lit_stars
		star.custom_minimum_size = Vector2.ONE * (earned_size if earned else star_size)
		star.texture = FILLED_STAR if earned else EMPTY_STAR
		star.scale = Vector2.ONE
		star.visible = index < visible_stars

func _draw_island_name() -> void:
	var glyphs := _title.split("")
	var viewport := _name_label.size
	var font_size := 25
	var char_step := minf(float(font_size), viewport.y * 0.62 / maxf(1.0, glyphs.size() - 1.0))
	var center_y := viewport.y * 0.50
	var baseline_offset := (_name_font.get_ascent(font_size) - _name_font.get_descent(font_size)) * 0.5
	for index in glyphs.size():
		var glyph := glyphs[index]
		var y := center_y + (index - 0.5 * (glyphs.size() - 1)) * char_step
		# Follow the ribbon from the outward bow to the inside of the lower curl.
		var center_x := viewport.x * (0.5 + 0.15 * sin((y / viewport.y - 0.10) * TAU))
		var width := _name_font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		_name_label.draw_string(_name_font, Vector2(center_x - width * 0.5, y + baseline_offset), glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, NAME_INK)

func start_flag_sway() -> void:
	WalletIdleMotion.swing_at_energy_speed(create_tween(), _name_plaque, 3.0)

func animate_earned_stars() -> void:
	if _lit_stars == 0:
		return
	if is_instance_valid(_star_pulse):
		_star_pulse.kill()
	_star_pulse = create_tween()
	_star_pulse.tween_method(_set_star_pulse, 0.0, PI, 0.28)

func _set_star_pulse(phase: float) -> void:
	for index in _lit_stars:
		var star: TextureRect = _stars.get_child(index)
		star.pivot_offset = star.size * 0.5
		star.scale = Vector2.ONE * (1.0 + 0.16 * sin(phase))

func contains_parent_point(point: Vector2) -> bool:
	var local := get_transform().affine_inverse() * point
	var plaque_local := _name_plaque.get_transform().affine_inverse() * local
	return (
		Rect2(Vector2.ZERO, size).has_point(local)
		or Rect2(Vector2.ZERO, _name_plaque.size).has_point(plaque_local)
		or _progress.get_rect().has_point(local)
	)
