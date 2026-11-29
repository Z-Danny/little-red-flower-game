extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

enum Phase { INTRO, SETTING, SERVING, MEAL, SERVE_GUEST, TURN_CHOICE, CORRECTION, FULL }

const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const DESIGN := Vector2(576, 1024)
const ART_DIR := "res://assets/round_table/"
const PAPER := Color("fbefd3")
const INK := Color("452821")
const RED := Color("9b4734")
const GOLD := Color("d7a04e")
const GREEN := Color("42624d")
const TABLET := Color("2a1d17")
const MOVEMENT := 0.46
const FILM_LIMIT := 1.5
const SATIETY_MAX := 100
const BOWL_BITE_SIZE := Vector2(55, 37)
const BOWL_BITE_SLOTS := [
	Vector2(0.49, 0.37), Vector2(0.34, 0.34), Vector2(0.64, 0.35),
	Vector2(0.40, 0.26), Vector2(0.58, 0.27), Vector2(0.51, 0.24),
	Vector2(0.29, 0.38), Vector2(0.70, 0.39), Vector2(0.54, 0.44),
]
const GUEST_BITE_SLOTS := [
	Vector2.ZERO, Vector2(-7, 1), Vector2(7, 2), Vector2(-3, -5), Vector2(5, -5),
]
const GUEST_BITE_SIZE := Vector2(16, 11)
const GUEST_CHOPSTICK_SIZE := Vector2(66, 24)
const GUEST_CHOPSTICK_TIP := Vector2(1, 21)
const GUEST_CHOPSTICK_GRIP := Vector2(63, -18)
const DISH_PLAQUE_SIZE := Vector2(152, 32)
const PLATE_SIZE := Vector2(104, 53)
const PRIVATE_CHOPSTICKS := Rect2(439, 722, 125, 44)
const SATIETY_RECT := Rect2(394, 841, 170, 167)
const MEAL_TIP_RECT := Rect2(14, 947, 368, 61)
const HUD_GREEN := Color("294c3d")
const LIGHT_PAPER := Color("fff1d4")

