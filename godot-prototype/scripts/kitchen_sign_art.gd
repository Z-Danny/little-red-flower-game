extends Control
## Illustrated action preview for the kitchen safety decisions.

const ROOM := preload("res://assets/safety_choices/kitchen.webp")
const WORKTOP := preload("res://assets/scene_actions/food-fridge-check-v1/background.webp")
const APPLES := preload("res://assets/scene_actions_extra/props/apples.webp")
const RAW_BOX := preload("res://assets/scene_actions_extra/props/rawbox.webp")
const KNIFE := preload("res://assets/oil_fire/knife.png")
const PLATE := preload("res://assets/oil_fire/plate.png")
const PAN := preload("res://assets/oil_fire/pan.png")
const GERM := preload("res://assets/kitchen_signal/germ-sticker.webp")
const THERMOMETER := preload("res://assets/kitchen_signal/food-thermometer.webp")

const CANVAS := Vector2(516, 410)
const COUNTER_Y := 168.0
const WALL_TEXTURE_BOTTOM := 552.0
const WORKTOP_SOURCE := Rect2(0, 1010, 941, 662)
const WATER := Color("#baedf0")
const THERMOMETER_SIZE := Vector2(152, 43)
const PROBE_TIP := 140.0
const MEASURING_ANGLE := 0.32
const SINK_ORIGIN := Vector2(133, 284)
const SINK_DESTINATION := Vector2(352, 231)
const KNIFE_ORIGIN := Vector2(185, 216)
const KNIFE_DESTINATION := Vector2(378, 183)
const MEASURING_CHICKEN := Vector2(300, 254)
const PAN_CHICKEN := Vector2(232, 254)
const SERVING_PLATE := Vector2(402, 257)
const CLEAN_PLATE := Vector2(145, 272)
const RAW_PLATE := Vector2(378, 267)
const COUNTDOWN_ANCHORS := [
	Vector2(222, 173), Vector2(222, 173), # Washing and rinsing
	Vector2(273, 107), # Cutting
	Vector2(131, 115), # Measuring
	Vector2(307, 175), # Serving from the pan
	Vector2(242, 184), # Switching plates
]
const GERM_OFFSETS := [
	Vector2(14, -17), Vector2(-23, 16),
]
const APPLE_BOUNDS := Rect2(126, 96, 137, 132)
const APPLE_CUT := [
	Vector2(198, 118), Vector2(207, 104), Vector2(216, 98), Vector2(220, 103),
	Vector2(211, 120), Vector2(232, 122), Vector2(251, 135), Vector2(260, 157),
	Vector2(257, 177), Vector2(248, 199), Vector2(230, 217), Vector2(210, 224),
	Vector2(178, 223), Vector2(158, 217), Vector2(141, 199), Vector2(130, 178),
	Vector2(128, 154), Vector2(137, 138), Vector2(155, 126), Vector2(173, 120),
]
const CHICKEN_BOUNDS := Rect2(54, 68, 196, 126)
const CHICKEN_CUT := [
	Vector2(55, 143), Vector2(62, 123), Vector2(75, 110), Vector2(88, 94),
	Vector2(112, 78), Vector2(142, 70), Vector2(171, 69), Vector2(190, 76),
	Vector2(204, 88), Vector2(210, 98), Vector2(219, 94), Vector2(225, 85),
	Vector2(232, 88), Vector2(235, 98), Vector2(243, 102), Vector2(247, 112),
	Vector2(239, 119), Vector2(229, 120), Vector2(217, 126), Vector2(204, 148),
	Vector2(188, 168), Vector2(170, 181), Vector2(153, 182), Vector2(143, 191),
	Vector2(112, 191), Vector2(97, 186), Vector2(96, 178), Vector2(86, 177),
	Vector2(77, 170), Vector2(69, 175), Vector2(62, 173), Vector2(62, 159),
]

var _round := -1
var _progress := 0.0
var _outcome := ""
var _reveal_elapsed := 0.0
var _before_reveal := 0.0
var _props_transform := Transform2D.IDENTITY


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)


func present(round_index: int, progress: float, outcome: String) -> void:
	if _round != round_index or _outcome != outcome:
		_before_reveal = _progress
		_reveal_elapsed = 0.0
	_round = round_index
	_progress = clampf(progress, 0.0, 1.0)
	_outcome = outcome
	set_process(is_inside_tree() and not _outcome.is_empty() and _reveal_elapsed < 1.4)
	queue_redraw()


