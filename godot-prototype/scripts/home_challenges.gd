extends RefCounted
## Resolve the homepage's latest journey and completed learning entries.

const Catalog = preload("res://scripts/level_catalog.gd")
const Save = preload("res://scripts/journey_save.gd")
const LESSONS := "res://assets/settlement_ui/lessons.json"
const MESSAGES := "res://data/home_messages.json"

var _path: String
var _choices := ConfigFile.new()

func _init(path := "user://home-challenges-v1.cfg") -> void:
	_path = path
	if _path.is_empty():
		return
	var error := _choices.load(path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_choices = ConfigFile.new()
		push_warning("Could not read homepage choices (%s)." % error_string(error))

func resume_level(profile_id: String, catalog: Catalog, progress: Save) -> String:
	var last := str(_choices.get_value(profile_id, "last_level", ""))
	var status := catalog.status_for(last, progress)
	if status == "available":
		return last
	if status == "complete":
		var next := catalog.next_for(last, progress)
		if not next.is_empty():
			return next
		var map := catalog.map_for(str(catalog.entry_for(last).get("island_id", "")))
		for stop: Dictionary in map.get("stops", []):
			if catalog.status_for(stop.id, progress) == "available":
				return stop.id
	var replay := last if status == "complete" else ""
	for id in catalog.playable_ids():
		status = catalog.status_for(id, progress)
		if status == "available":
			return id
		if status == "complete" and replay.is_empty():
			replay = id
	return replay

func remember_level(profile_id: String, level_id: String) -> bool:
	if level_id.is_empty():
		return false
	if _choices.get_value(profile_id, "last_level", "") == level_id:
		return true
	_choices.set_value(profile_id, "last_level", level_id)
	return _save()

func has_started(profile_id: String) -> bool:
	return not str(_choices.get_value(profile_id, "last_level", "")).is_empty()

func guide_entries(catalog: Catalog, progress: Save) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var lessons: Dictionary = Catalog.read_json(LESSONS).get("levels", {})
	for id in catalog.playable_ids():
		if progress.flowers_for(id) == 0:
			continue
		var entry := catalog.entry_for(id)
		var lesson: Dictionary = lessons.get(id, {})
		var summary := _copy(entry, "knowledge")
		if summary.is_empty():
			summary = _copy(lesson, "summary")
		if summary.is_empty():
			summary = _copy(entry, "description")
		if not summary.is_empty():
			result.append({"title": _copy(entry, "title"), "summary": summary, "completed": true})
	return result

## Newest first. Messages come from data so updates (new levels, a district
## that needs fixing) can be announced without code changes.
func messages(profile_id: String) -> Array[Dictionary]:
	var read := _read_messages(profile_id)
	var result: Array[Dictionary] = []
	for item: Variant in Catalog.read_json(MESSAGES).get("messages", []):
		if not item is Dictionary or _copy(item, "id").is_empty():
			continue
		var entry: Dictionary = item.duplicate()
		entry["read"] = read.has(_copy(item, "id"))
		result.append(entry)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _copy(a, "date") > _copy(b, "date"))
	return result

func unread_count(profile_id: String) -> int:
	var unread := 0
	for entry in messages(profile_id):
		if not entry.read:
			unread += 1
	return unread

func mark_messages_read(profile_id: String) -> bool:
	var read := _read_messages(profile_id)
	var before := read.size()
	for entry in messages(profile_id):
		if not entry.read:
			read.append(_copy(entry, "id"))
	if read.size() == before:
		return true
	_choices.set_value(profile_id, "read_messages", read)
	return _save()

func _read_messages(profile_id: String) -> PackedStringArray:
	var value: Variant = _choices.get_value(profile_id, "read_messages", PackedStringArray())
	return value.duplicate() if value is PackedStringArray else PackedStringArray()

func reset_progress(profile_id: String) -> bool:
	if not _choices.has_section(profile_id):
		return true
	_choices.erase_section(profile_id)
	return _save()

static func _copy(record: Dictionary, key: String) -> String:
	var value: Variant = record.get(key, "")
	return value.strip_edges() if value is String else ""

func _save() -> bool:
	if _path.is_empty():
		return true
	var error := _choices.save(_path + ".tmp")
	if error == OK:
		error = DirAccess.rename_absolute(_path + ".tmp", _path)
	if error != OK:
		push_warning("Could not save homepage choices (%s)." % error_string(error))
	return error == OK
