extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited

const Catalog = preload("res://scripts/level_catalog.gd")
const Chrome = preload("res://scripts/painted_chrome.gd")
const HuntModal = preload("res://scripts/hunt_runner/hunt_modal.gd")
const BACK = preload("res://assets/hunt_runner/shared/ui/back.webp")
const HINT = preload("res://assets/hunt_runner/shared/ui/hint.webp")
const PAUSE = preload("res://assets/hunt_runner/shared/ui/pause.webp")
const AUDIO_PATH := "res://assets/classroom_comic/audio/"
const SHOTS_PER_PAGE := 4
const INK := Color("242321")

enum Cover { NONE, PAUSED, HINT }

var _entry: Dictionary
var _story: Dictionary
var _pages: Array[Texture2D] = []
var _shot := 0
var _route := ""
var _feedback := ""
var _retry := false
var _feedback_speaker := ""
var _elapsed := 0.0
var _window_active := true
var _audio_unlocked := false
var _reactions: Dictionary = {}
var _terminal := false
var _reduced_motion := false
var _cover := Cover.NONE
var _wipe: Tween
var _modal: HuntModal

@onready var _art: TextureRect = %ComicPage
@onready var _balloon: Control = %Balloon
@onready var _bubble_copy: PanelContainer = %BalloonCopy
@onready var _tail: Control = %Tail
@onready var _inspect: Button = %InspectArt
@onready var _previous: Button = %Previous
@onready var _primary: Button = %Advance
@onready var _secondary: Button = %Alternate
@onready var _pause: Button = %Pause
@onready var _hint: Button = %Hint
@onready var _music: AudioStreamPlayer = %ComicMusic
@onready var _turn_sound: AudioStreamPlayer = %PageSound
@onready var _reaction_sound: AudioStreamPlayer = %ReactionSound

func configure(entry: Dictionary) -> void:
	_entry = entry

func _ready() -> void:
	_story = Catalog.read_json(str(_entry.get("content_path", "res://data/classroom_comic.json")))
	_reduced_motion = bool(_entry.get("reduced_motion", false))
	%Title.text = str(_entry.get("title", %Title.text))
	Chrome.hud(%Back, BACK, "返回地图")
	Chrome.hud(_hint, HINT, "剧情提示")
	Chrome.hud(_pause, PAUSE, "暂停（Esc）")
	%Back.pressed.connect(_leave)
	_hint.pressed.connect(_show_cover.bind(Cover.HINT))
	_pause.pressed.connect(_show_cover.bind(Cover.PAUSED))
	_previous.pressed.connect(_retreat)
	_primary.pressed.connect(_advance)
	_secondary.pressed.connect(_choose.bind(1))
	_inspect.pressed.connect(_choose.bind(0))
	_art.resized.connect(_position_balloon)
	_bubble_copy.resized.connect(_tail.queue_redraw)
	_tail.draw.connect(_draw_tail)
	_modal = HuntModal.new()
	add_child(_modal)
	_modal.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal.build()
	_modal.resumed.connect(_close_cover)
	_modal.restarted.connect(_start)
	_modal.back_requested.connect(_leave)
	for page: Dictionary in _story.get("pages", []):
		_pages.append(load(page.texture) as Texture2D)
	var wanted_pages := ceili(float(_story.get("shots", []).size()) / SHOTS_PER_PAGE)
	if wanted_pages == 0 or wanted_pages != _pages.size() or _pages.has(null):
		set_process(false)
		%HUD.process_mode = Node.PROCESS_MODE_DISABLED
		_modal.show_error("漫画没有全部载入，请返回地图。")
		return
	_load_audio()
	_start()

func _load_audio() -> void:
	var track := load(AUDIO_PATH + "music.ogg") as AudioStreamOggVorbis
	if track != null:
		track = track.duplicate() as AudioStreamOggVorbis
		track.loop = true
		_music.stream = track
	_turn_sound.stream = load(AUDIO_PATH + "page.ogg") as AudioStream
	for cue in ["correct", "wrong", "nod"]:
		_reactions[cue] = load(AUDIO_PATH + cue + ".ogg") as AudioStream
	_audio_unlocked = not OS.has_feature("web")

func _process(delta: float) -> void:
	if not _terminal and _cover == Cover.NONE and _window_active:
		_elapsed += delta

func _input(event: InputEvent) -> void:
	if not is_node_ready() or (_audio_unlocked and _window_active):
		return
	var pressed: bool = (
		(event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed)
		or (event is InputEventScreenTouch and event.pressed)
		or (event is InputEventKey and event.pressed and not event.echo)
	)
	if pressed:
		_audio_unlocked = true
		_window_active = true
		_sync_music()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_window_active = false
		if is_node_ready():
			_stop_reactions()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_window_active = true
	else:
		return
	if is_node_ready():
		_sync_music()

