extends RefCounted

const DESIGN := Vector2(576, 1024)
const INK := Color("173a33")
const CREAM := Color("fff3cc")
const GOLD_INK := Color("382615")
const MUTED := Color("49655b")
const ASSETS := "res://assets/scene_actions/first_aid_nosebleed/"
const UI_ART := ASSETS + "ui/"

static func layer(parent: Control) -> Control:
	var control := Control.new()
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return control

static func canvas(parent: Control) -> Control:
	var control := Control.new()
	control.name = "Canvas"
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(control)
	control.size = DESIGN
	parent.resized.connect(fit.bind(parent, control))
	fit(parent, control)
	return control

static func fit(parent: Control, control: Control) -> void:
	var ratio := minf(parent.size.x / DESIGN.x, parent.size.y / DESIGN.y)
	control.position = (parent.size - DESIGN * ratio) * 0.5
	control.scale = Vector2.ONE * ratio

static func place(parent: Control, child: Control, box: Rect2) -> void:
	parent.add_child(child)
	child.position = box.position
	child.size = box.size

static func ui_texture(asset: String) -> Texture2D:
	return load(UI_ART + asset + ".webp") as Texture2D

static func texture_style(asset: String, margin: int, tint := Color.WHITE) -> StyleBoxTexture:
	var box := StyleBoxTexture.new()
	box.texture = ui_texture(asset)
	box.modulate_color = tint
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		box.set_texture_margin(side, margin)
		box.set_content_margin(side, 0.0)
	box.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	box.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	return box

static func panel(parent: Control, box: Rect2, art: String) -> Control:
	var control := Control.new()
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	place(parent, control, box)
	var backdrop := image(control, Rect2(), UI_ART + art + ".webp")
	backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return control

static func caption(parent: Control, box: Rect2, copy: String, pixels: int,
		color: Color = INK, wrap: bool = false) -> Label:
	var control := Label.new()
	control.text = copy
	control.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	control.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	control.add_theme_font_size_override("font_size", pixels)
	control.add_theme_color_override("font_color", color)
	if wrap:
		control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	place(parent, control, box)
	return control

static func button(parent: Control, box: Rect2, copy: String, action: Callable,
		primary: bool = false) -> Button:
	var control := Button.new()
	control.text = copy
	button_skin(control, primary)
	place(parent, control, box)
	control.pressed.connect(action)
	return control

static func button_skin(control: Button, primary: bool, pixels: int = 24) -> void:
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	control.add_theme_font_size_override("font_size", pixels)
	var art := "button-primary" if primary else "button-secondary"
	var fg := GOLD_INK if primary else CREAM
	var normal := texture_style(art, 20)
	control.add_theme_stylebox_override("normal", normal)
	control.add_theme_stylebox_override("hover", texture_style(art, 20, Color(1.08, 1.08, 1.08)))
	control.add_theme_stylebox_override("pressed", texture_style(art, 20, Color("cddcce")))
	control.add_theme_stylebox_override("disabled", texture_style(art, 20, Color("a9b9ae")))
	control.add_theme_stylebox_override("focus", focus_style())
	for state in ["", "_hover", "_pressed", "_focus", "_hover_pressed", "_disabled"]:
		control.add_theme_color_override("font%s_color" % state, fg)

static func focus_style() -> StyleBoxTexture:
	var box := texture_style("focus-outline", 14)
	box.set_texture_margin(SIDE_LEFT, 28)
	box.set_texture_margin(SIDE_RIGHT, 28)
	return box

static func icon_button(parent: Control, box: Rect2, icon: Texture2D, title: String,
		action: Callable) -> Button:
	var control := Button.new()
	control.accessibility_name = title
	control.tooltip_text = title
	control.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		control.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	control.add_theme_stylebox_override("focus", focus_style())
	control.icon = icon
	control.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	control.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
	control.expand_icon = true
	control.add_theme_constant_override("icon_max_width", 50)
	control.add_theme_color_override("icon_hover_color", Color(1.1, 1.08, 1.02))
	control.add_theme_color_override("icon_pressed_color", Color("e3cab0"))
	place(parent, control, box)
	control.pressed.connect(action)
	return control

static func image(parent: Control, box: Rect2, path: String) -> TextureRect:
	var control := TextureRect.new()
	control.name = "Art"
	control.set_meta(&"page_layout_selectable", true)
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	control.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	control.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if ResourceLoader.exists(path, "Texture2D"):
		control.texture = load(path) as Texture2D
	place(parent, control, box)
	return control

static func shade(parent: Control) -> Control:
	var cover := layer(parent)
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	var backdrop := image(cover, Rect2(), UI_ART + "shade.webp")
	backdrop.modulate.a = 0.73
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return cover

static func cycle_focus(buttons: Array[Button]) -> void:
	for i in buttons.size():
		var button := buttons[i]
		button.focus_next = button.get_path_to(buttons[(i + 1) % buttons.size()])
		button.focus_previous = button.get_path_to(buttons[posmod(i - 1, buttons.size())])
