extends "res://scripts/scene_actions.gd"

enum Phase { OBSERVE, READ_NOTICE, DECIDE, SAFE }

const LAKE := Color("36584b")
const MARK := Color("fce7a0")
const RED_INK := Color("78392d")
const REPORT_RECT := Rect2(66, 40, 404, 62)
const MAP_PANEL := Rect2(24, 268, 528, 574)
const STUDENT_SIZE := Vector2(67, 112)
const OBSERVATION_AREA := Rect2(0, 234, 576, 625)

static var _next_notice_index := 0

var _phase := Phase.OBSERVE
var _found: Dictionary = {}
var _evidence_overlay: Control
var _evidence_buttons: Dictionary = {}
var _corridor_check: Button
var _update: Dictionary
var _report: Button
var _route_buttons: Dictionary = {}
var _team: TextureRect

func _ready() -> void:
	super._ready()
	if is_instance_valid(_background):
		_background.resized.connect(_align_evidence)

func _valid() -> bool:
	if not _asset_exists(_skin.get("background")) or not _asset_exists(_skin.get("student")):
		return false
	var evidence: Dictionary = _rules.get("evidence", {})
	var routes: Dictionary = _rules.get("routes", {})
	var notices: Array = _rules.get("notices", [])
	if evidence.size() != 2 or routes.size() != 3 or notices.size() != 2:
		return false
	if not _has_rect(_skin, "corridor_check"):
		return false
	for id: String in evidence:
		var visual: Dictionary = _skin.get("evidence", {}).get(id, {})
		if not _has_rect(visual, "hit") or not _has_rect(visual, "marker"):
			return false
	for id: String in routes:
		if not _has_rect(_skin.get("map_nodes", {}), id):
			return false
	return notices[0].destination == "foyer" and notices[1].destination == "corridor"

func _restart() -> void:
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_pending = ""
	_elapsed = 0.0
	_phase = Phase.OBSERVE
	_found.clear()
	_route_buttons.clear()
	_update = _rules.notices[_next_notice_index]
	_next_notice_index = (_next_notice_index + 1) % _rules.notices.size()
	_new_board("Observation")
	_opening().text = _rules.opening
	_set_feedback("点出画面里两处雨水带来的隐患。")
	_finish_button.hide()
	if not is_instance_valid(_report):
		_report = _button(_footer, REPORT_RECT, "告诉老师")
		_report.name = "ReportToTeacher"
		_report.pressed.connect(_report_evidence)
	_report.hide()
	_evidence_buttons.clear()
	_evidence_overlay = _layer(_board)
	var background_check := _button(_board, OBSERVATION_AREA, "", true)
	background_check.focus_mode = FOCUS_NONE
	background_check.pressed.connect(_observe_miss.bind(false))
	_corridor_check = _button(_board, Rect2(), "", true)
	_corridor_check.name = "CheckCorridor"
	_corridor_check.accessibility_name = "查看东连廊"
	_corridor_check.pressed.connect(_observe_miss.bind(true))
	for id: String in _rules.evidence:
		var target := _button(_board, Rect2(), "", true)
		_evidence_buttons[id] = target
		target.name = "Check_" + id
		target.accessibility_name = "查看左侧庭院" if id == "courtyard" else "查看门口地砖"
		target.pressed.connect(_mark_evidence.bind(id, target))
	_align_evidence()
	_update_progress()

func _layout() -> void:
	super._layout()
	_align_evidence()

func _align_evidence() -> void:
	if not is_instance_valid(_background) or _design.scale.x <= 0.0:
		return
	var view := _background.size
	var width_ratio := view.x / DESIGN.x
	var height_ratio := view.y / DESIGN.y
	# Keep the whole portrait visible in wide windows where cover would hide the wet floor.
	var fit_portrait := width_ratio > height_ratio * 1.05
	_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED if fit_portrait else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	if not is_instance_valid(_evidence_overlay):
		return
	# Convert the displayed artwork bounds to the shared HUD's design coordinates.
	var picture_scale := height_ratio if fit_portrait else maxf(width_ratio, height_ratio)
	var origin := _background.position + (view - DESIGN * picture_scale) * 0.5
	var art_scale := picture_scale / _design.scale.x
	var art_origin := (origin - _design.position) / _design.scale
	if art_scale <= 0.0:
		return
	_evidence_overlay.position = art_origin
	_evidence_overlay.scale = Vector2.ONE * art_scale
	for id: String in _evidence_buttons:
		_position_hit(_evidence_buttons[id], _rect(_skin.evidence[id].hit), art_origin, art_scale)
	_position_hit(_corridor_check, _rect(_skin.corridor_check), art_origin, art_scale)

