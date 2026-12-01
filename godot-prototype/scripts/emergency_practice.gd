extends "res://scripts/scene_actions.gd"
## Timed practice uses the scene-actions canvas and the standard hunt runner.
const MEDIA := "res://assets/emergency_practice/"
const PHOTO := Rect2(72, 90, 432, 768)
var stage_id := ""
var controls: Control
var clock_label: Label
var clip: VideoStreamPlayer
var hunt: Control
var active_handle: Button
var action: Dictionary
var origin := Vector2.ZERO
var start_point := Vector2.ZERO
var finger := -2
var reps := 0
var stage_time := 0.0
var penalty := 0.0
var normal_breath := true
var chest: ColorRect
var gauge: Label
var current_art := ""
var outcome := ""
var hunt_time := 0.0
var after_feedback := ""

var _pause_dialog: Control

func _ready() -> void:
	_pause_dialog = preload("res://scripts/pause_dialog.gd").install(self, _toggle_practice_pause)
	_rules = Catalog.read_json(_entry.content_path).levels[_entry.id]
	_design = _layer(self)
	_design.size = DESIGN
	resized.connect(_layout)
	_layout()
	var base := ColorRect.new()
	base.color = Color("#14342f")
	base.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_design, base, Rect2(Vector2.ZERO, DESIGN))
	_background = _image(_design, MEDIA + _rules.media + ".webp", PHOTO)
	_header = _paper(_design, Rect2(12, 9, 552, 73), "header")
	_label(_header, Rect2(72, 0, 308, 73), _entry.title, 26, CREAM)
	clock_label = _label(_header, Rect2(378, 0, 91, 73), "", 22, CREAM)
	var back := _button(_header, Rect2(0, 0, 70, 70), "")
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.pressed.connect(_leave)
	_pause_trigger = _button(_header, Rect2(475, 0, 70, 70), "")
	Chrome.hud(_pause_trigger, Chrome.PAUSE, "暂停")
	_pause_trigger.pressed.connect(_toggle_practice_pause)
	_footer = _paper(_design, Rect2(13, 919, 550, 94), "tray")
	_notice = _label(_footer, Rect2(18, 2, 514, 90), "", 22, CREAM, true)
	_begin_clip()

func _begin_clip(movie := "", next_step := "") -> void:
	_clear_controls()
	after_feedback = next_step
	controls = _layer(_design)
	clip = VideoStreamPlayer.new()
	clip.stream = load(MEDIA + str(_rules.media if movie.is_empty() else movie) + ".ogv")
	clip.expand = true
	clip.volume_db = -80 if _entry.get("muted", false) else 0
	clip.mouse_filter = MOUSE_FILTER_IGNORE
	_place(controls, clip, PHOTO)
	clip.finished.connect(_after_clip)
	var skip := _button(controls, Rect2(178, 854, 220, 60), "开始操作" if next_step.is_empty() else "继续")
	skip.pressed.connect(_after_clip)
	_notice.text = "观察现场" if next_step.is_empty() else "现场反馈"
	clip.play()

func _after_clip() -> void:
	if _paused or not is_instance_valid(clip):
		return
	clip.stop()
	clip = null
	_clear_controls()
	if not after_feedback.is_empty():
		if after_feedback == "win":
			_end(true, _rules.summary)
		else:
			_show_stage(after_feedback)
		return
	if _rules.media == "river":
		hunt = preload("res://scenes/hunt_runner.tscn").instantiate()
		var hunt_entry := _entry.duplicate()
		hunt_entry["restart_level"] = get_tree().call_group.bind("level_host", "restart_current_runner")
		hunt.configure(hunt_entry)
		hunt.finished.connect(_hunt_finished)
		hunt.exited.connect(_leave)
		add_child(hunt)
		hunt.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		_design.hide()
	else:
		normal_breath = randf() >= 0.5
		_show_stage("start")

func _hunt_finished(won: bool, duration: float) -> void:
	hunt_time = duration
	hunt.hide()
	hunt.queue_free()
	hunt = null
	_design.show()
	if won:
		_show_stage("start")
	else:
		_end(false, "未能及时找到三处危险行为。")

func _clear_controls() -> void:
	_reset_gesture()
	chest = null
	gauge = null
	if is_instance_valid(controls):
		controls.hide()
		controls.queue_free()
	controls = null

func _show_stage(id: String) -> void:
	_clear_controls()
	stage_id = id
	reps = 0
	stage_time = 0.0
	var step: Dictionary = _rules.stages[id]
	if current_art != step.art:
		current_art = step.art
		_background.texture = _texture(MEDIA + current_art + ".webp")
	controls = _layer(_design)
	_notice.text = step.title
	for a: Dictionary in step.actions:
		if a.has("target") and not str(a.target).is_empty():
			var zone := _paper(controls, _hit_box(a.tx, a.ty), "recipe")
			_label(zone, Rect2(Vector2.ZERO, zone.size), a.target, 21, INK)
		var handle := _button(controls, _hit_box(a.x, a.y), a.label)
		if a.has("icon"):
			handle.icon = _texture(str(a.icon))
			handle.expand_icon = true
			handle.add_theme_constant_override("icon_max_width", 42)
		handle.name = "Action_" + str(a.to).validate_node_name()
		handle.add_theme_font_size_override("font_size", 20)
		if a.has("target"):
			handle.gui_input.connect(_pick.bind(handle, a))
		else:
			handle.pressed.connect(_resolve_action.bind(a))
	if step.has("breathing"):
		chest = ColorRect.new()
		chest.color = Color("80e1c7b0")
		chest.mouse_filter = MOUSE_FILTER_IGNORE
		_place(controls, chest, Rect2(211, 482, 38, 10))
	if step.actions[0].has("swipe"):
		gauge = _label(controls, Rect2(92, 790, 392, 62), "划动距离　▱ ▱ ▱ ▱ ▱", 23, CREAM)
		gauge.add_theme_constant_override("outline_size", 5)

