extends Control

const STOP_ART := preload("res://assets/kitchen_signal/paddle-stop.webp")
const GO_ART := preload("res://assets/kitchen_signal/paddle-go.webp")
const MAX_ART_SIZE := 163.0

# Pose contains the horizontal scale, vertical scale, and vertical offset of the artwork.
const REST := Vector3(1.0, 1.0, 0.0)
const SQUASH := Vector3(1.06, 0.89, 6.0)
const REBOUND := Vector3(0.99, 1.017, -9.0)

var allow := false
var _held := false
var _pose := REST:
	set(value):
		_pose = value
		queue_redraw()
var _motion: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func press_down() -> void:
	if _held:
		return
	_held = true
	_start_motion()
	_motion.tween_property(self, "_pose", SQUASH, 0.05).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func release_press() -> void:
	if not _held:
		return
	_held = false
	_start_motion()
	# On a very quick tap, keep the compression visible before the rebound starts.
	if not _pose.is_equal_approx(SQUASH):
		_motion.tween_property(self, "_pose", SQUASH, 0.045).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_motion.tween_property(self, "_pose", REBOUND, 0.095).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.tween_property(self, "_pose", REST, 0.12).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func raise_sign() -> void:
	press_down()
	release_press()


func _start_motion() -> void:
	if _motion != null and _motion.is_valid():
		_motion.kill()
	_motion = create_tween()


func _draw() -> void:
	var art_size := minf(MAX_ART_SIZE, minf(size.x, size.y))
	if art_size <= 0.0:
		return
	var extent := Vector2(_pose.x, _pose.y) * art_size
	var origin := (size - extent) * 0.5 + Vector2(0.0, _pose.z)
	draw_texture_rect(GO_ART if allow else STOP_ART, Rect2(origin, extent), false)
