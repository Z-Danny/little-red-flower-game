extends Control

signal finished(won: bool, elapsed_seconds: float)
signal exited
signal cue_requested(cue: String)

const BARRICADE_DROP_MS := 365.0
const BARRICADE_FINAL_HOLD_MS := 440.0

const ACTION_CUES := {
	"move": "flood-high-step", "switch": "flood-power-off", "call": "flood-message-sent",
	"pack": "flood-pack-zip", "assemble": "put-together", "exit": "flood-high-step",
}

const Catalog = preload("res://scripts/level_catalog.gd")
const Layout = preload("res://scripts/scene_layout.gd")
const Rules = preload("res://scripts/disaster_rules.gd")
const Painted = preload("res://scripts/painted_chrome.gd")
const HuntHud = preload("res://scripts/hunt_runner/hunt_hud.gd")
const HuntPack = preload("res://scripts/hunt_runner/hunt_pack.gd")
const HuntViewport = preload("res://scripts/hunt_runner/hunt_viewport.gd")

@export var editor_default_id := "rain-street-preparation-v1"
var _entry: Dictionary = {}
var _skin: Dictionary
var _sim: Rules
var _tx := Transform2D.IDENTITY
var _frame: Rect2
var _world: Rect2
var _images: Dictionary = {}
var _raster: Dictionary = {}
var _mask: Image
var _street := false
var _street_scene: Dictionary = {}
var _street_hud: HuntHud
var _reduced_motion := false
var _street_time_ms := 0.0
var _barricade_placed_at := {}
var _paused := false
var _terminal := false
var _drag := ""
var _pressed := ""
var _down := false
var _start := Vector2.ZERO
var _offset := Vector2.ZERO
var _pointer := Vector2.ZERO
var _hint_time := 0.0
var _last_notice := ""
var _armed_time := 0.0
var _pairing: Dictionary = {}
var _paired_source := ""
var _pair_origin := Vector2.ZERO
var audio_muted := false

func configure(entry: Dictionary) -> void:
	_entry = entry

var _pause_dialog: Control

func _ready() -> void:
	_pause_dialog = preload("res://scripts/pause_dialog.gd").install(self, _resume)
	Painted.hud(%Back, Painted.BACK, "返回地图")
	Painted.hud(%Pause, Painted.PAUSE, "暂停练习")
	Painted.hud(%Hint, Painted.HINT, "关卡提示")
	Painted.paper($Modal/Paper, %ModalTitle)
	Painted.action(%Resume)
	Painted.action(%ExitMap)
	%Back.pressed.connect(func() -> void: exited.emit())
	%Pause.pressed.connect(_show_pause)
	%Hint.pressed.connect(_hint)
	%Resume.pressed.connect(_resume)
	%ExitMap.pressed.connect(func() -> void: exited.emit())
	var id: String = _entry.get("id", editor_default_id)
	var pack := Catalog.read_json("res://assets/disaster_runner/" + id + "/pack.json")
	if pack.is_empty():
		%Notice.text = "场景素材暂时无法读取。"
		return
	_skin = pack.skin
	_sim = Rules.new(pack.rules, float(pack.safe_hold_ms))
	_street = pack.rules.kind == "prevention"
	_street_scene = _skin.get("streetScene", {}) if _street else {}
	_reduced_motion = bool(_entry.get("reduced_motion", false))
	_pairing = pack.get("pairing", {}) if not _street else {}
	if not _pairing.is_empty():
		_sim.notice = _pairing.opening
	%LevelTitle.text = _entry.get("title", pack.rules.title)
	_world = Rect2(0, 0, float(_skin.width), float(_skin.height))
	_frame = Layout.rect(_skin.framing.sceneBounds) if _skin.has("framing") else _world
	var area: Rect2 = Layout.rect(_skin.framing.critical) if _skin.get("framing", {}).has("critical") else Rect2()
	_tx = Layout.cover(_frame, Vector2(576, 1024), area)
	_asset(_skin.scene)
	_asset(_skin.ending)
	if _street:
		_mask = _asset(_skin.mask).get_image()
	else:
		for item: Dictionary in _skin.sprites.values():
			_raster[item.src] = _asset(item.src).get_image()
	if not _street_scene.is_empty():
		_build_street_hud(pack.rules.goals, %LevelTitle.text)
		_asset(_skin.clean)
		if _street_scene.has("barricades"):
			_asset(_street_scene.barricades.src)
		for prop_id: String in _street_scene.drawOrder:
			_asset(_street_props(prop_id).src)
		resized.connect(_layout_street)
		_layout_street()
	else:
		_build_clues(pack.rules.goals)
	_refresh()

