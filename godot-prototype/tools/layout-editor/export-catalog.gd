extends SceneTree

const Catalog = preload("res://scripts/level_catalog.gd")
const ADULT_AID_STORY := "res://assets/adult_aid_story/lines.json"
const REALISTIC_MARKET_ART := "res://assets/food_market/ambient-real.webp"
const MARKET_STORY := "res://scenes/food_market_story.tscn"

# Classify the main interactive artwork. Recheck the corresponding entry after a reskin.
const ART_STYLES := {
	"半写实手绘风": [],
	"写实风": [
		"campus-stairs-check-v1", "campus-playground-check-v1",
		"campus-lab-check-v1", "campus-classroom-check-v1", "first-aid-nosebleed", "first-aid-abrasion",
		"home-food-storage-v1", "home-kitchen-hygiene-v1", "first-aid-burn",
		"home-commute-visibility-v1", "traffic-crosswalk-practice", "traffic-bicycle-check",
		"water-rainy-crossing-v1", "water-boat-safety-practice",
		"network-message-check-v1", "network-purchase-check-v1", "network-device-share-v1",
		"network-voice-scam-v1",
		"network-account-check-v1", "network-link-check-v1", "network-chat-privacy-v1",
		"first-aid-aed", "first-aid-airway", "first-aid-fainting",
		"social-neighborhood-check-v1",
		"food-school-lunch-check-v1", "food-picnic-check-v1",
		"food-market-check-v1", "food-fridge-check-v1", "food-table-check-v1",
		"outdoor-camp-check-v1", "first-aid-sprain",
	],
	"绘本风": [
		"fire-stairs-practice", "fire-shelter-practice", "kitchen-before-cooking-v2",
		"bedroom-night-check-v2", "oil-fire", "charging-bedroom",
		"collapse-signal-practice", "rain-street-preparation-v1", "storm-street-check-v2",
		"flood-highground-practice", "car-window-practice",
		"first-aid-cpr", "quake-exit-practice", "quake-cover-practice", "flood-house-response-v1",
		"quake-bedroom-v2", "typhoon-home", "flood-kit",
		"lift-contact-practice", "well-call", "clear-corridor-check-v2", "clear-corridor", "lift-wait",
		"forest-fire-sources-v2", "thunder-park-v2",
	],
	"混合风": [
		"campus-rain-check-v1", "water-pool-check-v1", "water-riverside-check-v1",
		"outdoor-sun-check-v1", "outdoor-trail-check-v1",
	],
}
const STORYBOOK_CONTENT := {
	"home-food-storage-v1": "res://data/food_storage_orders.json",
	"food-school-lunch-check-v1": "res://data/pork_dumplings.json",
	"food-market-check-v1": "res://data/food_market.json",
	"food-picnic-check-v1": "res://data/food_mushroom_trail.json",
}
const RUNNER_GENRES := {
	"res://scenes/sprain_practice.tscn": "模拟操作类",
	"res://scenes/electric_ride.tscn": "互动短剧类",
	"res://scenes/night_ride.tscn": "互动短剧类",
	"res://scenes/food_round_table.tscn": "互动短剧类",
	"res://scenes/food_dumpling_kitchen.tscn": "互动短剧类",
	"res://scenes/nosebleed.tscn": "模拟操作类",
	"res://scenes/classroom_comic.tscn": "互动漫画类",
	"res://scenes/bicycle_comic.tscn": "互动漫画类",
	"res://scenes/fridge_shelves.tscn": "合成收纳类",
	"res://scenes/campus_rain.tscn": "找茬类",
	"res://scenes/blind_box_market.tscn": "消费决策类",
	"res://scenes/food_storage.tscn": "分类收纳类",
	"res://scenes/food_sliding.tscn": "华容道滑块类",
	"res://scenes/food_market.tscn": "标签核对类",
	"res://scenes/kitchen_signal.tscn": "限时判断类",
	"res://scenes/mall_pickup.tscn": "线索配对类",
	"res://scenes/oil_fire.tscn": "拖拽操作类",
}
const DRAG_SORT_LEVELS := [
	"home-kitchen-hygiene-v1", "food-school-lunch-check-v1",
	"food-picnic-check-v1", "food-fridge-check-v1",
]

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Expected a level catalog output path.")
		quit(1)
		return
	var output := FileAccess.open(args[0], FileAccess.WRITE)
	if output == null:
		printerr("Unable to open the level catalog output.")
		quit(1)
		return
	var catalog := Catalog.new()
	var levels := []
	for id: String in catalog.playable_ids():
		var entry := catalog.entry_for(id)
		var island := catalog.map_for(entry.island_id)
		levels.append({
			"id": id,
			"title": entry.title,
			"number": "%02d" % int(entry.number),
			"island_id": entry.island_id,
			"island_title": island.get("name", entry.island_id),
			"art_style": art_style(entry),
			"gameplay_genre": gameplay_genre(entry, catalog.runner_for(id)),
		})
	output.store_string(JSON.stringify(levels))
	output.close()
	quit()

