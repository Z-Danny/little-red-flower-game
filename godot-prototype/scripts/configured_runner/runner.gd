extends Control
## Native configured-v1 player. Configure with catalog metadata before _ready.

signal finished(won: bool, elapsed_seconds: float)
signal exited

const Rules = preload("res://scripts/configured_runner/rules.gd")
const World = preload("res://scripts/configured_runner/world.gd")
const RunAudio = preload("res://scripts/configured_runner/audio.gd")
const AidStory = preload("res://scripts/adult_aid_story.gd")
const Painted = preload("res://scripts/painted_chrome.gd")
const FONT = preload("res://assets/ui/flower-ui.woff2")
const CAPTION_THEME = preload("res://theme/storybook.tres")
const STORYBOOK_HEADER = preload("res://assets/find_three/ui/header.webp")
const STORYBOOK_CARD = preload("res://assets/find_three/ui/recipe.webp")
const PROGRESS_RAIL = preload("res://assets/hunt_runner/shared/ui/timer-empty.webp")
const PROGRESS_FILL = preload("res://assets/hunt_runner/shared/ui/timer-full.webp")
const PROGRESS_PETAL = preload("res://assets/hunt_runner/shared/ui/petal.webp")
const AID_PROGRESS_TRACK = preload("res://assets/scene_actions/first_aid_nosebleed/ui/progress-track.webp")
const AID_PROGRESS_FILL = preload("res://assets/scene_actions/first_aid_nosebleed/ui/progress-fill.webp")
const DESIGN := Vector2(576, 1024)
const STAGE := Rect2(10, 77, 556, 820)
const CREAM := Color("fff1d2")
const MUTED_INK := Color("d5c9aa")
const GOLD := Color("f6ce84")
const FIRE_CAPTION_INK := Color("382d23")
const FIRE_CAPTION_CONTEXT_INK := Color("554535")
const INK := Color("27342d")
const DEFAULT_PALETTE := {
	"background": Color("27372e"),
	"stage": Color("20332d"),
	"caption": Color("3a4133"),
	"veil": Color("18241fbf"),
	"modal": Color("334439"),
}
const FIRE_TRAINING_PALETTE := {
	"background": Color("2b3931"),
	"stage": Color("202b37"),
	"veil": Color("182330bf"),
	"modal": Color("354556"),
}

var _entry: Dictionary
var _fire_training_layout := false
var _coached_layout := false
var _training_layout := false
var _aid_training_layout := false
var _storybook_layout := false
var _full_bleed_layout := false
var _palette: Dictionary = DEFAULT_PALETTE
var _model: Rules
var _world: World
var _audio: RunAudio
var _aid_story: AidStory
var _paused := false
var _hidden := false
var _sent := false
var _leaving := false
var _inventory_open := false
var _help_open := false
var _action_sheet := false
var _show_goals := false
var _selection := ""
var _drag: Dictionary = {}
var _conversation_text := ""
var _conversation_id := ""
var _blocked_text := ""
var _result_hold := -1.0
var _failure_shown := false
var _footer_key := ""
var _overlay_key := ""

var _heading: Label
var _subtitle: Label
var _time: Label
var _bar: ProgressBar
var _aid_progress: TextureProgressBar
var _aid_progress_panel: Panel
var _aid_progress_label: Label
var _life_bar: Control
var _life_fraction := 1.0
var _hint_button: Button
var _pause_button: Button
var _text: Label
var _caption_context: Label
var _footer_buttons: HBoxContainer
var _overlay: Control
var _draw_caption: Panel
var _inventory_notice: Label
var _choice_notice: Label

func configure(entry: Dictionary) -> void:
	if is_inside_tree():
		push_error("ConfiguredRunner.configure must precede add_child")
		return
	_entry = entry.duplicate(true)

func _ready() -> void:
	var id: String = _entry.get("id", "")
	_fire_training_layout = id in Rules.FIRE_TRAINING_IDS
	var package := Rules.load_pack(id) if _entry.get("engine", "configured-v1") == "configured-v1" else {}
	_coached_layout = package.get("hudLayout", "") == "coached-practice"
	_training_layout = _fire_training_layout or _coached_layout
	_aid_training_layout = package.get("hudLayout", "") == "aid-steps"
	_storybook_layout = _training_layout or _aid_training_layout
	_palette = FIRE_TRAINING_PALETTE if _training_layout else DEFAULT_PALETTE
	_full_bleed_layout = package.get("skin", {}).get("framing", {}).get("fullBleed", false)
	_set_theme()
	_make_frame()
	if package.is_empty():
		_blocked_text = "找不到该关的本地内容。"
		_sync_ui()
		return
	_model = Rules.new(package)
	_heading.text = _entry.get("title", _model.rules["title"])
	if _aid_training_layout:
		_build_aid_progress()
	# Keep the low-lying flashlight fully inside the shelter's full-width scene.
	var cover_y := 0.09 if id == Rules.FIRE_SHELTER_ID else 0.0
	var missing := _world.build(_model, cover_y if _fire_training_layout else -1.0)
	if not missing.is_empty():
		_blocked_text = "关卡素材不完整：" + "、".join(missing)
		_sync_ui()
		return
	_audio = RunAudio.new()
	_audio.name = "ConfiguredAudio"
	add_child(_audio)
	_audio.build(_model)
	if id == "first-aid-aed":
		_aid_story = AidStory.new()
		_aid_story.name = "AdultAidStory"
		_aid_story.z_index = 6
		add_child(_aid_story)
		move_child(_aid_story, _overlay.get_index())
		_overlay.z_index = _aid_story.z_index + 1
		_aid_story.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_aid_story.brief_finished.connect(_aid_story_ready)
		_aid_story.coach_finished.connect(_aid_story_ready)
		_aid_story.outro_finished.connect(_emit_finished.bind(true))
		_audio.set_muted_state(bool(_entry.get("muted", false)))
		_world.reduced_motion = bool(_entry.get("reduced_motion", false))
		_start_aid_story()
	_update()

