extends Control
## Optional silent or subtitled short before a safety-choice stage.

signal finished
signal started

const Painted = preload("res://scripts/painted_chrome.gd")
const BUTTON_ART := preload("res://assets/safety_choices/button.webp")

var _clip: Dictionary
var _muted := false
var _still := false
var _suspended := false
var _started := false
var _ended := false
var _caption_index := 0
var _elapsed := 0.0

static func is_valid(clip: Variant) -> bool:
	if not clip is Dictionary or not clip.get("video") is String or not clip.get("title") is String or not clip.get("synopsis") is String:
		return false
	if not clip.video.begins_with("res://") or not clip.video.ends_with(".ogv") or not clip.get("captions") is Array:
		return false
	if not clip.get("autoplay", false) is bool:
		return false
	if not clip.get("poster", "") is String or not clip.get("painted_frame", false) is bool or not clip.get("action_art", "") is String:
		return false
	if not clip.get("full_bleed", false) is bool:
		return false
	if not clip.get("scene_stage", false) is bool:
		return false
	if clip.has("duration"):
		var duration: Variant = clip.duration
		if not (duration is float or duration is int) or not is_finite(float(duration)) or float(duration) <= 0.0:
			return false
	var previous := -1.0
	for caption: Variant in clip.captions:
		if not caption is Dictionary or not (caption.get("at") is float or caption.get("at") is int) or not caption.get("text") is String:
			return false
		var at := float(caption.at)
		if not is_finite(at) or at < 0.0 or at <= previous:
			return false
		previous = at
	return true

func configure(clip: Dictionary, muted: bool, still := false) -> void:
	_clip = clip
	_muted = muted
	_still = still

func _ready() -> void:
	%ClipTitle.text = _clip.title
	%Synopsis.text = _clip.synopsis
	_style_clip_controls()
	var film := $Curtain/Contents/Film as AspectRatioContainer
	if _clip.get("scene_stage", false):
		_layout_scene_film(film)
	elif _clip.get("full_bleed", false):
		_cover_with_film(film)
	%PlayClip.pressed.connect(_play_stream)
	%ContinueClip.pressed.connect(_finish)
	%Video.finished.connect(_finish)
	%Video.volume = 0.0 if _muted else 1.0
	var poster: String = _clip.get("poster", "")
	if not poster.is_empty() and ResourceLoader.exists(poster, "Texture2D"):
		%Poster.texture = ResourceLoader.load(poster, "Texture2D")
	if not _still and ResourceLoader.exists(_clip.video, "VideoStream"):
		%Video.stream = ResourceLoader.load(_clip.video, "VideoStream")
	var frame: Texture2D = %Video.get_video_texture() if %Video.stream != null else %Poster.texture
	if frame != null and frame.get_width() > 0 and frame.get_height() > 0:
		film.ratio = float(frame.get_width()) / frame.get_height()
	if %Video.stream == null:
		_show_fallback()
	elif _clip.get("autoplay", false):
		_play_stream.call_deferred()
	focus_action()
	set_process(false)

func _layout_scene_film(film: AspectRatioContainer) -> void:
	var curtain := $Curtain as Panel
	var matte := StyleBoxFlat.new()
	matte.bg_color = Color("2a1d17")
	curtain.add_theme_stylebox_override("panel", matte)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	curtain.offset_top = 86.0
	film.reparent(curtain, false)
	film.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	film.offset_bottom = 754.0
	$Curtain/Contents.hide()
	%Slate.hide()
	%Poster.modulate = Color.WHITE

	var footer := Panel.new()
	footer.name = "FilmFooter"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var paper := StyleBoxFlat.new()
	paper.bg_color = Color("fff1d4")
	paper.border_color = Color("b28257")
	paper.set_border_width_all(2)
	paper.set_corner_radius_all(17)
	footer.add_theme_stylebox_override("panel", paper)
	curtain.add_child(footer)
	footer.position = Vector2(14, 764)
	footer.size = Vector2(548, 149)

	var caption := %CaptionPanel as PanelContainer
	caption.reparent(footer, false)
	caption.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	caption.position = Vector2(13, 2)
	caption.size = Vector2(522, 65)
	caption.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	%Caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	%Caption.add_theme_color_override("font_color", Color("452821"))
	%Caption.add_theme_font_size_override("font_size", 24)

	var actions := %Actions as HBoxContainer
	actions.reparent(footer, false)
	actions.position = Vector2(13, 70)
	actions.size = Vector2(522, 60)
	actions.alignment = BoxContainer.ALIGNMENT_END
	%PlayClip.custom_minimum_size = Vector2(146, 60)
	%ContinueClip.custom_minimum_size = Vector2(146, 60)
	%ContinueClip.text = "跳过"

