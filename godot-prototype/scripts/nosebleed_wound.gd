extends Control

signal finished
signal correction_requested(reason: String)

enum Phase { WIPE, RINSE, DRESS, DONE }

const UI = preload("res://scripts/nosebleed_ui.gd")
const DESIGN := UI.DESIGN
const CARD := Rect2(22, 119, 532, 857)
const PHOTO := Rect2(40, 270, 496, 330.667)
const TRAY := Rect2(40, 659, 496, 212)
const TRAY_SURFACE := Rect2(48, 713, 480, 132)
const NEXT := Rect2(58, 893, 460, 57)
const PROGRESS := Rect2(80, 922, 416, 8)
const SITE_BADGE := Rect2(442, 151, 84, 36)
const ASSETS := UI.ASSETS
const ART_NAMES := [
	"wound-card", "wound-photo-frame", "wound-tray-base",
	"step-active", "step-idle", "tool-active", "tool-idle", "site-badge",
	"check", "progress-track", "progress-fill", "focus-corners", "abrasion",
	"dirt", "water-drop", "cursor-halo",
]
const INK := UI.INK
const SECONDARY := UI.MUTED
const ACCENT := Color("17745e")
const DIRT_TINT := Color("765535")
const NO_POINTER := -2
const MOUSE_POINTER := -1
const RINSE_SECONDS := 1.25
const DRY_SECONDS := 0.95
const WIPE_RADIUS := 23.0
const DRESS_RADIUS := 47.0
const TOOL_NAMES := ["无菌湿巾", "清水", "无菌敷料"]
const STEPS := ["擦净周围", "冲洗吸干", "覆盖伤口"]
const TOOL_CORRECTIONS := ["wipe", "rinse", "cover"]
const DIRT_OFFSETS := [
	Vector2(-57, -20), Vector2(-39, 31), Vector2(13, 53),
	Vector2(50, 21), Vector2(51, -27), Vector2(6, -52)
]

var _site := "knee"
var _site_label := "膝盖"
var _photo: Texture2D
var _tray_art: Texture2D
var _focus := Vector2(0.5, 0.5)
var _wound := PHOTO.get_center()
var _photo_bounds := PHOTO
var _art: Dictionary[String, Texture2D] = {}
var _tool_art: Array[Texture2D] = []
var _phase := Phase.WIPE
var _soil := PackedFloat32Array()
var _selected := -1
var _pointer := NO_POINTER
var _cursor := Vector2.ZERO
var _rinsed := 0.0
var _dry_left := 0.0
var _appearance := 1.0
var _feedback := ""
var _feedback_left := 0.0
var _effect_time := 0.0
var _reduced_motion := false
var _interaction_paused := false
var _design_scale := 1.0
var _origin := Vector2.ZERO
var _buttons: Control
var _next_button: Button


func setup(site: String, reduced_motion := false, focus := Vector2(0.5, 0.5)) -> void:
	_site = site
	_site_label = "手肘" if site == "elbow" else "膝盖"
	_reduced_motion = reduced_motion
	_focus = focus
	_photo = _load_texture(ASSETS + site + ".webp")
	_phase = Phase.WIPE
	_soil.resize(DIRT_OFFSETS.size())
	_soil.fill(0.0)
	_selected = -1
	_pointer = NO_POINTER
	_rinsed = 0.0
	_dry_left = 0.0
	_feedback_left = 0.0
	_effect_time = 0.0
	_appearance = 1.0 if reduced_motion else 0.0
	_interaction_paused = false
	_fit_photo()
	_refresh_controls()
	show()
	queue_redraw()


func set_interaction_paused(paused: bool) -> void:
	_interaction_paused = paused
	if paused:
		_pointer = NO_POINTER
	_refresh_controls()
	queue_redraw()


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_STOP
	for art_name: String in ART_NAMES:
		_art[art_name] = UI.ui_texture(art_name)
	_tray_art = _load_texture(ASSETS + "tray.webp")
	_tool_art.assign([
		_load_texture(ASSETS + "tool-wipe.webp"),
		_load_texture(ASSETS + "tool-water.webp"),
		_load_texture(ASSETS + "tool-dressing.webp"),
	])
	_buttons = Control.new()
	_buttons.name = "Actions"
	_buttons.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_buttons)
	_next_button = UI.button(_buttons, NEXT, "", _continue, true)
	_next_button.name = "FinishWoundCare"
	resized.connect(_layout)
	visibility_changed.connect(_cancel_pointer)
	_layout()
	_refresh_controls()


