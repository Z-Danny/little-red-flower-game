extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const CONTENT_PATH := "res://data/food_market.json"
const ART := "res://assets/food_market/"
const WEIGHT_STEP := 100
const MAX_WEIGHT := 900
const Painted = preload("res://scripts/painted_chrome.gd")
const MarketStory = preload("res://scripts/food_market_story.gd")
const BUTTON_ART := preload("res://assets/safety_choices/button.webp")
const CARD_INK := Color("243f31")
const ERROR_INK := Color("903d25")
const PACKAGE_NAMES := ["A", "B", "C"]
const REJECTION_MESSAGES := {
	"moldy": "这份苹果有霉斑，放回去再挑一份。",
	"future": "生产日期比今天还晚，请店员核对。",
	"expired": "今天已经过了包装上标的保质期。换一件看看。",
	"leak": "封口裂开，袋子已经漏气。换一袋封口完整的。",
	"cold": "这杯酸奶要冷藏。请去冷藏柜挑一杯。",
}

@onready var _story: MarketStory = %Story
@onready var _choices: Array[Button] = [%PackageA, %PackageB, %PackageC]

var _entry: Dictionary = {}
var _lesson: Dictionary = {}
var _round: Dictionary = {}
var _round_index := 0
var _inspected := -1
var _weight := 0
var _elapsed := 0.0
var _weighing := false
var _accepted := false
var _paused := false
var _done := false
var _last_focus: Control

func configure(entry: Dictionary) -> void:
	_entry = entry

var _pause_overlay: Control

func _ready() -> void:
	_pause_overlay = preload("res://scripts/pause_dialog.gd").install(self, _set_paused.bind(false))
	Painted.hud(%Back, Painted.BACK, "返回地图")
	Painted.hud(%Pause, Painted.PAUSE, "暂停挑战")
	for button: Button in [%PutBack, %Add, %Next, %Less, %More]:
		Painted.action(button, BUTTON_ART)
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var skin := button.get_theme_stylebox(state) as StyleBoxTexture
			skin.texture_margin_left = 20
			skin.texture_margin_right = 20
			skin.texture_margin_top = 15
			skin.texture_margin_bottom = 15
	%Back.pressed.connect(func() -> void: exited.emit())
	%Pause.pressed.connect(_set_paused.bind(true))
	%PutBack.pressed.connect(_put_back)
	%Add.pressed.connect(_add_to_cart)
	%Next.pressed.connect(_advance)
	%Less.pressed.connect(_adjust_weight.bind(-WEIGHT_STEP))
	%More.pressed.connect(_adjust_weight.bind(WEIGHT_STEP))
	%Title.text = _entry.get("title", "超市采购挑战")
	_lesson = _read_lesson(str(_entry.get("content_path", CONTENT_PATH)))
	if _lesson.is_empty():
		%Prompt.text = "这次购物清单暂时无法读取。"
		%Pause.hide()
		return
	%Today.text = "今天  " + str(_lesson.today)
	%CartArt.texture = _texture(ART + "cart-real.webp")
	for index: int in _choices.size():
		_choices[index].pressed.connect(_inspect.bind(index))
	_story.shopping_requested.connect(_open_shop)
	_story.coach_dismissed.connect(_resume_inspection)
	_story.settlement_requested.connect(_finish)
	_render_round()
	%Shop.hide()
	_story.begin(_entry)

