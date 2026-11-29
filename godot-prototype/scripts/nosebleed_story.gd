extends Control

signal finished
signal outro_finished
signal voice_requested(file: String)
signal voice_stopped

const UI = preload("res://scripts/nosebleed_ui.gd")
const MEDIA := UI.ASSETS + "story-v2/"
const CREAM := Color("fff2d5")
const MUTED := Color("efe3c4")
const INTRO_VIDEO_SIZE := UI.DESIGN
const INTRO_STILLS := MEDIA + "intro-photohead-"
const SECOND_BEAT := 7.0
const INTRO_LENGTH := 16.0
const OUTRO_LENGTH := 8.5

enum Beat { HIDDEN, PROMPT, INTRO, READY, OUTRO, OUTRO_READY }

var _surface: Control
var _frame: Control
var _picture: TextureRect
var _video: VideoStreamPlayer
var _title: Label
var _caption: Label
var _next: Button
var _skip: Button
var _beat := Beat.HIDDEN
var _elapsed := 0.0
var _intro_part := 0
var _suspended := false
var _reduced := false
var _muted := false

func _ready() -> void:
	_surface = UI.layer(self)
	_surface.name = "StoryLayout"

	_frame = Control.new()
	_frame.name = "StoryboardFrame"
	_frame.mouse_filter = MOUSE_FILTER_IGNORE
	_frame.clip_contents = true
	UI.place(_surface, _frame, Rect2(Vector2.ZERO, UI.DESIGN))
	_picture = UI.image(_frame, Rect2(), "")
	_picture.name = "StoryboardArt"
	_video = VideoStreamPlayer.new()
	_video.name = "IntroVideo"
	_video.expand = true
	_video.volume_db = -80.0
	_video.mouse_filter = MOUSE_FILTER_IGNORE
	_frame.add_child(_video)
	_video.hide()

	var backing := UI.image(_surface, Rect2(26, 774, 524, 226), UI.UI_ART + "story-caption.webp")
	backing.stretch_mode = TextureRect.STRETCH_SCALE
	backing.name = "StoryCaptionArt"
	_title = UI.caption(_surface, Rect2(48, 792, 480, 43), "", 31, CREAM)
	_title.name = "BeatTitle"
	_caption = UI.caption(_surface, Rect2(48, 842, 480, 65), "", 22, MUTED, true)
	_caption.name = "BeatCaption"
	for label: Label in [_title, _caption]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.set_meta(&"page_layout_selectable", true)
		label.set_meta(&"page_layout_dynamic_text", true)

	_skip = UI.button(_surface, Rect2(361, 923, 166, 58), "跳过介绍", _ready_to_start)
	_skip.name = "SkipStory"
	_next = UI.button(_surface, Rect2(155, 923, 266, 58), "", _continue, true)
	_next.name = "NextBeat"
	get_viewport().size_changed.connect(_layout_frame, CONNECT_DEFERRED)
	stop()

static func prefers_reduced_motion(requested: bool) -> bool:
	if requested or not OS.has_feature("web"):
		return requested
	var browser := JavaScriptBridge.get_interface("window")
	if browser != null and browser.matchMedia != null:
		var preference: Variant = browser.matchMedia("(prefers-reduced-motion: reduce)")
		if preference != null:
			return bool(preference.matches)
	return false

func start(reduce_motion: bool, muted: bool) -> void:
	_reduced = reduce_motion
	_muted = muted
	var navigator := JavaScriptBridge.get_interface("navigator") if OS.has_feature("web") else null
	if not _muted and navigator != null and navigator.userActivation != null and not bool(navigator.userActivation.hasBeenActive):
		_present(Beat.PROMPT, INTRO_STILLS + "collision.webp", "跑道上的碰撞",
			"看看小宇怎么了。", "播放介绍")
	else:
		_begin_intro()

func start_outro() -> void:
	_present(Beat.OUTRO, MEDIA + "recovered.webp", "伤处都处理好了",
		"鼻血止住了，两处擦伤也盖好了。\n小宇先留在医务室休息，老师会继续留意。")
	if _picture.texture == null:
		_set_picture(UI.ASSETS + "result.webp")
	voice_requested.emit("outro")

func stop() -> void:
	_beat = Beat.HIDDEN
	_stop_video()
	voice_stopped.emit()
	set_process(false)
	hide()

func set_suspended(suspended: bool) -> void:
	_suspended = suspended
	_skip.disabled = suspended
	_next.disabled = suspended
	_video.paused = suspended
	set_process(not suspended and _beat in [Beat.INTRO, Beat.OUTRO])

func focus_action() -> void:
	if _next.is_visible_in_tree():
		_next.grab_focus()
	elif _skip.is_visible_in_tree():
		_skip.grab_focus()