func countdown_anchor() -> Vector2:
	if _round < 0 or size.x <= 0.0:
		return Vector2.ZERO
	return _prop_transform_for_size() * COUNTDOWN_ANCHORS[_round]


func _process(delta: float) -> void:
	_reveal_elapsed += delta
	queue_redraw()
	if _reveal_elapsed >= 1.4:
		set_process(false)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var room_scale := size.x / CANVAS.x
	var view_height := size.y / room_scale
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * room_scale)
	_draw_room(view_height, _counter_height(view_height))

	_props_transform = _prop_transform_for_size()
	draw_set_transform_matrix(_props_transform)
	match _round:
		0, 1:
			_draw_sink_decision(_round == 0)
		2:
			_draw_cutting_decision()
		3, 4:
			_draw_temperature_decision(_round == 3)
		5:
			_draw_plate_decision()


func _counter_height(view_height: float) -> float:
	return COUNTER_Y + minf(maxf(0.0, view_height - CANVAS.y) * 0.50, 154.0)


func _prop_transform_for_size() -> Transform2D:
	var room_scale := size.x / CANVAS.x
	var view_height := size.y / room_scale
	var extra_height := maxf(0.0, view_height - CANVAS.y)
	var prop_zoom := lerpf(1.0, 1.07, clampf(extra_height / 280.0, 0.0, 1.0))
	var prop_origin := Vector2(CANVAS.x * (1.0 - prop_zoom) / 2.0, _counter_height(view_height) - COUNTER_Y * prop_zoom)
	return Transform2D(0.0, Vector2.ONE * room_scale * prop_zoom, 0.0, prop_origin * room_scale)


func _draw_room(view_height: float, counter_y: float) -> void:
	var wall := Rect2(0, 0, CANVAS.x, counter_y)
	var wall_source_height := wall.size.y * ROOM.get_width() / wall.size.x
	var wall_source := Rect2(0, WALL_TEXTURE_BOTTOM - wall_source_height, ROOM.get_width(), wall_source_height)
	draw_texture_rect_region(ROOM, wall, wall_source)

	var counter := Rect2(0, counter_y, CANVAS.x, maxf(0.0, view_height - counter_y))
	if counter.size.y <= 0.0:
		return
	var worktop_scale := minf(WORKTOP_SOURCE.size.x / counter.size.x, WORKTOP_SOURCE.size.y / counter.size.y)
	var worktop_crop := counter.size * worktop_scale
	var worktop_source := Rect2(WORKTOP_SOURCE.get_center() - worktop_crop / 2.0, worktop_crop)
	draw_texture_rect_region(WORKTOP, counter, worktop_source)
	draw_line(Vector2(0, counter_y + 1), Vector2(CANVAS.x, counter_y + 1), Color(0.34, 0.21, 0.12, 0.58), 2, true)


