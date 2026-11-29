extends Control
## Art and performance only: all commands use the common original-pixel camera.
## Each data-directed effect layer clips to its authored permission mask on GPU.

const Pack = preload("res://scripts/hunt_runner/hunt_pack.gd")
const Rules = preload("res://scripts/hunt_runner/hunt_rules.gd")
const Camera = preload("res://scripts/hunt_runner/hunt_viewport.gd")
const Direction = preload("res://scripts/hunt_runner/hunt_performance.gd")
const StreetEffects = preload("res://scripts/hunt_runner/hunt_street_effects.gd")
const Combustion = preload("res://scripts/hunt_runner/hunt_combustion.gd")
const Permission = preload("res://scripts/hunt_runner/hunt_permission.gdshader")
const Daylight = preload("res://scripts/hunt_runner/hunt_daylight.gdshader")
const TOUCH_SLOP := 14.0
const MOUSE_PAN_SLOP := 8.0
const EVIDENCE_MARGIN := 24.0
const BACKGROUND_HOLD_FEATHER := 6.0
const BARRICADE_ENTER_MS := 380.0

signal pressed_at(point: Vector2, is_touch: bool)

class PaintLayer extends Node2D:
	var painter: Callable
	func _draw() -> void:
		painter.call(self)

var camera := Transform2D.IDENTITY
var _pack: Pack
var _run: Rules
var _painting := Node2D.new()
var _layers: Array[PaintLayer] = []
var _art_size: Vector2
var _foreground: Node2D
var _street_effects: StreetEffects
var _combustion: Combustion
var _found_barricades: Dictionary = {}
var _barricade_art: Texture2D
var _scene_video: VideoStreamPlayer
var _background_hold_regions: Array[Rect2] = []
var _motion_suspended := false
var _required_frame := Rect2()
var _playfield_background := Color.TRANSPARENT
var _effects: Dictionary = {}
var _ambient_motion: Array = []
var _storm_rain: Dictionary = {}
var _ambient_ms := 0.0
var _photo_heads: Array = []
var _photo_head_ms := 0.0
var _last_photo_head_challenge_ms := 0.0
var _last_challenge_ms := 0.0
var _fire_sources: Array = []
var _flame_sources: Array = []
var _legacy_storm := false
var _stage: Dictionary = {}
var _tier := 0
var _glow: GradientTexture2D
var _font: Font
var _reduced_motion := false
var _room_shade: ColorRect
var _room_transition: Tween
var _touch_active := false
var _touch_index := 0
var _pointer_start := Vector2.ZERO
var _pointer_dragged := false
var _restore_touch_accumulation := false
var _pan_width := 0.0
var _pan_initial := 0.0
var _pan_progress := 0.0
var _pan_progress_at_press := 0.0
var _pan_horizontal := false
var _pan_mouse_active := false

func build(pack: Pack, reduced_motion: bool) -> void:
	_pack = pack
	_art_size = Vector2(_pack.world_size)
	var panorama: Dictionary = _pack.skin.get("panorama", {})
	_pan_width = maxf(0.0, float(panorama.get("viewWidth", 0.0)))
	_pan_initial = clampf(float(panorama.get("start", 0.0)), 0.0, 1.0)
	_pan_progress = _pan_initial
	clip_contents = _pan_width > 0.0
	_effects = _pack.skin.get("effects", {})
	_photo_heads = _pack.skin.get("photoHeads", [])
	_storm_rain = _effects.get("stormRain", {})
	_fire_sources = _effects.get("fireSources", [])
	for source: Dictionary in _fire_sources:
		if source["kind"] == "flame":
			_flame_sources.append(source)
	_legacy_storm = _storm_rain.is_empty() and _pack.performance.is_empty() and _pack.presentation["environment"] == "storm"
	_reduced_motion = reduced_motion
	if not _reduced_motion:
		_ambient_motion = _effects.get("ambientMotion", [])
	_font = get_theme_default_font()
	_glow = _make_glow()
	name = "World"
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_painting)
	_add_layer(_draw_base)
	var foreground_layers: Dictionary = _pack.skin.get("foregroundLayers", {})
	if not foreground_layers.is_empty() and not _reduced_motion:
		_add_scene_video()
	if not _ambient_motion.is_empty():
		_add_layer(_draw_ambient_motion, "", true)
	if not _pack.performance.is_empty():
		_add_layer(_draw_vignette, "", true, true)
	if _legacy_storm:
		_add_layer(_draw_legacy_storm, "", true)
		_add_layer(_draw_vignette, "", true, true)
	for layer in [["weatherMask", _draw_rain], ["waterMask", _draw_water], ["skyMask", _draw_sky], ["smokeMask", _draw_smoke], ["fireMask", _draw_fire]]:
		if _pack.texture(layer[0]) != null:
			_add_layer(layer[1], layer[0], true)
	if not _reduced_motion and _effects.has("localFireSources"):
		_combustion = Combustion.new()
		_combustion.name = "LocalFireEffects"
		_painting.add_child(_combustion)
		_combustion.build(_pack)
	if not _storm_rain.is_empty() and not _reduced_motion:
		_add_layer(_draw_storm_rain, "stormRainMask", true)
		_add_layer(_draw_storm_impacts, "stormImpactMask", true)
	if not _photo_heads.is_empty():
		_add_layer(_draw_photo_head_family)
	elif _pack.presentation["characters"] != "static":
		_add_layer(_draw_family, "characterMask", not _pack.performance.is_empty())
	if not _effects.get("electricSparks", []).is_empty():
		_add_layer(_draw_electric)
	if _effects.has("chargingLight") or _effects.has("heaterGrille"):
		_add_layer(_draw_appliances)
	if _effects.has("candleGlow") or _effects.has("puddleShimmer"):
		_add_layer(_draw_bathroom_motion)
	if not foreground_layers.is_empty():
		_add_foreground(foreground_layers)
	if _effects.has("street"):
		_street_effects = StreetEffects.new()
		_painting.add_child(_street_effects)
		_street_effects.build(_pack, _foreground, _reduced_motion)
	_found_barricades = _pack.skin.get("foundBarricades", {})
	_barricade_art = _pack.texture("foundBarricade")
	if _barricade_art != null and not _found_barricades.is_empty():
		_add_layer(_draw_found_barricades)
	_add_layer(_draw_feedback)
	if bool(_pack.presentation.get("sceneRoomSwitch", false)) and not _reduced_motion:
		_room_shade = ColorRect.new()
		_room_shade.name = "RoomTransition"
		_room_shade.mouse_filter = MOUSE_FILTER_IGNORE
		_room_shade.color = Color("28201900")
		add_child(_room_shade)
		_room_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)
	_layout()

