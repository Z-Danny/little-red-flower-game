extends Control

signal back_requested
signal play_requested
signal catalog_requested
signal site_requested(site_id: String)

const UPGRADE_ARROW = preload("res://assets/island_construction/upgrade-arrow.png")
const Construction = preload("res://scripts/island_construction.gd")
const Seeds = preload("res://scripts/journey_seeds.gd")
const WalletIdleMotion = preload("res://scripts/wallet_idle_motion.gd")
const WEB_SHORT_VIBRATION := """
(() => {
	if (typeof wx !== 'undefined' && typeof wx.vibrateShort === 'function') {
		try {
			wx.vibrateShort({});
			return;
		} catch {}
	}
	if (typeof navigator !== 'undefined' && typeof navigator.vibrate === 'function') {
		navigator.vibrate(28);
	}
})()
"""

# Each facility's center and width are authored against the cutaway background.
const SITES := {
	"home": Vector3(0.152, 0.239, 0.062),
	"fire_blanket": Vector3(0.421, 0.226, 0.082),
	"smoke_alarm": Vector3(0.894, 0.168, 0.078),
	"bath_mat": Vector3(0.833, 0.483, 0.145),
	"exit_light": Vector3(0.264, 0.607, 0.106),
	"campus": Vector3(0.739, 0.624, 0.170),
	"plaza": Vector3(0.745, 0.755, 0.218),
}

@export var facility_style: StyleBoxFlat

var _sites: Dictionary[String, Control] = {}
var _feedback_tweens: Dictionary[String, Tween] = {}
var _shortage_hint: Tween
var _transforming := false

func _ready() -> void:
	%Catalog.button_down.connect(func() -> void: %Catalog.modulate = Color("dcc6ac"))
	%Catalog.button_up.connect(func() -> void: %Catalog.modulate = Color.WHITE)
	_style_button(%Play, Color("f78313"), Color("ffc65c"), Color.WHITE, 38)
	%Play.add_theme_color_override("font_outline_color", Color("a84313"))
	%Play.add_theme_constant_override("outline_size", 3)
	%Back.pressed.connect(back_requested.emit)
	%Play.pressed.connect(play_requested.emit)
	%Catalog.pressed.connect(func() -> void:
		if not _transforming:
			catalog_requested.emit()
	)
	for id: String in SITES:
		var site := Control.new()
		site.name = id
		site.mouse_filter = MOUSE_FILTER_IGNORE
		%Sites.add_child(site)
		_sites[id] = site

		var art := TextureRect.new()
		art.name = "Building"
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		art.mouse_filter = MOUSE_FILTER_IGNORE
		site.add_child(art)

		var sign := Panel.new()
		sign.name = "Sign"
		sign.mouse_filter = MOUSE_FILTER_IGNORE
		sign.add_theme_stylebox_override("panel", facility_style)
		site.add_child(sign)
		sign.draw.connect(_draw_bubble_tail.bind(sign, true, false))

		var label := Label.new()
		label.name = "FacilityName"
		label.mouse_filter = MOUSE_FILTER_IGNORE
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.add_theme_font_size_override("font_size", 17)
		label.add_theme_color_override("font_color", Color("322719"))
		sign.add_child(label)
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		label.offset_left = 5.0

		var badge := TextureRect.new()
		badge.name = "LevelBadge"
		badge.mouse_filter = MOUSE_FILTER_IGNORE
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge.hide()
		sign.add_child(badge)
		var action := Button.new()
		action.name = "Action"
		action.add_theme_font_size_override("font_size", 15)
		action.add_theme_constant_override("icon_max_width", 17)
		action.add_theme_constant_override("h_separation", 5)
		action.pressed.connect(func() -> void:
			if not _transforming:
				site_requested.emit(id)
		)
		site.add_child(action)
		action.draw.connect(_draw_bubble_tail.bind(action, false, id in ["campus", "plaza"]))
	resized.connect(_place_sites)
	_place_sites()
	add_child(WalletIdleMotion.new(
		%SeedCounter.get_node("SeedArt"),
		%Wallet.get_node("Flower"),
		WalletIdleMotion.prefers_reduced_motion()
	))

func _style_button(button: Button, face: Color, edge: Color, ink: Color, radius: int) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = face
	normal.border_color = edge
	normal.set_border_width_all(2)
	if button.icon != null:
		normal.content_margin_left = 12.0
		normal.content_margin_right = 8.0
	normal.set_corner_radius_all(radius)
	normal.shadow_color = Color(0.17, 0.09, 0.02, 0.62)
	normal.shadow_size = 4
	normal.shadow_offset = Vector2(0, 3)
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = face.lightened(0.12)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = face.darkened(0.15)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("hover_pressed", pressed)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND

func _place_sites() -> void:
	var world_width := minf(size.x, size.y * 0.66)
	var plaque_width := minf(146.0, size.x * 0.32)
	for id: String in _sites:
		var site := _sites[id]
		var place: Vector3 = SITES[id]
		var center := Vector2(place.x, place.y) * size
		var art_width := world_width * place.z
		var art: TextureRect = site.get_node("Building")
		var sign: Panel = site.get_node("Sign")
		var action: Button = site.get_node("Action")
		site.position = center
		art.position = Vector2.ONE * (-art_width * 0.5)
		art.size = Vector2(art_width, art_width)
		var plaque_left := clampf(center.x - plaque_width * 0.5, 8.0, size.x - plaque_width - 8.0) - center.x
		sign.position = Vector2(plaque_left, art_width * 0.5 + 2.0)
		sign.size = Vector2(plaque_width, 32.0)
		var badge: TextureRect = sign.get_node("LevelBadge")
		badge.position = Vector2(plaque_width - 50.0, 3.0)
		badge.size = Vector2(45.0, 26.0)
		var action_width := minf(plaque_width, 125.0)
		var action_center := center.x - plaque_width * 0.66 if id == "campus" else center.x
		if id == "plaza" and size.y < size.x * 1.95:
			action_center -= plaque_width * 1.05
		var action_left := clampf(action_center - action_width * 0.5, 8.0, size.x - action_width - 8.0) - center.x
		var action_top := -art_width * 0.5 - (7.0 if id == "plaza" else 32.0)
		action.position = Vector2(action_left, action_top)
		action.size = Vector2(action_width, 31.0)

func _draw_bubble_tail(control: Control, points_up: bool, lean_right: bool) -> void:
	var style_name := "panel" if control is Panel else "normal"
	if control is Button:
		match (control as Button).get_draw_mode():
			BaseButton.DRAW_HOVER: style_name = "hover"
			BaseButton.DRAW_PRESSED, BaseButton.DRAW_HOVER_PRESSED: style_name = "pressed"
	var box := control.get_theme_stylebox(style_name) as StyleBoxFlat
	if box == null:
		return
	var x := control.size.x * (0.72 if lean_right else 0.5)
	var y := 1.5 if points_up else control.size.y - 1.5
	var tip := Vector2(x + (12.0 if lean_right else 0.0), y + (-11.0 if points_up else 11.0))
	var triangle := PackedVector2Array([Vector2(x - 8.0, y), tip, Vector2(x + 8.0, y)])
	control.draw_colored_polygon(triangle, box.bg_color)
	control.draw_polyline(triangle, box.border_color, 1.7, true)

func watch_seeds(wallet: Seeds, profile_id: String) -> void:
	%SeedCounter.watch_seeds(wallet, profile_id)

func set_wallet(flowers: int) -> void:
	%WalletCount.text = str(flowers)
	%WalletCount.accessibility_name = "剩余 %d 朵小红花" % flowers

func set_site(id: String, state: Dictionary, art: Texture2D) -> void:
	var site := _sites[id]
	var title: String = state.site_label
	if state.expansion_first and state.stage > 0:
		title = state.facility
	var level: int = state.facility_level
	var accessible_title := "%s，第 %d 级" % [title, level] if level > 0 else title
	var building: TextureRect = site.get_node("Building")
	building.texture = art
	building.modulate = Color(1.0, 1.0, 1.0, 0.48) if state.stage == 0 and not state.expansion_first else Color.WHITE
	var sign: Panel = site.get_node("Sign")
	var label: Label = sign.get_node("FacilityName")
	label.text = title
	label.accessibility_name = accessible_title + "，已满级" if state.stage >= state.stage_count else accessible_title
	var badge: TextureRect = sign.get_node("LevelBadge")
	badge.texture = Construction.level_badge(level)
	badge.visible = badge.texture != null
	label.offset_right = -53.0 if badge.visible else -5.0
	var action: Button = site.get_node("Action")
	action.visible = state.stage < state.stage_count
	if action.visible:
		var upgrading: bool = state.next_action == "升级"
		action.icon = UPGRADE_ARROW if upgrading else null
		var caption := "%s  %d 朵" % [state.next_action, state.next_cost]
		action.text = caption
		action.set_meta(&"site_caption", caption)
		action.accessibility_name = "%s，%s" % [accessible_title, caption]
		if upgrading:
			_style_button(action, Color("277f15"), Color("e6f6c6"), Color.WHITE, 16)
		else:
			_style_button(action, Color("edf5bb"), Color("32851c"), Color("21651b"), 16)