func _draw_sink_decision(apple: bool) -> void:
	var motion := _motion(apple)
	var item := SINK_ORIGIN.lerp(SINK_DESTINATION, motion)
	var tap := Vector2(353, 126)
	_shadow(Vector2(369, 323), 224.0)
	_box(Rect2(262, 162, 214, 164), Color("#a7b8af"), 37, Color("#4f6762"), 3)
	_box(Rect2(274, 173, 190, 140), Color("#4a6766"), 29, Color("#d0dbcd"), 3)
	_box(Rect2(283, 181, 172, 123), Color("#799c96"), 23)
	_box(Rect2(300, 193, 140, 99), Color("#8aaea6"), 18)
	draw_circle(Vector2(371, 268), 16, Color("#577775"), true, -1, true)
	draw_circle(Vector2(371, 268), 9, Color("#365655"), false, 2, true)
	var pipe := PackedVector2Array([
		Vector2(411, 181), Vector2(411, 116), Vector2(405, 99), Vector2(392, 90),
		Vector2(374, 90), Vector2(359, 99), Vector2(353, 116), tap,
	])
	draw_polyline(pipe, Color("#4d6863"), 21, true)
	draw_polyline(pipe, Color("#a5b9ac"), 14, true)
	draw_polyline(pipe, Color("#d4dfd0"), 4, true)
	_box(Rect2(340, 122, 26, 11), Color("#42635e"), 4)
	draw_line(Vector2(420, 151), Vector2(448, 147), Color("#c9d9cc"), 8, true)
	var water_running := motion >= 0.92
	if water_running:
		var water_end := Vector2(tap.x, 247)
		draw_line(tap + Vector2(0, 8), water_end, Color(0.69, 0.91, 0.91, 0.52), 16, true)
		draw_line(tap + Vector2(-3, 8), water_end + Vector2(-3, -2), WATER, 4, true)
	if apple or _outcome != "correct":
		_motion_marks(SINK_ORIGIN, SINK_DESTINATION, motion)
	_shadow(item + Vector2(0, 39), 104.0 if apple else 132.0)
	if apple:
		_cutout(APPLES, APPLE_CUT, APPLE_BOUNDS, Rect2(item - Vector2(49, 55), Vector2(98, 101)), Color.WHITE)
	else:
		_cutout(RAW_BOX, CHICKEN_CUT, CHICKEN_BOUNDS, Rect2(item - Vector2(73, 49), Vector2(149, 96)), Color.WHITE)
	if water_running:
		_water_spray(Vector2(352, 214), fposmod(_progress * 5.0 + _reveal_elapsed * 3.0, 1.0))
	if not apple and _outcome == "fail":
		_contamination(Vector2(355, 215), Vector2(440, 148), 0.16)
		_contamination(Vector2(352, 226), Vector2(261, 285), 0.16)


func _draw_cutting_decision() -> void:
	var motion := _motion(false)
	var knife := KNIFE_ORIGIN.lerp(KNIFE_DESTINATION, motion)
	var replacement := smoothstep(0.24, 0.68, _reveal_elapsed) if _outcome == "correct" else 0.0
	_shadow(Vector2(128, 330), 170)
	_shadow(Vector2(393, 330), 165)
	_prop(RAW_BOX, Vector2(128, 254), Vector2(162, 148))
	_prop(APPLES, Vector2(393, 246), Vector2(170, 148))
	if _outcome != "correct":
		_motion_marks(KNIFE_ORIGIN, KNIFE_DESTINATION, motion)
	_prop(KNIFE, knife, Vector2(119, 113))
	if replacement > 0.0:
		var clean_knife := Vector2(436, 148).lerp(Vector2(403, 191), replacement)
		_prop(KNIFE, clean_knife, Vector2(106, 98))
	if _outcome == "fail":
		_contamination(Vector2(136, 245), Vector2(335, 202))
		_contamination(Vector2(335, 202), Vector2(406, 251), 0.30)


func _draw_temperature_decision(check: bool) -> void:
	if not check:
		_draw_serving_temperature()
		return
	var motion := _motion(true)
	var approach := _measuring_thermometer_center(0.0)
	var ready := _measuring_thermometer_center(1.0)
	_shadow(Vector2(274, 330), 242)
	_prop(PAN, Vector2(300, 281), Vector2(300, 107))
	_draw_cooked(MEASURING_CHICKEN)
	_motion_marks(approach, ready, motion)
	_draw_thermometer(approach.lerp(ready, motion), MEASURING_ANGLE, "62°C" if motion >= 0.999 else "—")


func _measuring_thermometer_center(motion: float) -> Vector2:
	var target := MEASURING_CHICKEN + Vector2(2, -4)
	var reach := PROBE_TIP + (1.0 - motion) * 67.0
	return target - Vector2.RIGHT.rotated(MEASURING_ANGLE) * reach


func _draw_serving_temperature() -> void:
	var motion := _motion(false)
	var reheating := _outcome == "correct" and _reveal_elapsed >= 0.28
	var checking := smoothstep(0.49, 0.81, _reveal_elapsed) if reheating else 0.0
	var ready := PAN_CHICKEN + Vector2(2, -4) - Vector2.RIGHT.rotated(MEASURING_ANGLE) * PROBE_TIP
	var parked := Vector2(128, 132)
	_shadow(Vector2(223, 330), 223)
	_box(Rect2(106, 272, 231, 52), Color("#333732"), 13, Color("#202420"), 3)
	_draw_ellipse(Vector2(217, 292), Vector2(80, 19), Color("#8b4735") if reheating else Color("#494c46"))
	_prop(PAN, Vector2(223, 276), Vector2(233, 84))
	_prop(PLATE, SERVING_PLATE + Vector2(0, 11), Vector2(206, 111))
	if _outcome != "correct":
		_motion_marks(PAN_CHICKEN, SERVING_PLATE, motion)
	_draw_cooked(PAN_CHICKEN.lerp(SERVING_PLATE, motion))
	if reheating:
		_draw_steam(PAN_CHICKEN)
	_draw_thermometer(parked.lerp(ready, checking), MEASURING_ANGLE * checking, "74°C" if checking >= 0.999 else "62°C")


