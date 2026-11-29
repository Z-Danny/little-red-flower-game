extends Control

signal brief_finished
signal coach_finished
signal outro_finished

enum Phase { HIDDEN, PROMPT, BRIEF, READY, COACH, OUTRO, RESULT }

const UI = preload("res://scripts/nosebleed_ui.gd")
const CATALOG = preload("res://scripts/level_catalog.gd")
const AUDIO = preload("res://scripts/journey_audio.gd")
const COACH := "res://assets/food_market/coach-photohead.webp"
const HANDS := "res://assets/cpr_runner/hands-chest.svg"
const PADS := "res://assets/configured_runner/art/levels/aed-cooperation/diagram.png"
const MEDIA := "res://assets/adult_aid_story/"
const THEME = preload("res://theme/storybook.tres")
const CREAM := Color("fff2d5")
const MUTED := Color("efe3c4")
const GOLD := Color("efd29a")
const TITLES := {
	"cpr": ["广场上有人倒下", "分工呼救，马上按压", "按在胸骨下半部", "轮到你来施救"],
	"aed": ["AED 送到了", "开机，按图示贴电极片", "清场，听设备提示", "轮到你来操作 AED"],
}

var _surface: Control
var _shade: ColorRect
var _art_frame: Control
var _poster: TextureRect
var _video: VideoStreamPlayer
var _diagram: TextureRect
var _coach: TextureRect
var _footer: Control
var _location: Label
var _title: Label
var _caption: Label
var _skip: Button
var _action: Button
var _voice: AudioStreamPlayer
var _browser_voice: JavaScriptObject
var _ignore_audio_rejection: JavaScriptObject
var _muted := false
var _phase := Phase.HIDDEN
var _kind := ""
var _lines: Dictionary = {}
var _index := 0
var _elapsed := 0.0
var _duration := 0.0
var _reduced := false
var _suspended := false
var _handover_started := false
var _coach_motion: Tween

func _ready() -> void:
	name = "AdultAidStory"
	theme = THEME
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_surface = UI.layer(self)
	_surface.mouse_filter = MOUSE_FILTER_STOP
	_surface.offset_top = 88
	_shade = ColorRect.new()
	_shade.color = Color(0.035, 0.06, 0.05, 0.44)
	_shade.mouse_filter = MOUSE_FILTER_IGNORE
	_surface.add_child(_shade)
	_shade.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_art_frame = Control.new()
	_art_frame.mouse_filter = MOUSE_FILTER_IGNORE
	_art_frame.clip_contents = true
	UI.place(_surface, _art_frame, Rect2(18, 6, 540, 634))
	_poster = UI.image(_art_frame, Rect2(0, 0, 540, 634), "")
	_poster.name = "StoryPoster"
	_video = VideoStreamPlayer.new()
	_video.name = "StoryVideo"
	_video.expand = true
	_video.volume_db = -80.0
	_video.mouse_filter = MOUSE_FILTER_IGNORE
	UI.place(_art_frame, _video, Rect2(0, 0, 540, 634))
	_diagram = UI.image(_art_frame, Rect2(311, 16, 206, 251), "")
	_diagram.name = "InstructionDiagram"
	_diagram.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_coach = UI.image(_surface, Rect2(305, 170, 226, 505), COACH)
	_coach.name = "Coach"
	_coach.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED

	_footer = Control.new()
	_footer.mouse_filter = MOUSE_FILTER_IGNORE
	UI.place(_surface, _footer, Rect2(18, 649, 540, 273))
	var frame := UI.image(_footer, Rect2(0, 0, 540, 273), UI.UI_ART + "story-caption.webp")
	frame.stretch_mode = TextureRect.STRETCH_SCALE
	_location = UI.caption(_footer, Rect2(32, 20, 476, 29), "", 18, GOLD)
	_title = UI.caption(_footer, Rect2(32, 52, 476, 44), "", 28, CREAM)
	_caption = UI.caption(_footer, Rect2(32, 100, 476, 87), "", 23, MUTED, true)
	_skip = UI.button(_footer, Rect2(32, 199, 158, 55), "跳过介绍", _offer_ready)
	_action = UI.button(_footer, Rect2(32, 199, 476, 55), "", _advance, true)
	_voice = AudioStreamPlayer.new()
	_voice.name = "StoryVoice"
	_voice.bus = &"JourneyEffects"
	add_child(_voice)
	_voice.playback_type = AUDIO.playback_type()
	stop()

