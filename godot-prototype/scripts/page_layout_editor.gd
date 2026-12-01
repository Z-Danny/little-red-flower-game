extends Node

signal editing_changed(enabled: bool)

const PageLayoutRuntime = preload("res://scripts/page_layout_runtime.gd")
const PageLayoutOverrides = preload("res://scripts/page_layout_overrides.gd")
const SELECTION_COLOR := Color("fff1ac")
const DOCK_HEIGHT := 292.0
const MAX_OFFSET := 8192

var _host: Control
var _browser: JavaScriptObject
var _runtime: PageLayoutRuntime
var _open: Button
var _canvas: Control
var _dock: PanelContainer
var _layers: OptionButton
var _mode_button: Button
var _restore_button: Button
var _save_button: Button
var _close_button: Button
var _reset_button: Button
var _x_field: SpinBox
var _y_field: SpinBox
var _font_size: SpinBox
var _font_family: OptionButton
var _text_box: TextEdit
var _status: Label
var _selected: Control
var _listed: Array[Control] = []
var _old_focus: Control
var _old_mode := Node.PROCESS_MODE_INHERIT
var _at_top := false
var _syncing_fields := false
var _dragging := false
var _drag_start := Vector2.ZERO
var _drag_offset := Vector2i.ZERO
var _drag_to_local := Transform2D.IDENTITY

func setup(host: Control, browser: JavaScriptObject = null) -> void:
	_host = host
	_browser = browser
	_canvas = Control.new()
	_canvas.name = "PageLayoutCanvas"
	_canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	_canvas.mouse_default_cursor_shape = Control.CURSOR_MOVE
	_host.add_child(_canvas)
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.gui_input.connect(_canvas_input)
	_canvas.draw.connect(_draw_selection)
	_canvas.hide()
	if _browser != null:
		return

	_open = Button.new()
	_open.name = "EditPageLayout"
	_open.text = "页面布局"
	_host.add_child(_open)
	_open.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_open.offset_left = -154.0
	_open.offset_right = -16.0
	_open.offset_top = -66.0
	_open.offset_bottom = -16.0
	_open.pressed.connect(begin_editing)
	_open.hide()

	_dock = PanelContainer.new()
	_dock.name = "PageLayoutInspector"
	_dock.add_theme_stylebox_override("panel", host.get_theme_stylebox("panel", "Panel"))
	_host.add_child(_dock)
	var column := VBoxContainer.new()
	_dock.add_child(column)
	var selection_row := HBoxContainer.new()
	column.add_child(selection_row)
	_layers = OptionButton.new()
	_layers.fit_to_longest_item = false
	_layers.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layers.item_selected.connect(_select_layer)
	selection_row.add_child(_layers)
	_reset_button = _add_button(selection_row, "重置此项", _reset_selection)
	_mode_button = _add_button(selection_row, "面板移到上方", _flip_dock)

	var position_row := HBoxContainer.new()
	column.add_child(position_row)
	_x_field = _add_spin(position_row, "X", -MAX_OFFSET, MAX_OFFSET, "相对原位置的水平偏移")
	_y_field = _add_spin(position_row, "Y", -MAX_OFFSET, MAX_OFFSET, "相对原位置的垂直偏移")
	_x_field.value_changed.connect(_preview_offset)
	_y_field.value_changed.connect(_preview_offset)

	var font_row := HBoxContainer.new()
	column.add_child(font_row)
	_font_size = _add_spin(font_row, "字号", 0, 144, "0 沿用原字号；可设置 8–144")
	_font_size.value_changed.connect(_preview_font_size)
	_font_family = OptionButton.new()
	_font_family.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for title in ["原字体", "绘本正文", "绘本标题"]:
		_font_family.add_item(title)
	_font_family.item_selected.connect(_preview_font_family)
	font_row.add_child(_font_family)

	_text_box = TextEdit.new()
	_text_box.name = "PageText"
	_text_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_box.custom_minimum_size.y = 54.0
	_text_box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text_box.add_theme_font_size_override("font_size", 22)
	_text_box.text_changed.connect(_preview_text)
	column.add_child(_text_box)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 18)
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(_status)
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(actions)
	_restore_button = _add_button(actions, "恢复上次保存", _restore)
	_save_button = _add_button(actions, "保存", _save)
	_close_button = _add_button(actions, "关闭", _close)
	_place_dock()
	_dock.hide()

