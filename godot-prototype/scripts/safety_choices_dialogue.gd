extends Control

signal solved
signal cue_requested(cue: String)

const SIDES := ["left", "right"]

var _stages: Array
var _background: String
var _show_stage_header := true
var _speakers: Dictionary = {}
var _index := 0
var _action_set := 0
var _waiting_for_reply := false
var _finished := false

static func is_valid(level: Dictionary) -> bool:
	if not level.get("show_stage_header", true) is bool:
		return false
	var stages: Variant = level.get("stages")
	if not level.get("background") is String or not stages is Array or stages.is_empty():
		return false
	for stage: Variant in stages:
		if not stage is Dictionary or stage.get("speaker") not in SIDES or not stage.get("controls") is Array:
			return false
		for field: String in ["title", "speaker_name", "instruction", "note", "background", "reply_name"]:
			if not (stage.get(field, "") is String):
				return false
		if stage.has("reply_speaker") and stage.reply_speaker not in SIDES:
			return false
		if not stage.has_all(["title", "speaker_name", "instruction"]):
			return false
		var ids := {}
		var advances := 0
		for item: Variant in stage.controls:
			if not item is Dictionary or item.get("kind") not in ["advance", "reject"]:
				return false
			if not item.get("id") is String or not item.get("label") is String or not item.get("feedback") is String:
				return false
			if not item.id.is_valid_ascii_identifier() or ids.has(item.id):
				return false
			ids[item.id] = true
			advances += int(item.kind == "advance")
		if advances != 1:
			return false
	return true

func configure(stages: Array, background: String, show_stage_header := true) -> void:
	_stages = stages
	_background = background
	_show_stage_header = show_stage_header
	for stage: Dictionary in stages:
		_speakers[stage.speaker] = stage.speaker_name

func _ready() -> void:
	%SceneHeader.visible = _show_stage_header
	%Speech.resized.connect(_place_tail)
	_show_stage()

func restart() -> void:
	_index = 0
	_finished = false
	_show_stage()

func artwork() -> Texture2D:
	return %Artwork.texture

func focus_action() -> void:
	if is_visible_in_tree() and %DialogueActions.get_child_count() > 0:
		%DialogueActions.get_child(0).grab_focus()

func _show_stage() -> void:
	var stage: Dictionary = _stages[_index]
	%Chapter.text = stage.title
	%Step.text = "%d / %d" % [_index + 1, _stages.size()]
	%Evidence.text = stage.get("note", "")
	%EvidenceCard.visible = not %Evidence.text.is_empty()
	var picture: String = stage.get("background", _background)
	%Artwork.texture = load(picture) as Texture2D if not picture.is_empty() and ResourceLoader.exists(picture, "Texture2D") else null
	_show_choices()
	%DialogueScroll.set_deferred("scroll_vertical", 0)

func _show_choices() -> void:
	var stage: Dictionary = _stages[_index]
	_waiting_for_reply = false
	_speak(stage.speaker, stage.speaker_name, stage.instruction)
	_clear_actions()
	for item: Dictionary in stage.controls:
		_add_action(item.id, item.label, _select.bind(item))

func _speak(side: String, actor: String, line: String) -> void:
	var left := side == "left"
	%Speaker.text = actor
	%Line.text = line
	%Speech.position.x = 22.0 if left else 126.0
	%Tail.position.x = 114.0 if left else 251.0
	%Tail.scale.x = 1.0 if left else -1.0
	_place_tail()

func _place_tail() -> void:
	%Tail.position.y = %Speech.size.y - 2.0

func _clear_actions() -> void:
	_action_set += 1
	for child: Node in %DialogueActions.get_children():
		%DialogueActions.remove_child(child)
		child.queue_free()

func _add_action(id: String, label: String, callback: Callable) -> void:
	var button := Button.new()
	button.name = id
	button.set_meta(&"page_layout_selectable", true)
	button.text = label
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.y = 80.0
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(_dispatch_action.bind(_action_set, callback), CONNECT_DEFERRED)
	%DialogueActions.add_child(button)

func _dispatch_action(action_set: int, callback: Callable) -> void:
	if action_set == _action_set and is_visible_in_tree():
		callback.call()

func _select(item: Dictionary) -> void:
	if _finished or _waiting_for_reply or not is_visible_in_tree():
		return
	var correct: bool = item.kind == "advance"
	cue_requested.emit("correct" if correct else "wrong")
	if item.feedback.is_empty() and correct:
		_advance()
		return
	var stage: Dictionary = _stages[_index]
	var reply_art: String = item.get("reply_art", "")
	if not reply_art.is_empty() and ResourceLoader.exists(reply_art, "Texture2D"):
		%Artwork.texture = load(reply_art) as Texture2D
	var reply_side: String = stage.get("reply_speaker", "right" if stage.speaker == "left" else "left")
	var reply_name: String = stage.get("reply_name", _speakers.get(reply_side, ""))
	_speak(reply_side, reply_name, item.feedback)
	_waiting_for_reply = true
	_clear_actions()
	var id := "ReplyNext%d" if correct else "ReplyRetry%d"
	_add_action(id % (_index + 1), "继续对话" if correct else "重新选择", _leave_reply.bind(correct))
	focus_action()

func _leave_reply(correct: bool) -> void:
	if not _waiting_for_reply or not is_visible_in_tree():
		return
	cue_requested.emit("button")
	if correct:
		_advance()
	else:
		_show_choices()
		focus_action()

func _advance() -> void:
	_index += 1
	if _index == _stages.size():
		_finished = true
		solved.emit()
		return
	_show_stage()
	focus_action()