func _layout() -> void:
	_design_scale = maxf(0.01, minf(size.x / DESIGN.x, size.y / DESIGN.y))
	_origin = (size - DESIGN * _design_scale) * 0.5
	_buttons.position = _origin
	_buttons.scale = Vector2.ONE * _design_scale
	queue_redraw()


func _has_point(point: Vector2) -> bool:
	return _to_design(point).y >= 108.0


func _to_design(point: Vector2) -> Vector2:
	return (point - _origin) / _design_scale


func _load_texture(path: String) -> Texture2D:
	return load(path) as Texture2D


func _fit_photo() -> void:
	var image_size := _photo.get_size() if _photo != null else PHOTO.size
	var ratio := minf(PHOTO.size.x / image_size.x, PHOTO.size.y / image_size.y)
	var fitted_size := image_size * ratio
	_photo_bounds = Rect2(PHOTO.get_center() - fitted_size * 0.5, fitted_size)
	_wound = _photo_bounds.position + _photo_bounds.size * _focus


func _refresh_controls() -> void:
	if _next_button == null:
		return
	_next_button.text = "查看手肘" if _site == "knee" else "完成护理"
	_next_button.visible = _phase == Phase.DONE
	_next_button.disabled = _interaction_paused


func _continue() -> void:
	if _phase == Phase.DONE and not _interaction_paused and is_visible_in_tree():
		_next_button.disabled = true
		finished.emit()


func _cancel_pointer() -> void:
	if not is_visible_in_tree():
		_pointer = NO_POINTER
		queue_redraw()


func _process(delta: float) -> void:
	if _interaction_paused or not is_visible_in_tree():
		return
	var animate := _appearance < 1.0
	_appearance = minf(1.0, _appearance + delta * 3.4)
	if _feedback_left > 0.0:
		_feedback_left = maxf(0.0, _feedback_left - delta)
		animate = true
	if _phase == Phase.RINSE:
		if _dry_left > 0.0:
			_dry_left = maxf(0.0, _dry_left - delta)
			if _dry_left == 0.0:
				_advance(Phase.DRESS)
			animate = true
		elif _pointer != NO_POINTER and _cursor.distance_to(_wound) <= DRESS_RADIUS + 8.0:
			_rinsed = minf(1.0, _rinsed + delta / RINSE_SECONDS)
			if _rinsed >= 1.0:
				_dry_left = DRY_SECONDS
				_pointer = NO_POINTER
				_selected = -1
			animate = true
	if animate:
		_effect_time += delta
		queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if _interaction_paused or _phase == Phase.DONE or _dry_left > 0.0:
		return
	if event is InputEventScreenTouch:
		if event.pressed:
			_start_pointer(event.index, _to_design(event.position))
		else:
			_end_pointer(event.index, _to_design(event.position), event.canceled)
		accept_event()
	elif event is InputEventScreenDrag:
		_move_pointer(event.index, _to_design(event.position))
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_start_pointer(MOUSE_POINTER, _to_design(event.position))
		else:
			_end_pointer(MOUSE_POINTER, _to_design(event.position), false)
		accept_event()
	elif event is InputEventMouseMotion:
		_move_pointer(MOUSE_POINTER, _to_design(event.position))


func _start_pointer(id: int, point: Vector2) -> void:
	if _pointer != NO_POINTER:
		return
	for tool in range(TOOL_NAMES.size()):
		if _tool_box(tool).has_point(point):
			if tool == _phase:
				_selected = tool
				_feedback_left = 0.0
				_pointer = id
				_cursor = point
			else:
				_feedback = "这一步要用%s。" % TOOL_NAMES[_phase]
				_feedback_left = 1.9
				correction_requested.emit(TOOL_CORRECTIONS[_phase])
			queue_redraw()
			return
	if _selected == _phase and PHOTO.has_point(point):
		_pointer = id
		_cursor = point
		queue_redraw()


func _move_pointer(id: int, point: Vector2) -> void:
	if id != _pointer:
		return
	if _phase == Phase.WIPE:
		_wipe(_cursor, point)
	_cursor = point
	queue_redraw()


func _end_pointer(id: int, point: Vector2, canceled: bool) -> void:
	if id != _pointer:
		return
	_pointer = NO_POINTER
	if not canceled and _phase == Phase.DRESS:
		if point.distance_to(_wound) <= DRESS_RADIUS:
			_advance(Phase.DONE)
		elif PHOTO.has_point(point):
			_feedback = "把敷料放到擦伤上，盖住伤口。"
			_feedback_left = 1.9
			correction_requested.emit("place")
	queue_redraw()