func _draw_plate_decision() -> void:
	var motion := _motion(false)
	var cooked := CLEAN_PLATE.lerp(RAW_PLATE, motion)
	var dirty_plate := RAW_PLATE
	if _outcome == "correct":
		dirty_plate = RAW_PLATE.lerp(Vector2(397, 200), smoothstep(0.10, 0.57, _reveal_elapsed))
	_shadow(dirty_plate + Vector2(0, 55), 193)
	_prop(RAW_BOX, Vector2(425, 145), Vector2(119, 110))
	_prop(PLATE, CLEAN_PLATE + Vector2(0, 14), Vector2(202, 108))
	_prop(PLATE, dirty_plate + Vector2(0, 14), Vector2(202, 108))
	_draw_germ(dirty_plate + Vector2(-6, 13), 31, -0.16)
	_draw_germ(dirty_plate + Vector2(24, 26), 36, 0.12)
	_draw_germ(dirty_plate + Vector2(55, 13), 28, 0.23)
	if _outcome != "correct":
		_motion_marks(CLEAN_PLATE, RAW_PLATE, motion)
	_draw_cooked(cooked)
	if _outcome == "fail":
		_contamination(RAW_PLATE + Vector2(21, 26), cooked - Vector2(22, 15))


func _draw_cooked(center: Vector2) -> void:
	_cutout(RAW_BOX, CHICKEN_CUT, CHICKEN_BOUNDS, Rect2(center - Vector2(78, 47), Vector2(156, 100)), Color("#c88c50"))
	for index in range(4):
		var offset := Vector2(15 * index - 31, -2 * index)
		draw_line(center + offset + Vector2(-5, -14), center + offset + Vector2(5, 8), Color(0.42, 0.18, 0.08, 0.67), 4, true)
		draw_circle(center + offset + Vector2(-5, -14), 2, Color(0.42, 0.18, 0.08, 0.67), true, -1, true)


func _draw_thermometer(center: Vector2, angle: float, reading: String) -> void:
	draw_set_transform_matrix(_props_transform * Transform2D(angle, center))
	var base := Vector2(THERMOMETER_SIZE.x * 0.5 - 3.0, 0)
	var tip := Vector2(PROBE_TIP, 0)
	draw_colored_polygon(PackedVector2Array([base + Vector2(0, -3.0), tip - Vector2(7, 2), tip, tip + Vector2(-7, 2), base + Vector2(0, 3.0)]), Color("#526164"))
	draw_line(base - Vector2(0, 1), tip - Vector2(4, 1), Color("#e1e7e4"), 2, true)
	_prop(THERMOMETER, Vector2.ZERO, THERMOMETER_SIZE)
	var font := ThemeDB.fallback_font
	var reading_size := font.get_string_size(reading, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18)
	draw_string(font, Vector2(13.0 - 0.5 * reading_size.x, 6.0), reading, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 18, Color("#14221b"))
	draw_set_transform_matrix(_props_transform)


func _draw_steam(center: Vector2) -> void:
	for index in range(3):
		var rise := fposmod((_reveal_elapsed - 0.28) * 1.45 + float(index) * 0.23, 1.0)
		var start := center + Vector2(22.0 + float(index) * 15.0, -28.0 - rise * 61.0)
		var curl := PackedVector2Array([start, start + Vector2(-6, -9), start + Vector2(-2, -19), start + Vector2(6, -27)])
		var alpha := sin(rise * PI) * 0.72
		draw_polyline(curl, Color(0.33, 0.31, 0.27, alpha * 0.48), 8, true)
		draw_polyline(curl, Color(1.0, 0.98, 0.88, alpha), 5, true)


