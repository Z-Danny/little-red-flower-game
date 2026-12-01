extends RefCounted
## Keep the original Godot prototype save path and the oil-fire section. The
## web edition's separate player archive is not read or modified here.

const SAVE_FILE := "user://prototype-progress-v1.cfg"
const MERGED_STOPS := {
	"lift-contact-practice": ["lift-wait", "historical_lift_wait_credit"],
	"first-aid-nosebleed": ["first-aid-abrasion", "historical_abrasion_credit"],
	"bedroom-night-check-v2": ["charging-bedroom", "historical_charging_credit"],
	"quake-bedroom-v2": ["typhoon-home", "historical_typhoon_credit"],
	"storm-street-check-v2": ["rain-street-preparation-v1", "historical_rain_street_credit"],
}

var _path: String
var _config := ConfigFile.new()

func _init(path: String = SAVE_FILE) -> void:
	_path = path
	if path.is_empty():
		return
	var error := _config.load(path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_config = ConfigFile.new()
		push_warning("Could not read Godot progress (%s)." % error_string(error))

func memory_copy():
	var copy = get_script().new("")
	copy._config.parse(_config.encode_to_text())
	return copy

static func score_for(elapsed_seconds: float, reference_seconds: float, fixed_reward: int = 0) -> int:
	if not is_finite(elapsed_seconds) or elapsed_seconds < 0.0:
		return 0
	if fixed_reward >= 1 and fixed_reward <= 3:
		return fixed_reward
	if not is_finite(reference_seconds) or reference_seconds <= 0.0:
		return 0
	if elapsed_seconds <= reference_seconds * 0.5:
		return 3
	if elapsed_seconds <= reference_seconds * 0.8:
		return 2
	return 1

func flowers_for(level_id: String) -> int:
	var flowers := _stored_flowers(level_id)
	var legacy: Array = MERGED_STOPS.get(level_id, [])
	if not legacy.is_empty():
		return maxi(flowers, _stored_flowers(legacy[0]))
	return flowers

func _stored_flowers(level_id: String) -> int:
	var value: Variant = _config.get_value(level_id, "flowers", 0)
	if not (value is int):
		return 0
	return clampi(value, 0, 3)

func _historical_credit(level_id: String, retired_id: String, credit_key: String) -> int:
	var retired := _stored_flowers(retired_id)
	var saved: Variant = _config.get_value(level_id, credit_key, -1)
	return mini(saved, retired) if saved is int and saved >= 0 else mini(retired, _stored_flowers(level_id))

func total(level_ids: Array[String]) -> int:
	var flowers := 0
	var retired_ids: Array[String] = []
	for id: String in MERGED_STOPS:
		if level_ids.has(id):
			var legacy: Array = MERGED_STOPS[id]
			retired_ids.append(legacy[0])
			flowers += _historical_credit(id, legacy[0], legacy[1])
	for id in level_ids:
		if id not in retired_ids:
			flowers += flowers_for(id)
	return flowers

func claim(level_id: String, elapsed_seconds: float, reference_seconds: float, fixed_reward: int = 0) -> Dictionary:
	var score := score_for(elapsed_seconds, reference_seconds, fixed_reward)
	var previous := flowers_for(level_id)
	var award := maxi(0, score - previous)
	if score == 0 or level_id.is_empty():
		return {"score": 0, "delta": 0, "best": previous, "saved": false}
	var best: Variant = _config.get_value(level_id, "best_seconds", INF)
	if not (best is float or best is int) or not is_finite(float(best)) or float(best) < 0.0:
		best = INF
	var legacy: Array = MERGED_STOPS.get(level_id, [])
	if not legacy.is_empty() and _stored_flowers(legacy[0]) > 0:
		# Freeze the credit from the two old stops before updating the combined best.
		_config.set_value(level_id, legacy[1], _historical_credit(level_id, legacy[0], legacy[1]))
	_config.set_value(level_id, "flowers", maxi(score, previous))
	if fixed_reward == 0:
		_config.set_value(level_id, "best_seconds", minf(float(best), elapsed_seconds))
	var error := _write(_config)
	if error != OK:
		push_warning("Could not write Godot progress (%s)." % error_string(error))
	return {
		"score": score,
		"delta": award,
		"best": flowers_for(level_id),
		"saved": not _path.is_empty() and error == OK and (not OS.has_feature("web") or OS.is_userfs_persistent()),
	}

func reset() -> Error:
	# Only the current Godot file. Keep settings, downloaded art and Web-edition
	# player archives separate. Commit to memory only after the write succeeds.
	var empty := ConfigFile.new()
	var error := _write(empty)
	if error == OK: _config = empty
	return error

func _write(config: ConfigFile) -> Error:
	if _path.is_empty():
		return OK
	var error := config.save(_path + ".tmp")
	if error == OK: error = DirAccess.rename_absolute(_path + ".tmp", _path)
	return error
