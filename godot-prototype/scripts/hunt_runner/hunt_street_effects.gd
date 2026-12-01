extends Node2D
## Ambient layers for a street panorama. Only the authored object, light, rain
## or video layer is animated. Everything shares the world's camera transform.

const Pack = preload("res://scripts/hunt_runner/hunt_pack.gd")
const Rules = preload("res://scripts/hunt_runner/hunt_rules.gd")
const WhirlpoolMatte = preload("res://scripts/hunt_runner/hunt_street_whirlpool.gdshader")

class PaintLayer extends Node2D:
	var painter: Callable
	func _draw() -> void:
		painter.call(self)

var _pack: Pack
var _world_size: Vector2
var _settings: Dictionary
var _props: Array[Dictionary] = []
var _moving_targets: Array[Dictionary] = []
var _lights: Array[Dictionary] = []
var _rain_seeds: Array[Vector4] = []
var _ink: PaintLayer
var _video: VideoStreamPlayer
var _last_run: Rules
var _last_elapsed := 0.0
var _time := 0.0
var _reduced_motion := false
var _suspended := false
var _playing := false

func build(pack: Pack, foreground: Node2D, reduced_motion: bool) -> void:
	name = "StreetEffects"
	_pack = pack
	_world_size = Vector2(pack.world_size)
	_settings = pack.skin.get("effects", {}).get("street", {})
	_reduced_motion = reduced_motion
	if foreground != null:
		_set_scenery(foreground)
		_set_props(foreground)
	_set_lights()
	if not _reduced_motion:
		_add_whirlpool()
		_set_rain()
	_ink = PaintLayer.new()
	_ink.name = "LightAndRain"
	_ink.painter = _draw_atmosphere
	add_child(_ink)
	visibility_changed.connect(_sync_video)

func _set_scenery(foreground: Node2D) -> void:
	var scenery: Dictionary = _settings.get("scenery", {})
	var placement := 0
	for id: String in scenery:
		var tile := _pack.texture("streetLayer:" + id)
		var box := Pack.box(scenery[id])
		if tile == null or Vector2i(tile.get_size()) != Vector2i(box.size) or not Rect2(Vector2.ZERO, _world_size).encloses(box):
			continue
		var sprite := Sprite2D.new()
		sprite.name = id.validate_node_name()
		sprite.texture = tile
		sprite.centered = false
		sprite.position = box.position
		foreground.add_child(sprite)
		foreground.move_child(sprite, placement)
		placement += 1

func _set_props(foreground: Node2D) -> void:
	var authored: Dictionary = _settings.get("props", {})
	for id: String in authored:
		var sprite := foreground.get_node_or_null(NodePath(id.validate_node_name())) as Sprite2D
		var spec: Dictionary = authored[id]
		if sprite == null or sprite.texture == null:
			continue
		var center := sprite.position + sprite.texture.get_size() * 0.5
		var pivot: Dictionary = spec.get("pivot", {"x": center.x, "y": center.y})
		var animation := {
			"id": id,
			"sprite": sprite,
			"rest": sprite.position,
			"pivot": Vector2(float(pivot.get("x", center.x)), float(pivot.get("y", center.y))),
			"amplitude": Vector2(float(spec.get("x", 0.0)), float(spec.get("y", 0.0))),
			"extent": Vector2(float(spec.get("scaleX", 0.0)), float(spec.get("scaleY", 0.0))),
			"angle": deg_to_rad(clampf(float(spec.get("degrees", 0.0)), -9.0, 9.0)),
			"period": maxf(0.9, float(spec.get("period", 4.0))),
			"phase": float(spec.get("phase", 0.0)),
		}
		_props.append(animation)
		if _pack.owns_target(id):
			_moving_targets.append(animation)

func exact_animated_target(point: Vector2) -> String:
	if _reduced_motion or not point.is_finite():
		return ""
	for target in _moving_targets:
		var sprite: Sprite2D = target.sprite
		var local := sprite.transform.affine_inverse() * point
		if not Rect2(Vector2.ZERO, sprite.texture.get_size()).has_point(local):
			continue
		var original: Vector2 = target.rest + local
		if _pack.exact_hit(original) == target.id:
			return target.id
	return ""

func _set_lights() -> void:
	var authored: Dictionary = _settings.get("lights", {})
	for id: String in authored:
		var spec: Dictionary = authored[id]
		var box := Pack.box(spec.get("box", {}))
		var texture := _pack.texture("streetLight:" + id)
		if texture == null or not box.has_area():
			continue
		_lights.append({
			"texture": texture,
			"box": box,
			"tint": Color.from_string(str(spec.get("tint", "#ffffff")), Color.WHITE),
			"strength": clampf(float(spec.get("strength", 0.85)), 0.0, 1.0),
			"period": maxf(1.4, float(spec.get("period", 4.6))),
			"phase": float(spec.get("phase", 0.0)),
			"flicker": bool(spec.get("flicker", false)),
		})

func _set_rain() -> void:
	if not bool(_settings.get("rain", true)):
		return
	var density := clampi(int(_settings.get("rainDensity", 175)), 0, 320)
	# Author at panorama scale. Wrapping happens outside the photo, independently
	# in each distance band, so a pan never exposes the edge of an effect tile.
	var rng := RandomNumberGenerator.new()
	rng.seed = 147315
	for index in density:
		var depth := float(index % 3) / 2.0
		_rain_seeds.append(Vector4(rng.randf(), rng.randf(), depth, rng.randf()))