func _add_button(row: HBoxContainer, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.custom_minimum_size.y = 36.0
	button.add_theme_font_size_override("font_size", 20)
	row.add_child(button)
	button.pressed.connect(action)
	return button

func _add_spin(row: HBoxContainer, title: String, minimum: int, maximum: int, hint: String) -> SpinBox:
	var label := Label.new()
	label.text = title
	label.add_theme_font_size_override("font_size", 18)
	row.add_child(label)
	var field := SpinBox.new()
	field.min_value = minimum
	field.max_value = maximum
	field.rounded = true
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_font_size_override("font_size", 18)
	field.get_line_edit().add_theme_font_size_override("font_size", 18)
	field.tooltip_text = hint
	label.tooltip_text = hint
	row.add_child(field)
	return field

func set_target(runtime: PageLayoutRuntime) -> void:
	if runtime == _runtime:
		return
	if is_editing():
		_close()
	_runtime = runtime
	if _browser == null:
		_open.visible = is_instance_valid(_runtime)
	elif is_instance_valid(_runtime):
		_rebuild_layers()
		_publish_inspector()

func is_editing() -> bool:
	return is_instance_valid(_canvas) and _canvas.visible

func can_leave() -> bool:
	if is_editing() and _runtime.draft != _runtime.committed:
		if _browser != null:
			return _save()
		_refresh("请先保存或放弃这次修改")
		return false
	return true

func set_editing(enabled: bool) -> void:
	if enabled:
		begin_editing()
	elif is_editing() and can_leave():
		_close()

func begin_editing() -> void:
	if is_editing() or not is_instance_valid(_runtime) or not is_instance_valid(_runtime.page):
		return
	_old_focus = _host.get_viewport().gui_get_focus_owner()
	if is_instance_valid(_old_focus):
		_old_focus.release_focus()
	if _runtime.page.has_method(&"prepare_layout_editing"):
		_runtime.page.prepare_layout_editing()
	_old_mode = _runtime.page.process_mode
	_runtime.page.process_mode = Node.PROCESS_MODE_DISABLED
	if _browser == null:
		_open.hide()
		_dock.show()
	_canvas.show()
	var read_error := _runtime.refresh_browser_document()
	_rebuild_layers()
	_select(null)
	if read_error != OK:
		_refresh("读取草稿失败，已保留当前画面")
	editing_changed.emit(true)

func _close() -> void:
	if is_instance_valid(_runtime) and is_instance_valid(_runtime.page):
		_runtime.restore()
		_runtime.page.process_mode = _old_mode
	_dragging = false
	_selected = null
	_listed.clear()
	if _browser == null:
		_dock.hide()
		_open.visible = is_instance_valid(_runtime)
	_canvas.hide()
	if is_instance_valid(_old_focus) and _old_focus.is_visible_in_tree():
		_old_focus.grab_focus()
	_old_focus = null
	if _browser != null and is_instance_valid(_runtime):
		_rebuild_layers()
		_publish_inspector()
	editing_changed.emit(false)

func _flip_dock() -> void:
	_at_top = not _at_top
	_place_dock()
	_mode_button.text = "面板移到底部" if _at_top else "面板移到上方"

func _place_dock() -> void:
	_dock.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE if _at_top else Control.PRESET_BOTTOM_WIDE)
	_dock.offset_left = 10.0
	_dock.offset_right = -10.0
	_dock.offset_top = 8.0 if _at_top else -DOCK_HEIGHT - 8.0
	_dock.offset_bottom = DOCK_HEIGHT + 8.0 if _at_top else -8.0