var _entry: Dictionary = {}
var _rules: Dictionary
var _skin: Dictionary
var _art: Dictionary = {}
var _design: Control
var _picture: Control
var _background: TextureRect
var _layered_meal: Texture2D
var _guest_heads: Array[TextureRect] = []
var _board: Control
var _header: Control
var _hud: Control
var _actions: Control
var _pause: Control
var _note: Label
var _video: VideoStreamPlayer
var _stage := Phase.INTRO
var _film := ""
var _film_elapsed := 0.0
var _caption_index := -1
var _placed: Dictionary = {}
var _tasted_groups: Dictionary = {}
var _guest_portions: Dictionary = {}
var _satiety := 0
var _turn_event_seen := false
var _dishes: Array = []
var _nutrition: Array = []
var _plates: Array[TextureRect] = []
var _dish_plaque: Panel
var _near := 0
var _bowl: Array[int] = []
var _chosen_guest := -1
var _active_guest := -1
var _rotation := 0.0
var _elapsed := 0.0
var _busy := false
var _paused := false
var _hidden := false
var _leaving := false
var _reduced_motion := false
var _tween: Tween
var _tween_paused := false

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var id := str(_entry.get("id", ""))
	_rules = Catalog.read_json(str(_entry.get("content_path", ""))).get("levels", {}).get(id, {})
	_skin = Catalog.read_json(str(_entry.get("skin_path", ""))).get("levels", {}).get(id, {})
	_reduced_motion = bool(_entry.get("reduced_motion", false))
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		if browser != null and browser.matchMedia != null:
			var preference: Variant = browser.matchMedia("(prefers-reduced-motion: reduce)")
			if preference != null:
				_reduced_motion = _reduced_motion or bool(preference.matches)
	var backdrop := ColorRect.new()
	backdrop.color = TABLET
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_design = _layer(self, "Design", Rect2(Vector2.ZERO, DESIGN))
	resized.connect(_fit_screen)
	_fit_screen()
	_picture = _layer(_design, "Scene", _film_rect())
	_picture.clip_contents = true
	_background = _image(_picture, "DiningRoom", _load_texture(str(_skin.get("background", ""))), Rect2(Vector2.ZERO, _picture.size), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_board = _layer(_design, "Table", Rect2(Vector2.ZERO, DESIGN))
	_build_header()
	_hud = _layer(_design, "Status", Rect2(Vector2.ZERO, DESIGN))
	_actions = _layer(_design, "Actions", Rect2(Vector2.ZERO, DESIGN))
	_build_pause()
	if _background.texture == null or not _load_dishes():
		_status("家宴素材未加载，请返回地图。")
		return
	_restart()

func _load_dishes() -> bool:
	_dishes = _rules.get("dishes", [])
	_nutrition = _rules.get("nutrition_groups", [])
	var guests: Array = _rules.get("guests", [])
	if guests.is_empty() or guests.size() != _skin.get("seat_positions", []).size() or _dishes.is_empty() or _nutrition.is_empty():
		return false
	for id: String in _skin.get("art", {}):
		_art[id] = _load_texture(_skin.art[id])
	var heads: Array = _skin.get("guest_rects", [])
	if heads.size() == guests.size():
		var complete := true
		for index in guests.size():
			complete = complete and _art.get("guest_%d" % index) != null
		if complete:
			_layered_meal = _load_texture(str(_skin.get("layered_meal_background", "")))
	return true

func _fit_screen() -> void:
	var zoom := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	if zoom <= 0.0:
		return
	_design.scale = Vector2.ONE * zoom
	_design.position = (size - DESIGN * zoom) * 0.5

func _build_header() -> void:
	_header = _panel(_design, "Header", Rect2(0, 0, DESIGN.x, 86), PAPER, GOLD, 0)
	var back := _button(_header, "Back", Rect2(12, 11, 61, 62), "")
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.accessibility_name = "返回地图"
	back.pressed.connect(_leave, CONNECT_DEFERRED)
	_label(_header, "Title", Rect2(76, 0, 424, 86), str(_entry.get("title", "圆桌公筷挑战")), 33)
	var pause := _button(_header, "Pause", Rect2(503, 11, 61, 62), "")
	Chrome.hud(pause, Chrome.PAUSE, "暂停")
	pause.accessibility_name = "暂停"
	pause.pressed.connect(_set_pause.bind(true))

func _build_pause() -> void:
	var shade := ColorRect.new()
	shade.name = "PauseOverlay"
	shade.color = Color("1b100cd9")
	_place(_design, shade, Rect2(Vector2.ZERO, DESIGN))
	shade.z_index = 10
	_pause = shade
	var card := _panel(_pause, "PauseCard", Rect2(99, 345, 378, 330), PAPER, GOLD, 20)
	_label(card, "Title", Rect2(20, 8, 338, 70), "暂停", 32)
	var resume := _button(card, "Resume", Rect2(42, 86, 294, 60), "继续")
	resume.pressed.connect(_set_pause.bind(false))
	_button(card, "Restart", Rect2(42, 159, 294, 60), "重新开始").pressed.connect(_restart, CONNECT_DEFERRED)
	_button(card, "Leave", Rect2(42, 232, 294, 60), "返回地图").pressed.connect(_leave, CONNECT_DEFERRED)
	_pause.hide()

func _restart() -> void:
	if _dishes.is_empty() or _leaving:
		return
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween_paused = false
	_stop_film()
	_set_pause(false)
	_placed.clear()
	_tasted_groups.clear()
	_guest_portions.clear()
	_satiety = int(_rules.get("initial_satiety", 0))
	_turn_event_seen = false
	_near = 0
	_bowl.clear()
	_chosen_guest = -1
	_active_guest = -1
	_rotation = 0.0
	_elapsed = 0.0
	_busy = false
	_play_film("intro", Phase.INTRO)

func _play_film(id: String, phase: Phase) -> void:
	_stop_film()
	_clear(_board)
	_clear(_hud)
	_clear(_actions)
	_stage = phase
	_set_scene_rect(_film_rect())
	_film = id
	_film_elapsed = 0.0
	_caption_index = -1
	var poster := _load_texture(ART_DIR + id + "-start.webp")
	_background.texture = poster if poster != null else _load_texture(str(_skin.background))
	_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var bar := _message_frame("FilmFooter", Rect2(14, 850, 548, 149))
	_note = _label(bar, "Subtitles", Rect2(13, 2, 522, 65), "", 24, true)
	_button(bar, "SkipFilm", Rect2(389, 70, 146, 60), "跳过").pressed.connect(_end_film, CONNECT_DEFERRED)
	var path := str(_skin.get("films", {}).get(id, ""))
	if ResourceLoader.exists(path, "VideoStream"):
		var stream := load(path) as VideoStream
		var video := VideoStreamPlayer.new()
		video.name = "Film_" + id
		video.mouse_filter = MOUSE_FILTER_IGNORE
		video.expand = true
		video.stream = stream
		var frame := video.get_video_texture().get_size()
		if frame.x > 0 and frame.y > 0:
			var fitted := frame * minf(_picture.size.x / frame.x, _picture.size.y / frame.y)
			_place(_picture, video, Rect2((_picture.size - fitted) * 0.5, fitted))
			video.bus = &"JourneyEffects"
			video.volume = 0.0 if bool(_entry.get("muted", false)) else 1.0
			video.hide()
			_video = video
			video.finished.connect(_end_film)
			_start_video.call_deferred(video.get_instance_id())
		else:
			video.free()
	_update_caption(0.0)

func _start_video(instance_id: int) -> void:
	if not is_instance_valid(_video) or _video.get_instance_id() != instance_id or _leaving:
		return
	_video.play()
	_sync_pause()

func _stop_film() -> void:
	_film = ""
	_background.show()
	if not is_instance_valid(_video):
		return
	var video := _video
	_video = null
	video.finished.disconnect(_end_film)
	video.hide()
	video.stop()
	video.queue_free()

func _end_film() -> void:
	if _film.is_empty() or _leaving:
		return
	var ended := _film
	_stop_film()
	match ended:
		"intro":
			_stage = Phase.SETTING
			_restore_dining_room()
			_give_next_setting()
		"serving":
			_restore_dining_room()
			_show_meal("用公筷夹菜，再用自己的筷子吃。")
		"correction":
			_restore_dining_room()
			_show_meal("圆桌停稳了。下次等爷爷夹完再转。")

func _update_caption(at: float) -> void:
	var captions: Array = _rules.get("films", {}).get(_film, {}).get("captions", [])
	var next := _caption_index + 1
	while next < captions.size() and float(captions[next].at) <= at:
		_note.text = str(captions[next].text)
		_caption_index = next
		next += 1

func _film_rect() -> Rect2:
	return _rect(_skin.get("scene_rect", [0, 86, 576, 754]))

func _set_scene_rect(frame: Rect2) -> void:
	_picture.position = frame.position
	_picture.size = frame.size
	_background.size = frame.size

func _restore_dining_room() -> void:
	_set_scene_rect(_rect(_skin.get("meal_scene_rect", [0, 86, 576, 938])))
	var texture := _layered_meal
	if texture == null:
		texture = _load_texture(str(_skin.get("meal_background", "")))
	_background.texture = texture if texture != null else _load_texture(str(_skin.background))
	_background.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED

func _give_next_setting() -> void:
	_clear(_board)
	_clear(_actions)
	_draw_guests()
	var child: Texture2D = _art.get("child")
	if child != null:
		_image(_board, "DistributingChild", child, Rect2(12, 668, 150, 168))
	_draw_place_settings()
	var index := _placed.size()
	var guests: Array = _rules.guests
	var speed := 0.08 if _reduced_motion else 0.38
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if index == guests.size():
		_status("餐具分齐了，准备开饭。")
		_tween.tween_interval(speed)
		_tween.tween_callback(_play_film.bind("serving", Phase.SERVING))
		return
	_status("小朋友给%s摆好碗筷。  %d / %d" % [guests[index], index + 1, guests.size()])
	cue_requested.emit("pickup")
	var passing := _image(_board, "PassingSetting", _setting_texture(), Rect2(111, 768, 78, 61))
	passing.z_index = 5
	var target := _vec(_skin.seat_positions[index]) - Vector2(39, 35)
	_tween.tween_property(passing, "position", target, speed)
	_tween.tween_callback(func() -> void:
		_placed[index] = true
		_give_next_setting()
	)

func _show_meal(message: String) -> void:
	_stage = Phase.MEAL
	_busy = false
	_active_guest = -1
	_clear(_board)
	_clear(_hud)
	_clear(_actions)
	_plates.clear()
	_draw_guests()
	_draw_place_settings()
	for index in _dishes.size():
		var dish: Dictionary = _dishes[index]
		_plates.append(_image(_board, "Dish_" + str(dish.id), _art.get(str(dish.id)), Rect2(Vector2.ZERO, PLATE_SIZE), TextureRect.STRETCH_SCALE))
	_draw_turntable(_rotation)
	_draw_dish_plaque()
	_draw_my_setting()
	_draw_satiety()
	_draw_meal_controls(message)

func _draw_guests() -> void:
	_guest_heads.clear()
	if _layered_meal == null:
		return
	var regions: Array = _skin.guest_rects
	for index in regions.size():
		var name := "GuestHead%d" % index
		var head := _image(_board, name, _art.get("guest_%d" % index), _rect(regions[index]), TextureRect.STRETCH_SCALE)
		head.pivot_offset = head.size * Vector2(0.5, 0.78)
		head.z_index = 1
		_guest_heads.append(head)
	if _stage == Phase.MEAL:
		_sway_guest_heads()

func _sway_guest_heads() -> void:
	if _reduced_motion:
		return
	for index in _guest_heads.size():
		if index != _active_guest:
			var phase := _elapsed * (2.38 + float(index % 3) * 0.14) + index * 0.82
			_guest_heads[index].rotation = deg_to_rad(2.1) * sin(phase)

func _draw_dish_plaque() -> void:
	var ellipse: Array = _skin.turntable
	var center := Vector2(float(ellipse[0]), float(ellipse[1]))
	_dish_plaque = _panel(_board, "DishPlaque", Rect2(center - DISH_PLAQUE_SIZE * 0.5, DISH_PLAQUE_SIZE), LIGHT_PAPER, Color("b28257"), 9)
	_dish_plaque.z_index = 4
	var dish_name := str(_dishes[_near].name)
	_dish_plaque.accessibility_name = "当前菜品，" + dish_name
	var frame := _dish_plaque.get_theme_stylebox("panel") as StyleBoxFlat
	frame.shadow_size = 3
	frame.shadow_offset = Vector2(0, 2)
	frame.shadow_color = Color("4f2f2250")
	_label(_dish_plaque, "DishName", Rect2(Vector2.ZERO, DISH_PLAQUE_SIZE), dish_name, 20)

func _draw_place_settings() -> void:
	var texture := _setting_texture()
	for index: int in _placed:
		var at := _vec(_skin.seat_positions[index])
		_image(_board, "PlaceSetting%d" % index, texture, Rect2(at.x - 33, at.y - 28, 66, 48))
		var portions: Array = _guest_portions.get(index, [])
		for slot in range(maxi(0, portions.size() - GUEST_BITE_SLOTS.size()), portions.size()):
			var bite_rect := Rect2(_guest_bite_center(index, slot) - GUEST_BITE_SIZE * 0.5, GUEST_BITE_SIZE)
			var bite := _image(_board, "GuestPortion%d_%d" % [index, slot], _bite_texture(portions[slot]), bite_rect)
			bite.z_index = 3
		if portions.size() > GUEST_BITE_SLOTS.size():
			var tag := _panel(_board, "GuestCount%d" % index, Rect2(at.x + 12, at.y - 16, 28, 19), PAPER, GOLD, 6)
			tag.z_index = 4
			_label(tag, "Count", Rect2(0, 0, 28, 19), "×%d" % portions.size(), 11)

func _setting_texture() -> Texture2D:
	var texture: Texture2D = _art.get("place_setting")
	return texture if texture != null else _art.get("bowl")

func _bite_texture(index: int) -> Texture2D:
	var id := str(_dishes[index].id)
	var texture: Texture2D = _art.get("bite_" + id)
	return texture if texture != null else _art.get(id)

func _bowl_rect() -> Rect2:
	return _rect(_skin.get("bowl_rect", [92, 670, 349, 254]))

func _bowl_bite_center(slot: int) -> Vector2:
	var bowl := _bowl_rect()
	return bowl.position + bowl.size * BOWL_BITE_SLOTS[slot % BOWL_BITE_SLOTS.size()]

func _guest_bite_center(index: int, slot: int) -> Vector2:
	var seat := _vec(_skin.seat_positions[index])
	var center := _vec(_skin.get("guest_bowl_offset", [-1, -15]))
	return seat + center + GUEST_BITE_SLOTS[slot % GUEST_BITE_SLOTS.size()]

func _draw_my_setting() -> void:
	var bowl := _bowl_rect()
	var crockery := _image(_board, "MyRiceBowl", _art.get("bowl"), bowl)
	crockery.z_index = 4
	for slot in _bowl.size():
		if slot > 0 and slot < _bowl.size() - BOWL_BITE_SLOTS.size() + 1:
			continue
		var bite_rect := Rect2(_bowl_bite_center(slot) - BOWL_BITE_SIZE * 0.5, BOWL_BITE_SIZE)
		var bite := _image(_board, "MyPortion%d" % slot, _bite_texture(_bowl[slot]), bite_rect)
		bite.z_index = 5
	var rim: Texture2D = _art.get("bowl_front")
	if rim != null:
		_image(_board, "MyBowlFront", rim, bowl).z_index = 6
	var rest: Texture2D = _art.get("chopstick_rest")
	if rest != null:
		_image(_board, "ChopstickRest", rest, Rect2(450, 750, 25, 14)).z_index = 5
	_image(_board, "MyChopsticks", _art.get("chopsticks"), PRIVATE_CHOPSTICKS).z_index = 6
	var count_at := bowl.position + bowl.size * Vector2(0.5, 0.70)
	var count := _panel(_hud, "BowlCount", Rect2(count_at - Vector2(54, 15), Vector2(108, 30)), PAPER, GOLD, 10)
	count.z_index = 7
	_label(count, "Text", Rect2(0, 0, 108, 30), "碗里 %d 口" % _bowl.size(), 18)

func _draw_satiety() -> void:
	var strip := _panel(_hud, "Satiety", SATIETY_RECT, HUD_GREEN, Color("d7ab65"), 15)
	strip.z_index = 8
	_label(strip, "MeterLabel", Rect2(9, 6, 152, 25), "饱腹 %d%%" % _satiety, 20, false, LIGHT_PAPER)
	var bar := ProgressBar.new()
	bar.name = "Meter"
	bar.show_percentage = false
	bar.max_value = SATIETY_MAX
	bar.value = _satiety
	bar.add_theme_stylebox_override("background", _style(Color("1c362c"), Color.TRANSPARENT, 6, 0))
	bar.add_theme_stylebox_override("fill", _style(Color("f4bc63"), Color.TRANSPARENT, 6, 0))
	_place(strip, bar, Rect2(12, 32, 146, 12))
	_label(strip, "BalanceLabel", Rect2(6, 49, 158, 23), "营养搭配 %d/%d" % [_tasted_groups.size(), _nutrition.size()], 16, false, LIGHT_PAPER)
	for index in _nutrition.size():
		var group: Dictionary = _nutrition[index]
		var at := Vector2(8 + index % 2 * 78, 75 + floori(index / 2.0) * 43)
		_draw_nutrition_chip(strip, group, at)

func _draw_nutrition_chip(strip: Control, group: Dictionary, at: Vector2) -> void:
	var identifier := str(group.id)
	var caption := str(group.label)
	var tasted := _tasted_groups.has(identifier)
	var fill := LIGHT_PAPER if tasted else Color("3b5d50")
	var line := Color("ecc47e") if tasted else Color("789485")
	var chip := _panel(strip, "Group_" + identifier, Rect2(at, Vector2(76, 39)), fill, line, 8)
	chip.accessibility_name = "%s，%s" % [caption, "已吃到" if tasted else "还缺，" + str(group.get("hint", ""))]
	var art: Texture2D = _art.get("icon_" + identifier)
	if art != null:
		var icon := _image(chip, "Icon", art, Rect2(3, 7, 25, 25))
		icon.modulate.a = 1.0 if tasted else 0.66
	var ink := HUD_GREEN if tasted else Color("e3eee3")
	_label(chip, "Label", Rect2(27, 6, 46, 28), caption, 13, false, ink)
	var indicator := Color("4a7755") if tasted else Color.TRANSPARENT
	var outline := indicator if tasted else Color("9cbaaa")
	_panel(chip, "State", Rect2(65, 4, 7, 7), indicator, outline, 4)

func _meal_status(message: String) -> void:
	var status := _message_frame("MealTip", MEAL_TIP_RECT)
	status.z_index = 7
	_note = _label(status, "Message", Rect2(15, 5, 338, 51), message, 18, true)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_note.set_meta(&"page_layout_dynamic_text", true)

func _draw_meal_controls(message: String) -> void:
	_clear(_actions)
	var dish: Dictionary = _dishes[_near]
	if message.is_empty():
		if _satiety == SATIETY_MAX and _tasted_groups.size() < _nutrition.size():
			message = _nutrition_tip(_missing_nutrition())
		else:
			message = "面前是%s。%s" % [dish.name, "先用公筷夹菜。" if _bowl.is_empty() else "可以再夹，或用自己的筷子吃。"]
	_meal_status(message)
	var turn := _meal_icon_button("Turn", "转圆桌", Rect2(425, 770, 108, 64), "turn", GREEN)
	turn.z_index = 8
	turn.pressed.connect(_turn_table.bind(false, ""), CONNECT_DEFERRED)
	if not _bowl.is_empty():
		var bowl := _bowl_rect()
		_touch_target("TapBowl", Rect2(bowl.position + bowl.size * Vector2(0.28, 0.30), bowl.size * Vector2(0.44, 0.23)), "用自己的筷子吃一口", _take_bite.bind(false))
	var serve := _rim_button("UseServingChopsticks", "给自己夹", Vector2(0.18, 0.17), -15, GREEN, "self")
	serve.accessibility_name = "用公筷给自己夹%s" % dish.name
	serve.pressed.connect(_take_bite.bind(true), CONNECT_DEFERRED)
	var eat := _rim_button("UsePersonalChopsticks", "吃一口", Vector2(0.50, 0.06), 0, RED, "eat", not _bowl.is_empty())
	eat.accessibility_name = "用自己的筷子吃一口"
	eat.pressed.connect(_take_bite.bind(false), CONNECT_DEFERRED)
	var share := _rim_button("ServeGuests", "给家人夹", Vector2(0.82, 0.17), 15, GREEN, "share")
	share.accessibility_name = "用公筷给家人夹%s" % dish.name
	share.pressed.connect(_show_guest_choices, CONNECT_DEFERRED)
	var near_plate := _plates[_near]
	_touch_target("TapDish", Rect2(near_plate.position, near_plate.size), serve.accessibility_name, _take_bite.bind(true))

func _rim_button(id: String, caption: String, at: Vector2, tilt: float, fill := RED, icon := "", enabled := true) -> Button:
	var bowl := _bowl_rect()
	var center := bowl.position + bowl.size * at
	var dimensions := Vector2(111, 52) if icon.is_empty() else Vector2(105, 67)
	var rect := Rect2(center - dimensions * 0.5, dimensions)
	var button := _button(_actions, id, rect, caption, fill, 21) if icon.is_empty() else _meal_icon_button(id, caption, rect, icon, fill, enabled)
	button.add_theme_font_size_override("font_size", 22)
	button.pivot_offset = dimensions * 0.5
	button.rotation_degrees = tilt
	button.z_index = 8
	return button

func _meal_icon_button(id: String, caption: String, rect: Rect2, icon: String, accent: Color, enabled := true) -> Button:
	var button := _button(_actions, id, rect, caption, accent, 18)
	button.disabled = not enabled
	var art: Texture2D = _art.get("icon_" + icon)
	if art == null:
		return button
	button.text = ""
	button.add_theme_stylebox_override("normal", _style(LIGHT_PAPER, accent, 18))
	button.add_theme_stylebox_override("hover", _style(Color("fff9e8"), accent, 18))
	button.add_theme_stylebox_override("pressed", _style(Color("e8cfa0"), accent, 18))
	button.add_theme_stylebox_override("disabled", _style(Color("e1d7c5"), Color("998979"), 18))
	var image := _image(button, "Sticker", art, Rect2((rect.size.x - 44) * 0.5, 3, 44, 44))
	image.modulate.a = 1.0 if enabled else 0.55
	_label(button, "Caption", Rect2(3, 43, rect.size.x - 6, 20), caption, 16, false, INK if enabled else Color("6f6051"))
	return button

func _show_guest_choices() -> void:
	if _stage != Phase.MEAL or _busy or _paused:
		return
	_stage = Phase.SERVE_GUEST
	_chosen_guest = -1
	_draw_guest_choices()

func _draw_guest_choices() -> void:
	_clear(_actions)
	var dish: Dictionary = _dishes[_near]
	var guests: Array = _rules.guests
	var has_choice := _chosen_guest >= 0
	var prompt := "用公筷夹%s，给谁尝一口？" % dish.name
	if has_choice:
		prompt = "用公筷把%s夹到%s碗里。" % [dish.name, guests[_chosen_guest]]
		var at := _vec(_skin.seat_positions[_chosen_guest])
		var marker := _panel(_actions, "SelectedGuest", Rect2(at - Vector2(37, 27), Vector2(74, 53)), Color.TRANSPARENT, GOLD, 10)
		marker.z_index = 5
	var card := _panel(_actions, "GuestPicker", Rect2(19, 680, 538, 207), PAPER, GOLD, 16)
	card.z_index = 8
	_label(card, "Prompt", Rect2(14, 5, 510, 35), prompt, 21)
	for index in guests.size():
		var at := Vector2(14 + index % 3 * 171, 42 + floori(index / 3.0) * 49)
		var guest := _button(card, "Guest%d" % index, Rect2(at, Vector2(168, 43)), str(guests[index]), GREEN if index == _chosen_guest else RED)
		guest.pressed.connect(_select_guest.bind(index), CONNECT_DEFERRED)
	var cancel := _button(card, "CancelServing", Rect2(14, 147, 163, 48), "返回")
	cancel.pressed.connect(_show_meal.bind(""), CONNECT_DEFERRED)
	var confirmation := "确认夹菜" if not has_choice else "给%s夹菜" % guests[_chosen_guest]
	var confirm := _button(card, "ConfirmGuest", Rect2(299, 147, 225, 48), confirmation, GREEN)
	confirm.disabled = not has_choice
	confirm.pressed.connect(_serve_guest, CONNECT_DEFERRED)

func _select_guest(index: int) -> void:
	if _stage != Phase.SERVE_GUEST or _busy or _paused:
		return
	_chosen_guest = index
	_draw_guest_choices()

func _serve_guest() -> void:
	if _stage != Phase.SERVE_GUEST or _busy or _paused or _chosen_guest < 0:
		return
	var index := _chosen_guest
	var serving := _near
	_busy = true
	_active_guest = index
	if index < _guest_heads.size():
		_guest_heads[index].rotation = 0.0
	_clear(_actions)
	var guest := str(_rules.guests[index])
	_meal_status("用公筷给%s夹一口%s。" % [guest, _dishes[serving].name])
	var portions: Array = _guest_portions.get(index, [])
	var slot := portions.size()
	_animate_bite(serving, _plate_center(serving), _guest_bite_center(index, slot), GUEST_BITE_SIZE, true, _lift_guest_bite.bind(index, serving, slot))

func _lift_guest_bite(index: int, dish: int, slot: int) -> void:
	var portions: Array = _guest_portions.get(index, [])
	portions.append(dish)
	_guest_portions[index] = portions
	cue_requested.emit("confirm")

	var takeout := _board.get_node("ChopsticksMotion") as TextureRect
	var bite := _board.get_node("Morsel") as TextureRect
	bite.name = "GuestPortion%d_%d" % [index, slot]
	bite.z_index = 3
	var bowl := _guest_bite_center(index, slot)
	var mouth := _guest_anchor("guest_mouths", index, Vector2(0, -128))
	var hand := _guest_anchor("guest_hands", index, Vector2(22, -59))
	var tool := _image(_board, "GuestChopsticks%d" % index, _art.get("chopsticks"), Rect2(hand - GUEST_CHOPSTICK_TIP, GUEST_CHOPSTICK_SIZE))
	tool.pivot_offset = GUEST_CHOPSTICK_TIP
	tool.rotation = _guest_chopstick_angle(bowl, hand)
	tool.z_index = 9
	tool.hide()

	_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	var deposit := 0.16 if _reduced_motion else 0.30
	var pick_up := 0.10 if _reduced_motion else 0.26
	var lift := 0.14 if _reduced_motion else 0.42
	_tween.tween_property(takeout, "modulate:a", 0.0, deposit)
	_tween.parallel().tween_property(takeout, "position", takeout.position + Vector2(84, 42), deposit)
	_tween.tween_callback(tool.show)
	_tween.tween_property(tool, "position", bowl - GUEST_CHOPSTICK_TIP, pick_up)
	_tween.tween_callback(func() -> void:
		bite.z_index = 8
		_clear(_actions)
		_meal_status("%s用自己的筷子吃一口。" % _rules.guests[index])
	)
	_tween.tween_property(bite, "position", mouth - GUEST_BITE_SIZE * 0.5, lift)
	_tween.parallel().tween_property(tool, "position", mouth - GUEST_CHOPSTICK_TIP, lift)
	_tween.parallel().tween_property(tool, "rotation", _guest_chopstick_angle(mouth, hand), lift)
	_tween.tween_callback(_chew_guest_bite.bind(index, slot, bite, tool, hand))

func _guest_anchor(key: String, index: int, offset: Vector2) -> Vector2:
	var anchors: Array = _skin.get(key, [])
	if index < anchors.size():
		return _vec(anchors[index])
	return _vec(_skin.seat_positions[index]) + offset

func _guest_chopstick_angle(tip: Vector2, hand: Vector2) -> float:
	return (hand - tip).angle() - GUEST_CHOPSTICK_GRIP.angle()

func _chew_guest_bite(index: int, slot: int, bite: TextureRect, tool: TextureRect, hand: Vector2) -> void:
	bite.hide()
	var head := _board.get_node_or_null("GuestHead%d" % index) as TextureRect
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var retreat := 0.13 if _reduced_motion else 0.20
	_tween.tween_property(tool, "modulate:a", 0.0, retreat)
	_tween.parallel().tween_property(tool, "position", hand - GUEST_CHOPSTICK_TIP, retreat)
	if head == null:
		_tween.tween_interval(0.20)
	else:
		var smile := head.texture
		var mouth_closed: Texture2D = _art.get("guest_chew_%d" % index)
		var chew_frame := mouth_closed if mouth_closed != null else smile
		if _reduced_motion:
			_tween.tween_callback(head.set_texture.bind(chew_frame))
			_tween.tween_interval(0.20)
			_tween.tween_callback(head.set_texture.bind(smile))
		else:
			for chew in 2:
				_tween.tween_callback(head.set_texture.bind(chew_frame))
				_tween.tween_property(head, "scale", Vector2(1.025, 0.966), 0.085)
				_tween.tween_callback(head.set_texture.bind(smile))
				_tween.tween_property(head, "scale", Vector2.ONE, 0.085)
	_tween.tween_callback(_celebrate_guest.bind(index, slot))

func _celebrate_guest(index: int, slot: int) -> void:
	var portions: Array = _guest_portions[index]
	portions.remove_at(slot)
	if portions.is_empty():
		_guest_portions.erase(index)
	var name := str(_rules.guests[index])
	var praise := "%s吃了一口，高兴地笑了！" % name
	_clear(_actions)
	_meal_status(praise)

	var mouth := _guest_anchor("guest_mouths", index, Vector2(0, -128))
	var sparkles := _guest_sparkles(index, mouth)
	var head := _board.get_node_or_null("GuestHead%d" % index) as TextureRect
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(sparkles, "modulate:a", 1.0, 0.13)
	if head != null and not _reduced_motion:
		var resting := head.position
		_tween.parallel().tween_property(head, "position", resting - Vector2(0, 10), 0.18)
		_tween.parallel().tween_property(head, "scale", Vector2(1.035, 1.035), 0.18)
		_tween.tween_property(head, "position", resting, 0.21)
		_tween.parallel().tween_property(head, "scale", Vector2.ONE, 0.21)
	_tween.tween_interval(0.26)
	_tween.tween_property(sparkles, "modulate:a", 0.0, 0.16)
	_tween.tween_callback(_show_meal.bind(praise))

func _guest_sparkles(index: int, mouth: Vector2) -> Node2D:
	var sparkles := Node2D.new()
	sparkles.name = "GuestDelight%d" % index
	sparkles.position = mouth + Vector2(0, -45)
	sparkles.modulate.a = 0.0
	sparkles.z_index = 9
	_board.add_child(sparkles)
	var offsets := [Vector2(-37, 2), Vector2(33, -7), Vector2(19, -25)]
	for point in offsets.size():
		var star := Polygon2D.new()
		star.position = offsets[point]
		star.scale = Vector2.ONE * (1.0 - point * 0.13)
		star.color = Color("ffe094") if point != 1 else Color("fff1bb")
		star.antialiased = true
		star.polygon = PackedVector2Array([Vector2(0, -10), Vector2(2, -2), Vector2(8, 0), Vector2(2, 2), Vector2(0, 10), Vector2(-2, 2), Vector2(-8, 0), Vector2(-2, -2)])
		sparkles.add_child(star)
	return sparkles

func _start_turn_event() -> void:
	_turn_event_seen = true
	_stage = Phase.TURN_CHOICE
	_busy = true
	_dish_plaque.hide()
	_clear(_actions)
	var reaching := _image(_board, "GrandpaChopsticks", _art.get("serving_chopsticks"), Rect2(238, 520, 125, 47))
	reaching.pivot_offset = Vector2(1, 40)
	reaching.rotation_degrees = -53
	reaching.z_index = 5
	_meal_status("爸爸转起了圆桌，爷爷正拿公筷夹菜。")
	var drift := _rotation + TAU / _dishes.size() * 0.32
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_draw_turntable, _rotation, drift, 0.01 if _reduced_motion else 0.48)
	_tween.tween_callback(func() -> void:
		_rotation = drift
		_busy = false
		_rim_button("KeepTurning", "继续转", Vector2(0.29, 0.09), -11).pressed.connect(_turn_table.bind(true, ""), CONNECT_DEFERRED)
		_rim_button("WaitForOthers", "等停下来", Vector2(0.71, 0.09), 11, GREEN).pressed.connect(_turn_table.bind(false, "爷爷夹完了，圆桌也停稳了。接着吃吧。"), CONNECT_DEFERRED)
	)

