extends RefCounted
## Runtime asset reader. Native .tres dependencies survive fresh import and PCK export.
## Rules, skin, written presentation and optional stage direction retain their source fields.

const BASE := "res://assets/hunt_runner/"
const CONTRACT := preload("res://assets/hunt_runner/shared/contract.tres")
const LOCAL_FIRE_MODES := {"flame": 0, "gas": 1, "smoke": 2, "ember": 3, "sparks": 4, "firework": 5}

var error := ""
var rules: Dictionary = {}
var skin: Dictionary = {}
var presentation: Dictionary = {}
var performance: Dictionary = {}
var assets: Dictionary = {}
var world_size := Vector2i.ZERO
var art_scale := 1
var mask_rgba: PackedByteArray
var _targets_by_rgb: Dictionary = {}
var _text_by_id: Dictionary = {}
var _rooms := {}
var _room_titles := {}
var _target_rooms := {}
var _room_ids: Array[String] = []

func _init(id := "") -> void:
	if id.is_empty():
		return
	if not contract_ids().has(id):
		error = "没有找到已启用的找隐患关卡。"
		return
	var path := BASE + id + "/pack.tres"
	if not ResourceLoader.exists(path):
		error = "没有找到关卡素材。"
		return
	var resource := ResourceLoader.load(path)
	if resource == null:
		error = "关卡素材载入失败。"
		return
	rules = resource.get_meta("rules", {})
	skin = resource.get_meta("skin", {})
	presentation = resource.get_meta("presentation", {})
	performance = resource.get_meta("performance", {})
	assets = resource.get_meta("resources", {})
	if rules.get("id") != id or rules.get("timeout") != "fail" or not rules.has("seconds") or not rules.has("markMs") or rules.get("targets", []).is_empty() or presentation.is_empty():
		error = "关卡配置不完整。"
		return
	for target: Dictionary in rules["targets"]:
		var target_id: String = target.get("id", "")
		if target_id.is_empty() or _text_by_id.has(target_id):
			error = "隐患 ID 缺失或重复。"
			return
		_text_by_id[target_id] = target
	var definitions: Array = resource.get_meta("rooms", [])
	if definitions.is_empty():
		_load_art()
		if error.is_empty() and skin["targets"].size() != _text_by_id.size():
			error = "部分隐患缺少场景素材。"
	else:
		_load_rooms(definitions)

## A display-only collection for runners that own their rules and scene separately.
static func collection_view(targets: Array[Dictionary], regions: Dictionary, textures: Dictionary):
	var pack = new()
	pack.rules = {"targets": targets}
	pack.skin = {"targets": regions}
	pack.presentation = {"collectionTray": true}
	pack.assets = textures
	for target: Dictionary in targets:
		pack._text_by_id[target["id"]] = target
	return pack

func _load_rooms(definitions: Array) -> void:
	if definitions.size() < 2 or not bool(presentation.get("collectionTray", false)):
		error = "多房间关卡需要启用房间收集栏。"
		return
	var common_presentation := presentation
	for definition: Dictionary in definitions:
		var room_id: String = definition.get("id", "")
		var title: String = definition.get("title", "")
		if room_id.is_empty() or title.is_empty() or _room_titles.has(room_id):
			error = "房间 ID 或名称缺失或重复。"
			return
		var room = self if _room_ids.is_empty() else get_script().new()
		room.rules = rules
		room._text_by_id = _text_by_id
		room.skin = definition.get("skin", room.skin)
		room.assets = definition.get("resources", room.assets)
		room.presentation = common_presentation.duplicate()
		room.presentation.merge(definition.get("presentation", {}), true)
		room.performance = definition.get("performance", room.performance)
		room._load_art()
		if not room.error.is_empty():
			error = room.error
			return
		for target_id: String in room.skin["targets"]:
			if _target_rooms.has(target_id):
				error = "同一隐患不能出现在两个房间。"
				return
			_target_rooms[target_id] = room_id
		if room != self:
			_rooms[room_id] = room
		_room_titles[room_id] = title
		_room_ids.append(room_id)
	if _target_rooms.size() != _text_by_id.size():
		error = "部分隐患未分配到房间。"