func _start_aid_story() -> void:
	_aid_story.begin("aed", _world.reduced_motion, _audio.muted)
	_sync_playback()

func _aid_story_ready() -> void:
	_sync_playback()
	_update()

func _aid_story_active() -> bool:
	return _aid_story != null and _aid_story.blocks_play()

func _sync_playback() -> void:
	var suspended := _hidden or _paused
	if _aid_story != null:
		_aid_story.set_suspended(suspended)
	if is_instance_valid(_audio):
		_audio.set_suspended(suspended or _aid_story_active())

func _process(delta: float) -> void:
	if _leaving or _model == null or not _blocked_text.is_empty() or _paused or _hidden or _aid_story_active():
		return
	if _sent:
		return
	_model.tick(delta * 1000.0)
	_update()
	if _result_hold >= 0.0 and _model.run["phase"] == "complete" and not _model.run["escaped"]:
		_result_hold -= delta
		if _result_hold <= 0.0:
			if _aid_story != null:
				_aid_story.begin_outro()
				_sync_playback()
				_sync_ui()
			else:
				_emit_finished(true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_hidden = true
		if is_instance_valid(_world):
			_clear_selection()
			_world.refresh()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_hidden = false
	else:
		return
	_sync_playback()

func result_detail() -> Dictionary:
	if _model == null:
		return {}
	var rules := _model.rules
	var run := _model.run
	var title := str(rules["completion"].get("title", "练习完成"))
	var reason := ""
	var kind := ""
	if run["phase"] == "failed":
		title = "练习未完成"
		reason = _model.notice_text()
		if rules["risk"].get("timeout") == "fail" and reason == rules["risk"].get("peakFeedback", ""):
			kind = "timeout"
		else:
			kind = "wrong-inventory" if rules.has("inventory") else "unsafe-action"
	elif run["escaped"]:
		title = "已先行到达高处"
		reason = _model.interactions[run["escapeRule"]].get("feedback", "已先行转移至安全高处，继续等待救援指引。")
	return {"title": title, "reason": reason, "kind": kind, "summary": rules["completion"]["summary"],
		"progress": _progress(true), "escaped": run["escaped"], "stars": run["stars"],
		"hide_elapsed": _fire_training_layout}

func prepare_result_backdrop() -> void:
	# Keep the completed configuration, including original outside, upstairs,
	# or rescue poses where supplied in this level's authored art.
	var stage := _world.get_parent()
	for control: Control in get_children().filter(func(child: Node) -> bool: return child is Control):
		if control != stage:
			control.hide()

func _emit_finished(won: bool) -> void:
	if _sent or _leaving:
		return
	_sent = true
	finished.emit(won, _model.completion_elapsed_ms() / 1000.0)

func _exit_level() -> void:
	if _leaving or _sent:
		return
	_leaving = true
	_clear_selection()
	if _aid_story != null:
		_aid_story.stop()
	if _audio != null:
		_audio.set_suspended(true)
	exited.emit()

func _set_theme() -> void:
	theme = Theme.new()
	theme.default_font = CAPTION_THEME.default_font if _full_bleed_layout else FONT
	theme.default_font_size = 21
	for button_state: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		var style := _style(Color("f0dfb9"), Color("c69f64"), 12, 1)
		if button_state == "hover":
			style.bg_color = Color("fff2ce")
		elif button_state == "pressed":
			style.bg_color = Color("e6bf7b")
		elif button_state == "disabled":
			style.bg_color = Color("b3a88a")
			style.border_color = Color("877c64")
		elif button_state == "focus":
			style.draw_center = false
			style.border_color = Color("fff4bd")
			style.set_border_width_all(3)
		theme.set_stylebox(button_state, "Button", style)
	for property: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		theme.set_color(property, "Button", INK)
	theme.set_color("font_disabled_color", "Button", Color("554e42"))
	theme.set_color("font_color", "Label", CREAM)

func _style(fill: Color, edge: Color, radius: int, width: int = 1) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_corner_radius_all(radius)
	style.set_border_width_all(width)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	return style

func _storybook_panel(texture: Texture2D) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = texture
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, 18.0)
	return style