func _turn_table(continue_turning: bool, settled_message: String) -> void:
	if _stage not in [Phase.MEAL, Phase.TURN_CHOICE] or _busy or _paused:
		return
	var waiting := _stage == Phase.TURN_CHOICE and not continue_turning
	_busy = true
	_dish_plaque.hide()
	_clear(_actions)
	if continue_turning:
		_meal_status("你又推了一下转盘。")
	elif waiting:
		_meal_status("把手收回来，等圆桌停稳。")
	else:
		_meal_status("把下一盘菜转到面前。")
	var next := (_near + 1) % _dishes.size()
	var angle_per_dish := TAU / _dishes.size()
	var destination := (next + _dishes.size() if next == 0 else next) * angle_per_dish
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_draw_turntable, _rotation, destination, 0.01 if _reduced_motion else (0.86 if waiting else 0.56))
	_tween.tween_callback(func() -> void:
		_near = next
		_rotation = next * angle_per_dish
		if continue_turning:
			_play_film("correction", Phase.CORRECTION)
			return
		if waiting:
			cue_requested.emit("correct")
		_show_meal(settled_message)
	)

func _draw_turntable(angle: float) -> void:
	var ellipse: Array = _skin.turntable
	var center := Vector2(float(ellipse[0]), float(ellipse[1]))
	var radii := Vector2(float(ellipse[2]), float(ellipse[3]))
	for index in _plates.size():
		var theta := PI * 0.5 + TAU * float(index) / _dishes.size() - angle
		var depth := sin(theta)
		var point := center + Vector2(cos(theta), depth) * radii
		var fraction := remap(depth, -1.0, 1.0, 0.70, 1.0)
		var plate := _plates[index]
		plate.size = PLATE_SIZE * fraction
		plate.position = point - plate.size / 2.0
		plate.z_index = int(remap(depth, -1.0, 1.0, 0.0, 3.0))

