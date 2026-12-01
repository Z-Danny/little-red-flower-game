extends ColorRect

signal closed
signal refill_requested

const Seeds = preload("res://scripts/journey_seeds.gd")
const REFILL_AMOUNT := 5

var _wallet: Seeds
var _profile_id: String

func _ready() -> void:
	%Close.pressed.connect(closed.emit)
	%Buy.pressed.connect(refill_requested.emit)

func setup(wallet: Seeds, profile_id: String, insufficient: bool) -> void:
	_wallet = wallet
	_profile_id = profile_id
	var refill_minutes := int(wallet.refill_seconds / 60.0)
	%Rule.text = "每 %d 分钟恢复" % refill_minutes
	%ClockMinutes.text = str(refill_minutes)
	%Title.accessibility_name = "体力不足，能量补给站" if insufficient else "能量补给站"
	%Amount.text = str(REFILL_AMOUNT)
	_refresh_status()
	%RefreshTimer.timeout.connect(_refresh_status)
	%RefreshTimer.start()
	%Close.grab_focus(true)

func _refresh_status() -> void:
	var at := Seeds.now()
	var seconds := _wallet.seconds_to_next(_profile_id, at)
	%RefillCountdown.text = "体力已满" if seconds == 0 else "%02d:%02d 后恢复 1 点" % [seconds / 60, seconds % 60]
	var can_refill := _wallet.count(_profile_id, at) == 0
	if can_refill == %Buy.disabled:
		%Buy.text = "免费领取 %d 点体力" % REFILL_AMOUNT if can_refill else "体力用完后可领取"
		%Buy.accessibility_name = %Buy.text
	%Buy.disabled = not can_refill

func show_save_error() -> void:
	%Buy.text = "保存失败，点击重试"
	%Buy.accessibility_name = %Buy.text

func _gui_input(event: InputEvent) -> void:
	var released := false
	if event is InputEventMouseButton:
		released = event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	elif event is InputEventScreenTouch:
		released = not event.pressed and not event.canceled
	if released and not $Card.get_rect().has_point(event.position):
		accept_event()
		closed.emit()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		closed.emit()