func _place(node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size

func _label(text: String, font_size: int = 21, color: Color = CREAM, wrap: bool = true) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _button(text: String, callback: Callable, height: float = 44, font_size: int = 20, connect_flags: int = 0) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = height
	button.add_theme_font_size_override("font_size", font_size)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.pressed.connect(callback, connect_flags)
	return button

func _make_frame() -> void:
	var paper := ColorRect.new()
	paper.color = _palette["background"]
	paper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(paper)
	paper.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if not _full_bleed_layout:
		var stage_border := Panel.new()
		_layout_control(stage_border, "SceneBorder")
		stage_border.add_theme_stylebox_override("panel", _style(_palette["stage"], Color("8a7e5e"), 6, 2))
		stage_border.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(stage_border)
		_place(stage_border, STAGE.grow(2))
	var stage := Control.new()
	stage.name = "SceneClip"
	stage.clip_contents = true
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(stage)
	if _full_bleed_layout:
		stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		_place(stage, STAGE)
	_world = World.new()
	_world.name = "SceneWorld"
	_world.mouse_filter = Control.MOUSE_FILTER_STOP
	_world.gui_input.connect(_world_input)
	stage.add_child(_world)
	_world.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var hud: Control = self
	if _full_bleed_layout:
		hud = Control.new()
		hud.name = "HUD"
		hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(hud)
		hud.set_anchors_preset(Control.PRESET_CENTER_TOP)
		hud.offset_left = -DESIGN.x * 0.5
		hud.offset_right = DESIGN.x * 0.5
		hud.offset_bottom = 178.0
		var header := Panel.new()
		_layout_control(header, "Header")
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_theme_stylebox_override("panel", _style(Color("30413bef"), Color("a38d68"), 18, 2))
		hud.add_child(header)
		_place(header, Rect2(9, 4, 558, 73))
	elif _storybook_layout:
		var header := Panel.new()
		_layout_control(header, "Header")
		header.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_theme_stylebox_override("panel", _storybook_panel(STORYBOOK_HEADER))
		hud.add_child(header)
		_place(header, Rect2(16, 4, 544, 71))

	var back := _button("返回", _exit_level, 45, 19)
	back.name = "Back"
	hud.add_child(back)
	_place(back, Rect2(23, 6, 55, 45) if _storybook_layout else Rect2(10, 12, 66, 45))
	Painted.hud(back, Painted.BACK, "返回地图")
	_heading = _label("处置练习", 29 if _storybook_layout else 24, CREAM, false)
	_heading.name = "Title"
	_heading.set_meta(&"page_layout_selectable", true)
	_heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hud.add_child(_heading)
	_place(_heading, Rect2(144, 6, 288, 43) if _storybook_layout else Rect2(86, 8, 278, 33))
	if _storybook_layout:
		_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_heading.add_theme_color_override("font_outline_color", Color("23372d"))
		_heading.add_theme_constant_override("outline_size", 5)
	if not _training_layout and not _aid_training_layout:
		_subtitle = _label("", 16, CREAM if _storybook_layout else MUTED_INK, false)
		_layout_control(_subtitle, "Subtitle", _storybook_layout)
		hud.add_child(_subtitle)
		_place(_subtitle, Rect2(39, 48, 77, 22) if _storybook_layout else Rect2(87, 43, 280, 22))
	_time = _label("", 18 if _aid_training_layout else 22, CREAM if _training_layout else GOLD, false)
	if _training_layout:
		_time.add_theme_font_override("font", CAPTION_THEME.default_font)
		_time.add_theme_color_override("font_outline_color", Color("1d2e2b"))
		_time.add_theme_constant_override("outline_size", 2)
	_layout_control(_time, "Time", _storybook_layout)
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(_time)
	if _fire_training_layout:
		_place(_time, Rect2(445, 42, 95, 29))
	elif _coached_layout:
		_place(_time, Rect2(198, 42, 180, 29))
	else:
		_place(_time, Rect2(447, 47, 97, 22) if _storybook_layout else Rect2(347, 12, 77, 45))
	_hint_button = _button("提示", _hint, 44, 18)
	_hint_button.name = "Hint"
	hud.add_child(_hint_button)
	_place(_hint_button, Rect2(442, 6, 52, 45) if _storybook_layout else Rect2(425, 12, 66, 45))
	_pause_button = _button("暂停", _toggle_pause, 44, 18)
	_pause_button.name = "Pause"
	hud.add_child(_pause_button)
	_place(_pause_button, Rect2(498, 6, 55, 45) if _storybook_layout else Rect2(499, 12, 67, 45))
	Painted.hud(_hint_button, Painted.HINT, "关卡提示")
	Painted.hud(_pause_button, Painted.PAUSE, "暂停练习")
	if _fire_training_layout:
		_life_bar = Control.new()
		_layout_control(_life_bar, "Progress")
		_life_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_life_bar.draw.connect(_draw_fire_life_bar)
		hud.add_child(_life_bar)
		_place(_life_bar, Rect2(30, 46, 410, 24))
	elif not _coached_layout and not _aid_training_layout:
		_bar = ProgressBar.new()
		_layout_control(_bar, "Progress")
		_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bar.show_percentage = false
		var bar_background := Color("1d2e2b")
		_bar.add_theme_stylebox_override("background", _style(bar_background, bar_background, 4, 0))
		_bar.add_theme_stylebox_override("fill", _style(GOLD, GOLD, 4, 0))
		hud.add_child(_bar)
		_place(_bar, Rect2(11, 68, 554, 5))

	_draw_caption = Panel.new()
	_layout_control(_draw_caption, "CaptionPanel")
	_draw_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw_caption.add_theme_stylebox_override("panel", _storybook_panel(STORYBOOK_CARD) if _storybook_layout else _style(_palette["caption"], Color("7d7357"), 12, 1))
	hud.add_child(_draw_caption)
	_place(_draw_caption, Rect2(22, 82, 532, 41) if _full_bleed_layout else Rect2(10, 903, 556, 63))
	var caption_body: Control = hud
	if _training_layout:
		_draw_caption.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
		_draw_caption.offset_left = 16.0
		_draw_caption.offset_right = -16.0
		_draw_caption.offset_top = -123.0
		_draw_caption.offset_bottom = -9.0
		var stack := VBoxContainer.new()
		stack.name = "CaptionBody"
		stack.alignment = BoxContainer.ALIGNMENT_CENTER
		stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stack.add_theme_constant_override("separation", 5)
		_draw_caption.add_child(stack)
		stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		stack.offset_left = 21.0
		stack.offset_right = -21.0
		stack.offset_top = 9.0
		stack.offset_bottom = -9.0
		caption_body = stack
	_text = _label("", 24 if _training_layout else (18 if _full_bleed_layout else 19), FIRE_CAPTION_INK if _storybook_layout else CREAM)
	if _storybook_layout:
		_text.add_theme_font_override("font", CAPTION_THEME.default_font)
	_layout_control(_text, "Caption", true)
	_text.max_lines_visible = 2
	_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	caption_body.add_child(_text)
	if _storybook_layout or _full_bleed_layout:
		_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if _full_bleed_layout:
		_place(_text, Rect2(30, 84, 516, 37))
	elif not _training_layout:
		_place(_text, Rect2(23, 906, 530, 57))
	if _training_layout:
		_caption_context = _label("", 18, FIRE_CAPTION_CONTEXT_INK)
		_caption_context.add_theme_font_override("font", CAPTION_THEME.default_font)
		_caption_context.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_layout_control(_caption_context, "CaptionContext", true)
		_caption_context.max_lines_visible = 2
		_caption_context.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		caption_body.add_child(_caption_context)
		_caption_context.hide()
	_footer_buttons = HBoxContainer.new()
	_layout_control(_footer_buttons, "Actions")
	_footer_buttons.add_theme_constant_override("separation", 7)
	caption_body.add_child(_footer_buttons)
	if _training_layout:
		_footer_buttons.hide()
	elif _full_bleed_layout:
		_footer_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
		_place(_footer_buttons, Rect2(10, 128, 556, 44))
	else:
		if _aid_training_layout:
			_footer_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
		_place(_footer_buttons, Rect2(10, 971, 556, 44))

	_overlay = Control.new()
	_overlay.name = "Modal"
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_overlay)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _draw_fire_life_bar() -> void:
	var bar_size := _life_bar.size
	_life_bar.draw_texture_rect(PROGRESS_RAIL, Rect2(Vector2.ZERO, bar_size), false)
	if _life_fraction <= 0.0:
		return
	# Sample the inner fill and marker used by the kitchen countdown.
	var fill_width := 0.922 * _life_fraction
	var source := Rect2(PROGRESS_FILL.get_size() * Vector2(0.039, 0.385),
		PROGRESS_FILL.get_size() * Vector2(fill_width, 0.42))
	var fill := Rect2(bar_size * Vector2(0.039, 0.34), bar_size * Vector2(fill_width, 0.42))
	var tint := Color("f3a68b") if _life_fraction <= 0.20 else Color.WHITE
	_life_bar.draw_texture_rect_region(PROGRESS_FILL, fill, source, tint)
	var boundary := bar_size * Vector2(0.039 + fill_width, 0.55)
	_life_bar.draw_texture_rect(PROGRESS_PETAL, Rect2(boundary - Vector2(8, 13), Vector2(16, 17)), false)