func _motion(safe_action: bool) -> float:
	var approach := 0.83 * smoothstep(0.0, 1.0, _progress)
	if _outcome.is_empty():
		return approach
	var start := 0.83 * smoothstep(0.0, 1.0, _before_reveal)
	var allow_action := (_outcome == "correct") == safe_action
	var target := 1.0 if allow_action else 0.0
	return lerpf(start, target, smoothstep(0.0, 0.36, _reveal_elapsed))


func _motion_marks(start: Vector2, finish: Vector2, motion: float) -> void:
	var direction := start.direction_to(finish)
	var side := direction.orthogonal()
	for portion: float in [0.36, 0.62, 0.88]:
		if portion > motion:
			var tip := start.lerp(finish, portion)
			var heel := tip - direction * 10.0
			var arrow := PackedVector2Array([heel + side * 6.0, tip, heel - side * 6.0])
			draw_polyline(arrow, Color(0.28, 0.22, 0.17, 0.50), 5.0, true)
			draw_polyline(arrow, Color(1.0, 0.97, 0.84, 0.84), 2.0, true)


func _water_spray(center: Vector2, phase: float) -> void:
	for index in range(7):
		var distance := fposmod(phase + float(index) * 0.17, 1.0)
		var velocity := Vector2(float(index - 3) * 15.0, -10.0 - (index % 3) * 19.0)
		var drop := center + velocity * distance
		draw_line(drop, drop + velocity.normalized() * 7.0, Color(WATER, 1.0 - distance), 2.2, true)


func _contamination(start: Vector2, finish: Vector2, delay: float = 0.0) -> void:
	var direction := start.direction_to(finish)
	for index in range(GERM_OFFSETS.size()):
		var fraction := clampf((_reveal_elapsed - delay - 0.16 - index * 0.095) / 0.65, 0.0, 1.0)
		if fraction > 0.0:
			var spread: Vector2 = GERM_OFFSETS[index]
			var spread_in_path := direction * spread.x + direction.orthogonal() * spread.y
			var point := start.lerp(finish, fraction) + spread_in_path * lerpf(0.6, 1.0, fraction)
			point.y -= sin(fraction * PI) * (21.0 + index * 7.0)
			var width := (53.0 - index * 8.0) * lerpf(0.72, 1.0, smoothstep(0.0, 0.35, fraction))
			var rotation := sin(fraction * TAU + index * 1.7) * 0.20
			_draw_germ(point, width, rotation)


func _draw_germ(center: Vector2, width: float, rotation: float) -> void:
	var half := GERM.get_size() * (width / (2.0 * GERM.get_width()))
	var corners := PackedVector2Array([
		-half, Vector2(half.x, -half.y), half, Vector2(-half.x, half.y),
	])
	for index in range(corners.size()):
		corners[index] = center + corners[index].rotated(rotation)
	draw_polygon(corners, PackedColorArray([Color.WHITE]), PackedVector2Array([
		Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN,
	]), GERM)


func _prop(texture: Texture2D, center: Vector2, dimensions: Vector2) -> void:
	draw_texture_rect(texture, Rect2(center - dimensions / 2.0, dimensions), false)


func _cutout(texture: Texture2D, outline: Array, source: Rect2, target: Rect2, tint: Color) -> void:
	var vertices := PackedVector2Array()
	var uv := PackedVector2Array()
	for corner: Vector2 in outline:
		vertices.append(target.position + (corner - source.position) / source.size * target.size)
		uv.append(corner / texture.get_size())
	draw_polygon(vertices, PackedColorArray([tint]), uv, texture)


func _shadow(center: Vector2, width: float) -> void:
	_draw_ellipse(center, Vector2(width * 0.49, 13), Color(0.30, 0.15, 0.06, 0.14))
	_draw_ellipse(center, Vector2(width * 0.43, 8), Color(0.30, 0.15, 0.06, 0.16))


func _draw_ellipse(center: Vector2, radius: Vector2, color: Color) -> void:
	var points := PackedVector2Array()
	for index in range(32):
		var angle := TAU * float(index) / 32.0
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, color)


func _box(rect: Rect2, fill: Color, radius: int, border: Color = Color.TRANSPARENT, width: int = 0) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	draw_style_box(style, rect)