func _position_hit(button: Button, world: Rect2, origin: Vector2, art_scale: float) -> void:
	var box := Rect2(origin + world.position * art_scale, world.size * art_scale).intersection(OBSERVATION_AREA)
	button.position = box.position
	button.size = box.size

func _new_board(board_name: String) -> void:
	_evidence_overlay = null
	if is_instance_valid(_board):
		_design.remove_child(_board)
		_board.queue_free()
	_board = _layer(_design)
	_board.name = board_name
	_design.move_child(_board, 0)

func _input(_event: InputEvent) -> void:
	# This level uses regular buttons for touch, pointer, and keyboard input.
	pass

func _can_act() -> bool:
	return not _terminal and not _paused and not _hidden and _pending.is_empty()

func _observe_miss(corridor: bool) -> void:
	if not _can_act() or _phase != Phase.OBSERVE:
		return
	cue_requested.emit("wrong")
	_set_feedback("光看连廊的样子，还不能确认它开放了。" if corridor else "再看看雨水流到哪里了。")

func _mark_evidence(id: String, target: Button) -> void:
	if not _can_act() or _phase != Phase.OBSERVE or _found.has(id):
		return
	_found[id] = true
	target.disabled = true
	target.focus_mode = FOCUS_NONE
	var evidence: Dictionary = _rules.evidence[id]
	_draw_marker(_rect(_skin.evidence[id].marker), evidence.label)
	cue_requested.emit("correct")
	if _found.size() == _rules.evidence.size():
		_phase = Phase.READ_NOTICE
		_opening().text = "庭院积水，门口地砖也湿了。先从门厅告诉老师。"
		_notice.hide()
		_report.show()
		_report.grab_focus()
	else:
		_set_feedback(evidence.feedback)
	_update_progress()

func _draw_marker(box: Rect2, caption: String) -> void:
	var center := box.get_center()
	var points := PackedVector2Array()
	for index in 40:
		var angle := TAU * float(index) / 40.0
		points.append(center + Vector2(cos(angle), sin(angle)) * box.size * 0.5)
	_draw_line(_evidence_overlay, points, Color("44281a"), 8.0, true)
	_draw_line(_evidence_overlay, points, MARK, 4.0, true)
	var card := _paper(_evidence_overlay, Rect2(center.x - 74, box.position.y - 25, 148, 43), "recipe")
	_label(card, Rect2(4, 1, 140, 41), caption, 24, INK)

func _report_evidence() -> void:
	if not _can_act() or _phase != Phase.READ_NOTICE:
		return
	_phase = Phase.DECIDE
	_report.hide()
	_opening().text = _update.message
	_set_feedback("老师收到了报告。按最新通知点选下一步。")
	_new_board("RouteMap")
	_build_map()
	_update_progress()
	cue_requested.emit("correct")

func _build_map() -> void:
	var map_panel := Panel.new()
	map_panel.name = "RouteDiagram"
	map_panel.mouse_filter = MOUSE_FILTER_IGNORE
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("f8efdbee")
	paper.border_color = LAKE
	paper.set_border_width_all(3)
	paper.set_corner_radius_all(21)
	map_panel.add_theme_stylebox_override("panel", paper)
	_place(_board, map_panel, MAP_PANEL)
	_label(_board, Rect2(45, 283, 486, 47), "门厅路线图", 27, LAKE)
	var origin := _node_center("foyer")
	_draw_line(_board, PackedVector2Array([_node_center("courtyard"), origin, _node_center("corridor")]), Color("786a58"), 5.0)
	_label(_board, Rect2(40, 346, 206, 42), "室外有积水", 23, RED_INK)
	_label(_board, Rect2(332, 346, 202, 42), "室内连廊", 23, LAKE)
	_label(_board, Rect2(119, 743, 338, 48), "从教学楼门厅出发", 23, LAKE)
	for id: String in _rules.routes:
		var button := _button(_board, _rect(_skin.map_nodes[id]), _rules.routes[id])
		button.name = "Route_" + id
		button.add_theme_font_size_override("font_size", 25)
		button.pressed.connect(_choose_route.bind(id))
		_route_buttons[id] = button
	_team = _image(_board, _skin.student, Rect2(_student_position("foyer"), STUDENT_SIZE))
	_team.name = "Student"
	_route_buttons.foyer.grab_focus()

