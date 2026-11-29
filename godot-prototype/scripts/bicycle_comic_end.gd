extends Control

signal replay_requested
signal map_requested

const DESIGN := Vector2(576, 1024)
const INK := Color("352f32")
const PAPER := Color("f8edda")

var _page: Control
var _art: TextureRect

func _ready() -> void:
	var surround := ColorRect.new()
	surround.color = INK
	add_child(surround)
	surround.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_page = Control.new()
	_page.name = "Epilogue"
	add_child(_page)
	_page.size = DESIGN
	_paper(Rect2(Vector2.ZERO, DESIGN), PAPER)
	_paper(Rect2(40, 116, 496, 467), INK)

	_art = TextureRect.new()
	_art.name = "FinalArt"
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.set_meta(&"page_layout_selectable", true)
	_place(_art, Rect2(44, 120, 488, 459))

	_label("Title", "没赴成的约", Rect2(40, 34, 496, 62), 38, true)
	_label("Ending", "那天，妹妹把第一章念给他听。", Rect2(40, 603, 496, 50), 28, true)
	_label("Review", "出发前试刹车、查车把。\n过路口先观察，远离正在转弯的大车。\n车里的人开门前要看后方，经过停靠车辆时减速留距。", Rect2(62, 684, 452, 161), 23, false)

	var replay := _button("Replay", "重新阅读", Rect2(40, 889, 230, 62))
	replay.pressed.connect(replay_requested.emit)
	var map := _button("Map", "返回地图", Rect2(306, 889, 230, 62))
	map.pressed.connect(map_requested.emit)
	map.grab_focus()
	resized.connect(_layout)
	_layout()

func show_outcome(_won: bool, _elapsed: float, _result: Dictionary, _entry: Dictionary, detail: Dictionary) -> void:
	_art.texture = detail.get("safe_art") as Texture2D

func _layout() -> void:
	var ratio := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_page.scale = Vector2.ONE * ratio
	_page.position = (size - DESIGN * ratio) * 0.5

func _place(node: Control, rect: Rect2) -> void:
	_page.add_child(node)
	node.position = rect.position
	node.size = rect.size

func _paper(rect: Rect2, color: Color) -> void:
	var block := ColorRect.new()
	block.color = color
	block.mouse_filter = MOUSE_FILTER_IGNORE
	_place(block, rect)

func _label(node_name: String, text: String, rect: Rect2, font_size: int, centered: bool) -> void:
	var label := Label.new()
	label.name = node_name
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if centered else HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", INK)
	label.set_meta(&"page_layout_selectable", true)
	_place(label, rect)
	if not centered:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = text

func _button(node_name: String, text: String, rect: Rect2) -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.add_theme_font_size_override("font_size", 26)
	_place(button, rect)
	return button
