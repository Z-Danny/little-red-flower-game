extends Node2D
## Small looping effects painted over an island map: steam, dust in light,
## sparkles, glows, a stage light, butterflies, drifting petals and waving flags.
## Positions are the map's source pixels; the parent scales this node.

const SWAY_SHADER := preload("res://theme/map_flag_sway.gdshader")

static var _textures: Dictionary = {}

var _groups: Dictionary = {}

func build(entries: Array, art: Texture2D, under: Node2D) -> void:
	for entry: Dictionary in entries:
		var type := String(entry.get("type", ""))
		if type == "sway":
			if art != null:
				under.add_child(_sway(entry, art))
			continue
		var node := _make(type, entry)
		if node != null:
			_group(String(entry.get("stop", ""))).add_child(node)

func _group(stop: String) -> Node2D:
	if stop.is_empty():
		return self
	if not _groups.has(stop):
		var group := Node2D.new()
		group.name = "Station_" + stop.replace("-", "_")
		add_child(group)
		_groups[stop] = group
	return _groups[stop]

func _make(type: String, entry: Dictionary) -> Node2D:
	var at := _vec(entry.get("at", [0, 0]))
	var color := Color(String(entry.get("color", "#ffffff")))
	match type:
		"steam": return _steam(at, color, int(entry.get("amount", 12)))
		"motes": return _motes(at, _vec(entry.get("extents", [40, 40])), color, int(entry.get("amount", 14)))
		"sparkle": return _sparkle(at, _vec(entry.get("extents", [40, 20])), color, int(entry.get("amount", 5)))
		"glow": return _glow(at, float(entry.get("radius", 24)), color, float(entry.get("period", 2.4)))
		"flicker": return _glow(at, float(entry.get("radius", 24)), color, float(entry.get("period", 2.4)), true)
		"spotlight": return _spotlight(at, _vec(entry.get("target", [0, 100])), color, entry)
		"flutter": return _flutter(at, _vec(entry.get("extents", [80, 40])), color, int(entry.get("amount", 3)))
		"petals": return _petals(at, _vec(entry.get("extents", [384, 960])), color, int(entry.get("amount", 24)))
		"rain": return _rain(at, _vec(entry.get("extents", [80, 70])), color, int(entry.get("amount", 18)))
		"shimmer": return _shimmer(at, _vec(entry.get("extents", [40, 20])), color, int(entry.get("amount", 7)))
	push_warning("Unknown map ambience: " + type)
	return null

func _particles(at: Vector2, amount: int, lifetime: float, texture: Texture2D) -> CPUParticles2D:
	var particles := CPUParticles2D.new()
	particles.position = at
	particles.amount = maxi(1, amount)
	particles.lifetime = lifetime
	particles.preprocess = lifetime
	particles.texture = texture
	particles.randomness = 0.4
	return particles