func _build_street_hud(goals: Array, title: String) -> void:
	var targets: Array[Dictionary] = []
	var bounds := {}
	var textures := {"scene": _asset(_skin.scene)}
	for goal: Dictionary in goals:
		var id: String = goal.id
		var prop: Dictionary = _skin.sprites[id]
		targets.append({
			"id": id,
			"name": goal.label,
			"shortName": _street_scene.shortNames.get(id, goal.label),
			"lesson": goal.lesson,
		})
		bounds[id] = {"bounds": prop.box}
		textures["icon:" + id] = _asset(prop.icon)
	$Hud.hide()
	%Notice.hide()
	_street_hud = HuntHud.new()
	add_child(_street_hud)
	move_child(_street_hud, %Modal.get_index())
	_street_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_street_hud.build(HuntPack.collection_view(targets, bounds, textures), title)
	_street_hud.back_requested.connect(func() -> void: exited.emit())
	_street_hud.pause_requested.connect(_show_pause)
	_street_hud.keyboard_target.connect(_mark_street_target)

func _layout_street() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var playfield := size
	var top := 0.0
	var critical := Layout.rect(_street_scene.critical)
	if _street_hud.visible:
		top = _street_hud.header_height()
		playfield.y -= top + _street_hud.footer_height()
	_tx = HuntViewport.cover(playfield, _world.size, critical)
	_tx.origin.y += top
	queue_redraw()

func _mark_street_target(id: String) -> void:
	_take(_sim.act(id, id, "tap"))
	after_input()

func _build_clues(goals: Array) -> void:
	for goal: Dictionary in goals:
		var art: Dictionary = _skin.sprites.get(goal.id, {})
		if not art.has("icon"): continue
		var tile := TextureRect.new()
		tile.name = str(goal.id).validate_node_name()
		tile.set_meta(&"page_layout_selectable", true)
		tile.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tile.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tile.custom_minimum_size = Vector2(54, 44)
		tile.texture = _asset(art.icon)
		tile.tooltip_text = str(goal.label)
		tile.mouse_filter = Control.MOUSE_FILTER_IGNORE
		%Clues.add_child(tile)

func _asset(path: String) -> Texture2D:
	if not _images.has(path): _images[path] = Layout.texture(path)
	return _images[path]

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready() and _sim != null and not _terminal:
		_show_pause()

func _process(delta: float) -> void:
	if _sim == null or _paused or _terminal: return
	var dt := minf(delta, 0.1)
	if _street_hud != null:
		_street_time_ms += dt * 1000.0
	if _hint_time > 0.0:
		_hint_time = maxf(0.0, _hint_time - dt)
		if _hint_time == 0.0: %Clues.hide()
	_take(_sim.advance(dt * 1000.0))
	_refresh()
	queue_redraw()

func _refresh() -> void:
	if _sim == null: return
	if _street_hud != null:
		var playing := _sim.phase == "playing"
		var resolved := _sim.phase in ["reveal", "complete"]
		_street_hud.update_progress(_sim.goals, float(_sim.rules.seconds) * 1000.0,
			_sim.remaining(), playing, resolved, not _sim.pending.is_empty())
		if _last_notice != _sim.notice:
			_last_notice = _sim.notice
			_street_hud.set_caption(_sim.notice)
		return
	%Clock.value = _sim.remaining() / (float(_sim.rules.seconds) * 1000.0)
	if _last_notice != _sim.notice:
		_last_notice = _sim.notice
		%Notice.text = _sim.notice
		_armed_time = _sim.elapsed
	if _sim.phase == "playing" and _sim.elapsed - _armed_time > 7200.0 and _hint_time <= 0.0:
		%Notice.text = ""
	if not _paired_source.is_empty() and _sim.phase == "playing" and _hint_time <= 0.0:
		%Notice.text = _pairing.prompts.get(_paired_source, "已选%s。点选对应的去向。" % _skin.sprites[_paired_source].label)
	for tile in %Clues.get_children():
		tile.modulate.a = 0.42 if _sim.goals.has(String(tile.name)) else 1.0

