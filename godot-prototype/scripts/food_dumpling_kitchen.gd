extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const JourneyAudio = preload("res://scripts/journey_audio.gd")
const SIZE := Vector2(576, 1024)
const POT_DUMPLING_SIZE := Vector2(39, 28)
const PAPER := Color("fff7e5")
const INK := Color("33271c")
const RED := Color("a54331")
const GREEN := Color("285e4d")
const GOLD := Color("bc8958")
const TAG := Color("392b22ed")
const LEAF := Color("edf5e3")
const VINEGAR := Color("793c22")
const CHILI := Color("bd4328")
const DARK := Color("302521")
const TIME_RATE := 2.0
const PREP_IDS := ["raw_tray", "plate_0", "plate_1", "water_bowl"]
const PREP_LABELS := {"raw_tray": "生托盘", "plate_0": "干净盘甲", "plate_1": "干净盘乙", "water_bowl": "凉水碗"}
const PROP_RECTS := {
	"package": [22, 280, 102, 148],
	"father": [354, 136, 166, 260],
	"pot": [157, 314, 261, 235],
	"raw_tray": [14, 504, 153, 103],
	"plate_0": [381, 498, 90, 63],
	"plate_1": [477, 522, 85, 58],
	"water_bowl": [433, 370, 100, 75],
	"vinegar": [397, 595, 49, 79],
	"chili": [470, 608, 50, 66],
}
const PREP_SOURCE_OFFSETS := {
	"raw_tray": Vector2(0, 97),
	"plate_0": Vector2(-8, 93),
	"plate_1": Vector2(0, 97),
	"water_bowl": Vector2(18, 65),
}

enum Phase { INTRO, PREP, COOKING, SERVING, DONE }
enum Heat { UNSTARTED, LOADING, STIR, HEATING, FIRST_BOIL, COOLING, TIMER_READY, TIMING, READY, PLATING, PLATED }

class PotSurface extends Control:
	const WATER_EDGE := Color("cce9eb")
	const STEAM := Color("f3f0e9")
	var strength := 0.0
	var clock := 0.0
	var swirl := 0.0

	func _draw() -> void:
		if strength <= 0.0 and swirl <= 0.0:
			return
		_draw_ripples()
		_draw_bubbles()
		_draw_steam()

	func _draw_ripples() -> void:
		var center := size * Vector2(0.5, 0.54)
		for index in 5:
			var sweep := fposmod(clock * 0.78 + float(index) / 5.0, 1.0)
			var radius := size * Vector2(0.20 + sweep * 0.27, 0.09 + sweep * 0.29)
			var origin := clock * (0.36 + swirl * 2.8) + index * 1.27
			var points := PackedVector2Array()
			for step in 19:
				var angle := origin + float(step) / 18.0 * (PI + swirl * 0.65)
				var tide := 1.0 + sin(angle * 3.0 + clock * 3.2) * strength * 0.08
				points.append(center + Vector2(cos(angle), sin(angle)) * radius * tide)
			var opacity := sin(sweep * PI) * maxf(strength * 0.35, swirl * 0.66)
			draw_polyline(points, Color(WATER_EDGE, opacity), 1.6 + swirl * 0.65, true)

	func _draw_bubbles() -> void:
		for index in 43:
			var bias := float(index % 17) / 17.0
			if bias > strength:
				continue
			var age := fposmod(clock * (0.82 + float(index % 7) * 0.14) + index * 0.197, 1.0)
			var angle := index * 2.39996 + swirl * clock * 3.5
			var radius := 0.13 + float(index % 11) * 0.031
			var bubble := size * Vector2(0.5, 0.54) + Vector2(cos(angle), sin(angle) * 0.82) * size * radius
			var bubble_size := (1.7 + float(index % 5) * 0.83) * (0.74 + age)
			var opacity := sin(age * PI) * smoothstep(bias, bias + 0.34, strength)
			draw_circle(bubble, bubble_size, Color(WATER_EDGE, opacity * 0.24), true, -1.0, true)
			draw_arc(bubble, bubble_size, 2.83, 5.69, 10, Color(WATER_EDGE, opacity * 0.76), 1.25, true)
			if strength > 0.61 and age > 0.72:
				var burst := (age - 0.72) / 0.28
				var spray := bubble + Vector2(sin(angle) * burst * 8.0, -burst * (9.0 + float(index % 8)))
				draw_circle(spray, 1.1 + (1.0 - burst), Color(WATER_EDGE, (1.0 - burst) * opacity * 0.73), true, -1.0, true)

	func _draw_steam() -> void:
		for index in 7:
			var rise := fposmod(clock * (0.34 + float(index % 3) * 0.08) + index * 0.265, 1.0)
			var start := size * Vector2(0.19 + float(index) * 0.10, 0.38)
			start.y -= rise * lerpf(38.0, 71.0, strength)
			var points := PackedVector2Array()
			for step in 13:
				var progress := float(step) / 12.0
				points.append(start + Vector2(sin(progress * TAU + index * 1.50 + clock * 2.0) * (2.4 + rise * 5.3), -progress * 29.0))
			var opacity := sin(rise * PI) * strength * (0.13 + 0.1 * strength)
			draw_polyline(points, Color(STEAM, opacity * 0.28), 10.0 + rise * 4.0, true)
			draw_polyline(points, Color(STEAM, opacity), 3.5 + rise * 1.7, true)

var _entry: Dictionary
var _rules: Dictionary
var _skin: Dictionary
var _art: Dictionary = {}
var _batches: Array
var _orders: Array
var _timing: Dictionary
var _design: Control
var _scene: Control
var _background: TextureRect
var _props: Control
var _actors: Control
var _effects: Control
var _actions: Control
var _hud: Control
var _pause: Control
var _tip: Label
var _progress: ProgressBar
var _timer_label: Label
var _pot_status: Label
var _water: PotSurface
var _boil_audio: AudioStreamPlayer
var _boil_gain := 0.0
var _father: TextureRect
var _heads: Array[TextureRect] = []
var _pot_food: Array[TextureRect] = []
var _phase := Phase.INTRO
var _heat := Heat.UNSTARTED
var _batch := 0
var _clocks: Array[float] = [0.0, 0.0]
var _plated: Array[bool] = [false, false]
var _plate_used: Array[bool] = [false, false]
var _plate_load: Array[int] = [0, 0]
var _plate_at_table: Array[bool] = [false, false]
var _stock: Array[int] = [0, 0]
var _placed: Dictionary = {}
var _dips: Array[Dictionary] = []
var _portions: Array[Array] = []
var _served: Array[bool] = []
var _dip_seat := -1
var _serve_seat := -1
var _whole_plate := -1
var _selected := ""
var _package_read := false
var _package_open := false
var _busy := false
var _paused := false
var _hidden := false
var _leaving := false
var _reduced := false
var _step_time := 0.0
var _elapsed := 0.0
var _visual_time := 0.0
var _reaction_guest := -1
var _tween: Tween
var _tween_paused := false
var _video: VideoStreamPlayer
var _intro_time := 0.0
var _caption := -1
var _choice_rects: Dictionary = {}
var _serve_rects: Array[Rect2] = []
var _pointer_origin := Vector2.ZERO
var _drag := ""
var _drag_layer: Control
var _drag_ghost: Control
var _drag_offset := Vector2.ZERO
var _drag_sources: Array[CanvasItem] = []
var _stir_swipe := false

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var id := str(_entry.get("id", "food-school-lunch-check-v1"))
	_rules = Catalog.read_json(str(_entry.get("content_path", ""))).get("levels", {}).get(id, {})
	_skin = Catalog.read_json(str(_entry.get("skin_path", ""))).get("levels", {}).get(id, {})
	_batches = _rules.get("batches", [])
	_orders = _rules.get("orders", [])
	_timing = _rules.get("timing", {})
	for key: String in _skin.get("art", {}):
		_art[key] = _texture(str(_skin.art[key]))
	_reduced = bool(_entry.get("reduced_motion", false))
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		if browser != null and browser.matchMedia != null:
			var preference: Variant = browser.matchMedia("(prefers-reduced-motion: reduce)")
			if preference != null:
				_reduced = _reduced or bool(preference.matches)
	var backdrop := ColorRect.new()
	backdrop.color = DARK
	backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_design = _layer(self, "Design")
	resized.connect(_fit)
	_fit()
	var photo := _rect(_skin.get("scene_rect", [0, 86, 576, 938]))
	_scene = _layer(_design, "Scene", photo)
	_scene.clip_contents = true
	_background = _image(_scene, "Kitchen", _art.get("background"), Rect2(Vector2.ZERO, photo.size), TextureRect.STRETCH_KEEP_ASPECT_COVERED)
	_actors = _layer(_design, "Actors")
	_props = _layer(_design, "Props")
	_effects = _layer(_design, "Effects")
	_effects.z_index = 3
	_hud = _layer(_design, "Status")
	_hud.z_index = 5
	_actions = _layer(_design, "Actions")
	_actions.z_index = 6
	_drag_layer = _layer(_design, "DraggedProps")
	_drag_layer.z_index = 8
	_header()
	_build_pause()
	if _batches.size() != 2 or _orders.size() != 3 or _art.get("background") == null:
		_message("厨房暂未打开，请返回地图。")
		return
	_setup_boil_audio()
	_restart()

func _fit() -> void:
	var scale_at := minf(size.x / SIZE.x, size.y / SIZE.y)
	if scale_at > 0.0:
		_design.scale = Vector2.ONE * scale_at
		_design.position = (size - SIZE * scale_at) * 0.5

func _header() -> void:
	var header := _panel(_design, "Header", Rect2(0, 0, 576, 86), PAPER, GOLD, 0)
	header.z_index = 7
	_panel(header, "Edge", Rect2(0, 81, 576, 5), RED, Color.TRANSPARENT, 0, 0)
	var back := _button(header, "Back", Rect2(12, 11, 61, 62), "")
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.accessibility_name = "返回地图"
	back.pressed.connect(_leave, CONNECT_DEFERRED)
	_label(header, "Title", Rect2(74, 0, 428, 81), str(_entry.get("title", "饺子煮熟了吗")), 32, false, GREEN)
	var pause := _button(header, "Pause", Rect2(503, 11, 61, 62), "")
	Chrome.hud(pause, Chrome.PAUSE, "暂停")
	pause.accessibility_name = "暂停"
	pause.pressed.connect(_set_pause.bind(true), CONNECT_DEFERRED)