func _begin_intro() -> void:
	_intro_part = 0
	_present(Beat.INTRO, INTRO_STILLS + "collision.webp", "跑道上的碰撞",
		"小宇在操场和同学撞到一起，鼻子流血，\n膝盖和手肘也擦伤了。")
	_skip.show()
	var path := MEDIA + "intro-photohead.ogv"
	if not _reduced and ResourceLoader.exists(path, "VideoStream"):
		_video.stream = load(path) as VideoStream
		_video.play()
		_video.paused = _suspended
	voice_requested.emit("intro-incident")
	focus_action()

func _show_second_beat() -> void:
	_intro_part = 2
	_title.text = "到医务室帮小宇"
	_caption.text = "老师带小宇到医务室，校医已经检查过了。\n请先帮他止住鼻血，再处理两处擦伤。"
	_set_picture(INTRO_STILLS + "escort.webp")
	voice_requested.emit("intro-task")

func _ready_to_start() -> void:
	if _beat != Beat.INTRO or _suspended:
		return
	_stop_video()
	voice_stopped.emit()
	_present(Beat.READY, INTRO_STILLS + "ready.webp", "轮到你来帮忙",
		"先处理鼻血，再处理膝盖和手肘的擦伤。", "开始处置")
	if _picture.texture == null:
		_set_picture(INTRO_STILLS + "escort.webp")

func _continue() -> void:
	if _suspended:
		return
	match _beat:
		Beat.PROMPT:
			_begin_intro()
		Beat.READY:
			stop()
			finished.emit()
		Beat.OUTRO_READY:
			stop()
			outro_finished.emit()

func _present(beat: Beat, photo: String, title: String,
		caption: String, action := "") -> void:
	_beat = beat
	_elapsed = 0.0
	_set_picture(photo)
	_picture.scale = Vector2.ONE
	_layout_frame()
	_title.text = title
	_caption.text = caption
	_skip.hide()
	_next.text = action
	_next.visible = not action.is_empty()
	show()
	set_suspended(_suspended)
	if _next.visible and not _suspended:
		_next.grab_focus()

func _opening_is_visible() -> bool:
	return _beat in [Beat.PROMPT, Beat.INTRO, Beat.READY]

func _layout_frame() -> void:
	var bounds := Rect2(34, 107, 508, 650)
	var full_bleed := _opening_is_visible()
	if full_bleed:
		# Keep the artwork at the viewport edges while the controls stay in the fitted HUD.
		var hud_transform := _surface.get_global_transform_with_canvas()
		if is_zero_approx(hud_transform.determinant()):
			return
		bounds = hud_transform.affine_inverse() * get_viewport_rect()
	_frame.position = bounds.position
	_frame.size = bounds.size
	if full_bleed:
		_fit_cover(_video, INTRO_VIDEO_SIZE)
		if _picture.texture != null:
			_fit_cover(_picture, _picture.texture.get_size())
	else:
		_picture.position = Vector2.ZERO
		_picture.size = bounds.size

func _fit_cover(art: Control, source_size: Vector2) -> void:
	var window := _frame.size
	var cover := maxf(window.x / source_size.x, window.y / source_size.y)
	# Tilt the landscape crop toward the faces in these portrait compositions.
	var vertical := 0.34 if window.x > window.y else 0.5
	art.size = source_size * cover
	art.position = (window - art.size) * Vector2(0.5, vertical)

func _set_picture(path: String) -> void:
	_picture.texture = load(path) as Texture2D if ResourceLoader.exists(path, "Texture2D") else null
	if _opening_is_visible() and _picture.texture != null:
		_fit_cover(_picture, _picture.texture.get_size())

func _stop_video() -> void:
	_video.stop()
	_video.stream = null
	_video.hide()

func _process(delta: float) -> void:
	_elapsed += delta
	match _beat:
		Beat.INTRO:
			_video.visible = _video.stream != null and _video.stream_position > 0.03
			if _elapsed >= INTRO_LENGTH:
				_ready_to_start()
			elif _intro_part < 2 and _elapsed >= SECOND_BEAT:
				_show_second_beat()
			elif _intro_part == 0 and _elapsed >= 2.8:
				_intro_part = 1
				if _video.stream == null:
					_set_picture(INTRO_STILLS + "injured.webp")
		Beat.OUTRO:
			if not _reduced:
				_picture.pivot_offset = _picture.size * 0.5
				_picture.scale = Vector2.ONE * lerpf(1.0, 1.055, minf(_elapsed / OUTRO_LENGTH, 1.0))
			if _elapsed >= OUTRO_LENGTH:
				_beat = Beat.OUTRO_READY
				_next.text = "查看结果"
				_next.show()
				_next.grab_focus()
				set_process(false)