func _rebuild_layers() -> void:
	_listed = _runtime.targets()
	if _browser != null:
		return
	_layers.clear()
	_layers.add_item("选择元素")
	for target: Control in _listed:
		_layers.add_item(_label_for(target))

func _label_for(target: Control) -> String:
	var original: Variant = _runtime.base_text(target)
	if original is String and not original.strip_edges().is_empty():
		return original.replace("\n", " ").left(36)
	if not target.accessibility_name.is_empty():
		return target.accessibility_name
	if not target.tooltip_text.is_empty():
		return target.tooltip_text.replace("\n", " ").left(36)
	return String(target.name)

func _select_layer(index: int) -> void:
	_select(_listed[index - 1] if index > 0 and is_instance_valid(_listed[index - 1]) else null)

func _select(control: Control) -> void:
	_selected = control
	if _browser == null:
		_layers.select(_listed.find(control) + 1)
	_sync_fields()
	_refresh()

func _sync_fields() -> void:
	if _browser != null:
		return
	var selected := is_instance_valid(_selected)
	var original: Variant = _runtime.base_text(_selected) if selected else null
	var draft := _selected_draft()
	var offset: Vector2i = draft.get("offset", Vector2i.ZERO)
	var can_edit_font := selected and _runtime.can_edit_font(_selected)
	_syncing_fields = true
	_x_field.editable = selected
	_y_field.editable = selected
	_x_field.set_value_no_signal(offset.x)
	_y_field.set_value_no_signal(offset.y)
	_font_size.editable = can_edit_font
	_font_size.set_value_no_signal(draft.get("font_size", 0))
	_font_size.tooltip_text = "0 沿用原字号；可设置 8–144"
	if can_edit_font and not draft.has("font_size"):
		_font_size.tooltip_text += "（当前 %d）" % _runtime.font_size_for(_selected)
	_font_family.disabled = not can_edit_font
	_font_family.select(["", "ui", "display"].find(draft.get("font_family", "")))
	_text_box.editable = original != null
	_text_box.text = draft.get("text", original) if original != null else ""
	_text_box.placeholder_text = "点选画面中的文字，或从上方列表选择元素" if _selected == null else "这个元素没有独立文案"
	_syncing_fields = false

func _selected_draft() -> Dictionary:
	if not is_instance_valid(_selected):
		return {}
	return _runtime.draft.get(_runtime.path_for(_selected), {})

func _preview_text() -> void:
	if _syncing_fields or not is_instance_valid(_selected) or not _text_box.editable:
		return
	var change := _selected_draft().duplicate()
	if _text_box.text == _runtime.base_text(_selected):
		change.erase("text")
	else:
		change["text"] = _text_box.text
	_set_selected_draft(change)

func _preview_offset(_value: float) -> void:
	if _syncing_fields or not is_instance_valid(_selected):
		return
	var change := _selected_draft().duplicate()
	change["offset"] = Vector2i(roundi(_x_field.value), roundi(_y_field.value))
	_set_selected_draft(change)

func _preview_font_size(value: float) -> void:
	if _syncing_fields or not is_instance_valid(_selected) or not _font_size.editable:
		return
	var change := _selected_draft().duplicate()
	if value == 0:
		change.erase("font_size")
	else:
		var size := maxi(8, roundi(value))
		_font_size.set_value_no_signal(size)
		change["font_size"] = size
	_set_selected_draft(change)

func _preview_font_family(index: int) -> void:
	if _syncing_fields or not is_instance_valid(_selected) or _font_family.disabled:
		return
	var change := _selected_draft().duplicate()
	if index == 0:
		change.erase("font_family")
	else:
		change["font_family"] = ["ui", "display"][index - 1]
	_set_selected_draft(change)

