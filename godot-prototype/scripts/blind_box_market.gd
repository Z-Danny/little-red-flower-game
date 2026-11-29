extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Rules = preload("res://scripts/blind_box_rules.gd")
const BoxStage = preload("res://scripts/blind_box_stage.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const DESIGN := Vector2(576, 1024)
const INK := Color("182e8b")
const AQUA := Color("92d7da")
const CREAM := Color("fff8df")
const YELLOW := Color("ffdf58")
const PINK := Color("f6a5bb")
const BLUE := Color("c5e6fb")
const TEAL := Color("bfded5")
const SUPPLY_NAMES := {"pencil": "铅笔", "notebook": "练习本"}
const VARIANT_ART := ["star", "berry", "moon"]
const VARIANT_NAMES := ["蓝星徽章", "草莓徽章", "月亮徽章"]

var _entry: Dictionary
var _copy: Dictionary
var _art: Dictionary
var _sprites: Dictionary = {}
var _prizes: Dictionary = {}
var _machine: Texture2D
var _box_stage: BoxStage
var _run := Rules.new()
var _rng := RandomNumberGenerator.new()
var _design: Control
var _header: Control
var _wallet: Label
var _hint: Label
var _stage: Label
var _shop: Control
var _status: Label
var _overlay: Panel
var _resume: Button
var _pause: Button
var _elapsed := 0.0
var _paused := false
var _hidden := false
var _ended := false

func configure(entry: Dictionary) -> void:
	_entry = entry.duplicate()

func _ready() -> void:
	var id: String = _entry.id
	_copy = Catalog.read_json(_entry.content_path).get("levels", {}).get(id, {})
	_art = Catalog.read_json(_entry.skin_path).get("levels", {}).get(id, {})
	_sprites = _cutouts(load(_art.sheet) as Texture2D, _art.objects)
	_prizes = _cutouts(load(_art.prize_sheet) as Texture2D, _art.prizes)
	_machine = load(_art.machine) as Texture2D
	_rng.randomize()
	var backdrop := ColorRect.new()
	backdrop.color = AQUA
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_design = Control.new()
	add_child(_design)
	_design.size = DESIGN
	_design.mouse_filter = MOUSE_FILTER_IGNORE
	_build_counter()
	_box_stage = BoxStage.new()
	_box_stage.name = "BlindBoxStage"
	_place(_design, _box_stage, Rect2(Vector2.ZERO, DESIGN))
	_box_stage.draw_requested.connect(_draw_box)
	_box_stage.box_ready.connect(_reveal)
	_box_stage.keep_requested.connect(_keep_prize)
	_box_stage.restart_requested.connect(_restart)
	_build_pause()
	_refresh()
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	var ratio := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_design.position = (size - DESIGN * ratio) * 0.5
	_design.scale = Vector2.ONE * ratio

func _build_counter() -> void:
	_header = _panel(_design, Rect2(22, 20, 532, 66), CREAM, 12)
	_header.name = "Header"
	_editable(_header)
	var back := _button(_header, Rect2(4, 4, 61, 57), "", YELLOW, 20)
	back.name = "Back"
	back.accessibility_name = "返回地图"
	back.pressed.connect(_leave)
	_icon(back, PackedVector2Array([Vector2(38, 28), Vector2(20, 28), Vector2(28, 20)]))
	_icon(back, PackedVector2Array([Vector2(20, 28), Vector2(28, 36)]))
	var title := _label(_header, Rect2(73, 3, 384, 58), _entry.title, 30, HORIZONTAL_ALIGNMENT_CENTER)
	title.name = "Title"
	_editable(title)
	_pause = _button(_header, Rect2(466, 4, 61, 57), "", YELLOW, 20)
	_pause.name = "Pause"
	_pause.accessibility_name = "暂停"
	_pause.pressed.connect(_set_pause.bind(true))
	_icon(_pause, PackedVector2Array([Vector2(23, 19), Vector2(23, 38)]))
	_icon(_pause, PackedVector2Array([Vector2(37, 19), Vector2(37, 38)]))

	var mission := _panel(_design, Rect2(22, 103, 532, 108), CREAM, 13)
	mission.name = "ShoppingList"
	_editable(mission)
	_label(mission, Rect2(15, 6, 156, 35), "购物清单", 23)
	_wallet = _label(mission, Rect2(293, 6, 226, 35), "", 25, HORIZONTAL_ALIGNMENT_RIGHT)
	_wallet.name = "Wallet"
	_editable(_wallet, true)
	_label(mission, Rect2(15, 45, 465, 51), _copy.mission, 22)
	_picture(mission, Rect2(477, 50, 39, 41), _sprites.star)

	var scene := _panel(_design, Rect2(22, 226, 532, 282), INK, 0)
	_picture(scene, Rect2(5, 5, 522, 272), load(_art.background) as Texture2D, TextureRect.STRETCH_KEEP_ASPECT_COVERED)

	_shop = Control.new()
	_shop.name = "Counter"
	_shop.mouse_filter = MOUSE_FILTER_IGNORE
	_design.add_child(_shop)
	_shop.position = Vector2(22, 527)
	_shop.size = Vector2(532, 455)
	_panel(_shop, Rect2(0, 0, 532, 455), YELLOW, 8)
	_stage = _label(_shop, Rect2(16, 9, 501, 50), "", 25)
	_stage.name = "Stage"
	_editable(_stage, true)
	_hint = _label(_shop, Rect2(17, 278, 498, 72), "", 22)
	_hint.name = "Hint"
	_editable(_hint, true)
	_status = _label(_shop, Rect2(17, 421, 498, 28), "", 19, HORIZONTAL_ALIGNMENT_CENTER)
	_status.name = "Receipt"
	_editable(_status, true)

func _refresh() -> void:
	var previous := _shop.get_node_or_null("Actions") as Control
	if previous != null:
		# A touch release can still be dispatched to the previous button.
		previous.name = "RetiredActions_%d" % previous.get_instance_id()
		previous.hide()
		previous.queue_free()
	var actions := Control.new()
	actions.name = "Actions"
	actions.mouse_filter = MOUSE_FILTER_IGNORE
	_shop.add_child(actions)
	actions.size = _shop.size
	_wallet.text = "手上还有 %d 元" % _run.money
	_status.text = ""
	match _run.phase:
		Rules.Phase.SUPPLIES:
			_stage.text = "先买必需品"
			_hint.text = "付钱买齐两样，再决定徽章怎么买。"
			for i in SUPPLY_NAMES.size():
				var id: String = SUPPLY_NAMES.keys()[i]
				var bought := _run.purchased.has(id)
				var price: int = Rules.REQUIRED_PRICES[id]
				var footer := "已放进购物袋" if bought else "%d 元" % price
				var card := _card(actions, i, SUPPLY_NAMES[id], _sprites[id], footer, CREAM if i == 0 else BLUE)
				card.name = "Buy_" + id
				card.disabled = bought
				card.pressed.connect(_buy_supply.bind(id))
			_status.text = "必需品 %d / 2" % _run.purchased.size()
		Rules.Phase.CHOICE:
			_stage.text = "蓝星徽章怎么买？"
			var direct := _card(actions, 0, "直接买", _sprites.star, "%d 元" % Rules.DIRECT_PRICE, CREAM)
			direct.name = "Direct"
			direct.pressed.connect(_buy_direct)
			var pick := _card(actions, 1, "抽盲盒", _sprites.closed, "%d 元" % Rules.BOX_PRICE, PINK)
			pick.name = "BuyBox"
			pick.pressed.connect(_open_machine)
			_hint.text = "直购一定拿到蓝星。盲盒三款等概率，每局只抽一盒。"
			_status.text = "必需品已买齐"
		Rules.Phase.REVEAL:
			_stage.text = "盲盒已付款"
			_hint.text = "等待机器出盒。"
			_status.text = "抽到蓝星才能完成清单"
		Rules.Phase.WON, Rules.Phase.FAILED:
			_show_receipt(actions)

func _show_receipt(actions: Control) -> void:
	var won := _run.phase == Rules.Phase.WON
	var variant := Rules.TARGET_VARIANT if _run.purchase_method == "direct" else _run.opened_variant
	_stage.text = "清单已完成" if won else "还缺蓝星徽章"
	if _run.purchase_method == "box":
		_picture(actions, Rect2(100, 61, 115, 133), _sprites.open)
		var chosen_art: String = VARIANT_ART[variant]
		_picture(actions, Rect2(252, 54, 158, 152), _sprites[chosen_art])
	else:
		_picture(actions, Rect2(191, 54, 150, 152), _sprites.star)
	_label(actions, Rect2(16, 217, 500, 45), VARIANT_NAMES[variant], 25, HORIZONTAL_ALIGNMENT_CENTER)
	if won:
		_hint.text = "直购拿到了指定款。" if _run.purchase_method == "direct" else "这次抽中了指定款。"
	else:
		_hint.text = "这盒抽到了%s。剩下的钱不够直购，清单要重来。" % VARIANT_NAMES[variant]
	_status.text = "已花 %d 元  /  剩 %d 元" % [Rules.START_MONEY - _run.money, _run.money]
	var action := _button(actions, Rect2(89, 354, 354, 62), "完成清单" if won else "整局重来", TEAL if won else PINK, 26)
	action.name = "Finish" if won else "Retry"
	action.pressed.connect(_complete if won else _restart)

func _buy_supply(id: String) -> void:
	if _accepts_input() and _run.buy_supply(id):
		cue_requested.emit("correct")
		_refresh()

func _buy_direct() -> void:
	if _accepts_input() and _run.buy_direct():
		cue_requested.emit("correct")
		_refresh()

func _open_machine() -> void:
	if _accepts_input() and _run.phase == Rules.Phase.CHOICE:
		_box_stage.open_machine(_machine, _sprites.closed, Rules.BOX_PRICE)

func _draw_box() -> void:
	if _accepts_input() and _run.buy_box():
		cue_requested.emit("pickup")
		_refresh()
		_box_stage.play_draw(_entry.get("reduced_motion", false))

func _reveal() -> void:
	var pick := _rng.randi_range(0, Rules.VARIANT_COUNT - 1)
	if not _run.reveal_box(pick):
		return
	var won := _run.phase == Rules.Phase.WON
	cue_requested.emit("correct" if won else "wrong")
	_refresh()
	_box_stage.show_prize(_prizes[VARIANT_ART[pick]], VARIANT_NAMES[pick], won, _run.money)

func _keep_prize() -> void:
	if not _accepts_input():
		return
	_box_stage.reset()
	if _run.phase == Rules.Phase.WON:
		_complete()

func _restart() -> void:
	_box_stage.reset()
	_elapsed = 0
	_run.restart()
	_set_pause(false)
	_refresh()

func _complete() -> void:
	if _accepts_input() and _run.phase == Rules.Phase.WON:
		_ended = true
		finished.emit(true, _elapsed)

func _leave() -> void:
	if not _ended:
		_ended = true
		exited.emit()

func result_detail() -> Dictionary:
	var method := "直购" if _run.purchase_method == "direct" else "开盒"
	var summary := "%s拿到蓝星徽章。买齐必需品后，剩下 %d 元。" % [method, _run.money]
	if _run.phase != Rules.Phase.WON:
		summary = _copy.get("knowledge", "")
	return {"title": "购物清单完成", "summary": summary}

func prepare_result_backdrop() -> void:
	_shop.hide()
	_header.hide()

func _process(delta: float) -> void:
	if _accepts_input() and _run.phase not in [Rules.Phase.WON, Rules.Phase.FAILED]:
		_elapsed += delta

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_hidden = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_hidden = false
	else:
		return
	_sync_stage()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not _ended:
		_set_pause(not _paused)
		get_viewport().set_input_as_handled()

func _accepts_input() -> bool:
	return not _paused and not _hidden and not _ended

func _build_pause() -> void:
	_overlay = _panel(_design, Rect2(Vector2.ZERO, DESIGN), Color("182e8bbd"), 0)
	_overlay.mouse_filter = MOUSE_FILTER_STOP
	_overlay.name = "PauseOverlay"
	var card := _panel(_overlay, Rect2(92, 348, 392, 317), CREAM, 18)
	_label(card, Rect2(14, 8, 364, 56), "暂停", 32, HORIZONTAL_ALIGNMENT_CENTER)
	_resume = _button(card, Rect2(43, 75, 306, 61), "继续", TEAL, 25)
	_resume.pressed.connect(_set_pause.bind(false))
	_button(card, Rect2(43, 149, 306, 61), "整局重来", YELLOW, 25).pressed.connect(_restart)
	_button(card, Rect2(43, 223, 306, 61), "返回地图", PINK, 25).pressed.connect(_leave)
	_overlay.hide()

func _set_pause(value: bool) -> void:
	_paused = value
	_overlay.visible = value
	if value:
		_resume.grab_focus()
	_sync_stage()
	if not value:
		if _box_stage.visible:
			_box_stage.focus_action()
		else:
			_pause.grab_focus()

func _sync_stage() -> void:
	if _box_stage != null:
		_box_stage.set_suspended(_paused or _hidden)

func _cutouts(sheet: Texture2D, bounds: Dictionary) -> Dictionary:
	var textures := {}
	for key: String in bounds:
		var cutout: Array = bounds[key]
		var sprite := AtlasTexture.new()
		sprite.atlas = sheet
		sprite.filter_clip = true
		sprite.region = Rect2(cutout[0], cutout[1], cutout[2], cutout[3])
		textures[key] = sprite
	return textures

func _card(parent: Control, index: int, title: String, art: Texture2D, footer: String, fill: Color) -> Button:
	var card := _button(parent, Rect2(12 + 271 * index, 64, 239, 210), "", fill, 24)
	card.accessibility_name = title + "，" + footer
	_label(card, Rect2(7, 11, 225, 32), title, 25, HORIZONTAL_ALIGNMENT_CENTER)
	_picture(card, Rect2(54, 47, 130, 113), art)
	_label(card, Rect2(7, 165, 225, 35), footer, 24, HORIZONTAL_ALIGNMENT_CENTER)
	return card

func _panel(parent: Control, box: Rect2, color: Color, radius: int) -> Panel:
	var panel := Panel.new()
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(color, radius) if color.a >= 0.99 else _overlay_style(color))
	_place(parent, panel, box)
	return panel