func _wipe(from: Vector2, to: Vector2) -> void:
	var movement := to - from
	if movement.length_squared() < 1.0:
		return
	for i in range(_soil.size()):
		if _soil[i] >= 1.0:
			continue
		var spot: Vector2 = _wound + DIRT_OFFSETS[i]
		var outward := (spot - _wound).normalized()
		var sweep := Geometry2D.get_closest_point_to_segment(spot, from, to)
		if sweep.distance_to(spot) <= WIPE_RADIUS:
			# A short outward sweep clears the visible specks, one patch at a time.
			_soil[i] = minf(1.0, _soil[i] + maxf(0.0, movement.dot(outward)) / 17.0)
	if _wipe_progress() >= 1.0:
		_advance(Phase.RINSE)


func _wipe_progress() -> float:
	var swept := 0.0
	for spot in _soil:
		swept += spot
	return swept / maxf(1.0, _soil.size())


func _advance(phase: Phase) -> void:
	_phase = phase
	_selected = -1
	_pointer = NO_POINTER
	_feedback_left = 0.0
	_refresh_controls()
	queue_redraw()


func _tool_box(tool: int) -> Rect2:
	return Rect2(54 + tool * 158, 707, 152, 150)


func _instruction() -> String:
	if _feedback_left > 0.0:
		return _feedback
	match _phase:
		Phase.WIPE:
			return "拖动无菌湿巾，从伤口边缘往外擦掉浮尘。"
		Phase.RINSE:
			if _dry_left > 0.0:
				return "冲洗完成，正在用干净纱布轻轻按干。"
			return "把清水拖到伤口上，停留片刻进行冲洗。"
		Phase.DRESS:
			return "把无菌敷料拖到擦伤处，松手覆盖伤口。"
	return "%s已经处理好了。" % _site_label


