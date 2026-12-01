extends RefCounted

const PATH := "res://data/food_storage_orders.json"
const DISTRACTOR := "distractor"

var orders: Array
var objects: Array
var items: Dictionary = {}
var slot_limit: int
var unit: String
var order_index := 0
var selected: Array[String] = []
var consumed: Dictionary = {}
var revealed: Dictionary = {}
var total_amount := 0

func _init(content: Dictionary) -> void:
	orders = content["orders"]
	objects = content["foods"]
	slot_limit = int(content["slot_limit"])
	unit = str(content.get("unit", "克"))
	for item: Dictionary in objects:
		items[item["id"]] = item

static func is_valid(content: Dictionary) -> bool:
	var configured_orders: Variant = content.get("orders")
	var configured_items: Variant = content.get("foods")
	var limit: Variant = content.get("slot_limit")
	if not configured_orders is Array or configured_orders.is_empty():
		return false
	if not configured_items is Array or configured_items.is_empty() or not _positive_integer(limit):
		return false
	var groups: Dictionary = {}
	for order: Variant in configured_orders:
		if not order is Dictionary or not _has_text(order, ["id", "name", "clue"]):
			return false
		var id: String = order["id"]
		if groups.has(id) or id == DISTRACTOR or not _positive_integer(order.get("target_amount", order.get("target_grams"))):
			return false
		groups[id] = {}
	var seen: Dictionary = {}
	for item: Variant in configured_items:
		if not item is Dictionary or not _has_text(item, ["id", "name", "storage", "storage_label", "hint"]):
			return false
		var id: String = item["id"]
		var group: String = item["storage"]
		if seen.has(id) or not _positive_integer(item.get("amount", item.get("grams"))):
			return false
		if group != DISTRACTOR:
			if not groups.has(group):
				return false
			groups[group][id] = amount(item)
		seen[id] = true
	for order: Dictionary in configured_orders:
		if not _can_complete(order, groups[order["id"]], int(limit)):
			return false
	return true

static func amount(item: Dictionary) -> int:
	return int(item.get("amount", item.get("grams", 0)))

static func target(order: Dictionary) -> int:
	return int(order.get("target_amount", order.get("target_grams", 0)))

static func _can_complete(order: Dictionary, group: Dictionary, limit: int) -> bool:
	var required: Variant = order.get("required", [])
	if not required is Array or required.size() > limit:
		return false
	var extras := group.duplicate()
	var available := 0
	for id: Variant in required:
		if not id is String or not extras.has(id):
			return false
		available += int(extras[id])
		extras.erase(id)
	var weights := extras.values()
	weights.sort()
	for i in range(mini(weights.size(), limit - required.size())):
		available += weights[weights.size() - 1 - i]
	return available >= target(order)

static func _has_text(entry: Dictionary, keys: Array[String]) -> bool:
	for key: String in keys:
		var value: Variant = entry.get(key)
		if not value is String or value.strip_edges().is_empty():
			return false
	return true

static func _positive_integer(value: Variant) -> bool:
	if not (value is int or value is float):
		return false
	var number := float(value)
	return is_finite(number) and number > 0.0 and number == floorf(number)

func is_done() -> bool:
	return order_index == orders.size()

func current_order() -> Dictionary:
	return {} if is_done() else orders[order_index]

func missing_items() -> Array[String]:
	var missing: Array[String] = []
	for id: String in current_order().get("required", []):
		if not selected.has(id):
			missing.append(items[id]["name"])
	return missing

func pick(id: String) -> Dictionary:
	if is_done() or not items.has(id) or consumed.has(id) or selected.has(id):
		return {"status": "ignored"}
	var item: Dictionary = items[id]
	var order := current_order()
	if item["storage"] != order["id"]:
		revealed[id] = true
		return {"status": "wrong", "item": item, "order": order}
	if selected.size() >= slot_limit:
		return {"status": "full", "item": item, "order": order}
	if id not in order.get("required", []) and selected.size() + missing_items().size() >= slot_limit:
		return {"status": "reserved"}
	selected.append(id)
	total_amount += amount(item)
	if total_amount < target(order) or not missing_items().is_empty():
		return {"status": "picked"}
	for item_id: String in selected:
		consumed[item_id] = true
	selected.clear()
	total_amount = 0
	order_index += 1
	return {"status": "finished" if is_done() else "ordered", "order": order}

func unpick(id: String) -> bool:
	if not selected.has(id):
		return false
	selected.erase(id)
	total_amount -= amount(items[id])
	return true
