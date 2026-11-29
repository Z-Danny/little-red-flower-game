extends Control

signal begin
signal test_run
signal settings_requested
signal ranking_requested
signal island_selection_requested
signal journal_requested
signal medals_requested
signal construction_requested
signal messages_requested

const Painted = preload("res://scripts/painted_chrome.gd")
const PRIMARY = preload("res://assets/home_menu/primary.webp")
const SECONDARY = preload("res://assets/restored_ui/title-secondary.webp")
const INK := Color("fff4cf")
const PLAY_STATES := [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]

@onready var _play: Button = %Play
@onready var _play_height := _play.position.y
@onready var _shortcuts: Array[TextureButton] = [%ChooseIsland, %Journal, %Construction, %Ranking, %Medals, %Messages, %Settings]
var _press_motion: Tween
var _starting := false

func _ready() -> void:
	Painted.action(_play, PRIMARY, Color("382615"))
	%PlayMigrated.visible = OS.has_feature("editor")
	if %PlayMigrated.visible:
		Painted.action(%PlayMigrated, SECONDARY, INK)
		%PlayMigrated.pressed.connect(func() -> void: test_run.emit())
	for icon in _shortcuts:
		icon.button_down.connect(func() -> void: icon.modulate = Color("d9c7a5"))
		icon.button_up.connect(func() -> void: icon.modulate = Color.WHITE)
	_play.button_down.connect(_sink_play.bind(true))
	_play.button_up.connect(_sink_play.bind(false))
	_play.pressed.connect(_play_then_begin)
	%Settings.pressed.connect(settings_requested.emit)
	%Ranking.pressed.connect(ranking_requested.emit)
	%ChooseIsland.pressed.connect(island_selection_requested.emit)
	%Journal.pressed.connect(journal_requested.emit)
	%Medals.pressed.connect(medals_requested.emit)
	%Construction.pressed.connect(construction_requested.emit)
	%Messages.pressed.connect(messages_requested.emit)
	_animate_idle()

func show_seeds(count: int) -> void:
	%SeedCount.text = "× %d" % count
	%SeedCounter.accessibility_name = "种子 %d 颗" % count

func show_unread(count: int) -> void:
	%MessageBadge.visible = count > 0
	%Messages.accessibility_name = "消息，%d 条未读" % count if count > 0 else "消息"

func _sink_play(down: bool) -> void:
	if _starting:
		return
	_animate_press(down)

func _play_then_begin() -> void:
	if _starting:
		return
	_starting = true
	_set_shortcuts_disabled(true)
	# Fast taps can release before the first down frame is drawn.
	_play.position.y = maxf(_play.position.y, _play_height + 4.0)
	_animate_press(false)
	await _press_motion.finished
	_starting = false
	_set_shortcuts_disabled(false)
	begin.emit()

func _set_shortcuts_disabled(disabled: bool) -> void:
	for icon in _shortcuts:
		icon.disabled = disabled
	%PlayMigrated.disabled = disabled

func _animate_press(down: bool) -> void:
	if is_instance_valid(_press_motion):
		_press_motion.kill()
	%PlayShine.visible = not down
	_press_motion = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if down:
		_press_motion.tween_property(_play, "position:y", _play_height + 7.0, 0.10)
		_press_motion.parallel().tween_property(_play, "scale", Vector2(0.97, 0.97), 0.10)
	else:
		_press_motion.tween_property(_play, "position:y", _play_height - 5.0, 0.13)
		_press_motion.parallel().tween_property(_play, "scale", Vector2(1.025, 1.025), 0.13)
		_press_motion.tween_property(_play, "position:y", _play_height, 0.10)
		_press_motion.parallel().tween_property(_play, "scale", Vector2.ONE, 0.10)

func _animate_idle() -> void:
	var glint := create_tween().set_loops()
	glint.tween_interval(2.0)
	glint.tween_property(%PlayShine, "modulate:a", 0.82, 0.28)
	glint.tween_property(%PlayShine, "modulate:a", 0.0, 0.46)

func update_progress(flowers: int) -> void:
	_set_challenge("继续游戏" if flowers > 0 else "开始游戏", "")

func update_challenge(level_name: String, continuing: bool) -> void:
	_set_challenge("继续挑战" if continuing else "开始游戏", level_name)

func _set_challenge(action: String, level_name: String) -> void:
	var has_level := not level_name.is_empty()
	_play.text = action
	_play.tooltip_text = level_name
	_play.accessibility_name = "%s，%s" % [action, level_name] if has_level else action
	%ChallengeName.text = level_name
	%ChallengeName.visible = has_level
	for state in PLAY_STATES:
		var style := _play.get_theme_stylebox(state)
		style.content_margin_bottom = 32.0 if has_level else 0.0