func _steam(at: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 2.8, _texture("dot"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 3.0
	p.direction = Vector2.UP
	p.spread = 14.0
	p.gravity = Vector2(4.0, -8.0)
	p.initial_velocity_min = 9.0
	p.initial_velocity_max = 16.0
	p.scale_amount_min = 0.45
	p.scale_amount_max = 0.65
	p.scale_amount_curve = _curve([Vector2(0, 0.45), Vector2(1, 1.8)])
	p.color = color
	p.color_ramp = _fade([0.0, 0.85, 0.0], [0.0, 0.22, 1.0])
	return p

func _motes(at: Vector2, extents: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 5.0, _texture("dot"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = extents
	p.direction = Vector2.UP
	p.spread = 180.0
	p.gravity = Vector2(0.0, 1.5)
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 6.0
	p.scale_amount_min = 0.12
	p.scale_amount_max = 0.24
	p.color = color
	p.color_ramp = _fade([0.0, 1.0, 0.0], [0.0, 0.5, 1.0])
	return p

func _sparkle(at: Vector2, extents: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 1.7, _texture("star"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = extents
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 0.0
	p.initial_velocity_max = 0.0
	p.angle_min = -20.0
	p.angle_max = 20.0
	p.scale_amount_min = 0.55
	p.scale_amount_max = 0.9
	p.scale_amount_curve = _curve([Vector2(0, 0), Vector2(0.45, 1), Vector2(1, 0)])
	p.color = color
	return p

func _flutter(at: Vector2, extents: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 7.0, _texture("wing"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = extents
	p.spread = 180.0
	p.gravity = Vector2(0.0, -1.0)
	p.initial_velocity_min = 7.0
	p.initial_velocity_max = 13.0
	p.angular_velocity_min = -40.0
	p.angular_velocity_max = 40.0
	p.tangential_accel_min = -12.0
	p.tangential_accel_max = 12.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 0.8
	p.color = color
	p.color_ramp = _fade([0.0, 1.0, 1.0, 0.0], [0.0, 0.12, 0.85, 1.0])
	return p

func _petals(at: Vector2, extents: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 10.0, _texture("petal"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = extents
	p.direction = Vector2(1, 1)
	p.spread = 35.0
	p.gravity = Vector2(3.0, 5.0)
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 10.0
	p.angle_min = 0.0
	p.angle_max = 360.0
	p.angular_velocity_min = -60.0
	p.angular_velocity_max = 60.0
	p.scale_amount_min = 0.35
	p.scale_amount_max = 0.55
	p.color = color
	p.color_ramp = _fade([0.0, 0.85, 0.85, 0.0], [0.0, 0.1, 0.85, 1.0])
	return p

func _rain(at: Vector2, extents: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 0.65, _texture("streak"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = extents
	p.direction = Vector2(-0.28, 1.0)
	p.spread = 3.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 120.0
	p.initial_velocity_max = 175.0
	p.angle_min = 16.0
	p.angle_max = 16.0
	p.scale_amount_min = 0.55
	p.scale_amount_max = 0.95
	p.color = color
	p.color_ramp = _fade([0.0, 0.8, 0.0], [0.0, 0.3, 1.0])
	p.material = _additive()
	return p

func _shimmer(at: Vector2, extents: Vector2, color: Color, amount: int) -> Node2D:
	var p := _particles(at, amount, 2.1, _texture("ripple"))
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = extents
	p.direction = Vector2.RIGHT
	p.spread = 8.0
	p.gravity = Vector2.ZERO
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 7.0
	p.scale_amount_min = 0.55
	p.scale_amount_max = 1.0
	p.color = color
	p.color_ramp = _fade([0.0, 0.85, 0.0], [0.0, 0.45, 1.0])
	p.material = _additive()
	return p

func _glow(at: Vector2, radius: float, color: Color, period: float, flicker := false) -> Node2D:
	var sprite := Sprite2D.new()
	sprite.texture = _texture("soft")
	sprite.position = at
	sprite.scale = Vector2.ONE * radius * 2.0 / 64.0
	sprite.material = _additive()
	sprite.modulate = Color(color, 0.35)
	sprite.ready.connect(func() -> void:
		var tween := sprite.create_tween().set_loops()
		if flicker:
			tween.tween_property(sprite, "modulate:a", 0.88, period * 0.20)
			tween.tween_property(sprite, "modulate:a", 0.18, 0.09)
			tween.tween_property(sprite, "modulate:a", 0.76, 0.12)
			tween.tween_property(sprite, "modulate:a", 0.46, period * 0.38)
			tween.tween_property(sprite, "modulate:a", 0.08, period * 0.24)
		else:
			tween.tween_property(sprite, "modulate:a", 0.95, period * 0.5).set_trans(Tween.TRANS_SINE)
			tween.tween_property(sprite, "modulate:a", 0.35, period * 0.5).set_trans(Tween.TRANS_SINE)
	, CONNECT_ONE_SHOT)
	return sprite

func _spotlight(at: Vector2, target: Vector2, color: Color, entry: Dictionary) -> Node2D:
	var beam := Polygon2D.new()
	var length := at.distance_to(target)
	var top := float(entry.get("top_width", 18))
	var bottom := float(entry.get("bottom_width", 140))
	beam.polygon = PackedVector2Array([Vector2(-top * 0.5, 0), Vector2(top * 0.5, 0), Vector2(bottom * 0.5, length), Vector2(-bottom * 0.5, length)])
	beam.vertex_colors = PackedColorArray([Color(color, 0.42), Color(color, 0.42), Color(color, 0.0), Color(color, 0.0)])
	beam.material = _additive()
	beam.position = at
	var rest := (target - at).angle() - PI * 0.5
	var sway := deg_to_rad(float(entry.get("sway_degrees", 7)))
	beam.rotation = rest - sway
	beam.ready.connect(func() -> void:
		var tween := beam.create_tween().set_loops()
		tween.tween_property(beam, "rotation", rest + sway, 2.6).set_trans(Tween.TRANS_SINE)
		tween.tween_property(beam, "rotation", rest - sway, 2.6).set_trans(Tween.TRANS_SINE)
	, CONNECT_ONE_SHOT)
	return beam

func _sway(entry: Dictionary, art: Texture2D) -> Node2D:
	var rect: Array = entry.get("rect", [0, 0, 1, 1])
	var region := Rect2(rect[0], rect[1], rect[2], rect[3])
	var sprite := Sprite2D.new()
	sprite.texture = art
	sprite.centered = false
	sprite.region_enabled = true
	sprite.region_rect = region
	sprite.position = region.position
	var size := Vector2(art.get_size())
	var material := ShaderMaterial.new()
	material.shader = SWAY_SHADER
	material.set_shader_parameter("region", Vector4(region.position.x / size.x, region.position.y / size.y, region.size.x / size.x, region.size.y / size.y))
	material.set_shader_parameter("speed", float(entry.get("speed", 3.2)))
	sprite.material = material
	return sprite

func _additive() -> CanvasItemMaterial:
	var material := CanvasItemMaterial.new()
	material.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return material

static func _vec(value: Variant) -> Vector2:
	return Vector2(float(value[0]), float(value[1])) if value is Array and value.size() >= 2 else Vector2.ZERO

static func _curve(points: Array) -> Curve:
	var curve := Curve.new()
	for point: Vector2 in points:
		curve.add_point(point)
	return curve

static func _fade(alphas: Array, offsets: Array) -> Gradient:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array(offsets)
	var colors := PackedColorArray()
	for alpha: float in alphas:
		colors.append(Color(1, 1, 1, alpha))
	gradient.colors = colors
	return gradient

## Procedural soft shapes keep the effects free of extra image files.
static func _texture(kind: String) -> Texture2D:
	if _textures.has(kind):
		return _textures[kind]
	var size := 64 if kind == "soft" else 32
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var center := Vector2(size, size) * 0.5
	for y in size:
		for x in size:
			var d := (Vector2(x, y) + Vector2(0.5, 0.5) - center) / (size * 0.5)
			var a := 0.0
			match kind:
				"dot": a = clampf(1.0 - d.length(), 0.0, 1.0)
				"soft": a = pow(clampf(1.0 - d.length(), 0.0, 1.0), 1.6)
				"star": a = clampf(1.0 - d.length(), 0.0, 1.0) * clampf(1.0 - absf(d.x * d.y) * 14.0, 0.0, 1.0)
				"petal": a = clampf(1.0 - Vector2(d.x, d.y * 1.8).length(), 0.0, 1.0) * 1.6
				"streak": a = clampf(1.0 - Vector2(d.x * 11.0, d.y).length(), 0.0, 1.0)
				"ripple": a = clampf(1.0 - Vector2(d.x, d.y * 8.0).length(), 0.0, 1.0)
				"wing":
					var left := Vector2(d.x + 0.38, d.y * 1.3).length()
					var right := Vector2(d.x - 0.38, d.y * 1.3).length()
					a = clampf((0.5 - minf(left, right)) * 6.0, 0.0, 1.0)
			image.set_pixel(x, y, Color(1, 1, 1, clampf(a, 0.0, 1.0)))
	var texture := ImageTexture.create_from_image(image)
	_textures[kind] = texture
	return texture
