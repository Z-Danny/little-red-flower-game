extends Control

signal home_pressed
signal progress_pressed

const FLOWER_TRAVEL := 0.62
const FLOWER_SPACING := 0.13

var _collection: Tween
var _flying: Node2D

@onready var _progress: TextureButton = $ProgressButton
@onready var _count: Label = $ProgressButton/WalletCount

func _ready() -> void:
	$HomeButton.pressed.connect(home_pressed.emit)
	_progress.pressed.connect(progress_pressed.emit)
	for button: TextureButton in [$HomeButton, _progress]:
		button.button_down.connect(func() -> void: button.modulate = Color(0.95, 0.95, 0.95))
		button.button_up.connect(func() -> void: button.modulate = Color.WHITE)

func set_wallet(total: int) -> void:
	if is_instance_valid(_collection):
		_collection.kill()
	_collection = null
	_clear_flying()
	_draw_wallet(total)

func collect_wallet(total: int, collected: int, origin: Callable) -> void:
	var previous := maxi(0, total - collected)
	set_wallet(previous)
	# The long map has time to position the completed stop and start its bloom.
	_collection = create_tween()
	_collection.tween_interval(0.28)
	_collection.tween_callback(_fly_wallet_flowers.bind(previous, total, origin))

func _fly_wallet_flowers(previous: int, total: int, origin: Callable) -> void:
	_flying = Node2D.new()
	_flying.name = "WalletFlowers"
	_flying.z_index = 20
	add_child(_flying)
	var start: Vector2 = get_global_transform_with_canvas().affine_inverse() * origin.call()
	var target := _progress.position + _progress.size * 0.5
	var lift := clampf(absf(start.y - target.y) * 0.25, 45.0, 140.0)
	_collection = create_tween().set_parallel()
	for index in total - previous:
		var flower := Sprite2D.new()
		flower.texture = _progress.texture_normal
		flower.hide()
		_flying.add_child(flower)
		var bend := start.lerp(target, 0.43) + Vector2(-65.0 + index * 12.0, -lift)
		var delay := index * FLOWER_SPACING
		var flight := _collection.tween_method(_move_flower.bind(flower, start, bend, target), 0.0, 1.0, FLOWER_TRAVEL)
		flight.set_delay(delay).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_collection.tween_callback(_land_flower.bind(flower, previous + index + 1)).set_delay(delay + FLOWER_TRAVEL)
		_collection.tween_method(_pulse_count, 0.0, 1.0, FLOWER_SPACING).set_delay(delay + FLOWER_TRAVEL)
	_collection.chain().tween_callback(_clear_flying)

func _move_flower(progress: float, flower: Sprite2D, start: Vector2, bend: Vector2, target: Vector2) -> void:
	flower.show()
	flower.position = start.lerp(bend, progress).lerp(bend.lerp(target, progress), progress)
	flower.scale = Vector2.ONE * lerpf(48.0, 19.0, progress) / flower.texture.get_width()
	flower.modulate.a = 1.0 - smoothstep(0.77, 1.0, progress)

func _land_flower(flower: Sprite2D, new_total: int) -> void:
	flower.queue_free()
	_draw_wallet(new_total)

func _pulse_count(progress: float) -> void:
	_count.pivot_offset = _count.size * 0.5
	_count.scale = Vector2.ONE * (1.0 + sin(progress * PI) * 0.24)

func _clear_flying() -> void:
	if is_instance_valid(_flying):
		_flying.hide()
		_flying.queue_free()
	_flying = null
	_count.scale = Vector2.ONE

func _draw_wallet(total: int) -> void:
	_count.text = str(total)
	_count.add_theme_font_size_override("font_size", 25 if total < 10 else 20 if total < 100 else 16)
	var description := "可用 %d 朵小红花，打开我的进度" % total
	_progress.tooltip_text = description
	_progress.accessibility_name = description
