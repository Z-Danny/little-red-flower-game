extends ColorRect

signal closed

const Painted = preload("res://scripts/painted_chrome.gd")

func _ready() -> void:
	Painted.action(%Close)
	%Close.pressed.connect(closed.emit)

func setup_medals(entries: Array[Dictionary]) -> void:
	_show_list("成就勋章", "达成条件后，勋章会收录在这里。")
	for entry in entries:
		var earned: bool = entry.get("earned", false)
		var title := "%s  %s" % [str(entry.get("title", "")), "已获得" if earned else "未获得"]
		var body := str(entry.get("description", ""))
		var progress := str(entry.get("progress", ""))
		if not progress.is_empty():
			body += "\n进度 %s" % progress
		_add_row(title, body)
	_finish_list()

func setup_guide(entries: Array[Dictionary]) -> void:
	_show_list("安全图鉴", "完成任意一关后，本关的安全知识会收进图鉴。")
	for entry in entries:
		if entry.get("completed", false):
			_add_row(str(entry.get("title", "")), str(entry.get("summary", "")))
	_finish_list()

func setup_messages(entries: Array[Dictionary]) -> void:
	_show_list("消息", "暂时没有新消息。")
	for entry in entries:
		var heading := str(entry.get("title", ""))
		if not entry.get("read", true):
			heading = "【新】" + heading
		var body := str(entry.get("body", ""))
		var date := str(entry.get("date", ""))
		if not date.is_empty():
			body = date + "\n" + body
		_add_row(heading, body)
	_finish_list()

func setup_notice(title: String, body: String) -> void:
	_show_list(title, body)
	_finish_list()

func _show_list(title: String, empty_text: String) -> void:
	%Title.text = title
	%Empty.text = empty_text
	for child in %Entries.get_children():
		%Entries.remove_child(child)
		child.queue_free()
	%Scroll.scroll_vertical = 0

func _add_row(title: String, body: String) -> void:
	var row := VBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	var heading := Label.new()
	heading.add_theme_font_size_override("font_size", 24)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading.text = title
	row.add_child(heading)
	if not body.is_empty():
		var detail := Label.new()
		detail.add_theme_font_size_override("font_size", 19)
		detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail.text = body
		row.add_child(detail)
	%Entries.add_child(row)

func _finish_list() -> void:
	var empty: bool = %Entries.get_child_count() == 0
	%Empty.visible = empty
	%Scroll.visible = not empty
	%Close.grab_focus()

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