func _set_selected_draft(change: Dictionary) -> void:
	var key := _runtime.path_for(_selected)
	var value := change.duplicate()
	value.erase("offset")
	if value.is_empty() and change.get("offset", Vector2i.ZERO) == Vector2i.ZERO:
		_runtime.draft.erase(key)
	else:
		change["offset"] = change.get("offset", Vector2i.ZERO)
		_runtime.draft[key] = change
	_runtime.apply_draft()
	_refresh()

func _reset_selection() -> void:
	if is_instance_valid(_selected):
		_set_selected_draft({})
		_sync_fields()

func _restore() -> void:
	_runtime.restore()
	_sync_fields()
	_refresh()

func _save() -> bool:
	var result := _runtime.save()
	match result:
		OK: _refresh("已保存到项目源码" if _browser == null else "本页草稿已暂存")
		ERR_BUSY:
			var message := _runtime.save_message
			_refresh(message if not message.is_empty() else "这个页面已在另一处更新，请重新打开后再编辑")
		var error:
			var message := _runtime.save_message if not _runtime.save_message.is_empty() else error_string(error)
			_refresh("保存失败（%s），当前预览已保留" % message)
	return result == OK

func _refresh(message: String = "") -> void:
	if _browser != null:
		_publish_inspector(message)
		_canvas.queue_redraw()
		return
	var dirty := _runtime.draft != _runtime.committed
	_restore_button.disabled = not dirty
	_save_button.disabled = not dirty
	_reset_button.disabled = _selected_draft().is_empty()
	_close_button.text = "放弃" if dirty else "关闭"
	if message.is_empty():
		message = "拖动元素调整位置，双击文字修改，下拉列表可选叠层"
	_status.text = message
	_canvas.queue_redraw()

func _publish_inspector(message: String = "") -> void:
	if not is_instance_valid(_runtime) or _browser.notifyInspector == null:
		return
	var layers := []
	for target: Control in _listed:
		if is_instance_valid(target):
			layers.append({"path": _runtime.path_for(target), "label": _label_for(target), "type": String(target.get_class())})
	var selected: Variant = null
	if is_instance_valid(_selected):
		var change := _selected_draft()
		var offset: Vector2i = change.get("offset", Vector2i.ZERO)
		var can_font := _runtime.can_edit_font(_selected)
		selected = {
			"path": _runtime.path_for(_selected),
			"text": change.get("text", _runtime.base_text(_selected)),
			"canEditFont": can_font,
			"font_size": change.get("font_size", 0),
			"font_family": change.get("font_family", ""),
			"originalFontSize": _runtime.font_size_for(_selected) if can_font else 0,
			"offset": {"x": offset.x, "y": offset.y},
			"size": {"width": roundi(_selected.size.x), "height": roundi(_selected.size.y)},
			"hasSizeOverride": change.has("size"),
			"canEditSize": _runtime.can_edit_size(_selected),
			"tint": change.get("tint", ""),
			"hidden": change.get("hidden", false),
			"canHide": _runtime.can_hide(_selected),
			"hasOverride": not change.is_empty(),
		}
	_browser.notifyInspector(JSON.stringify({
		"pageId": _runtime.page_id,
		"editing": is_editing(),
		"layers": layers,
		"selected": selected,
		"dirty": _runtime.draft != _runtime.committed,
		"message": message,
	}))

func browser_command(command: String, payload: Dictionary) -> void:
	if _browser == null or not is_instance_valid(_runtime):
		return
	if command == "refresh":
		if _runtime.draft != _runtime.committed:
			_refresh("请先暂存或放弃画布上的修改")
			return
		var result := _runtime.refresh_browser_document()
		_rebuild_layers()
		_refresh("草稿已更新" if result == OK else "刷新草稿失败")
		return
	if not is_editing():
		return
	if command == "stage":
		if _runtime.draft != _runtime.committed:
			_save()
		return
	if command == "restore":
		_restore()
		return
	var path := String(payload.get("path", ""))
	var target := _runtime.page.get_node_or_null(NodePath(path)) as Control
	if not is_instance_valid(target) or target not in _listed or _runtime.path_for(target) != path:
		return
	match command:
		"select":
			_select(target)
		"reset":
			_selected = target
			_reset_selection()
		"change":
			_selected = target
			_change_from_browser(payload)