func _build_pause() -> void:
	var shade := ColorRect.new()
	shade.name = "PauseOverlay"
	shade.color = Color("24160dda")
	shade.z_index = 10
	_place(_design, shade, Rect2(Vector2.ZERO, SIZE))
	_pause = shade
	var card := _panel(shade, "PauseCard", Rect2(101, 350, 374, 324), PAPER, GOLD, 22)
	_label(card, "Title", Rect2(12, 8, 350, 65), "暂停", 30)
	_button(card, "Resume", Rect2(43, 82, 288, 61), "继续").pressed.connect(_set_pause.bind(false), CONNECT_DEFERRED)
	_button(card, "Restart", Rect2(43, 154, 288, 61), "重新开始").pressed.connect(_restart, CONNECT_DEFERRED)
	_button(card, "Leave", Rect2(43, 227, 288, 61), "返回地图").pressed.connect(_leave, CONNECT_DEFERRED)
	_pause.hide()

func _restart() -> void:
	if _batches.is_empty() or _leaving:
		return
	_kill_motion()
	_stop_intro()
	_stop_boil_audio()
	_set_pause(false)
	_phase = Phase.INTRO
	_heat = Heat.UNSTARTED
	_step_time = 0.0
	_elapsed = 0.0
	_visual_time = 0.0
	_batch = 0
	_clocks = [0.0, 0.0]
	_plated = [false, false]
	_plate_used = [false, false]
	_plate_load = [0, 0]
	_plate_at_table = [false, false]
	_stock = [0, 0]
	_placed.clear()
	_dips.clear()
	_portions.clear()
	_served.clear()
	for order in _orders:
		_dips.append({"dish": false, "vinegar": false, "chili": false})
		_portions.append([])
		_served.append(false)
	_dip_seat = -1
	_serve_seat = -1
	_whole_plate = -1
	_reaction_guest = -1
	_selected = ""
	_package_open = false
	_package_read = false
	_busy = false
	_reset_drag()
	_stir_swipe = false
	_play_intro()

func _play_intro() -> void:
	_clear(_actors)
	_clear(_props)
	_clear(_effects)
	_clear(_actions)
	_clear(_hud)
	_heads.clear()
	_intro_time = 0.0
	_caption = -1
	var poster: Texture2D = _art.get("intro_poster")
	_background.texture = poster if poster != null else _art.get("background")
	var footer := _panel(_actions, "FilmFooter", Rect2(14, 861, 548, 145), PAPER, GOLD, 18)
	_tip = _label(footer, "Subtitles", Rect2(20, 4, 508, 59), "", 23, true)
	_button(footer, "SkipFilm", Rect2(389, 73, 142, 58), "跳过").pressed.connect(_end_intro, CONNECT_DEFERRED)
	var path := str(_skin.get("intro", "res://assets/food_dumpling_kitchen/intro.ogv"))
	if ResourceLoader.exists(path, "VideoStream"):
		var video := VideoStreamPlayer.new()
		video.name = "Opening"
		video.stream = load(path) as VideoStream
		video.expand = true
		video.bus = &"JourneyEffects"
		video.volume = 0.0 if bool(_entry.get("muted", false)) else 1.0
		video.mouse_filter = MOUSE_FILTER_IGNORE
		var picture := video.get_video_texture().get_size()
		if picture.x > 0 and picture.y > 0:
			var frame := _scene.size
			var fitting := picture * minf(frame.x / picture.x, frame.y / picture.y)
			_place(_scene, video, Rect2((frame - fitting) * 0.5, fitting))
			video.hide()
			video.finished.connect(_end_intro)
			_video = video
			_start_intro.call_deferred(video.get_instance_id())
		else:
			video.free()
	_intro_caption(0)

func _start_intro(instance_id: int) -> void:
	if is_instance_valid(_video) and _video.get_instance_id() == instance_id and _phase == Phase.INTRO and not _leaving:
		_video.play()
		_video.paused = _paused or _hidden

func _stop_intro() -> void:
	if is_instance_valid(_video):
		var old := _video
		_video = null
		old.finished.disconnect(_end_intro)
		old.hide()
		old.stop()
		old.queue_free()

func _end_intro() -> void:
	if _phase != Phase.INTRO or _leaving:
		return
	_stop_intro()
	_phase = Phase.PREP
	_background.texture = _art.get("background")
	_draw_actors()
	_render("先看看包装，再把生托盘、干净盘和凉水分开放。")

func _intro_caption(at: float) -> void:
	var captions: Array = _rules.get("intro", {}).get("captions", [])
	while _caption + 1 < captions.size() and float(captions[_caption + 1].at) <= at:
		_caption += 1
		_tip.text = str(captions[_caption].text)

func _draw_actors() -> void:
	_clear(_actors)
	_heads.clear()
	_father = _image(_actors, "Father", _art.get("father"), _bounds("father"))
	_father.pivot_offset = _father.size * Vector2(0.5, 0.81)
	for index in _orders.size():
		var person := _image(_actors, "Guest%d" % index, _art.get("guest_%d" % index), _guest_bounds(index), TextureRect.STRETCH_SCALE)
		person.pivot_offset = person.size * Vector2(0.5, 0.82)
		_heads.append(person)

func _render(note: String) -> void:
	_clear(_props)
	_clear(_effects)
	_clear(_actions)
	_clear(_hud)
	_choice_rects.clear()
	_serve_rects.clear()
	_pot_food.clear()
	_tip = null
	_progress = null
	_timer_label = null
	_pot_status = null
	_draw_kitchen_props()
	if is_instance_valid(_drag_ghost):
		_mask_drag_source()
	_draw_seats()
	_draw_hud()
	_message(note)
	if _phase == Phase.PREP:
		_prep_controls()
	elif _phase == Phase.COOKING:
		_cook_controls()
	if _plated[0] and _phase in [Phase.COOKING, Phase.SERVING]:
		if _phase == Phase.SERVING:
			for index in _plate_used.size():
				if _stock[index] > 0:
					_hot_plate_button(index)
		_serve_controls()
	if _package_open:
		_package_card()
	elif _dip_seat >= 0:
		_dip_card()

func _draw_kitchen_props() -> void:
	var pot_rect := _bounds("pot")
	_image(_props, "PotArt", _art.get("pot"), pot_rect)
	var water_rect := _surface()
	_water = PotSurface.new()
	_water.name = "PotBubbles"
	_water.mouse_filter = MOUSE_FILTER_IGNORE
	_place(_props, _water, water_rect)
	var raw_count := int(_batches[0]) + int(_batches[1])
	if _phase != Phase.PREP:
		raw_count = int(_batches[1]) if _batch == 0 else 0
	var raw := _prop_box("raw_tray")
	_image(_props, "RawTrayArt", _art.get("raw_tray"), raw)
	_draw_food_row(_props, "RawDumpling", raw, raw_count, "dumpling_raw", 30.0)
	for index in _plate_used.size():
		if _plate_at_table[index]:
			continue
		var clean := _prop_box("plate_%d" % index)
		_image(_props, "CleanPlate%d" % index, _art.get("plate"), clean)
		_draw_food_row(_props, "Cooked%d_" % index, clean, _stock[index], "dumpling_cooked", 23.0)
	_image(_props, "WaterBowlArt", _art.get("water_bowl"), _prop_box("water_bowl"))
	_image(_props, "PackageArt", _art.get("package_front"), _bounds("package"))
	if _phase != Phase.PREP:
		_image(_props, "VinegarArt", _art.get("vinegar"), _bounds("vinegar"))
		_image(_props, "ChiliArt", _art.get("chili"), _bounds("chili"))
	_draw_pot_contents()

func _draw_pot_contents() -> void:
	if _phase != Phase.COOKING:
		_stop_boil_audio()
		return
	if _heat in [Heat.LOADING, Heat.PLATING, Heat.PLATED]:
		return
	var texture: Texture2D = _art.get("dumpling_raw" if _heat in [Heat.STIR, Heat.HEATING] else "dumpling_cooked")
	for index in int(_batches[_batch]):
		var food := _image(_props, "PotDumpling%d" % index, texture, Rect2(_pot_piece(index, false), POT_DUMPLING_SIZE))
		food.pivot_offset = POT_DUMPLING_SIZE * 0.5
		_pot_food.append(food)
	_update_pot_view()

func _draw_food_row(layer: Control, prefix: String, box: Rect2, count: int, art: String, spacing_size: float) -> void:
	for index in count:
		var center := _food_location(box, index, count)
		var dimensions := Vector2(spacing_size, spacing_size * 0.72)
		_image(layer, prefix + str(index), _art.get(art), Rect2(center - dimensions * 0.5, dimensions))

func _food_location(box: Rect2, index: int, count: int) -> Vector2:
	var columns := mini(5, count)
	var row := floori(float(index) / columns)
	var rows := ceili(float(count) / columns)
	var row_count := mini(columns, count - row * columns)
	var dx := minf(25.0, box.size.x * 0.78 / columns)
	var dy := minf(16.0, box.size.y * 0.62 / rows)
	var x := (index % columns - (float(row_count) - 1.0) * 0.5) * dx
	var y := (row - (float(rows) - 1.0) * 0.5) * dy - 1.5
	return box.get_center() + Vector2(x, y)

func _draw_seats() -> void:
	if _phase == Phase.PREP:
		return
	for index in _orders.size():
		var plate := _seat_plate(index)
		_image(_props, "GuestPlate%d" % index, _art.get("plate"), plate)
		var remaining := _portions[index].size() - int(_served[index])
		_draw_food_row(_props, "GuestDumpling%d_" % index, plate, remaining, "dumpling_cooked", 23.0)
		if _dips[index].dish:
			_draw_dip(_props, "GuestDip%d" % index, _seat_dip(index), _dips[index])

func _draw_dip(parent: Control, id: String, box: Rect2, dip: Dictionary) -> void:
	_image(parent, id, _art.get("dip_dish"), box)
	if dip.vinegar or dip.chili:
		var sauce := VINEGAR if dip.vinegar else Color("fff3d4b8")
		var fill := _panel(parent, id + "Sauce", Rect2(box.position + box.size * Vector2(0.24, 0.31), box.size * Vector2(0.52, 0.37)), sauce, Color.TRANSPARENT, 15, 0)
		if dip.chili:
			for dot in 6:
				var at := Vector2(4 + dot % 3 * fill.size.x * 0.22, 3 + floori(dot / 3.0) * fill.size.y * 0.33)
				_panel(fill, "Flake%d" % dot, Rect2(at, Vector2(4, 3)), CHILI, Color.TRANSPARENT, 2, 0)

