extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const CONTENT_PATH := "res://data/safety_choices.json"
const Painted = preload("res://scripts/painted_chrome.gd")
const BUTTON_ART := preload("res://assets/safety_choices/button.webp")
const Device = preload("res://scripts/safety_choices_device.gd")
const Clip = preload("res://scripts/safety_choices_clip.gd")
const CLIP_SCENE := preload("res://scenes/safety_choices_clip.tscn")
const Dialogue = preload("res://scripts/safety_choices_dialogue.gd")
const DIALOGUE_SCENE := preload("res://scenes/safety_choices_dialogue.tscn")

var _entry: Dictionary = {}
var _level: Dictionary = {}
var _round_index := 0
var _elapsed := 0.0
var _answered := false
var _done := false
var _paused := false
var _last_focus: Control
var _device: Control
var _clip: Clip
var _dialogue: Control
var _pair_clues: Dictionary = {}
var _pair_responses: Dictionary = {}
var _pair_matches: Dictionary = {}
var _pair_selected: Dictionary = {}

static func read_level(id: String, path: String = CONTENT_PATH) -> Dictionary:
	if not FileAccess.file_exists(path): return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not data is Dictionary or data.get("schema_version") != 1 or not data.get("levels") is Dictionary:
		return {}
	var level: Variant = data.levels.get(id)
	if not level is Dictionary: return {}
	if level.get("mode") == "device":
		if level.get("presentation") == "scene" and not Dialogue.is_valid(level): return {}
		if not Device.is_valid(level.get("stages")): return {}
		if not level.get("handheld_art", "") is String: return {}
		for stage: Dictionary in level.stages:
			if stage.has("clip") and not Clip.is_valid(stage.clip): return {}
		return level
	if level.get("mode") == "dialogue":
		if level.has("opening") and not Clip.is_valid(level.opening): return {}
		return level if Dialogue.is_valid(level) else {}
	if not level.get("rounds") is Array or level.rounds.is_empty():
		return {}
	for item: Variant in level.rounds:
		if not item is Dictionary or not item.get("context") is String or not item.get("question") is String:
			return {}
		if level.get("mode") == "pairs":
			if not _valid_pairs(item): return {}
			continue
		if not item.get("options") is Array or item.options.size() < 2: return {}
		var correct_count := 0
		for option: Variant in item.options:
			if not option is Dictionary or not option.get("label") is String or not option.get("feedback") is String or not option.get("correct") is bool:
				return {}
			correct_count += int(option.correct)
		if correct_count != 1: return {}
	return level

static func _valid_pairs(item: Dictionary) -> bool:
	var clues: Variant = item.get("clues")
	var responses: Variant = item.get("responses")
	if not clues is Array or not responses is Array or clues.size() < 2 or responses.size() <= clues.size():
		return false
	var available := {}
	for response: Variant in responses:
		if not _valid_pair_card(response) or available.has(response.id) or not response.get("feedback", "") is String:
			return false
		available[response.id] = true
	var ids := {}
	for clue: Variant in clues:
		if not _valid_pair_card(clue) or ids.has(clue.id) or not clue.get("feedback") is String or not available.erase(clue.get("match")):
			return false
		ids[clue.id] = true
	return true

static func _valid_pair_card(card: Variant) -> bool:
	return card is Dictionary and card.get("id") is String and card.id.is_valid_ascii_identifier() and card.get("label") is String and not card.label.is_empty()

func configure(entry: Dictionary) -> void:
	_entry = entry

var _pause_overlay: Control

func _ready() -> void:
	_pause_overlay = preload("res://scripts/pause_dialog.gd").install(self, _set_paused.bind(false), _restart_level)
	%Back.pressed.connect(func() -> void: exited.emit())
	%Pause.pressed.connect(_set_paused.bind(true))
	Painted.hud(%Back, Painted.BACK, "返回地图")
	Painted.hud(%Pause, Painted.PAUSE, "暂停练习")
	%Title.text = _entry.get("title", "安全练习")
	_level = read_level(_entry.get("id", ""), _entry.get("content_path", CONTENT_PATH))
	if _level.is_empty():
		%Context.text = "这道练习暂时无法读取。"
		%Pause.hide()
		return
	var picture: String = _level.get("background", "")
	if ResourceLoader.exists(picture, "Texture2D"):
		%Background.texture = load(picture) as Texture2D
	if _level.get("mode") == "dialogue" or _level.get("presentation") == "scene":
		_start_dialogue(picture)
	elif _level.get("mode") == "device":
		%Card.hide()
		var scene := load("res://scenes/safety_choices_device.tscn") as PackedScene
		if scene == null:
			%Card.show()
			%Context.text = "模拟设备暂时无法读取。"
			return
		_device = scene.instantiate() as Control
		_device.setup(_level.stages, _level.get("handheld_art", ""))
		_device.solved.connect(_complete)
		_device.cue_requested.connect(cue_requested.emit)
		_device.stage_changed.connect(_show_stage_clip)
		%Interface.add_child(_device)
	else:
		_render_round()