func _choose_route(id: String) -> void:
	if not _can_act() or _phase != Phase.DECIDE:
		return
	if id != _update.destination:
		cue_requested.emit("wrong")
		match id:
			"courtyard":
				_set_feedback("庭院有积水。留在室内，按通知行动。")
			"corridor":
				_set_feedback("东连廊临时封闭。再看一眼校方通知。")
			"foyer":
				_set_feedback("东连廊已开放，老师正在组织大家通行。")
		return
	_pending = id
	for button: Button in _route_buttons.values():
		button.disabled = true
	if id == "corridor":
		var path := PackedVector2Array([_node_center("foyer"), _node_center(id)])
		var cleared_path := _draw_line(_board, path, LAKE, 9.0)
		_board.move_child(cleared_path, 3)
		_active_tween = _team.create_tween()
		var duration := 0.08 if _reduce_motion else 0.72
		_active_tween.tween_property(_team, "position", _student_position(id), duration).set_trans(Tween.TRANS_SINE)
		_active_tween.tween_callback(_arrive.bind(id))
	else:
		_arrive(id)

func _arrive(id: String) -> void:
	_pending = ""
	_phase = Phase.SAFE
	_route_buttons[id].text = "已在门厅" if id == "foyer" else "已通过连廊"
	_opening().text = _update.feedback
	_notice.position = Vector2(29, 1)
	_notice.size = Vector2(478, 69)
	_notice.text = "已向老师报告两处隐患，全班安全。"
	_notice.show()
	_finish_button.text = "完成巡查"
	_finish_button.show()
	_finish_button.grab_focus()
	_update_progress()
	cue_requested.emit("correct")

func _draw_line(parent: Node, points: PackedVector2Array, color: Color, width: float, closed := false) -> Line2D:
	var line := Line2D.new()
	line.points = points
	line.default_color = color
	line.width = width
	line.closed = closed
	line.antialiased = true
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	parent.add_child(line)
	return line

func _node_center(id: String) -> Vector2:
	return _rect(_skin.map_nodes[id]).get_center()

func _student_position(id: String) -> Vector2:
	var box := _rect(_skin.map_nodes[id])
	var center_x := box.get_center().x
	if id == "corridor":
		return Vector2(box.end.x - STUDENT_SIZE.x - 9, box.end.y + 3)
	return Vector2(center_x - STUDENT_SIZE.x * 0.5, box.position.y - STUDENT_SIZE.y + 6)

func _opening() -> Label:
	return _brief.get_node("Opening") as Label

func _set_feedback(message: String) -> void:
	_notice.position = Vector2(28, 10)
	_notice.size = Vector2(480, 113)
	_notice.text = message
	_notice.show()

func _update_progress() -> void:
	match _phase:
		Phase.OBSERVE, Phase.READ_NOTICE:
			_progress.text = "已找到 %d / %d 处" % [_found.size(), _rules.evidence.size()]
		Phase.DECIDE:
			_progress.text = "校方最新通知"
		Phase.SAFE:
			_progress.text = _update.result

func _finish() -> void:
	if not _can_act() or _phase != Phase.SAFE:
		return
	_terminal = true
	finished.emit(true, _elapsed)

func result_detail() -> Dictionary:
	return {"title": _update.get("result", "巡查完成"), "summary": _rules.get("summary", "")}

func prepare_result_backdrop() -> void:
	super.prepare_result_backdrop()
	_board.hide()
