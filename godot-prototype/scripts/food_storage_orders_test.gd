extends SceneTree

const Orders = preload("res://scripts/food_storage_orders.gd")

const FLOOD_PATH := "res://data/flood_kit_orders.json"

var _failures := 0

func _initialize() -> void:
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Orders.PATH))
	_check(Orders.is_valid(content), "configured orders are playable")
	var run := Orders.new(content)
	_check(run.objects.size() == 36 and run.slot_limit == 3 and run.unit == "件", "36 distinct foods and a three-slot checklist")
	_check(run.current_order().target_amount == 3 and run.revealed.is_empty(), "first order needs exactly three items and labels are hidden")
	_check(run.missing_items() == ["鲜奶", "燕麦", "酸奶"], "first order displays the three requested foods")
	var wrong := run.pick("peas")
	_check(wrong.status == "wrong" and wrong.item.storage_label == "不在清单上", "wrong item exposes its order label")
	_check(run.revealed.keys() == ["peas"] and run.selected.is_empty(), "only the rejected item reveals a label")
	_check(run.pick("rice").status == "wrong" and not run.consumed.has("rice"), "an item on a later order remains available")
	_check(run.pick("yoghurt").status == "picked", "correct item enters the tray")
	_check(run.pick("yoghurt").status == "ignored" and run.total_amount == 1, "duplicate pick is ignored")
	_check(run.missing_items() == ["鲜奶", "燕麦"], "the list reflects picks in a different order")
	_check(run.unpick("yoghurt") and run.total_amount == 0, "undo restores the count")
	_check(run.pick("yoghurt").status == "picked" and run.pick("milk").status == "picked", "two requested items enter the tray")
	_check(run.pick("oats").status == "ordered" and run.consumed.has("oats"), "the third requested item completes the order")
	_check(run.current_order().id == "lunch" and run.selected.is_empty() and run.total_amount == 0, "next bag starts with empty slots")
	_check(run.pick("oats").status == "ignored" and run.consumed.size() == 3, "completed items stay packed")
	_check(run.pick("rice").status == "picked" and run.pick("frozen_broccoli").status == "picked", "previously rejected rice enters its own bag")
	_check(run.pick("chicken_breast").status == "ordered" and run.current_order().id == "snack", "lunch items open the final order")
	_check(run.pick("candy").status == "picked" and run.pick("crackers").status == "picked", "snack items enter the tray")
	_check(run.pick("walnuts").status == "finished" and run.is_done() and run.consumed.size() == 9, "all nine listed items complete the three orders")
	_check(run.pick("beans").status == "ignored" and not run.unpick("crackers"), "finished orders can no longer change")
	_check(Orders.new(content).revealed.is_empty(), "replay clears revealed labels")
	_check_flood()
	if _failures == 0:
		print("PASS: food checklist and flood kit orders, wrong-label reveal, reserved slots, undo, bag advance and replay")
	quit(_failures)

func _check_flood() -> void:
	var content: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FLOOD_PATH))
	_check(Orders.is_valid(content), "flood kit orders are playable")
	var invalid := content.duplicate(true)
	invalid.orders[0].required.append("first_aid")
	_check(not Orders.is_valid(invalid), "a required item must belong to the active bag")
	var run := Orders.new(content)
	_check(run.objects.size() == 25 and run.slot_limit == 3 and run.unit == "件", "25 supplies, three slots and counts")
	_check(run.pick("tv-remote").status == "wrong" and run.selected.is_empty(), "distractors never occupy a slot")
	for id: String in ["food", "energy_bar"]:
		_check(run.pick(id).status == "picked", "food enters the first bag: " + id)
	_check(run.pick("canned_food").status == "reserved" and run.total_amount == 2, "the last slot is reserved for drinking water")
	_check(run.pick("water").status == "ordered" and run.consumed.size() == 3, "the third item opens the second bag")
	_check(run.pick("torch").status == "picked", "one optional light may enter the second bag")
	_check(run.pick("headlamp").status == "reserved", "two slots stay available for radio and whistle")
	_check(run.pick("radio").status == "picked", "radio enters a reserved slot")
	_check(run.pick("whistle").status == "ordered" and run.consumed.size() == 6, "radio, whistle and light fill exactly three slots")
	_check(run.pick("gloves").status == "picked", "one optional care item enters the third bag")
	_check(run.pick("power_bank").status == "reserved", "two slots stay available for raincoat and first aid")
	_check(run.unpick("gloves") and run.total_amount == 0, "putting an optional item back frees its slot")
	_check(run.pick("power_bank").status == "picked", "a different optional item may take the free slot")
	_check(run.pick("first_aid").status == "picked", "first aid enters a reserved slot")
	_check(run.pick("raincoat").status == "finished" and run.is_done() and run.consumed.size() == 9, "exactly nine items complete all three bags")
	_check(Orders.new(content).revealed.is_empty(), "flood kit replay hides discovered labels")

func _check(condition: bool, message: String) -> void:
	if not condition:
		printerr("FAIL: " + message)
		_failures += 1