func _plate_center(index: int) -> Vector2:
	return _plates[index].position + _plates[index].size * 0.5

func _take_bite(serving: bool) -> void:
	if _stage != Phase.MEAL or _busy or _paused:
		return
	if not serving and _bowl.is_empty():
		return
	_busy = true
	_clear(_actions)
	var index: int = _near if serving else _bowl.front()
	var dish: Dictionary = _dishes[index]
	if serving:
		_meal_status("用公筷把%s夹到自己的碗里。" % dish.name)
		_animate_bite(index, _plate_center(index), _bowl_bite_center(_bowl.size()), BOWL_BITE_SIZE, true, func() -> void:
			_bowl.append(index)
			cue_requested.emit("confirm")
			_show_meal("夹好了。可以再夹，或用自己的筷子吃。")
		)
		return
	_meal_status("用自己的筷子吃一口%s。" % dish.name)
	var morsel := _board.get_node_or_null("MyPortion0") as TextureRect
	_animate_bite(index, _bowl_bite_center(0), Vector2(258, 1080), BOWL_BITE_SIZE, false, _finish_eating.bind(index), morsel)

func _animate_bite(index: int, origin: Vector2, destination: Vector2, final_size: Vector2, serving: bool, on_finish: Callable, carried: TextureRect = null) -> void:
	var texture: Texture2D = _art.get("serving_chopsticks" if serving else "chopsticks")
	var tool_size := Vector2(169, 74)
	var tip := Vector2(2, 59)
	var bench := Rect2(Vector2(518, 774), tool_size) if serving else PRIVATE_CHOPSTICKS
	var tool := _image(_board, "ChopsticksMotion", texture, bench)
	tool.z_index = 9
	if not serving:
		_board.get_node("MyChopsticks").hide()
	var bite := carried
	if bite == null:
		bite = _image(_board, "Morsel", _bite_texture(index), Rect2(origin - BOWL_BITE_SIZE * 0.5, BOWL_BITE_SIZE))
		bite.hide()
	var speed := 0.01 if _reduced_motion else MOVEMENT
	_tween = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(tool, "position", origin - tip, speed * 0.8)
	if not serving:
		_tween.parallel().tween_property(tool, "size", tool_size, speed * 0.8)
	_tween.tween_callback(func() -> void:
		bite.z_index = 8
		bite.show()
	)
	_tween.tween_property(bite, "position", destination - final_size * 0.5, speed)
	_tween.parallel().tween_property(bite, "size", final_size, speed)
	_tween.parallel().tween_property(tool, "position", destination - tip, speed)
	if not serving:
		_tween.tween_callback(bite.hide)
		_tween.tween_property(tool, "position", PRIVATE_CHOPSTICKS.position, speed * 0.55)
		_tween.parallel().tween_property(tool, "size", PRIVATE_CHOPSTICKS.size, speed * 0.55)
	_tween.tween_callback(on_finish)