func _build_aid_progress() -> void:
	_aid_progress_panel = Panel.new()
	_layout_control(_aid_progress_panel, "AidProgressPanel")
	_aid_progress_panel.add_theme_stylebox_override("panel", _style(Color("1a332ce8"), Color("a49165"), 11, 1))
	_aid_progress_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_aid_progress_panel)
	_place(_aid_progress_panel, Rect2(94, 839, 388, 50))
	_aid_progress_panel.hide()

	_aid_progress_label = _label("", 18, CREAM, false)
	_aid_progress_label.add_theme_font_override("font", CAPTION_THEME.default_font)
	_aid_progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_layout_control(_aid_progress_label, "Count", true)
	_aid_progress_panel.add_child(_aid_progress_label)
	_place(_aid_progress_label, Rect2(12, 2, 364, 26))

	_aid_progress = TextureProgressBar.new()
	_layout_control(_aid_progress, "Progress")
	_aid_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aid_progress.texture_under = AID_PROGRESS_TRACK
	_aid_progress.texture_progress = AID_PROGRESS_FILL
	_aid_progress.nine_patch_stretch = true
	_aid_progress.step = 0.0
	_aid_progress.max_value = _model.rules["completion"]["requires"].size()
	_aid_progress_panel.add_child(_aid_progress)
	_place(_aid_progress, Rect2(21, 32, 346, 9))

func _sync_aid_progress() -> void:
	var required: Array = _model.rules["completion"]["requires"]
	var resolved: Array = _model.run["resolved"]
	var action: Dictionary = _model.run["action"]
	var rule: Dictionary = _model.interactions.get(action.get("rule", ""), {})
	_aid_progress_panel.visible = "placed" in resolved or rule.get("id") == "place-device"
	if not _aid_progress_panel.visible:
		return

	var completed := 0
	for goal: String in required:
		completed += int(goal in resolved)
	var advancing := 0
	if rule.get("outcome") == "correct":
		for goal: String in rule["grants"]:
			advancing += int(goal in required and goal not in resolved)
	var value := float(completed)
	if advancing > 0:
		value += advancing * clampf(float(action["age"]) / maxf(1.0, float(action["duration"])), 0.0, 1.0)
	_aid_progress.value = value
	var caption := "AED 操作进度 %d / %d" % [completed, required.size()]
	if _aid_progress_label.text != caption:
		_aid_progress_label.text = caption

func _input(event: InputEvent) -> void:
	if _model == null or _sent or _leaving:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _paused:
			_toggle_pause()
		elif _inventory_open or _help_open or _action_sheet or _show_goals:
			_close_sheets()
			_update()
		elif not _selection.is_empty():
			_clear_selection()
			_update()
		else:
			_toggle_pause()
		get_viewport().set_input_as_handled()
		return
	if _drag.is_empty():
		return
	if event is InputEventMouseMotion:
		_update_drag(_world.viewport_to_world(event.position))
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_release(_world.viewport_to_world(event.position))
		get_viewport().set_input_as_handled()

func _world_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		_accept_world_press(_world.to_world(event.position))
		_world.accept_event()

func _accept_world_press(point: Vector2) -> void:
	if not _scene_input_free():
		return
	var spec: Dictionary = _model.skin["world"]
	if not Rect2(0, 0, spec["width"], spec["height"]).has_point(point):
		return
	var is_challenge := _deadline_challenge()
	var id := _world.pick(point, is_challenge, 9.0 / _world.stage_scale)
	if not id.is_empty() and not _model.enabled(id):
		return
	var zone := _world.pick_zone(_selection, point) if not _selection.is_empty() else ""
	if _model.skin.has("presentation") and not zone.is_empty() and id != _selection:
		_interact(_selection, "drop", zone, "", point)
		return
	if not id.is_empty() and _model.objects[id]["input"] == "tap":
		_interact(id, "tap")
		return
	if id.is_empty():
		if not _selection.is_empty():
			_interact(_selection, "drop", zone, "", point)
		elif is_challenge and not _has_collection_hud():
			_close_sheets()
			_audio.wrong()
			_model.dispatch({"type": "miss"})
			_update()
		return
	_begin_selection(id)
	var p := _world.pose(id)
	_drag = {"id": id, "point": point, "start": point, "offset": point - World.box(p).position, "moved": false}
	_update()