func _sync_music() -> void:
	var play_music := _audio_unlocked and _window_active and _cover == Cover.NONE and not _terminal
	if play_music and _music.stream != null and not _music.playing:
		_music.play()
	if _music.playing:
		_music.stream_paused = not play_music

func _stop_reactions() -> void:
	_turn_sound.stop()
	_reaction_sound.stop()

func _play_turn() -> void:
	if _audio_unlocked and _window_active and _turn_sound.stream != null:
		_turn_sound.play()

func _play_reaction(cue: String) -> void:
	if _audio_unlocked and _window_active and _reactions.get(cue) is AudioStream:
		_reaction_sound.stream = _reactions[cue]
		_reaction_sound.play()

func _unhandled_input(event: InputEvent) -> void:
	if _terminal or _pages.is_empty() or not event.is_action_pressed(&"ui_cancel"):
		return
	if _cover == Cover.NONE:
		_show_cover(Cover.PAUSED)
	else:
		_close_cover()
	get_viewport().set_input_as_handled()

func _start() -> void:
	_shot = 0
	_route = ""
	_feedback = ""
	_retry = false
	_elapsed = 0.0
	_stop_reactions()
	_close_cover()
	_render_shot(false)

func _page_index() -> int:
	return floori(float(_shot) / SHOTS_PER_PAGE)

func _current_shot() -> Dictionary:
	return _story.shots[_shot]

func _interaction() -> Dictionary:
	return _current_shot().get("interaction", {})

func _choice_ready() -> bool:
	return _feedback.is_empty() and not _interaction().is_empty()

func _revealing() -> bool:
	return _wipe != null and _wipe.is_running()

func _render_shot(animate: bool) -> void:
	var page_index := _page_index()
	var page_art := _pages[page_index]
	var material := _art.material as ShaderMaterial
	var panel := _shot % SHOTS_PER_PAGE
	if _wipe != null:
		_wipe.kill()
	if _art.texture != page_art:
		_art.texture = page_art
		var cuts: Array = _story.pages[page_index].cuts
		material.set_shader_parameter("split_left", Vector3(cuts[0][0], cuts[1][0], cuts[2][0]))
		material.set_shader_parameter("split_right", Vector3(cuts[0][1], cuts[1][1], cuts[2][1]))
		material.set_shader_parameter("revealed", 0.0)
	var goal := float(panel + 1)
	_render_copy()
	if animate and not _reduced_motion:
		_balloon.hide()
		_inspect.hide()
		_previous.disabled = true
		_primary.disabled = true
		_secondary.disabled = true
		_wipe = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_wipe.tween_property(material, "shader_parameter/revealed", goal, 0.30)
		_wipe.tween_callback(_reveal_controls)
	else:
		material.set_shader_parameter("revealed", goal)
		_reveal_controls()

func _reveal_controls() -> void:
	_balloon.show()
	_inspect.visible = _choice_ready() and _interaction().has("art_area")
	_previous.disabled = not _can_retreat()
	_primary.disabled = false
	_secondary.disabled = false
	_position_balloon()

func _render_copy() -> void:
	var shot := _current_shot()
	var routes: Dictionary = shot.get("routes", {})
	var cue: Dictionary = routes.get(_route, shot)
	var options: Array = _interaction().get("options", [])
	var prompt := ""
	var action := "继续"
	if not _feedback.is_empty():
		cue = {"speaker": _feedback_speaker, "line": _feedback}
	elif _choice_ready():
		action = str(options[0].label)
		prompt = str(_interaction().prompt)
	%Speaker.text = str(cue.speaker)
	%Line.text = str(cue.line)
	%Prompt.text = prompt
	_primary.text = action
	_previous.visible = not _choice_ready()
	_previous.disabled = not _can_retreat()
	_secondary.visible = _choice_ready() and options.size() > 1
	_inspect.visible = _choice_ready() and _interaction().has("art_area")
	if _secondary.visible:
		_secondary.text = str(options[1].label)
	_art.accessibility_name = "%s。%s" % [cue.speaker, cue.line]
	_position_balloon()