func _cover_with_film(film: AspectRatioContainer) -> void:
	var curtain := $Curtain as Panel
	var matte := StyleBoxFlat.new()
	matte.bg_color = Color("183d2e")
	curtain.add_theme_stylebox_override("panel", matte)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	film.reparent(curtain, false)
	film.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$Curtain/Contents.hide()
	var actions := %Actions as HBoxContainer
	actions.reparent(film.get_node("Screen"), false)
	actions.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	actions.offset_left = 22.0
	actions.offset_right = -22.0
	actions.offset_top = -85.0
	actions.offset_bottom = -25.0
	actions.alignment = BoxContainer.ALIGNMENT_END
	%CaptionPanel.offset_left = 22.0
	%CaptionPanel.offset_right = -22.0
	%CaptionPanel.offset_top = -105.0
	%CaptionPanel.offset_bottom = -105.0

func _style_clip_controls() -> void:
	var painted: bool = _clip.get("painted_frame", false)
	var button_art: Texture2D = BUTTON_ART
	if painted:
		var curtain := $Curtain as Panel
		curtain.offset_top = 134.0
		var frame := curtain.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		frame.bg_color = Color("183d2e")
		frame.border_color = Color("d7ad61")
		frame.set_border_width_all(2)
		curtain.add_theme_stylebox_override("panel", frame)
		var caption := %CaptionPanel as PanelContainer
		var plate := caption.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		plate.bg_color = Color("173b2dee")
		caption.add_theme_stylebox_override("panel", plate)
		%Caption.add_theme_color_override("font_color", Color("fff4da"))
		var path: String = _clip.get("action_art", "")
		if not path.is_empty() and ResourceLoader.exists(path, "Texture2D"):
			button_art = ResourceLoader.load(path, "Texture2D")
	for button: Button in [%PlayClip, %ContinueClip]:
		Painted.action(button, button_art)
		if not painted:
			continue
		button.custom_minimum_size = Vector2(200, 54)
		var focus := StyleBoxFlat.new()
		focus.draw_center = false
		focus.border_color = Color("f1cb77")
		focus.set_border_width_all(2)
		focus.set_corner_radius_all(11)
		button.add_theme_stylebox_override("focus", focus)
		if button_art == BUTTON_ART:
			continue
		for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
			var style := button.get_theme_stylebox(state) as StyleBoxTexture
			for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
				style.set_texture_margin(side, 14.0)
			style.content_margin_top = 0.0
			style.content_margin_bottom = 0.0

func focus_action() -> void:
	var action: Button = %PlayClip if %PlayClip.visible else %ContinueClip
	action.grab_focus()

func set_suspended(suspended: bool) -> void:
	if suspended == _suspended:
		return
	_suspended = suspended
	%Video.paused = suspended
	if not suspended and not _started and %PlayClip.visible and _clip.get("autoplay", false):
		_play_stream.call_deferred()

func _play_stream() -> void:
	if _suspended or _started or _ended: return
	%Video.play()
	if not %Video.is_playing():
		_show_fallback()
		return
	_started = true
	%Slate.hide()
	%Poster.modulate = Color.WHITE
	%PlayClip.hide()
	%ContinueClip.grab_focus()
	set_process(true)
	started.emit()

func _show_fallback() -> void:
	%PlayClip.hide()
	%ContinueClip.text = "进入关卡" if _still else "继续剧情"
	%ContinueClip.grab_focus()

func _process(delta: float) -> void:
	if _suspended: return
	_elapsed += delta
	var position: float = %Video.stream_position
	if position > 0.0 and not %Video.visible:
		%Poster.hide()
		%Video.show()
	while _caption_index < _clip.captions.size() and float(_clip.captions[_caption_index].at) <= position:
		%Caption.text = _clip.captions[_caption_index].text
		%CaptionPanel.visible = not %Caption.text.is_empty()
		_caption_index += 1
	if _clip.has("duration") and _elapsed >= float(_clip.duration) + 2.0:
		_finish()

func _finish() -> void:
	if _suspended or _ended: return
	_ended = true
	%Video.stop()
	set_process(false)
	finished.emit()