func show_insufficient_flowers() -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.eval(WEB_SHORT_VIBRATION, true)
	else:
		Input.vibrate_handheld(28)
	var wallet: Control = %Wallet
	var play: Button = %Play
	wallet.pivot_offset = wallet.size * 0.5
	play.pivot_offset = play.size * 0.5
	if _shortage_hint != null and _shortage_hint.is_valid():
		_shortage_hint.kill()
	_shortage_hint = create_tween()
	_shortage_hint.tween_method(_animate_shortage_hint.bind(wallet, play), 0.0, 1.0, 0.88)

func _animate_shortage_hint(progress: float, wallet: Control, play: Button) -> void:
	var shake_fade := pow(1.0 - progress, 3.0)
	wallet.rotation = sin(progress * TAU * 3.0) * 0.12 * shake_fade
	wallet.modulate = Color.WHITE.lerp(Color(1.0, 0.68, 0.60), sin(progress * PI) * 0.75)
	var highlight := sin(progress * PI)
	play.scale = Vector2.ONE * (1.0 + highlight * 0.055)
	play.modulate = Color.WHITE.lerp(Color(1.25, 1.22, 1.14), highlight)

func show_site_feedback(id: String, message: String) -> void:
	var action: Button = _sites[id].get_node("Action")
	var caption: String = action.get_meta(&"site_caption")
	if _feedback_tweens.has(id):
		_feedback_tweens[id].kill()
	action.text = message
	var reset := create_tween()
	_feedback_tweens[id] = reset
	reset.tween_interval(1.5)
	reset.tween_callback(func() -> void:
		_feedback_tweens.erase(id)
		if is_instance_valid(action) and action.text == message:
			action.text = caption
	)

func transform_site(id: String, reveal: Callable) -> void:
	_transforming = true
	var site := _sites[id]
	var art: TextureRect = site.get_node("Building")
	art.pivot_offset = art.size * 0.5
	var effect := Control.new()
	effect.name = "TransformEffect"
	effect.mouse_filter = MOUSE_FILTER_IGNORE
	effect.z_index = 2
	effect.position = site.position + art.position + art.pivot_offset
	add_child(effect)
	effect.draw.connect(_draw_transform.bind(effect, maxf(34.0, art.size.x * 0.57)))

	var shimmer := create_tween()
	shimmer.tween_method(func(time: float) -> void:
		effect.set_meta(&"progress", time)
		effect.queue_redraw()
	, 0.0, 1.0, 0.84)
	shimmer.tween_callback(effect.queue_free)

	var change := create_tween()
	change.tween_property(art, "self_modulate", Color(1.65, 1.35, 0.85, 0.15), 0.25)
	change.parallel().tween_property(art, "scale", Vector2(0.87, 0.87), 0.25)
	change.tween_callback(reveal)
	change.tween_property(art, "self_modulate", Color.WHITE, 0.32)
	change.parallel().tween_property(art, "scale", Vector2.ONE, 0.36).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	change.tween_interval(0.23)
	change.tween_callback(func() -> void: _transforming = false)

func _draw_transform(effect: Control, radius: float) -> void:
	var progress: float = effect.get_meta(&"progress", 0.0)
	var glow := sin(progress * PI)
	var ring := radius * lerpf(0.32, 1.35, progress)
	effect.draw_circle(Vector2.ZERO, ring * 0.72, Color(1.0, 0.73, 0.25, glow * 0.15))
	effect.draw_arc(Vector2.ZERO, ring, 0.0, TAU, 40, Color(1.0, 0.82, 0.39, glow * 0.78), 2.8, true)
	effect.draw_arc(Vector2.ZERO, ring * 0.77, 0.0, TAU, 36, Color(1.0, 0.95, 0.70, glow * 0.52), 1.5, true)
	for index in range(9):
		var angle := float(index) * TAU / 9.0 + progress * 0.48
		var star := Vector2.from_angle(angle) * ring * (0.79 + 0.16 * (index % 3))
		var point := (5.0 + (index % 3) * 2.0) * glow
		var rays := PackedVector2Array()
		for ray in range(8):
			var length := point if ray % 2 == 0 else point * 0.26
			rays.append(star + Vector2.from_angle(float(ray) * PI * 0.25) * length)
		if point > 0.15:
			effect.draw_colored_polygon(rays, Color(1.0, 0.95, 0.74, glow))

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back_requested.emit()