func _load_art() -> void:
	world_size = Vector2i(int(skin.get("width", 0)), int(skin.get("height", 0)))
	var scale: Variant = skin.get("artScale", 1)
	if not scale is int or scale < 1 or scale > 3:
		error = "场景贴图倍率无效。"
		return
	# Hit masks, camera, actors and layer bounds stay in logical scene coordinates.
	art_scale = scale
	var art_size := world_size * art_scale
	if not _texture_size_is("scene", art_size) or not _texture_size_is("safe", art_size) or not _texture_size_is("mask", world_size):
		error = "场景与蒙版尺寸不一致。"
		return
	if presentation.get("characters") != "static" and (not _texture_size_is("clean", art_size) or not _texture_size_is("family", Vector2i(box(skin.get("familyBox", {})).size))):
		error = "人物与原画的锚点尺寸不一致。"
		return
	var effects: Dictionary = skin.get("effects", {})
	if not _validate_storm_rain(effects):
		return
	for key: String in effects:
		if key.ends_with("Mask") and not _texture_size_is(key, world_size):
			error = "演出许可蒙版尺寸不一致。"
			return
	var regions: Dictionary = skin.get("targets", {})
	if regions.is_empty():
		error = "场景缺少隐患。"
		return
	if not _validate_local_fire(effects, regions) or not _load_layered_art(regions) or not _validate_photo_heads():
		return
	for target_id: String in regions:
		var region: Dictionary = regions[target_id]
		var rgb: Array = region.get("color", [])
		if not _text_by_id.has(target_id) or rgb.size() != 3 or texture("icon:" + target_id) == null:
			error = "缺少目标蒙版颜色或剪影。"
			return
		var key := _rgb_key(int(rgb[0]), int(rgb[1]), int(rgb[2]))
		if key == 0:
			error = "黑色保留为蒙版背景。"
			return
		if _targets_by_rgb.has(key):
			error = "目标蒙版颜色重复。"
			return
		_targets_by_rgb[key] = target_id
	var image := texture("mask").get_image()
	if image == null or image.is_empty() or (image.is_compressed() and image.decompress() != OK):
		error = "无法读取目标像素。"
		return
	image.convert(Image.FORMAT_RGBA8)
	mask_rgba = image.get_data()

func _validate_local_fire(effects: Dictionary, regions: Dictionary) -> bool:
	if not effects.has("localFireSources"):
		return true
	var sources: Variant = effects["localFireSources"]
	if not sources is Array or sources.is_empty() or not effects.has("localFireMask"):
		error = "火源动画缺少演出区域或许可蒙版。"
		return false
	var art_bounds := Rect2(Vector2.ZERO, Vector2(world_size))
	var animated_targets := {}
	for source: Variant in sources:
		if not source is Dictionary or not LOCAL_FIRE_MODES.has(source.get("kind")):
			error = "火源动画类型无效。"
			return false
		var region := box(source)
		var anchor: Variant = source.get("anchor", [0.5, 0.9])
		if not region.has_area() or not art_bounds.encloses(region) or not anchor is Array or anchor.size() != 2:
			error = "火源动画区域或锚点无效。"
			return false
		for coordinate: Variant in anchor:
			if not (coordinate is int or coordinate is float) or not is_finite(float(coordinate)) or not (0.0 <= float(coordinate) and float(coordinate) <= 1.0):
				error = "火源动画锚点超出演出区域。"
				return false
		var target: Variant = source.get("target")
		if not regions.has(target):
			error = "火源动画未对应当前场景中的隐患。"
			return false
		animated_targets[target] = true
	if animated_targets.size() != regions.size():
		error = "部分火源没有对应动画。"
		return false
	return true

