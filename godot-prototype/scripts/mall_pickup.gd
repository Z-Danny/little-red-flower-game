extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Rules = preload("res://scripts/mall_pickup_rules.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const Backdrop = preload("res://assets/find_three/storage-backdrop.gdshader")
const Film = preload("res://scenes/safety_choices_clip.tscn")
const ART := "res://assets/configured_runner/art/levels/mall-pickup-real/"
const DESIGN := Vector2(576, 1024)
const PAPER := Color("fff8e9")
const INK := Color("344740")
const EDGE := Color("a27952")
const TEAL := Color("33665f")
const IDS := ["left", "right"]
const CHILD_START := Rect2(237, 735, 82, 234)
const CHILD_AT_DESK := Rect2(246, 593, 70, 200)

const SHOTS := {
	"desk": ["走到服务台", "孩子在商场服务台向工作人员求助。"],
	"visitors": ["听来客怎么说", "两位来客在公共区域等候。"],
	"call": ["联系家人", "工作人员用你熟悉的号码联系家人。"],
	"records": ["核对记录", "把家人提供的信息和服务台记录对照。"],
	"handoff": ["确认交接", "工作人员确认，可以和家人会合了。"],
}
var _entry: Dictionary
var _content: Dictionary
var _run: Rules
var _art: Dictionary = {}
var _design: Control
var _background: TextureRect
var _child: TextureRect
var _child_motion: Tween
var _step: Label
var _message: Label
var _options: Control
var _evidence: Control
var _cards: Array[Dictionary] = []
var _wrong_overlay: ColorRect
var _wrong_text: Label
var _retry_button: Button
var _clip_overlay: ColorRect
var _handoff: Button
var _pause_overlay: ColorRect
var _pause_button: Button
var _resume_button: Button
var _desk: Button
var _spot_buttons: Array[Button] = []
var _claimant_buttons: Dictionary = {}
var _selected := ""
var _elapsed := 0.0
var _paused := false
var _terminal := false

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_content = Catalog.read_json(str(_entry.get("content_path", Rules.PATH)))
	for id: String in ["mall", "claimant-a", "claimant-b", "staff", "child"]:
		var path := ART + id + ".webp"
		if ResourceLoader.exists(path, "Texture2D"):
			_art[id] = load(path)
	_background = Chrome.image(self, _art.get("mall"), Rect2())
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = Backdrop
	material.set_shader_parameter(&"reflect_edges", true)
	_background.material = material
	_design = Control.new()
	_design.name = "Design"
	_design.mouse_filter = MOUSE_FILTER_IGNORE
	_place(self, _design, Rect2(Vector2.ZERO, DESIGN))
	_build_header()
	resized.connect(_layout)
	_layout()
	if _art.size() != 5 or not Rules.is_valid(_content):
		push_error("Mall pickup content or art is missing")
		_pause_button.hide()
		var error_panel := _panel(_design, "LoadError", Rect2(30, 108, 516, 84), PAPER)
		_label(error_panel, "Message", Rect2(12, 4, 492, 76), "关卡没有加载，请返回地图。", 25)
		return
	_build_scene()
	_build_dialog()
	_build_pause()
	_build_wrong_feedback()
	_restart()

func _layout() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var zoom := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_design.position = (size - DESIGN * zoom) / 2.0
	_design.scale = Vector2(zoom, zoom)
	var material := _background.material as ShaderMaterial
	material.set_shader_parameter(&"scene_fraction", DESIGN * zoom / size)

func _build_header() -> void:
	var header := _panel(_design, "Header", Rect2(16, 12, 544, 64), PAPER)
	var back := _button(header, "Back", Rect2(12, 10, 72, 44), "返回", _leave)
	back.accessibility_name = "返回地图"
	_label(header, "Title", Rect2(73, 0, 398, 64), str(_entry.get("title", "谁来接我？")), 32, false)
	_pause_button = _button(header, "Pause", Rect2(460, 10, 72, 44), "暂停", _set_pause.bind(true))

func _build_scene() -> void:
	var room := Control.new()
	room.name = "Mall"
	room.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_design, room, Rect2(Vector2.ZERO, DESIGN))
	var staff_clip := Control.new()
	staff_clip.name = "Staff"
	staff_clip.clip_contents = true
	staff_clip.mouse_filter = MOUSE_FILTER_IGNORE
	_place(room, staff_clip, Rect2(240, 304, 96, 125))
	Chrome.image(staff_clip, _art["staff"], Rect2(7, 0, 82, 307), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	Chrome.image(room, _art["claimant-a"], Rect2(94, 568, 108, 314), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	Chrome.image(room, _art["claimant-b"], Rect2(363, 568, 108, 314), TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	_child = Chrome.image(room, _art["child"], CHILD_START, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
	var sign := _panel(room, "ServiceSign", Rect2(242, 506, 92, 32), Color("edf4df"))
	_label(sign, "Title", Rect2(3, 0, 86, 32), "服务台", 18, false)
	var shop := _button(room, "Shop", Rect2(23, 352, 108, 43), "去店铺", _act.bind("spot", "shop"))
	var exit := _button(room, "Exit", Rect2(430, 352, 123, 43), "去出口", _act.bind("spot", "exit"))
	for direction: Button in [shop, exit]:
		direction.add_theme_font_size_override("font_size", 18)
		_spot_buttons.append(direction)
	_desk = _hotspot(room, "ServiceDesk", Rect2(72, 418, 432, 180), "服务台", _act.bind("desk", ""))
	var staff := _hotspot(room, "AskStaff", Rect2(238, 312, 100, 105), "服务台工作人员", _act.bind("desk", ""))
	_spot_buttons.append(staff)
	for i in IDS.size():
		var id: String = IDS[i]
		var x := 148.0 if i == 0 else 417.0
		var figure := _hotspot(room, "Claimant_" + id, Rect2(x - 57, 568, 114, 315), "", _choose_claimant.bind(id))
		var name_tag := _button(room, "Name_" + id, Rect2(x - 79, 880, 158, 44), "", _choose_claimant.bind(id))
		_claimant_buttons[id] = {"figure": figure, "tag": name_tag}

func _build_dialog() -> void:
	var story := _panel(_design, "Story", Rect2(20, 94, 536, 145), PAPER)
	_step = _label(story, "Step", Rect2(14, 8, 508, 35), "", 24)
	_step.add_theme_color_override("font_color", TEAL)
	_message = _label(story, "Message", Rect2(22, 43, 492, 91), "", 23)
	_options = Control.new()
	_options.name = "FamilyContact"
	_options.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_design, _options, Rect2(32, 253, 512, 55))
	for i in _content.contact_options.size():
		var option: Dictionary = _content.contact_options[i]
		var choice := _button(_options, option.id, Rect2(i * 173, 0, 166, 55), option.label, _act.bind("contact", option.id))
		choice.add_theme_font_size_override("font_size", 18)
	_handoff = _button(_design, "Handoff", Rect2(125, 327, 326, 53), "", _confirm)
	_build_evidence()

func _build_evidence() -> void:
	_evidence = _panel(_design, "Evidence", Rect2(20, 251, 536, 320), PAPER)
	_label(_evidence, "Title", Rect2(12, 1, 512, 41), "选两条来自不同来源的记录", 20, false)
	for i: int in range(_content.evidence.size()):
		var x := 13 + (i % 2) * 258
		var y := 43 + floori(i / 2.0) * 90
		var card := _button(_evidence, "Evidence%d" % (i + 1), Rect2(x, y, 252, 82), "", _choose_evidence.bind(i))
		var source := _label(card, "Source", Rect2(8, 3, 236, 25), "", 17, false)
		source.add_theme_color_override("font_color", TEAL)
		var body := _label(card, "Record", Rect2(7, 25, 238, 53), "", 18)
		_cards.append({"button": card, "source": source, "body": body})

func _build_wrong_feedback() -> void:
	_wrong_overlay = ColorRect.new()
	_wrong_overlay.name = "ChoiceBlocked"
	_wrong_overlay.color = Color("192b2db8")
	_wrong_overlay.mouse_filter = MOUSE_FILTER_STOP
	add_child(_wrong_overlay)
	_wrong_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := _panel(_wrong_overlay, "Card", Rect2(-230, -102, 460, 204), PAPER)
	card.set_anchors_preset(Control.PRESET_CENTER, true)
	_label(card, "Title", Rect2(15, 11, 430, 46), "先停一下", 28, false)
	_wrong_text = _label(card, "Message", Rect2(24, 54, 412, 70), "", 21)
	_retry_button = _button(card, "RetryChoice", Rect2(81, 135, 298, 54), "返回重选", _act.bind("dismiss", ""))
	_wrong_overlay.hide()

func _build_pause() -> void:
	_pause_overlay = ColorRect.new()
	_pause_overlay.name = "PauseOverlay"
	_pause_overlay.color = Color("26373296")
	_pause_overlay.mouse_filter = MOUSE_FILTER_STOP
	add_child(_pause_overlay)
	_pause_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := _panel(_pause_overlay, "Card", Rect2(-185, -132, 370, 264), PAPER)
	card.set_anchors_preset(Control.PRESET_CENTER, true)
	_label(card, "Title", Rect2(14, 8, 342, 54), "暂停", 30)
	_resume_button = _button(card, "Resume", Rect2(22, 66, 326, 51), "继续", _set_pause.bind(false))
	_button(card, "Restart", Rect2(22, 127, 326, 51), "重来", _restart)
	_button(card, "ExitMap", Rect2(22, 188, 326, 51), "返回地图", _leave)
	_pause_overlay.hide()

func _restart() -> void:
	_run = Rules.new(_content)
	_elapsed = 0.0
	_selected = ""
	if _child_motion != null:
		_child_motion.kill()
	_child.position = CHILD_START.position
	_child.size = CHILD_START.size
	_set_pause(false)
	_sync()

func _set_pause(paused: bool) -> void:
	if _terminal or _pause_overlay == null:
		return
	var was_paused := _paused
	_paused = paused
	_pause_overlay.visible = paused
	_design.process_mode = Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	if paused:
		_resume_button.grab_focus()
	elif was_paused:
		_pause_button.grab_focus()

func _process(delta: float) -> void:
	if _run != null and not _paused and not _terminal and _clip_overlay == null:
		_elapsed += delta

func _unhandled_input(event: InputEvent) -> void:
	if _run == null or not event.is_action_pressed(&"ui_cancel") or _terminal:
		return
	if _clip_overlay != null:
		_end_shot()
	elif _run.feedback_open:
		_act("dismiss", "")
	else:
		_set_pause(not _paused)
	get_viewport().set_input_as_handled()

func _choose_claimant(id: String) -> void:
	if _run.phase == Rules.HANDOFF:
		_act("handoff", id)
	else:
		_act("claimant", id)

func _choose_evidence(index: int) -> void:
	var record: Dictionary = _run.evidence[index]
	_act("evidence", record.id)

func _confirm() -> void:
	if not _selected.is_empty():
		_act("handoff", _selected)

func _act(action: String, id: String) -> void:
	if _paused or _terminal or _clip_overlay != null:
		return
	var outcome := _run.act(action, id)
	if outcome == "ignored":
		return
	if action == "claimant":
		_selected = id
	elif action in ["desk", "spot", "contact"]:
		_selected = ""
	if action == "desk":
		_child_motion = create_tween().set_parallel(true).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
		_child_motion.tween_property(_child, "position", CHILD_AT_DESK.position, 0.6)
		_child_motion.tween_property(_child, "size", CHILD_AT_DESK.size, 0.6)
	match outcome:
		"wrong": cue_requested.emit("wrong")
		"finished": cue_requested.emit("confirm")
		"correct": cue_requested.emit("correct")
	_sync()
	var shot := _shot_for(action, id, outcome)
	if not shot.is_empty() and _show_shot(shot):
		return
	_finish_if_ready()

func _shot_for(action: String, id: String, outcome: String) -> String:
	if outcome not in ["correct", "info", "selected", "finished"]:
		return ""
	match action:
		"desk": return "desk"
		"claimant": return "visitors"
		"contact": return "call"
		"evidence": return "call" if outcome == "selected" and id.begins_with("family_") else "records"
		"handoff": return "handoff"
	return ""

func _show_shot(shot: String) -> bool:
	var path := ART + shot + ".ogv"
	if not ResourceLoader.exists(path, "VideoStream"):
		return false
	var meta: Array = SHOTS[shot]
	_clip_overlay = ColorRect.new()
	_clip_overlay.name = "ActionFilm"
	_clip_overlay.color = Color("101d22de")
	_clip_overlay.mouse_filter = MOUSE_FILTER_STOP
	add_child(_clip_overlay)
	_clip_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var clip := Film.instantiate()
	clip.configure({
		"video": path, "poster": ART + "mall.webp", "autoplay": true,
		"title": meta[0], "synopsis": meta[1], "captions": [{"at": 0.0, "text": meta[1]}],
	}, true)
	clip.finished.connect(_end_shot)
	_clip_overlay.add_child(clip)
	return true

func _end_shot() -> void:
	if _clip_overlay == null:
		return
	_clip_overlay.hide()
	_clip_overlay.queue_free()
	_clip_overlay = null
	_finish_if_ready()

func _finish_if_ready() -> void:
	if not _run.is_done() or _terminal:
		return
	_terminal = true
	_send_result.call_deferred()

func _send_result() -> void:
	finished.emit(true, _elapsed)

func _sync() -> void:
	var initial: bool = _run.phase == Rules.FIND_DESK
	var at_desk: bool = _run.phase == Rules.CONTACT
	var comparing: bool = _run.phase == Rules.VERIFY
	var verified: bool = _run.phase == Rules.HANDOFF
	var choosing := initial or verified
	var was_blocked := _wrong_overlay.visible
	_wrong_overlay.visible = _run.feedback_open
	if _run.feedback_open:
		_wrong_text.text = _run.notice
		if not was_blocked:
			_retry_button.grab_focus()
		return
	_evidence.visible = comparing
	if comparing:
		for i in _cards.size():
			var slot: Dictionary = _cards[i]
			var record: Dictionary = _run.evidence[i]
			slot.source.text = record.source
			slot.body.text = record.text
			slot.button.accessibility_name = record.source + " " + record.text
			slot.button.disabled = record.id in _run.matched_evidence
			slot.button.modulate = Color("d0ecd0") if slot.button.disabled else (Color("f6d488") if record.id == _run.selected_evidence else Color.WHITE)
	_desk.visible = initial
	for button: Button in _spot_buttons:
		button.visible = initial
	_options.visible = at_desk
	_handoff.visible = initial and not _selected.is_empty()
	_handoff.text = "跟这位来客走"
	for claimant: Dictionary in _run.variant.claimants:
		var pair: Dictionary = _claimant_buttons[claimant.id]
		pair.figure.visible = choosing
		pair.figure.accessibility_name = claimant.name
		pair.tag.visible = choosing
		pair.tag.text = claimant.name
		pair.tag.modulate = Color("fff1bd") if claimant.id == _selected else Color.WHITE
	_message.text = _run.notice
	match _run.phase:
		Rules.FIND_DESK:
			_step.text = "和家人走散了"
			if _run.notice == _content.task:
				_message.text = _content.opening
		Rules.CONTACT:
			_step.text = "联系家人"
		Rules.VERIFY:
			_step.text = "核对记录 %d/2" % (_run.check_index + 1)
			_message.text = _content.checks[_run.check_index].prompt
		Rules.HANDOFF:
			_step.text = "确认交接"
			_message.text = _content.handoff_prompt
		Rules.DONE:
			_step.text = _content.result

func _leave() -> void:
	if _terminal:
		return
	_terminal = true
	exited.emit()

func result_detail() -> Dictionary:
	return {"title": _content.result, "summary": _content.summary, "safe_art": _art["mall"], "hide_elapsed": true}

func _panel(parent: Control, id: String, box: Rect2, tint: Color) -> Panel:
	var panel := Panel.new()
	panel.name = id
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(tint))
	_place(parent, panel, box)
	panel.set_meta(&"page_layout_selectable", true)
	return panel

func _style(tint: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = tint
	style.border_color = EDGE
	style.set_border_width_all(2)
	style.set_corner_radius_all(19)
	style.shadow_color = Color("6448324d")
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 2)
	return style

func _label(parent: Control, id: String, box: Rect2, value: String, font_size: int, wrap := true) -> Label:
	var label := Label.new()
	label.name = id
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", INK)
	_place(parent, label, box)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = value
	return label

func _button(parent: Control, id: String, box: Rect2, value: String, pressed: Callable) -> Button:
	var button := Button.new()
	button.name = id
	button.text = value
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 22)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_stylebox_override("normal", _style(Color("ffe4ad")))
	button.add_theme_stylebox_override("hover", _style(Color("fff0ca")))
	button.add_theme_stylebox_override("pressed", _style(Color("efc784")))
	_place(parent, button, box)
	button.set_meta(&"page_layout_selectable", true)
	button.pressed.connect(pressed)
	return button

func _hotspot(parent: Control, id: String, box: Rect2, label: String, pressed: Callable) -> Button:
	var button := _button(parent, id, box, "", pressed)
	button.accessibility_name = label
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	return button

func _place(parent: Control, child: Control, box: Rect2) -> void:
	parent.add_child(child)
	child.position = box.position
	child.size = box.size
