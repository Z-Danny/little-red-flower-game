extends Node

var _seed: TextureRect
var _flower: TextureRect
var _reduced_motion: bool
var _seed_angle := 0.0
var _flower_angle := 0.0
var _seed_motion: Tween
var _flower_motion: Tween

func _init(seed: TextureRect, flower: TextureRect, reduced_motion: bool) -> void:
	_seed = seed
	_flower = flower
	_reduced_motion = reduced_motion

static func prefers_reduced_motion() -> bool:
	if not OS.has_feature("web"):
		return false
	var browser := JavaScriptBridge.get_interface("window")
	if browser == null or browser.matchMedia == null:
		return false
	var preference: JavaScriptObject = browser.matchMedia("(prefers-reduced-motion: reduce)")
	return preference != null and bool(preference.matches)

func _ready() -> void:
	_start()

func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_DISABLED:
		_stop()
	elif what == NOTIFICATION_ENABLED or what == NOTIFICATION_UNPAUSED:
		_start.call_deferred()

func _start() -> void:
	if not is_inside_tree() or _reduced_motion or is_instance_valid(_seed_motion):
		return
	_seed_angle = _seed.rotation
	_flower_angle = _flower.rotation
	_seed.pivot_offset = _seed.size * Vector2(0.46, 0.92)
	_flower.pivot_offset = _flower.size * Vector2(0.5, 0.9)
	_seed_motion = swing_at_energy_speed(create_tween(), _seed, 6.0)
	_flower_motion = _swing(create_tween(), _flower, 5.0, 0.55)

static func swing_at_energy_speed(tween: Tween, art: TextureRect, degrees: float) -> Tween:
	return _swing(tween, art, degrees, 0.48)

static func _swing(tween: Tween, art: TextureRect, degrees: float, quarter_cycle: float) -> Tween:
	var center := art.rotation
	var amplitude := deg_to_rad(degrees)
	tween.set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(art, "rotation", center + amplitude, quarter_cycle)
	tween.tween_property(art, "rotation", center - amplitude, quarter_cycle * 2.0)
	tween.tween_property(art, "rotation", center, quarter_cycle)
	return tween

func _stop() -> void:
	if not is_instance_valid(_seed_motion):
		return
	_seed_motion.kill()
	_flower_motion.kill()
	_seed_motion = null
	_flower_motion = null
	_seed.rotation = _seed_angle
	_flower.rotation = _flower_angle
