extends Node2D
## Small optical effects anchored to a photographed scene and driven by active play time.

const Pack = preload("res://scripts/hunt_runner/hunt_pack.gd")
const Rules = preload("res://scripts/hunt_runner/hunt_rules.gd")
const OPTICAL_SHADER = preload("res://scripts/hunt_runner/hunt_combustion.gdshader")

var _materials: Array[ShaderMaterial] = []
var _attempt: Rules
var _last_elapsed_ms := -1.0
var _motion_ms := 0.0

func build(pack: Pack) -> void:
	var effects: Dictionary = pack.skin.get("effects", {})
	for source: Dictionary in effects["localFireSources"]:
		var area := Pack.box(source)
		var anchor: Array = source.get("anchor", [0.5, 0.9])
		var material := ShaderMaterial.new()
		material.shader = OPTICAL_SHADER
		material.set_shader_parameter("mode", Pack.LOCAL_FIRE_MODES[source["kind"]])
		material.set_shader_parameter("permission", pack.texture("localFireMask"))
		material.set_shader_parameter("scene_tex", pack.texture("scene"))
		material.set_shader_parameter("art_origin", area.position)
		material.set_shader_parameter("art_size", area.size)
		material.set_shader_parameter("world_size", Vector2(pack.world_size))
		material.set_shader_parameter("anchor", Vector2(float(anchor[0]), float(anchor[1])))
		material.set_shader_parameter("strength", float(source.get("strength", 1.0)))
		material.set_shader_parameter("drift", float(source.get("drift", 0.0)))
		material.set_shader_parameter("seed_offset", float(_materials.size()) * 0.79)
		_materials.append(material)
		var region := ColorRect.new()
		region.name = "%s%d" % [str(source["kind"]).capitalize(), _materials.size()]
		region.set_meta(&"page_layout_excluded", true)
		region.mouse_filter = Control.MOUSE_FILTER_IGNORE
		region.material = material
		region.position = area.position
		region.size = area.size
		add_child(region)
	visibility_changed.connect(func() -> void: _last_elapsed_ms = -1.0)

func tick_view(run: Rules, suspended: bool) -> void:
	var playing := run.phase == Rules.Phase.PLAYING
	visible = playing
	if run != _attempt:
		_attempt = run
		_motion_ms = 0.0
		_last_elapsed_ms = -1.0
	if playing and not suspended and _last_elapsed_ms >= 0.0 and run.penalty_age_ms != 0.0:
		_motion_ms += clampf(run.elapsed_ms - _last_elapsed_ms, 0.0, 100.0)
	_last_elapsed_ms = run.elapsed_ms
	for material in _materials:
		material.set_shader_parameter("motion_seconds", _motion_ms * 0.001)