func _position_balloon() -> void:
	if _art.texture == null:
		return
	var texture_size := _art.texture.get_size()
	var scale_factor := minf(_art.size.x / texture_size.x, _art.size.y / texture_size.y)
	var extent := texture_size * scale_factor
	if extent.x <= 0.0 or extent.y <= 0.0:
		return
	var offset := (_art.size - extent) * 0.5
	var art_area: Array = _interaction().get("art_area", [])
	if art_area.size() == 4:
		_inspect.position = offset + extent * Vector2(art_area[0], art_area[1])
		_inspect.size = extent * Vector2(art_area[2], art_area[3])
	var shot := _current_shot()
	var side := str(shot.get("bubble", "left"))
	var placement: Array = shot.get("balloon_layout", [0.035 if side == "left" else 0.325, 0.64, 0.43])
	var fraction_x := float(placement[0])
	var fraction_width := float(placement[1])
	var end_x := fraction_x + fraction_width
	var cuts: Array = _story.pages[_page_index()].cuts
	var panel := _shot % SHOTS_PER_PAGE
	var top := 0.0
	var bottom := 1.0
	if panel > 0:
		var start: Array = cuts[panel - 1]
		top = maxf(lerpf(start[0], start[1], fraction_x), lerpf(start[0], start[1], end_x))
	if panel < SHOTS_PER_PAGE - 1:
		var finish: Array = cuts[panel]
		bottom = minf(lerpf(finish[0], finish[1], fraction_x), lerpf(finish[0], finish[1], end_x))
	var width := extent.x * fraction_width
	var line: Label = %Line
	var speaker: Label = %Speaker
	var line_font := line.get_theme_font("font")
	var line_height := ceilf(line_font.get_multiline_string_size(line.text, HORIZONTAL_ALIGNMENT_LEFT, width - 24.0, line.get_theme_font_size("font_size"), -1, TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE).y)
	var height := line_height + speaker.get_theme_font("font").get_height(speaker.get_theme_font_size("font_size")) + 14.0
	_bubble_copy.size = Vector2(width, height)
	_bubble_copy.set_deferred("size", Vector2(width, height))
	var vertical := maxf(3.0, ((bottom - top) * extent.y - height - 12.0) * float(placement[2]))
	_balloon.position = offset + Vector2(extent.x * fraction_x, extent.y * top + vertical)
	_tail.queue_redraw()

func _draw_tail() -> void:
	if _art.texture == null:
		return
	var extent := _bubble_copy.size
	var tail_right := str(_current_shot().get("bubble", "left")) == "left"
	var start := Vector2(extent.x - 43.0 if tail_right else 22.0, extent.y - 4.0)
	var tip := start + Vector2(28.0 if tail_right else -9.0, 14.0)
	var stop := start + Vector2(18.0, 0.0)
	_tail.draw_colored_polygon(PackedVector2Array([start, tip, stop]), Color("fffdfa"))
	_tail.draw_polyline(PackedVector2Array([start, tip, stop]), INK, 2.0, true)

func _can_retreat() -> bool:
	return _shot > 0 or not _feedback.is_empty()

func _retreat() -> void:
	if _cover != Cover.NONE or _terminal or _revealing() or _choice_ready() or not _can_retreat():
		return
	if _feedback.is_empty():
		_shot -= 1
	else:
		_feedback = ""
		_retry = false
	if _interaction().get("type") == "route":
		_route = ""
	_stop_reactions()
	_play_turn()
	_render_shot(false)
	_primary.grab_focus()

func _advance() -> void:
	if _cover != Cover.NONE or _terminal or _revealing():
		return
	if _choice_ready():
		_choose(0)
		return
	if _retry:
		_feedback = ""
		_retry = false
		_render_copy()
		return
	if _shot == _story.shots.size() - 1:
		_terminal = true
		_music.stop()
		_stop_reactions()
		finished.emit(true, _elapsed)
		return
	_feedback = ""
	_shot += 1
	_play_turn()
	_render_shot(true)

func _choose(index: int) -> void:
	if _cover != Cover.NONE or not _choice_ready() or _revealing():
		return
	var option: Dictionary = _interaction().options[index]
	_route = str(option.get("route", _route))
	_feedback = str(option.get("reply", ""))
	_feedback_speaker = str(option.get("speaker", "旁白"))
	_retry = not bool(option.get("valid", true))
	_play_reaction("wrong" if _retry else "correct")
	if _feedback.is_empty():
		_shot += 1
		_render_shot(true)
	else:
		_render_copy()
		var seconds := float(option.get("wait_seconds", 0.0))
		if seconds > 0.0:
			_primary.text = "等小宇点头…"
			_previous.disabled = true
			_primary.disabled = true
			_wipe = create_tween()
			_wipe.tween_interval(seconds)
			_wipe.tween_callback(_finish_wait.bind(str(option.after_wait)))
	_primary.grab_focus()

func _finish_wait(line: String) -> void:
	_feedback = line
	_play_reaction("nod")
	_render_copy()
	_reveal_controls()
	_primary.grab_focus()

func _show_cover(mode: Cover) -> void:
	if _terminal:
		return
	_cover = mode
	_stop_reactions()
	_sync_music()
	%HUD.process_mode = Node.PROCESS_MODE_DISABLED
	if _revealing():
		_wipe.pause()
	match mode:
		Cover.PAUSED:
			_modal.show_pause("可以继续看故事，也可以从第一页重新开始。", true)
		Cover.HINT:
			_modal.show_notice("剧情提示", str(_story.hint))

func _close_cover() -> void:
	_cover = Cover.NONE
	_sync_music()
	_modal.hide()
	%HUD.process_mode = Node.PROCESS_MODE_INHERIT
	if _wipe != null and _wipe.is_valid():
		_wipe.play()
	_primary.grab_focus()

func _leave() -> void:
	if _terminal:
		return
	_terminal = true
	_music.stop()
	_stop_reactions()
	exited.emit()