func _draw_hud() -> void:
	if _phase == Phase.PREP:
		var checklist := _panel(_hud, "PrepStatus", Rect2(14, 103, 169, 42), PAPER, GOLD, 14)
		_image(checklist, "Plate", _art.get("plate"), Rect2(9, 4, 43, 34))
		_label(checklist, "Count", Rect2(48, 0, 109, 42), "备餐  %d/%d" % [_placed.size(), PREP_IDS.size()], 17, false, GREEN)
		return
	var card := _panel(_hud, "BatchStatus", Rect2(393, 899, 170, 112), Color("25483b"), Color("e0be82"), 16)
	for index in _batches.size():
		var state := _batch_badge(index)
		var fill := LEAF if _plated[index] else Color("f8d69e") if index == _batch else Color("556959")
		var button := _button(card, "Batch%d" % (index + 1), Rect2(8 + 77 * index, 8, 74, 29), state, fill, 9, 14)
		button.pressed.connect(_check_batch.bind(index), CONNECT_DEFERRED)
	_pot_status = _label(card, "PotState", Rect2(7, 38, 156, 23), _heat_label(), 15, false, PAPER)
	_progress = _meter(card, Rect2(14, 63, 142, 8))
	_timer_label = _label(card, "CookClock", Rect2(7, 71, 156, 17), "", 12, false, PAPER)
	_label(card, "ServedCount", Rect2(7, 89, 156, 17), "已上桌 %d/%d" % [_served.count(true), _orders.size()], 14, false, PAPER)
	_update_hud()

func _batch_badge(index: int) -> String:
	var prefix := "第一锅" if index == 0 else "第二锅"
	if _plated[index]:
		return "%s好" % prefix
	return prefix

func _heat_label() -> String:
	match _heat:
		Heat.LOADING: return "爸爸在下饺子"
		Heat.STIR: return "可以搅拌了"
		Heat.HEATING: return "等水重新滚"
		Heat.FIRST_BOIL: return "拖碗递凉水"
		Heat.COOLING: return "泡沫退了，等再滚"
		Heat.TIMER_READY: return "再滚开了，计时"
		Heat.TIMING: return "按包装计时"
		Heat.READY: return "挑干净盘出锅"
		Heat.PLATING: return "爸爸在盛饺子"
		Heat.PLATED: return "饺子已出锅"
	return "准备下锅"

func _update_hud() -> void:
	if not is_instance_valid(_progress):
		return
	var duration := _duration("cook_seconds", 12.0)
	_progress.value = 100.0 if _phase in [Phase.SERVING, Phase.DONE] else _clocks[_batch] / duration * 100.0
	if _phase != Phase.COOKING or _heat not in [Heat.TIMING, Heat.READY, Heat.PLATING]:
		_timer_label.text = ""
	else:
		var over := ceili(maxf(0.0, duration - _clocks[_batch]))
		_timer_label.text = "快进  剩%d秒" % over if _heat == Heat.TIMING else "计时完成"

func _check_batch(index: int) -> void:
	if _paused or _busy:
		return
	if _plated[index]:
		_note("第%d锅已煮好，装在干净盘里。" % (index + 1))
	elif index == _batch:
		_note(_heat_label() + "。")
	else:
		_note("第一锅盛好后，爸爸再煮第二锅。")

func _prep_controls() -> void:
	var pack := _bounds("package")
	_prop_button("Package", pack, "翻看包装" if not _package_read else "再看包装", _open_package)
	for id: String in PREP_IDS:
		if _placed.has(id):
			var tag_box := _tag_rect(_bounds(id))
			var tag := _panel(_actions, "InPlace_" + id, tag_box, Color("453122dd"), Color.TRANSPARENT, 8, 0)
			_label(tag, "Caption", Rect2(Vector2.ZERO, tag_box.size), PREP_LABELS[id] + "已摆好", 13, false, PAPER)
			continue
		var source := _prop_box(id)
		_prop_button("Pick_" + id, source, PREP_LABELS[id], _select_prep.bind(id), _selected == id)
		_choice_rects[id] = source
		var target := _bounds(id)
		_drop_button("Place_" + id, target.grow(-5), _placement_label(id), _place_prep.bind(id), _selected == id)

func _placement_label(id: String) -> String:
	match id:
		"raw_tray": return "下锅位"
		"water_bowl": return "爸爸手边"
	return "熟食区 %s" % ("甲" if id == "plate_0" else "乙")

func _select_prep(id: String) -> void:
	if _phase != Phase.PREP or _busy or _paused or _package_open or _placed.has(id):
		return
	_selected = id
	cue_requested.emit("pickup")
	_render("选了%s。%s亮起来了。" % [PREP_LABELS[id], _placement_label(id)])

func _place_prep(id: String, drag_at := Vector2.INF) -> void:
	if _phase != Phase.PREP or _busy or _paused or _package_open or _placed.has(id):
		return
	if _selected.is_empty():
		_note("按住台面上的餐具，拖到它的位置。")
		return
	if _selected != id:
		_render("%s要放在%s。其它道具留在原位。" % [PREP_LABELS[_selected], _placement_label(_selected)])
		cue_requested.emit("wrong")
		return
	var source := _prop_box(id)
	var target := _bounds(id)
	var key := "plate" if id.begins_with("plate_") else id
	_busy = true
	var start := source if drag_at == Vector2.INF else Rect2(drag_at, source.size)
	var prop := _layer(_effects, "MovingSetupProp", start)
	_image(prop, "Dish", _art.get(key), Rect2(Vector2.ZERO, source.size))
	match id:
		"raw_tray":
			_props.get_node("RawTrayArt").hide()
			var amount := int(_batches[0]) + int(_batches[1])
			for slot in amount:
				_props.get_node("RawDumpling%d" % slot).hide()
			_draw_food_row(prop, "Food", Rect2(Vector2.ZERO, source.size), amount, "dumpling_raw", 30.0)
		"water_bowl": _props.get_node("WaterBowlArt").hide()
		_: _props.get_node("CleanPlate%d" % id.get_slice("_", 1).to_int()).hide()
	_motion()
	_tween.tween_property(prop, "position", target.position, _speed(0.34))
	_tween.tween_callback(func() -> void:
		_placed[id] = true
		_selected = ""
		_busy = false
		cue_requested.emit("confirm")
		if _package_read and _placed.size() == PREP_IDS.size():
			_start_batch(0)
		else:
			_render("放好了。%s" % ("接着看包装背面。" if _placed.size() == PREP_IDS.size() else "把其它道具摆到各自的位置。"))
	)

func _open_package() -> void:
	if _phase == Phase.PREP and not _paused and not _busy:
		_package_open = true
		_render("爸爸掌锅。小宇帮忙看包装、递凉水和计时。")

func _package_card() -> void:
	var card := _panel(_actions, "PackageCard", Rect2(33, 240, 510, 535), PAPER, GOLD, 21)
	card.z_index = 8
	card.mouse_filter = MOUSE_FILTER_STOP
	_label(card, "Title", Rect2(25, 12, 460, 47), "这袋饺子的煮法", 27)
	_image(card, "PackageBack", _art.get("package_back"), Rect2(152, 63, 206, 138))
	_recipe_line(card, "First", 210, "dumpling_raw", "爸爸下锅，用漏勺轻轻推开。")
	_recipe_line(card, "Second", 278, "water_bowl", "重新滚开后，爸爸按包装点一点凉水。")
	_recipe_line(card, "Third", 346, "slotted_spoon", "等水再次滚开，按包装把饺子煮够。")
	_label(card, "Safety", Rect2(39, 406, 432, 43), "游戏计时会快进。家里做饭看实际包装。", 18, true)
	_button(card, "ClosePackage", Rect2(130, 458, 250, 53), "看完了", GREEN).pressed.connect(_close_package, CONNECT_DEFERRED)

func _recipe_line(card: Control, id: String, y: int, icon: String, text: String) -> void:
	var line := _panel(card, id, Rect2(31, y, 448, 59), Color("f9dfae"), GOLD, 13, 1)
	_image(line, "Picture", _art.get(icon), Rect2(12, 6, 54, 47))
	var caption := _label(line, "Instruction", Rect2(82, 6, 347, 47), text, 20, true)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

func _close_package() -> void:
	if not _package_open or _paused:
		return
	_package_open = false
	_package_read = true
	if _placed.size() == PREP_IDS.size():
		_start_batch(0)
	else:
		_render("托盘放下锅位，干净盘放熟食区。按住凉水碗拖到爸爸手边。")

func _start_batch(index: int) -> void:
	_phase = Phase.COOKING
	_batch = index
	_clocks[index] = 0.0
	_heat = Heat.LOADING
	_step_time = 0.0
	_selected = ""
	_dip_seat = -1
	_busy = true
	_render("爸爸把第%d锅的%d只饺子下锅。" % [index + 1, _batches[index]])
	_motion()
	for slot in int(_batches[index]):
		var raw := _bounds("raw_tray")
		var start := _food_location(raw, slot, int(_batches[index])) - Vector2(20, 15)
		var piece := _image(_effects, "Loading%d" % slot, _art.get("dumpling_raw"), Rect2(start, Vector2(40, 30)))
		_tween.parallel().tween_property(piece, "position", _pot_piece(slot, false), _speed(0.46 + slot * 0.06))
	_tween.tween_callback(func() -> void:
		_heat = Heat.STIR
		_busy = false
		_render("顺着锅沿轻划，提醒爸爸用漏勺轻轻推一下。" if _batch == 0 else "第一锅可以端上桌。第二锅先提醒爸爸搅拌。")
	)