func _add_whirlpool() -> void:
	var spec: Dictionary = _settings.get("whirlpool", {})
	var box := Pack.box(spec.get("box", {}))
	var clip := _pack.assets.get("streetWhirlpoolVideo") as VideoStream
	if clip == null or not box.has_area():
		return
	_video = VideoStreamPlayer.new()
	_video.name = "WhirlpoolVideo"
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video.position = box.position
	_video.size = box.size
	_video.expand = true
	_video.loop = true
	_video.volume = 0.0
	_video.stream = clip
	var material := ShaderMaterial.new()
	material.shader = WhirlpoolMatte
	var permission := _pack.texture(str(spec.get("mask", "streetWhirlpoolMask")))
	if permission != null:
		material.set_shader_parameter("matte", permission)
		material.set_shader_parameter("uses_matte", true)
	material.set_shader_parameter("opacity", clampf(float(spec.get("opacity", 0.98)), 0.0, 1.0))
	material.set_shader_parameter("feather", clampf(float(spec.get("feather", 0.18)), 0.06, 0.95))
	_video.material = material
	_video.hide()
	add_child(_video)

func tick_view(run: Rules, suspended: bool, ending: bool) -> void:
	_suspended = suspended
	_playing = run.phase == Rules.Phase.PLAYING and not ending
	if _last_run != run:
		_time = 0.0
		_last_run = run
		if _video != null:
			_video.stop()
			_video.hide()
	elif _playing and not _suspended and run.penalty_age_ms != 0.0:
		# A wrong answer deducts time without skipping the weather loop.
		_time += clampf(run.elapsed_ms - _last_elapsed, 0.0, 100.0) * 0.001
	_last_elapsed = run.elapsed_ms
	if not _reduced_motion:
		_update_props()
	_sync_video()
	_ink.queue_redraw()

func set_suspended(suspended: bool) -> void:
	_suspended = suspended
	_sync_video()

func _sync_video() -> void:
	if _video == null:
		return
	if not _playing or not is_visible_in_tree():
		if _video.is_playing():
			_video.stop()
		_video.hide()
		return
	if not _suspended and not _video.is_playing():
		_video.play()
	_video.paused = _suspended
	# A VideoStreamPlayer initially has no decoded texture. Do not cover the
	# original drain with a black flash while awaiting its first frame.
	_video.visible = _video.is_playing() and (_video.visible or _video.stream_position > 0.0)

func _update_props() -> void:
	for prop in _props:
		var sprite: Sprite2D = prop.sprite
		var angle := TAU * _time / float(prop.period) + float(prop.phase)
		var gust := sin(angle) * 0.76 + cos(angle * 1.7 + 1.1) * 0.24
		var sway := sin(angle + 0.7)
		var pivot: Vector2 = prop.pivot
		var scale_delta: Vector2 = prop.extent
		var amplitude: Vector2 = prop.amplitude
		var rest: Vector2 = prop.rest
		sprite.rotation = float(prop.angle) * gust
		sprite.scale = Vector2.ONE + scale_delta * gust
		sprite.position = pivot + ((rest - pivot) * sprite.scale).rotated(sprite.rotation) + amplitude * sway

func _draw_atmosphere(c: Node2D) -> void:
	if not _playing:
		return
	for light in _lights:
		var strength: float = light.strength
		if not _reduced_motion:
			var phase := fposmod(_time / float(light.period) + float(light.phase), 1.0)
			strength *= _light_level(phase) if bool(light.flicker) else 0.53 + 0.43 * sin(TAU * phase)
		var tint: Color = light.tint
		tint.a *= strength
		c.draw_texture_rect(light.texture, light.box, false, tint)
	if not _rain_seeds.is_empty():
		_draw_rain(c)

static func _light_level(phase: float) -> float:
	# Two irregular dips like a damaged sign ballast, with dark intervals rather
	# than bright full-screen flashes.
	var first := 1.0 - smoothstep(0.028, 0.061, absf(phase - 0.25))
	var second := 1.0 - smoothstep(0.050, 0.116, absf(phase - 0.69))
	var stumble := 1.0 - smoothstep(0.014, 0.027, absf(phase - 0.79))
	return clampf(0.93 + 0.07 * sin(TAU * phase) - 0.78 * first - 0.70 * second - 0.56 * stumble, 0.08, 1.0)

func _draw_rain(c: Node2D) -> void:
	var area := _world_size + Vector2(84.0, 54.0)
	var glints := PackedVector2Array()
	var glint_colors := PackedColorArray()
	var lines := PackedVector2Array()
	var colors := PackedColorArray()
	for seed in _rain_seeds:
		var depth := seed.z
		var speed := lerpf(240.0, 800.0, depth)
		var lean := lerpf(0.23, 0.35, depth)
		var travel := _time * speed
		var origin := Vector2(
			fposmod(seed.x * area.x - travel * lean, area.x) - 35.0,
			fposmod(seed.y * area.y + travel, area.y) - 25.0
		)
		var length := lerpf(11.0, 39.0, depth) + seed.w * 10.0
		var tip := origin + Vector2(-lean, 1.0) * length
		var alpha := lerpf(0.10, 0.41, depth) * (0.70 + 0.30 * seed.w)
		lines.append(origin)
		lines.append(tip)
		colors.append(Color(0.77, 0.86, 0.94, alpha))
		if depth > 0.9:
			glints.append(tip - Vector2(-lean, 1.0) * 5.0)
			glints.append(tip + Vector2(-lean, 1.0) * 1.5)
			glint_colors.append(Color(0.83, 0.90, 0.95, alpha * 0.87))
	c.draw_multiline_colors(lines, colors, 1.0, true)
	if not glints.is_empty():
		c.draw_multiline_colors(glints, glint_colors, 1.35, true)