static func _read_lesson(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not value is Dictionary or value.get("schema_version") != 2 or not value.get("today") is String or not value.get("rounds") is Array:
		return {}
	var rounds: Array = value.rounds
	if rounds.size() != 4:
		return {}
	for round_data: Variant in rounds:
		if not round_data is Dictionary or not round_data.get("items") is Array or round_data.items.size() != PACKAGE_NAMES.size():
			return {}
	return value

static func _rejection_reason(today: String, round_data: Dictionary, item: Dictionary) -> String:
	if round_data.has("target_grams"):
		return "moldy" if item.get("moldy", false) else ""
	if item.produced > today:
		return "future"
	if item.expires < today:
		return "expired"
	if not item.sealed:
		return "leak"
	if round_data.refrigerated and not item.get("chilled", false):
		return "cold"
	return ""

func _open_shop() -> void:
	%Shop.show()
	_choices.front().grab_focus()

func _resume_inspection() -> void:
	if _weighing:
		var adjust: Button = %More if _weight < int(_round.target_grams) else %Less
		adjust.grab_focus()
	else:
		%PutBack.grab_focus()

func _render_round() -> void:
	_round = _lesson.rounds[_round_index]
	_inspected = -1
	_accepted = false
	_weighing = false
	%Background.texture = _texture(str(_round.background))
	%Task.text = "正在挑选  " + str(_round.list_name)
	_update_list()
	for index: int in _choices.size():
		var choice := _choices[index]
		var item: Dictionary = _round.items[index]
		var preview := choice.get_node("Picture") as TextureRect
		var shelf_label := choice.get_node("ShelfLabel") as Label
		preview.texture = _texture(str(item.get("art", _round.art)))
		if preview.texture != null:
			var aspect := float(preview.texture.get_height()) / preview.texture.get_width()
			preview.offset_top = preview.offset_bottom - minf(198.0, 134.0 * aspect)
		shelf_label.text = "%s  %s" % [PACKAGE_NAMES[index], item.location]
		choice.tooltip_text = "查看%s %s" % [_round.name, PACKAGE_NAMES[index]]
		choice.accessibility_name = choice.tooltip_text
		choice.disabled = false
		choice.modulate = Color.WHITE
	_show_prompt()

func _update_list() -> void:
	var purchased := _round_index + int(_accepted)
	var cells := PackedStringArray()
	for index: int in _lesson.rounds.size():
		cells.append(("%s  " % ("√" if index < purchased else "□")) + str(_lesson.rounds[index].list_name))
	%ListHeading.text = "采购清单  %d / %d" % [purchased, _lesson.rounds.size()]
	%ListLeft.text = cells[0] + "\n" + cells[2]
	%ListRight.text = cells[1] + "\n" + cells[3]

func _show_prompt() -> void:
	%Inspection.hide()
	%Weighing.hide()
	%Feedback.hide()
	%Actions.hide()
	%Prompt.text = "点一份苹果，看看表面有没有霉斑。\n挑好后放上秤，称够清单上的重量。" if _round.has("target_grams") else "点货架上的商品，核对日期、包装和存放条件，再放进购物车。"
	%Prompt.show()

func _inspect(index: int) -> void:
	if _paused or _story.is_active() or _done or _accepted or _weighing or _inspected == index:
		return
	_inspected = index
	cue_requested.emit("button")
	var item: Dictionary = _round.items[index]
	for choice_index: int in _choices.size():
		_choices[choice_index].modulate = Color.WHITE if choice_index == index else Color("a4a9a2")
	%Prompt.hide()
	%Feedback.hide()
	%Closeup.texture = _texture(str(item.get("art", _round.art)))
	%Product.text = "%s  %s" % [_round.name, PACKAGE_NAMES[index]]
	if _round.has("target_grams"):
		%Dates.text = "散装称重  目标 %d 克" % int(_round.target_grams)
		%Condition.text = "表面有霉斑" if item.get("moldy", false) else "表皮完整，无霉斑"
		%Add.text = "放上秤"
	else:
		%Dates.text = "生产日期  %s\n保质期至  %s" % [item.produced, item.expires]
		%Condition.text = "包装  %s\n要求  %s" % ["封口完整" if item.sealed else "封口裂开，袋身漏气", _round.storage]
		%Add.text = "放进购物车"
	%Inspection.show()
	%Actions.show()
	%PutBack.text = "放回货架"
	%PutBack.show()
	%Add.show()
	%Next.hide()

func _put_back() -> void:
	if _paused or _story.is_active() or _done or _accepted or _inspected < 0:
		return
	cue_requested.emit("button")
	var previous := _choices[_inspected]
	_inspected = -1
	_weighing = false
	for choice: Button in _choices:
		choice.disabled = false
		choice.modulate = Color.WHITE
	_show_prompt()
	previous.grab_focus()

func _add_to_cart() -> void:
	if _paused or _story.is_active() or _done or _accepted or _inspected < 0:
		return
	var item: Dictionary = _round.items[_inspected]
	var reason := _rejection_reason(str(_lesson.today), _round, item)
	if not reason.is_empty():
		var coaching := "milk-expired" if reason == "expired" and _round.get("id") == "milk" else reason
		%Add.hide()
		_show_rejection(str(REJECTION_MESSAGES[reason]), coaching)
		return
	if _round.has("target_grams"):
		if not _weighing:
			_start_weighing(item)
			return
		if _weight != int(_round.target_grams):
			var adjustment := "再添一些" if _weight < int(_round.target_grams) else "取下一些"
			_show_rejection("清单要 %d 克，请%s。" % [int(_round.target_grams), adjustment], "weight")
			return
		%Weighing.hide()
		%Inspection.show()
		%Condition.text = "已称重  %d 克" % _weight
	_accepted = true
	_weighing = false
	cue_requested.emit("correct")
	_update_list()
	for choice: Button in _choices:
		choice.disabled = true
	%Feedback.text = str(_round.feedback)
	%Feedback.add_theme_color_override("font_color", CARD_INK)
	%Feedback.show()
	%PutBack.hide()
	%Add.hide()
	%Next.text = "去结账" if _round_index + 1 == _lesson.rounds.size() else "挑下一样"
	%Next.show()
	%Next.grab_focus()

func _start_weighing(item: Dictionary) -> void:
	_weighing = true
	_weight = int(item.grams)
	cue_requested.emit("button")
	for choice: Button in _choices:
		choice.disabled = true
	%ScaleArt.texture = _texture(ART + "scale-real.webp")
	%ScaleApples.texture = %Closeup.texture
	%Inspection.hide()
	%Weighing.show()
	%PutBack.text = "重新挑选"
	%Add.text = "放进购物车"
	_update_weight()
	%More.grab_focus()

func _adjust_weight(amount: int) -> void:
	if _paused or _story.is_active() or not _weighing or _accepted:
		return
	_weight = clampi(_weight + amount, WEIGHT_STEP, MAX_WEIGHT)
	cue_requested.emit("button")
	%Feedback.hide()
	_update_weight()

func _update_weight() -> void:
	%Weight.text = "%d 克 / 目标 %d 克" % [_weight, int(_round.target_grams)]
	%Less.disabled = _weight == WEIGHT_STEP
	%More.disabled = _weight == MAX_WEIGHT

func _show_rejection(message: String, reason: String) -> void:
	cue_requested.emit("wrong")
	%Feedback.text = message
	%Feedback.add_theme_color_override("font_color", ERROR_INK)
	%Feedback.show()
	_story.play_coach(reason)

func _advance() -> void:
	if _paused or _story.is_active() or _done or not _accepted:
		return
	cue_requested.emit("button")
	_round_index += 1
	if _round_index == _lesson.rounds.size():
		%Shop.hide()
		_story.begin_ending()
		return
	_render_round()
	_choices.front().grab_focus()

func _finish() -> void:
	_done = true
	finished.emit(true, _elapsed)

func _texture(path: String) -> Texture2D:
	return load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null

func _process(delta: float) -> void:
	if not _paused and not _done and not _lesson.is_empty() and not _story.is_active():
		_elapsed += delta

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED] and is_node_ready():
		_set_paused(true)

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not _done and not _lesson.is_empty():
		get_viewport().set_input_as_handled()
		_set_paused(not _paused)

func _set_paused(value: bool) -> void:
	if value == _paused or _done or _lesson.is_empty():
		return
	if value:
		_last_focus = get_viewport().gui_get_focus_owner()
	_paused = value
	_pause_overlay.visible = value
	_story.set_suspended(value)
	if value:
		_pause_overlay.get_node("Card/Resume").grab_focus()
	elif is_instance_valid(_last_focus) and _last_focus.is_visible_in_tree():
		_last_focus.grab_focus()
	elif _story.is_active():
		_story.focus_action()
	elif _accepted:
		%Next.grab_focus()
	else:
		_choices.front().grab_focus()

func result_detail() -> Dictionary:
	var photo := _story.ending_art()
	return {"title": "采购完成", "summary": _lesson.get("summary", ""), "safe_art": photo if photo != null else %Background.texture}

func prepare_result_backdrop() -> void:
	_story.stop()
	%Interface.hide()
	_pause_overlay.hide()
