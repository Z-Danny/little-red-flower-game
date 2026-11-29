extends SceneTree
## godot --headless --path godot-prototype --script res://tests/journey_ranking_test.gd

const Profiles = preload("res://scripts/journey_profiles.gd")
const Construction = preload("res://scripts/island_construction.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
var _failures := 0

func _initialize() -> void:
	var folder := "user://ranking-test-%d" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(folder)
	var catalog := Catalog.new()
	var ids := catalog.playable_ids()
	var campus: Array[String] = []
	for stop: Dictionary in catalog.map_for("campus").stops:
		if not catalog.runner_for(stop.id).is_empty():
			campus.append(stop.id)
	var profiles := Profiles.new(folder.path_join("profiles.cfg"), folder)
	profiles.save_profile("小林", "", true)
	var builder: String = profiles.active_id
	var build := Construction.new("")
	# The default player earns more flowers but builds nothing.
	var default_save := Profiles.new(folder.path_join("profiles.cfg"), folder)
	default_save.switch_to(Profiles.DEFAULT)
	var flowers_only := default_save.current_save()
	for id in campus.slice(0, 3):
		flowers_only.claim(id, 1.0, 100.0)
	build.record_clear(builder, campus[0], catalog, 3)
	_check(build.build(builder, catalog, "campus"), "the builder builds one level")
	var rows := profiles.rows(ids, profiles.current_save(), build)
	_check(rows.size() == 2 and rows[0].id == builder and rows[0].built == 1 and rows[0].rank == 1, "construction progress ranks above flowers")
	_check(rows[1].flowers == 9 and rows[1].built == 0 and rows[1].rank == 2, "flowers break ties only after construction")
	_check(rows[0].built_total == build.progress(builder).total and rows[0].built_total > 0, "rows report the total facility levels")
	_check(profiles.rows(ids, profiles.current_save(), build, "class").is_empty(), "class scope stays empty until a class is set")
	_check(profiles.rows(ids, profiles.current_save(), build, "local").size() == 2, "local scope lists every player on this device")
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("journey ranking: %s" % ("ok" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures else 0)

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)