func _draw() -> void:
	if not is_node_ready():
		return
	draw_set_transform(_origin, 0.0, Vector2.ONE * _design_scale)
	_draw_art("wound-card", CARD)
	_text(Rect2(45, 145, 337, 48), "%s擦伤" % _site_label, 35, INK)
	_draw_art("site-badge", SITE_BADGE)
	_text(SITE_BADGE, "2 / 2" if _site == "elbow" else "1 / 2", 20, ACCENT, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_steps()
	_draw_closeup()
	_text(Rect2(44, 612, 488, 41), _instruction(), 21, ACCENT if _phase == Phase.DONE else INK, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_tray()
	if _phase == Phase.WIPE or _phase == Phase.RINSE:
		_draw_progress()
	if _pointer != NO_POINTER and _selected >= 0:
		var tool_position := _cursor
		if _phase == Phase.RINSE and _cursor.distance_to(_wound) <= DRESS_RADIUS + 8.0:
			tool_position += Vector2(38, -39)
		_draw_sprite(_art["cursor-halo"], tool_position, 60.0)
		_draw_sprite(_tool_art[_selected], tool_position, 58.0)


func _draw_steps() -> void:
	for i in range(STEPS.size()):
		var active := i == _phase
		var box := Rect2(43 + i * 166, 207, 160, 45)
		_draw_art("step-active" if active else "step-idle", box)
		var badge := box.position + Vector2(23, 22.5)
		if i < _phase:
			_draw_sprite(_art["check"], badge, 24.0)
		else:
			_text(Rect2(badge - Vector2(12, 12), Vector2(24, 24)), str(i + 1), 16, INK, HORIZONTAL_ALIGNMENT_CENTER)
		_text(Rect2(box.position + Vector2(42, 0), Vector2(116, 45)), STEPS[i], 19, ACCENT if active else INK)


func _draw_closeup() -> void:
	if _photo != null:
		_draw_focus_photo()
	_draw_art("wound-photo-frame", PHOTO.grow(3.0))
	var progress := smoothstep(0.0, 1.0, _appearance)
	_draw_art("focus-corners", Rect2(_wound - Vector2(87, 76), Vector2(174, 152)), 0.85 * progress)
	if _phase == Phase.DONE:
		_draw_sprite(_tool_art[Phase.DRESS], _wound, 84.0)
		return
	var abrasion_angle := deg_to_rad(-16.0 if _site == "knee" else 22.0)
	_draw_sprite(_art["abrasion"], _wound, 56.0, progress, abrasion_angle)
	for i in range(_soil.size()):
		if _soil[i] < 1.0:
			var center: Vector2 = _wound + DIRT_OFFSETS[i]
			_draw_sprite(_art["dirt"], center, 37.0, (1.0 - _soil[i]) * progress, i * 0.91, DIRT_TINT)
	if _dry_left > 0.0:
		var dab := Vector2.ZERO if _reduced_motion else Vector2(6 * sin(_effect_time * 10), -5)
		_draw_sprite(_tool_art[Phase.WIPE], _wound + dab, 62.0)
	elif _phase == Phase.RINSE and _pointer != NO_POINTER and _cursor.distance_to(_wound) <= DRESS_RADIUS + 8.0:
		_draw_water()


func _draw_focus_photo() -> void:
	var zoom := lerpf(1.0, 1.055, smoothstep(0.0, 1.0, _appearance))
	var source_size := _photo.get_size() / zoom
	var source_center := _photo.get_size() * _focus
	var source_origin := (source_center - source_size * _focus).clamp(Vector2.ZERO, _photo.get_size() - source_size)
	draw_texture_rect_region(_photo, _photo_bounds, Rect2(source_origin, source_size))


func _draw_water() -> void:
	for i in range(8):
		var offset := i / 8.0
		var progress := offset if _reduced_motion else fposmod(_effect_time * 2.3 + offset, 1.0)
		var drop := _wound + Vector2((i - 4) * 5 + 5 * (i % 3 - 1), -31.0 + progress * 63.0)
		_draw_sprite(_art["water-drop"], drop, 13.0, 0.78, 0.19)


func _draw_tray() -> void:
	_draw_art("wound-tray-base", TRAY)
	if _tray_art != null:
		var art_size := _tray_art.get_size()
		var scale_to_fit := minf(TRAY_SURFACE.size.x / art_size.x, TRAY_SURFACE.size.y / art_size.y)
		var fitted := art_size * scale_to_fit
		draw_texture_rect(_tray_art, Rect2(TRAY_SURFACE.get_center() - fitted * 0.5, fitted), false)
	_text(Rect2(55, 667, 466, 31), "医疗用具盘", 20, INK, HORIZONTAL_ALIGNMENT_CENTER)
	for i in range(TOOL_NAMES.size()):
		var box := _tool_box(i)
		var active := i == _phase
		var opacity := 0.74 if active else 0.50
		if _selected == i:
			opacity = 0.63
		_draw_art("tool-active" if active else "tool-idle", box, opacity)
		_draw_sprite(_tool_art[i], box.get_center() - Vector2(0, 28), 79.0)
		var label := Rect2(box.position + Vector2(8, 104), Vector2(box.size.x - 16, 35))
		_text(label, TOOL_NAMES[i], 19, INK, HORIZONTAL_ALIGNMENT_CENTER)
		if i < _phase:
			var badge := box.position + Vector2(box.size.x - 19, 19)
			_draw_sprite(_art["check"], badge, 24.0)


func _draw_progress() -> void:
	var progress := _wipe_progress() if _phase == Phase.WIPE else _rinsed
	var caption := "已擦净 %d%%" % floori(progress * 100.0) if _phase == Phase.WIPE else "冲洗 %d%%" % floori(progress * 100.0)
	if _dry_left > 0.0:
		caption = "纱布吸干中"
	_text(Rect2(56, 878, 464, 34), caption, 20, SECONDARY, HORIZONTAL_ALIGNMENT_CENTER)
	_draw_art("progress-track", PROGRESS)
	var fill := _art["progress-fill"]
	if fill == null or progress <= 0.0:
		return
	var source := fill.get_size()
	source.x *= progress
	var target := PROGRESS
	target.size.x *= progress
	draw_texture_rect_region(fill, target, Rect2(Vector2.ZERO, source))


func _draw_art(art_name: String, area: Rect2, opacity := 1.0) -> void:
	var texture := _art[art_name]
	if texture != null:
		draw_texture_rect(texture, area, false, Color(1, 1, 1, opacity))


func _draw_sprite(texture: Texture2D, center: Vector2, extent: float,
		opacity := 1.0, angle := 0.0, tint := Color.WHITE) -> void:
	if texture == null:
		return
	var art_size := texture.get_size()
	var fitted := art_size * (extent / maxf(art_size.x, art_size.y))
	draw_set_transform(_origin + center * _design_scale, angle, Vector2.ONE * _design_scale)
	tint.a *= opacity
	draw_texture_rect(texture, Rect2(-fitted * 0.5, fitted), false, tint)
	draw_set_transform(_origin, 0.0, Vector2.ONE * _design_scale)


func _text(box: Rect2, value: String, font_size: int, ink: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := get_theme_default_font()
	var baseline := box.position.y + (box.size.y - font.get_height(font_size)) / 2.0 + font.get_ascent(font_size)
	draw_string(font, Vector2(box.position.x, baseline), value, align, box.size.x, font_size, ink)