func art_style(entry: Dictionary) -> String:
	var id: String = entry.id
	if _has_adult_aid_story(id):
		return "混合风"
	var content_path: String = entry.get("content_path", "")
	if entry.engine == "safety-choices" and not content_path.is_empty():
		var style: String = level_rules(id, content_path).get("art_style", "")
		if ART_STYLES.has(style):
			return style
	if content_path == "res://data/emergency_practice.json":
		return "写实风"
	if content_path == "res://data/night_ride.json":
		return "混合风"
	if content_path == "res://data/electric_ride.json":
		return "混合风"
	if content_path == "res://data/food_sliding.json":
		return Catalog.read_json(content_path).get("art_style", "")
	if content_path in ["res://data/nosebleed.json", "res://data/kitchen_signal.json"]:
		return "混合风"
	if content_path == "res://data/blind_box_market.json":
		var skin := level_rules(id, entry.get("skin_path", "res://data/blind_box_market_skin.json"))
		return skin.get("art_style", "复古漫画风")
	if content_path in ["res://data/food_round_table.json", "res://data/food_dumpling_kitchen.json"]:
		return "混合风"
	if content_path == "res://data/classroom_comic.json":
		return "黑白漫画风"
	if content_path == "res://data/bicycle_comic.json":
		return "混合风"
	# These levels have distinct artwork in the baseline and the review builds.
	if STORYBOOK_CONTENT.get(id) == content_path:
		if id == "food-market-check-v1":
			if ResourceLoader.exists(MARKET_STORY, "PackedScene"):
				return "混合风"
			if ResourceLoader.exists(REALISTIC_MARKET_ART, "Texture2D"):
				return "写实风"
		if id == "food-picnic-check-v1":
			var style_override: Variant = level_rules(id, content_path).get("art_style", "")
			if style_override is String and ART_STYLES.has(style_override):
				return style_override
		if id == "home-food-storage-v1":
			var skin := Catalog.read_json(entry.get("skin_path", "res://data/find_three_skin.json"))
			var style_override: Variant = skin.get("levels", {}).get(id, {}).get("art_style", "")
			if style_override is String and ART_STYLES.has(style_override):
				return style_override
		return "绘本风"
	match id:
		"rain-street-preparation-v1":
			var pack := Catalog.read_json("res://assets/disaster_runner/%s/pack.json" % id)
			var style_override: Variant = pack.get("skin", {}).get("art_style", "")
			if style_override is String and ART_STYLES.has(style_override):
				return style_override
		"storm-street-check-v2", "quake-bedroom-v2", "forest-fire-sources-v2":
			var pack := ResourceLoader.load("res://assets/hunt_runner/%s/pack.tres" % id)
			if pack != null:
				var style_override: Variant = pack.get_meta("skin", {}).get("art_style", "")
				if style_override is String and ART_STYLES.has(style_override):
					return style_override
		"fire-stairs-practice", "fire-shelter-practice", "lift-contact-practice", "first-aid-aed", "quake-cover-practice", "well-call", "car-window-practice", "collapse-signal-practice":
			var pack := Catalog.read_json("res://assets/configured_runner/levels/%s.json" % id)
			var style_override: Variant = pack.get("skin", {}).get("art_style", "")
			if style_override is String and ART_STYLES.has(style_override):
				return style_override
		"campus-playground-check-v1":
			var skin := Catalog.read_json(entry.get("skin_path", "res://data/scene_actions_skin.json"))
			var style_override: Variant = skin.get("levels", {}).get(id, {}).get("art_style", "")
			if style_override is String and ART_STYLES.has(style_override):
				return style_override
		"campus-stairs-check-v1":
			var skin := Catalog.read_json(entry.get("skin_path", "res://data/scene_actions_extra_skin.json"))
			if skin.get("levels", {}).get(id, {}).get("background") == "res://assets/scene_actions/campus-stairs-check-v1/stairs-study.webp":
				return "绘本风"
		"network-message-check-v1":
			var rules := Catalog.read_json(content_path)
			if rules.get("levels", {}).get(id, {}).get("background") == "res://assets/safety_choices/network-message-dialogue.webp":
				return "绘本风"
		"network-device-share-v1", "network-account-check-v1", "network-link-check-v1", "network-chat-privacy-v1":
			var background: String = level_rules(id, content_path).get("background", "")
			if background.begins_with("res://assets/safety_choices/network-dialogue-"):
				return "绘本风"
		"kitchen-before-cooking-v2":
			var kitchen_pack := load("res://assets/hunt_runner/kitchen-before-cooking-v2/pack.tres")
			if kitchen_pack != null and str(kitchen_pack.get_meta("skin", {}).get("scene", "")).contains("/cobalt-photoheads/"):
				return "混合风"
			if ResourceLoader.exists("res://assets/hunt_runner/kitchen-before-cooking-v2/cobalt-comic/scene.webp", "Texture2D"):
				return "复古漫画风"
		"bedroom-night-check-v2":
			if ResourceLoader.exists("res://assets/hunt_runner/bedroom-night-check-v2/bathroom/scene.webp", "Texture2D"):
				return "写实风"
		"oil-fire":
			if ResourceLoader.exists("res://assets/oil_fire/home-v2/room.webp", "Texture2D"):
				return "混合风"
		"flood-kit":
			if content_path == "res://data/flood_kit_orders.json":
				return "写实风"
		"clear-corridor":
			if content_path == "res://data/mall_pickup.json" and ResourceLoader.exists("res://assets/configured_runner/art/levels/mall-pickup-real/mall.webp", "Texture2D"):
				return "写实风"
	for style: String in ART_STYLES:
		if id in ART_STYLES[style]:
			return style
	return ""

