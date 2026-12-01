extends RefCounted
## Island construction spends little red flowers earned in normal play.
##
## Facility costs and art live in res://data/island_construction.json. Flowers are counted
## from this file's own record of normal-play results (best 1-3 per level), not
## from the journey save, so unlock-all test runs never pay for buildings.
## The wallet is shared by all islands: earned minus spent on every island.

const Catalog = preload("res://scripts/level_catalog.gd")
const Save = preload("res://scripts/journey_save.gd")
const DATA := "res://data/island_construction.json"

const LEVEL_BADGES: Array[Texture2D] = [
	preload("res://assets/island_construction/level_badges/level-1.png"),
	preload("res://assets/island_construction/level_badges/level-2.png"),
	preload("res://assets/island_construction/level_badges/level-3.png"),
]

static var _data_cache: Dictionary = {}

var _path: String
var _progress := ConfigFile.new()

func _init(path := "user://island-construction-v1.cfg") -> void:
	_path = path
	if _path.is_empty():
		return
	var error := _progress.load(_path)
	if error != OK and error != ERR_FILE_NOT_FOUND:
		_progress = ConfigFile.new()
		push_warning("Could not read island construction (%s)." % error_string(error))

static func islands() -> Dictionary:
	if _data_cache.is_empty():
		_data_cache = Catalog.read_json(DATA).get("islands", {})
	return _data_cache

static func supports_island(island_id: String) -> bool:
	return islands().has(island_id)

static func island_ids() -> Array[String]:
	var ids: Array[String] = []
	for id: String in islands():
		ids.append(id)
	return ids

static func level_badge(level: int) -> Texture2D:
	return LEVEL_BADGES[level - 1] if level > 0 and level <= LEVEL_BADGES.size() else null

## Art for the facility built last (or the empty plot before the first build).
static func art_for(island_id: String, stage: int) -> Texture2D:
	var island: Dictionary = islands().get(island_id, {})
	var stages: Array = island.get("stages", [])
	var path := str(island.get("empty_art", ""))
	if stage > 0 and not stages.is_empty():
		path = str(stages[mini(stage, stages.size()) - 1].get("art", ""))
	return _texture(path)

static func plot_for(island_id: String) -> Texture2D:
	return _texture(str(islands().get(island_id, {}).get("plot", "")))

static func _texture(path: String) -> Texture2D:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D

## Record a normal-play win. Keeps the best flower count per level.
func record_clear(profile_id: String, level_id: String, catalog: Catalog, flowers := 1) -> bool:
	if level_id.is_empty() or catalog.runner_for(level_id).is_empty():
		return false
	flowers = clampi(flowers, 0, 3)
	if flowers == 0:
		return false
	var earned := _earned(profile_id)
	if int(earned.get(level_id, 0)) >= flowers:
		return true
	earned[level_id] = flowers
	return _store(profile_id, {"earned": earned})

## Call before any new results can be written, once per profile. Old files
## either predate construction (journey flowers are the source) or kept a
## per-island list of cleared levels (only those levels count, at their saved
## journey flowers). Later unlock-all results never pass through this method.
func migrate_existing_clears(profile_id: String, catalog: Catalog, progress: Save) -> bool:
	if _progress.get_value(profile_id, "flowers_migrated", false) == true:
		return true
	var had_clear_lists: bool = _progress.get_value(profile_id, "legacy_migrated", false) == true
	var trusted: Dictionary = {}
	if had_clear_lists:
		for key in _legacy_clear_keys(profile_id):
			var value: Variant = _progress.get_value(profile_id, key)
			if value is PackedStringArray:
				for id in value:
					trusted[id] = true
	var earned := _earned(profile_id)
	for id in catalog.playable_ids():
		if had_clear_lists and not trusted.has(id):
			continue
		var flowers := progress.flowers_for(id)
		if flowers > int(earned.get(id, 0)):
			earned[id] = flowers
	var updates := {"earned": earned, "flowers_migrated": true, "legacy_migrated": true}
	for key in _legacy_clear_keys(profile_id):
		updates[key] = null
	return _store(profile_id, updates)

func flowers_earned(profile_id: String) -> int:
	var total := 0
	for value: Variant in _earned(profile_id).values():
		total += clampi(int(value), 0, 3)
	return total

func flowers_spent(profile_id: String) -> int:
	var total := 0
	for island_id: String in islands():
		var stages: Array = islands()[island_id].get("stages", [])
		var built := _stage(profile_id, island_id, stages.size())
		for index in built:
			total += int(stages[index].get("cost", 0))
	return total

func flowers_available(profile_id: String) -> int:
	return maxi(0, flowers_earned(profile_id) - flowers_spent(profile_id))

## Facility levels built across every district, for the ranking.
func progress(profile_id: String) -> Dictionary:
	var built := 0
	var total := 0
	for island_id: String in islands():
		var count: int = islands()[island_id].get("stages", []).size()
		total += count
		built += _stage(profile_id, island_id, count)
	return {"built": built, "total": total}