func _start_dialogue(picture: String) -> void:
	%Card.hide()
	if _level.get("presentation") == "scene":
		_dialogue = preload("res://scenes/photo_story.tscn").instantiate()
		_dialogue.action_clip.connect(_play_dialogue_action)
	else:
		_dialogue = DIALOGUE_SCENE.instantiate()
	_dialogue.configure(_level.stages, picture, _level.get("show_stage_header", true))
	_dialogue.solved.connect(_complete)
	_dialogue.cue_requested.connect(cue_requested.emit)
	_dialogue.hide()
	%Interface.add_child(_dialogue)
	var opening: Dictionary = _level.get("opening", {})
	if not opening.is_empty():
		_start_dialogue_opening.call_deferred(opening)
	else:
		_show_dialogue(false)

func _play_dialogue_action(clip: Dictionary) -> void:
	_dialogue.hide()
	_show_clip(clip, _show_dialogue, _reduce_motion())

func _start_dialogue_opening(opening: Dictionary) -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		_show_clip(opening, _show_dialogue, _reduce_motion())

func _reduce_motion() -> bool:
	if bool(_entry.get("reduced_motion", false)):
		return true
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		if browser != null and browser.matchMedia != null:
			var preference: Variant = browser.matchMedia("(prefers-reduced-motion: reduce)")
			return preference != null and bool(preference.matches)
	return false

func _show_dialogue(focus := true) -> void:
	$Interface/Header.z_index = 0
	%Background.hide()
	$Base.color = Color("f6efe2")
	_dialogue.show()
	if focus and not _paused:
		_dialogue.focus_action()

func _restart_level() -> void:
	if not is_instance_valid(_dialogue) or is_instance_valid(_clip):
		get_tree().call_group("level_host", "restart_current_runner")
		return
	_elapsed = 0.0
	_dialogue.restart()
	_set_paused(false)

func _process(delta: float) -> void:
	if not _paused and not _done and not is_instance_valid(_clip) and not _level.is_empty():
		_elapsed += delta

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and is_node_ready() and not _done and not _level.is_empty():
		_set_paused(true)

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not _done and not _level.is_empty():
		get_viewport().set_input_as_handled()
		_set_paused(not _paused)

func _set_paused(value: bool) -> void:
	if value == _paused or _done: return
	if value: _last_focus = get_viewport().gui_get_focus_owner()
	_paused = value
	_pause_overlay.visible = value
	if is_instance_valid(_clip):
		_clip.set_suspended(value)
	if value:
		_pause_overlay.get_node("Card/Resume").grab_focus()
	elif is_instance_valid(_last_focus) and _last_focus.is_visible_in_tree():
		_last_focus.grab_focus()
	elif is_instance_valid(_clip):
		_clip.focus_action()
	elif is_instance_valid(_device):
		_device.focus_action()
	elif is_instance_valid(_dialogue):
		_dialogue.focus_action()
	else:
		_focus_round()

func _show_stage_clip(stage: Dictionary) -> void:
	if not stage.has("clip"): return
	_device.hide()
	_show_clip(stage.clip, _resume_device)

func _show_clip(clip_data: Dictionary, resume: Callable, still := false) -> void:
	_clip = CLIP_SCENE.instantiate() as Clip
	_clip.configure(clip_data, bool(_entry.get("muted", false)), still)
	_clip.finished.connect(_leave_clip.bind(resume), CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	if clip_data.get("full_bleed", false):
		$Interface/Header.z_index = 1
	%Interface.add_child(_clip)
	_clip.set_suspended(_paused)

func _leave_clip(resume: Callable) -> void:
	_clip.hide()
	_clip.queue_free()
	_clip = null
	resume.call()

func _resume_device() -> void:
	_device.show()
	if not _paused:
		_device.focus_action()

func _render_round() -> void:
	var rounds: Array = _level.rounds
	var item: Dictionary = rounds[_round_index]
	_answered = false
	%Step.text = "%d / %d" % [_round_index + 1, rounds.size()]
	%Heading.text = item.get("heading", "情境")
	%Context.text = item.context
	%Question.text = item.question
	%Feedback.hide()
	_clear_actions()
	if _level.get("mode") == "pairs":
		_render_pairs(item)
	else:
		for index: int in item.options.size():
			var option: Dictionary = item.options[index]
			var id := "Round%d_Choice%d" % [_round_index + 1, index + 1]
			_add_action(option.label, _select.bind(option), id)
	%Scroll.set_deferred("scroll_vertical", 0)

func _render_pairs(item: Dictionary) -> void:
	_pair_clues.clear()
	_pair_responses.clear()
	_pair_matches.clear()
	_pair_selected = {}
	var columns := HBoxContainer.new()
	columns.name = "MatchCards"
	columns.add_theme_constant_override("separation", 12)
	%Actions.add_child(columns)
	var clues := _pair_column(columns, "Clues", "现场线索")
	var responses := _pair_column(columns, "Responses", "应对卡")
	for clue: Dictionary in item.clues:
		var button := _add_action(clue.label, _select_pair_clue.bind(clue), "Clue_" + clue.id, clues)
		button.toggle_mode = true
		_pair_clues[clue.id] = button
	for response: Dictionary in item.responses:
		_pair_responses[response.id] = _add_action(response.label, _select_pair_response.bind(response), "Response_" + response.id, responses)
	_update_pair_buttons()

func _pair_column(parent: Container, column_name: String, title: String) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.name = column_name
	column.custom_minimum_size.x = 215.0
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 23)
	column.add_child(label)
	parent.add_child(column)
	return column