func _begin_selection(id: String) -> void:
	if _selection != id:
		_audio.pickup()
	_selection = id

func _update_drag(point: Vector2) -> void:
	_drag["point"] = point
	var start: Vector2 = _drag["start"]
	_drag["moved"] = _drag["moved"] or point.distance_to(start) > 8.0
	_update()

func _release(point: Vector2) -> void:
	var d := _drag
	_drag = {}
	if not _scene_input_free():
		_clear_selection()
		_update()
		return
	var source: String = d["id"]
	var start: Vector2 = d["start"]
	if d["moved"] or point.distance_to(start) > 8.0:
		var placement := _world.placement(source, point, d["offset"])
		if not placement.is_empty():
			_interact(source, "drop", placement["target"], "", placement["point"])
			return
	elif _model.skin.has("presentation") and _model.objects[source]["input"] == "both" and not _model.rule_for(source, "tap").is_empty():
		_interact(source, "tap")
		return
	_update()

func _input_allowed() -> bool:
	return _model != null and _blocked_text.is_empty() and not _sent and not _leaving and not _paused and not _hidden and not _aid_story_active() and _model.input_free()

func _scene_input_free() -> bool:
	return _input_allowed() and _model.active_conversation().is_empty() and not (_inventory_open or _help_open or _action_sheet or _show_goals)

func _clear_selection() -> void:
	_selection = ""
	_drag = {}
	_world.selected = ""
	_world.target = ""
	_world.drag = {}

func _interact(source: String, mode: String, target: String = "", choice: String = "", point: Variant = null) -> void:
	if not _input_allowed():
		return
	if source == _model.rules.get("inventory", {}).get("container"):
		_toggle_inventory()
		return
	_help_open = false
	_action_sheet = false
	_show_goals = false
	_clear_selection()
	_model.interact(source, mode, target, choice, point)
	if _aid_story != null:
		_aid_rejection()
	_update()

func _aid_rejection() -> void:
	var action: Dictionary = _model.run["action"]
	if action.is_empty():
		return
	var reason: String = action["rule"]
	var rule: Dictionary = _model.interactions.get(reason, {})
	if not rule.is_empty() and rule.get("outcome") != "danger" and reason != "keep-compressions":
		return
	if reason.is_empty():
		reason = {
			"pad-upper": "wrong-upper",
			"pad-side": "wrong-side",
			"device": "device-drop",
			"cloth": "cloth-drop",
		}.get(action["source"], "")
	elif reason == "unsafe-shock" and "analyzed" in _model.run["stages"] and "shockable" not in _model.run["resolved"]:
		reason = "no-shock"
	if reason.is_empty():
		return
	_aid_story.play_coach("coach-" + reason, "急救小教练", _model.notice_text())
	_sync_playback()

func _toggle_inventory() -> void:
	if not _input_allowed():
		return
	var was_open := _inventory_open
	_close_sheets()
	_inventory_open = not was_open
	_update()

func _inventory_event(depart: bool, source: String = "") -> void:
	if not _input_allowed():
		return
	_model.inventory_event(depart, source)
	if _model.run["phase"] != "playing":
		_inventory_open = false
	_update()

func _hint() -> void:
	if not _input_allowed():
		return
	if _coached_layout and _model.rules.has("coaching"):
		_open_help()
		return
	if _deadline_challenge():
		var reopen := not _show_goals
		_close_sheets()
		_show_goals = reopen
	else:
		_model.dispatch({"type": "hint"})
	_update()

func _toggle_pause() -> void:
	if _model == null or _sent or (_model.run["phase"] != "playing" and not _aid_story_active()):
		return
	_paused = not _paused
	_clear_selection()
	if _aid_story_active() and not _paused:
		_aid_story.focus_action.call_deferred()
	_sync_playback()
	_update()

func _restart() -> void:
	if _sent or _leaving:
		return
	_model.reset()
	_audio.reset()
	_paused = false
	_close_sheets()
	_conversation_id = ""
	_conversation_text = ""
	_result_hold = -1.0
	_failure_shown = false
	if _aid_story != null:
		_start_aid_story()
	else:
		_sync_playback()
	_update()

func _close_sheets() -> void:
	_inventory_open = false
	_help_open = false
	_action_sheet = false
	_show_goals = false
	_clear_selection()

func _open_help() -> void:
	if not _input_allowed():
		return
	_close_sheets()
	_help_open = true
	_update()

func _open_actions() -> void:
	if not _input_allowed():
		return
	_close_sheets()
	_action_sheet = true
	_update()

func _sheet_source(id: String) -> void:
	if not _input_allowed():
		return
	_action_sheet = false
	var input: String = _model.objects[id]["input"]
	if input == "tap" or (input == "both" and not _model.rule_for(id, "tap").is_empty()):
		_interact(id, "tap")
	else:
		_begin_selection(id)
		_update()

func _deadline_challenge() -> bool:
	return _model.rules["kind"] == "prevention" and _model.rules["risk"].get("timeout") == "fail"

func _has_collection_hud() -> bool:
	for object: Dictionary in _model.rules["objects"]:
		if object.get("hudAction", false):
			return true
	return false

func _visible_goals() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for goal: Dictionary in _model.rules["goals"]:
		if goal.get("showTarget", true):
			result.append(goal)
	return result

