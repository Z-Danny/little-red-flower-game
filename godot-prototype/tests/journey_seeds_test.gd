extends SceneTree
## godot --headless --path godot-prototype --script res://tests/journey_seeds_test.gd

const Seeds = preload("res://scripts/journey_seeds.gd")
var _failures := 0

func _initialize() -> void:
	var seeds := Seeds.new("")
	var p := "p"
	var t := 1_000_000
	_check(seeds.start == 10 and seeds.max_seeds == 10 and seeds.refill_seconds == 1800, "rules come from data")
	_check(seeds.count(p, t) == 10 and seeds.seconds_to_next(p, t) == 0, "a new player starts full with ten seeds")
	_check(seeds.spend(p, -1, t) and seeds.count(p, t) == 9, "a level start spends one seed")
	_check(seeds.seconds_to_next(p, t + 600) == 1200, "the refill clock starts when the wallet drops below full")
	_check(seeds.count(p, t + 1799) == 9 and seeds.count(p, t + 1800) == 10, "one seed returns after thirty minutes")
	for i in 10:
		seeds.spend(p, -1, t + 2000)
	_check(seeds.count(p, t + 2000) == 0 and not seeds.spend(p, -1, t + 2000), "an empty wallet refuses to spend")
	_check(seeds.count(p, t + 2000 + 1800 * 3 + 5) == 3, "several seeds refill after a long wait")
	_check(seeds.count(p, t + 2000 + 1800 * 50) == 10, "refill stops at the cap")
	_check(seeds.add(p, 5, t + 2000 + 1800 * 50) and seeds.count(p, t + 2000 + 1800 * 50) == 15, "rewards may exceed the cap")
	_check(seeds.reset_progress(p) and seeds.count(p, t) == 10, "reset restores the starting seeds")
	_check(seeds.count(p, t) == 10 and seeds.count(p, t - 5000) == 10, "a clock moved backwards does not break the wallet")
	print("journey seeds: %s" % ("ok" if _failures == 0 else "%d failures" % _failures))
	quit(1 if _failures else 0)

func _check(condition: bool, label: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + label)