func _cook_controls() -> void:
	if _busy:
		return
	var stir := _icon_button(_actions, "Stir", Rect2(140, 444, 95, 58), "搅拌一下", "slotted_spoon", GREEN)
	stir.pressed.connect(_stir, CONNECT_DEFERRED)
	var water := _icon_button(_actions, "Water", Rect2(239, 475, 98, 60), "点凉水", "water_bowl", GREEN)
	water.pressed.connect(_pour_cold, CONNECT_DEFERRED)
	var count := _icon_button(_actions, "Timer", Rect2(342, 444, 95, 58), "计时", "timer", GREEN)
	count.pressed.connect(_start_clock, CONNECT_DEFERRED)
	var plate_button := _button(_actions, "PlateBatch", Rect2(401, 574, 153, 44), "装盘出锅", RED if _heat == Heat.READY else PAPER, 13, 19)
	plate_button.pressed.connect(_plate_batch, CONNECT_DEFERRED)
	match _heat:
		Heat.STIR: _suggest_action(stir)
		Heat.FIRST_BOIL:
			_suggest_action(water)
			var bowl_box := _bounds("water_bowl")
			_panel(_actions, "WaterDragOutline", bowl_box.grow(3), Color.TRANSPARENT, Color("ffe3a8"), 20, 3)
			var tag_box := _tag_rect(bowl_box)
			var tag := _panel(_actions, "WaterDragTag", tag_box, TAG, Color.TRANSPARENT, 8, 0)
			_label(tag, "Caption", Rect2(Vector2.ZERO, tag_box.size), "按住拖碗", 16, false, PAPER)
		Heat.TIMER_READY: _suggest_action(count)
	_prop_button("Pick_raw_tray", _bounds("raw_tray"), "生托盘", _choose_plate.bind("raw_tray"), _selected == "raw_tray")
	for index in _plate_used.size():
		if _plate_at_table[index]:
			continue
		var id := "plate_%d" % index
		if _stock[index] > 0:
			_hot_plate_button(index)
		else:
			_prop_button("Pick_" + id, _bounds(id), str(PREP_LABELS[id]), _choose_plate.bind(id), _selected == id)

func _hot_plate_button(index: int) -> void:
	var id := "plate_%d" % index
	_prop_button("Pick_" + id, _bounds(id), "熟饺子 %d只" % _stock[index], _choose_plate.bind(id), _whole_plate == index)

func _stir() -> void:
	if not _usable(Phase.COOKING):
		return
	if _heat != Heat.STIR:
		_note("爸爸已经轻轻推开过了，接着看水变化。")
		return
	_busy = true
	_note("爸爸沿着锅沿转了一圈，轻轻推开饺子。")
	var spoon := _image(_effects, "StirringSpoon", _art.get("slotted_spoon"), Rect2(Vector2.ZERO, Vector2(148, 111)))
	spoon.pivot_offset = Vector2(134, 11)
	_stir_frame(0.0, spoon)
	_motion()
	_tween.tween_method(_stir_frame.bind(spoon), 0.0, 1.0, _speed(0.90, 0.17)).set_trans(Tween.TRANS_LINEAR)
	_tween.tween_callback(func() -> void:
		_heat = Heat.HEATING
		_step_time = 0.0
		_busy = false
		_render("看锅里的小泡变大。等水重新滚，再递凉水。")
	)

func _stir_frame(progress: float, spoon: TextureRect) -> void:
	var water := _surface()
	var center := water.get_center()
	var turn := smoothstep(0.16, 0.86, progress) * TAU
	var contact := smoothstep(0.0, 0.19, progress) * (1.0 - smoothstep(0.80, 1.0, progress))
	var in_water := center + Vector2(cos(turn), sin(turn)) * water.size * Vector2(0.32, 0.25)
	var parked := center + Vector2(water.size.x * 0.65, -water.size.y * 0.57)
	var ladle_head := parked.lerp(in_water, contact)
	var angle := deg_to_rad(-20.0 + sin(turn + 0.65) * 17.0 * contact)
	var scoop_from_grip := Vector2(33, 84) - spoon.pivot_offset
	spoon.position = ladle_head - spoon.pivot_offset - scoop_from_grip.rotated(angle)
	spoon.rotation = angle
	spoon.modulate.a = smoothstep(0.0, 0.12, progress) * (1.0 - smoothstep(0.89, 1.0, progress))
	_water.swirl = contact
	for index in _pot_food.size():
		var initial := _pot_piece(index, false)
		var spaced := _pot_piece(index, true)
		var current := initial.lerp(spaced, smoothstep(0.25, 0.95, progress))
		if not _reduced:
			current += Vector2(cos(turn + index * 0.75) * 6.0, sin(turn + index * 0.75) * 3.0) * contact
		_pot_food[index].position = current

func _pour_cold(drag_at := Vector2.INF) -> void:
	if not _usable(Phase.COOKING):
		return
	if _heat != Heat.FIRST_BOIL:
		cue_requested.emit("wrong")
		var notice := "爸爸：还没重新滚，先看锅里的泡泡。"
		if _heat >= Heat.COOLING:
			notice = "爸爸已经点过凉水了，等水再滚后按包装计时。"
		_render(notice)
		return
	_busy = true
	_note("爸爸接过凉水碗，往锅里点了一点凉水。")
	var origin := _bounds("water_bowl")
	var water := _surface()
	var start := origin if drag_at == Vector2.INF else Rect2(drag_at, origin.size)
	var bowl := _image(_effects, "PouringBowl", _art.get("water_bowl"), start)
	_props.get_node("WaterBowlArt").hide()
	bowl.pivot_offset = origin.size * Vector2(0.30, 0.64)
	var stream := Line2D.new()
	stream.name = "PouringWater"
	stream.width = 5.6
	stream.default_color = Color("daedf0")
	stream.joint_mode = Line2D.LINE_JOINT_ROUND
	stream.antialiased = true
	var mouth := water.position + Vector2(water.size.x * 0.70, -48)
	_effects.add_child(stream)
	var droplets: Array[Polygon2D] = []
	for index in 7:
		var drop := Polygon2D.new()
		drop.color = Color("e1f7f4")
		drop.polygon = PackedVector2Array([Vector2(-1.7, 0), Vector2(-0.7, -3.8), Vector2(1.1, -4.5), Vector2(2.0, -0.4), Vector2(0.3, 1.8)])
		_effects.add_child(drop)
		droplets.append(drop)
	_cold_water_frame(0.0, stream, droplets, mouth)
	_motion()
	_tween.tween_property(bowl, "position", mouth - Vector2(28, 37), _speed(0.34))
	_tween.parallel().tween_property(bowl, "rotation_degrees", -36.0, _speed(0.34))
	_tween.tween_callback(func() -> void:
		_heat = Heat.COOLING
		_step_time = 0.0
	)
	_tween.tween_method(_cold_water_frame.bind(stream, droplets, mouth), 0.0, 1.0, _speed(0.34, 0.13)).set_trans(Tween.TRANS_LINEAR)
	_tween.tween_property(bowl, "position", origin.position, _speed(0.20))
	_tween.parallel().tween_property(bowl, "rotation_degrees", 0.0, _speed(0.22))
	_tween.tween_callback(func() -> void:
		_heat = Heat.COOLING
		_step_time = 0.0
		_busy = false
		cue_requested.emit("confirm")
		_render("点水后泡沫下去了。等水再次滚开。")
	)

func _cold_water_frame(progress: float, stream: Line2D, droplets: Array[Polygon2D], mouth: Vector2) -> void:
	var drop_length := smoothstep(0.0, 0.39, progress)
	var tail := smoothstep(0.55, 0.99, progress)
	var landing := mouth + Vector2(-25, 79)
	var stream_points := PackedVector2Array()
	for step in 6:
		var along := lerpf(tail, drop_length, float(step) / 5.0)
		var at := mouth.lerp(landing, along)
		at.x += sin(along * 11.0 - progress * 14.0) * 2.6 * sin(along * PI)
		stream_points.append(at)
	stream.points = stream_points
	stream.modulate.a = smoothstep(0.0, 0.18, progress) * (1.0 - smoothstep(0.74, 1.0, progress))
	var splash := smoothstep(0.34, 0.90, progress)
	var opacity := sin(splash * PI)
	_water.swirl = opacity * 0.68
	for index in droplets.size():
		var drop := droplets[index]
		var fan := index - 3.0
		drop.position = landing + Vector2(fan * splash * 13.0, -opacity * (8.0 + float(index % 4) * 5.0))
		drop.rotation = fan * 0.13
		drop.modulate.a = opacity * 0.78

func _start_clock() -> void:
	if not _usable(Phase.COOKING):
		return
	if _heat != Heat.TIMER_READY:
		var notice := "水再次滚开后，才开始这锅的计时。"
		if _heat == Heat.TIMING:
			notice = "本锅正在计时，继续看沙漏。"
		elif _heat == Heat.READY:
			notice = "本锅已经计时完成，选一个干净盘。"
		_note(notice)
		return
	_heat = Heat.TIMING
	_clocks[_batch] = 0.0
	_render("已经浮起来了，仍要按包装煮够。游戏时间正在快进。")
	cue_requested.emit("confirm")

func _choose_plate(id: String) -> void:
	if not (_usable(Phase.COOKING) or _usable(Phase.SERVING)):
		return
	_selected = id
	_whole_plate = id.get_slice("_", 1).to_int() if id.begins_with("plate_") else -1
	if _whole_plate >= 0 and _stock[_whole_plate] > 0:
		var count := _stock[_whole_plate]
		if count == _plate_load[_whole_plate]:
			_render("这盘有%d只熟饺子。拖给家人，或点他的餐位。" % count)
		else:
			_whole_plate = -1
			_render("这盘还有%d只熟饺子。点餐位后可以分盛。" % count)
		return
	_whole_plate = -1
	_render("选了%s。把它放到出锅位。" % PREP_LABELS[id])

func _plate_batch() -> void:
	if not _usable(Phase.COOKING):
		return
	if _heat != Heat.READY:
		_note("爸爸：这锅还没煮够，饺子浮起来也要继续煮。")
		cue_requested.emit("wrong")
		return
	if _selected == "raw_tray":
		_note("这是放过生饺子的托盘。换干净盘，煮好的进度还在。")
		cue_requested.emit("wrong")
		return
	if not _selected.begins_with("plate_"):
		_note("先选熟食区里的一个干净盘。")
		return
	var plate := _selected.get_slice("_", 1).to_int()
	if _plate_used[plate]:
		_note("这只盘已经装了第一锅。换另一只干净盘。")
		cue_requested.emit("wrong")
		return
	_busy = true
	_heat = Heat.PLATING
	_note("爸爸用漏勺把饺子盛到%s。" % PREP_LABELS[_selected])
	var target := _bounds(_selected)
	var source := _surface()
	var scoop := _image(_effects, "PlatingSpoon", _art.get("slotted_spoon"), Rect2(source.get_center() - Vector2(12, 28), Vector2(117, 71)))
	var amount := int(_batches[_batch])
	_motion()
	_tween.tween_property(scoop, "position", target.position + Vector2(3, -19), _speed(0.57))
	for index in amount:
		var moving := _pot_food[index]
		var aim := _food_location(target, index, amount) - Vector2(12, 8)
		_tween.parallel().tween_property(moving, "position", aim, _speed(0.43 + index * 0.07))
		_tween.parallel().tween_property(moving, "size", Vector2(24, 18), _speed(0.43 + index * 0.07))
	_tween.tween_callback(_finish_plating.bind(plate, amount))