func transition_room() -> void:
	if _room_shade == null:
		return
	if _room_transition != null:
		_room_transition.kill()
	_room_shade.color.a = 0.55
	_room_transition = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_room_transition.tween_property(_room_shade, "color:a", 0.0, 0.28)

func set_playfield_insets(insets: Vector2, background := Color.TRANSPARENT) -> void:
	var inset := insets != Vector2.ZERO
	clip_contents = inset or _pan_width > 0.0
	_required_frame = _authored_evidence_frame() if inset else Rect2()
	_playfield_background = background
	offset_top = insets.x
	offset_bottom = -insets.y
	_layout()

func _authored_evidence_frame() -> Rect2:
	var frame := Rect2()
	var regions: Array = _pack.skin.get("criticalRegions", []).duplicate()
	for target: Dictionary in _pack.skin.get("targets", {}).values():
		regions.append(target["bounds"])
	for region: Dictionary in regions:
		var bounds := Pack.box(region)
		if bounds.has_area():
			frame = frame.merge(bounds) if frame.has_area() else bounds
	for head: Dictionary in _photo_heads:
		var envelope := Pack.photo_head_envelope(head)
		frame = frame.merge(envelope) if frame.has_area() else envelope
	if _pack.skin.has("photoHeadEmojiBox"):
		frame = frame.merge(Pack.box(_pack.skin["photoHeadEmojiBox"]).grow(3.0))
	return frame.grow(EVIDENCE_MARGIN).intersection(Rect2(Vector2.ZERO, _art_size)) if frame.has_area() else frame

func _layout() -> void:
	cancel_touch()
	if size.x <= 0.0 or size.y <= 0.0:
		return
	_apply_camera()
	queue_redraw()

func _apply_camera() -> void:
	camera = Camera.panorama(size, _art_size, _pan_width, _pan_progress, _required_frame) if _pan_width > 0.0 else Camera.cover(size, _art_size, _required_frame)
	_painting.transform = camera

func _can_pan() -> bool:
	return _pan_width > 0.0 and not _motion_suspended and _run != null and _run.phase in [Rules.Phase.PLAYING, Rules.Phase.REVEAL]

func _pan_range() -> float:
	return maxf(0.0, _art_size.x * camera.x.length() - size.x)

func _pan_by(delta_px: float, from_progress: float) -> void:
	var travel := _pan_range()
	if not is_finite(delta_px) or travel <= 0.0:
		return
	var next := clampf(from_progress + delta_px / travel, 0.0, 1.0)
	if not is_equal_approx(next, _pan_progress):
		_pan_progress = next
		_apply_camera()

func _begin_pointer(point: Vector2) -> void:
	_pointer_start = point
	_pointer_dragged = false
	_pan_progress_at_press = _pan_progress
	_pan_horizontal = false

func _drag_pointer(point: Vector2, slop: float) -> void:
	var delta := point - _pointer_start
	if not _pointer_dragged and delta.length() > slop:
		_pointer_dragged = true
		_pan_horizontal = absf(delta.x) >= absf(delta.y)
	if _pan_horizontal and _can_pan():
		_pan_by(-delta.x, _pan_progress_at_press)

func _end_pointer(point: Vector2, slop: float, canceled: bool, touch: bool) -> void:
	var is_tap := not canceled and not _pointer_dragged and point.distance_to(_pointer_start) <= slop
	cancel_touch()
	if is_tap:
		_emit_press(_pointer_start, touch)

func _draw() -> void:
	if _playfield_background.a > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), _playfield_background)

func tick_view(run: Rules) -> void:
	var new_attempt := _run != run
	if new_attempt and _pan_width > 0.0:
		cancel_touch()
		_pan_progress = _pan_initial
		_apply_camera()
	if not _ambient_motion.is_empty() or not _storm_rain.is_empty():
		if new_attempt:
			_ambient_ms = 0.0
		elif run.phase == Rules.Phase.PLAYING and run.penalty_age_ms != 0.0:
			# Follow active play without jumping ahead on a wrong tap.
			_ambient_ms += clampf(run.elapsed_ms - _last_challenge_ms, 0.0, 100.0)
		_last_challenge_ms = run.elapsed_ms
	if not _photo_heads.is_empty():
		if new_attempt:
			_photo_head_ms = 0.0
		elif run.phase == Rules.Phase.PLAYING and not _motion_suspended and run.penalty_age_ms != 0.0:
			_photo_head_ms += clampf(run.elapsed_ms - _last_photo_head_challenge_ms, 0.0, 100.0)
		_last_photo_head_challenge_ms = run.elapsed_ms
	_run = run
	if _foreground != null:
		_foreground.visible = not ending_visible()
	if _scene_video != null:
		if new_attempt:
			_scene_video.stop()
			_scene_video.hide()
		_sync_scene_video()
	if _street_effects != null:
		_street_effects.tick_view(run, _motion_suspended, ending_visible())
	if _combustion != null:
		_combustion.tick_view(run, _motion_suspended)
	_tier = Direction.tier(_pack.performance, _run.elapsed_ms, _run.duration_ms)
	_stage = Direction.stage(_pack.performance, _run.elapsed_ms, _run.duration_ms)
	for layer in _layers:
		layer.queue_redraw()

func ending_visible() -> bool:
	return _run != null and (_run.phase == Rules.Phase.REVEAL or _run.phase == Rules.Phase.COMPLETE)

func target_at(point: Vector2, touch: bool) -> String:
	if _street_effects != null:
		var animated := _street_effects.exact_animated_target(point)
		if not animated.is_empty():
			return animated
	return _pack.hit(point, Camera.pointer_radius(touch, camera.x.length()))

func accepts_target(id: String) -> bool:
	return _pack.owns_target(id)

func safe_art() -> Texture2D:
	var art := _pack.texture("safe")
	if art == null or _pan_width <= 0.0:
		return art
	var runner := get_parent() as Control
	var viewport_size := runner.size if runner != null else get_viewport_rect().size
	var scale := maxf(camera.x.length(), 0.0001)
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return art
	var source_scale := minf(size.x / (scale * viewport_size.x),
		minf(_art_size.x / viewport_size.x, _art_size.y / viewport_size.y))
	if source_scale <= 0.0:
		return art
	var extent := viewport_size * source_scale
	var world_center := camera.affine_inverse() * (size * 0.5)
	var crop := AtlasTexture.new()
	crop.atlas = art
	var region := Rect2((world_center - extent * 0.5).clamp(Vector2.ZERO, _art_size - extent), extent)
	crop.region = _pack.art_texture_region(region)
	crop.filter_clip = true
	return crop