func _finish_eating(index: int) -> void:
	_bowl.pop_front()
	var dish: Dictionary = _dishes[index]
	for identifier: String in dish.nutrients:
		_tasted_groups[identifier] = true
	var gained := mini(SATIETY_MAX - _satiety, int(dish.satiety))
	_satiety += gained
	cue_requested.emit("correct")
	var missing := _missing_nutrition()
	if _satiety == SATIETY_MAX and missing.is_empty():
		_show_meal("")
		_stage = Phase.FULL
		_clear(_actions)
		_meal_status("四类都吃到了，也吃饱啦！")
		_tween = create_tween()
		_tween.tween_interval(0.65)
		_tween.tween_callback(_complete)
		return
	var message := "吃了一口%s，饱腹 +%d。" % [dish.name, gained]
	if _satiety == SATIETY_MAX:
		message = _nutrition_tip(missing)
	_show_meal(message)
	if not _turn_event_seen:
		_start_turn_event()

func _missing_nutrition() -> Array[Dictionary]:
	var missing: Array[Dictionary] = []
	for group: Dictionary in _nutrition:
		if not _tasted_groups.has(str(group.id)):
			missing.append(group)
	return missing

func _nutrition_tip(missing: Array[Dictionary]) -> String:
	var labels := PackedStringArray()
	for group in missing:
		labels.append(str(group.label))
	return "还差%s。试试%s。" % ["、".join(labels), str(missing[0].hint)]

