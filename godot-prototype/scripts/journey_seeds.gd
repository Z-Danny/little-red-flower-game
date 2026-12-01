extends RefCounted
## Seeds work like stamina: every level start costs seeds (unlock-all test
## runs are free). Seeds refill over time up to a cap. Rules live in data/journey_economy.json.

const DATA := "res://data/journey_economy.json"

var start := 10
var max_seeds := 10
var refill_seconds := 120
var play_cost := 1
var _path: String
var _store := ConfigFile.new()

func _init(path := "user://journey-seeds-v1.cfg") -> void:
	var file := FileAccess.get_file_as_string(DATA) if FileAccess.file_exists(DATA) else ""
	var parsed: Variant = JSON.parse_string(file) if not file.is_empty() else null
	var rules: Dictionary = parsed.get("seeds", {}) if parsed is Dictionary else {}
	start = int(rules.get("start", start))
	max_seeds = maxi(1, int(rules.get("max", max_seeds)))
	refill_seconds = maxi(1, int(rules.get("refill_minutes", 2)) * 60)
	play_cost = maxi(0, int(rules.get("play_cost", play_cost)))
	_path = path
	if _path.is_empty():
		return
	var error := _store.load(_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_store = ConfigFile.new()
		push_warning("Could not read seeds (%s)." % error_string(error))

static func now() -> int:
	return int(Time.get_unix_time_from_system())

func count(profile_id: String, at := -1) -> int:
	return int(_refilled(profile_id, now() if at < 0 else at).count)

## Seconds until the next seed, or 0 when full.
func seconds_to_next(profile_id: String, at := -1) -> int:
	var t := now() if at < 0 else at
	var state := _refilled(profile_id, t)
	if int(state.count) >= max_seeds:
		return 0
	return maxi(0, int(state.since) + refill_seconds - t)

func spend(profile_id: String, amount := -1, at := -1) -> bool:
	if amount < 0:
		amount = play_cost
	var t := now() if at < 0 else at
	var state := _refilled(profile_id, t)
	if int(state.count) < amount:
		return false
	var since := int(state.since)
	if int(state.count) >= max_seeds:
		since = t # the refill clock starts when the wallet drops below full
	return _save_state(profile_id, int(state.count) - amount, since)

## Ad rewards and daily gifts may exceed the cap.
func add(profile_id: String, amount: int, at := -1) -> bool:
	var t := now() if at < 0 else at
	var state := _refilled(profile_id, t)
	return _save_state(profile_id, int(state.count) + maxi(0, amount), int(state.since))

func reset_progress(profile_id: String) -> bool:
	if not _store.has_section(profile_id):
		return true
	_store.erase_section(profile_id)
	return _save()

func _refilled(profile_id: String, t: int) -> Dictionary:
	var current: int = _store.get_value(profile_id, "count", start)
	var since: int = _store.get_value(profile_id, "since", t)
	if since > t:
		since = t # clock moved backwards
	if current < max_seeds:
		var gained := (t - since) / refill_seconds
		if gained > 0:
			current = mini(max_seeds, current + gained)
			since = t if current >= max_seeds else since + gained * refill_seconds
	else:
		since = t
	return {"count": current, "since": since}

func _save_state(profile_id: String, value: int, since: int) -> bool:
	var old_count: Variant = _store.get_value(profile_id, "count") if _store.has_section_key(profile_id, "count") else null
	var old_since: Variant = _store.get_value(profile_id, "since") if _store.has_section_key(profile_id, "since") else null
	_store.set_value(profile_id, "count", value)
	_store.set_value(profile_id, "since", since)
	if _save():
		return true
	_store.set_value(profile_id, "count", old_count)
	_store.set_value(profile_id, "since", old_since)
	return false

func _save() -> bool:
	if _path.is_empty():
		return true
	var error := _store.save(_path + ".tmp")
	if error == OK:
		error = DirAccess.rename_absolute(_path + ".tmp", _path)
	if error != OK:
		push_warning("Could not save seeds (%s)." % error_string(error))
	return error == OK
