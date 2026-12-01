extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const Model = preload("res://scripts/scene_actions_rules.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const StoryClip = preload("res://scripts/safety_choices_clip.gd")
const STORY_CLIP_SCENE := preload("res://scenes/safety_choices_clip.tscn")
const RULES_PATH := "res://data/scene_actions.json"
const SKIN_PATH := "res://data/scene_actions_skin.json"
const UI_PATH := "res://assets/find_three/ui/"
const INSPECTION_PETAL := "res://assets/hunt_runner/shared/ui/petal.webp"
const DESIGN := Vector2(576, 1024)
const CREAM := Color("fff8e9")
const INK := Color("263f33")
const NO_POINTER := -2
const SKIP_RECT := Rect2(407, 780, 145, 66)
const PLAY_INTRO_RECT := Rect2(123, 478, 330, 74)

static var _workbench_intro_sound_started := false

var _entry: Dictionary = {}
var _rules: Dictionary = {}
var _skin: Dictionary = {}
var _run: Model
var _background: TextureRect
var _design: Control
var _board: Control
var _item_layer: Control
var _header: Panel
var _brief: Panel
var _footer: Panel
var _progress: Label
var _countdown_label: Label
var _countdown_bar: ProgressBar
var _countdown_fill: StyleBoxFlat
var _notice: Label
var _finish_button: Button
var _simulation_feedback: Control
var _simulation_message: Label
var _simulation_time: Label
var _simulation_bar: ProgressBar
var _guided_dot: Control
var _dot_phase := 0.0
var _pause: Control
var _pause_trigger: Button
var _resume: Button
var _intro_layer: Control
var _intro_tween: Tween
var _intro_video: VideoStreamPlayer
var _intro_audio: AudioStreamPlayer
var _intro_play_button: Button
var _intro_clip: StoryClip
var _next_intro_caption := 0
var _story: Dictionary = {}
var _separate_story_controls := false
var _story_beat := ""
var _story_panel: Panel
var _story_caption: Label
var _story_actions: Array[Button] = []
var _story_audio: AudioStreamPlayer
var _story_motion: VideoStreamPlayer
var _inspection_enabled := false
var _inspection_tabs := false
var _photo_inspection := false
var _auto_inspection := false
var _matte_inspection := false
var _auto_inspection_feedback := ""
var _inspection_links: Dictionary = {}
var _pending_inspection_moves: Array[String] = []
var _inspection_id := ""
var _inspection_card: Panel
var _inspection_background_before: Texture2D
var _inspection_question: Label
var _inspection_lives: Control
var _inspection_petals: Array[TextureRect] = []
var _wrong_choice_limit := 0
var _wrong_choices_left := 0
var _inspection_failure_reason := ""
var _inspection_feedback: Label
var _inspection_options: Array[Button] = []
var _inspection_next: Button
var _inspection_steps_done: Dictionary = {}
var _inspection_answered: Dictionary = {}
var _panel_pointer := NO_POINTER
var _panel_press: Button
var _action_item := ""
var _action_buttons: Array[Button] = []
var _active_tween: Tween
var _subjects: Dictionary = {}
var _pictures: Dictionary = {}
var _targets: Dictionary = {}
var _zone_lids: Dictionary = {}
var _textures: Dictionary = {}
var _elapsed := 0.0
var _time_limit := 0.0
var _timed_out := false
var _terminal := false
var _paused := false
var _hidden := false
var _reduce_motion := false
var _guided := false
var _editing_layout := false
var _pending := ""
var _selected := ""
var _dragged := ""
var _drag_origin := Vector2.ZERO
var _drag_start := Vector2.ZERO
var _moved := false
var _pointer := NO_POINTER

func configure(entry: Dictionary) -> void:
	_entry = entry.duplicate(true)

func _ready() -> void:
	var id := str(_entry.get("id", ""))
	var content_path := str(_entry.get("content_path", RULES_PATH))
	var skin_path := str(_entry.get("skin_path", SKIN_PATH))
	_rules = Catalog.read_json(content_path).get("levels", {}).get(id, {})
	_skin = Catalog.read_json(skin_path).get("levels", {}).get(id, {})
	_story = _rules.get("story", {})
	_separate_story_controls = not _story.is_empty() and bool(_skin.get("story_ui", {}).get("separate_controls", false))
	_run = Model.new(_rules)
	_time_limit = maxf(0.0, float(_rules.get("time_limit_seconds", 0)))
	_inspection_enabled = _run.items.values().any(func(item: Dictionary) -> bool: return item.has("inspection"))
	_inspection_tabs = bool(_rules.get("show_inspection_tabs", false))
	_photo_inspection = bool(_skin.get("photo_inspection", false))
	_auto_inspection = bool(_skin.get("auto_inspection", false))
	_matte_inspection = bool(_skin.get("inspection_matte", false))
	_inspection_links = _rules.get("inspection_links", {})
	_guided = bool(_rules.get("guided", false))
	if not _valid():
		push_error("Invalid scene-actions level data or resource: " + id)
		var back := Button.new()
		back.text = "关卡素材未加载，返回地图"
		add_child(back)
		back.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
		back.pressed.connect(_leave)
		Chrome.action(back)
		set_process(false)
		set_process_input(false)
		return
	_wrong_choice_limit = int(_rules.get("wrong_choice_limit", 0))
	_reduce_motion = bool(_entry.get("reduced_motion", false))
	var contain: bool = not _story.is_empty() or _guided or _inspection_enabled or _skin.get("background_fit") == "contain"
	var stretch := TextureRect.STRETCH_KEEP_ASPECT_CENTERED if contain else TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_background = _image(self, _skin.background, Rect2(), stretch)
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_design = _layer(self)
	_design.name = "Design"
	_design.size = DESIGN
	_build_hud()
	if _separate_story_controls:
		_footer.position = Vector2(26, 902)
		_footer.size = Vector2(524, 83)
		_notice.position = Vector2(16, 3)
		_notice.size = Vector2(492, 77)
	_apply_story_panel_skin(_footer, 0.86 if _separate_story_controls else 1.0)
	if _inspection_enabled:
		_build_inspection_card()
	_build_pause()
	_restart()
	resized.connect(_layout)
	_layout()

func _valid() -> bool:
	if not _asset_exists(_skin.get("background")):
		return false
	if not _story.is_empty():
		return _valid_story() and _skin.has("intro") and _valid_video_intro(_skin.intro)
	if _run.items.is_empty() or not _run.remaining_dependencies_valid():
		return false
	if _run.items.size() != _rules.items.size() or _run.zones.size() != _rules.zones.size():
		return false
	if _guided and (not _run.zones.is_empty() or _skin.has("intro")):
		return false
	if _rules.get("show_action_choices", false) and (_guided or _inspection_enabled or _run.zones.size() > 3):
		return false
	if _inspection_tabs and (_guided or not _inspection_enabled or _run.items.size() > 4):
		return false
	if _photo_inspection and not _inspection_tabs:
		return false
	if (_auto_inspection and not _photo_inspection) or (_matte_inspection and not _auto_inspection):
		return false
	if _skin.has("inspection_hud"):
		var hud: Variant = _skin.inspection_hud
		if not _photo_inspection or not hud is Dictionary:
			return false
		if not _matte_inspection and not _asset_exists(hud.get("panel")):
			return false
		var title_font: Variant = hud.get("title_font", "")
		if not title_font is String or (not title_font.is_empty() and not (title_font.begins_with("res://") and ResourceLoader.exists(title_font, "Font"))):
			return false
	if _skin.has("inspection_card_art") and (not _auto_inspection or not _asset_exists(_skin.inspection_card_art)):
		return false
	if _skin.has("inspection_action_art"):
		var action_art: Variant = _skin.inspection_action_art
		if not _auto_inspection or not action_art is Dictionary:
			return false
		for key in ["choice", "panel", "finish"]:
			if not _asset_exists(action_art.get(key)):
				return false
	if _rules.has("wrong_choice_limit"):
		var limit: Variant = _rules.wrong_choice_limit
		if not _auto_inspection or not (limit is int or limit is float) or not is_finite(float(limit)) or limit < 1 or floorf(limit) != limit:
			return false
		if not _asset_exists(INSPECTION_PETAL):
			return false
	for id: String in _inspection_links:
		var linked: String = _inspection_links[id]
		var visual: Dictionary = _skin.get("items", {}).get(id, {})
		if not _inspection_tabs or _run.items.has(id) or not _run.items.get(linked, {}).has("inspection") or not _has_rect(visual, "rect") or not _asset_exists(visual.get("art")):
			return false
	for name: String in ["header", "recipe", "dialog", "button", "tray"]:
		if not _asset_exists(UI_PATH + name + ".webp"):
			return false
	for zone: Dictionary in _run.zones.values():
		var visual: Dictionary = _skin.get("zones", {}).get(zone.id, {})
		if not _has_rect(visual, "rect") or (visual.has("art") and not _asset_exists(visual.art)):
			return false
		if visual.has("art_rect") and not _has_rect(visual, "art_rect"):
			return false
		if visual.has("lid_art") and (not _asset_exists(visual.lid_art) or not _has_rect(visual, "lid_rect")):
			return false
	var previous: Array = []
	for item: Dictionary in _run.items.values():
		var visual: Dictionary = _skin.get("items", {}).get(item.id, {})
		var mode: String = item.get("mode", "drag")
		if mode not in ["drag", "tap"] or (mode == "drag" and not _run.zones.has(item.get("zone"))):
			return false
		if _rules.get("show_action_choices", false) and (str(item.get("action_prompt", "")).is_empty() or (mode == "tap" and str(item.get("action_label", "")).is_empty())):
			return false
		if _inspection_tabs and (not item.has("inspection") or str(item.get("tab", "")).is_empty()):
			return false
		if not _has_rect(visual, "rect"):
			return false
		if item.has("simulate_minutes") and not _valid_simulation(item, visual):
			return false
		if item.has("inspection"):
			if mode != "tap" or not _valid_inspection(item.inspection) or not Rect2(Vector2.ZERO, DESIGN).encloses(_rect(visual.rect)):
				return false
			if visual.has("art") and not _asset_exists(visual.art):
				return false
			if visual.has("marker") and (not _has_rect(visual, "marker") or not Rect2(Vector2.ZERO, DESIGN).encloses(_rect(visual.marker))):
				return false
			if visual.has("result_background") and not _asset_exists(visual.result_background):
				return false
			var backgrounds: Dictionary = visual.get("step_backgrounds", {})
			var step_count := _inspection_steps(item).size()
			for step: String in backgrounds:
				if not step.is_valid_int() or int(step) < 0 or int(step) >= step_count or not _asset_exists(backgrounds[step]):
					return false
			if visual.has("arrive") and (not _has_rect(visual, "arrive") or not Rect2(Vector2.ZERO, DESIGN).encloses(_rect(visual.arrive))):
				return false
			if visual.has("arrive_after") and (not _inspection_tabs or not visual.has("arrive") or visual.arrive_after == item.id or not _run.items.has(visual.arrive_after)):
				return false
		elif _guided:
			if mode != "tap" or item.get("needs", []) != previous or str(item.get("hint", "")).is_empty():
				return false
			previous = [item.id]
			if not _has_rect(visual, "marker") or not Rect2(Vector2.ZERO, DESIGN).encloses(_rect(visual.marker)):
				return false
			for key: String in ["action_background", "result_background"]:
				if visual.has(key) and not _asset_exists(visual[key]):
					return false
		elif not _asset_exists(visual.get("art")):
			return false
		if visual.has("state_art") and not _asset_exists(visual.state_art):
			return false
		if visual.has("effect") and (not _has_rect(visual.effect, "rect") or not _asset_exists(visual.effect.get("art"))):
			return false
	for decor: Dictionary in _skin.get("decor", []):
		if not _has_rect(decor, "rect") or not _asset_exists(decor.get("art")):
			return false
	if _skin.has("intro"):
		var intro: Dictionary = _skin.intro
		if intro.has("video"):
			return _valid_video_intro(intro)
		if intro.has("timeline"):
			return _valid_intro_timeline(intro)
		return _has_rect(intro, "from") and _has_rect(intro, "to") and _asset_exists(intro.get("art"))
	return true

func _valid_story() -> bool:
	if not _story.has(_rules.get("opening")) or not _skin.get("story") is Dictionary:
		return false
	var chrome: Dictionary = _skin.get("story_ui", {})
	if not chrome.is_empty() and (not _asset_exists(chrome.get("panel")) or not _asset_exists(chrome.get("button"))):
		return false
	var has_ending := false
	for id: String in _story:
		var beat: Dictionary = _story[id]
		var visual: Dictionary = _skin.story.get(id, {})
		if not beat.get("text") is String or beat.text.strip_edges().is_empty() or not _asset_exists(visual.get("art")):
			return false
		if visual.has("audio") and not ResourceLoader.exists(visual.audio, "AudioStream"):
			return false
		if visual.has("motion") and not _valid_video_filename(visual.motion):
			return false
		var actions: Array = beat.get("actions", [])
		if actions.size() > 2:
			return false
		has_ending = has_ending or actions.is_empty()
		for action: Dictionary in actions:
			if not action.get("label") is String or action.label.strip_edges().is_empty() or not _story.has(action.get("next")):
				return false
	return has_ending and not _story[_rules.opening].get("actions", []).is_empty()

func _valid_inspection(value: Variant) -> bool:
	if not value is Dictionary:
		return false
	var steps: Variant = value.get("steps", [value])
	if not steps is Array or steps.is_empty():
		return false
	for step: Variant in steps:
		if not _valid_inspection_step(step, value.has("steps")):
			return false
	return true

func _valid_inspection_step(step: Variant, needs_explanation: bool) -> bool:
	if not step is Dictionary or not step.get("question") is String or step.question.strip_edges().is_empty():
		return false
	var options: Variant = step.get("options")
	if not options is Array or options.size() not in [2, 3]:
		return false
	for option: Variant in options:
		if not option is String or option.strip_edges().is_empty():
			return false
	if needs_explanation:
		for field in ["correct", "wrong"]:
			if not step.get(field) is String or step[field].strip_edges().is_empty():
				return false
	var answer: Variant = step.get("answer")
	if not (answer is int or answer is float):
		return false
	return float(answer) >= 0.0 and float(answer) < float(options.size()) and floorf(float(answer)) == float(answer)

func _valid_simulation(item: Dictionary, visual: Dictionary) -> bool:
	var seconds := float(visual.get("seconds", 0))
	return _guided and item.get("mode") == "tap" and int(item.simulate_minutes) > 0 \
		and is_finite(seconds) and seconds > 0.0 and not str(item.get("acting", "")).is_empty()

func _valid_video_filename(filename: Variant) -> bool:
	return filename is String and filename.get_file() == filename and filename.get_extension() == "ogv"

func _valid_video_intro(intro: Dictionary) -> bool:
	if not _valid_video_filename(intro.video):
		return false
	if intro.has("audio") and (not intro.audio is String or intro.audio.get_file() != intro.audio or intro.audio.get_extension() != "ogg"):
		return false
	if not intro.get("framed", false) is bool or not intro.get("painted_frame", false) is bool:
		return false
	if not intro.get("synopsis", "") is String:
		return false
	if intro.has("poster") and (not intro.poster is String or intro.poster.get_file() != intro.poster or intro.poster.get_extension() != "webp"):
		return false
	var captions: Variant = intro.get("captions", [])
	if not captions is Array or captions.is_empty():
		return false
	var previous := -1.0
	for caption: Variant in captions:
		if not caption is Dictionary or not caption.get("text") is String or caption.text.strip_edges().is_empty():
			return false
		var at: Variant = caption.get("at")
		if not (at is float or at is int) or not is_finite(float(at)) or float(at) < 0.0 or float(at) <= previous:
			return false
		previous = float(at)
	return true

func _valid_intro_timeline(intro: Dictionary) -> bool:
	var actors: Dictionary = intro.get("actors", {})
	var timeline: Array = intro.timeline
	if actors.is_empty() or timeline.is_empty():
		return false
	for actor: Dictionary in actors.values():
		if not _has_rect(actor, "rect") or not _asset_exists(actor.get("art")):
			return false
	for beat: Dictionary in timeline:
		if float(beat.get("seconds", 0.0)) <= 0.0:
			return false
		var moves: Dictionary = beat.get("moves", {})
		for id: String in moves:
			if not actors.has(id) or not _has_rect(moves[id], "to"):
				return false
	return true

func _asset_exists(path: Variant) -> bool:
	return path is String and path.begins_with("res://") and ResourceLoader.exists(path, "Texture2D")

func _has_rect(config: Dictionary, key: String) -> bool:
	var rect: Variant = config.get(key)
	return rect is Array and rect.size() == 4 and float(rect[2]) > 0 and float(rect[3]) > 0

func _layout() -> void:
	var ratio := minf(size.x / DESIGN.x, size.y / DESIGN.y)
	_design.position = (size - DESIGN * ratio) * 0.5
	_design.scale = Vector2(ratio, ratio)

func _build_hud() -> void:
	var header_box := Rect2(32, 14, 512, 60) if _photo_inspection else Rect2(16, 14, 544, 72)
	var title_row_height := header_box.size.y
	if _wrong_choice_limit > 0:
		header_box.size.y = 110.0
	var hud: Dictionary = _skin.get("inspection_hud", {})
	var has_header_art := hud.has("panel")
	var header_ink := INK if _matte_inspection or has_header_art else CREAM
	if _matte_inspection:
		_header = _scene_panel(_design, header_box, "header")
	elif has_header_art:
		_header = _paper(_design, header_box, hud.panel, 28.0)
	else:
		_header = _paper(_design, header_box, "header", 18.0) if _wrong_choice_limit > 0 else _scene_panel(_design, header_box, "header")
	_header.name = "Header"
	_header.set_meta(&"page_layout_selectable", true)
	var back := _button(_header, Rect2(5, 0, 75, title_row_height), "")
	back.name = "Back"
	Chrome.hud(back, Chrome.BACK, "返回地图")
	back.accessibility_name = "返回地图"
	back.pressed.connect(_leave)
	var title_box := Rect2(78, 0, header_box.size.x - 156, title_row_height)
	var title := _label(_header, title_box, str(_entry.get("title", "安全练习")), 25 if _photo_inspection else 28, header_ink)
	var title_font_path: String = hud.get("title_font", "")
	if not title_font_path.is_empty():
		var title_font := FontVariation.new()
		title_font.base_font = load(title_font_path) as Font
		title_font.fallbacks = [title.get_theme_font("font")]
		title.add_theme_font_override("font", title_font)
		title.add_theme_font_size_override("font_size", 30)
	title.name = "Title"
	title.set_meta(&"page_layout_selectable", true)
	_pause_trigger = _button(_header, Rect2(header_box.size.x - 79, 0, 74, title_row_height), "")
	_pause_trigger.name = "Pause"
	Chrome.hud(_pause_trigger, Chrome.PAUSE, "暂停")
	_pause_trigger.accessibility_name = "暂停"
	_pause_trigger.pressed.connect(_set_pause.bind(true))
	if _wrong_choice_limit > 0:
		_build_inspection_lives(header_ink)
	var brief_box := Rect2(44, 84, 488, 93) if _photo_inspection else Rect2(25, 99, 526, 130)
	if _wrong_choice_limit > 0:
		brief_box.position.y = header_box.end.y + 10.0
	if _time_limit > 0.0:
		brief_box.size.y = 106
	var brief_ink := CREAM if _photo_inspection else INK
	_brief = _scene_panel(_design, brief_box, "recipe")
	_brief.name = "Brief"
	_brief.set_meta(&"page_layout_selectable", true)
	var progress_box := Rect2(20, 3, 448, 29) if _photo_inspection else Rect2(20, 8, 486, 35)
	_progress = _label(_brief, progress_box, "", 19 if _photo_inspection else 21, brief_ink)
	_progress.name = "Count"
	_progress.set_meta(&"page_layout_selectable", true)
	var opening_box := Rect2(18, 28, 452, 60) if _photo_inspection else Rect2(18, 40, 490, 79)
	if _time_limit > 0.0:
		_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_progress.position = Vector2(25, 8)
		opening_box = Rect2(22, 63, brief_box.size.x - 44, brief_box.size.y - 68)
		_build_countdown(brief_box.size.x, brief_ink)
	var opening := _label(_brief, opening_box, _rules.opening, 19 if _photo_inspection or _time_limit > 0.0 else 23, brief_ink, true)
	opening.name = "Opening"
	opening.set_meta(&"page_layout_selectable", true)
	var actions: Dictionary = _skin.get("inspection_action_art", {})
	var compact_footer := _matte_inspection or not actions.is_empty()
	var footer_box := Rect2(28, 884, 520, 120) if _photo_inspection else Rect2(20, 866, 536, 137)
	if compact_footer:
		footer_box = Rect2(44, 864, 488, 140)
	_footer = _scene_panel(_design, footer_box, "tray") if actions.is_empty() else _paper(_design, footer_box, actions.panel, 20.0)
	_footer.name = "Footer"
	_footer.set_meta(&"page_layout_selectable", true)
	var notice_box := Rect2(20, 10, 480, 100) if _photo_inspection else Rect2(28, 10, 480, 113)
	if compact_footer:
		notice_box = Rect2(20, 13, 448, 52)
	_notice = _label(_footer, notice_box, "", 22 if compact_footer else 23, INK if compact_footer else CREAM, true)
	_notice.name = "Notice"
	_notice.set_meta(&"page_layout_selectable", true)
	_notice.set_meta(&"page_layout_dynamic_text", true)
	var finish_box := Rect2(58, 64, 404, 48) if _photo_inspection else Rect2(66, 71, 404, 61)
	if compact_footer:
		finish_box = Rect2(124, 74, 240, 50)
	_finish_button = _button(_footer, finish_box, "完成练习", false, actions.get("finish", ""))
	if compact_footer:
		_finish_button.add_theme_font_size_override("font_size", 24)
	_style_photo_button(_finish_button)
	_finish_button.name = "FinishPractice"
	_finish_button.pressed.connect(_finish)
	_finish_button.hide()
	if not _auto_inspection and (_rules.get("show_action_choices", false) or _inspection_tabs):
		_build_action_choices()
	if _run.items.values().any(func(item: Dictionary) -> bool: return item.has("simulate_minutes")):
		_build_simulation_feedback()

func _build_inspection_lives(ink: Color) -> void:
	_inspection_lives = _layer(_header)
	_inspection_lives.name = "InspectionLives"
	_inspection_lives.size = Vector2(200, 36)
	_inspection_lives.position = Vector2((_header.size.x - _inspection_lives.size.x) * 0.5, 63)
	_inspection_lives.set_meta(&"page_layout_selectable", true)
	var label := _label(_inspection_lives, Rect2(4, 0, 58, 36), "生命", 20, ink)
	label.name = "Caption"
	var pitch := 120.0 / float(_wrong_choice_limit)
	var icon_size := minf(28.0, pitch * 0.78)
	for index in _wrong_choice_limit:
		var x := 67.0 + (float(index) + 0.5) * pitch - icon_size * 0.5
		var petal := _image(_inspection_lives, INSPECTION_PETAL, Rect2(x, (_inspection_lives.size.y - icon_size) * 0.5, icon_size, icon_size))
		petal.name = "Petal%d" % (index + 1)
		_inspection_petals.append(petal)
	_inspection_lives.hide()

func _update_inspection_lives() -> void:
	_inspection_lives.accessibility_name = "剩余生命 %d" % _wrong_choices_left
	for index in _inspection_petals.size():
		_inspection_petals[index].self_modulate = Color.WHITE if index < _wrong_choices_left else Color("777c675e")

func _build_countdown(width: float, ink: Color) -> void:
	_countdown_label = _label(_brief, Rect2(width - 113, 8, 88, 35), "", 23, ink)
	_countdown_label.name = "CountdownSeconds"
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_countdown_bar = ProgressBar.new()
	_countdown_bar.name = "CountdownBar"
	_countdown_bar.accessibility_name = "剩余时间"
	_countdown_bar.show_percentage = false
	_countdown_bar.max_value = _time_limit
	_countdown_bar.step = 0.0
	_countdown_bar.mouse_filter = MOUSE_FILTER_IGNORE
	var track := StyleBoxFlat.new()
	track.bg_color = Color("d8cfb8")
	track.set_corner_radius_all(6)
	_countdown_fill = StyleBoxFlat.new()
	_countdown_fill.set_corner_radius_all(6)
	_countdown_bar.add_theme_stylebox_override("background", track)
	_countdown_bar.add_theme_stylebox_override("fill", _countdown_fill)
	_place(_brief, _countdown_bar, Rect2(25, 48, width - 50, 12))

func _update_countdown() -> void:
	var remaining := maxf(0.0, _time_limit - _elapsed)
	_countdown_bar.value = remaining
	var text := "%d 秒" % ceili(remaining)
	if _countdown_label.text != text:
		_countdown_label.text = text
	var fill := Color("ad442d") if remaining <= 10.0 else Color("4c794d")
	if _countdown_fill.bg_color != fill:
		_countdown_fill.bg_color = fill

func _build_action_choices() -> void:
	var count := _run.items.size() if _inspection_tabs else maxi(1, _run.zones.size())
	for index in count:
		var button := _button(_footer, Rect2(), "")
		button.name = ("InspectionTab%d" if _inspection_tabs else "ActionChoice%d") % index
		button.add_theme_font_size_override("font_size", 20 if _photo_inspection else 22)
		_style_photo_button(button)
		button.pressed.connect(_choose_action.bind(index))
		button.hide()
		_action_buttons.append(button)

func _hide_action_choices() -> void:
	if _action_buttons.is_empty():
		return
	_action_item = ""
	for button in _action_buttons:
		button.hide()
	_notice.position = Vector2(20 if _photo_inspection else 28, 10)
	_notice.size = Vector2(480, 100 if _photo_inspection else 113)
	_notice.add_theme_font_size_override("font_size", 23)

func _show_action_feedback(message: String) -> void:
	if _action_buttons.is_empty():
		_show_notice(message)
		return
	_hide_action_choices()
	if _inspection_tabs:
		if _photo_inspection:
			for id: String in _run.items:
				var marker := _subjects[id].get_node("InspectionCheck") as Control
				marker.visible = _run.decision(id, "") == "placed"
		if _run.done():
			_show_notice(message)
			return
		var tabs: Array = _run.items.values().map(func(item: Dictionary) -> String:
			return str(item.tab) + (" 已查" if not _photo_inspection and _run.completed.has(item.id) else ""))
		var cue := "点画面或下方按钮开始。" if _photo_inspection else "点场景中的人或物，也可以点下方标签。"
		_render_action_buttons(tabs, cue if message.is_empty() else message)
		for index in tabs.size():
			var id: String = _run.items.keys()[index]
			var button := _action_buttons[index]
			button.disabled = _run.completed.has(id)
			if _photo_inspection:
				button.modulate.a = 0.7 if _run.decision(id, "") == "blocked" else 1.0
		return
	for id: String in _run.items:
		var item: Dictionary = _run.items[id]
		if _run.decision(id, item.get("zone", "")) != "placed":
			continue
		_action_item = id
		var choices: Array = [item.action_label] if item.get("mode", "drag") == "tap" else _run.zones.values().map(func(zone: Dictionary) -> String: return zone.label)
		_render_action_buttons(choices, item.action_prompt if message.is_empty() else "%s\n%s" % [message, item.action_prompt])
		return
	_show_notice(message)

func _render_action_buttons(choices: Array, message: String) -> void:
	_notice.position = Vector2(16, 2) if _photo_inspection else Vector2(24, 4)
	_notice.size = Vector2(488, 60 if _photo_inspection else 66)
	_notice.add_theme_font_size_override("font_size", 19 if _photo_inspection else 21)
	_show_notice(message)
	var width := (492.0 - (choices.size() - 1) * 6.0) / choices.size()
	for index in choices.size():
		var button := _action_buttons[index]
		button.text = choices[index]
		button.position = Vector2((14 if _photo_inspection else 22) + index * (width + 6), 63 if _photo_inspection else 73)
		button.size = Vector2(width, 49 if _photo_inspection else 58)
		button.disabled = false
		button.show()

func _choose_action(index: int) -> void:
	if not _can_act():
		return
	if _inspection_tabs:
		var id: String = _run.items.keys()[index]
		if not _run.completed.has(id):
			_open_inspection(id)
		return
	if _action_item.is_empty():
		return
	var item: Dictionary = _run.items[_action_item]
	var destination := "" if item.get("mode", "drag") == "tap" else str(_run.zones.keys()[index])
	_attempt(_action_item, destination)

func _build_simulation_feedback() -> void:
	_simulation_feedback = _layer(_footer)
	_simulation_feedback.name = "SimulationFeedback"
	_simulation_message = _label(_simulation_feedback, Rect2(28, 6, 480, 57), "", 22, CREAM, true)
	_simulation_time = _label(_simulation_feedback, Rect2(28, 62, 480, 29), "", 21, CREAM)
	_simulation_bar = ProgressBar.new()
	_simulation_bar.show_percentage = false
	_simulation_bar.max_value = 1.0
	_simulation_bar.step = 0.001
	_simulation_bar.mouse_filter = MOUSE_FILTER_IGNORE
	var track := StyleBoxFlat.new()
	track.bg_color = Color("243a28")
	track.border_color = Color("e5cb87")
	track.set_border_width_all(1)
	track.set_corner_radius_all(8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("f6d378")
	fill.set_corner_radius_all(8)
	_simulation_bar.add_theme_stylebox_override("background", track)
	_simulation_bar.add_theme_stylebox_override("fill", fill)
	_place(_simulation_feedback, _simulation_bar, Rect2(88, 99, 360, 14))
	_simulation_feedback.hide()

func _build_pause() -> void:
	_pause = preload("res://scripts/pause_dialog.gd").install(self, _set_pause.bind(false), _restart)
	_resume = _pause.get_node("Card/Resume")

func _restart() -> void:
	if is_instance_valid(_story_audio):
		_story_audio.stop()
	_hide_simulation_feedback()
	_pending = ""
	if _active_tween != null and _active_tween.is_valid():
		_active_tween.kill()
	_end_intro()
	_stop_story_motion()
	_close_inspection()
	_auto_inspection_feedback = ""
	_inspection_failure_reason = ""
	_wrong_choices_left = _wrong_choice_limit
	if is_instance_valid(_inspection_lives):
		_inspection_lives.hide()
		_update_inspection_lives()
	_inspection_steps_done.clear()
	_inspection_answered.clear()
	_pending_inspection_moves.clear()
	_cancel_drag()
	_selected = ""
	_elapsed = 0.0
	_timed_out = false
	_run.completed.clear()
	_background.texture = _texture(_skin.background)
	if is_instance_valid(_board):
		_board.hide()
		_design.remove_child(_board)
		_board.queue_free()
	_subjects.clear()
	_pictures.clear()
	_targets.clear()
	_zone_lids.clear()
	_board = _layer(_design)
	_board.name = "Board"
	_design.move_child(_board, 0)
	if not _story.is_empty():
		_build_story()
		_show_story_beat(_rules.opening, false)
		if not _reduce_motion:
			_begin_intro(_skin.intro)
		return
	for decor: Dictionary in _skin.get("decor", []):
		_image(_board, decor.art, _rect(decor.rect))
	for id: String in _run.zones:
		_make_zone(id)
	_item_layer = _layer(_board)
	_item_layer.name = "Items"
	for id: String in _run.items:
		_make_subject(id)
	for id: String in _inspection_links:
		_make_subject(id)
	if not _matte_inspection and not _skin.has("inspection_action_art"):
		_notice.position = Vector2(28, 10)
		_notice.size = Vector2(480, 113)
	_show_action_feedback("")
	_finish_button.hide()
	_update_progress()
	if _time_limit > 0.0:
		_update_countdown()
	if _guided:
		_refresh_guided_subjects()
	if _skin.has("intro") and not _reduce_motion:
		_begin_intro(_skin.intro)
	else:
		_enter_auto_inspection()

func _build_story() -> void:
	_story_panel = _paper(_board, Rect2(20, 750, 536, 254), "tray")
	_story_panel.name = "Story"
	var caption_parent := _story_panel
	var caption_box := Rect2(22, 14, 492, 75)
	if _separate_story_controls:
		_story_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		caption_parent = _paper(_story_panel, Rect2(6, 0, 524, 82), "tray")
		caption_parent.name = "Dialogue"
		caption_box = Rect2(16, 3, 492, 76)
		_apply_story_panel_skin(caption_parent, 0.86)
	else:
		_apply_story_panel_skin(_story_panel)
	_story_caption = _label(caption_parent, caption_box, "", 25, CREAM, true)
	_story_caption.name = "Caption"
	_story_actions.clear()
	for index in 2:
		var box := Rect2(48, 99 + index * 75, 440, 60) if _separate_story_controls else Rect2(38, 98 + index * 69, 460, 61)
		var action := _button(_story_panel, box, "")
		_apply_story_action_skin(action, 0.9 if _separate_story_controls else 1.0)
		action.name = "Action%d" % index
		action.pressed.connect(_choose_story_action.bind(index))
		_story_actions.append(action)
	_story_audio = AudioStreamPlayer.new()
	_story_audio.bus = &"JourneyEffects"
	_board.add_child(_story_audio)

func _apply_story_panel_skin(panel: Panel, opacity := 1.0) -> void:
	var art: String = _skin.get("story_ui", {}).get("panel", "")
	if art.is_empty():
		return
	var style := StyleBoxTexture.new()
	style.texture = _texture(art)
	style.modulate_color.a = opacity
	_tile_story_style(style)
	panel.add_theme_stylebox_override("panel", style)

func _apply_story_action_skin(button: Button, opacity := 1.0) -> void:
	var art: String = _skin.get("story_ui", {}).get("button", "")
	if art.is_empty():
		return
	var texture := _texture(art)
	Chrome.action(button, texture)
	var focus := StyleBoxTexture.new()
	focus.texture = texture
	focus.modulate_color = Color("fff1b63b")
	button.add_theme_stylebox_override("focus", focus)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		var style := button.get_theme_stylebox(state) as StyleBoxTexture
		style.modulate_color.a *= opacity
		_tile_story_style(style)
		style.content_margin_top = 0
		style.content_margin_bottom = 0

func _tile_story_style(style: StyleBoxTexture) -> void:
	# Preserve the original pixels of all four corner tiles.
	for edge in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(edge, 25.0)
	style.axis_stretch_horizontal = StyleBoxTexture.AXIS_STRETCH_MODE_TILE
	style.axis_stretch_vertical = StyleBoxTexture.AXIS_STRETCH_MODE_TILE

func _show_story_beat(id: String, play_motion := true) -> void:
	_stop_story_motion()
	_story_beat = id
	var beat: Dictionary = _story[id]
	var visual: Dictionary = _skin.story[id]
	_background.texture = _texture(visual.art)
	_story_caption.text = beat.text
	var actions: Array = beat.get("actions", [])
	var panel_height := 254.0 if actions.size() == 2 else 186.0
	if _separate_story_controls:
		panel_height = 252.0 if actions.size() == 2 else 177.0
	_story_panel.position.y = 1004.0 - panel_height
	_story_panel.size.y = panel_height
	for index in _story_actions.size():
		var button := _story_actions[index]
		button.visible = index < actions.size() or (index == 0 and actions.is_empty())
		if button.visible:
			button.text = "完成练习" if actions.is_empty() else actions[index].label
			button.accessibility_name = button.text
	_story_audio.stop()
	if visual.has("audio") and not _entry.get("muted", false):
		_story_audio.stream = load(visual.audio)
		_story_audio.play()
	_brief.hide()
	_footer.hide()
	if play_motion:
		_start_story_motion()

func _start_story_motion() -> void:
	var clip: String = _skin.story[_story_beat].get("motion", "")
	if clip.is_empty() or _reduce_motion:
		return
	var path := "res://assets/scene_actions/%s/%s" % [_entry.id, clip]
	if not ResourceLoader.exists(path, "VideoStream"):
		return
	var video := VideoStreamPlayer.new()
	video.name = "StoryMotion"
	video.stream = ResourceLoader.load(path, "VideoStream") as VideoStream
	var texture := video.get_video_texture()
	if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
		video.free()
		return
	video.expand = true
	video.loop = true
	video.volume = 0.0
	video.mouse_filter = MOUSE_FILTER_IGNORE
	var frame := texture.get_size()
	var fitted := frame * minf(DESIGN.x / frame.x, DESIGN.y / frame.y)
	_place(_board, video, Rect2((DESIGN - fitted) * 0.5, fitted))
	_board.move_child(video, 0)
	_story_motion = video
	video.hide()
	video.play()
	video.paused = _paused or _hidden

func _stop_story_motion() -> void:
	if is_instance_valid(_story_motion):
		_story_motion.stop()
		_story_motion.hide()
		_story_motion.queue_free()
		_story_motion = null

func _choose_story_action(index: int) -> void:
	if _terminal or _paused or _hidden or is_instance_valid(_intro_layer):
		return
	var actions: Array = _story[_story_beat].get("actions", [])
	if actions.is_empty():
		_finish()
	elif index < actions.size():
		_show_story_beat(actions[index].next)
		_story_actions[0].grab_focus()

func _make_zone(id: String) -> void:
	var visual: Dictionary = _skin.zones[id]
	var box := _rect(visual.rect)
	var target := _button(_board, box, "", true)
	target.name = "Zone_" + id
	target.accessibility_name = _run.zones[id].label
	target.pressed.connect(func() -> void: _attempt(_selected, id))
	if visual.has("art"):
		var art_box := Rect2(Vector2.ZERO, box.size - Vector2(0, 31))
		if visual.has("art_rect"):
			art_box = _rect(visual.art_rect)
			art_box.position -= box.position
		_image(target, visual.art, art_box)
	if visual.has("lid_art"):
		var lid := _image(_board, visual.lid_art, _rect(visual.lid_rect), TextureRect.STRETCH_SCALE)
		lid.name = "Lid_" + id
		_zone_lids[id] = lid
	var caption := _zone_caption_rect(id, box)
	var chip := _paper(_board, caption, "recipe")
	_label(chip, Rect2(5, 2, caption.size.x - 10, caption.size.y - 4), _run.zones[id].label, int(visual.get("caption_font_size", 22)), INK, true)
	_targets[id] = target

func _make_subject(id: String) -> void:
	var visual: Dictionary = _skin.items[id]
	var action_id: String = _inspection_links.get(id, id)
	var rule: Dictionary = _run.items[action_id]
	var inspection := rule.has("inspection")
	var box := _rect(visual.rect)
	# Layout edits the starting rectangle. Dragging and placement move its child.
	var start := _layer(_item_layer)
	start.name = "Item_" + id
	start.position = box.position
	start.size = box.size
	if _guided or inspection or visual.has("editor_label"):
		start.accessibility_name = visual.get("editor_label", rule.label)
		start.set_meta(&"page_layout_selectable", true)
		start.set_meta(&"page_layout_tint_children", true)
	var item := _button(start, Rect2(Vector2.ZERO, box.size), "", true)
	item.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	item.accessibility_name = str(rule.label if action_id == id else visual.get("editor_label", rule.label)).replace("\n", "，")
	item.pressed.connect(_activate_subject.bind(action_id))
	if _auto_inspection:
		item.mouse_filter = MOUSE_FILTER_IGNORE
		item.focus_mode = FOCUS_NONE
	_subjects[id] = item
	if inspection and not visual.has("art"):
		_make_inspection_check(item, visual)
		return
	if _guided:
		item.name = "Action"
		var marker := Panel.new()
		marker.name = "Marker"
		marker.accessibility_name = "%s提示点" % _run.items[id].label
		marker.set_meta(&"page_layout_selectable", true)
		marker.mouse_filter = MOUSE_FILTER_IGNORE
		var dot := StyleBoxFlat.new()
		dot.bg_color = Color("ffcc54")
		dot.border_color = Color("fff7df")
		dot.set_border_width_all(1)
		dot.set_corner_radius_all(12)
		dot.shadow_color = Color("2e261bcc")
		dot.shadow_size = 2
		marker.add_theme_stylebox_override("panel", dot)
		var marker_box := _rect(visual.marker)
		marker_box.position -= box.position
		_place(item, marker, marker_box)
		return
	var picture := _image(item, visual.art, Rect2(Vector2.ZERO, box.size))
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pictures[id] = picture
	if inspection and action_id == id:
		_make_inspection_check(item, visual)
	if rule.get("mode", "drag") == "drag":
		var outline := Panel.new()
		outline.name = "SelectionOutline"
		outline.mouse_filter = MOUSE_FILTER_IGNORE
		var border := StyleBoxFlat.new()
		border.bg_color = Color.TRANSPARENT
		border.border_color = Color("ffe2a0")
		border.set_border_width_all(3)
		border.set_corner_radius_all(12)
		outline.add_theme_stylebox_override("panel", border)
		item.add_child(outline)
		outline.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		outline.offset_left = -3
		outline.offset_top = -3
		outline.offset_right = 3
		outline.offset_bottom = 3
		outline.hide()
	if visual.get("label", not _inspection_tabs):
		var caption_width := maxf(130, box.size.x)
		var caption := _caption_rect(visual, box, Vector2(caption_width, _caption_height(rule.label, caption_width)))
		caption.position -= box.position
		var chip := _paper(item, caption, "recipe")
		chip.name = "Evidence"
		chip.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_label(chip, Rect2(4, 1, caption.size.x - 8, caption.size.y - 2), str(visual.get("editor_label", rule.label)) if action_id != id else rule.label, int(visual.get("caption_font_size", 22)), INK, true)

func _refresh_guided_subjects() -> void:
	_guided_dot = null
	_dot_phase = 0.0
	for id: String in _subjects:
		var subject: Control = _subjects[id]
		var marker := subject.get_node("Marker") as Control
		marker.modulate.a = 1.0
		var available := _pending.is_empty() and _run.decision(id, "") == "placed"
		subject.get_parent().visible = _editing_layout or available
		subject.visible = _editing_layout or available
		if available:
			_guided_dot = marker
			_show_notice(_run.items[id].hint)

func _pulse_guided_dot(delta: float) -> void:
	if not is_instance_valid(_guided_dot):
		return
	if _reduce_motion or _editing_layout:
		_guided_dot.modulate.a = 1.0
		return
	_dot_phase = fmod(_dot_phase + delta / 1.1, 1.0)
	_guided_dot.modulate.a = 0.7 + 0.3 * cos(TAU * _dot_phase)

func prepare_layout_editing() -> void:
	_editing_layout = _guided or _auto_inspection or _time_limit > 0.0
	_end_intro()
	if _time_limit > 0.0:
		_cancel_drag()
		_sync_suspension()
	if _photo_inspection:
		_close_inspection(true)
	if _guided:
		_refresh_guided_subjects()

func _build_inspection_card() -> void:
	var card_box := Rect2(24, 670, 528, 334) if _photo_inspection else Rect2(20, 645, 536, 358)
	if _auto_inspection:
		card_box = Rect2(38, 682, 500, 322)
	var card_ink := CREAM if _photo_inspection and not _auto_inspection else INK
	var card_art: String = _skin.get("inspection_card_art", "")
	if card_art.is_empty():
		_inspection_card = _scene_panel(_design, card_box, "dialog")
	else:
		_inspection_card = _paper(_design, card_box, card_art, 38.0)
	_inspection_card.name = "Inspection"
	_inspection_card.mouse_filter = MOUSE_FILTER_STOP
	var question_box := Rect2(25, 14, 450, 72) if _auto_inspection else Rect2(25, 14, 430, 72)
	_inspection_question = _label(_inspection_card, question_box, "", 23 if _photo_inspection else 24, card_ink, true)
	var feedback_box := Rect2(24, 83, 480, 67) if _photo_inspection else Rect2(24, 86, 488, 70)
	if _auto_inspection:
		feedback_box = Rect2(25, 252, 450, 58)
	_inspection_feedback = _label(_inspection_card, feedback_box, "", 18 if _auto_inspection else 21, card_ink, true)
	if _auto_inspection:
		_inspection_question.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		_inspection_feedback.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	else:
		var close_box := Rect2(463, 20, 47, 47) if _photo_inspection else Rect2(454, 49, 57, 48)
		var close := _button(_inspection_card, close_box, "×")
		_style_photo_button(close)
		close.name = "Close"
		close.accessibility_name = "关闭检查"
		close.pressed.connect(_close_inspection.bind(true))
	var choice_art: String = _skin.get("inspection_action_art", {}).get("choice", "")
	for index in 3:
		var option_box := Rect2(26, 152 + 54 * index, 476, 48) if _photo_inspection else Rect2(30, 157 + 59 * index, 476, 52)
		if _auto_inspection:
			option_box = Rect2(25, 94 + 52 * index, 450, 48)
		var option := _button(_inspection_card, option_box, "", false, choice_art)
		option.name = "Option%d" % index
		var option_size := 21 if _auto_inspection else (22 if _photo_inspection else 24)
		option.add_theme_font_size_override("font_size", option_size)
		_style_photo_button(option, 20.0 if _auto_inspection else 0.0)
		if _auto_inspection:
			option.alignment = HORIZONTAL_ALIGNMENT_LEFT
		option.pressed.connect(_answer_inspection.bind(index))
		_inspection_options.append(option)
	if not _auto_inspection:
		var next_box := Rect2(26, 270, 476, 50) if _photo_inspection else Rect2(30, 275, 476, 52)
		_inspection_next = _button(_inspection_card, next_box, "下一题")
		_inspection_next.name = "Next"
		_style_photo_button(_inspection_next)
		_inspection_next.pressed.connect(_next_inspection_step)
	_inspection_card.hide()

func _make_inspection_check(subject: Button, visual: Dictionary) -> void:
	if _auto_inspection:
		return
	var marker := _layer(subject)
	marker.name = "InspectionCheck"
	marker.size = Vector2(30, 30) if _inspection_tabs else Vector2(54, 38)
	marker.position = Vector2(-23, -6) if _inspection_tabs else Vector2(maxf(0.0, subject.size.x - marker.size.x), 4)
	if visual.has("marker"):
		var box := _rect(visual.marker)
		marker.position = box.position - _rect(visual.rect).position
		marker.size = box.size
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("253136eb") if _photo_inspection else Color("275342")
	fill.border_color = CREAM
	fill.set_border_width_all(2)
	fill.set_corner_radius_all(roundi(minf(marker.size.x, marker.size.y) / 2.0) if _photo_inspection else 19)
	var background := Panel.new()
	background.mouse_filter = MOUSE_FILTER_IGNORE
	background.add_theme_stylebox_override("panel", fill)
	_place(marker, background, Rect2(Vector2.ZERO, marker.size))
	var status := _label(marker, Rect2(Vector2.ZERO, marker.size), "+" if _inspection_tabs else "已查", 18, CREAM)
	status.name = "Status"
	if _inspection_tabs:
		var mark := Line2D.new()
		mark.name = "DoneMark"
		var scale := marker.size / Vector2(30, 30)
		mark.points = PackedVector2Array([Vector2(8, 15) * scale, Vector2(13, 20) * scale, Vector2(22, 10) * scale])
		mark.width = 3.0
		mark.default_color = CREAM
		mark.antialiased = true
		marker.add_child(mark)
		mark.hide()
	marker.visible = _inspection_tabs

func _open_inspection(id: String) -> void:
	var item: Dictionary = _run.items[id]
	if _run.decision(id, "") == "blocked":
		_close_inspection()
		cue_requested.emit("wrong")
		_show_action_feedback(item.get("blocked", item.get("wrong", "")))
		return
	if id != _inspection_id:
		_restore_inspection_background()
	_inspection_id = id
	_footer.hide()
	_inspection_card.show()
	_show_inspection_step()
	cue_requested.emit("pickup")

func _close_inspection(restore_tabs := false) -> void:
	_restore_inspection_background()
	_inspection_id = ""
	_panel_pointer = NO_POINTER
	_panel_press = null
	if is_instance_valid(_inspection_card):
		_inspection_card.hide()
	if restore_tabs and _inspection_tabs:
		_show_action_feedback("")

func _restore_inspection_background() -> void:
	if _inspection_background_before != null:
		_background.texture = _inspection_background_before
		_inspection_background_before = null

func _inspection_steps(item: Dictionary) -> Array:
	return item.inspection.get("steps", [item.inspection])

func _show_inspection_step() -> void:
	var steps := _inspection_steps(_run.items[_inspection_id])
	var step_index := int(_inspection_steps_done.get(_inspection_id, 0))
	var step: Dictionary = steps[step_index]
	var answered := _inspection_answered.has(_inspection_id)
	var background: String = _skin.items[_inspection_id].get("step_backgrounds", {}).get(str(step_index), "")
	if not background.is_empty():
		if _inspection_background_before == null:
			_inspection_background_before = _background.texture
		_background.texture = _texture(background)
	else:
		_restore_inspection_background()
	_inspection_question.text = step.question
	_inspection_feedback.text = step.correct if answered else ""
	if not _auto_inspection:
		_inspection_feedback.size.y = 155 if answered else (67 if _photo_inspection else 70)
	_inspection_feedback.add_theme_color_override("font_color", CREAM if _photo_inspection and not _auto_inspection else INK)
	for index in _inspection_options.size():
		var option := _inspection_options[index]
		option.visible = not answered and index < step.options.size()
		if option.visible:
			option.text = step.options[index]
	if is_instance_valid(_inspection_next):
		_inspection_next.visible = answered

func _answer_inspection(index: int) -> void:
	if _inspection_id.is_empty() or not _can_act() or _inspection_answered.has(_inspection_id):
		return
	var item: Dictionary = _run.items[_inspection_id]
	var steps := _inspection_steps(item)
	var current := int(_inspection_steps_done.get(_inspection_id, 0))
	var step: Dictionary = steps[current]
	if index != int(step.answer):
		_inspection_feedback.add_theme_color_override("font_color", Color("ffd4ba") if _photo_inspection and not _auto_inspection else Color("8b3c29"))
		_inspection_feedback.text = step.get("wrong", item.get("wrong", ""))
		if _wrong_choice_limit > 0:
			_wrong_choices_left -= 1
			_update_inspection_lives()
			if _wrong_choices_left == 0:
				_inspection_failure_reason = _inspection_feedback.text
				_terminal = true
				_close_inspection()
				finished.emit(false, _elapsed)
				return
		cue_requested.emit("wrong")
		return
	if current + 1 < steps.size():
		if _auto_inspection:
			_inspection_steps_done[_inspection_id] = current + 1
			_show_inspection_step()
			_inspection_feedback.text = step.correct
			cue_requested.emit("correct")
			return
		_inspection_answered[_inspection_id] = true
		_show_inspection_step()
		_inspection_next.grab_focus()
		cue_requested.emit("correct")
		return
	var id := _inspection_id
	_close_inspection()
	_attempt(id, "")
	if not _inspection_tabs:
		_show_notice(step.get("correct", item.success))

func _next_inspection_step() -> void:
	if not _can_act() or not _inspection_answered.erase(_inspection_id):
		return
	_inspection_steps_done[_inspection_id] = int(_inspection_steps_done.get(_inspection_id, 0)) + 1
	_show_inspection_step()
	_inspection_options[0].grab_focus()

func _panel_button_at(panel: Control, local: Vector2) -> Button:
	for child in panel.get_children():
		if child is Button and child.visible and not child.disabled and child.get_rect().has_point(local):
			return child
	return null

func _route_panel_input(panel: Control, event: InputEvent) -> bool:
	if event is InputEventScreenTouch or event is InputEventMouse:
		var point: Vector2 = panel.get_global_transform_with_canvas().affine_inverse() * event.position
		var inside := Rect2(Vector2.ZERO, panel.size).has_point(point)
		if event is InputEventMouse:
			# Raw touch already activates the choice; its emulated mouse must not answer the next one.
			var handles_touch := panel == _story_panel or (_auto_inspection and panel == _inspection_card)
			if inside and handles_touch and event.device == InputEvent.DEVICE_ID_EMULATION:
				get_viewport().set_input_as_handled()
			return inside
		if event.pressed and inside and _panel_pointer == NO_POINTER:
			_panel_pointer = event.index
			_panel_press = _panel_button_at(panel, point)
		elif not event.pressed and _panel_pointer == event.index:
			_panel_pointer = NO_POINTER
			var pressed := _panel_press
			_panel_press = null
			if not event.canceled and pressed != null and pressed == _panel_button_at(panel, point):
				pressed.pressed.emit()
			inside = true
		if inside:
			get_viewport().set_input_as_handled()
		return inside
	if event is InputEventScreenDrag and event.index == _panel_pointer:
		get_viewport().set_input_as_handled()
		return true
	return false

func _caption_rect(visual: Dictionary, box: Rect2, label_size: Vector2) -> Rect2:
	if visual.has("label_rect"):
		return _rect(visual.label_rect)
	var left := clampf(box.get_center().x - label_size.x * 0.5, 15, DESIGN.x - 15 - label_size.x)
	return Rect2(Vector2(left, minf(box.end.y - 20, 853 - label_size.y)), label_size)

func _zone_caption_rect(id: String, box: Rect2) -> Rect2:
	return _caption_rect(_skin.zones[id], box, Vector2(box.size.x, _caption_height(_run.zones[id].label, box.size.x)))

func _caption_height(value: String, width: float) -> float:
	var font := get_theme_font("font")
	return 76.0 if value.contains("\n") or font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x > width - 10 else 49.0

func _begin_intro(intro: Dictionary) -> void:
	_hide_action_choices()
	_intro_layer = _layer(_design)
	_intro_layer.name = "OpeningSequence"
	if intro.has("video") and intro.get("framed", false):
		_play_framed_intro(intro)
		return
	_board.hide()
	if not _story.is_empty():
		_background.texture = _texture(_skin.background)
	if intro.has("video"):
		_brief.hide()
		var directory := "res://assets/scene_actions/%s/" % _entry.id
		var path := directory + str(intro.video)
		var audio_path := directory + str(intro.audio) if intro.has("audio") else ""
		if not _play_intro_video(path, audio_path):
			push_warning("Could not play scene-actions introduction: " + path)
			_end_intro()
			return
	elif intro.has("timeline"):
		_intro_tween = _intro_layer.create_tween()
		_brief.hide()
		_play_intro_timeline(intro)
		_intro_tween.tween_callback(_end_intro)
	else:
		var art := _image(_intro_layer, intro.art, _rect(intro.from))
		var endpoint := _rect(intro.to)
		var duration := clampf(float(intro.get("seconds", 1.35)), 0.4, 2.5)
		_show_notice(intro.get("text", _rules.opening))
		_intro_tween = _intro_layer.create_tween().set_parallel(true)
		_intro_tween.tween_property(art, "position", endpoint.position, duration).set_trans(Tween.TRANS_SINE)
		_intro_tween.tween_property(art, "size", endpoint.size, duration)
		if intro.has("angle"):
			art.pivot_offset = art.size * 0.5
			_intro_tween.tween_property(art, "rotation_degrees", float(intro.angle), duration)
		_intro_tween.chain().tween_callback(_end_intro)
	var skip := _button(_intro_layer, SKIP_RECT, "跳过")
	_apply_story_action_skin(skip)
	skip.name = "SkipIntro"
	skip.pressed.connect(_end_intro)

func _play_framed_intro(intro: Dictionary) -> void:
	_intro_layer.size = DESIGN
	var painted: bool = intro.get("painted_frame", false)
	var shade := ColorRect.new()
	shade.color = Color("12241db3") if painted else Color("101d22b3")
	shade.mouse_filter = MOUSE_FILTER_STOP
	_place(_intro_layer, shade, Rect2(Vector2.ZERO, DESIGN))
	var directory := "res://assets/scene_actions/%s/" % _entry.id
	_load_intro_audio(directory + str(intro.audio) if intro.has("audio") else "")
	var requires_gesture := _workbench_intro_needs_gesture()
	_intro_clip = STORY_CLIP_SCENE.instantiate() as StoryClip
	_intro_clip.configure({
		"video": directory + str(intro.video),
		"poster": directory + intro.poster if intro.has("poster") else _skin.background,
		"title": "开场短剧",
		"synopsis": intro.get("synopsis", _rules.opening),
		"captions": intro.captions,
		"painted_frame": painted,
		"action_art": _skin.get("inspection_action_art", {}).get("finish", ""),
		"autoplay": not requires_gesture,
	}, bool(_entry.get("muted", false)) or is_instance_valid(_intro_audio))
	if is_instance_valid(_intro_audio):
		_intro_clip.started.connect(func() -> void:
			if requires_gesture:
				_workbench_intro_sound_started = true
			_intro_audio.play()
		)
	_intro_clip.finished.connect(_end_intro, CONNECT_ONE_SHOT)
	_intro_layer.add_child(_intro_clip)
	_intro_clip.set_suspended(_paused or _hidden)

func _play_intro_timeline(intro: Dictionary) -> void:
	var stage := _layer(_intro_layer)
	stage.size = DESIGN
	stage.clip_contents = true
	var actors: Dictionary = {}
	for id: String in intro.actors:
		var entry: Dictionary = intro.actors[id]
		var art := _image(stage, entry.art, _rect(entry.rect))
		art.name = id
		art.flip_h = entry.get("flip_h", false)
		actors[id] = art
	_show_notice(intro.timeline[0].get("text", _rules.opening))
	for beat: Dictionary in intro.timeline:
		if beat.has("text"):
			_intro_tween.tween_callback(_show_notice.bind(beat.text))
		var duration := float(beat.seconds)
		_intro_tween.tween_interval(duration)
		var moves: Dictionary = beat.get("moves", {})
		for id: String in moves:
			var move: Dictionary = moves[id]
			_tween_intro_pose(actors[id], _rect(move.to), duration, float(move.get("angle", 0.0)), true)
	_intro_tween.tween_property(stage, "modulate:a", 0.0, 0.25)

func _tween_intro_pose(art: TextureRect, box: Rect2, duration: float, angle: float, parallel := false) -> void:
	var step := _intro_tween.parallel() if parallel else _intro_tween
	step.tween_property(art, "position", box.position, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_intro_tween.parallel().tween_property(art, "size", box.size, duration)
	art.pivot_offset = art.size * 0.5
	_intro_tween.parallel().tween_property(art, "rotation_degrees", angle, duration)

func _workbench_intro_needs_gesture() -> bool:
	if _skin.intro.get("autoplay", false) or not OS.has_feature("web") or _workbench_intro_sound_started or not is_instance_valid(_intro_audio):
		return false
	var browser := JavaScriptBridge.get_interface("window")
	return browser != null and browser.GoOutLayoutEditor != null

func _play_intro_video(path: String, audio_path: String) -> bool:
	if not ResourceLoader.exists(path, "VideoStream"):
		return false
	var stream := ResourceLoader.load(path, "VideoStream") as VideoStream
	if stream == null:
		return false
	var video := VideoStreamPlayer.new()
	video.name = "OpeningVideo"
	video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	video.expand = true
	video.stream = stream
	var texture := video.get_video_texture()
	if texture == null or texture.get_width() <= 0 or texture.get_height() <= 0:
		video.free()
		return false
	var frame := texture.get_size()
	var fitted := frame * maxf(DESIGN.x / frame.x, DESIGN.y / frame.y)
	_intro_layer.size = DESIGN
	_intro_layer.clip_contents = true
	_design.move_child(_intro_layer, 0)
	_place(_intro_layer, video, Rect2((DESIGN - fitted) * 0.5, fitted))
	video.bus = &"JourneyEffects"
	_load_intro_audio(audio_path)
	if bool(_entry.get("muted", false)) or is_instance_valid(_intro_audio):
		video.volume = 0.0
	_intro_video = video
	_next_intro_caption = 0
	_show_notice("")
	_update_intro_caption(0.0)
	video.finished.connect(_end_intro)
	if _workbench_intro_needs_gesture():
		video.hide()
		_intro_play_button = _button(_intro_layer, PLAY_INTRO_RECT, "播放有声开场")
		_apply_story_action_skin(_intro_play_button)
		_intro_play_button.name = "PlayIntroSound"
		_intro_play_button.pressed.connect(_start_workbench_intro)
	else:
		_play_intro_streams()
	return true

func _load_intro_audio(path: String) -> void:
	if path.is_empty() or _entry.get("muted", false):
		return
	var stream := ResourceLoader.load(path) as AudioStream
	if stream == null:
		push_warning("Could not load scene-actions opening audio: " + path)
		return
	_intro_audio = AudioStreamPlayer.new()
	_intro_audio.name = "OpeningSound"
	_intro_audio.bus = &"JourneyEffects"
	_intro_audio.stream = stream
	_intro_layer.add_child(_intro_audio)

func _play_intro_streams() -> void:
	_intro_video.play()
	if is_instance_valid(_intro_audio):
		_intro_audio.play()
	_sync_suspension()

func _start_workbench_intro() -> void:
	if _paused or _hidden or _terminal or not is_instance_valid(_intro_play_button) or not is_instance_valid(_intro_video):
		return
	_workbench_intro_sound_started = true
	_intro_play_button.hide()
	_intro_play_button.queue_free()
	_intro_play_button = null
	_intro_video.show()
	_play_intro_streams()

func _update_intro_caption(position_seconds: float) -> void:
	var captions: Array = _skin.intro.captions
	while _next_intro_caption < captions.size() and float(captions[_next_intro_caption].at) <= position_seconds:
		_show_notice(captions[_next_intro_caption].text)
		_next_intro_caption += 1

func _end_intro() -> void:
	if not is_instance_valid(_intro_layer):
		return
	if _intro_tween != null and _intro_tween.is_valid():
		_intro_tween.kill()
	if is_instance_valid(_intro_audio):
		_intro_audio.stop()
		_intro_audio = null
	if is_instance_valid(_intro_video):
		_intro_video.stop()
		_intro_video = null
	if is_instance_valid(_intro_clip):
		_intro_clip.set_suspended(true)
		_intro_clip = null
		_panel_pointer = NO_POINTER
		_panel_press = null
	_intro_play_button = null
	_intro_layer.hide()
	_intro_layer.queue_free()
	_intro_layer = null
	_board.show()
	if not _story.is_empty():
		_background.texture = _texture(_skin.story[_story_beat].art)
		_footer.hide()
		_start_story_motion()
		return
	_brief.show()
	_show_action_feedback("")
	_enter_auto_inspection()

func _enter_auto_inspection() -> void:
	if _auto_inspection:
		_brief.hide()
		_open_next_inspection.call_deferred()

func _open_next_inspection() -> void:
	if not _auto_inspection or not _can_act() or not _inspection_id.is_empty():
		return
	for id: String in _run.items:
		if _run.decision(id, "") == "placed":
			_open_inspection(id)
			if is_instance_valid(_inspection_lives):
				_inspection_lives.show()
			_inspection_feedback.text = _auto_inspection_feedback
			_auto_inspection_feedback = ""
			return

func _process(delta: float) -> void:
	if _paused or _hidden or _terminal or (_time_limit > 0.0 and _editing_layout):
		return
	_pulse_guided_dot(delta)
	if is_instance_valid(_story_motion) and not _story_motion.visible and _story_motion.stream_position > 0.04:
		_story_motion.show()
	if is_instance_valid(_intro_video):
		_update_intro_caption(_intro_video.stream_position)
	elif _pending.is_empty() and not is_instance_valid(_intro_layer):
		if _time_limit <= 0.0:
			_elapsed += delta
		elif not _run.done():
			_elapsed = minf(_time_limit, _elapsed + delta)
			_update_countdown()
			if _elapsed >= _time_limit:
				_timeout()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_ENABLED:
			if _editing_layout:
				_editing_layout = false
				if _time_limit > 0.0:
					_sync_suspension()
				if _guided:
					_refresh_guided_subjects()
				_enter_auto_inspection()
			return
		NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_hidden = true
			_cancel_drag()
		NOTIFICATION_APPLICATION_FOCUS_IN, NOTIFICATION_APPLICATION_RESUMED:
			_hidden = false
		_:
			return
	if is_instance_valid(_design):
		_sync_suspension()

func _unhandled_input(event: InputEvent) -> void:
	if _valid_for_pause() and event.is_action_pressed(&"ui_cancel"):
		if not _paused and is_instance_valid(_intro_clip):
			_end_intro()
		elif not _paused and not _inspection_id.is_empty() and not _auto_inspection:
			_close_inspection(true)
		else:
			_set_pause(not _paused)
		get_viewport().set_input_as_handled()

func _valid_for_pause() -> bool:
	return is_instance_valid(_pause) and not _terminal

func _set_pause(on: bool) -> void:
	_paused = on
	_pause.visible = on
	_background.modulate = Color("61736a") if on else Color.WHITE
	_design.modulate = Color("77847a") if on else Color.WHITE
	if on:
		_cancel_drag()
		_resume.grab_focus()
	elif is_instance_valid(_intro_clip):
		_intro_clip.focus_action()
	else:
		_pause_trigger.grab_focus()
	_sync_suspension()

func _sync_suspension() -> void:
	_design.process_mode = Node.PROCESS_MODE_DISABLED if _paused or _hidden else Node.PROCESS_MODE_INHERIT
	if is_instance_valid(_guided_dot) and (_paused or _hidden):
		_dot_phase = 0.0
		_guided_dot.modulate.a = 1.0
	if is_instance_valid(_intro_video):
		_intro_video.paused = _paused or _hidden
	if is_instance_valid(_intro_clip):
		_intro_clip.set_suspended(_paused or _hidden)
	if is_instance_valid(_intro_audio):
		_intro_audio.stream_paused = _paused or _hidden
	if is_instance_valid(_story_audio):
		_story_audio.stream_paused = _paused or _hidden
	if is_instance_valid(_story_motion):
		_story_motion.paused = _paused or _hidden
	if _intro_tween != null and _intro_tween.is_valid():
		if _paused or _hidden:
			_intro_tween.pause()
		else:
			_intro_tween.play()
	if (_guided or _inspection_tabs or _time_limit > 0.0 or not _zone_lids.is_empty()) and _active_tween != null and _active_tween.is_valid():
		if _paused or _hidden or (_time_limit > 0.0 and _editing_layout):
			_active_tween.pause()
		else:
			_active_tween.play()
	if _auto_inspection and not _paused and not _hidden:
		_open_next_inspection.call_deferred()

func _input(event: InputEvent) -> void:
	if is_instance_valid(_intro_layer) and not _paused and not _hidden:
		if is_instance_valid(_intro_clip):
			_route_panel_input(_intro_clip.get_node("%Actions"), event)
			return
		if event is InputEventScreenTouch and not event.pressed and not event.canceled:
			var point := _point(event.position)
			if SKIP_RECT.has_point(point):
				_end_intro()
				get_viewport().set_input_as_handled()
			elif is_instance_valid(_intro_play_button) and PLAY_INTRO_RECT.has_point(point):
				_start_workbench_intro()
				get_viewport().set_input_as_handled()
		return
	if not _story.is_empty():
		if not _terminal and not _paused and not _hidden and is_instance_valid(_story_panel):
			_route_panel_input(_story_panel, event)
		return
	if not _can_act():
		return
	if not _inspection_id.is_empty() and _route_panel_input(_inspection_card, event):
		return
	if _auto_inspection:
		return
	if (_inspection_tabs or not _action_item.is_empty()) and _footer.visible and _pointer == NO_POINTER and _route_panel_input(_footer, event):
		return
	var consumed := false
	if event is InputEventScreenTouch:
		consumed = _pointer_event(event.index, _point(event.position), event.pressed, event.canceled)
	elif event is InputEventScreenDrag and event.index == _pointer:
		consumed = _move_pointer(_point(event.position))
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		consumed = _pointer_event(-1, _point(event.position), event.pressed)
	elif event is InputEventMouseMotion and _pointer == -1:
		consumed = _move_pointer(_point(event.position))
	if consumed:
		get_viewport().set_input_as_handled()

func _pointer_event(pointer: int, point: Vector2, down: bool, canceled := false) -> bool:
	if down:
		if _pointer != NO_POINTER:
			return true
		var id := _hit_subject(point)
		if not id.is_empty():
			_pointer = pointer
			_dragged = id
			_drag_start = point
			_moved = false
			_drag_origin = _subjects[id].position
			return true
		if not _selected.is_empty():
			var zone := _hit_target(point)
			if not zone.is_empty():
				_attempt(_selected, zone)
				return true
		return false
	if _pointer != pointer:
		return false
	var held := _dragged
	var moved := _moved
	var mode: String = _run.items[held].get("mode", "drag")
	if canceled:
		_cancel_drag()
	else:
		_pointer = NO_POINTER
		_dragged = ""
		if moved and mode == "drag":
			_attempt(held, _hit_target(point))
		elif not moved:
			_activate_subject(held)
	return true

func _move_pointer(point: Vector2) -> bool:
	if _dragged.is_empty():
		return false
	if not _moved and point.distance_to(_drag_start) > 8:
		_moved = true
		if _run.items[_dragged].get("mode", "drag") == "drag":
			cue_requested.emit("pickup")
	if _moved and _run.items[_dragged].get("mode", "drag") == "drag":
		var subject: Control = _subjects[_dragged]
		subject.get_parent().move_to_front()
		subject.position = _drag_origin + point - _drag_start
	return true

func _cancel_drag() -> void:
	if not _dragged.is_empty() and _subjects.has(_dragged):
		_subjects[_dragged].position = _drag_origin
	_dragged = ""
	_pointer = NO_POINTER
	_panel_pointer = NO_POINTER
	_panel_press = null
	_moved = false

func _point(input_point: Vector2) -> Vector2:
	return _design.get_global_transform_with_canvas().affine_inverse() * input_point

func _hit_subject(point: Vector2) -> String:
	for index in range(_item_layer.get_child_count() - 1, -1, -1):
		var start := _item_layer.get_child(index)
		var id := String(start.name).trim_prefix("Item_")
		var action_id: String = _inspection_links.get(id, id)
		if _subjects[id].is_visible_in_tree() and not _run.completed.has(action_id) and _subject_rect(id, point):
			return action_id
	return ""

func _subject_rect(id: String, point: Vector2) -> bool:
	var subject: Control = _subjects[id]
	var start: Control = subject.get_parent()
	point -= start.position
	if subject.get_rect().has_point(point):
		return true
	point -= subject.position
	if _guided:
		var marker: Rect2 = subject.get_node("Marker").get_rect()
		var hit_size := marker.size.max(Vector2(44, 44))
		return Rect2(marker.get_center() - hit_size * 0.5, hit_size).has_point(point)
	if _photo_inspection:
		var marker := subject.get_node_or_null("InspectionCheck") as Control
		if is_instance_valid(marker) and marker.visible:
			var bounds := marker.get_rect()
			var hit_size := bounds.size.max(Vector2(44, 44))
			if Rect2(bounds.get_center() - hit_size * 0.5, hit_size).has_point(point):
				return true
	return subject.has_node("Evidence") and subject.get_node("Evidence").get_rect().has_point(point)

func _hit_target(point: Vector2) -> String:
	for id: String in _targets:
		var box: Rect2 = _targets[id].get_rect()
		if box.has_point(point) or _zone_caption_rect(id, box).has_point(point):
			return id
	return ""

func _can_act() -> bool:
	return not _terminal and not _paused and not _hidden and not _editing_layout and _pending.is_empty() and is_instance_valid(_board) and not is_instance_valid(_intro_layer) and not _run.done()

func _activate_subject(id: String) -> void:
	if not _can_act() or not _subjects.has(id) or not _subjects[id].is_visible_in_tree() or _run.completed.has(id):
		return
	if _run.items[id].has("inspection"):
		_open_inspection(id)
		return
	if _run.items[id].get("mode", "drag") == "tap":
		_attempt(id, "")
		return
	_select_subject(id)
	cue_requested.emit("pickup")
	_show_action_feedback("")

func _select_subject(id: String) -> void:
	if not _selected.is_empty():
		_subjects[_selected].get_node("SelectionOutline").hide()
	_selected = id
	if not id.is_empty():
		_subjects[id].get_node("SelectionOutline").show()

func _attempt(id: String, zone: String) -> void:
	if not _can_act() or not _run.items.has(id):
		return
	var request: Dictionary = _run.items[id]
	var visual: Dictionary = _skin.items[id]
	var subject: Button = _subjects[id]
	var decision := _run.decision(id, zone)
	_select_subject("")
	match decision:
		"wrong", "blocked":
			cue_requested.emit("wrong")
			_show_action_feedback(str(request.get("blocked", request.wrong)) if decision == "blocked" else request.wrong)
			subject.position = Vector2.ZERO
		"placed":
			_pending = id
			if request.has("inspection") and not visual.has("arrive"):
				_arrived(id)
				return
			if visual.has("arrive_after") and not _run.completed.has(visual.arrive_after):
				_pending_inspection_moves.append(id)
				_mark_inspected(subject)
				cue_requested.emit("correct")
				_record(id, str(request.get("reported", request.success)))
				return
			if _guided:
				_start_guided_action(id, visual)
				return
			_animate_placement(id, zone)

func _animate_placement(id: String, zone: String) -> void:
	var subject: Button = _subjects[id]
	if _action_buttons.is_empty():
		_show_notice("")
	else:
		_action_item = ""
		_footer.show()
		for button in _action_buttons:
			button.disabled = true
	subject.get_parent().move_to_front()
	var destination := _destination(_skin.items[id], zone, subject)
	var duration := 0.08 if _reduce_motion else 0.52
	if subject.has_node("Evidence"):
		subject.get_node("Evidence").hide()
	subject.set_anchors_preset(Control.PRESET_TOP_LEFT)
	if _zone_lids.has(zone) and _skin.items[id].get("remove", false):
		_animate_discard(id, subject, destination, _zone_lids[zone])
		return
	_active_tween = subject.create_tween().set_parallel(true)
	_active_tween.tween_property(subject, "position", destination.position, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_active_tween.tween_property(subject, "size", destination.size, duration)
	_active_tween.chain().tween_callback(_arrived.bind(id))

func _animate_discard(id: String, subject: Button, destination: Rect2, lid: TextureRect) -> void:
	var closed := lid.position
	var lifted := closed - Vector2(0, maxf(24.0, lid.size.y * 0.82))
	var motion := 0.12 if _reduce_motion else 1.0
	_active_tween = subject.create_tween().set_trans(Tween.TRANS_QUAD)
	_active_tween.tween_property(lid, "position", lifted, 0.16 * motion).set_ease(Tween.EASE_OUT)
	_active_tween.parallel().tween_property(lid, "scale:y", 0.78, 0.16 * motion)
	_active_tween.tween_property(subject, "position", destination.position, 0.22 * motion).set_ease(Tween.EASE_IN)
	_active_tween.parallel().tween_property(subject, "size", destination.size, 0.22 * motion)
	_active_tween.tween_callback(func() -> void:
		subject.hide()
		subject.disabled = true
		subject.focus_mode = FOCUS_NONE
		cue_requested.emit("discard")
	)
	_active_tween.tween_property(lid, "position", closed, 0.22 * motion).set_ease(Tween.EASE_IN)
	_active_tween.parallel().tween_property(lid, "scale:y", 1.0, 0.22 * motion)
	_active_tween.tween_callback(_record.bind(id))

func _start_guided_action(id: String, visual: Dictionary) -> void:
	_refresh_guided_subjects()
	var request: Dictionary = _run.items[id]
	_show_notice(request.get("acting", request.hint))
	if visual.has("action_background"):
		_background.texture = _texture(visual.action_background)
	_active_tween = create_tween()
	var simulated_minutes := int(request.get("simulate_minutes", 0))
	var seconds := float(visual.get("seconds", 0.52))
	if simulated_minutes > 0:
		_simulation_message.text = request.acting
		_notice.hide()
		_simulation_feedback.show()
		_update_simulation_progress(0.0, simulated_minutes)
		_active_tween.tween_method(_update_simulation_progress.bind(simulated_minutes), 0.0, 1.0, seconds)
	else:
		_active_tween.tween_interval(clampf(seconds, 0.08, 5.0))
	_active_tween.tween_callback(_complete_guided_action.bind(id))

func _update_simulation_progress(ratio: float, minutes: int) -> void:
	_simulation_bar.value = ratio
	var progress := "模拟按压 %d / %d 分钟" % [int(ratio * minutes), minutes]
	if _simulation_time.text != progress:
		_simulation_time.text = progress

func _hide_simulation_feedback() -> void:
	if _simulation_feedback != null:
		_simulation_feedback.hide()
		_notice.show()

func _complete_guided_action(id: String) -> void:
	_hide_simulation_feedback()
	var visual: Dictionary = _skin.items[id]
	if visual.has("result_background"):
		_background.texture = _texture(visual.result_background)
	cue_requested.emit("correct")
	_record(id)
	_refresh_guided_subjects()

func _destination(visual: Dictionary, zone_id: String, subject: Control) -> Rect2:
	var start: Control = subject.get_parent()
	if visual.has("arrive"):
		var arrival := _rect(visual.arrive)
		arrival.position -= start.position
		return arrival
	if zone_id.is_empty():
		return subject.get_rect()
	var zone: Rect2 = _targets[zone_id].get_rect()
	var fitted := subject.size * minf(0.76, minf(zone.size.x / subject.size.x, zone.size.y / subject.size.y) * 0.72)
	return Rect2(zone.get_center() - fitted * 0.5 - start.position, fitted)

func _arrived(id: String) -> void:
	cue_requested.emit("correct")
	var visual: Dictionary = _skin.items[id]
	var subject: Button = _subjects[id]
	if visual.has("state_art") and _pictures.has(id):
		_pictures[id].texture = _texture(visual.state_art)
	if _run.items[id].has("inspection"):
		if visual.has("result_background"):
			_background.texture = _texture(visual.result_background)
		_mark_inspected(subject)
		_record(id)
		return
	if visual.get("remove", false):
		subject.hide()
	subject.disabled = true
	subject.focus_mode = FOCUS_NONE
	if visual.has("effect") and not _reduce_motion:
		var effect: Dictionary = visual.effect
		var artwork := _image(_board, effect.art, _rect(effect.rect))
		var offset: Array = effect.get("offset", [0, -18])
		var duration := clampf(float(effect.get("seconds", 0.55)), 0.12, 1.2)
		_active_tween = artwork.create_tween().set_parallel(true)
		_active_tween.tween_property(artwork, "position", artwork.position + Vector2(float(offset[0]), float(offset[1])), duration)
		_active_tween.tween_property(artwork, "modulate:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_active_tween.chain().tween_callback(artwork.queue_free)
		_active_tween.chain().tween_callback(_record.bind(id))
	else:
		_record(id)

func _mark_inspected(subject: Button) -> void:
	if not _auto_inspection:
		var check := subject.get_node("InspectionCheck")
		check.show()
		if _inspection_tabs:
			check.get_node("Status").hide()
			check.get_node("DoneMark").show()
	subject.disabled = true
	subject.focus_mode = FOCUS_NONE

func _record(id: String, message := "") -> void:
	_run.completed[id] = true
	_pending = ""
	var feedback: String = _run.items[id].success if message.is_empty() else message
	if _auto_inspection and not _run.done():
		_auto_inspection_feedback = feedback
	else:
		_show_action_feedback(feedback)
	_update_progress()
	for waiting in _pending_inspection_moves:
		if _run.completed.has(_skin.items[waiting].arrive_after):
			_pending_inspection_moves.erase(waiting)
			_pending = waiting
			_animate_placement(waiting, "")
			return
	if _run.done():
		if not _matte_inspection and not _skin.has("inspection_action_art"):
			_notice.position = Vector2(21 if _photo_inspection else 29, 1)
			_notice.size = Vector2(478, 60 if _photo_inspection else 72)
		_finish_button.show()
		_finish_button.grab_focus()
	elif _auto_inspection:
		_open_next_inspection.call_deferred()

func _show_notice(copy: String) -> void:
	_notice.text = copy
	_footer.visible = not copy.is_empty() or _run.done()

func _update_progress() -> void:
	_progress.text = "已完成 %d / %d 项" % [_run.completed.size(), _run.items.size()]

func _finish() -> void:
	var complete: bool = _run.done() if _story.is_empty() else _story[_story_beat].get("actions", []).is_empty()
	if _terminal or _paused or not complete:
		return
	if is_instance_valid(_story_audio):
		_story_audio.stop()
	_terminal = true
	finished.emit(true, _elapsed)

func _timeout() -> void:
	_cancel_drag()
	_select_subject("")
	_timed_out = true
	_terminal = true
	finished.emit(false, _elapsed)

func _leave() -> void:
	if _terminal:
		return
	_stop_story_motion()
	if is_instance_valid(_story_audio):
		_story_audio.stop()
	_cancel_drag()
	_terminal = true
	exited.emit()

func result_detail() -> Dictionary:
	if _timed_out:
		var completed := _run.completed.size()
		var total := _run.items.size()
		return {
			"kind": "timeout",
			"title": "整理时间到",
			"progress": "已整理 %d / %d 件" % [completed, total],
			"reason": "还有食物留在桌上。",
			"hint": _rules.get("summary", ""),
			"missed": {"count": total - completed, "unit": "件"},
		}
	if _wrong_choice_limit > 0 and _wrong_choices_left == 0:
		return {
			"kind": "wrong-choice-limit",
			"title": "答错次数用完了",
			"reason": _inspection_failure_reason,
			"hint": _rules.get("summary", ""),
		}
	var detail := {"title": _rules.get("result", "练习完成"), "summary": _rules.get("summary", "")}
	if _rules.get("show_sources_in_settlement", false):
		detail["sources"] = _rules.get("sources", [])
	return detail

func prepare_result_backdrop() -> void:
	_header.hide()
	_brief.hide()
	_footer.hide()
	if is_instance_valid(_story_panel):
		_story_panel.hide()
	if is_instance_valid(_inspection_lives):
		_inspection_lives.hide()

func _rect(data: Array) -> Rect2:
	return Rect2(float(data[0]), float(data[1]), float(data[2]), float(data[3]))

func _texture(path: String) -> Texture2D:
	if not _textures.has(path):
		_textures[path] = load(path)
	return _textures[path]

func _place(parent: Control, control: Control, box: Rect2) -> void:
	parent.add_child(control)
	control.position = box.position
	control.size = box.size

func _layer(parent: Control) -> Control:
	var control := Control.new()
	control.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(control)
	return control

func _image(parent: Control, path: String, box: Rect2, stretch := TextureRect.STRETCH_KEEP_ASPECT_CENTERED) -> TextureRect:
	return Chrome.image(parent, _texture(path), box, stretch)

func _label(parent: Control, box: Rect2, value: String, pixels: int, ink: Color, wrap := false) -> Label:
	var control := Label.new()
	control.clip_text = true
	control.mouse_filter = MOUSE_FILTER_IGNORE
	control.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	control.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	control.add_theme_color_override("font_color", ink)
	control.add_theme_font_size_override("font_size", pixels)
	control.add_theme_constant_override("line_spacing", 1)
	_place(parent, control, box)
	if wrap:
		control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	control.text = value
	return control

func _paper(parent: Control, box: Rect2, art: String, corner_margin := 0.0) -> Panel:
	var control := Panel.new()
	control.mouse_filter = MOUSE_FILTER_IGNORE
	var style := _style(art)
	if corner_margin > 0.0:
		_preserve_corners(style, corner_margin)
	control.add_theme_stylebox_override("panel", style)
	_place(parent, control, box)
	return control

func _scene_panel(parent: Control, box: Rect2, art: String) -> Panel:
	var matte := _matte_inspection and art in ["header", "dialog", "tray"]
	if not matte and (not _photo_inspection or (_auto_inspection and art in ["header", "dialog", "tray"])):
		return _paper(parent, box, art)
	var control := Panel.new()
	control.mouse_filter = MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color("282520f3") if _auto_inspection else Color("222d31ed")
	style.border_color = Color("f4e9d468")
	if matte:
		style.bg_color = Color("f2ecddf7")
		style.border_color = Color("7c7d68")
	style.set_border_width_all(1)
	style.set_corner_radius_all(13 if matte else 12)
	control.add_theme_stylebox_override("panel", style)
	_place(parent, control, box)
	return control

func _style_photo_button(button: Button, left_padding := 0.0) -> void:
	if _auto_inspection and not _matte_inspection:
		# Keep the painted button states already provided by PaintedChrome.
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var painted := button.get_theme_stylebox(state)
			painted.content_margin_left = left_padding
			painted.content_margin_right = left_padding
		return
	if not _photo_inspection:
		return
	var fills := {"normal": Color("eee1c8"), "hover": Color("fff0d5"), "pressed": Color("ceb98f"), "hover_pressed": Color("dbc79d"), "disabled": Color("b2aa99")}
	if _matte_inspection:
		fills = {"normal": Color("e4ddcd"), "hover": Color("e8e8d7"), "pressed": Color("ccd1bc"), "hover_pressed": Color("ccd1bc"), "disabled": Color("d8d4c9")}
	for state: String in fills:
		var style := StyleBoxFlat.new()
		style.bg_color = fills[state]
		if _matte_inspection:
			style.border_color = Color("a49e8b")
			style.set_border_width_all(1)
		style.set_corner_radius_all(7)
		style.content_margin_left = left_padding
		style.content_margin_right = left_padding
		button.add_theme_stylebox_override(state, style)
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = Color("68775e") if _matte_inspection else CREAM
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(7)
	button.add_theme_stylebox_override("focus", focus)

func _button(parent: Control, box: Rect2, value: String, transparent := false, art := "") -> Button:
	var control := Button.new()
	control.text = value
	control.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	if transparent:
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			control.add_theme_stylebox_override(state, StyleBoxEmpty.new())
		control.add_theme_stylebox_override("focus", _style("recipe", Color("c9a65260")))
	else:
		var source := UI_PATH + "button.webp" if art.is_empty() else art
		Chrome.action(control, _texture(source))
		control.add_theme_stylebox_override("focus", _style(source, Color("fff1b63b")))
		if not art.is_empty():
			for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
				var painted := control.get_theme_stylebox(state) as StyleBoxTexture
				_preserve_corners(painted, 14.0)
				painted.content_margin_top = 0.0
				painted.content_margin_bottom = 0.0
	_place(parent, control, box)
	return control

func _preserve_corners(style: StyleBoxTexture, margin: float) -> void:
	for edge in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(edge, margin)

func _style(art: String, tint := Color.WHITE) -> StyleBoxTexture:
	var style := StyleBoxTexture.new()
	style.texture = _texture(art if art.begins_with("res://") else UI_PATH + art + ".webp")
	style.modulate_color = tint
	return style