func set_motion_suspended(suspended: bool) -> void:
	if _motion_suspended != suspended:
		_motion_suspended = suspended
		_sync_scene_video()
		if _street_effects != null:
			_street_effects.set_suspended(suspended)

func _gui_input(event: InputEvent) -> void:
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return # The native touch owns the gesture. HUD buttons still use emulated mouse.
	if event is InputEventScreenTouch:
		_handle_touch(event)
	elif event is InputEventScreenDrag and _touch_active and event.index == _touch_index:
		accept_event()
		_drag_pointer(event.position, TOUCH_SLOP)
	elif _pan_width > 0.0:
		_handle_pan_input(event)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed and not event.canceled:
		accept_event()
		_emit_press(event.position, false)

func _handle_pan_input(event: InputEvent) -> void:
	if not _can_pan() or _touch_active:
		return
	if event is InputEventMouseMotion and _pan_mouse_active:
		accept_event()
		_drag_pointer(event.position, MOUSE_PAN_SLOP)
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		if event.pressed and not event.canceled:
			_pan_mouse_active = true
			_begin_pointer(event.position)
		elif _pan_mouse_active:
			_end_pointer(event.position, MOUSE_PAN_SLOP, event.canceled, false)
		return
	if _pan_mouse_active:
		return
	var travel := 0.0
	if event is InputEventPanGesture:
		travel = event.delta.x
		if is_zero_approx(travel) and event.shift_pressed:
			travel = event.delta.y
	elif event is InputEventMouseButton and event.pressed and not event.canceled:
		var step := clampf(event.factor, 1.0, 4.0)
		match event.button_index:
			MOUSE_BUTTON_WHEEL_RIGHT:
				travel = step
			MOUSE_BUTTON_WHEEL_LEFT:
				travel = -step
			MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP:
				if event.shift_pressed:
					travel = step if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -step
	if not is_zero_approx(travel):
		accept_event()
		_pan_by(travel * size.x * 0.12, _pan_progress)

func _unhandled_key_input(event: InputEvent) -> void:
	if not _can_pan() or not is_visible_in_tree() or _touch_active or _pan_mouse_active:
		return
	if event is InputEventKey and event.pressed and event.keycode in [KEY_LEFT, KEY_RIGHT] and not event.alt_pressed and not event.ctrl_pressed and not event.meta_pressed:
		var direction := 1.0 if event.keycode == KEY_RIGHT else -1.0
		_pan_by(direction * size.x * 0.22, _pan_progress)
		get_viewport().set_input_as_handled()

func _handle_touch(event: InputEventScreenTouch) -> void:
	if _pan_mouse_active:
		return
	accept_event()
	if event.pressed and not event.canceled:
		# The web backend passes through the browser's touch identifier.
		if not _touch_active:
			_touch_active = true
			_touch_index = event.index
			_begin_pointer(event.position)
			# Accumulation can collapse a swipe out and back into a single
			# stationary sample. Preserve the path only while this finger is down.
			_restore_touch_accumulation = Input.use_accumulated_input
			Input.use_accumulated_input = false
		elif event.index != _touch_index:
			_pointer_dragged = true
			_pan_horizontal = false
		return
	if not _touch_active or event.index != _touch_index:
		return
	_end_pointer(event.position, TOUCH_SLOP, event.canceled, true)

func cancel_touch() -> void:
	if _touch_active:
		_touch_active = false
		Input.use_accumulated_input = _restore_touch_accumulation
	_pan_mouse_active = false
	_pan_horizontal = false

func _exit_tree() -> void:
	cancel_touch()

func _emit_press(point: Vector2, touch: bool) -> void:
	var at := camera.affine_inverse() * point
	if Rect2(Vector2.ZERO, _art_size).has_point(at):
		pressed_at.emit(at, touch)

func _add_layer(painter: Callable, key := "", protect := false, vignette := false) -> void:
	var layer := PaintLayer.new()
	layer.painter = painter
	if protect:
		var material := ShaderMaterial.new()
		material.shader = Permission
		material.set_shader_parameter("world_size", _art_size)
		material.set_shader_parameter("id_mask", _pack.texture("mask"))
		var allowed := _pack.texture(key)
		material.set_shader_parameter("uses_permission", allowed != null)
		if allowed != null:
			material.set_shader_parameter("permission", allowed)
		material.set_shader_parameter("is_vignette", vignette)
		if vignette:
			material.set_shader_parameter("vignette_center", _art_size * Vector2(0.5, 0.48))
			material.set_shader_parameter("vignette_radii", Vector2(_art_size.x * 0.22, _art_size.y * (0.66 if _legacy_storm else 0.72)))
		layer.material = material
	_painting.add_child(layer)
	_layers.append(layer)

func _draw_base(c: Node2D) -> void:
	var asset := "scene" if _photo_heads.is_empty() and _pack.presentation["characters"] == "static" else "clean"
	if ending_visible():
		# GameApp's journey path starts 2600 ms into the authored transition:
		# the complete original ending is already visible throughout safeHold.
		asset = "revealScene" if _pack.texture("revealScene") != null else "safe"
	elif _foreground != null:
		asset = "layeredScene"
	c.draw_texture_rect(_pack.texture(asset), Rect2(Vector2.ZERO, _art_size), false)

func _add_scene_video() -> void:
	var stream := _pack.assets.get("backgroundVideo") as VideoStream
	var full_background := stream != null
	if not full_background:
		stream = _pack.assets.get("daylightVideo") as VideoStream
	if stream == null:
		return
	var area := Rect2(Vector2.ZERO, _art_size)
	_scene_video = VideoStreamPlayer.new()
	_scene_video.name = "BackgroundVideo" if full_background else "DaylightVideo"
	_scene_video.expand = true
	_scene_video.loop = true
	_scene_video.volume = 0.0
	_scene_video.mouse_filter = MOUSE_FILTER_IGNORE
	_scene_video.stream = stream
	if not full_background:
		var daylight_box := Pack.box(_pack.skin.get("daylightBox", {}))
		if daylight_box.has_area():
			area = daylight_box
		var material := ShaderMaterial.new()
		material.shader = Daylight
		material.set_shader_parameter("id_mask", _pack.texture("mask"))
		material.set_shader_parameter("art_origin", area.position)
		material.set_shader_parameter("art_size", area.size)
		material.set_shader_parameter("world_size", _art_size)
		_scene_video.material = material
	_scene_video.position = area.position
	_scene_video.size = area.size
	_scene_video.hide()
	_painting.add_child(_scene_video)
	visibility_changed.connect(_sync_scene_video)
	if full_background:
		for region: Dictionary in _pack.skin.get("backgroundHoldRegions", []):
			_background_hold_regions.append(Pack.box(region))
		if not _background_hold_regions.is_empty():
			_add_layer(_draw_background_holds)