func _gui_input(event: InputEvent) -> void:
	if _sim == null or _paused or _terminal or _sim.phase != "playing" or not _sim.pending.is_empty(): return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var pos: Vector2 = _tx.affine_inverse() * event.position
		if event.pressed:
			_down = true
			_start = pos
			_pointer = pos
			_pressed = _hit(pos)
			if not _pressed.is_empty(): _offset = pos - _pose(_pressed).box.position
		elif _down:
			_down = false
			if not _drag.is_empty():
				var id := _drag
				_drag = ""
				_paired_source = ""
				_take(_sim.act(id, _target(pos, id), "drop"))
			elif _start.distance_to(pos) < 26.0:
				_tap_at(pos, event.device == InputEvent.DEVICE_ID_EMULATION)
			_pressed = ""
			after_input()
		accept_event()
	elif event is InputEventMouseMotion and _down:
		_pointer = _tx.affine_inverse() * event.position
		if not _street and _drag.is_empty() and not _pressed.is_empty() and _skin.sprites[_pressed].input == "drag" and _pointer.distance_to(_start) >= 14.0:
			_drag = _pressed
			_paired_source = ""
			_action_cue("pickup")
		queue_redraw()

func _tap_at(pos: Vector2, touch := false) -> void:
	var hit := _hit(pos)
	if hit.is_empty() and _street_hud != null:
		hit = _nearby_street_target(pos, HuntViewport.pointer_radius(touch, _tx.x.length()))
	if not _paired_source.is_empty():
		var source := _paired_source
		_paired_source = ""
		_last_notice = ""
		var target := _target(pos, source)
		# After approaching the stairs, the character can overlap the upper exit.
		var repeated: bool = hit == source and (not _skin.zones.has(target) or pos.distance_to(_pair_origin) < 11.0)
		if not repeated:
			_take(_sim.act(source, target, "drop"))
	elif not _pairing.is_empty() and _skin.sprites.get(hit, {}).get("input") == "drag":
		_paired_source = hit
		_pair_origin = pos
		_hint_time = 0.0
		_action_cue("pickup")
	else:
		_take(_sim.act(hit, hit, "tap"))

func after_input() -> void:
	_refresh()
	queue_redraw()

func _take(cue: String) -> void:
	match cue:
		"start": _action_cue("mark" if _street else ACTION_CUES.get(_sim.pending.get("motion"), "confirm"))
		"notice": _action_cue("putback")
		"found":
			if _street_hud != null:
				_street_hud.close_hints()
				_barricade_placed_at[_sim.goals.back()] = _street_time_ms
			_play("goal-confirm")
		"wrong":
			_last_notice = ""
			_play("wrong-warning")
		"failed":
			_terminal = true
			_drag = ""
			_play("failure")
			_modal("本次练习未完成", _sim.notice, "查看结果")
		"escaped":
			_terminal = true
			_drag = ""
			_action_cue("flood-high-step")
			_modal("已先行转移", _sim.notice, "返回地图")
		"complete":
			_terminal = true
			finished.emit(true, (_sim.elapsed + _sim.penalty) / 1000.0)

func _action_cue(cue: String) -> void:
	if not audio_muted:
		cue_requested.emit(cue)

func _play(cue: String) -> void:
	if audio_muted: return
	var path := "res://assets/shared_cues/" + cue + ".wav"
	if ResourceLoader.exists(path, "AudioStream"):
		$Cue.stream = load(path)
		$Cue.play()

func _hint() -> void:
	if _terminal or _paused or _sim == null: return
	_hint_time = 4.0
	if _street:
		%Clues.visible = not %Clues.visible
	else:
		var action: Dictionary = _sim.next_action()
		if not action.is_empty():
			var target: Dictionary = _skin.zones.get(action.target, _skin.sprites.get(action.target, {}))
			var source: String = _skin.sprites[action.source].label
			%Notice.text = "点击%s。" % source if action.input == "tap" else "把%s拖到%s。" % [source, target.get("label", "相应位置")]
	queue_redraw()

func _show_pause() -> void:
	if _terminal or _paused or _sim == null: return
	_paused = true
	_down = false
	_drag = ""
	_pressed = ""
	_paired_source = ""
	_last_notice = ""
	if _street_hud != null: _street_hud.set_interactive(false)
	_pause_dialog.show()

func _modal(title: String, body: String, button: String) -> void:
	%ModalTitle.text = title
	%ModalBody.text = body
	%Resume.text = button
	%ExitMap.visible = _sim.phase != "evacuated"
	%Modal.show()
	%Resume.grab_focus()
	queue_redraw()