func _progress(for_result: bool = false) -> String:
	if _model.rules.has("inventory"):
		return "背包 %d/%d" % [_model.run["inventory"].size(), int(_model.rules["inventory"]["capacity"])]
	var ids: Array = _model.rules.get("coaching", {}).get("tasks", []).duplicate()
	if ids.is_empty():
		for goal: Dictionary in _visible_goals():
			ids.append(goal["id"])
	if ids.is_empty():
		if not for_result:
			return ""
		ids = _model.rules["completion"]["requires"]
	var done := 0
	for goal: String in ids:
		if goal in _model.run["resolved"]:
			done += 1
	return "%d/%d 项" % [done, ids.size()]

func _inspection() -> String:
	var action: Dictionary = _model.run["action"]
	if action.is_empty():
		return ""
	var rule: Dictionary = _model.interactions.get(action["rule"], {})
	if rule.is_empty():
		return ""
	var labels := PackedStringArray()
	for check: Dictionary in _model.skin["animations"][rule["animation"]].get("checks", []):
		labels.append(("✓ " if float(action["age"]) / float(action["duration"]) >= float(check["at"]) else "○ ") + check["label"])
	return "   ".join(labels)

func _update() -> void:
	if _model == null:
		return
	var card := _model.active_conversation()
	if card.get("id", "") != _conversation_id:
		_conversation_id = card.get("id", "")
		_conversation_text = ""
		_clear_selection()
	if not card.is_empty() and not _model.notice_text().is_empty():
		_conversation_text = _model.notice_text()
	_world.refresh()
	if not _selection.is_empty() and (not _model.input_free() or not _model.enabled(_selection) or not _world.in_scene(_selection)):
		_clear_selection()
	_world.selected = _selection
	_world.drag = _drag
	_world.target = _world.placement(_selection, _drag["point"], _drag["offset"]).get("target", "") if _drag.get("moved", false) else ""
	_audio.advance()
	if _model.run["phase"] == "failed" and not _model.failure_revealing() and not _failure_shown:
		_failure_shown = true
		_audio.result(false)
	elif _model.run["phase"] == "complete" and not _model.run["escaped"] and _result_hold < 0.0:
		_result_hold = maxf(0.0, _audio.result(true))
	_sync_ui()

func _sync_ui() -> void:
	_hint_button.disabled = not _input_allowed()
	_pause_button.disabled = _model == null or (_model.run["phase"] != "playing" and not _aid_story_active())
	if _model == null or not _blocked_text.is_empty():
		_text.text = _blocked_text
		_sync_overlay()
		return
	var run := _model.run
	var seconds := 0
	var countdown: bool = _model.rules["risk"].get("timeout") == "fail" or _model.skin.get("presentation", {}).get("timer") == "countdown"
	var reference: float = _model.rules["risk"]["seconds"]
	if _bar != null:
		_bar.visible = countdown
	if countdown:
		var remainder := maxf(0.0, reference - _model.completion_elapsed_ms() / 1000.0)
		seconds = ceili(remainder)
		var fraction := remainder / reference
		if _bar != null:
			_bar.value = fraction * 100.0
		elif _life_bar != null and _life_fraction != fraction:
			_life_fraction = fraction
			_life_bar.queue_redraw()
	elif _model.rules["risk"].get("mode") == "elapsed":
		seconds = floori(_model.completion_elapsed_ms() / 1000.0)
	else:
		seconds = ceili(maxf(0.0, (100.0 - float(run["risk"])) * reference / 100.0))
	var time_text := "%02d:%02d" % [floori(seconds / 60.0), seconds % 60]
	if _coached_layout:
		time_text = "用时 " + time_text
	if _time.text != time_text:
		_time.text = time_text
		if _fire_training_layout:
			_time.add_theme_color_override("font_color", Color("ffb29a") if seconds <= 10 else CREAM)
	if _aid_training_layout:
		_sync_aid_progress()
	elif not _training_layout:
		var progress := _progress()
		_subtitle.text = "已清理 " + progress if _full_bleed_layout else (("训练倒计时" if countdown else "练习用时") + (" · " + progress if not progress.is_empty() else ""))
	var feedback := _inspection()
	if feedback.is_empty():
		feedback = _model.notice_text()
	if not _selection.is_empty():
		feedback = ""
		var zone := _world.target
		if not zone.is_empty():
			var rule := _model.rule_for(_selection, "drop", zone)
			if rule.get("outcome") == "danger":
				var reason: String = rule["feedback"]
				if _training_layout:
					reason = reason.trim_prefix("错误后果示意｜")
				feedback = "禁止放置：" + reason
	elif run["phase"] in ["settling", "complete"]:
		feedback = str(_model.rules["completion"].get("status", "已完成"))
		if not _training_layout:
			feedback = result_detail()["title"] + " · " + feedback
	elif feedback.is_empty() and run["action"].is_empty():
		if _aid_training_layout:
			feedback = _model.hint_text()
		elif not _training_layout or run["resolved"].is_empty():
			feedback = _model.rules["description"]
	if _training_layout:
		_sync_training_caption(feedback)
	else:
		_text.text = feedback
		_draw_caption.visible = _aid_training_layout or (not feedback.is_empty() and _model.skin.get("presentation", {}).get("noticeAppearance") != "scene")
	_sync_footer()
	if _training_layout:
		_footer_buttons.visible = _footer_buttons.get_child_count() > 0 and not _drag.get("moved", false) and not feedback.begins_with("禁止放置：")
	_sync_overlay()

func _sync_training_caption(feedback: String) -> void:
	var complete: bool = _model.run["phase"] in ["settling", "complete"]
	var instruction := str(result_detail()["title"]) if complete else _model.hint_text()
	var show_instruction := not instruction.is_empty() and not feedback.begins_with("禁止放置：")
	_text.text = instruction if show_instruction else feedback
	_caption_context.text = feedback if show_instruction and _selection.is_empty() and feedback != instruction else ""
	_caption_context.visible = not _caption_context.text.is_empty()
	_draw_caption.show()