func _draw_background_holds(c: Node2D) -> void:
	if not _scene_video.visible:
		return
	var background := _pack.texture("layeredScene")
	var edge_colors := PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color.WHITE, Color.WHITE])
	for region in _background_hold_regions:
		var feather := minf(BACKGROUND_HOLD_FEATHER, minf(region.size.x, region.size.y) * 0.25)
		var center := region.grow(-feather)
		c.draw_texture_rect_region(background, center, _pack.art_texture_region(center))
		var outer := _box_corners(region)
		var inner := _box_corners(center)
		# A transparent outside edge joins the fixed photograph to the film without a hard seam.
		for index in outer.size():
			var next := (index + 1) % outer.size()
			var points := PackedVector2Array([outer[index], outer[next], inner[next], inner[index]])
			var uv := PackedVector2Array()
			for point in points:
				uv.append(point / _art_size)
			c.draw_polygon(points, edge_colors, uv, background)

func _box_corners(box: Rect2) -> PackedVector2Array:
	return PackedVector2Array([box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)])

func _sync_scene_video() -> void:
	if _scene_video == null:
		return
	var playing_scene := _run != null and _run.phase == Rules.Phase.PLAYING and is_visible_in_tree()
	if not playing_scene:
		if _scene_video.is_playing():
			_scene_video.stop()
		_scene_video.hide()
		return
	if not _motion_suspended and not _scene_video.is_playing():
		_scene_video.play()
	_scene_video.paused = _motion_suspended
	# Keep the fallback art visible until the first decoded frame.
	_scene_video.visible = _scene_video.is_playing() and (_scene_video.visible or _scene_video.stream_position > 0.0)

func _add_foreground(layers: Dictionary) -> void:
	_foreground = Node2D.new()
	_foreground.name = "ForegroundObjects"
	_painting.add_child(_foreground)
	for id: String in layers:
		var sprite := Sprite2D.new()
		sprite.name = id.validate_node_name()
		sprite.texture = _pack.texture("foreground:" + id)
		sprite.centered = false
		var bounds := Pack.box(layers[id])
		sprite.position = bounds.position
		sprite.scale = bounds.size / sprite.texture.get_size()
		_foreground.add_child(sprite)

func _draw_found_barricades(c: Node2D) -> void:
	if _run == null or _run.found.is_empty():
		return
	var newest: String = _run.found.back()
	var age := _run.reveal_ms if ending_visible() else _run.elapsed_ms - _run.last_found_at_ms
	var entrance := 1.0
	if not _reduced_motion and _run.phase != Rules.Phase.FAILED:
		entrance = smoothstep(0.0, BARRICADE_ENTER_MS, age)
	for id: String in _run.found:
		var anchor := Pack.box(_found_barricades.get(id, {}))
		if not anchor.has_area():
			continue
		var progress := entrance if id == newest else 1.0
		var extent := anchor.size * lerpf(0.85, 1.0, progress)
		var foot := Vector2(anchor.get_center().x, anchor.end.y)
		var rise := 20.0 * (1.0 - progress)
		var at := foot - Vector2(extent.x * 0.5, extent.y + rise)
		c.draw_texture_rect(_barricade_art, Rect2(at, extent), false, Color(1.0, 1.0, 1.0, lerpf(0.32, 1.0, progress)))

func _effects_active() -> bool:
	return _run != null and not ending_visible() and _run.phase != Rules.Phase.READY

func _time() -> float:
	return 0.0 if _reduced_motion else _run.elapsed_ms

func _draw_ambient_motion(c: Node2D) -> void:
	if _run == null or _run.phase != Rules.Phase.PLAYING:
		return
	for effect: Dictionary in _ambient_motion:
		var box := Pack.box(effect.get("box", {}))
		if not box.has_area():
			continue
		var progress := _ambient_ms / maxf(1200.0, float(effect.get("periodMs", 3400.0)))
		var angle := TAU * (progress + float(effect.get("phase", 0.0)))
		var sway := sin(angle) * float(effect.get("swayPx", 0.0))
		var pulse := cos(angle + 0.35)
		var scale_delta := clampf(float(effect.get("scaleDelta", 0.18)), 0.0, 0.6)
		var extent := box.size * (1.0 + pulse * scale_delta)
		var center := box.get_center() + Vector2(sway, 0.0)
		var tint := Color.from_string(str(effect.get("color", "#ffffff")), Color.WHITE)
		tint.a *= clampf(float(effect.get("opacity", 0.5)), 0.0, 1.0) * (0.86 + 0.14 * pulse)
		c.draw_texture_rect(_glow, Rect2(center - extent * 0.5, extent), false, tint)

func _draw_vignette(c: Node2D) -> void:
	if not _effects_active():
		return
	var intensity := 0.12 + _run.pressure() * 0.45 if _legacy_storm else float(_stage.get("vignette", 0.0))
	if intensity > 0.0:
		c.draw_rect(Rect2(Vector2.ZERO, _art_size), Color(0.066, 0.14, 0.168, intensity))
	if _legacy_storm and not _reduced_motion and _run.pressure() > 0.6:
		var flash := fposmod(_time(), 12000.0)
		if flash < 220.0:
			c.draw_rect(Rect2(Vector2.ZERO, _art_size), Color(0.90, 0.95, 0.98, sin(flash * PI / 220.0) * 0.16))