func _complete() -> void:
	_leaving = true
	finished.emit(true, _elapsed)

func _leave() -> void:
	if _leaving:
		return
	_leaving = true
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_stop_film()
	exited.emit()

func result_detail() -> Dictionary:
	return {
		"title": "吃饱啦",
		"summary": str(_rules.get("summary", "")),
		"sources": _rules.get("sources", []),
		"safe_art": _load_texture(str(_skin.get("background", ""))),
		"reduced_motion": _reduced_motion,
	}

func _process(delta: float) -> void:
	if _paused or _hidden or _leaving:
		return
	if _stage in [Phase.MEAL, Phase.SERVE_GUEST, Phase.TURN_CHOICE]:
		_elapsed += delta
		_sway_guest_heads()
	if _film.is_empty():
		return
	_film_elapsed += delta
	var duration := float(_rules.get("films", {}).get(_film, {}).get("duration", 5.0))
	if is_instance_valid(_video) and _video.stream_position > 0.04:
		_background.hide()
		_video.show()
		_update_caption(_video.stream_position)
	else:
		_update_caption(_film_elapsed)
	var deadline := duration + FILM_LIMIT if is_instance_valid(_video) else duration
	if _film_elapsed >= deadline:
		_end_film()

func _set_pause(on: bool) -> void:
	_paused = on
	_pause.visible = on
	if on:
		_pause.get_node("PauseCard/Resume").grab_focus()
	_sync_pause()