func _overlay_style(color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	return style

func _button(parent: Control, box: Rect2, text: String, color: Color, pixels: int) -> Button:
	var button := Button.new()
	button.text = text
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", pixels)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, INK)
	button.add_theme_stylebox_override("normal", _style(color, 12))
	button.add_theme_stylebox_override("hover", _style(color.lightened(0.22), 12))
	button.add_theme_stylebox_override("pressed", _style(color.darkened(0.08), 12))
	button.add_theme_stylebox_override("disabled", _style(Color("ecddbe"), 12))
	var focus := _style(Color.TRANSPARENT, 12)
	focus.border_color = Color("b94b64")
	button.add_theme_stylebox_override("focus", focus)
	_place(parent, button, box)
	return button

func _style(color: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = INK
	style.set_border_width_all(4)
	style.set_corner_radius_all(radius)
	return style

func _label(parent: Control, box: Rect2, text: String, pixels: int, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_color", INK)
	label.add_theme_font_size_override("font_size", pixels)
	_place(parent, label, box)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text = text
	return label

func _picture(parent: Control, box: Rect2, texture: Texture2D, stretch := TextureRect.STRETCH_KEEP_ASPECT_CENTERED) -> TextureRect:
	var art := TextureRect.new()
	art.mouse_filter = MOUSE_FILTER_IGNORE
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = stretch
	art.texture = texture
	_place(parent, art, box)
	return art

func _icon(parent: Control, points: PackedVector2Array) -> void:
	var line := Line2D.new()
	line.points = points
	line.width = 5.0
	line.default_color = INK
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	line.antialiased = true
	parent.add_child(line)

func _place(parent: Control, node: Control, box: Rect2) -> void:
	parent.add_child(node)
	node.position = box.position
	node.size = box.size

func _editable(node: Control, dynamic := false) -> void:
	node.set_meta(&"page_layout_selectable", true)
	if dynamic:
		node.set_meta(&"page_layout_dynamic_text", true)