func _draw_storm_rain(c: Node2D) -> void:
	if not _effects_active():
		return
	var scale_px := _art_size.x / 720.0
	var pressure := _run.pressure()
	var wind := signf(float(_storm_rain.get("wind", -1.0)))
	var gust := Vector2(wind * sin(_ambient_ms * 0.0042) * 11.0 * scale_px, 0.0)
	var velocity := Vector2(wind * 0.29, 0.53) * scale_px
	var outdoor := Pack.box(_storm_rain["outdoor"])
	var area_ratio := sqrt(outdoor.get_area() / (156000.0 * scale_px * scale_px))
	var streak_count := roundi((115.0 + 42.0 * pressure) * clampf(area_ratio, 0.40, 1.20))
	for i in range(streak_count):
		var speed := lerpf(0.60, 1.25, Direction.seed(i + 30))
		var drift := velocity * (_ambient_ms * speed) + gust
		var x := fposmod(Direction.seed(i + 240) * outdoor.size.x + drift.x, outdoor.size.x)
		var y := fposmod(Direction.seed(i + 640) * outdoor.size.y + drift.y, outdoor.size.y)
		var at := outdoor.position + Vector2(x, y)
		var tail := velocity * lerpf(33.0, 81.0, Direction.seed(i + 820)) * speed * (1.0 + pressure * 0.42)
		var alpha := lerpf(0.16, 0.43, Direction.seed(i + 1020))
		var width := lerpf(0.75, 1.23, Direction.seed(i + 1120)) * scale_px
		c.draw_line(at - tail, at - tail * 0.74, Color(0.78, 0.88, 0.96, alpha * 0.50), width * 0.73, true)
		c.draw_line(at - tail * 0.74, at, Color(0.78, 0.88, 0.96, alpha), width, true)
	var opening := Pack.box(_storm_rain["opening"])
	var streak := lerpf(0.025, 0.076, clampf(opening.size.x / (150.0 * scale_px), 0.0, 1.0))
	var floor_area := Pack.box(_storm_rain["floor"])
	for i in range(_storm_drop_count()):
		var drop := _storm_drop(i, floor_area)
		var phase := drop.z
		if phase >= 0.70:
			continue
		var start := opening.position + opening.size * Vector2(Direction.seed(i + 1610), Direction.seed(i + 1760))
		var impact := Vector2(drop.x, drop.y)
		var head_t := phase / 0.70
		var tail_t := maxf(0.0, head_t - streak)
		var head := _storm_flight(start, impact, head_t)
		var tail := _storm_flight(start, impact, tail_t)
		var alpha := lerpf(0.35, 0.64, Direction.seed(i + 1230))
		c.draw_line(tail, head, Color(0.79, 0.91, 1.0, alpha), 1.26 * scale_px, true)

func _draw_storm_impacts(c: Node2D) -> void:
	if not _effects_active():
		return
	var scale_px := _art_size.x / 720.0
	# A dim wet sheen lies under individual ripples, never over the selected evidence.
	var floor_area := Pack.box(_storm_rain["floor"])
	var stain := Rect2(floor_area.get_center() - floor_area.size * Vector2(0.44, 0.34), floor_area.size * Vector2(0.88, 0.68))
	c.draw_texture_rect(_glow, stain, false, Color(0.20, 0.38, 0.50, 0.25))
	for i in range(_storm_drop_count()):
		var drop := _storm_drop(i, floor_area)
		if drop.z < 0.70:
			continue
		var p := (drop.z - 0.70) / 0.30
		var at := Vector2(drop.x, drop.y)
		var radius := Vector2(2.0 + p * 12.0, 0.9 + p * 3.0) * scale_px
		c.draw_polyline(_arc_points(at, radius, 0.0, TAU, 0.0, 12), Color(0.79, 0.91, 1.0, (1.0 - p) * 0.58), 1.35 * scale_px, true)
		if p < 0.62:
			var bounce := p / 0.62
			var rise := sin(bounce * PI) * 11.0 * scale_px
			var spread := (2.0 + 9.0 * bounce) * scale_px
			var shine := Color(0.85, 0.94, 1.0, (1.0 - bounce) * 0.80)
			for direction in [-1.0, 1.0]:
				var tip := at + Vector2(direction * spread, -rise)
				c.draw_line(tip + Vector2(-direction * 2.8, 3.5) * scale_px, tip, shine, 1.3 * scale_px, true)

func _storm_drop_count() -> int:
	# Open doors admit windblown rain; a window seal only leaks a few droplets.
	var opening := Pack.box(_storm_rain["opening"])
	return clampi(roundi(150.0 * opening.size.x / _art_size.x), 8, 38)

func _storm_drop(i: int, floor_area: Rect2) -> Vector3:
	var phase := fposmod(_ambient_ms / lerpf(630.0, 1140.0, Direction.seed(i + 1430)) + Direction.seed(i + 1490), 1.0)
	var at := floor_area.position + floor_area.size * Vector2(lerpf(0.06, 0.94, Direction.seed(i + 1220)), lerpf(0.12, 0.84, Direction.seed(i + 1320)))
	return Vector3(at.x, at.y, phase)

static func _storm_flight(start: Vector2, finish: Vector2, p: float) -> Vector2:
	# Momentum carries rain into the room. The fall accelerates to the landing.
	return Vector2(lerpf(start.x, finish.x, p), lerpf(start.y, finish.y, p * (0.62 + 0.38 * p)))

func _draw_legacy_storm(c: Node2D) -> void:
	if not _effects_active():
		return
	var t := _time()
	var p := _run.pressure()
	var o := Pack.box(_pack.skin["outside"])
	c.draw_rect(o, Color(0.07, 0.133, 0.188, p * 0.24))
	var rain := Color(0.84, 0.93, 0.94, 0.18 + p * 0.25)
	var fall := Vector2(-10.0 - p * 18.0, 20.0 + p * 24.0)
	for i in range(65 + floori(p * 95.0)):
		var speed := 0.7 + Direction.seed(i + 600) * 0.6
		var x := fposmod(Direction.seed(i) * o.size.x + t * (0.025 + p * 0.05) * speed, o.size.x)
		var y := fposmod(Direction.seed(i + 300) * o.size.y + t * (0.21 + p * 0.26) * speed, o.size.y)
		var start := o.position + Vector2(x, y)
		var length := minf(1.0, minf(x / -fall.x, (o.size.y - y) / fall.y))
		if length > 0.0:
			c.draw_line(start, start + fall * length, rain, 1.5, true)
	if p > 0.48:
		var e := Pack.box(_pack.skin["entry"])
		for i in range(28):
			var q := fposmod(t / 1050.0 + i * 0.071, 1.0)
			var start := e.position + Vector2(i * e.size.x / 28.0 + q * 26.0, q * e.size.y)
			c.draw_line(start, start + Vector2(6.0, 12.0), Color(0.78, 0.91, 0.92, (p - 0.4) * (1.0 - q) * 0.55), 1.4, true)
		_ellipse(c, e.position + Vector2(e.size.x * 0.6, e.size.y), Vector2(e.size.x * 0.48, 10.0 + p * 11.0), Color(0.407, 0.61, 0.69, (p - 0.4) * 0.23))