func _change_from_browser(payload: Dictionary) -> void:
	var change := _selected_draft().duplicate()
	if payload.has("offset"):
		var position: Variant = payload.offset
		if position is Dictionary and _browser_number(position.get("x")) and _browser_number(position.get("y")):
			change["offset"] = Vector2i(clampi(int(position.x), -MAX_OFFSET, MAX_OFFSET), clampi(int(position.y), -MAX_OFFSET, MAX_OFFSET))
	if payload.has("text") and payload.text is String and _runtime.base_text(_selected) is String:
		if payload.text == _runtime.base_text(_selected):
			change.erase("text")
		else:
			change["text"] = payload.text
	if payload.has("font_size") and _runtime.can_edit_font(_selected) and _browser_number(payload.font_size):
		if payload.font_size == 0:
			change.erase("font_size")
		else:
			change["font_size"] = clampi(int(payload.font_size), PageLayoutOverrides.MIN_FONT_SIZE, PageLayoutOverrides.MAX_FONT_SIZE)
	if payload.has("font_family") and _runtime.can_edit_font(_selected):
		if payload.font_family == "":
			change.erase("font_family")
		elif payload.font_family in PageLayoutOverrides.FONT_FAMILIES:
			change["font_family"] = payload.font_family
	if payload.has("size") and _runtime.can_edit_size(_selected):
		if payload.size == null:
			change.erase("size")
		elif PageLayoutOverrides.is_valid_size(payload.size):
			change["size"] = {"width": int(payload.size.width), "height": int(payload.size.height)}
	if payload.has("tint"):
		if payload.tint == "":
			change.erase("tint")
		elif PageLayoutOverrides.is_valid_tint(payload.tint):
			change["tint"] = payload.tint
	if payload.has("hidden") and _runtime.can_hide(_selected):
		if payload.hidden == false:
			change.erase("hidden")
		elif payload.hidden == true:
			change["hidden"] = true
	_set_selected_draft(change)

func _browser_number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)

func _input(event: InputEvent) -> void:
	if not is_instance_valid(_runtime) or not is_instance_valid(_runtime.page):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F2 or (event.keycode == KEY_ESCAPE and is_editing()):
			if not is_editing():
				begin_editing()
			elif _dragging:
				_cancel_drag()
			elif _browser != null:
				set_editing(false)
			elif _runtime.draft != _runtime.committed:
				_refresh("有未保存的修改，请保存或放弃")
			else:
				_close()
			_host.get_viewport().set_input_as_handled()
			return
		if _browser != null and is_editing() and is_instance_valid(_selected):
			var step: Vector2i = {
				KEY_LEFT: Vector2i.LEFT, KEY_RIGHT: Vector2i.RIGHT,
				KEY_UP: Vector2i.UP, KEY_DOWN: Vector2i.DOWN,
			}.get(event.keycode, Vector2i.ZERO)
			if step != Vector2i.ZERO:
				var change := _selected_draft().duplicate()
				var limit := Vector2i.ONE * MAX_OFFSET
				var next: Vector2i = change.get("offset", Vector2i.ZERO) + step * (10 if event.shift_pressed else 1)
				change["offset"] = next.clamp(-limit, limit)
				_set_selected_draft(change)
				_host.get_viewport().set_input_as_handled()
				return
	if not _dragging or not is_instance_valid(_selected):
		return
	if event is InputEventMouseMotion:
		_drag_to(event.position)
		_host.get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_drag_to(event.position)
		_dragging = false

