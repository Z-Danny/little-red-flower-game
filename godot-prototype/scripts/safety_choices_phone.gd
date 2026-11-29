extends Control

const INK := Color("17263a")
const SECONDARY := Color("43536a")
const ACCENT := Color("164c95")
const FOCUS := Color("3575c8")
const GLASS := Color("f1f5fb")

func _ready() -> void:
	resized.connect(queue_redraw)

func _draw() -> void:
	var body := Rect2(Vector2.ZERO, size)
	var rim := panel(Color("383e48"), 48, Color("888e97"))
	rim.border_width_bottom = 2
	rim.shadow_color = Color(0.02, 0.04, 0.08, 0.66)
	rim.shadow_size = 18
	rim.shadow_offset = Vector2(1.0, 9.0)
	draw_style_box(rim, body)
	draw_style_box(panel(Color("16191f"), 45, Color("5c626e")), body.grow(-3))
	draw_style_box(panel(Color("07090d"), 42), body.grow(-7))
	draw_style_box(panel(GLASS, 34), body.grow(-15))
	draw_style_box(panel(Color("626873"), 2), Rect2(-3, 135, 4, 45))
	draw_style_box(panel(Color("626873"), 2), Rect2(-3, 194, 4, 60))
	draw_style_box(panel(Color("626873"), 2), Rect2(size.x - 1, 164, 4, 67))

	var lens := Vector2(size.x * 0.5, 35)
	draw_circle(lens, 8, Color("151b26"), true, -1, true)
	draw_circle(lens + Vector2(1, -1), 3, Color("354660"), true, -1, true)
	draw_string(get_theme_default_font(), Vector2(38, 42), "9:41", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, INK)
	_draw_status_icons(Vector2(size.x - 99, 30))
	draw_style_box(panel(Color("69778a"), 3), Rect2(size.x * 0.5 - 48, size.y - 30, 96, 6))

func _draw_status_icons(origin: Vector2) -> void:
	for index in range(4):
		var height := 4.0 + index * 3.0
		draw_rect(Rect2(origin + Vector2(index * 5.0, 13.0 - height), Vector2(3, height)), INK)
	var wifi := origin + Vector2(34, 13)
	draw_arc(wifi, 6, PI * 1.23, PI * 1.77, 8, INK, 1.6, true)
	draw_arc(wifi, 11, PI * 1.23, PI * 1.77, 10, INK, 1.6, true)
	draw_circle(wifi, 1.5, INK, true, -1, true)
	draw_style_box(panel(Color.TRANSPARENT, 3, INK), Rect2(origin + Vector2(51, 0), Vector2(23, 13)))
	draw_style_box(panel(INK, 1), Rect2(origin + Vector2(54, 3), Vector2(14, 7)))
	draw_rect(Rect2(origin + Vector2(75, 4), Vector2(2, 5)), INK)

static func panel(fill: Color, radius: int, edge: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.border_color = edge
	style.set_border_width_all(1)
	return style

static func inset(style: StyleBoxFlat, horizontal: float, vertical: float) -> StyleBoxFlat:
	style.content_margin_left = horizontal
	style.content_margin_right = horizontal
	style.content_margin_top = vertical
	style.content_margin_bottom = vertical
	return style

static func style_button(button: Button, action: bool, marked: bool) -> void:
	var fill := Color("ffffff")
	var border := Color("c9d6e7")
	var ink := INK
	if action:
		fill = ACCENT
		border = ACCENT
		ink = Color.WHITE
	elif marked:
		fill = Color("def1e9")
		border = Color("71ae94")
		ink = Color("18573f")

	button.add_theme_stylebox_override("normal", inset(panel(fill, 17, border), 17, 8))
	button.add_theme_stylebox_override("hover", inset(panel(fill.lerp(FOCUS, 0.08), 17, border), 17, 8))
	var pressed := inset(panel(fill.lerp(INK, 0.12), 17, border), 17, 8)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	button.add_theme_stylebox_override("disabled", inset(panel(Color("e4eaf1"), 17, border), 17, 8))
	var focus := panel(Color.TRANSPARENT, 17, FOCUS)
	focus.draw_center = false
	focus.set_border_width_all(2)
	button.add_theme_stylebox_override("focus", focus)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	button.add_theme_color_override("font_disabled_color", SECONDARY)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