func _draw_rain(c: Node2D) -> void:
	if not _effects_active():
		return
	var t := _time()
	var delta := Vector2(-8.0 - _tier * 6.0, 16.0 + _tier * 5.0)
	var color := Color(0.82, 0.90, 0.91, 0.24 + _tier * 0.06)
	for i in range(int(_stage["rainCount"])):
		var speed := 0.75 + Direction.seed(i + 90) * 0.6
		var p := Vector2(fposmod(Direction.seed(i) * _art_size.x + t * (0.024 + _tier * 0.012) * speed, _art_size.x), fposmod(Direction.seed(i + 300) * _art_size.y + t * (0.2 + _tier * 0.04) * speed, _art_size.y))
		c.draw_line(p, p + delta, color, 1.8, true)
	if _tier >= 2:
		for i in range(9):
			var p := Vector2(fposmod(Direction.seed(i + 800) * _art_size.x + t * 0.045, _art_size.x), Direction.seed(i + 900) * _art_size.y + sin(t * 0.001 + i) * 12.0)
			_ellipse(c, p, Vector2(4.0, 1.7), Color(0.396, 0.44, 0.28, 0.42), i + t * 0.001)

func _draw_water(c: Node2D) -> void:
	if not _effects_active() or _tier < 2:
		return
	for i in range(22):
		var q := fposmod(_time() / 1600.0 + Direction.seed(i), 1.0)
		var point := Vector2(Direction.seed(i + 20), Direction.seed(i + 60)) * _art_size
		var radius := Vector2(3.0 + q * 15.0, 1.0 + q * 3.0)
		c.draw_polyline(_arc_points(point, radius, 0.0, TAU, 0.0, 20), Color(0.81, 0.89, 0.90, (1.0 - q) * 0.26), 1.4, true)

func _draw_sky(c: Node2D) -> void:
	if not _effects_active() or _reduced_motion:
		return
	var age := Direction.distant_thunder_age(_pack.performance, _run.elapsed_ms, _run.duration_ms)
	if age >= 0.0:
		c.draw_rect(Rect2(Vector2.ZERO, _art_size), Color(0.89, 0.92, 0.93, sin(age * PI / 700.0) * 0.09))

func _draw_smoke(c: Node2D) -> void:
	if not _effects_active() or _flame_sources.is_empty():
		return
	var drift := float(_effects.get("smokeDrift", -1))
	var alpha := float(_stage["smokeAlpha"])
	for i in range(int(_stage["smokeCount"])):
		var b := Pack.box(_flame_sources[i % _flame_sources.size()])
		var q := fposmod(_time() / 4200.0 + Direction.seed(i + 600), 1.0)
		var at := b.position + Vector2(b.size.x * 0.5 + drift * q * b.size.x * 1.1 + sin(q * 5.0 + i) * 6.0, b.size.y * 0.45 - q * (b.size.y * 2.4 + 38.0))
		var radius := 7.0 + q * (b.size.x * 0.35 + 15.0)
		_paint_glow(c, at, radius, Color(0.16, 0.17, 0.17, alpha * (1.0 - q) * 0.56))

func _draw_fire(c: Node2D) -> void:
	if not _effects_active():
		return
	var t := _time()
	for index in range(_fire_sources.size()):
		var source: Dictionary = _fire_sources[index]
		var b := Pack.box(source)
		var at := Vector2(b.get_center().x, b.end.y)
		match source["kind"]:
			"ember":
				_paint_glow(c, Vector2(at.x, b.position.y + b.size.y * 0.55), b.size.x * 0.5, Color(0.93, 0.42, 0.18, 0.25 + sin(t * 0.003 + index) * 0.08))
			"fountain":
				for i in range(7):
					var q := fposmod(t / 900.0 + i * 0.14, 1.0)
					var point := at + Vector2((Direction.seed(i + 20) - 0.5) * b.size.x * q, -b.size.y * sin(q * PI * 0.5))
					c.draw_line(point, point + Vector2(1.8, 4.0), Color(0.95, 0.78, 0.47, 0.65), 1.5, true)
			"flame":
				for j in range(4):
					var spread := b.size.x * 0.22
					var height := b.size.y * float(_stage["flameScale"]) * (0.68 + 0.19 * sin(t * 0.007 + j + index))
					var base := at + Vector2((j - 1.5) * b.size.x * 0.16, 0.0)
					var tongue := PackedVector2Array([base + Vector2(-spread, 0.0), base + Vector2(-spread * 0.72, -height * 0.44), base + Vector2(sin(t * 0.004 + j) * 5.0, -height), base + Vector2(spread * 0.75, -height * 0.45), base + Vector2(spread, 0.0)])
					var colors := PackedColorArray([Color(0.9, 0.35, 0.12, 0.0), Color(0.96, 0.48, 0.18, 0.50), Color(1.0, 0.88, 0.6, 0.24), Color(0.97, 0.63, 0.28, 0.5), Color(0.9, 0.35, 0.12, 0.0)])
					c.draw_polygon(tongue, colors)
				if _tier >= 2:
					for i in range(3):
						var q := fposmod(t / 1450.0 + i * 0.3 + index * 0.15, 1.0)
						var point := at + Vector2(float(_effects.get("smokeDrift", -1)) * q * b.size.x * 0.3, -q * b.size.y * 1.6)
						c.draw_rect(Rect2(point, Vector2(2.0, 3.0)), Color(0.94, 0.74, 0.45, (1.0 - q) * 0.55))

func _photo_head_pose() -> String:
	if _run == null or _run.phase != Rules.Phase.PLAYING:
		return "idle"
	if _run.penalty_age_ms >= 0.0 and _run.penalty_age_ms < 700.0:
		return "wrong"
	if accepts_target(_run.marking_id):
		return "right"
	if _run.last_found_at_ms >= 0.0 and _run.elapsed_ms - _run.last_found_at_ms < 750.0 and not _run.found.is_empty() and accepts_target(_run.found.back()):
		return "right"
	return "idle"

func _photo_head_transform(head: Dictionary, index: int) -> Transform2D:
	var pivot := Vector2(float(head["pivotX"]), float(head["pivotY"]))
	if _run == null or _run.phase != Rules.Phase.PLAYING or _reduced_motion:
		return Transform2D(0.0, pivot)
	var wave := sin((_photo_head_ms * TAU / 3600.0) + float(index) * 1.2)
	return Transform2D(wave * deg_to_rad(2.5), pivot + Vector2(wave * 1.25, 0.0))