func _sync_pause() -> void:
	var suspended := _paused or _hidden
	if is_instance_valid(_video) and _video.paused != suspended:
		_video.paused = suspended
	if _tween == null or not _tween.is_valid():
		_tween_paused = false
	elif suspended and _tween.is_running():
		_tween.pause()
		_tween_paused = true
	elif not suspended and _tween_paused:
		_tween.play()
		_tween_paused = false

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_hidden = true
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_hidden = false
		_:
			return
	_sync_pause()

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_pause) and event.is_action_pressed(&"ui_cancel"):
		_set_pause(not _paused)
		get_viewport().set_input_as_handled()

func _status(message: String) -> void:
	var bar := _message_frame("MessageStrip", Rect2(52, 902, 472, 68))
	_note = _label(bar, "Message", Rect2(16, 6, 440, 56), message, 22, true)
	_note.set_meta(&"page_layout_dynamic_text", true)

func _message_frame(id: String, rect: Rect2) -> Panel:
	var frame := _panel(_actions, id, rect, LIGHT_PAPER, Color("b28257"), 17)
	var style := frame.get_theme_stylebox("panel") as StyleBoxFlat
	style.shadow_size = 3
	style.shadow_offset = Vector2(0, 3)
	style.shadow_color = Color("62372037")
	return frame