func begin(level: String, reduced: bool, muted: bool) -> void:
	_kind = level
	_lines = CATALOG.read_json(MEDIA + "lines.json")
	_suspended = false
	set_reduced_motion(reduced)
	set_muted(muted)
	if not muted and OS.has_feature("web"):
		_present(Phase.PROMPT, TITLES[_kind][0], "先看现场，再开始操作。", "播放介绍")
		_set_poster(_kind + "-intro")
	else:
		_begin_brief()

func blocks_play() -> bool:
	return _phase != Phase.HIDDEN

func play_coach(voice_id: String, title: String, caption: String) -> void:
	var line := _line(voice_id)
	_present(Phase.COACH, title, line.get("subtitle", caption), "继续练习")
	if not _reduced:
		_coach.pivot_offset = Vector2(113, 505)
		_coach.scale = Vector2.ONE * 0.91
		_coach_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_coach_motion.tween_property(_coach, "scale", Vector2.ONE, 0.24)
	_say(voice_id)

func begin_outro() -> void:
	_present(Phase.OUTRO, "同伴继续胸外按压", _line("outro").get("subtitle", "继续胸外按压，直到急救人员接手。"))
	_handover_started = false
	_art_frame.hide()
	_set_poster("handover")
	_say("outro")
	_duration = maxf(7.0, _duration)

func _show_handover() -> void:
	_handover_started = true
	_title.text = "急救人员到场接手"
	_art_frame.show()
	_play_video("handover")

func stop() -> void:
	_phase = Phase.HIDDEN
	if _coach_motion != null:
		_coach_motion.kill()
	_coach.scale = Vector2.ONE
	_stop_video()
	_stop_voice()
	hide()
	set_process(false)

func set_suspended(paused: bool) -> void:
	var changed := _suspended != paused
	_suspended = paused
	_surface.visible = not paused
	_video.paused = paused
	if changed:
		_voice.stream_paused = paused
		if _browser_voice != null and _browser_voice.hasAttribute("src"):
			if paused:
				_browser_voice.pause()
			elif not bool(_browser_voice.ended):
				_play_browser_voice()
	set_process(not paused and _phase in [Phase.BRIEF, Phase.OUTRO])
	if not paused:
		focus_action()

func set_muted(muted: bool) -> void:
	_muted = muted
	_voice.volume_db = -80.0 if muted else 0.0
	if _browser_voice != null:
		_browser_voice.muted = muted

func set_reduced_motion(requested: bool) -> void:
	_reduced = requested
	if not requested and OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		if browser != null and browser.matchMedia != null:
			var preference: Variant = browser.matchMedia("(prefers-reduced-motion: reduce)")
			_reduced = preference != null and bool(preference.matches)
	if _reduced:
		_stop_video()

func focus_action() -> void:
	if _action.is_visible_in_tree():
		_action.grab_focus()
	elif _skip.is_visible_in_tree():
		_skip.grab_focus()

func _begin_brief() -> void:
	_index = 0
	_set_poster(_kind + "-intro")
	_brief_line()

func _brief_line() -> void:
	var id := "brief-%d" % (_index + 1)
	_present(Phase.BRIEF, TITLES[_kind][_index], _line(id).get("subtitle", ""))
	_skip.show()
	if _kind == "cpr" and _index == 2:
		_show_diagram(HANDS)
	elif _kind == "aed" and _index == 1:
		_show_diagram(PADS)
	if _index == 0:
		_play_video(_kind + "-intro")
	_say(id)
	focus_action()

func _offer_ready() -> void:
	if _phase != Phase.BRIEF or _suspended:
		return
	_present(Phase.READY, TITLES[_kind][3],
		"请旁人拨打 120、取 AED，然后开始胸外按压。" if _kind == "cpr" else "请同伴继续按压。放稳 AED，开机听提示。",
		"开始施救" if _kind == "cpr" else "开始操作")