func _draw_photo_head_family(c: Node2D) -> void:
	if ending_visible():
		return
	var pose := _photo_head_pose()
	for index in range(_photo_heads.size()):
		var head: Dictionary = _photo_heads[index]
		var pivot := Vector2(float(head["pivotX"]), float(head["pivotY"]))
		var sprite := _pack.texture("photoHead:" + str(head["id"]) + ":" + pose)
		var bounds := Pack.photo_head_box(head)
		c.draw_set_transform_matrix(_photo_head_transform(head, index))
		c.draw_texture_rect(sprite, Rect2(bounds.position - pivot, bounds.size), false)
	c.draw_set_transform_matrix(Transform2D.IDENTITY)
	# The headless figure includes the mother's fingers, so they remain in front.
	c.draw_texture_rect(_pack.texture("photoHeadsBody"), Pack.box(_pack.skin["photoHeadsBodyBox"]), false)
	if not _pack.skin.has("photoHeadEmojiBox"):
		return
	var age := _photo_head_emoji_age(pose)
	if age < 0.0 or age >= 650.0:
		return
	var sticker := Pack.box(_pack.skin["photoHeadEmojiBox"])
	if not _reduced_motion:
		sticker.position.y -= minf(2.0, age / 200.0)
	var opacity := clampf((650.0 - age) / 160.0, 0.0, 1.0)
	c.draw_texture_rect(_pack.texture("photoHeadEmoji:" + pose), sticker, false, Color(1, 1, 1, opacity))

func _photo_head_emoji_age(pose: String) -> float:
	if pose == "wrong":
		return _run.penalty_age_ms
	if pose == "right" and accepts_target(_run.marking_id):
		return _run.mark_age_ms
	return -1.0

func _draw_family(c: Node2D) -> void:
	if ending_visible():
		return
	var b := Pack.box(_pack.skin["familyBox"])
	var texture := _pack.texture("family")
	if _run == null or _reduced_motion:
		c.draw_texture_rect(texture, b, false)
		return
	var t := _time()
	if _pack.performance.is_empty():
		var p := _run.pressure() if _pack.presentation["characters"] == "storm" else 0.0
		var breath := sin(t * (0.003 + p * 0.004)) * (1.6 + p * 3.0)
		var lean := sin(t * 0.0017) * (0.003 + p * 0.008)
		_ellipse(c, Vector2(b.position.x + b.size.x * 0.52, b.end.y - 4.0), Vector2(b.size.x * 0.4, 8.0), Color(0.31, 0.23, 0.145, 0.19))
		c.draw_set_transform(Vector2(b.get_center().x, b.end.y), lean)
		for i in range(36):
			var k := 1.0 - i / 36.0
			var y := i * b.size.y / 36.0
			var sh := minf(b.size.y - y, b.size.y / 36.0 + 1.0)
			var dx := sin(t * 0.012 + i * 0.07) * p * 1.8 * k
			c.draw_texture_rect_region(texture, Rect2(-b.size.x * 0.5 + dx, -b.size.y + y - breath * k, b.size.x, sh + breath / 36.0), Rect2(0.0, y, b.size.x, sh))
		c.draw_set_transform(Vector2.ZERO)
		return
	if _stage.is_empty():
		c.draw_texture_rect(texture, b, false)
		return
	var miss := sin(minf(1.0, _run.miss_age_ms / 450.0) * PI) * 3.0 if _run.miss_age_ms >= 0.0 else 0.0
	var age := t - _run.last_found_at_ms if _run.last_found_at_ms >= 0.0 else -1.0
	var nod := sin(age * PI / 360.0) * 3.0 if age >= 0.0 and age < 360.0 else 0.0
	var thunder := Direction.distant_thunder_age(_pack.performance, t, _run.duration_ms)
	var startle := sin(thunder * PI / 180.0) * 2.0 if thunder >= 0.0 and thunder < 180.0 else 0.0
	var breath := sin(t * TAU / float(_stage["breathMs"])) * float(_stage["breathPx"])
	var retract := float(_stage["retractPx"]) + miss + startle
	var dir := float(_pack.performance["retreatDirection"])
	for i in range(48):
		var k := 1.0 - i / 47.0
		var upper := maxf(0.0, (k - 0.2) / 0.8)
		var y := i * b.size.y / 48.0
		var sh := minf(b.size.y - y, b.size.y / 48.0 + 1.0)
		var rect := Rect2(b.position.x + dir * retract * upper * upper, b.position.y + y - breath * upper + nod * maxf(0.0, (k - 0.7) / 0.3), b.size.x, sh + (breath / 48.0 if upper > 0.0 else 0.0))
		c.draw_texture_rect_region(texture, rect, Rect2(0.0, y, b.size.x, sh))

func _draw_electric(c: Node2D) -> void:
	if _run == null or _run.phase != Rules.Phase.PLAYING:
		return
	for source: Dictionary in _effects.get("electricSparks", []):
		var age := Direction.spark_age(source, _run.elapsed_ms)
		if not _reduced_motion and (age < 0.0 or age >= 360.0):
			continue
		var slot := Direction.spark_slot(source, _run.elapsed_ms)
		var at := Vector2(source["x"], source["y"])
		var radius := float(source["radius"]) * (0.72 + _run.pressure() * 0.28)
		var alpha := 0.22 if _reduced_motion else sin(age * PI / 360.0)
		_paint_glow(c, at, radius, Color(1.0, 0.9, 0.63, alpha * 0.75))
		if _reduced_motion:
			continue
		for i in range(6):
			var angle := i * PI / 3.0 + slot * 0.7
			var reach := radius * (0.65 + 0.25 * sin(i * 7.0 + slot))
			var points := PackedVector2Array([at, at + Vector2(reach * 0.35, 3.0).rotated(angle), at + Vector2(reach * 0.50, -3.0).rotated(angle), at + Vector2(reach, 0.0).rotated(angle)])
			c.draw_polyline(points, Color(0.91, 0.63, 0.24, alpha), 4.0, true)
			c.draw_polyline(points, Color(1.0, 0.98, 0.89, alpha), 1.6, true)