func _hit_box(x: float, y: float) -> Rect2:
	return Rect2(x - 78, y - 29, 156, 58)

func _pick(event: InputEvent, handle: Button, data: Dictionary) -> void:
	if _paused or _terminal or finger != -2:
		return
	if event is InputEventScreenTouch and event.pressed:
		finger = event.index
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		finger = -1
	else:
		return
	action = data
	active_handle = handle
	origin = handle.position
	start_point = _design.get_global_transform_with_canvas().affine_inverse() * handle.get_global_transform_with_canvas() * event.position
	handle.move_to_front()
	handle.accept_event()

func _input(event: InputEvent) -> void:
	if finger == -2 or _paused or _hidden or _terminal:
		return
	var release := false
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.index != finger:
			return
		if event is InputEventScreenTouch:
			if event.canceled:
				_reset_gesture()
				return
			release = not event.pressed
	elif finger == -1 and (event is InputEventMouseMotion or event is InputEventMouseButton):
		if event is InputEventMouseButton:
			release = event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	else:
		return
	var local: Vector2 = _design.get_global_transform_with_canvas().affine_inverse() * event.position
	var movement := local - start_point
	active_handle.position = origin + movement
	var force := movement.length()
	if is_instance_valid(gauge):
		gauge.text = "划动距离　" + "▰".repeat(clampi(roundi(force / 24), 0, 6))
		gauge.modulate = Color("68ed97") if force >= 62 and force <= 133 else Color.WHITE
	if release:
		var a := action
		var accepted := movement.length() > 18 and _hit_box(a.tx, a.ty).has_point(local)
		if stage_id == "locate":
			accepted = Rect2(a.tx - 31, a.ty - 16, 62, 32).has_point(local)
		if a.has("swipe"):
			accepted = movement.y < -40 and movement.x < -12 and force >= 62 and force <= 133
		_reset_gesture()
		if accepted:
			_resolve_action(a)
		elif a.has("fatal") and local.y < 685:
			_end(false, a.fatal)
		else:
			_wrong(a.get("error", "没有落在目标位置，再试一次。"))
	get_viewport().set_input_as_handled()

func _reset_gesture() -> void:
	if is_instance_valid(active_handle):
		active_handle.position = origin
	active_handle = null
	finger = -2
	action = {}

func _wrong(message: String) -> void:
	penalty += 3
	cue_requested.emit("wrong")
	_notice.text = message + "　−3 秒"

func _resolve_action(a: Dictionary) -> void:
	if _terminal or _paused or _hidden:
		return
	var dest: String = a.to
	if dest.begins_with("!"):
		_wrong(dest.substr(1))
		return
	if stage_id == "assess":
		if stage_time < 2.0:
			_notice.text = "先看清胸口有没有规律起伏。"
			return
		if (dest == "breath") != normal_breath:
			_wrong("再看一眼胸部标记。")
			return
		dest = "hand" if normal_breath else "cpr"
	reps += 1
	cue_requested.emit("correct")
	if reps < int(a.get("times", 1)):
		_notice.text = "已完成 %d 次。异物仍未排出。" % reps
		return
	match dest:
		"fail_water": _end(false, "翻过护栏后，你也陷入水中。岸上的人必须再救一人。")
		"fail_chain": _end(false, "前面的人一滑，后面的人也被拉向水里。退回护栏内呼救。")
		"win_cpr": _end(true, "已启动急救。去人身社会安全岛的「心肺复苏实战」练习按压。")
		"expel": _begin_clip("relief-feedback", "expel")
		"blanket": _begin_clip("side-feedback", "blanket")
		"win":
			if _rules.media == "river":
				_begin_clip("shore-feedback", "win")
			else:
				_end(true, _rules.summary)
		_: _show_stage(dest)

func _process(delta: float) -> void:
	if stage_id.is_empty() or is_instance_valid(clip) or _terminal or _paused or _hidden:
		return
	stage_time += delta
	_elapsed += delta
	var remaining := ceili(float(_rules.seconds) - _elapsed - penalty)
	clock_label.text = "%d 秒" % maxi(0, remaining)
	if is_instance_valid(chest):
		chest.scale.y = 1.35 + 0.65 * sin(stage_time * 2.8) if normal_breath else 1.0
	if remaining <= 0:
		_end(false, "时间到，重新观察现场再试一次。")

func _toggle_practice_pause() -> void:
	_paused = not _paused
	_reset_gesture()
	_pause_dialog.visible = _paused

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		_hidden = true
		_reset_gesture()
	elif what in [NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED]:
		_hidden = false
	else:
		return
	if is_instance_valid(clip):
		clip.paused = _hidden or _paused

func prepare_layout_editing() -> void:
	if is_instance_valid(clip):
		_after_clip()

func _unhandled_input(event: InputEvent) -> void:
	if not _terminal and not is_instance_valid(hunt) and event.is_action_pressed(&"ui_cancel"):
		_toggle_practice_pause()
		get_viewport().set_input_as_handled()

func _end(won: bool, message: String) -> void:
	if _terminal:
		return
	_terminal = true
	outcome = message
	_clear_controls()
	finished.emit(won, _elapsed + hunt_time)

func result_detail() -> Dictionary:
	return {"title": "现场复盘", "summary": outcome, "reason": outcome}

func prepare_result_backdrop() -> void:
	_header.hide()
	_footer.hide()