func _zone_name(id: String) -> String:
	return _model.skin.get("zoneLabels", {}).get(id, id)

func _sync_footer() -> void:
	var key := "%s:%s:%s:%s:%s" % [_model.input_free(), _selection, _model.run["resolved"], _model.run["inventory"], _model.run["stages"]]
	if _footer_key == key:
		return
	_footer_key = key
	if _full_bleed_layout:
		# A pressed action can update the model immediately. Rebuild its controls
		# after the input event so the pressed button is still in the tree.
		_rebuild_footer.call_deferred()
	else:
		_rebuild_footer()

func _rebuild_footer() -> void:
	_clear_children(_footer_buttons)
	if _model.run["phase"] != "playing":
		return
	if not _selection.is_empty():
		for zone: String in _model.relevant_zones(_selection):
			_footer_button(_zone_name(zone), _interact.bind(_selection, "drop", zone), "Zone_" + zone)
		_footer_button("取消", func() -> void:
			_clear_selection()
			_update(), "CancelSelection")
		return
	if _model.rules.has("inventory"):
		_footer_button(_progress() + " · 查看", _toggle_inventory, "Inventory")
	for object: Dictionary in _model.rules["objects"]:
		if object.get("hudAction", false) and _model.enabled(object["id"]):
			_footer_button(object["label"], _interact.bind(object["id"], "tap"), "Object_" + str(object["id"]))
	if not _coached_layout and _model.rules.has("coaching"):
		_footer_button("练习提示", _open_help, "Coaching")
	if not _training_layout:
		_footer_button("文字操作", _open_actions, "ActionSheet")

func _footer_button(text: String, callback: Callable, key: String) -> void:
	var button := _button(text, callback, 36 if _training_layout else 43, 16 if _full_bleed_layout or _training_layout else 18)
	_layout_control(button, key, key == "Inventory")
	if _full_bleed_layout:
		button.custom_minimum_size.x = 26 + text.length() * 16
	else:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	button.tooltip_text = text
	button.disabled = not _model.input_free()
	_footer_buttons.add_child(button)

func _layout_control(control: Control, id: String, dynamic_text := false) -> void:
	control.name = id.validate_node_name()
	control.set_meta(&"page_layout_selectable", true)
	if dynamic_text:
		control.set_meta(&"page_layout_dynamic_text", true)

func _clear_children(parent: Node) -> void:
	for node: Node in parent.get_children():
		parent.remove_child(node)
		node.queue_free()

func _sync_overlay() -> void:
	var key := ""
	var card: Dictionary = {}
	if not _blocked_text.is_empty():
		key = "blocked"
	elif _paused:
		key = "pause:%s:%s" % [_audio.muted, _world.reduced_motion]
	elif _model != null:
		card = _model.active_conversation()
		if _model.run["phase"] == "failed" and not _model.failure_revealing():
			key = "failed"
		elif _model.run["phase"] == "complete" and _model.run["escaped"]:
			key = "escaped"
		elif not card.is_empty():
			key = "choice:%s:%s" % [card["id"], _model.input_free()]
		elif _inventory_open:
			key = "inventory:%s:%s" % [_model.run["inventory"], _model.input_free()]
		elif _help_open:
			key = "coaching"
		elif _action_sheet:
			key = "actions:%s:%s" % [_model.run["resolved"], _model.run["stages"]]
		elif _show_goals:
			key = "goals"
	if key != _overlay_key:
		_overlay_key = key
		_clear_children(_overlay)
		_inventory_notice = null
		_choice_notice = null
		if key == "blocked":
			var shell := _modal("关卡未加载", "Unavailable")
			shell.add_child(_label(_blocked_text))
			shell.add_child(_button("返回关卡", _exit_level))
		elif key.begins_with("pause:"):
			_make_pause()
		elif key in ["failed", "escaped"]:
			_make_result(key == "escaped")
		elif key.begins_with("choice:"):
			_make_choice(card)
		elif key.begins_with("inventory:"):
			_make_inventory()
		elif key == "coaching":
			_make_coaching()
		elif key.begins_with("actions:"):
			_make_action_sheet()
		elif key == "goals":
			_make_goals()
	if is_instance_valid(_inventory_notice):
		_inventory_notice.text = _model.notice_text() if not _model.notice_text().is_empty() else "背包检查期间，倒计时继续。"
	if is_instance_valid(_choice_notice):
		_choice_notice.text = "正在确认…" if not _model.input_free() else (_conversation_text if not _conversation_text.is_empty() else "请根据场景中的信息回应。选错后可以重新判断。")

func _modal(title: String, id: String) -> VBoxContainer:
	var veil := ColorRect.new()
	veil.color = _palette["veil"]
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	_overlay.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.name = id.validate_node_name()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var panel := PanelContainer.new()
	_layout_control(panel, "Card")
	panel.custom_minimum_size.x = 502
	var style := _style(_palette["modal"], Color("b9a377"), 21, 2)
	style.content_margin_left = 21
	style.content_margin_right = 21
	style.content_margin_top = 17
	style.content_margin_bottom = 17
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var content := VBoxContainer.new()
	content.name = "Content"
	content.custom_minimum_size.x = 460
	content.add_theme_constant_override("separation", 11)
	panel.add_child(content)
	var heading := _label(title, 28, GOLD)
	_layout_control(heading, "Title", id == "Inventory")
	content.add_child(heading)
	return content

func _close_button() -> Button:
	return _button("关闭", func() -> void:
		_close_sheets()
		_update())