func _resume() -> void:
	if _sim.phase == "failed":
		finished.emit(false, (_sim.elapsed + _sim.penalty) / 1000.0)
	elif _sim.phase == "evacuated":
		exited.emit()
	else:
		_paused = false
		%Modal.hide()
		if _street_hud != null:
			_street_hud.set_interactive(true)
			_refresh()

func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _paused: _resume()
		elif not _terminal: _show_pause()
	elif _street_hud != null and not _paused and not _terminal and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_H:
		get_viewport().set_input_as_handled()
		_street_hud.toggle_hints()

func result_detail() -> Dictionary:
	var kind := ""
	if _sim.phase == "failed": kind = "timeout" if _sim.notice == _sim.rules.timeout else "unsafe-action"
	return {"summary": _sim.rules.summary, "reason": _sim.notice, "kind": kind,
		"missed": {"count": _sim.rules.goals.size() - _sim.goals.size(), "unit": "处"} if _street else {},
		"safe_art": _asset(_skin.ending) if _sim.phase == "complete" else null}

func prepare_result_backdrop() -> void:
	$Hud.hide()
	%Clues.hide()
	%Notice.hide()
	%Modal.hide()
	if _street_hud != null:
		_street_hud.hide()
		_layout_street()

func _pose(id: String) -> Dictionary:
	var src: Dictionary = _skin.sprites[id]
	var base := Layout.rect(src.box)
	var box := base
	var alpha := 1.0
	if _street: return {"box": box, "alpha": alpha}
	if id == "person":
		if _sim.goals.has("stairs"): box = Layout.rect(_skin.poses.personStairs)
		if _sim.goals.has("roof") or _sim.phase == "evacuated": box = Layout.rect(_skin.poses.personRoof)
	if (id == "water" and "drinking" in _sim.goals) or (id == "flashlight" and "lighting" in _sim.goals) or (id == "phone" and "rescue" in _sim.goals) or (id == "bag" and "roof" in _sim.goals): alpha = 0.0
	if id in ["panel", "foam", "rope"] and "aid" in _sim.goals:
		box = Layout.rect(_skin.poses.get(id + "Stored", src.box))
	if not _sim.pending.is_empty():
		var action := _sim.pending
		var t := minf(1.0, _sim.pending_age / float(action.duration))
		var ease_t := 1.0 - pow(1.0 - t, 3.0)
		if id == action.source:
			if action.motion == "move": box = _lerp_box(box, Layout.rect(_skin.poses.personStairs), ease_t)
			if action.motion == "exit": box = _lerp_box(box, Layout.rect(_skin.poses.personRoof), ease_t)
			if action.motion in ["pack", "call"]:
				var dest := Layout.rect(_skin.sprites.bag.box if action.motion == "pack" else _skin.poses.personStairs if "stairs" in _sim.goals else _skin.sprites.person.box)
				box = _lerp_box(base, Rect2(dest.get_center() - base.size * 0.1, base.size * 0.2), ease_t)
				alpha = 1.0 - t
		if action.motion == "assemble" and id in ["panel", "foam", "rope"]:
			box = _lerp_box(base, Layout.rect(_skin.poses.get(id + "Stored", src.box)), ease_t)
		if action.motion == "exit" and id == "bag":
			var roof := Layout.rect(_skin.poses.personRoof)
			box = _lerp_box(base, Rect2(roof.position + Vector2(8, roof.size.y * 0.4), base.size * 0.25), ease_t)
			alpha = 1.0 - t
	return {"box": box, "alpha": alpha}

func _lerp_box(a: Rect2, b: Rect2, t: float) -> Rect2:
	return Rect2(a.position.lerp(b.position, t), a.size.lerp(b.size, t))

func _hit(point: Vector2) -> String:
	if _street:
		if _street_scene.has("sway"):
			var cable_point := _street_sway("cable").affine_inverse() * point
			if _street_mask_matches(cable_point, _skin.sprites.cable.color):
				return "cable"
		for id: String in _skin.sprites:
			if _street_scene.has("sway") and id == "cable":
				continue
			if _street_mask_matches(point, _skin.sprites[id].color):
				return id
	else:
		var ids: Array = _skin.sprites.keys()
		ids.reverse()
		for id: String in ids:
			var pose := _pose(id)
			var box: Rect2 = pose.box
			if pose.alpha < 0.2 or not box.has_point(point): continue
			var image: Image = _raster[_skin.sprites[id].src]
			var pixel := Vector2i((point - box.position) / box.size * Vector2(image.get_size()))
			if image.get_pixel(pixel.x, pixel.y).a8 >= 96: return id
	return ""