func _clear(parent: Control) -> void:
	# Button transitions defer this until Godot finishes dispatching the touch.
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _rect(parts: Array) -> Rect2:
	return Rect2(float(parts[0]), float(parts[1]), float(parts[2]), float(parts[3]))

func _vec(parts: Array) -> Vector2:
	return Vector2(float(parts[0]), float(parts[1]))

func _load_texture(path: String) -> Texture2D:
	return load(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path, "Texture2D") else null

func _image(parent: Control, id: String, texture: Texture2D, rect: Rect2, stretch := TextureRect.STRETCH_KEEP_ASPECT_CENTERED) -> TextureRect:
	var node := Chrome.image(parent, texture, rect, stretch)
	node.name = id
	return node

func _place(parent: Control, child: Control, rect: Rect2) -> void:
	child.position = rect.position
	child.size = rect.size
	parent.add_child(child)

func _layer(parent: Control, id: String, rect: Rect2) -> Control:
	var node := Control.new()
	node.name = id
	node.mouse_filter = MOUSE_FILTER_IGNORE
	_place(parent, node, rect)
	return node

func _style(fill: Color, line: Color, radius: int, border := 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = line
	style.set_border_width_all(border)
	style.set_corner_radius_all(radius)
	return style

func _panel(parent: Control, id: String, rect: Rect2, fill: Color, line: Color, radius: int) -> Panel:
	var node := Panel.new()
	node.name = id
	node.mouse_filter = MOUSE_FILTER_IGNORE
	node.add_theme_stylebox_override("panel", _style(fill, line, radius))
	_place(parent, node, rect)
	return node

func _label(parent: Control, id: String, rect: Rect2, value: String, pixels: int, wrap := false, ink := INK) -> Label:
	var node := Label.new()
	node.name = id
	node.text = value
	node.mouse_filter = MOUSE_FILTER_IGNORE
	node.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	node.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if wrap:
		node.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	node.add_theme_font_size_override("font_size", pixels)
	node.add_theme_color_override("font_color", ink)
	_place(parent, node, rect)
	return node

func _touch_target(id: String, rect: Rect2, description: String, action: Callable) -> void:
	var target := Button.new()
	target.name = id
	target.accessibility_name = description
	target.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	target.focus_mode = FOCUS_NONE
	for state: String in ["normal", "hover", "pressed", "focus"]:
		target.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	_place(_actions, target, rect)
	target.pressed.connect(action, CONNECT_DEFERRED)

func _button(parent: Control, id: String, rect: Rect2, value: String, fill := RED, radius := 12) -> Button:
	var node := Button.new()
	node.name = id
	node.text = value
	node.accessibility_name = value
	node.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	node.add_theme_font_size_override("font_size", 24)
	for state: String in ["normal", "hover", "pressed", "focus", "disabled"]:
		var color := fill
		var border := GOLD
		match state:
			"hover": color = fill.lightened(0.12)
			"pressed": color = fill.darkened(0.14)
			"focus":
				color = Color.TRANSPARENT
				border = Color("fff195")
			"disabled": color = Color("a39883")
		node.add_theme_stylebox_override(state, _style(color, border, radius))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		node.add_theme_color_override(state, PAPER)
	_place(parent, node, rect)
	return node
