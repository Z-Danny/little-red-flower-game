extends Node

const DIRECTORY := "res://assets/night_ride/sound/"
const EFFECTS := "res://assets/journey_sfx/"
var ambience := AudioStreamPlayer.new()
var action := AudioStreamPlayer.new()
var feedback := AudioStreamPlayer.new()
var streams := {}

func _ready() -> void:
	for player in [ambience, action, feedback]:
		player.bus = &"JourneyEffects"
		add_child(player)
	ambience.volume_db = -24
	action.volume_db = -9
	feedback.volume_db = -15
	for cue in ["street","idle","door","webbing","tighten","window","lock","brake","scooter"]:
		var stream := load(DIRECTORY + cue + ".wav") as AudioStreamWAV
		if cue in ["street","idle"]:
			stream = stream.duplicate()
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
			stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
		streams[cue] = stream
	for cue in ["ride-click","correct","wrong","pickup","putback"]:
		streams[cue] = load(EFFECTS + cue + ".wav")

func bed(cue: String) -> void:
	if ambience.stream != streams[cue]:
		ambience.stream = streams[cue]
		ambience.play()

func play(cue: String) -> void:
	var player := feedback if cue in ["correct","wrong"] else action
	player.stream = streams[cue]
	player.play()

func pause_audio(frozen: bool) -> void:
	for player in [ambience,action,feedback]:
		player.stream_paused = frozen

func restart() -> void:
	for player in [ambience,action,feedback]:
		player.stop()
		player.stream = null