func _street_mask_matches(point: Vector2, rgb: Array) -> bool:
	if not _world.has_point(point):
		return false
	var pixel := _mask.get_pixel(floori(point.x), floori(point.y))
	return pixel.r8 == int(rgb[0]) and pixel.g8 == int(rgb[1]) and pixel.b8 == int(rgb[2])

func _nearby_street_target(point: Vector2, radius: float) -> String:
	for distance: float in [radius * 0.5, radius]:
		var match_id := ""
		for direction in range(8):
			var sample: Vector2 = point + Vector2.RIGHT.rotated(direction * PI / 4.0) * distance
			var id := _hit(sample)
			if id.is_empty():
				continue
			if not match_id.is_empty() and id != match_id:
				return ""
			match_id = id
		if not match_id.is_empty():
			return match_id
	return ""

func _target(point: Vector2, source: String) -> String:
	var candidates: Array[String] = []
	for action: Dictionary in _sim.rules.actions:
		if action.source == source and not candidates.has(action.target): candidates.append(action.target)
	var order: Array[String] = []
	for id: String in ["roof", "wire", "car", "outside"]:
		if candidates.has(id): order.append(id)
	for id in candidates:
		if not order.has(id): order.append(id)
	for id: String in _skin.sprites:
		if id != source and not order.has(id): order.append(id)
	for id: String in _skin.zones:
		if not order.has(id): order.append(id)
	for id in order:
		var box: Rect2 = _pose(id).box if _skin.sprites.has(id) else Layout.rect(_skin.zones[id].box)
		if box.has_point(point): return id
	return ""

func _draw() -> void:
	if _sim == null: return
	draw_set_transform_matrix(_tx)
	if _skin.get("framing", {}).has("backdrop"):
		_draw_art(_skin.framing.backdrop, _frame)
	var finishing_barricade := _street_scene.has("barricades") and _sim.phase == "reveal" and _sim.reveal_age < BARRICADE_FINAL_HOLD_MS
	if _sim.phase in ["reveal", "complete"] and not finishing_barricade:
		_draw_art(_skin.ending, _world)
		return
	if _street_scene.is_empty():
		_draw_art(_skin.scene, _world)
	else:
		_draw_street()
	if _street:
		if _street_scene.has("barricades"):
			_draw_street_barricades()
		else:
			for id: String in _sim.goals:
				_outline(_pose(id).box, Color("f4574a"))
		if not _sim.pending.is_empty():
			var id: String = _sim.pending.source
			if not _street_scene.is_empty():
				draw_set_transform_matrix(_tx * _street_sway(id))
			_outline(_pose(id).box, Color("f4574a"), _sim.pending_age / float(_sim.pending.duration))
			draw_set_transform_matrix(_tx)
	else:
		_draw_flood()
		if not _paired_source.is_empty() and _sim.phase == "playing":
			_outline(_pose(_paired_source).box, Color("ffe497"))
		if _hint_time > 0.0:
			var action: Dictionary = _sim.next_action()
			if not action.is_empty(): _outline(_pose(action.source).box, Color("ffe497"))

func _street_props(id: String) -> Dictionary:
	return _street_scene.scenery[id] if _street_scene.scenery.has(id) else _skin.sprites[id]

func _street_sway(id: String) -> Transform2D:
	var effect: Dictionary = _street_scene.sway.get(id, {})
	if _reduced_motion or effect.is_empty():
		return Transform2D.IDENTITY
	var pivot := Layout.point(effect.pivot)
	var time := _sim.elapsed / 1000.0
	var drift := sin(TAU * time / float(effect.period) + float(effect.phase))
	var gust := 0.23 * sin(time * 6.6 + float(effect.phase))
	var sway := Transform2D(deg_to_rad(float(effect.degrees) * (drift + gust)), Vector2.ZERO)
	sway.origin = pivot - sway * pivot
	return sway