func _finish_plating(plate: int, amount: int) -> void:
	_stock[plate] = amount
	_plate_load[plate] = amount
	_plate_used[plate] = true
	_plated[_batch] = true
	_heat = Heat.PLATED
	_selected = ""
	_whole_plate = -1
	_busy = false
	cue_requested.emit("correct")
	if _batch == 1:
		_phase = Phase.SERVING
		_render("两锅都盛好了。按餐位标的数量分饺子，配好各自的蘸碟。")
	else:
		_busy = true
		_render("第一锅已经装盘，可以先端给家人。爸爸准备下第二锅。")
		_motion()
		_tween.tween_interval(_speed(0.52, 0.15))
		_tween.tween_callback(_start_batch.bind(1))

func _dip_buttons(y: float) -> void:
	for index in _orders.size():
		var order: Dictionary = _orders[index]
		var status := "碟配好" if _dip_done(index) else ("醋加辣" if str(order.dip) == "chili" else "配醋碟")
		var seat := _button(_actions, "Dip%d" % index, Rect2(110 + index * 188, y, 70, 39), status, LEAF if _dip_done(index) else PAPER, 12, 15)
		seat.accessibility_name = "%s的蘸碟，%s" % [order.name, status]
		seat.pressed.connect(_open_dip.bind(index), CONNECT_DEFERRED)

func _open_dip(index: int) -> void:
	if _busy or _paused or _leaving or _phase not in [Phase.COOKING, Phase.SERVING]:
		return
	if _served[index] and _dip_done(index):
		_note("这一份已经送到了。看看还有哪个餐位没上桌。")
		return
	_dip_seat = index
	_render("%s想要%s。" % [_orders[index].name, _dip_name(str(_orders[index].dip))])

func _dip_name(kind: String) -> String:
	return "醋加辣" if kind == "chili" else "只要醋"

func _dip_done(index: int) -> bool:
	var dip: Dictionary = _dips[index]
	return bool(dip.dish and dip.vinegar and bool(dip.chili) == (_orders[index].dip == "chili"))

func _dip_card() -> void:
	var order: Dictionary = _orders[_dip_seat]
	var dip: Dictionary = _dips[_dip_seat]
	var card := _panel(_actions, "DipCard", Rect2(21, 635, 534, 206), PAPER, GOLD, 19)
	card.z_index = 8
	card.mouse_filter = MOUSE_FILTER_STOP
	_label(card, "Order", Rect2(15, 6, 504, 34), "%s的蘸料  %s" % [order.name, _dip_name(str(order.dip))], 23)
	if dip.dish:
		_draw_dip(card, "MixingDish", Rect2(192, 43, 150, 76), dip)
	else:
		var place := _icon_button(card, "PlaceDip", Rect2(195, 44, 144, 65), "放小碟", "dip_dish", GREEN)
		place.pressed.connect(_change_dip.bind("dish"), CONNECT_DEFERRED)
	var vinegar := _icon_button(card, "AddVinegar", Rect2(15, 120, 115, 64), "加醋", "vinegar", GREEN)
	vinegar.disabled = not dip.dish or dip.vinegar
	vinegar.pressed.connect(_change_dip.bind("vinegar"), CONNECT_DEFERRED)
	var chili := _icon_button(card, "AddChili", Rect2(143, 120, 115, 64), "加辣", "chili", RED)
	chili.disabled = not dip.dish or dip.chili
	chili.pressed.connect(_change_dip.bind("chili"), CONNECT_DEFERRED)
	var replace := _button(card, "ReplaceDip", Rect2(272, 130, 108, 44), "换碟", Color("dba767"), 10, 19)
	replace.disabled = not dip.dish or not (dip.vinegar or dip.chili)
	replace.pressed.connect(_change_dip.bind("replace"), CONNECT_DEFERRED)
	_button(card, "CloseDip", Rect2(395, 130, 124, 44), "配好了" if _dip_done(_dip_seat) else "先放这儿", GREEN, 10, 19).pressed.connect(_close_dip, CONNECT_DEFERRED)
	if _busy:
		for item in card.get_children():
			if item is Button:
				item.disabled = true

func _change_dip(kind: String) -> void:
	if _dip_seat < 0 or _paused or _busy or _leaving:
		return
	var index := _dip_seat
	var dip: Dictionary = _dips[index]
	if (kind in ["vinegar", "chili"] and (not dip.dish or dip[kind])) or (kind == "dish" and dip.dish):
		return
	_busy = true
	var key := "dip_dish" if kind in ["dish", "replace"] else kind
	var prop := _image(_actions, "DipIngredientMotion", _art.get(key), Rect2(88, 697, 56, 52))
	prop.z_index = 9
	prop.pivot_offset = Vector2(27, 26)
	_motion()
	_tween.tween_property(prop, "position", Vector2(247, 682), _speed(0.26, 0.07))
	_tween.parallel().tween_property(prop, "rotation_degrees", -32.0 if kind in ["vinegar", "chili"] else 0.0, _speed(0.26, 0.07))
	_tween.tween_callback(func() -> void:
		if kind == "replace":
			_dips[index] = {"dish": true, "vinegar": false, "chili": false}
		else:
			_dips[index][kind] = true
		_busy = false
		var guest := str(_orders[index].name)
		var notice := "小碟准备好了，可以加调料。"
		if _dip_done(index):
			notice = "%s的蘸碟配好了。" % guest
		elif _dips[index].chili and _orders[index].dip == "vinegar":
			notice = "%s只要醋。这碟放了辣，可以换一只。" % guest
		elif kind == "vinegar":
			notice = "加过醋了，接着看%s的口味。" % guest
		cue_requested.emit("confirm")
		_render(notice)
	)

func _close_dip() -> void:
	if _dip_seat >= 0 and not _busy and not _paused:
		var done := _dip_done(_dip_seat)
		_dip_seat = -1
		if _finish_level_if_ready():
			return
		_render("蘸碟先留在餐位。" if not done else "这碟配好了。接着看锅或分饺子。")

func _serve_controls() -> void:
	if _busy:
		return
	_dip_buttons(795.0)
	for index in _orders.size():
		var order: Dictionary = _orders[index]
		var count := _portions[index].size()
		var caption := "%s %d/%d只" % [order.name, count, order.count]
		if _served[index]:
			caption = "%s 已上桌" % order.name
		elif count == 0:
			caption = "%s 要%d只" % [order.name, order.count]
		var seat_box := Rect2(18 + index * 188, 842, 164, 48)
		_serve_rects.append(seat_box)
		var active := _serve_seat == index or (_whole_plate >= 0 and _stock[_whole_plate] == int(order.count) and count == 0)
		var fill := LEAF if _served[index] else GREEN if active else PAPER
		var button := _button(_actions, "Serve%d" % index, seat_box, caption, fill, 14, 19)
		button.pressed.connect(_select_service.bind(index), CONNECT_DEFERRED)
	if _serve_seat < 0:
		return
	_icon_button(_actions, "ScoopOne", Rect2(14, 896, 117, 46), "盛一只", "slotted_spoon", GREEN, false).pressed.connect(_scoop_one, CONNECT_DEFERRED)
	var back := _button(_actions, "ReturnOne", Rect2(137, 896, 115, 46), "拨回一只", Color("d9aa6d"), 11, 17)
	back.disabled = _portions[_serve_seat].is_empty()
	back.pressed.connect(_return_one, CONNECT_DEFERRED)
	_button(_actions, "DeliverPlate", Rect2(258, 896, 120, 46), "端上桌", RED, 11, 18).pressed.connect(_deliver, CONNECT_DEFERRED)

func _select_service(index: int, source := -1, carry_at := Vector2.INF) -> void:
	if not _can_serve():
		return
	var plate := source if source >= 0 else _whole_plate
	_whole_plate = -1
	_selected = ""
	if _served[index]:
		var waiting: Array[String] = []
		for seat in _orders.size():
			if not _served[seat]:
				waiting.append(str(_orders[seat].name))
		var hint := "、".join(waiting) + "的餐位还空着。" if not waiting.is_empty() else "看看蘸碟都齐了没有。"
		_render("%s已经领过了。%s" % [_orders[index].name, hint])
		return
	_serve_seat = index
	var order: Dictionary = _orders[index]
	if plate >= 0:
		var count := _stock[plate]
		if count == _plate_load[plate] and count == int(order.count) and _portions[index].is_empty():
			_serve_whole_plate(index, plate, carry_at)
		elif not _portions[index].is_empty():
			_render("%s已经盛了%d只。接着按份盛，或先拨回再端整盘。" % [order.name, _portions[index].size()])
		else:
			_render("这盘有%d只，%s要%d只。可以用漏勺分盛。" % [count, order.name, order.count])
		return
	_render("%s要%d只，蘸料%s。" % [order.name, order.count, _dip_name(str(order.dip))])

func _serve_whole_plate(index: int, plate: int, carry_at: Vector2) -> void:
	var source := _bounds("plate_%d" % plate)
	var box := _seat_plate(index)
	var count := _stock[plate]
	_props.get_node("CleanPlate%d" % plate).hide()
	for slot in count:
		_props.get_node("Cooked%d_%d" % [plate, slot]).hide()
	_props.get_node("GuestPlate%d" % index).hide()
	_stock[plate] = 0
	_plate_at_table[plate] = true
	for slot in count:
		_portions[index].append(plate)
	_busy = true
	_reaction_guest = index
	_heads[index].rotation = 0.0
	_note("把整盘%d只饺子端给%s。" % [count, _orders[index].name])
	var start := source if carry_at == Vector2.INF else Rect2(carry_at, source.size)
	var carrier := _layer(_effects, "DeliveringPlate", start)
	_image(carrier, "Plate", _art.get("plate"), Rect2(Vector2.ZERO, source.size))
	_draw_food_row(carrier, "Food", Rect2(Vector2.ZERO, source.size), count, "dumpling_cooked", 23.0)
	_motion()
	_tween.tween_property(carrier, "position", box.position - Vector2(0, 10), _speed(0.49, 0.13))
	_tween.parallel().tween_property(carrier, "scale", box.size / source.size, _speed(0.49, 0.13))
	_tween.tween_callback(_guest_taste.bind(index, box.get_center() - Vector2(0, 10), carrier))

func _can_serve() -> bool:
	return _plated[0] and (_usable(Phase.COOKING) or _usable(Phase.SERVING))