func _select_pair_clue(clue: Dictionary) -> void:
	if _paused or _done or _answered or _pair_matches.has(clue.id): return
	_pair_selected = {} if _pair_selected.get("id") == clue.id else clue
	%Feedback.hide()
	cue_requested.emit("button")
	_update_pair_buttons()

func _select_pair_response(response: Dictionary) -> void:
	if _paused or _done or _answered or _pair_selected.is_empty() or response.id in _pair_matches.values(): return
	var correct: bool = _pair_selected.match == response.id
	if not correct:
		cue_requested.emit("wrong")
		_set_feedback("再看看这条线索", response.get("feedback", "这张应对卡适用于另一条线索。读清左边的情况，再为它选一次。"))
		return
	_pair_matches[_pair_selected.id] = response.id
	var feedback: String = _pair_selected.feedback
	_pair_selected = {}
	if _pair_matches.size() == _pair_clues.size():
		_select({"correct": true, "feedback": feedback})
		return
	cue_requested.emit("correct")
	_set_feedback("配对正确", feedback)
	_update_pair_buttons()
	_focus_round()

func _update_pair_buttons() -> void:
	for id: String in _pair_clues:
		var button: Button = _pair_clues[id]
		button.disabled = _pair_matches.has(id)
		button.set_pressed_no_signal(_pair_selected.get("id") == id or button.disabled)
	for id: String in _pair_responses:
		var button: Button = _pair_responses[id]
		var matched := id in _pair_matches.values()
		button.disabled = matched or _pair_selected.is_empty()
		button.modulate = Color("c3e4c9") if matched else Color.WHITE

func _focus_round() -> void:
	if _level.get("mode") == "pairs" and not _answered:
		for id: String in _pair_clues:
			if not _pair_matches.has(id):
				_pair_clues[id].grab_focus()
				return
	elif %Actions.get_child_count() > 0:
		%Actions.get_child(0).grab_focus()

func _clear_actions() -> void:
	for child: Node in %Actions.get_children():
		%Actions.remove_child(child)
		child.queue_free()

func _add_action(label: String, callback: Callable, id: String, parent: Container = null) -> Button:
	var button := Button.new()
	button.name = id
	button.set_meta(&"page_layout_selectable", true)
	button.text = label
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.y = 80
	_style_action(button)
	if _level.get("mode") == "pairs":
		button.pressed.connect(_dispatch_pair_action.bind(button, callback), CONNECT_DEFERRED)
	else:
		button.pressed.connect(callback)
	var container: Container = %Actions if parent == null else parent
	container.add_child(button)
	return button

func _dispatch_pair_action(button: Button, callback: Callable) -> void:
	if is_instance_valid(button) and button.is_visible_in_tree() and not _paused:
		callback.call()

func _style_action(button: Button) -> void:
	Painted.action(button, BUTTON_ART)
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var skin := button.get_theme_stylebox(state)
		skin.content_margin_left = 26.0
		skin.content_margin_right = 26.0

func _select(option: Dictionary) -> void:
	if _answered or _paused or _done: return
	_answered = true
	cue_requested.emit("correct" if option.correct else "wrong")
	var completed := "配对完成" if _level.get("mode") == "pairs" else "判断正确"
	_set_feedback(completed if option.correct else "再看看这条线索", option.feedback)
	_clear_actions()
	var last: bool = _round_index + 1 == _level.rounds.size()
	var action_text := "查看结算" if last else "下一步"
	var key := "Next" if option.correct else "Retry"
	var next := _add_action(action_text if option.correct else "重新选择", _continue.bind(option.correct), key)
	next.grab_focus()
	_reveal_action.call_deferred(next)

func _set_feedback(title: String, body: String) -> void:
	%FeedbackTitle.text = title
	%FeedbackBody.text = body
	%Feedback.show()

func _reveal_action(button: Button) -> void:
	if is_instance_valid(button) and button.is_visible_in_tree() and %Scroll.is_ancestor_of(button):
		%Scroll.ensure_control_visible(button)

func _continue(correct: bool) -> void:
	if not _answered or _paused or _done: return
	cue_requested.emit("button")
	if correct:
		_round_index += 1
		if _round_index == _level.rounds.size():
			_complete()
			return
	_render_round()
	_focus_round()

func _complete() -> void:
	if _done: return
	_done = true
	finished.emit(true, _elapsed)

func result_detail() -> Dictionary:
	var detail := {"title": "练习完成", "summary": _level.get("summary", "")}
	var background: Texture2D = _dialogue.artwork() if is_instance_valid(_dialogue) else %Background.texture
	if background != null: detail["safe_art"] = background
	return detail

func prepare_result_backdrop() -> void:
	%Interface.hide()
	_pause_overlay.hide()