func _canvas_input(event: InputEvent) -> void:
	if event is InputEventPanGesture:
		_scroll_at(_canvas.get_global_transform_with_canvas() * event.position, event.delta * 38.0)
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	var point: Vector2 = _canvas.get_global_transform_with_canvas() * event.position
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP: _scroll_at(point, Vector2(0, -84))
		MOUSE_BUTTON_WHEEL_DOWN: _scroll_at(point, Vector2(0, 84))
		MOUSE_BUTTON_WHEEL_LEFT: _scroll_at(point, Vector2(-84, 0))
		MOUSE_BUTTON_WHEEL_RIGHT: _scroll_at(point, Vector2(84, 0))
		MOUSE_BUTTON_LEFT: _begin_drag(point, event.double_click, event.alt_pressed)
	_canvas.accept_event()

func _begin_drag(point: Vector2, double_click: bool, pick_behind: bool) -> void:
	var next := _pick(point, pick_behind)
	if next != _selected:
		if _browser == null:
			_text_box.release_focus()
		_select(next)
	if not is_instance_valid(_selected):
		return
	if _browser == null and double_click and _text_box.editable:
		_text_box.grab_focus()
		_text_box.select_all()
		return
	var parent := _selected.get_parent() as CanvasItem
	_drag_start = point
	var coordinate_space := _selected.get_canvas_transform()
	if parent != null and not _selected.top_level:
		coordinate_space = parent.get_global_transform_with_canvas()
	_drag_to_local = coordinate_space.affine_inverse()
	_drag_offset = _selected_draft().get("offset", Vector2i.ZERO)
	_dragging = true

func _drag_to(point: Vector2) -> void:
	var travel := (_drag_to_local * point - _drag_to_local * _drag_start).round()
	var limit := Vector2i.ONE * MAX_OFFSET
	var offset := (_drag_offset + Vector2i(travel)).clamp(-limit, limit)
	if offset == _selected_draft().get("offset", Vector2i.ZERO):
		return
	var change := _selected_draft().duplicate()
	change["offset"] = offset
	_set_selected_draft(change)
	if _browser == null:
		_x_field.set_value_no_signal(offset.x)
		_y_field.set_value_no_signal(offset.y)

func _cancel_drag() -> void:
	if _dragging and is_instance_valid(_selected):
		var change := _selected_draft().duplicate()
		change["offset"] = _drag_offset
		_set_selected_draft(change)
		if _browser == null:
			_x_field.set_value_no_signal(_drag_offset.x)
			_y_field.set_value_no_signal(_drag_offset.y)
	_dragging = false

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_drag()

func _pick(point: Vector2, pick_behind: bool) -> Control:
	var hits: Array[Control] = []
	for target: Control in _runtime.targets():
		if target.is_visible_in_tree() and _visible_rect(target).has_point(point):
			hits.push_front(target)
	if hits.is_empty():
		return null
	if pick_behind:
		return hits[(hits.find(_selected) + 1) % hits.size()]
	for hit: Control in hits:
		if hit.get_class() != &"Control" and (not hit is Container or hit is PanelContainer):
			return hit
	return hits[0]

func _visible_rect(target: Control) -> Rect2:
	var visible := target.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, target.size)
	var parent := target.get_parent()
	while is_instance_valid(parent) and parent != _runtime.page:
		if parent is Control and parent.clip_contents:
			visible = visible.intersection(parent.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, parent.size))
		parent = parent.get_parent()
	return visible

func _draw_selection() -> void:
	if not is_instance_valid(_selected) or not _selected.is_visible_in_tree():
		return
	var rect := _visible_rect(_selected)
	if rect.has_area():
		_canvas.draw_rect(_canvas.get_global_transform_with_canvas().affine_inverse() * rect, SELECTION_COLOR, false, 2.0)

func _scroll_at(point: Vector2, delta: Vector2) -> void:
	var scrollers := _runtime.page.find_children("*", "ScrollContainer", true, false)
	scrollers.reverse()
	for scroller: ScrollContainer in scrollers:
		if scroller.is_visible_in_tree() and _visible_rect(scroller).has_point(point):
			scroller.scroll_vertical += roundi(delta.y)
			scroller.scroll_horizontal += roundi(delta.x)
			_canvas.queue_redraw()
			return