func _draw_appliances(c: Node2D) -> void:
	if not _effects_active() or _reduced_motion:
		return
	var t := _time()
	var charge := Pack.box(_effects.get("chargingLight", {}))
	if charge.has_area():
		var pulse := 0.5 + 0.5 * sin(t * TAU / 2680.0)
		_paint_glow(c, charge.get_center(), charge.size.x * 0.5, Color(0.63, 0.87, 1.0, 0.12 + 0.50 * pow(pulse, 3.0)))
	var heater := Pack.box(_effects.get("heaterGrille", {}))
	if heater.has_area():
		var power := Pack.box(_effects.get("heaterLight", {}))
		_paint_glow(c, power.get_center(), power.size.x * 0.5, Color(1.0, 0.52, 0.2, 0.35))
		for i in range(2):
			var phase := fposmod(t / 1680.0 + float(i) * 0.5, 1.0)
			var at := Vector2(heater.get_center().x, lerpf(heater.position.y, heater.end.y - 9.0, phase))
			var strip := Rect2(at - Vector2(heater.size.x * 0.5, 0.0), Vector2(heater.size.x, 9.0))
			c.draw_texture_rect(_glow, strip, false, Color(1.0, 0.64, 0.34, sin(phase * PI) * 0.20))

func _draw_bathroom_motion(c: Node2D) -> void:
	if not _effects_active() or _reduced_motion:
		return
	var t := _time()
	var candle := Pack.box(_effects.get("candleGlow", {}))
	if candle.has_area():
		var flicker := 0.35 + 0.12 * sin(t / 112.0) + 0.08 * sin(t / 217.0)
		_paint_glow(c, candle.get_center() + Vector2(sin(t / 133.0) * 1.5, 0.0), candle.size.x * 0.5, Color(1.0, 0.72, 0.34, flicker))
	var puddle := Pack.box(_effects.get("puddleShimmer", {}))
	if puddle.has_area():
		for i in range(2):
			var phase := fposmod(t / 2620.0 + float(i) * 0.5, 1.0)
			var y := lerpf(puddle.position.y, puddle.end.y - 5.0, phase)
			var streak := Rect2(puddle.position.x, y, puddle.size.x, 5.0)
			c.draw_texture_rect(_glow, streak, false, Color(1.0, 0.91, 0.76, 0.28 * sin(phase * PI)))

func _draw_feedback(c: Node2D) -> void:
	if _run == null:
		return
	if ending_visible():
		if _pack.presentation["celebration"] and not _reduced_motion:
			var age := _run.reveal_ms + 2600.0
			for i in range(22):
				var q := clampf((age - 1800.0 - i * 33.0) / 2400.0, 0.0, 1.0)
				var point := Vector2(fposmod(i * 167.0, _art_size.x) + sin(q * 5.0 + i) * 22.0, _art_size.y * (0.84 - q * 0.7))
				var color := Color("f6d57b") if i % 3 != 0 else Color("ef7463")
				color.a = sin(q * PI) * 0.7
				_ellipse(c, point, Vector2(3.0, 7.0), color, i + q)
		return
	for id in _run.found:
		var has_barricade := _barricade_art != null and _found_barricades.has(id)
		if accepts_target(id) and not has_barricade:
			_ring(c, _pack.bounds(id), 1.0)
	if accepts_target(_run.marking_id):
		_ring(c, _pack.bounds(_run.marking_id), _run.mark_age_ms / _run.mark_duration_ms)
	if _run.miss_age_ms >= 0.0:
		var age := _run.miss_age_ms
		var point := _run.miss_position
		var color := Color("efb75b") if _run.feedback_v2 else Color("fff0cb")
		color.a = clampf(1.0 - (age - 120.0) / 330.0, 0.0, 1.0) if _run.feedback_v2 else (1.0 - age / 420.0)
		c.draw_arc(point, 10.0 + age / 18.0, 0.0, TAU, 30, color, 2.0, true)
		if _run.feedback_v2:
			c.draw_line(point - Vector2(5, 5), point + Vector2(5, 5), color, 3.0, true)
			c.draw_line(point - Vector2(-5, 5), point + Vector2(-5, 5), color, 3.0, true)
	if _run.penalty_age_ms >= 0.0 and _run.phase == Rules.Phase.PLAYING:
		var age := _run.penalty_age_ms
		var point := _run.penalty_position
		var penalty := "−%d 秒" % roundi(_run.miss_penalty_ms / 1000.0)
		var width := _font.get_string_size(penalty, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
		var at := Vector2(clampf(point.x, 100.0, _art_size.x - 100.0) - width * 0.5, clampf(point.y - 24.0 - age * 0.012, 150.0, _art_size.y - 100.0))
		var alpha := minf(1.0, (1600.0 - age) / 400.0)
		c.draw_string_outline(_font, at, penalty, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, 6, Color(1.0, 0.97, 0.91, alpha))
		c.draw_string(_font, at, penalty, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(0.79, 0.28, 0.21, alpha))

static func _ring(c: Node2D, b: Rect2, progress: float) -> void:
	if progress <= 0.0:
		return
	var pulse := 1.0 + sin(progress * PI) * 0.07 if progress < 1.0 else 1.0
	var start := -PI * 0.55
	var points := _arc_points(b.get_center(), (b.size * 0.5 + Vector2(10.0, 10.0)) * pulse, start, start + TAU * minf(1.0, progress * 1.4), -0.06, 72)
	c.draw_polyline(points, Color("fff2dd"), 10.0, true)
	c.draw_polyline(points, Color("ed3d36"), 6.0, true)
	if progress >= 1.0:
		var at := b.get_center() + b.size * Vector2(0.32, -0.35)
		c.draw_circle(at, 12.0, Color("ed3d36"), true, -1.0, true)
		c.draw_polyline(PackedVector2Array([at + Vector2(-5.0, 0.0), at + Vector2(-1.0, 4.0), at + Vector2(6.0, -5.0)]), Color("fff7df"), 3.0, true)

static func _ellipse(c: Node2D, at: Vector2, radius: Vector2, color: Color, rot := 0.0) -> void:
	var vertices := _arc_points(at, radius, 0.0, TAU, rot, 20)
	vertices.remove_at(vertices.size() - 1)
	c.draw_colored_polygon(vertices, color)

static func _arc_points(at: Vector2, radius: Vector2, start: float, end: float, rot: float, segments: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	points.resize(segments + 1)
	for i in range(segments + 1):
		var angle := lerpf(start, end, i / float(segments))
		points[i] = at + (Vector2.from_angle(angle) * radius).rotated(rot)
	return points

static func _make_glow() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1.0, 1.0, 1.0, 0.50), Color(1.0, 1.0, 1.0, 0.0)])
	var glow := GradientTexture2D.new()
	glow.width = 64
	glow.height = 64
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	glow.gradient = gradient
	return glow

func _paint_glow(c: Node2D, at: Vector2, radius: float, color: Color) -> void:
	var half := Vector2(radius, radius)
	c.draw_texture_rect(_glow, Rect2(at - half, half * 2.0), false, color)