func _scoop_one() -> void:
	if not _can_serve() or _serve_seat < 0:
		return
	var source := 0 if _stock[0] > 0 else 1
	if _stock[source] <= 0:
		_note("公共盘暂时空了，第二锅还在煮。" if _phase == Phase.COOKING else "公共盘暂时空了。看哪份盛多了。")
		return
	var index := _serve_seat
	var plate := _bounds("plate_%d" % source)
	var aim := _seat_plate(index)
	var start := _food_location(plate, _stock[source] - 1, _stock[source])
	var end := _food_location(aim, _portions[index].size(), _portions[index].size() + 1)
	var original := _props.get_node("Cooked%d_%d" % [source, _stock[source] - 1]) as TextureRect
	original.hide()
	_busy = true
	_move_one_food(start, end, func() -> void:
		_stock[source] -= 1
		_portions[index].append(source)
		_busy = false
		cue_requested.emit("pickup")
		_render(_portion_note(index))
	)

func _return_one() -> void:
	if not _can_serve() or _serve_seat < 0 or _portions[_serve_seat].is_empty():
		return
	var index := _serve_seat
	var source: int = _portions[index].back()
	var plate := _bounds("plate_%d" % source)
	var start := _food_location(_seat_plate(index), _portions[index].size() - 1, _portions[index].size())
	var end := _food_location(plate, _stock[source], _stock[source] + 1)
	var piece := _props.get_node("GuestDumpling%d_%d" % [index, _portions[index].size() - 1]) as TextureRect
	piece.hide()
	_busy = true
	_move_one_food(start, end, func() -> void:
		_portions[index].pop_back()
		_stock[source] += 1
		_busy = false
		cue_requested.emit("confirm")
		_render(_portion_note(index))
	)

func _move_one_food(origin: Vector2, destination: Vector2, finish: Callable) -> void:
	var bite := _image(_effects, "MovingDumpling", _art.get("dumpling_cooked"), Rect2(origin - Vector2(15, 10), Vector2(30, 21)))
	var tool := _image(_effects, "PortionSpoon", _art.get("slotted_spoon"), Rect2(origin - Vector2(17, 32), Vector2(95, 56)))
	var speed := _speed(0.45, 0.08)
	_motion()
	_tween.tween_property(bite, "position", destination - Vector2(15, 10), speed)
	_tween.parallel().tween_property(tool, "position", destination - Vector2(17, 32), speed)
	_tween.tween_callback(finish)

func _portion_note(index: int) -> String:
	var order: Dictionary = _orders[index]
	var count := _portions[index].size()
	if count > int(order.count):
		return "给%s盛多了%d只。可以拨回公共干净盘。" % [order.name, count - int(order.count)]
	if count == int(order.count):
		return "%s的%d只刚刚好。%s" % [order.name, count, "可以端上桌。" if _dip_done(index) else "端盘前再配好蘸碟。"]
	return "%s这份有%d只，还差%d只。" % [order.name, count, int(order.count) - count]

func _deliver() -> void:
	if not _can_serve() or _serve_seat < 0:
		return
	var index := _serve_seat
	if _portions[index].size() != int(_orders[index].count):
		_note(_portion_note(index))
		cue_requested.emit("wrong")
		return
	if not _dip_done(index):
		_open_dip(index)
		return
	_busy = true
	_reaction_guest = index
	_heads[index].rotation = 0.0
	var name := str(_orders[index].name)
	_note("把数好的饺子和蘸碟端给%s。" % name)
	var box := _seat_plate(index)
	_props.get_node("GuestPlate%d" % index).hide()
	for slot in _portions[index].size():
		_props.get_node("GuestDumpling%d_%d" % [index, slot]).hide()
	var carrier := _layer(_effects, "DeliveringPlate", box)
	_image(carrier, "Plate", _art.get("plate"), Rect2(Vector2.ZERO, box.size))
	_draw_food_row(carrier, "Food", Rect2(Vector2.ZERO, box.size), _portions[index].size(), "dumpling_cooked", 23.0)
	_motion()
	_tween.tween_property(carrier, "position:y", box.position.y - 24, _speed(0.32, 0.10))
	_tween.tween_property(carrier, "position:y", box.position.y - 10, _speed(0.22, 0.10))
	_tween.tween_callback(_guest_taste.bind(index, box.get_center() - Vector2(0, 10), carrier))

func _guest_taste(index: int, center: Vector2, carrier: Control) -> void:
	var mouth := _guest_mouth(index)
	var taste := _image(_effects, "TasteDumpling", _art.get("dumpling_cooked"), Rect2(center - Vector2(11, 8), Vector2(22, 16)))
	carrier.get_node("Food0").hide()
	var sticks := _image(_effects, "TastingChopsticks", _art.get("chopsticks"), Rect2(center - Vector2(4, 16), Vector2(61, 23)))
	sticks.pivot_offset = Vector2(8, 15)
	sticks.rotation_degrees = -32.0
	_motion()
	if _dip_done(index):
		var dip := _seat_dip(index).get_center()
		_tween.tween_property(taste, "position", dip - Vector2(11, 8), _speed(0.26, 0.10))
		_tween.parallel().tween_property(sticks, "position", dip - Vector2(4, 16), _speed(0.26, 0.10))
		_tween.tween_callback(func() -> void: taste.modulate = Color("e8b18d"))
		_tween.tween_interval(_speed(0.10, 0.06))
	_tween.tween_property(taste, "position", mouth - Vector2(11, 8), _speed(0.34, 0.13))
	_tween.parallel().tween_property(sticks, "position", mouth - Vector2(4, 16), _speed(0.34, 0.13))
	_tween.parallel().tween_property(sticks, "rotation_degrees", -49.0, _speed(0.34, 0.13))
	_tween.tween_callback(taste.hide)
	_tween.tween_callback(sticks.hide)
	_tween.tween_callback(_guest_smile.bind(index))

func _guest_smile(index: int) -> void:
	var head := _heads[index]
	var mouth := _guest_mouth(index)
	var rest := head.position
	var chew := Node2D.new()
	chew.name = "Chewing%d" % index
	chew.position = mouth
	_effects.add_child(chew)
	for direction in [-1, 1]:
		for mark in 2:
			var accent := Line2D.new()
			accent.width = 2.4
			accent.antialiased = true
			accent.default_color = Color("f7b689")
			accent.points = PackedVector2Array([Vector2(direction * (20 + mark * 5), -5.0 - mark), Vector2(direction * (23 + mark * 5), -11.0 - mark)])
			chew.add_child(accent)
	chew.modulate.a = 0.0
	var joy := _layer(_effects, "GuestDelight%d" % index, Rect2(mouth - Vector2(54.0, 110.0), Vector2(108, 46)))
	var tail := Polygon2D.new()
	tail.color = Color("fff3cf")
	tail.polygon = PackedVector2Array([Vector2(44, 28), Vector2(63, 28), Vector2(53, 43)])
	joy.add_child(tail)
	var card := _panel(joy, "GuestReply", Rect2(0, 0, 108, 36), Color("fff3cf"), Color("d9a45d"), 15, 2)
	var replies := ["真香！", "够味！", "好吃！"]
	_label(card, "Words", Rect2(9, 1, 90, 32), replies[index], 18)
	for pos in [Vector2(-5, 35), Vector2(103, 44), Vector2(109, 3)]:
		var star := Polygon2D.new()
		star.position = pos
		star.color = Color("ffd87b")
		star.polygon = PackedVector2Array([Vector2(0, -8), Vector2(2, -2), Vector2(7, 0), Vector2(2, 2), Vector2(0, 8), Vector2(-2, 2), Vector2(-7, 0), Vector2(-2, -2)])
		joy.add_child(star)
	joy.modulate.a = 0.0
	_note("%s尝了一口，嚼了嚼。" % _orders[index].name)
	_motion()
	_tween.tween_property(chew, "modulate:a", 0.9, _speed(0.13, 0.06))
	if not _reduced:
		_tween.parallel().tween_property(head, "scale", Vector2(1.03, 0.985), 0.13)
		_tween.tween_property(head, "scale", Vector2(0.985, 1.035), 0.16)
		_tween.parallel().tween_property(head, "position:y", rest.y - 3.2, 0.16)
		_tween.tween_property(head, "scale", Vector2.ONE, 0.16)
		_tween.parallel().tween_property(head, "position", rest, 0.16)
	_tween.parallel().tween_property(chew, "modulate:a", 0.0, _speed(0.14, 0.08))
	_tween.tween_callback(_note.bind("%s吃得直点头。" % _orders[index].name))
	_tween.tween_property(joy, "modulate:a", 1.0, _speed(0.15, 0.10))
	if not _reduced:
		var nod := -1.0 if index == 0 else 1.0
		_tween.parallel().tween_property(head, "rotation_degrees", 8.0 * nod, 0.15)
		_tween.parallel().tween_property(head, "position:y", rest.y - 7.0, 0.15)
		_tween.tween_property(head, "rotation_degrees", -3.5 * nod, 0.19)
		_tween.parallel().tween_property(head, "position:y", rest.y - 2.0, 0.19)
		_tween.tween_property(head, "rotation_degrees", 0.0, 0.16)
		_tween.parallel().tween_property(head, "position", rest, 0.16)
	_tween.tween_interval(_speed(0.22, 0.28))
	_tween.tween_property(joy, "modulate:a", 0.0, 0.15)
	_tween.tween_callback(_finish_serving.bind(index))

func _finish_serving(index: int) -> void:
	_served[index] = true
	_busy = false
	_reaction_guest = -1
	_serve_seat = -1
	cue_requested.emit("correct")
	if _finish_level_if_ready():
		return
	if _served.count(true) == _orders.size():
		_render("饺子都上桌了。还有没配好的蘸碟，点餐位旁的蘸料。")
	elif _phase == Phase.COOKING:
		_render("%s尝到饺子了。接着帮爸爸看第二锅，%s。" % [_orders[index].name, _heat_label()])
	else:
		_render("%s的这份已经上桌。接着给还没领到的人分。" % _orders[index].name)

func _finish_level_if_ready() -> bool:
	if _phase != Phase.SERVING or _served.count(true) != _orders.size():
		return false
	for index in _orders.size():
		if not _dip_done(index):
			return false
	_phase = Phase.DONE
	_render("三份都送到了。照包装煮透，出锅用干净盘。")
	_motion()
	_tween.tween_interval(_speed(0.68, 0.24))
	_tween.tween_callback(_complete)
	return true

