extends Control

signal shopping_requested
signal coach_dismissed
signal settlement_requested

enum Phase { NONE, ARRIVAL, BRIEF_PROMPT, BRIEFING, BRIEF_READY, COACH, PACKING, HOME }

const Audio = preload("res://scripts/journey_audio.gd")
const Painted = preload("res://scripts/painted_chrome.gd")
const BUTTON_ART := preload("res://assets/safety_choices/button.webp")
const ART := "res://assets/food_market/"
const ARRIVAL_LIMIT := 7.5
const BRIEF_SECOND := 6.65
const BRIEF_DURATION := 13.125
const PACK_DURATION := 3.35
const END_DURATION := 6.0
const PACK_MOUTH := Vector2(0.50, 0.458)
const PACK_POINTS := [Vector2(0.17, 0.28), Vector2(0.39, 0.23), Vector2(0.62, 0.28), Vector2(0.82, 0.24)]
const PACK_ART := ["milk-real.webp", "biscuit-real.webp", "yoghurt-real.webp", "apple-real.webp"]
const BRIEF_LINES := [
	"今天帮家里采购。\n一盒牛奶、一袋饼干、一杯冷藏酸奶。",
	"还要五百克散装苹果。\n先看看包装和日期，再放进购物车。",
]
const COACH_LINES := {
	"milk-expired": "这盒牛奶过期了，\n喝了可能会拉肚子。换一盒吧。",
	"expired": "这件已经过了保质期。\n换一件日期合适的吧。",
	"future": "生产日期比今天还晚，\n先请店员核对。",
	"leak": "这袋漏气了，封口已经破了。\n换一袋完整的吧。",
	"cold": "这杯酸奶要冷藏，\n换一杯冷藏柜里的吧。",
	"moldy": "这份苹果有霉斑，\n换一份新鲜的吧。",
	"weight": "再调一下，称到五百克再装车。",
}

var _phase := Phase.NONE
var _elapsed := 0.0
var _brief_line := -1
var _muted := false
var _paused := false
var _reduced_motion := false
var _pack_items: Array[TextureRect] = []

func _ready() -> void:
	%ContinueStory.pressed.connect(_continue_story)
	%CoachContinue.pressed.connect(_dismiss_coach)
	%StoryVideo.finished.connect(_on_video_finished, CONNECT_DEFERRED)
	%Voice.playback_type = Audio.playback_type()
	for button: Button in [%ContinueStory, %CoachContinue]:
		Painted.action(button, BUTTON_ART)
		for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var skin := button.get_theme_stylebox(state) as StyleBoxTexture
			skin.texture_margin_left = 20
			skin.texture_margin_right = 20
			skin.texture_margin_top = 15
			skin.texture_margin_bottom = 15

func begin(entry: Dictionary) -> void:
	_muted = bool(entry.get("muted", false))
	_reduced_motion = bool(entry.get("reduced_motion", false))
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		if browser != null and browser.matchMedia != null:
			var preference: Variant = browser.matchMedia("(prefers-reduced-motion: reduce)")
			if preference != null:
				_reduced_motion = _reduced_motion or bool(preference.matches)
	_show_screen(Phase.ARRIVAL, "entry-cart.webp" if _reduced_motion else "entry-poster.webp")
	_set_footer("" if not _reduced_motion else "到超市啦。", "跳过开场" if not _reduced_motion else "继续")
	if not _reduced_motion and not _play_video("entry-intro.ogv"):
		_offer_briefing()

func is_active() -> bool:
	return _phase != Phase.NONE

func is_coaching() -> bool:
	return _phase == Phase.COACH

func play_coach(reason: String) -> void:
	var line := str(COACH_LINES.get(reason, ""))
	if line.is_empty():
		return
	_phase = Phase.COACH
	_elapsed = 0.0
	show()
	%Screen.hide()
	%Coach.show()
	%CoachPortrait.texture = _texture("coach-photohead.webp")
	%CoachPortrait.position.y = 220.0
	%CoachPortrait.modulate.a = 1.0 if _reduced_motion else 0.0
	%CoachCaption.text = line
	%CoachContinue.grab_focus()
	_say("coach-" + reason)

func begin_ending() -> void:
	_show_screen(Phase.PACKING, "packing-bag.webp" if not _reduced_motion else "home-bag.webp")
	_set_footer("东西都买齐啦。\n装进环保袋，一起回家吧！")
	%HomeFrame.texture = _texture("home-bag.webp")
	if not _reduced_motion:
		%HomeFrame.show()
		%HomeFrame.modulate.a = 0.0
		_prepare_packing()
		_render_packing()
	_say("outro-home")

func set_suspended(value: bool) -> void:
	_paused = value
	%StoryVideo.paused = value
	%Voice.stream_paused = value

func focus_action() -> void:
	if is_coaching():
		%CoachContinue.grab_focus()
	elif %ContinueStory.is_visible_in_tree():
		%ContinueStory.grab_focus()

func stop() -> void:
	_phase = Phase.NONE
	_stop_video()
	%Voice.stop()
	%Coach.hide()
	%Screen.hide()
	hide()

func ending_art() -> Texture2D:
	return _texture("home-bag.webp")

func _offer_briefing() -> void:
	_stop_video()
	if not _muted and OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("navigator")
		if browser != null and browser.userActivation != null and not bool(browser.userActivation.hasBeenActive):
			_show_screen(Phase.BRIEF_PROMPT, "entry-cart.webp")
			_set_footer("看看今天要买什么。", "播放采购介绍")
			return
	_start_briefing()

