extends SceneTree
## godot --headless --path godot-prototype --script res://tests/island_construction_test.gd

const Construction = preload("res://scripts/island_construction.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const Save = preload("res://scripts/journey_save.gd")
var _failures := 0

func _initialize() -> void:
	var catalog := Catalog.new()
	_check(Construction.supports_island("campus") and Construction.supports_island("home"), "islands come from the data file")
	_check(not Construction.supports_island("traffic"), "islands without data have no construction")
	for island_id in Construction.island_ids():
		var stages: Array = Construction.islands()[island_id].stages
		_check(Construction.plot_for(island_id) != null and Construction.art_for(island_id, 0) != null, "%s plot and empty art load" % island_id)
		for index in stages.size():
			_check(int(stages[index].get("cost", 0)) > 0 and Construction.art_for(island_id, index + 1) != null, "%s stage %d has cost and art" % [island_id, index + 1])

	var campus: Array[String] = []
	for stop: Dictionary in catalog.map_for("campus").stops:
		if not catalog.runner_for(stop.id).is_empty():
			campus.append(stop.id)
	_check(campus.size() >= 2, "campus has playable levels")

	var build := Construction.new("")
	var profile := "p"
	var first_cost := int(Construction.islands().campus.stages[0].cost)
	_check(not build.status(profile, catalog, "campus").can_build, "nothing to build without flowers")
	build.record_clear(profile, campus[0], catalog, 1)
	build.record_clear(profile, campus[0], catalog, 1)
	_check(build.flowers_earned(profile) == 1, "replaying at the same score does not pay twice")
	build.record_clear(profile, campus[0], catalog, 3)
	build.record_clear(profile, campus[0], catalog, 2)
	_check(build.flowers_earned(profile) == 3, "a better score pays only the difference")
	build.record_clear(profile, campus[1], catalog, 3)
	var state := build.status(profile, catalog, "campus")
	_check(state.flowers_available == 6 and state.clear_count == 2 and state.island_flowers == 6, "status reports flowers and clears")
	_check(state.facility == "校园应急站" and state.stage_count == 3, "campus construction upgrades one facility to level three")
	_check(state.can_build == (6 >= first_cost), "can_build compares wallet with cost")
	_check(build.build(profile, catalog, "campus"), "first facility builds")
	state = build.status(profile, catalog, "campus")
	_check(state.stage == 1 and state.flowers_available == 6 - first_cost, "building spends its cost")
	var home_cost := int(Construction.islands().home.stages[0].cost)
	_check(build.status(profile, catalog, "home").flowers_available == 6 - first_cost, "the wallet is shared across islands")
	_check(build.status(profile, catalog, "home").can_build == (6 - first_cost >= home_cost), "home uses the shared wallet")
	_check(build.build(profile, catalog, "campus"), "the same facility upgrades to level two")
	state = build.status(profile, catalog, "campus")
	_check(state.stage == 2 and state.flowers_available == 0, "level two spends four more flowers")
	_check(not build.build(profile, catalog, "campus") and build.status(profile, catalog, "campus").stage == 2, "insufficient flowers leave the upgrade and balance unchanged")
	var extra := 0
	for id in catalog.playable_ids():
		if id in [campus[0], campus[1]]:
			continue
		build.record_clear(profile, id, catalog, 3)
		extra += 3
		if extra == 9:
			break
	_check(build.build(profile, catalog, "campus"), "the facility can upgrade to level three")
	state = build.status(profile, catalog, "campus")
	_check(state.stage == 3 and state.flowers_available == 3 and not state.can_build and state.next_title.is_empty(), "max level leaves the exact balance and hides further upgrades")
	_check(not build.build(profile, catalog, "campus") and build.flowers_available(profile) == 3, "max level rejects another purchase")
	_check(build.reset_progress(profile) and build.flowers_earned(profile) == 0 and build.status(profile, catalog, "campus").stage == 0, "reset clears flowers and buildings")

	# Old files with per-island clear lists: only listed levels count, at their journey flowers.
	var path := "user://construction-migrate-%d.cfg" % OS.get_process_id()
	var old := ConfigFile.new()
	old.set_value(profile, "legacy_migrated", true)
	old.set_value(profile, "cleared", PackedStringArray([campus[0]]))
	old.set_value(profile, "stage", 1)
	old.save(path)
	var journey := Save.new("")
	journey.claim(campus[0], 1.0, 100.0)
	journey.claim(campus[1], 1.0, 100.0)
	var migrated := Construction.new(path)
	_check(migrated.migrate_existing_clears(profile, catalog, journey), "legacy file migrates")
	_check(migrated.flowers_earned(profile) == 3, "only levels in the old clear list count")
	_check(migrated.status(profile, catalog, "campus").stage == 1, "facilities built before stay built")
	var reopened := Construction.new(path)
	_check(reopened.flowers_earned(profile) == 3 and reopened.migrate_existing_clears(profile, catalog, journey) and reopened.flowers_earned(profile) == 3, "migration is saved and runs once")
	reopened.record_clear(profile, campus[1], catalog, 3)
	_check(reopened.build(profile, catalog, "campus"), "a legacy level-one site can upgrade")
	reopened = Construction.new(path)
	_check(reopened.status(profile, catalog, "campus").stage == 2 and reopened.flowers_available(profile) == 0, "the upgrade and remaining balance survive reopening")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

	print("island construction: %s" % ("ok" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures else 0)

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)