func status(profile_id: String, catalog: Catalog, island_id := "campus") -> Dictionary:
	if not supports_island(island_id):
		return {}
	var island: Dictionary = islands()[island_id]
	var planned: Array = island.get("stages", [])
	var stage := _stage(profile_id, island_id, planned.size())
	var expansion_first: bool = island.get("expansion_first", false)
	var facility_level := maxi(0, stage - int(expansion_first))
	var earned := _earned(profile_id)
	var playable := _playable_stops(catalog, island_id)
	var clear_count := 0
	var island_flowers := 0
	for id in playable:
		var flowers := clampi(int(earned.get(id, 0)), 0, 3)
		island_flowers += flowers
		if flowers > 0:
			clear_count += 1
	var stages: Array[Dictionary] = []
	for index in planned.size():
		var item: Dictionary = planned[index].duplicate()
		item["built"] = index < stage
		stages.append(item)
	var next: Dictionary = planned[stage] if stage < planned.size() else {}
	var available := flowers_available(profile_id)
	var cost := int(next.get("cost", 0))
	return {
		"island_id": island_id,
		"title": str(island.get("title", "")),
		"site_label": str(island.get("site_label", island.get("title", ""))),
		"expansion_first": expansion_first,
		"facility_level": facility_level,
		"facility": str(island.get("facility", "")),
		"clear_count": clear_count,
		"playable_count": playable.size(),
		"island_flowers": island_flowers,
		"stage": stage,
		"stage_count": planned.size(),
		"stage_title": str(planned[stage - 1].get("title", "")) if stage > 0 else "",
		"next_title": str(next.get("title", "")),
		"next_cost": cost,
		"next_action": str(next.get("action", "建造" if facility_level == 0 else "升级")),
		"flowers_available": available,
		"can_build": not next.is_empty() and available >= cost,
		"stages": stages,
	}

func build(profile_id: String, catalog: Catalog, island_id := "campus") -> bool:
	var current := status(profile_id, catalog, island_id)
	return current.get("can_build", false) and _store(profile_id, {_stage_key(island_id): int(current.stage) + 1})

func medals(profile_id: String, catalog: Catalog) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for island_id: String in islands():
		var current := status(profile_id, catalog, island_id)
		if current.stages.is_empty():
			continue
		var island_name := str(current.title).trim_suffix("安全岛")
		var facility: String = current.facility
		var first_facility: String = current.stages[0].title if facility.is_empty() else facility
		var completion := "建成%s的全部设施。" % current.title if facility.is_empty() else "将%s升至满级。" % facility
		result.append(_medal(island_id, island_name + "开工", "建成%s的%s。" % [current.title, first_facility], mini(current.stage, 1), 1))
		result.append(_medal(island_id, island_name + "守护者", completion, current.stage, current.stage_count))
		if current.playable_count > 0:
			result.append(_medal(island_id, island_name + "全通", "通过%s当前全部可玩关卡。" % current.title, current.clear_count, current.playable_count))
	return result

static func _medal(island_id: String, title: String, description: String, completed: int, target: int) -> Dictionary:
	return {
		"island_id": island_id,
		"title": title,
		"description": description,
		"earned": target > 0 and completed >= target,
		"progress": "%d / %d" % [completed, target] if target > 0 else "",
	}

func reset_progress(profile_id: String) -> bool:
	if not _progress.has_section(profile_id):
		return true
	var updates: Dictionary = {}
	for key in _progress.get_section_keys(profile_id):
		if key != "legacy_migrated" and key != "flowers_migrated":
			updates[key] = null
	return _store(profile_id, updates)

static func _playable_stops(catalog: Catalog, island_id: String) -> Array[String]:
	var ids: Array[String] = []
	for stop: Dictionary in catalog.map_for(island_id).get("stops", []):
		if not catalog.runner_for(stop.id).is_empty():
			ids.append(stop.id)
	return ids

## "stage" and "<island>_stage" keep the keys used before construction moved
## to data, so facilities built in older saves stay built.
static func _stage_key(island_id: String) -> String:
	return "stage" if island_id == "campus" else island_id + "_stage"

func _legacy_clear_keys(profile_id: String) -> Array[String]:
	var keys: Array[String] = []
	if _progress.has_section(profile_id):
		for key in _progress.get_section_keys(profile_id):
			if key == "cleared" or key.ends_with("_cleared"):
				keys.append(key)
	return keys

func _stage(profile_id: String, island_id: String, max_stage: int) -> int:
	var value: Variant = _progress.get_value(profile_id, _stage_key(island_id), 0)
	return clampi(value, 0, max_stage) if value is int else 0

func _earned(profile_id: String) -> Dictionary:
	var value: Variant = _progress.get_value(profile_id, "earned", {})
	return value.duplicate() if value is Dictionary else {}

func _store(profile_id: String, updates: Dictionary) -> bool:
	if updates.is_empty():
		return true
	var previous: Dictionary = {}
	for key: String in updates:
		previous[key] = _progress.get_value(profile_id, key) if _progress.has_section_key(profile_id, key) else null
		_progress.set_value(profile_id, key, updates[key])
	if _save():
		return true
	for key: String in previous:
		_progress.set_value(profile_id, key, previous[key])
	return false

func _save() -> bool:
	if _path.is_empty():
		return true
	var error := _progress.save(_path + ".tmp")
	if error == OK:
		error = DirAccess.rename_absolute(_path + ".tmp", _path)
	if error != OK:
		push_warning("Could not save island construction (%s)." % error_string(error))
	return error == OK