func _draw_street() -> void:
	_draw_art(_skin.clean, _world)
	for prop_id: String in _street_scene.drawOrder:
		var prop := _street_props(prop_id)
		draw_set_transform_matrix(_tx * _street_sway(prop_id))
		_draw_art(prop.src, Layout.rect(prop.box))
	draw_set_transform_matrix(_tx)
	if not _reduced_motion:
		_draw_whirlpool(_sim.elapsed / 1000.0)
		_draw_street_rain(_sim.elapsed / 1000.0)

func _draw_street_barricades() -> void:
	var warning: Dictionary = _street_scene.barricades
	for id: String in _sim.goals:
		var box := Layout.rect(warning.zones[id])
		var age := _street_time_ms - float(_barricade_placed_at.get(id, 0.0))
		var slide := clampf(age / BARRICADE_DROP_MS, 0.0, 1.0) if not _reduced_motion else 1.0
		var settle := 1.0 - pow(1.0 - slide, 3.0)
		var size_factor := lerpf(0.86, 1.0, settle)
		var foot := box.get_center() + Vector2(0.0, box.size.y * 0.5)
		box.size *= size_factor
		box.position = foot - Vector2(box.size.x * 0.5, box.size.y) + Vector2(12.0, -27.0) * (1.0 - settle)
		_draw_art(warning.src, box, lerpf(0.4, 1.0, settle))

func _draw_whirlpool(time: float) -> void:
	var center := Layout.point(_street_scene.whirlpool.center)
	var radius := Layout.point(_street_scene.whirlpool.radius)
	for lane in range(3):
		var spiral := PackedVector2Array()
		for step in range(28):
			var fraction := float(step) / 27.0
			var angle := time * 1.8 + lane * TAU / 3.0 + fraction * TAU * 0.68
			var inset := lerpf(1.0, 0.18, fraction)
			spiral.append(center + Vector2(cos(angle), sin(angle)) * radius * inset)
		draw_polyline(spiral, Color(0.05, 0.23, 0.30, 0.32), 4.0, true)
		draw_polyline(spiral, Color(0.77, 0.93, 0.95, 0.60), 1.75, true)

func _draw_street_rain(time: float) -> void:
	var strokes := PackedVector2Array()
	for index in range(65):
		var speed := float(index % 7)
		var x := fposmod(index * 83.7 - time * (118.0 + speed * 10.0), _world.size.x + 27.0)
		var y := fposmod(index * 173.9 + time * (510.0 + speed * 31.0), _world.size.y)
		var from := Vector2(x, y)
		strokes.append(from)
		strokes.append(from + Vector2(-4.5 - speed, 17.0 + speed * 1.7))
	draw_multiline(strokes, Color(0.82, 0.91, 0.96, 0.22), 1.2, true)

func _draw_flood() -> void:
	var altered: Dictionary = {}
	for id: String in _skin.sprites:
		var data: Dictionary = _skin.sprites[id]
		if data.fixed: continue
		var pose := _pose(id)
		if pose.alpha < 1.0 or pose.box != Layout.rect(data.box) or _drag == id:
			altered[id] = pose
			if data.has("repair"): _draw_art(data.repair.src, Layout.rect(data.repair.box))
	for id: String in altered:
		var pose: Dictionary = altered[id]
		var box: Rect2 = pose.box
		if _drag == id: box.position = _pointer - _offset
		if pose.alpha > 0.0: _draw_art(_skin.sprites[id].src, box, 0.94 if id == _drag else pose.alpha)
	if "power" in _sim.goals:
		var point: Vector2 = _pose("breaker").box.get_center()
		draw_circle(point, 12.0, Color("35715d"))
		draw_polyline(PackedVector2Array([point + Vector2(-6, 0), point + Vector2(-1, 5), point + Vector2(7, -5)]), Color("fff0cb"), 3.0, true)

func _outline(box: Rect2, color: Color, fraction: float = 1.0) -> void:
	var points := PackedVector2Array()
	for i in range(37):
		var angle := -PI * 0.5 + TAU * fraction * (float(i) / 36.0)
		points.append(box.get_center() + Vector2(cos(angle), sin(angle)) * (box.size * 0.5 + Vector2(9, 8)))
	draw_polyline(points, Color("ffebd2"), 7.0, true)
	draw_polyline(points, color, 4.0, true)

func _draw_art(path: String, box: Rect2, alpha: float = 1.0) -> void:
	var art := _asset(path)
	if art != null:
		draw_texture_rect(art, box, false, Color(1.0, 1.0, 1.0, alpha))
