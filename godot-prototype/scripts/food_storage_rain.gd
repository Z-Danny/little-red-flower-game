extends Node

const FIRST_STRIKE := 3.2
const STRIKE_PERIOD := 10.6
const THUNDER_DELAY := 0.075
const RAIN_VOLUME := -11.5

var _material: ShaderMaterial
var _active: Callable
var _video: VideoStreamPlayer
var _rain: AudioStreamPlayer
var _rumble: AudioStreamPlayer
var _thunder: AudioStreamPlayer
var _started := false
var _running := false
var _frame_visible := false
var _storm := false
var _reduced_motion := false
var _storm_time := 0.0
var _last_thunder := -1
var _rain_duck := 0.0
var _door_animates := false

func configure(backdrop: TextureRect, settings: Dictionary, active: Callable, muted: bool, reduced_motion: bool) -> void:
	var video_path := str(settings.get("video", ""))
	var panes: Variant = settings.get("panes")
	if not panes is Array or panes.size() != 2 or not ResourceLoader.exists(video_path, "VideoStream"):
		set_process(false)
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_active = active
	_material = backdrop.material as ShaderMaterial
	var thunder_path := str(settings.get("thunder", ""))
	_storm = not thunder_path.is_empty()
	_reduced_motion = reduced_motion
	_material.set_shader_parameter("storm_enabled", _storm)
	_material.set_shader_parameter("rain_window_left", _bounds(panes[0]))
	_material.set_shader_parameter("rain_window_right", _bounds(panes[1]))
	_door_animates = _load_door(settings.get("door", {}))
	_video = VideoStreamPlayer.new()
	_video.name = "WindowVideo"
	_video.expand = true
	# The backdrop shader places the decoded picture; this control only decodes it.
	_video.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_video.self_modulate.a = 0.0
	_video.loop = true
	_video.stream = load(video_path) as VideoStream
	add_child(_video)
	if not muted:
		_rain = _load_loop(str(settings.get("audio", "")), "WindowRain", RAIN_VOLUME)
		_rumble = _load_loop(str(settings.get("rumble", "")), "RollingThunder", -3.0)
		if _storm and ResourceLoader.exists(thunder_path, "AudioStream"):
			_thunder = AudioStreamPlayer.new()
			_thunder.name = "Thunder"
			_thunder.bus = &"JourneyEffects"
			_thunder.volume_db = -1.5
			_thunder.stream = load(thunder_path) as AudioStream
			add_child(_thunder)

func _bounds(pane: Array) -> Vector4:
	return Vector4(float(pane[0]), float(pane[1]), float(pane[2]), float(pane[3]))

func _load_door(settings: Dictionary) -> bool:
	var leaf_path := str(settings.get("leaf", ""))
	var opening_path := str(settings.get("opening", ""))
	var bounds: Variant = settings.get("bounds")
	if not bounds is Array or bounds.size() != 4 or not ResourceLoader.exists(leaf_path, "Texture2D") or not ResourceLoader.exists(opening_path, "Texture2D"):
		return false
	_material.set_shader_parameter("door_leaf", load(leaf_path) as Texture2D)
	_material.set_shader_parameter("door_opening", load(opening_path) as Texture2D)
	_material.set_shader_parameter("door_bounds", _bounds(bounds))
	return true

func _load_loop(path: String, node_name: String, volume: float) -> AudioStreamPlayer:
	if not ResourceLoader.exists(path, "AudioStreamWAV"):
		return null
	var loop := (load(path) as AudioStreamWAV).duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_begin = 0
	loop.loop_end = roundi(loop.get_length() * loop.mix_rate)
	var player := AudioStreamPlayer.new()
	player.name = node_name
	player.bus = &"JourneyEffects"
	player.volume_db = volume
	player.stream = loop
	add_child(player)
	return player

func _process(delta: float) -> void:
	if _video == null:
		return
	var running: bool = _active.call()
	if running and not _started:
		_started = true
		_video.play()
		if _rain != null:
			_rain.play()
		if _rumble != null:
			_rumble.play()
	if not _started:
		return
	if running != _running:
		_running = running
		_video.paused = not running
		if _rain != null:
			_rain.stream_paused = not running
		if _rumble != null:
			_rumble.stream_paused = not running
		if _thunder != null:
			_thunder.stream_paused = not running
	if not _frame_visible and _video.stream_position > 0.05:
		_frame_visible = true
		_material.set_shader_parameter("scene_video", _video.get_video_texture())
		_material.set_shader_parameter("video_ready", true)
	if running and _storm:
		_update_storm(delta)

func _update_storm(delta: float) -> void:
	_storm_time += delta
	_rain_duck = maxf(0.0, _rain_duck - delta)
	var after_first_strike := _storm_time - FIRST_STRIKE
	var thunder_index := floori((after_first_strike - THUNDER_DELAY) / STRIKE_PERIOD)
	if thunder_index > _last_thunder:
		_last_thunder = thunder_index
		if _thunder != null:
			_thunder.play()
			_rain_duck = 1.1
	if _rain != null:
		_rain.volume_db = RAIN_VOLUME - 7.0 * smoothstep(0.0, 0.7, _rain_duck)
	if _rumble != null:
		_rumble.volume_db = -3.0 - 4.0 * smoothstep(0.0, 0.7, _rain_duck)
	if _reduced_motion:
		return
	var phase := fposmod(after_first_strike, STRIKE_PERIOD)
	var flash := smoothstep(0.0, 0.08, phase) * (1.0 - smoothstep(0.15, 0.60, phase)) if after_first_strike >= 0.0 else 0.0
	var lamp_phase := fposmod(_storm_time, 8.3)
	var power_sag := smoothstep(0.9, 1.48, lamp_phase) * (1.0 - smoothstep(2.1, 2.9, lamp_phase))
	var late_sag := smoothstep(5.5, 6.0, lamp_phase) * (1.0 - smoothstep(6.4, 7.2, lamp_phase))
	var lamp := clampf(0.95 - power_sag * 0.92 - late_sag * 0.76 + 0.04 * sin(_storm_time * 2.7), 0.0, 1.0)
	_material.set_shader_parameter("storm_flash", flash)
	_material.set_shader_parameter("lamp_level", lamp)
	if _door_animates:
		var gust := fposmod(_storm_time, 6.6)
		var swing := smoothstep(0.65, 1.26, gust) * (1.0 - smoothstep(1.84, 2.60, gust))
		var rebound := 0.79 * smoothstep(2.84, 3.36, gust) * (1.0 - smoothstep(3.72, 4.31, gust))
		_material.set_shader_parameter("door_angle", deg_to_rad(47.0) * maxf(swing, rebound))
