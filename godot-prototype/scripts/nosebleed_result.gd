extends Control

signal replay_requested
signal map_requested

const UI = preload("res://scripts/nosebleed_ui.gd")
const DISPLAY_FONT = preload("res://assets/settlement_ui/flower-display.woff2")

var _title: Label
var _summary: Label
var _award: Label
var _flower: TextureRect
var _map: Button
var _source_button: Button
var _sources: Control
var _close_sources: Button

func _ready() -> void:
	var shade := UI.shade(self)
	shade.name = "ResultOverlay"
	var canvas := UI.canvas(shade)
	var card := UI.panel(canvas, Rect2(33, 124, 510, 776), "result-card")
	card.name = "ResultCard"
	UI.image(card, Rect2(17, 17, 476, 235), UI.ASSETS + "result.webp")
	var plaque := UI.image(card, Rect2(30, 266, 450, 62), UI.UI_ART + "result-title.webp")
	plaque.name = "ResultPlaque"
	plaque.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_title = UI.caption(card, Rect2(30, 266, 450, 62), "", 38, UI.CREAM)
	_title.add_theme_font_override("font", DISPLAY_FONT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.name = "OutcomeTitle"
	_summary = UI.caption(card, Rect2(30, 346, 450, 198), "", 25, UI.INK, true)
	_summary.name = "Advice"
	_flower = UI.image(card, Rect2(31, 550, 34, 44), "res://assets/ui/flower.webp")
	_flower.name = "RewardFlower"
	_flower.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_award = UI.caption(card, Rect2(77, 548, 403, 49), "", 23, UI.INK)
	_award.name = "Reward"
	_source_button = UI.button(card, Rect2(30, 616, 450, 52), "查看急救资料", _show_sources.bind(true))
	_source_button.name = "Sources"
	_map = UI.button(card, Rect2(256, 692, 224, 58), "返回地图", func() -> void: map_requested.emit(), true)
	_map.name = "Map"
	var replay := UI.button(card, Rect2(30, 692, 211, 58), "再练一次", func() -> void: replay_requested.emit())
	replay.name = "Replay"

func show_outcome(won: bool, _elapsed_seconds: float, result: Dictionary,
		_entry: Dictionary, detail: Dictionary) -> void:
	_title.text = detail.title if won else "练习未完成"
	_summary.text = detail.summary
	_flower.visible = won
	var awarded := int(result.get("delta", 0))
	var total := int(result.get("total", 0))
	_award.text = "本次新增 %d 朵小红花，累计 %d 朵" % [awarded, total] if won else "本次未获得小红花"
	if awarded > 0:
		_map.text = "种下小红花"
	_build_sources(detail.sources)
	_map.grab_focus()

func _build_sources(data: Array) -> void:
	_sources = UI.shade(self)
	_sources.name = "SourcesOverlay"
	var canvas := UI.canvas(_sources)
	var card := UI.panel(canvas, Rect2(47, 299, 482, 426), "sources-card")
	card.name = "SourcesCard"
	UI.caption(card, Rect2(26, 19, 430, 62), "急救资料", 36).name = "Title"
	var buttons: Array[Button] = []
	var row_y := 102.0
	for source: Dictionary in data:
		var link := UI.button(card, Rect2(24, row_y, 434, 58), source.label, OS.shell_open.bind(source.url))
		link.name = "Source%d" % buttons.size()
		link.add_theme_font_size_override("font_size", 23)
		buttons.append(link)
		row_y += 72.0
	_close_sources = UI.button(card, Rect2(24, 334, 434, 60), "返回结算", _show_sources.bind(false), true)
	_close_sources.name = "CloseSources"
	buttons.append(_close_sources)
	UI.cycle_focus(buttons)
	_sources.hide()

func _show_sources(show_panel: bool) -> void:
	_sources.visible = show_panel
	if show_panel:
		_close_sources.grab_focus()
	else:
		_source_button.grab_focus()

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_sources) and _sources.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_show_sources(false)