func _start_briefing() -> void:
	_show_screen(Phase.BRIEFING, "entry-cart.webp")
	_brief_line = -1
	_set_footer(BRIEF_LINES[0], "跳过介绍")
	_update_brief_line(0)
	if not _reduced_motion:
		_play_video("briefing.ogv")

func _update_brief_line(index: int) -> void:
	if _brief_line == index:
		return
	_brief_line = index
	%StoryCaption.text = BRIEF_LINES[index]
	_say("brief-%d" % (index + 1))

func _ready_to_shop() -> void:
	_stop_video()
	%Voice.stop()
	_show_screen(Phase.BRIEF_READY, "briefing-ready.webp")
	if %Poster.texture == null:
		%Poster.texture = _texture("ambient-real.webp")
	_set_footer("牛奶 1 盒、饼干 1 袋、冷藏酸奶 1 杯\n散装苹果 500 克", "开始采购")

func _continue_story() -> void:
	match _phase:
		Phase.ARRIVAL:
			_offer_briefing()
		Phase.BRIEF_PROMPT:
			_start_briefing()
		Phase.BRIEFING:
			_ready_to_shop()
		Phase.BRIEF_READY:
			stop()
			shopping_requested.emit()
		Phase.HOME:
			stop()
			settlement_requested.emit()

func _dismiss_coach() -> void:
	if not is_coaching():
		return
	stop()
	coach_dismissed.emit()

func _show_screen(phase: Phase, poster: String) -> void:
	_phase = phase
	_elapsed = 0.0
	%Coach.hide()
	%HomeFrame.hide()
	%PackingItems.hide()
	%Poster.texture = _texture(poster)
	%Screen.show()
	show()

func _set_footer(caption: String, action := "") -> void:
	%StoryCaption.text = caption
	%StoryFooter.visible = not caption.is_empty()
	if _phase == Phase.HOME:
		%StoryFooter.offset_top = -130.0
	elif _phase == Phase.PACKING:
		%StoryFooter.offset_top = -151.0
	else:
		%StoryFooter.offset_top = -228.0
	%StoryCaption.offset_bottom = -74.0 if not action.is_empty() else -13.0
	%ContinueStory.text = action
	%ContinueStory.visible = not action.is_empty()
	if %ContinueStory.visible:
		%ContinueStory.grab_focus()

func _play_video(file: String) -> bool:
	var path := ART + file
	if not ResourceLoader.exists(path, "VideoStream"):
		return false
	%StoryVideo.stream = load(path) as VideoStream
	%StoryVideo.play()
	return true

func _stop_video() -> void:
	%StoryVideo.stop()
	%StoryVideo.stream = null
	%StoryVideo.hide()

func _on_video_finished() -> void:
	if _phase == Phase.ARRIVAL:
		_offer_briefing()

func _process(delta: float) -> void:
	if _paused or _phase == Phase.NONE:
		return
	_elapsed += delta
	match _phase:
		Phase.ARRIVAL:
			if %StoryVideo.stream != null:
				%StoryVideo.visible = %StoryVideo.stream_position > 0.03
				if _elapsed >= ARRIVAL_LIMIT:
					_offer_briefing()
		Phase.BRIEFING:
			%StoryVideo.visible = %StoryVideo.stream != null and %StoryVideo.stream_position > 0.03
			if _elapsed >= BRIEF_DURATION:
				_ready_to_shop()
			elif _elapsed >= BRIEF_SECOND:
				_update_brief_line(1)
		Phase.COACH:
			if not _reduced_motion and _elapsed <= 0.5:
				var progress := clampf(_elapsed / 0.32, 0.0, 1.0)
				%CoachPortrait.modulate.a = progress
				%CoachPortrait.position.y = 220.0 + (1.0 - progress) * 25.0
		Phase.PACKING:
			if not _reduced_motion:
				_render_packing()
			if _elapsed >= END_DURATION:
				_show_screen(Phase.HOME, "home-bag.webp")
				_set_footer("带上环保袋，回家啦。", "查看结果")

func _prepare_packing() -> void:
	if _pack_items.is_empty():
		for file: String in PACK_ART:
			var item := TextureRect.new()
			item.texture = _texture(file)
			item.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			item.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			item.mouse_filter = Control.MOUSE_FILTER_IGNORE
			%PackingItems.add_child(item)
			_pack_items.append(item)
	%PackingItems.show()

func _render_packing() -> void:
	var target := size * PACK_MOUTH
	var item_size := Vector2(122, 144)
	for index: int in _pack_items.size():
		var item := _pack_items[index]
		var start := 0.42 + float(index) * 0.65
		var motion := clampf((_elapsed - start) / 0.9, 0.0, 1.0)
		var travel := smoothstep(0.0, 1.0, motion)
		item.size = item_size * lerpf(1.0, 0.48, travel)
		item.position = (size * PACK_POINTS[index]).lerp(target, travel) - item.size * 0.5
		item.modulate.a = 1.0 - smoothstep(0.73, 1.0, motion)
	%HomeFrame.modulate.a = smoothstep(PACK_DURATION, PACK_DURATION + 0.55, _elapsed)

func _say(file: String) -> void:
	%Voice.stop()
	if _muted:
		return
	var path := ART + file + ".mp3"
	if ResourceLoader.exists(path, "AudioStream"):
		%Voice.stream = load(path) as AudioStream
		%Voice.play()

func _texture(file: String) -> Texture2D:
	var path := ART + file
	return load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
