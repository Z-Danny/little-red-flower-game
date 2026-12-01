extends Control

signal solved
signal action_clip(clip: Dictionary)
signal cue_requested(cue: String)

const Painted = preload("res://scripts/painted_chrome.gd")
const BUTTON_ART := preload("res://assets/safety_choices/button.webp")
var stages: Array
var index := 0
var actions: HBoxContainer

func configure(data: Array, _background: String, _header: bool) -> void:
	stages = data

func _ready() -> void:
	for footer: Control in [%StoryFooter, $Coach/CoachFooter]:
		footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		footer.offset_left = 18
		footer.offset_top = -240
		footer.offset_right = -18
		footer.offset_bottom = -18
	%StoryCaption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	%StoryCaption.offset_left = 20
	%StoryCaption.offset_right = -20
	%StoryCaption.offset_bottom = -90
	%CoachCaption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	%CoachCaption.offset_left = 22
	%CoachCaption.offset_right = -22
	%CoachCaption.offset_bottom = -85
	%CoachContinue.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	%CoachContinue.position = Vector2(302, 140)
	%CoachContinue.size = Vector2(210, 64)
	actions = HBoxContainer.new()
	%StoryFooter.add_child(actions)
	actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	actions.offset_left = 12
	actions.offset_right = -12
	actions.offset_top = -88
	actions.offset_bottom = -12
	actions.alignment = BoxContainer.ALIGNMENT_END
	%Poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	%Poster.offset_bottom = -232
	%ContinueStory.hide()
	%Screen.show()
	Painted.action(%CoachContinue, BUTTON_ART)
	%CoachContinue.text = "再试一次"
	%CoachContinue.pressed.connect(func() -> void: %Coach.hide(); focus_action())
	restart()

func restart() -> void:
	index = 0
	%Coach.hide()
	_render()

func artwork() -> Texture2D:
	return %Poster.texture

func focus_action() -> void:
	if %Coach.visible:
		%CoachContinue.grab_focus()
	elif actions.get_child_count():
		actions.get_child(0).grab_focus()

func _clear() -> void:
	for child in actions.get_children():
		actions.remove_child(child)
		child.queue_free()

func _render() -> void:
	var stage: Dictionary = stages[index]
	%Poster.texture = load(stage.background)
	%StoryCaption.text = "%s　%s" % [stage.speaker_name, stage.instruction]
	_clear()
	for item: Dictionary in stage.controls:
		_button(item.label, _select.bind(item))

func _button(label: String, callback: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	button.custom_minimum_size.x = 230
	button.add_theme_font_size_override("font_size", 23)
	Painted.action(button, BUTTON_ART)
	actions.add_child(button)
	button.pressed.connect(callback)

func _select(item: Dictionary) -> void:
	if item.kind == "reject":
		cue_requested.emit("wrong")
		%Coach.show()
		%CoachPortrait.texture = load("res://assets/photo_story/coach.webp")
		%CoachCaption.text = item.feedback
		%CoachContinue.grab_focus()
		return
	cue_requested.emit("correct")
	var clip: Dictionary = stages[index].clip
	%StoryCaption.text = item.feedback
	%Poster.texture = load(clip.poster)
	_clear()
	_button("下一幕" if index + 1 < stages.size() else "查看结算", _advance)
	action_clip.emit(clip)

func _advance() -> void:
	index += 1
	if index == stages.size():
		solved.emit()
	else:
		_render()
		focus_action()