func _has_adult_aid_story(id: String) -> bool:
	return id in ["first-aid-cpr", "first-aid-aed"] and FileAccess.file_exists(ADULT_AID_STORY)

func gameplay_genre(entry: Dictionary, runner: String) -> String:
	if runner == "res://scenes/emergency_practice.tscn":
		return "找险与岸上救援" if entry.id == "water-riverside-check-v1" else "限时急救操作"
	if _has_adult_aid_story(entry.id):
		return "互动短剧 · 节奏操作" if entry.id == "first-aid-cpr" else "互动短剧 · 设备操作"
	if runner == "res://scenes/food_market.tscn":
		if ResourceLoader.exists(MARKET_STORY, "PackedScene"):
			return "互动短剧类"
		if ResourceLoader.exists(REALISTIC_MARKET_ART, "Texture2D"):
			return "标签核对与称重"
	if runner == "res://scenes/food_storage.tscn" and Catalog.read_json(entry.content_path).get("play_type") == "清单核对 · 限时装袋":
		return "清单核对类"
	if RUNNER_GENRES.has(runner):
		return RUNNER_GENRES[runner]
	match entry.engine:
		"scene-hunt":
			return "找茬类"
		"find-three":
			return "物品配对类"
		"first-aid-cpr":
			return "节奏操作类"
		"configured-v1":
			match entry.id:
				"first-aid-aed":
					return "设备操作类"
				"clear-corridor", "flood-kit":
					return "分类收纳类"
			return "分步操作类"
		"disaster-v1":
			var pack := Catalog.read_json("res://assets/disaster_runner/%s/pack.json" % entry.id)
			if pack.has("pairing"):
				return "场景配对类"
			return "找茬类" if pack.get("rules", {}).get("kind") == "prevention" else "分步操作类"
		"safety-choices":
			var content_path: String = entry.get("content_path", "res://data/safety_choices.json")
			var rules := level_rules(entry.id, content_path)
			match rules.get("mode"):
				"pairs":
					return "线索配对类"
				"dialogue":
					return "对话选择类"
				"device":
					var stages: Array = rules.get("stages", [])
					var has_story_video := stages.any(func(stage: Dictionary) -> bool: return stage.has("clip"))
					return "互动短剧类" if has_story_video else "模拟操作类"
			return "编号配对类" if content_path == "res://data/food_quick_test.json" else "情境选择类"
		"scene-actions":
			var rules := level_rules(entry.id, entry.get("content_path", "res://data/scene_actions.json"))
			if not rules.get("story", {}).is_empty():
				return "对话选择类"
			var items: Array = rules.get("items", [])
			if items.any(func(item: Dictionary) -> bool: return item.has("inspection")):
				var skin := level_rules(entry.id, entry.get("skin_path", "res://data/scene_actions_skin.json"))
				return "情境选择类" if skin.get("auto_inspection", false) else "找茬类"
			if items.any(func(item: Dictionary) -> bool: return not item.get("needs", []).is_empty()):
				return "分步操作类"
			return "拖拽分类类" if entry.id in DRAG_SORT_LEVELS else "拖拽操作类"
	return ""

func level_rules(id: String, content_path: String) -> Dictionary:
	return Catalog.read_json(content_path).get("levels", {}).get(id, {})
