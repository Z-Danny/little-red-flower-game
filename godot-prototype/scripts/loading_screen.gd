extends ColorRect

const SIDE_EYE := preload("res://assets/home_menu/loading-flower-side-eye.webp")
const POINT := preload("res://assets/home_menu/loading-flower-point.webp")

var _reaction: Tween

func begin() -> void:
	set_message("下一站，轮到你了", "")
	_side_eye()
	show()
	grab_focus()
	if OS.has_feature("web"):
		var window := JavaScriptBridge.get_interface("window")
		if window != null and window.matchMedia("(prefers-reduced-motion: reduce)").matches:
			return

	_reaction = create_tween().set_loops()
	_reaction.tween_interval(0.17)
	_reaction.tween_callback(_point)
	_reaction.tween_property(%Mascot, "scale", Vector2.ONE, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_reaction.tween_interval(0.72)
	_reaction.tween_callback(_side_eye)
	_reaction.tween_interval(0.26)

func finish() -> void:
	if _reaction != null:
		_reaction.kill()
		_reaction = null
	hide()

func set_message(title: String, detail: String) -> void:
	%Heading.text = title
	set_status(detail)

func set_status(detail: String) -> void:
	%Status.text = detail

func _side_eye() -> void:
	%Mascot.texture = SIDE_EYE
	%Mascot.scale = Vector2.ONE

func _point() -> void:
	%Mascot.texture = POINT
	%Mascot.scale = Vector2(1.11, 1.11)