func _advance() -> void:
	if _suspended:
		return
	match _phase:
		Phase.PROMPT:
			_begin_brief()
		Phase.READY:
			stop()
			brief_finished.emit()
		Phase.COACH:
			stop()
			coach_finished.emit()
		Phase.RESULT:
			stop()
			outro_finished.emit()

func _present(phase: Phase, title: String, caption: String, action := "") -> void:
	if phase != Phase.BRIEF or _phase != Phase.BRIEF:
		_stop_video()
	_stop_voice()
	_phase = phase
	_elapsed = 0.0
	_duration = 3.0
	_title.text = title
	_caption.text = caption
	_location.text = "现场提醒" if phase == Phase.COACH else ("成人心肺复苏演练" if _kind == "cpr" else "成人 AED 协作演练")
	_art_frame.visible = phase not in [Phase.COACH, Phase.READY]
	_diagram.hide()
	_coach.visible = phase == Phase.COACH
	_shade.visible = _coach.visible
	_skip.hide()
	_action.text = action
	_action.visible = not action.is_empty()
	show()
	set_process(not _suspended and phase in [Phase.BRIEF, Phase.OUTRO])
	focus_action()

func _show_diagram(path: String) -> void:
	if ResourceLoader.exists(path, "Texture2D"):
		_diagram.texture = load(path) as Texture2D
		_diagram.show()

func _set_poster(file: String) -> void:
	var path := MEDIA + file + ".webp"
	_poster.texture = load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null

func _play_video(file: String) -> void:
	var path := MEDIA + file + ".ogv"
	if _reduced or not ResourceLoader.exists(path, "VideoStream"):
		return
	_video.stream = load(path) as VideoStream
	_video.play()
	_video.paused = _suspended

func _stop_video() -> void:
	_video.stop()
	_video.stream = null
	_video.hide()

func _line(id: String) -> Dictionary:
	return _lines.get(_kind + "-" + id, {})

func _say(id: String) -> void:
	var path := MEDIA + "voice/" + _kind + "-" + id + ".mp3"
	var stream := load(path) as AudioStream if ResourceLoader.exists(path, "AudioStream") else null
	_duration = maxf(3.0, stream.get_length() + 0.3) if stream != null else 4.0
	if stream == null or _muted:
		return
	if OS.has_feature("web") and not AUDIO.is_wechat() and stream is AudioStreamMP3:
		if _start_browser_voice(stream):
			return
	_voice.stream = stream
	_voice.play()
	if _suspended:
		_voice.stream_paused = true

func _start_browser_voice(stream: AudioStreamMP3) -> bool:
	if _browser_voice == null:
		_browser_voice = JavaScriptBridge.create_object("Audio")
		if _browser_voice == null:
			return false
		# Use the packaged MP3 in the browser's media pipeline, independently of
		# the game mixer's startup when the first story gesture arrives.
		_browser_voice.preload = "auto"
		_browser_voice.muted = _muted
		_ignore_audio_rejection = JavaScriptBridge.create_callback(func(_args: Array) -> void: pass)

	_browser_voice.src = "data:audio/mpeg;base64," + Marshalls.raw_to_base64(stream.data)
	if not _suspended:
		_play_browser_voice()
	return true

func _play_browser_voice() -> void:
	var pending: JavaScriptObject = _browser_voice.play()
	if pending != null:
		pending.catch(_ignore_audio_rejection)

func _stop_voice() -> void:
	_voice.stop()
	if _browser_voice != null:
		_browser_voice.pause()
		_browser_voice.removeAttribute("src")
		_browser_voice.load()

func _exit_tree() -> void:
	if _browser_voice != null:
		_browser_voice.pause()

func _process(delta: float) -> void:
	_elapsed += delta
	if _phase == Phase.OUTRO and not _handover_started and _elapsed >= 2.0:
		_show_handover()
	if _video.stream != null:
		_video.visible = _video.stream_position > 0.05
	if _elapsed < _duration:
		return
	if _phase == Phase.OUTRO:
		_phase = Phase.RESULT
		_action.text = "查看结果"
		_action.show()
		focus_action()
		set_process(false)
	elif _index >= 2:
		_offer_ready()
	else:
		_index += 1
		_brief_line()
