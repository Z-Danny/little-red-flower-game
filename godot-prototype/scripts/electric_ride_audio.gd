extends Node

const Journey = preload("res://scripts/journey_audio.gd")
const LOCAL := "res://assets/electric_ride/sound/"
const EXISTING := "res://assets/configured_runner/audio/"
const COMMON := "res://assets/journey_sfx/"
const CUES := {
	"pull": LOCAL+"tape-out.wav", "rewind": LOCAL+"tape-in.wav",
	"turn": LOCAL+"dial.wav", "seat": LOCAL+"seat.wav", "flip": LOCAL+"flip.wav",
	"start": LOCAL+"start.wav", "inspect": COMMON+"hint.wav",
	"basket": EXISTING+"cue-bottle-place.wav", "buckle": EXISTING+"cue-belt-click.wav",
	"fabric": EXISTING+"cue-cloth-move.wav", "foot": EXISTING+"cue-shoe-set.wav",
	"tap": EXISTING+"cue-metal-tap.wav", "pickup": COMMON+"pickup.wav",
	"correct": COMMON+"correct.wav", "wrong": COMMON+"wrong.wav"
}
var ambient := AudioStreamPlayer.new()
var action := AudioStreamPlayer.new()
var feedback := AudioStreamPlayer.new()
var bed_path := ""

func _ready() -> void:
	for player: AudioStreamPlayer in [ambient,action,feedback]:
		player.bus = Journey.FX
		player.playback_type = Journey.playback_type()
		add_child(player)
	action.volume_db = -4
	feedback.volume_db = -11
	ambient.volume_db = -15

func location(raining: bool) -> void:
	var path := EXISTING+("loop-rain-window.wav" if raining else "ambient-outdoor.wav")
	if path == bed_path: return
	bed_path = path
	var stream := load(path).duplicate() as AudioStreamWAV
	stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
	stream.loop_begin = 0
	stream.loop_end = roundi(stream.get_length()*stream.mix_rate)
	ambient.stream = stream
	ambient.play()

func play(cue: String) -> void:
	var player := feedback if cue in ["correct","wrong"] else action
	player.stream = load(CUES[cue])
	player.play()

func freeze(value: bool) -> void:
	for player: AudioStreamPlayer in [ambient,action,feedback]:
		player.stream_paused = value

func stop_all() -> void:
	for player: AudioStreamPlayer in [ambient,action,feedback]:
		player.stop()
	bed_path = ""