func _process(delta: float) -> void:
	if _paused or _hidden or _leaving:
		return
	if _phase == Phase.INTRO:
		_update_intro(delta)
		return
	if _phase == Phase.DONE:
		return
	_elapsed += delta
	_visual_time += delta
	_idle_heads()
	if _phase != Phase.COOKING:
		return
	if _heat in [Heat.HEATING, Heat.COOLING]:
		_step_time += delta
	elif _heat == Heat.TIMING:
		_clocks[_batch] = minf(_duration("cook_seconds", 12.0), _clocks[_batch] + delta * TIME_RATE)
		_update_hud()
	_update_pot_view()
	if _busy:
		return
	if _heat == Heat.HEATING and _step_time >= _duration("first_boil", 4.5):
		_heat = Heat.FIRST_BOIL
		_pot_prompt("水重新滚起来了，把凉水递给爸爸。")
	elif _heat == Heat.COOLING and _step_time >= _duration("reboil", 3.5):
		_heat = Heat.TIMER_READY
		var notice := "饺子浮起来了，但还没煮够。水再滚了，按包装开始计时。"
		if _batch == 0:
			notice = "奶奶：浮起来了，能吃了吗？\n爸爸：再滚开了，按包装计时。"
		_pot_prompt(notice)
	elif _heat == Heat.TIMING and _clocks[_batch] >= _duration("cook_seconds", 12.0):
		_heat = Heat.READY
		_pot_prompt("这锅按包装煮够了。拿一个还没用过的干净盘到出锅位。")
		cue_requested.emit("correct")

func _update_intro(delta: float) -> void:
	_intro_time += delta
	var duration := float(_rules.get("intro", {}).get("duration", 5.0))
	if is_instance_valid(_video) and _video.stream_position > 0.04:
		_video.show()
		_intro_caption(_video.stream_position)
	else:
		_intro_caption(_intro_time)
	if _intro_time >= duration + (1.5 if is_instance_valid(_video) else 0.0):
		_end_intro()

func _pot_prompt(message: String) -> void:
	var saved := _dip_seat >= 0
	_dip_seat = -1
	_step_time = 0.0
	_render(message + (" 蘸碟留在原位。" if saved else ""))

func _update_pot_view() -> void:
	if not is_instance_valid(_water):
		return
	var strength := 0.0
	match _heat:
		Heat.LOADING, Heat.STIR: strength = 0.20
		Heat.HEATING: strength = lerpf(0.23, 0.87, smoothstep(0.0, _duration("first_boil", 4.5), _step_time))
		Heat.FIRST_BOIL, Heat.TIMER_READY, Heat.TIMING: strength = 0.98
		Heat.COOLING: strength = lerpf(0.09, 0.64, smoothstep(0.0, _duration("reboil", 3.5), _step_time))
		Heat.READY: strength = 0.65
		Heat.PLATING: strength = 0.34
	_water.strength = strength
	_water.clock = 0.5 if _reduced else _visual_time
	_water.queue_redraw()
	_update_boil_audio(strength)
	if _heat == Heat.PLATING or (_busy and _heat == Heat.STIR and _effects.has_node("StirringSpoon")):
		return
	for index in _pot_food.size():
		var food := _pot_food[index]
		var at := _pot_piece(index, _heat != Heat.STIR)
		if _heat >= Heat.TIMER_READY:
			at.y -= 9.0
		if not _reduced:
			var phase := _visual_time * 5.2 + index * 1.7
			at += Vector2(cos(phase * 0.65) * 2.7, sin(phase) * 4.0) * strength
			food.rotation_degrees = sin(phase * 0.8) * strength * 7.5
		food.position = at

func _setup_boil_audio() -> void:
	var path := str(_skin.get("boil_audio", ""))
	if bool(_entry.get("muted", false)) or path.is_empty() or not ResourceLoader.exists(path):
		return
	var sound := load(path) as AudioStreamOggVorbis
	if sound == null:
		return
	var loop := sound.duplicate() as AudioStreamOggVorbis
	loop.loop = true
	_boil_audio = AudioStreamPlayer.new()
	_boil_audio.name = "PotBoilAudio"
	_boil_audio.stream = loop
	_boil_audio.bus = JourneyAudio.FX
	_boil_audio.playback_type = JourneyAudio.playback_type()
	_boil_audio.volume_db = -72.0
	add_child(_boil_audio)

func _update_boil_audio(strength: float) -> void:
	if not is_instance_valid(_boil_audio) or _paused or _hidden or _leaving:
		return
	var target := smoothstep(0.20, 0.91, strength) * 0.88
	var rise := 1.0 - exp(-get_process_delta_time() * 12.0)
	_boil_gain = lerpf(_boil_gain, target, rise)
	if target <= 0.001 and _boil_gain < 0.007:
		_stop_boil_audio()
		return
	_boil_audio.volume_db = linear_to_db(maxf(0.00025, _boil_gain))
	if not _boil_audio.playing:
		_boil_audio.play()

func _stop_boil_audio() -> void:
	_boil_gain = 0.0
	if is_instance_valid(_boil_audio):
		_boil_audio.stop()
		_boil_audio.stream_paused = false

func _idle_heads() -> void:
	if _reduced:
		return
	if is_instance_valid(_father):
		_father.rotation_degrees = sin(_visual_time * 1.7) * 0.9
	for index in _heads.size():
		if index != _reaction_guest:
			_heads[index].rotation_degrees = sin(_visual_time * (2.2 + index * 0.08) + index * 0.83) * 1.8

func _input(event: InputEvent) -> void:
	var is_left: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	if not (is_left or event is InputEventMouseMotion) or not is_instance_valid(_design):
		return
	if _paused or _hidden or _busy or _package_open or _dip_seat >= 0 or _leaving or _phase not in [Phase.PREP, Phase.COOKING, Phase.SERVING]:
		_reset_drag()
		_stir_swipe = false
		return
	var point: Vector2 = _design.get_global_transform_with_canvas().affine_inverse() * event.position
	if event is InputEventMouseMotion:
		if not _drag.is_empty() and (is_instance_valid(_drag_ghost) or _pointer_origin.distance_to(point) > 8.0):
			if not is_instance_valid(_drag_ghost):
				_show_drag()
			_drag_ghost.position = point - _drag_offset
			get_viewport().set_input_as_handled()
		return
	if is_left and event.pressed:
		_reset_drag()
		_pointer_origin = point
		_drag = _drag_item_at(point)
		_stir_swipe = _phase == Phase.COOKING and _heat == Heat.STIR and _surface().grow(15).has_point(point)
		return
	var moved := _pointer_origin.distance_to(point) > 14.0
	if not _drag.is_empty() and (moved or is_instance_valid(_drag_ghost)):
		var id := _drag
		var start := point - (_pointer_origin - _prop_box(id).position)
		_reset_drag()
		get_viewport().set_input_as_handled()
		_drop_drag.call_deferred(id, point, start)
	elif moved and _stir_swipe and _surface().grow(28).has_point(point):
		_stir.call_deferred()
		get_viewport().set_input_as_handled()
	_reset_drag()
	_stir_swipe = false

func _drag_item_at(point: Vector2) -> String:
	if _phase == Phase.PREP:
		for id: String in _choice_rects:
			if _choice_rects[id].has_point(point):
				return id
		return ""
	if _phase == Phase.COOKING and _bounds("water_bowl").has_point(point):
		return "water_bowl"
	if _plated[0]:
		for index in _stock.size():
			var id := "plate_%d" % index
			if _stock[index] > 0 and _stock[index] == _plate_load[index] and _bounds(id).has_point(point):
				return id
	return ""

func _show_drag() -> void:
	var source := _prop_box(_drag)
	var inset := Rect2(Vector2.ZERO, source.size)
	var art := "plate" if _drag.begins_with("plate_") else _drag
	if _phase == Phase.PREP:
		_mark_drag_target(_bounds(_drag))
		if _drag == "water_bowl":
			_mark_drag_target(_bounds("father"))
	elif _drag == "water_bowl":
		_mark_drag_target(_bounds("father"))
	else:
		var count := _stock[_drag.get_slice("_", 1).to_int()]
		for index in _orders.size():
			if not _served[index] and _portions[index].is_empty() and count == int(_orders[index].count):
				_mark_drag_target(_guest_bounds(index))
	_drag_ghost = _layer(_drag_layer, "HeldProp", source)
	_drag_offset = _pointer_origin - source.position
	_image(_drag_ghost, "Dish", _art.get(art), inset)
	if _drag == "raw_tray":
		_draw_food_row(_drag_ghost, "Food", inset, int(_batches[0]) + int(_batches[1]), "dumpling_raw", 30.0)
	elif _phase != Phase.PREP and _drag.begins_with("plate_"):
		_draw_food_row(_drag_ghost, "Food", inset, _stock[_drag.get_slice("_", 1).to_int()], "dumpling_cooked", 23.0)
	_mask_drag_source()
	cue_requested.emit("pickup")

func _mark_drag_target(box: Rect2) -> void:
	_panel(_drag_layer, "DropGlow", box.grow(3), Color("ffdc8c42"), Color("ffe69b"), 19, 3)

func _mask_drag_source() -> void:
	_drag_sources.clear()
	var plate := _drag.get_slice("_", 1)
	for item: Control in _props.get_children():
		var name := str(item.name)
		var is_source := false
		match _drag:
			"water_bowl": is_source = name == "WaterBowlArt"
			"raw_tray": is_source = name == "RawTrayArt" or name.begins_with("RawDumpling")
			_: is_source = name == "CleanPlate" + plate or name.begins_with("Cooked%s_" % plate)
		if is_source:
			_drag_sources.append(item)
			item.hide()

func _reset_drag() -> void:
	_drag = ""
	_drag_ghost = null
	if is_instance_valid(_drag_layer):
		_clear(_drag_layer)
	for item in _drag_sources:
		if is_instance_valid(item):
			item.show()
	_drag_sources.clear()

func _drop_drag(id: String, point: Vector2, start: Vector2) -> void:
	if _phase == Phase.PREP:
		_selected = id
		if id == "water_bowl" and _bounds("father").has_point(point):
			_place_prep(id, start)
			return
		for target: String in PREP_IDS:
			if not _placed.has(target) and _bounds(target).has_point(point):
				_place_prep(target, start)
				return
		_render("把%s拖到%s。" % [PREP_LABELS[id], _placement_label(id)])
	elif id == "water_bowl":
		if _bounds("father").has_point(point):
			_pour_cold(start)
		else:
			_render("把凉水碗拖到爸爸手边。")
	else:
		for index in _orders.size():
			if _guest_bounds(index).has_point(point) or (index < _serve_rects.size() and _serve_rects[index].has_point(point)):
				_select_service(index, id.get_slice("_", 1).to_int(), start)
				return
		_render("把熟饺子端到家人的餐位。")

