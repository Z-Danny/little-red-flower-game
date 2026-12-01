extends ColorRect

var _resume: Callable
var _restart: Callable
var _active := false
var _previous_pause := false
var _quit_on_back := true

static func install(host: Node, resume: Callable, restart: Callable = Callable()) -> ColorRect:
	var layer := CanvasLayer.new()
	layer.name = "PauseLayer"
	layer.layer = 90
	host.add_child(layer)
	var dialog = load("res://scenes/pause_dialog.tscn").instantiate()
	dialog._resume = resume
	dialog._restart = restart
	layer.add_child(dialog)
	return dialog

func _ready() -> void:
	for button: Button in [$Card/Resume, $Card/Restart]:
		preload("res://scripts/painted_chrome.gd").action(button, preload("res://assets/hunt_runner/shared/ui/modal-button-v2.webp"), Color("452b16"))
		button.add_theme_color_override("font_focus_color", Color("301c0a"))
	$Card/Resume.pressed.connect(_finish.bind(false), CONNECT_DEFERRED)
	$Card/Restart.pressed.connect(_finish.bind(true), CONNECT_DEFERRED)
	visibility_changed.connect(_sync)

func _sync() -> void:
	if visible and not _active:
		_active = true
		_previous_pause = get_tree().paused
		# Canvas shaders use real time even while the simulation is paused.
		if DisplayServer.get_name() != "headless":
			var frame := get_viewport().get_texture().get_image()
			if frame != null and not frame.is_empty():
				$FrozenFrame.texture = ImageTexture.create_from_image(frame)
		_quit_on_back = get_tree().quit_on_go_back
		get_tree().quit_on_go_back = false
		get_tree().paused = true
		$Card/Resume.grab_focus()
	elif not visible:
		_release()

func _release() -> void:
	if _active:
		get_tree().paused = _previous_pause
		$FrozenFrame.texture = null
		get_tree().quit_on_go_back = _quit_on_back
		_active = false

func _exit_tree() -> void:
	_release()

func _finish(restart: bool) -> void:
	if not visible: return
	hide()
	_resume.call()
	if restart:
		if _restart.is_valid():
			_restart.call()
		else:
			get_tree().call_group("level_host", "restart_current_runner")

func _input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_finish(false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and visible and is_node_ready():
		_finish(false)