func _validate_storm_rain(effects: Dictionary) -> bool:
	if not effects.has("stormRain"):
		return true
	var storm: Variant = effects["stormRain"]
	if not storm is Dictionary or not effects.has_all(["stormRainMask", "stormImpactMask"]):
		error = "风雨演出缺少路径或落雨许可蒙版。"
		return false
	var art_bounds := Rect2(Vector2.ZERO, Vector2(world_size))
	for key in ["outdoor", "opening", "floor"]:
		var region: Variant = storm.get(key)
		if not region is Dictionary or not box(region).has_area() or not art_bounds.encloses(box(region)):
			error = "风雨演出区域超出场景。"
			return false
	var wind: Variant = storm.get("wind", -1)
	if not (wind is int or wind is float) or absf(float(wind)) != 1.0:
		error = "风雨演出的风向无效。"
		return false
	return true

func _validate_photo_heads() -> bool:
	if not skin.has("photoHeads"):
		return true
	var heads: Variant = skin["photoHeads"]
	var body_box: Variant = skin.get("photoHeadsBodyBox", {})
	var art_bounds := Rect2(Vector2.ZERO, Vector2(world_size))
	if not heads is Array or heads.is_empty() or not body_box is Dictionary:
		error = "人物表情配置不完整。"
		return false
	var body := box(body_box)
	if not body.has_area() or not art_bounds.encloses(body) or not _texture_size_is("photoHeadsBody", Vector2i(body.size)) or not _texture_size_is("clean", world_size * art_scale):
		error = "人物身体或干净底图尺寸不一致。"
		return false
	var seen := {}
	for head: Variant in heads:
		if not head is Dictionary:
			error = "人物表情配置无效。"
			return false
		var head_id: String = head.get("id", "")
		var anchor := Vector2(float(head.get("anchorX", 0.5)), float(head.get("anchorY", 0.88)))
		var base := photo_head_box(head)
		if head_id.is_empty() or seen.has(head_id) or not base.has_area() or not art_bounds.encloses(photo_head_envelope(head)) or not Rect2(0, 0, 1, 1).grow(0.0001).has_point(anchor):
			error = "人物头像超出场景，或锚点无效。"
			return false
		seen[head_id] = true
		var neutral := texture("photoHead:" + head_id + ":idle")
		if neutral == null:
			error = "人物头像缺少平时表情。"
			return false
		var size := Vector2i(neutral.get_size())
		for pose in ["right", "wrong"]:
			if not _texture_size_is("photoHead:" + head_id + ":" + pose, size):
				error = "人物表情尺寸不一致。"
				return false
	if skin.has("photoHeadEmojiBox"):
		var sticker := box(skin["photoHeadEmojiBox"])
		if not sticker.has_area() or not art_bounds.encloses(sticker.grow(3.0)) or texture("photoHeadEmoji:right") == null or texture("photoHeadEmoji:wrong") == null:
			error = "人物反应贴纸的尺寸或素材不完整。"
			return false
	return true

static func photo_head_box(head: Dictionary) -> Rect2:
	var size := Vector2(float(head.get("w", 0.0)), float(head.get("h", 0.0)))
	var anchor := Vector2(float(head.get("anchorX", 0.5)), float(head.get("anchorY", 0.88)))
	var pivot := Vector2(float(head.get("pivotX", 0.0)), float(head.get("pivotY", 0.0)))
	return Rect2(pivot - size * anchor, size)

static func photo_head_envelope(head: Dictionary) -> Rect2:
	var bounds := photo_head_box(head)
	return bounds.grow(maxf(bounds.size.x, bounds.size.y) * deg_to_rad(2.5) + 2.0)