func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(_pause) and event.is_action_pressed(&"ui_cancel"):
		_set_pause(not _paused)
		get_viewport().set_input_as_handled()

func _set_pause(on: bool) -> void:
	_paused = on
	_pause.visible = on
	if on:
		_reset_drag()
		_pause.get_node("PauseCard/Resume").grab_focus()
	_sync_pause()

func _sync_pause() -> void:
	var frozen := _paused or _hidden
	if is_instance_valid(_video) and _video.paused != frozen:
		_video.paused = frozen
	if is_instance_valid(_boil_audio):
		_boil_audio.stream_paused = frozen
	if _tween == null or not _tween.is_valid():
		_tween_paused = false
	elif frozen and _tween.is_running():
		_tween.pause()
		_tween_paused = true
	elif not frozen and _tween_paused:
		_tween.play()
		_tween_paused = false

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_hidden = true
			_reset_drag()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_hidden = false
		_:
			return
	_sync_pause()

func _complete() -> void:
	_leaving = true
	_stop_boil_audio()
	finished.emit(true, _elapsed)

func _leave() -> void:
	if _leaving:
		return
	_leaving = true
	_reset_drag()
	_kill_motion()
	_stop_intro()
	_stop_boil_audio()
	exited.emit()

func result_detail() -> Dictionary:
	return {
		"title": "饺子煮好了",
		"summary": str(_rules.get("summary", "照包装把饺子煮透，出锅用干净盘。")),
		"sources": _rules.get("sources", []),
		"safe_art": _art.get("background"),
		"reduced_motion": _reduced,
	}

func _usable(phase: Phase) -> bool:
	return _phase == phase and not _busy and not _paused and not _leaving and _dip_seat < 0

func _duration(key: String, fallback: float) -> float:
	return maxf(0.05, float(_timing.get(key, fallback)))

func _speed(duration: float, short := 0.045) -> float:
	return short if _reduced else duration

func _motion() -> void:
	_tween_paused = false
	_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _kill_motion() -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	_tween_paused = false

func _bounds(id: String) -> Rect2:
	return _rect(_skin.get("rects", {}).get(id, PROP_RECTS[id]))

func _surface() -> Rect2:
	return _rect(_skin.get("pot_surface_rect", [184, 365, 207, 80]))

func _prop_box(id: String) -> Rect2:
	var box := _bounds(id)
	if _phase == Phase.PREP and not _placed.has(id):
		box.position += PREP_SOURCE_OFFSETS[id]
	return box

func _pot_piece(index: int, spaced: bool) -> Vector2:
	var water := _surface()
	var count := maxi(1, int(_batches[_batch]))
	var columns := ceili(float(count) / 2.0)
	var row := floori(float(index) / columns)
	var columns_in_row := mini(columns, count - row * columns)
	var step := minf(water.size.x * 0.23, water.size.x * 0.78 / maxi(1, columns - 1))
	var center_column := float(index % columns) - (float(columns_in_row) - 1.0) * 0.5
	var offset := Vector2(center_column * step, (float(row) - 0.5) * water.size.y * 0.40)
	offset.y += cos(index * 2.26) * water.size.y * 0.06
	return water.get_center() + offset * (1.0 if spaced else 0.61) - POT_DUMPLING_SIZE * 0.5

func _seat_plate(index: int) -> Rect2:
	return Rect2(50 + index * 188, 812, 100, 50)

func _seat_dip(index: int) -> Rect2:
	return Rect2(132 + index * 176, 818, 56, 37)

func _guest_bounds(index: int) -> Rect2:
	var frames: Array = _skin.get("guest_rects", [])
	return _rect(frames[index]) if index < frames.size() else Rect2(30 + index * 185, 697, 146, 174)

func _guest_mouth(index: int) -> Vector2:
	var mouths: Array = _skin.get("guest_mouths", [])
	if index < mouths.size():
		return Vector2(float(mouths[index][0]), float(mouths[index][1]))
	return Vector2(102 + index * 187, 770)

func _message(text: String) -> void:
	var frame := _panel(_actions, "KitchenTip", Rect2(13, 949, 369, 62), PAPER, GOLD, 15)
	_panel(frame, "Marker", Rect2(10, 12, 5, 38), RED, Color.TRANSPARENT, 3, 0)
	_tip = _label(frame, "Message", Rect2(23, 3, 333, 56), text, 18, true)
	_tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT

func _note(text: String) -> void:
	if is_instance_valid(_tip):
		_tip.text = text

func _texture(path: String) -> Texture2D:
	return load(path) as Texture2D if not path.is_empty() and ResourceLoader.exists(path, "Texture2D") else null

func _rect(values: Array) -> Rect2:
	return Rect2(float(values[0]), float(values[1]), float(values[2]), float(values[3]))

func _clear(parent: Control) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()

func _place(parent: Control, child: Control, box: Rect2) -> void:
	child.position = box.position
	child.size = box.size
	parent.add_child(child)

func _layer(parent: Control, id: String, box := Rect2(Vector2.ZERO, SIZE)) -> Control:
	var node := Control.new()
	node.name = id
	node.mouse_filter = MOUSE_FILTER_IGNORE
	_place(parent, node, box)
	return node

func _image(parent: Control, id: String, art: Texture2D, box: Rect2, stretch := TextureRect.STRETCH_KEEP_ASPECT_CENTERED) -> TextureRect:
	var picture := Chrome.image(parent, art, box, stretch)
	picture.name = id
	return picture

func _style(fill: Color, border: Color, radius: int, thickness := 2) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(thickness)
	style.set_corner_radius_all(radius)
	return style

func _panel(parent: Control, id: String, box: Rect2, fill: Color, border: Color, radius: int, thickness := 2) -> Panel:
	var panel := Panel.new()
	panel.name = id
	panel.mouse_filter = MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _style(fill, border, radius, thickness))
	_place(parent, panel, box)
	return panel

func _label(parent: Control, id: String, box: Rect2, text: String, pixels: int, wrap := false, ink := INK) -> Label:
	var label := Label.new()
	label.name = id
	label.text = text
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", ink)
	_place(parent, label, box)
	return label

func _button(parent: Control, id: String, box: Rect2, text: String, fill := RED, radius := 14, font := 23) -> Button:
	var button := Button.new()
	button.name = id
	button.text = text
	button.accessibility_name = text
	button.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", font)
	var ink := INK if fill.get_luminance() > 0.3 else PAPER
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var color := fill
		var border := GOLD
		match state:
			"hover": color = fill.lightened(0.14)
			"pressed": color = fill.darkened(0.13)
			"focus":
				color = Color.TRANSPARENT
				border = Color("ffdf85")
			"disabled": color = Color("83746b")
		button.add_theme_stylebox_override(state, _style(color, border, radius))
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_disabled_color"]:
		button.add_theme_color_override(state, ink)
	_place(parent, button, box)
	return button

func _icon_button(parent: Control, id: String, box: Rect2, text: String, key: String, ink: Color, vertical := true) -> Button:
	var button := _button(parent, id, box, text, PAPER, 17, 18)
	var art: Texture2D = _art.get(key)
	if art == null:
		return button
	button.text = ""
	var icon := Rect2((box.size.x - 52) * 0.5, 2, 52, box.size.y - 24) if vertical else Rect2(4, 3, 38, box.size.y - 6)
	var caption := Rect2(3, box.size.y - 23, box.size.x - 6, 22) if vertical else Rect2(40, 0, box.size.x - 44, box.size.y)
	_image(button, "Pictogram", art, icon)
	_label(button, "Caption", caption, text, 17, false, ink)
	return button

func _suggest_action(button: Button) -> void:
	button.add_theme_stylebox_override("normal", _style(Color("ffe3a8"), Color("ab541f"), 17, 3))
	button.add_theme_stylebox_override("hover", _style(Color("fff0c2"), Color("ab541f"), 17, 3))

func _meter(parent: Control, box: Rect2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = "Progress"
	bar.mouse_filter = MOUSE_FILTER_IGNORE
	bar.show_percentage = false
	bar.max_value = 100.0
	bar.add_theme_stylebox_override("background", _style(Color("102e23"), Color.TRANSPARENT, 6, 0))
	bar.add_theme_stylebox_override("fill", _style(Color("ffcb72"), Color.TRANSPARENT, 6, 0))
	_place(parent, bar, box)
	return bar

func _prop_button(id: String, box: Rect2, text: String, action: Callable, selected := false) -> void:
	var button := _button(_actions, id, box, "", Color.TRANSPARENT, 11)
	button.accessibility_name = text
	button.pressed.connect(action, CONNECT_DEFERRED)
	button.add_theme_stylebox_override("normal", _style(Color.TRANSPARENT, Color("ffe8a8") if selected else Color.TRANSPARENT, 11))
	button.add_theme_stylebox_override("hover", _style(Color("ffffff21"), Color("ffe8a8"), 11))
	button.add_theme_stylebox_override("pressed", _style(Color("ffffff38"), Color("ffe8a8"), 11))
	var label_box := Rect2(0, box.size.y - 19, box.size.x, 23)
	var tag := _panel(button, "Tag", label_box, TAG, Color.TRANSPARENT, 8, 0)
	_label(tag, "Caption", Rect2(Vector2.ZERO, label_box.size), text, 15, false, PAPER)

func _drop_button(id: String, box: Rect2, text: String, action: Callable, selected: bool) -> void:
	var button := _button(_actions, id, box, "", Color.TRANSPARENT, 11)
	button.accessibility_name = text
	button.pressed.connect(action, CONNECT_DEFERRED)
	var fill := Color("ffe19cdd") if selected else Color("392b22af")
	var edge := Color("ffebba") if selected else Color("d4ab7a")
	button.add_theme_stylebox_override("normal", _style(fill, edge, 11))
	button.add_theme_stylebox_override("hover", _style(fill.lightened(0.16), edge, 11))
	button.add_theme_stylebox_override("pressed", _style(fill.lightened(0.25), edge, 11))
	_label(button, "Caption", Rect2(Vector2.ZERO, box.size), text, 16, false, INK if selected else PAPER)

func _tag_rect(box: Rect2) -> Rect2:
	var width := maxf(106.0, box.size.x)
	return Rect2(box.position + Vector2((box.size.x - width) * 0.5, box.size.y - 18), Vector2(width, 22))