func _make_pause() -> void:
	var shell := _modal("练习暂停", "PauseMenu")
	var prompt := "可继续当前练习。" if _deadline_challenge() else _model.pause_hint()
	if not prompt.is_empty():
		shell.add_child(_label(prompt, 21))
	# Let touch release dispatch finish before removing the pressed button.
	var resume_flags := (CONNECT_DEFERRED | CONNECT_ONE_SHOT) if _training_layout or _aid_story != null else 0
	var resume := _button("继续练习", _toggle_pause, 44, 20, resume_flags)
	_layout_control(resume, "Resume")
	Painted.action(resume)
	shell.add_child(resume)
	shell.add_child(_button("开启声音" if _audio.muted else "关闭声音", func() -> void:
		_audio.set_muted_state(not _audio.muted)
		if _aid_story != null:
			_aid_story.set_muted(_audio.muted)
		_update()))
	shell.add_child(_button("恢复动态效果" if _world.reduced_motion else "减少动态效果", func() -> void:
		_world.reduced_motion = not _world.reduced_motion
		if _aid_story != null:
			_aid_story.set_reduced_motion(_world.reduced_motion)
		_update()))
	shell.add_child(_button("重新开始", _restart))
	shell.add_child(_button("返回关卡", _exit_level))

func _make_result(escaped: bool) -> void:
	var detail := result_detail()
	var shell := _modal(detail["title"], "Escaped" if escaped else "Failed")
	shell.add_child(_label(detail["reason"], 22))
	shell.add_child(_label(detail["progress"], 19, MUTED_INK))
	if escaped:
		shell.add_child(_label("安全优先，不为收集物资停留或折返。本次未完成全部训练项目，不发放小红花。", 20))
		shell.add_child(_button("返回关卡", _exit_level))
		shell.add_child(_button("重新练习", _restart))
	else:
		var action := _button("查看结算", _emit_finished.bind(false))
		_layout_control(action, "AcknowledgeFailure")
		shell.add_child(action)
		action.grab_focus.call_deferred()

func _make_choice(card: Dictionary) -> void:
	var shell := _modal(card["title"], "Choice_" + str(card.id))
	shell.add_child(_label(card.get("caption", "应急演练 · 文字对讲"), 16, MUTED_INK))
	shell.add_child(_label(card["reference"], 20, GOLD))
	shell.add_child(_label(card["prompt"], 22))
	for id: String in card["choices"]:
		var rule: Dictionary = _model.interactions[id]
		var button := _button(rule["choice"], _interact.bind(rule["source"], "tap", "", id), 49, 18)
		_layout_control(button, "Choice_" + id)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.disabled = not _model.input_free()
		shell.add_child(button)
	_choice_notice = _label("", 19, MUTED_INK)
	_choice_notice.custom_minimum_size.y = 60
	shell.add_child(_choice_notice)

func _make_inventory() -> void:
	var inventory: Array = _model.run["inventory"]
	var capacity := int(_model.rules["inventory"]["capacity"])
	var shell := _modal("我的背包 · %d/%d" % [inventory.size(), capacity], "Inventory")
	shell.add_child(_label("点击「取出」可重新选择；装满后确认，再出发。", 19, MUTED_INK))
	for index: int in range(capacity):
		var row := HBoxContainer.new()
		row.name = "Slot%d" % (index + 1)
		row.add_theme_constant_override("separation", 12)
		shell.add_child(row)
		var id: String = inventory[index] if index < inventory.size() else ""
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(54, 51)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		if not id.is_empty():
			icon.texture = _world.icon(id)
		row.add_child(icon)
		var label := _label(_model.object_label(id) if not id.is_empty() else "空位", 21)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		if not id.is_empty():
			var remove := _button("取出", _inventory_event.bind(false, id), 41, 18)
			_layout_control(remove, "Unpack_" + id)
			remove.disabled = not _model.input_free()
			row.add_child(remove)
	_inventory_notice = _label("", 19, GOLD)
	shell.add_child(_inventory_notice)
	var depart := _button("确认出发", _inventory_event.bind(true))
	_layout_control(depart, "Depart")
	depart.disabled = inventory.size() != capacity or not _model.input_free()
	shell.add_child(depart)
	shell.add_child(_close_button())

func _make_coaching() -> void:
	var coaching: Dictionary = _model.rules["coaching"]
	var shell := _modal("练习进度与现场提示", "Coaching")
	var lines := PackedStringArray()
	for id: String in coaching["tasks"]:
		lines.append(("✓ " if id in _model.run["resolved"] else "○ ") + str(_model.goals[id]["label"]))
	shell.add_child(_label("   ".join(lines), 19, GOLD))
	if coaching.has("context"):
		shell.add_child(_label(coaching["context"], 20))
	for reminder: String in coaching["reminders"]:
		shell.add_child(_label(reminder, 19))
	shell.add_child(_close_button())

func _make_goals() -> void:
	var shell := _modal("练习提示", "Goals")
	for goal: Dictionary in _visible_goals():
		var row := HBoxContainer.new()
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(56, 52)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = _world.icon(goal["object"])
		row.add_child(icon)
		row.add_child(_label(("✓ " if goal["id"] in _model.run["resolved"] else "○ ") + goal["label"]))
		shell.add_child(row)
	if _has_collection_hud():
		shell.add_child(_label("日常无火烟时整理 · 有火烟时不为收拾物品耽误避险", 18, MUTED_INK))
	shell.add_child(_close_button())

func _make_action_sheet() -> void:
	var shell := _modal("文字操作", "Actions")
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.custom_minimum_size = Vector2(460, 377)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shell.add_child(scroll)
	var columns := VBoxContainer.new()
	columns.name = "Rows"
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 8)
	scroll.add_child(columns)
	for object: Dictionary in _model.rules["objects"]:
		var id: String = object["id"]
		if _model.enabled(id) and (_world.in_scene(id) or object.get("hudAction", false)):
			var button := _button(object["label"], _sheet_source.bind(id))
			_layout_control(button, "Action_" + id)
			columns.add_child(button)
	shell.add_child(_close_button())
