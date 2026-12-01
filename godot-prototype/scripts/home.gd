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
signal energy_requested

const Painted = preload("res://scripts/painted_chrome.gd")
const Seeds = preload("res://scripts/journey_seeds.gd")
const WalletIdleMotion = preload("res://scripts/wallet_idle_motion.gd")
const PRIMARY = preload("res://assets/home_menu/start-enamel.webp")
const ISLAND_ENAMEL = preload("res://assets/home_menu/choose-island-enamel-oat.webp")
const SECONDARY = preload("res://assets/restored_ui/title-secondary.webp")
const INK := Color("fff4cf")
const PRESS_TINT := Color("d9c7a5")
const PLAY_STATES := [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]

@onready var _play: Button = %Play
@onready var _choose_island: Button = %ChooseIsland
@onready var _play_height := _play.position.y
var _play_idle: Tween
var _reduce_idle_motion := false
var _activating_button: BaseButton

func _ready() -> void:
	Painted.action(_play, PRIMARY, Color("382615"))
	Painted.action(_choose_island, ISLAND_ENAMEL, Color("382615"))
	%PlayMigrated.visible = OS.has_feature("editor")
	if %PlayMigrated.visible:
		Painted.action(%PlayMigrated, SECONDARY, INK)
		_bind_press(%PlayMigrated, test_run)
	_play.button_down.connect(_stop_play_idle)
	_play.button_up.connect(_start_play_idle.call_deferred)
	_bind_press(_play, begin)
	_bind_press(_choose_island, island_selection_requested)
	_bind_press(%Journal, journal_requested)
	_bind_press(%Construction, construction_requested)
	_bind_press(%Ranking, ranking_requested)
	_bind_press(%Medals, medals_requested)
	_bind_press(%Messages, messages_requested)
	_bind_press(%Settings, settings_requested)
	%SeedCounter.pressed.connect(func() -> void:
		if not is_instance_valid(_activating_button):
			energy_requested.emit()
	)
	_reduce_idle_motion = WalletIdleMotion.prefers_reduced_motion()
	add_child(WalletIdleMotion.new(%SeedCounter.get_node("SeedArt"), $HeaderControls/FlowerCounter/FlowerArt, _reduce_idle_motion))
	var construction_halo := %ConstructionHalo.material as ShaderMaterial
	construction_halo.set_shader_parameter("animate_halo", not _reduce_idle_motion)
	_animate_idle()
	_start_play_idle()

func _notification(what: int) -> void:
	if not is_node_ready():
		return
	if what == NOTIFICATION_DISABLED:
		_stop_play_idle()
	elif what == NOTIFICATION_ENABLED or what == NOTIFICATION_UNPAUSED:
		_start_play_idle.call_deferred()

func prepare_layout_editing() -> void:
	_stop_play_idle()

func _start_play_idle() -> void:
	if process_mode == Node.PROCESS_MODE_DISABLED or is_instance_valid(_activating_button) or _reduce_idle_motion or _play.button_pressed or is_instance_valid(_play_idle):
		return
	_play_height = _play.position.y
	_play_idle = create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_play_idle.tween_interval(2.8)
	for bounce in range(2):
		_play_idle.tween_property(_play, "position:y", _play_height - 3.0, 0.13)
		_play_idle.parallel().tween_property(_play, "scale", Vector2(1.015, 1.015), 0.13)
		_play_idle.tween_property(_play, "position:y", _play_height, 0.15)
		_play_idle.parallel().tween_property(_play, "scale", Vector2.ONE, 0.15)
		if bounce == 0:
			_play_idle.tween_interval(0.09)

func _stop_play_idle() -> void:
	if is_instance_valid(_play_idle):
		_play_idle.kill()
		_play_idle = null
		_play.position.y = _play_height
		_play.scale = Vector2.ONE

func show_wallet(flowers: int) -> void:
	%FlowerCount.text = str(flowers)
	%FlowerCounter.accessibility_name = "剩余 %d 朵小红花" % flowers

func watch_seeds(wallet: Seeds, profile_id: String) -> void:
	%SeedCounter.watch_seeds(wallet, profile_id)

func show_unread(count: int) -> void:
	%MessageBadge.visible = count > 0
	%Messages.accessibility_name = "消息，%d 条未读" % count if count > 0 else "消息"

func _bind_press(button: BaseButton, action: Signal) -> void:
	if button is TextureButton:
		button.button_down.connect(func() -> void: button.modulate = PRESS_TINT)
		button.button_up.connect(func() -> void:
			if button != _activating_button:
				button.modulate = Color.WHITE
		)
	button.pressed.connect(_activate_button.bind(button, action))

func _activate_button(button: BaseButton, action: Signal) -> void:
	if is_instance_valid(_activating_button):
		return
	_activating_button = button
	_stop_play_idle()
	button.modulate = PRESS_TINT
	var motion := create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	motion.tween_interval(0.032)
	motion.tween_property(button, "modulate", Color.WHITE, 0.068)
	await motion.finished
	_activating_button = null
	if is_visible_in_tree() and process_mode != Node.PROCESS_MODE_DISABLED:
		action.emit()
		if is_inside_tree():
			_start_play_idle()

func _animate_idle() -> void:
	var glint := create_tween().set_loops()
	glint.tween_interval(2.0)
	glint.tween_property(%PlayShine, "modulate:a", 0.82, 0.28)
	glint.parallel().tween_property(%IslandShine, "modulate:a", 0.82, 0.28)
	glint.tween_property(%PlayShine, "modulate:a", 0.0, 0.46)
	glint.parallel().tween_property(%IslandShine, "modulate:a", 0.0, 0.46)

func update_progress(flowers: int) -> void:
	_set_challenge("继续游戏" if flowers > 0 else "开始挑战", "")

func update_challenge(level_name: String, continuing: bool) -> void:
	_set_challenge("继续挑战" if continuing else "开始挑战", level_name)

func _set_challenge(action: String, level_name: String) -> void:
	var has_level := not level_name.is_empty()
	_play.text = action
	_play.tooltip_text = level_name
	_play.accessibility_name = "%s，%s" % [action, level_name] if has_level else action
	%ChallengeName.text = level_name
	%ChallengeName.visible = has_level
	for state in PLAY_STATES:
		var style := _play.get_theme_stylebox(state)
		style.content_margin_bottom = 26.0 if has_level else 0.0