func _load_layered_art(regions: Dictionary) -> bool:
	for key in ["backgroundVideo", "daylightVideo"]:
		if assets.has(key) and not (assets[key] is VideoStream and skin.has("foregroundLayers")):
			error = "场景视频需要可用的视频素材和独立的前景图层。"
			return false
	if not skin.has("foregroundLayers"):
		return true
	var layers: Variant = skin["foregroundLayers"]
	if not layers is Dictionary or layers.size() != regions.size() or not _texture_size_is("layeredScene", world_size * art_scale):
		error = "场景底图或前景图层不完整。"
		return false
	var art_bounds := Rect2(Vector2.ZERO, Vector2(world_size))
	for id: String in regions:
		var region: Variant = layers.get(id)
		if not region is Dictionary:
			error = "缺少隐患前景图层。"
			return false
		var layer_bounds := box(region)
		if not art_bounds.encloses(layer_bounds) or not _texture_size_is("foreground:" + id, Vector2i(layer_bounds.size) * art_scale):
			error = "隐患前景图层的尺寸或位置无效。"
			return false
	if skin.has("daylightBox"):
		var daylight: Variant = skin["daylightBox"]
		if not daylight is Dictionary or not box(daylight).has_area() or not art_bounds.encloses(box(daylight)):
			error = "阳光视频的位置或范围无效。"
			return false
	var holds: Variant = skin.get("backgroundHoldRegions", [])
	if not holds is Array:
		error = "场景视频的静态覆盖区域格式无效。"
		return false
	for hold: Variant in holds:
		if not hold is Dictionary or not box(hold).has_area() or not art_bounds.encloses(box(hold)):
			error = "场景视频的静态覆盖区域超出底图。"
			return false
	return true

func room_ids() -> Array[String]:
	return _room_ids

func room_title(id: String) -> String:
	return _room_titles.get(id, "")

func room_for_target(id: String) -> String:
	return _target_rooms.get(id, "")

func room_pack(id: String):
	return _rooms.get(id, self)

func owns_target(id: String) -> bool:
	return skin.get("targets", {}).has(id)

static func contract_ids() -> Array:
	return CONTRACT.get_meta("ids")

static func box(b: Dictionary) -> Rect2:
	return Rect2(float(b.get("x", 0)), float(b.get("y", 0)), float(b.get("w", 0)), float(b.get("h", 0)))

func texture(key: String) -> Texture2D:
	return assets.get(key) as Texture2D

func _texture_size_is(key: String, expected: Vector2i) -> bool:
	var image := texture(key)
	return image != null and expected.x > 0 and expected.y > 0 and Vector2i(image.get_size()) == expected

func art_texture_region(region: Rect2) -> Rect2:
	return Rect2(region.position * art_scale, region.size * art_scale)

func bounds(id: String) -> Rect2:
	return box(skin["targets"][id]["bounds"])

func target_text(id: String, key: String) -> String:
	return _text_by_id.get(id, {}).get(key, "")

static func _rgb_key(r: int, g: int, b: int) -> int:
	return (r << 16) | (g << 8) | b

func exact_hit(point: Vector2) -> String:
	if not point.is_finite() or point.x < 0.0 or point.y < 0.0 or point.x >= world_size.x or point.y >= world_size.y:
		return ""
	var offset := (int(point.y) * world_size.x + int(point.x)) * 4
	if mask_rgba[offset + 3] < 128:
		return ""
	return _targets_by_rgb.get(_rgb_key(mask_rgba[offset], mask_rgba[offset + 1], mask_rgba[offset + 2]), "")

## Exact pixels take priority. A nearby miss is forgiven only when unambiguous.
## Source: app/game/display/pointer-hit.ts; radius is in original art pixels.
func hit(point: Vector2, radius: float) -> String:
	var direct := exact_hit(point)
	if not direct.is_empty() or not point.is_finite() or not is_finite(radius) or radius <= 0.0:
		return direct
	var r := minf(24.0, radius)
	var distances := {}
	for dy in range(-ceili(r), floori(r) + 1):
		for dx in range(-ceili(r), floori(r) + 1):
			var squared := dx * dx + dy * dy
			if squared == 0 or squared > r * r:
				continue
			var id := exact_hit(point + Vector2(dx, dy))
			if not id.is_empty():
				distances[id] = minf(float(squared), distances.get(id, INF))
	var best_id := ""
	var best := INF
	var second := INF
	for id: String in distances:
		var distance: float = distances[id]
		if distance < best:
			second = best
			best = distance
			best_id = id
		elif distance < second:
			second = distance
	return best_id if not best_id.is_empty() and sqrt(second) - sqrt(best) > 1.0 else ""
