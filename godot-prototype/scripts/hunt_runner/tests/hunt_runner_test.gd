extends SceneTree
## Scene-level test: synthetic native GUI events go through the Control, cover
## transform and imported exact-colour mask. A panorama witness is brought into view before tapping.

const Runner = preload("res://scripts/hunt_runner/hunt_runner.gd")
const Scene = preload("res://scenes/hunt_runner.tscn")
const Pack = preload("res://scripts/hunt_runner/hunt_pack.gd")
const Rules = preload("res://scripts/hunt_runner/hunt_rules.gd")
const Camera = preload("res://scripts/hunt_runner/hunt_viewport.gd")
const Direction = preload("res://scripts/hunt_runner/hunt_performance.gd")
const AudioBank = preload("res://assets/hunt_runner/shared/audio/bank.tres")
const COMBINED_BEDROOM := "bedroom-night-check-v2"
const HOME_PREP := "quake-bedroom-v2"
const KITCHEN := "kitchen-before-cooking-v2"
const LAB := "campus-lab-check-v1"
const STREET := "storm-street-check-v2"
const FOREST := "forest-fire-sources-v2"
const IDs := [
	COMBINED_BEDROOM, KITCHEN, "clear-corridor-check-v2", HOME_PREP,
	STREET, FOREST,
	"campus-classroom-check-v1", "campus-lab-check-v1",
]
const TARGET_COUNTS := {"campus-classroom-check-v1": 3, COMBINED_BEDROOM: 10, HOME_PREP: 10, LAB: 10, KITCHEN: 11, STREET: 9, FOREST: 10}
const TIMES := {COMBINED_BEDROOM: 100, HOME_PREP: 100, KITCHEN: 90, STREET: 75, FOREST: 100}
const VARIANTS := ["quiet_electric", "kitchen_check", "corridor", "storm", "rain_street", "forest_edge", "quiet_electric", "quiet_electric"]

var _errors: Array[String] = []
var _context := ""
var _results: Array[Array] = []
var _exits: Array[bool] = []
var _probes := {}
var _empty_per_room := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_check(Pack.contract_ids() == IDs, "active hunt IDs include the merged bedroom and both campus packs")
	for retired: String in ["charging-bedroom", "typhoon-home", "thunder-park-v2"]:
		_check(not Pack.new(retired).error.is_empty(), "retired hunt cannot load: " + retired)
	for key in ["victory", "failure"]:
		var wave := AudioBank.get_meta("resources")[key] as AudioStreamWAV
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(wave.data)
		_check(wave.mix_rate == 44100 and wave.format == AudioStreamWAV.FORMAT_16_BITS and digest.finish().hex_encode() == AudioBank.get_meta("approved_pcm_sha256")[key], "approved PCM remains exact after import: " + key)
	var v := Vector2(390.0, 844.0)
	var art := Vector2(720.0, 1280.0)
	var camera := Camera.cover(v, art)
	_check(is_equal_approx(camera.x.length(), camera.y.length()), "camera is uniformly scaled")
	_check(is_equal_approx((camera * art).y, v.y) and camera.origin.x < 0.0, "portrait cover with shared inverse")
	_check((camera.affine_inverse() * (camera * Vector2(343.0, 635.0))).is_equal_approx(Vector2(343.0, 635.0)), "cover input inverse")
	for i in range(IDs.size()):
		_context = IDs[i]
		var before := _errors.size()
		var runner := await _launch(_context)
		if runner.run == null:
			_check(false, "registered pack loaded: " + runner.pack.error)
			runner.free()
			continue
		_check(runner.size.is_equal_approx(Vector2(576, 1024)), "root has exactly the native reference size")
		_check(runner.pack.rules["id"] == _context and runner.pack.rules["seconds"] == TIMES.get(_context, 50), "identity and authored limit")
		_check(runner.run.target_count() == TARGET_COUNTS.get(_context, 5), "authored target count")
		_check(runner.pack.texture("safe").resource_path.begins_with(Pack.BASE + _context + "/"), "the pack's own original ending is loaded")
		if runner.pack.performance.is_empty():
			var variant: String = runner.pack.presentation["audio"]
			_check(("legacy/" if variant != "storm" else "") + variant == VARIANTS[i], "correct source legacy profile")
		else:
			_check(runner.pack.performance["sound"] == VARIANTS[i], "correct source authored performance")
			var duration := runner.run.duration_ms
			_check(Direction.tier(runner.pack.performance, duration * 0.25 - 1.0, duration) == 0 and Direction.tier(runner.pack.performance, duration * 0.25, duration) == 1 and Direction.tier(runner.pack.performance, duration * 0.75, duration) == 3, "quarters follow the shared challenge clock")
		if _context == HOME_PREP:
			_check(runner.pack.presentation["characterAudio"] == "none", "typhoon never re-enables voice startles")
		var ids := _world_probes(runner)
		if ids.size() == runner.run.target_count() and _empty_per_room.has(runner._room_id):
			if _context == LAB:
				await _check_touch_gestures(runner, _probes[ids[0]])
			if _context == STREET:
				_check_panorama_gestures(runner, ids)
			if _context in [COMBINED_BEDROOM, HOME_PREP, LAB, KITCHEN, FOREST]:
				await _check_collection_tray(runner, ids)
			if _context == COMBINED_BEDROOM:
				await _check_room_switch(runner, ids)
			elif _context == HOME_PREP:
				await _check_preparedness_rooms(runner)
			elif _context == KITCHEN:
				await _check_kitchen_rooms(runner)
			elif _context == FOREST:
				_check_forest_room_switch(runner)
			await _win_from_pointers(runner, ids)
			await process_frame
			runner.free()
			runner = await _launch(_context)
			_fail_from_clock(runner, ids)
			await process_frame
			runner.free()
			runner = await _launch(_context)
			_fail_from_penalty(runner, ids)
			await process_frame
			runner.free()
			runner = await _launch(_context)
			_exit_without_result(runner)
			await process_frame
		runner.free()
		if _errors.size() == before:
			print("PASS hunt ", _context, " (", ids.size(), " exact-mask targets; win, natural/penalty failure, pause, hints, exit)")
	_context = "unsupported"
	var invalid := await _launch("campus-playground-check-v1")
	_check(invalid.run == null and not invalid.pack.error.is_empty(), "disabled drafts cannot be configured")
	_click_control(invalid.get_node("Modal/Back"))
	_check(_results.is_empty() and _exits.size() == 1, "bad configuration can leave without an outcome")
	invalid.free()
	_context = "summary"
	if _errors.is_empty():
		print("All ", IDs.size(), " hunt runner packs passed native GUI and terminal tests.")
	else:
		printerr("Native hunt failures: ", _errors.size())
	quit(0 if _errors.is_empty() else 1)

func _launch(id: String) -> Runner:
	_results.clear()
	_exits.clear()
	var page := Scene.instantiate() as Runner
	var entry := {"id": id, "title": "测试关卡", "engine": "scene-hunt", "knowledge": "原配置", "muted": true}
	page.configure(entry)
	entry["id"] = "mutated-after-configure"
	page.finished.connect(func(won: bool, elapsed_seconds: float) -> void: _results.append([won, elapsed_seconds]))
	page.exited.connect(func() -> void: _exits.append(true))
	root.add_child(page)
	page.set_process(false)
	await process_frame
	return page

func _win_from_pointers(page: Runner, ids: Array[String]) -> void:
	_check(page.run.phase == Rules.Phase.PLAYING and page.run.elapsed_ms == 0.0, "entry launches an untouched fresh attempt")
	_check(not page._hud.hints_visible(), "clues hidden by default")
	_click_control(page.get_node("HUD/Hint"))
	_check(page._hud.hints_visible() and page.run.elapsed_ms == 0.0, "real hint button shows silhouettes without deduction")
	_click_control(page.get_node("HUD/Hint"))
	_check(not page._hud.hints_visible(), "hint button toggles silhouettes")
	_tap_at(page, _empty_per_room[page._room_id], true)
	_check(page.run.elapsed_ms == 5000.0 and page.run.penalty_age_ms == 0.0, "touch and its emulated mouse cost exactly one five-second penalty")
	if _context == KITCHEN:
		_check(page._world._photo_head_pose() == "wrong", "a wrong touch gives a visibly concerned portrait")
		_check(page._world._photo_head_emoji_age("wrong") == 0.0, "a wrong touch starts its reaction sticker")
	_click_control(page.get_node("HUD/Pause"))
	var modal := page.get_node("Modal/PauseLayer/PauseOverlay") as Control
	_check(modal.visible, "pause overlay opens from native pointer")
	var actions: Array[String] = []
	for child in modal.get_node("Card").get_children():
		if child is Button and child.is_visible_in_tree():
			actions.append(child.text)
	_check(actions == ["继续", "重新开始"], "pause exposes only resume and restart")
	var resume_button := modal.get_node("Card/Resume") as Button
	var restart_button := modal.get_node("Card/Restart") as Button
	var restart_style := restart_button.get_theme_stylebox("normal") as StyleBoxTexture
	var resume_style := resume_button.get_theme_stylebox("normal") as StyleBoxTexture
	_check(restart_style != null and resume_style != null and restart_style.texture == resume_style.texture and resume_style.texture == preload("res://assets/hunt_runner/shared/ui/modal-button-v2.webp"), "both pause buttons use the painted artwork")
	_check(resume_button.size.is_equal_approx(restart_button.size) and not resume_button.get_rect().intersects(restart_button.get_rect()), "pause buttons are equally sized and separated")
	_advance(page, 1300.0)
	_check(page.run.elapsed_ms == 5000.0, "paused time does not pass")
	await _click_pause_action(page, "Restart")
	_check(page.run.elapsed_ms == 0.0 and page.run.found.is_empty() and _results.is_empty() and not page._hud.hints_visible(), "pause restart clears state without reporting")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Resume")
	_check(not paused, "resume closes pause")
	_click_control(page.get_node("HUD/Hint"))
	page.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_advance(page, 2300.0)
	_check(page.run.elapsed_ms == 0.0 and not page._hud.hints_visible(), "background freezes the clock and closes hints")
	page.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_click_control(page.get_node("HUD/Hint"))
	_tap_at(page, _probes[ids[0]])
	_check(page.run.marking_id == ids[0] and not page._hud.hints_visible(), "exact target starts one circle and closes hints")
	if _context == KITCHEN:
		_check(page._world._photo_head_pose() == "right", "a correct touch immediately winks")
		_check(page._world._photo_head_emoji_age("right") == 0.0, "a correct touch starts its reaction sticker")
	_tap_at(page, _probes[ids[1]])
	_check(page.run.marking_id == ids[0] and page.run.found.is_empty(), "valid tap while marking is not queued")
	_tap_at(page, _empty_per_room[page._room_id])
	_check(page.run.elapsed_ms == 5000.0 and page.run.marking_id == ids[0], "miss during nonfinal circle deducts time")
	_advance(page, 799.0)
	_check(page.run.marking_id == ids[0] and page.run.found.is_empty(), "mark takes the original full 800 ms")
	_advance(page, 1.0)
	_check(page.run.found == [ids[0]] and page.run.marking_id.is_empty(), "first circle ends without consuming buffered clicks")
	var after_circle := page.run.elapsed_ms
	_tap_at(page, _probes[ids[0]])
	_check(page.run.elapsed_ms == after_circle and page.run.marking_id.is_empty(), "a repeat on a found object is not a miss")
	for i in range(1, ids.size() - 1):
		_select_target_room(page, ids[i])
		_tap_at(page, _probes[ids[i]], i % 2 != 0)
		_check(page.run.marking_id == ids[i], "native pointer selects exact mask of " + ids[i])
		_advance(page, 800.0)
		if _context == FOREST:
			_check_collection_explanation(page)
	_check(page.run.found.size() == ids.size() - 1, "all except final marked")
	_select_target_room(page, ids.back())
	var last_valid_time := page.run.duration_ms - 1.0
	_advance(page, last_valid_time - page.run.elapsed_ms)
	_tap_at(page, _probes[ids.back()], true)
	_check(page.run.final_mark_pending(), "a real final pointer just before the deadline is accepted")
	if _context in [COMBINED_BEDROOM, HOME_PREP, KITCHEN, FOREST]:
		var room := page._room_id
		var switch := page.get_node("HUD/RoomSwitch") as Button
		_click_control(switch)
		_check(switch.disabled and page._room_id == room, "the final accepted circle finishes in its room")
	_tap_at(page, _empty_per_room[page._room_id])
	_check(page.run.elapsed_ms == last_valid_time and page.run.final_mark_pending(), "the last accepted circle protects against later misses")
	_advance(page, 799.0)
	_check(page.run.phase == Rules.Phase.PLAYING and page.run.elapsed_ms == page.run.duration_ms and page.run.final_mark_pending(), "deadline clamps the clock but protects the final circle")
	_advance(page, 1.0)
	_check(page.run.phase == Rules.Phase.REVEAL and page._world.ending_visible() and page._audio.last_cue == "resolve", "the actual safe art and profile cue are shown before settlement")
	_check(page.run.found == ids and _results.is_empty(), "all true targets found without early reward")
	var uses_collection := bool(page.pack.presentation.get("collectionTray", false))
	if uses_collection:
		var caption := page.get_node("HUD/Caption/Text") as Label
		_check(caption.text == page.pack.target_text(ids.back(), "lesson"), "last explanation stays on the safe scene")
		for id in ids:
			var thumbnail := _collection_tray(page).get_node("Clue_%s/Thumbnail" % id) as TextureRect
			_check(thumbnail.visible, "completed collection retains " + id)
			if _context == KITCHEN:
				var art: Pack = page.pack.room_pack(page.pack.room_for_target(id))
				var photo := art.texture("collection:" + id)
				_check(photo != null and thumbnail.texture == photo, "the persisted tile uses its room photograph: " + id)
	if _context in [COMBINED_BEDROOM, HOME_PREP, LAB, KITCHEN, FOREST]:
		_check_thumbnail_label(page, ids.back())
		_check_collection_explanation(page)
	if _context in [COMBINED_BEDROOM, HOME_PREP, KITCHEN, FOREST]:
		var last_room := page._room_id
		var last_art := page._world.safe_art()
		_select_target_room(page, ids[0])
		_check(page._world.ending_visible() and page._world.safe_art() != last_art, "room paintings remain available in the completed scene")
		_switch_room(page, last_room)
	_click_control(page.get_node("HUD/Pause"))
	_advance(page, 800.0)
	_check(page.run.reveal_ms == 0.0 and _results.is_empty(), "the ending view can pause without an early handoff")
	await _click_pause_action(page, "Resume")
	var expected_hold := float(page.pack.rules["revealMs"]) if uses_collection else 650.0
	_check(page.run.reveal_duration_ms == expected_hold, "the ending has the correct reading time")
	_advance(page, expected_hold - 1.0)
	_check(_results.is_empty(), "settlement waits for the safe-scene hold")
	_advance(page, 1.0)
	_advance(page, 2000.0)
	_check(_results == [[true, page.run.duration_ms / 1000.0]] and _exits.is_empty(), "one win with penalized capped time, never exit")

func _collection_tray(page: Runner) -> Control:
	return page.get_node("HUD/CollectionScroll/Clues") as Control

func _check_collection_tray(page: Runner, ids: Array[String]) -> void:
	var tray := _collection_tray(page)
	_check(tray.visible and tray.get_children().filter(func(tile: Control) -> bool: return tile.visible).size() == ids.size(), "all hazards share one collection strip")
	if not bool(page.pack.presentation.get("collectionTray", false)):
		_check(false, "this level uses the collection layout")
		return
	await _check_collection_scroll_tray(page, tray)
	if _context == COMBINED_BEDROOM:
		await _check_header_clock(page)
	var first := tray.get_node("Clue_" + ids[0]) as Control
	var first_thumbnail := first.get_node("Thumbnail") as TextureRect
	var first_icon := first.get_node("Icon") as TextureRect
	var first_label := first.get_node("ShortName") as Label
	var counter := page.get_node("HUD/Eyebrow") as Label
	var caption := page.get_node("HUD/Caption/Text") as Label
	_check(counter.text == "已找到 0 / %d" % ids.size() and not first_thumbnail.visible and not first_label.visible and not first_icon.visible, "unfound slots hide names, silhouettes and thumbnails")
	_click_control(page.get_node("HUD/Hint"))
	_check(first_icon.visible and not first_thumbnail.visible and not first_label.visible, "hint reveals the silhouette only")
	_tap_at(page, _probes[ids[0]], true)
	_advance(page, page.run.mark_duration_ms)
	var first_lesson := page.pack.target_text(ids[0], "lesson")
	_check(counter.text == "已找到 1 / %d" % ids.size() and first_thumbnail.visible and first_label.visible and not first_icon.visible, "exact hit fills exactly one slot")
	if _context == KITCHEN:
		var photo := page.pack.texture("collection:" + ids[0])
		_check(photo != null and first_thumbnail.texture == photo, "the found tile shows the authored photograph")
		_check(first_icon.texture == page.pack.texture("icon:" + ids[0]), "the hint keeps the original silhouette")
	else:
		var crop := first_thumbnail.texture as AtlasTexture
		var target_region := page.pack.art_texture_region(page.pack.bounds(ids[0]))
		_check(crop != null and crop.atlas == page.pack.texture("scene") and crop.region.encloses(target_region), "thumbnail is cropped from the same scene")
	_check(caption.text == first_lesson, "correct hit shows the associated explanation")
	_check_thumbnail_label(page, ids[0])
	_check_collection_explanation(page)
	var clip := tray.get_parent() as Control
	_check(clip.get_global_rect().encloses(first.get_global_rect()), "finding a target scrolls its card fully into view")
	_tap_at(page, _probes[ids[1]])
	_advance(page, page.run.mark_duration_ms)
	_check(counter.text == "已找到 2 / %d" % ids.size() and caption.text == page.pack.target_text(ids[1], "lesson"), "explanations follow actual discovery order")
	var before_review := page.run.elapsed_ms
	_click_control(first.get_node("Review"))
	_check(caption.text == first_lesson and page.run.elapsed_ms == before_review, "tapping a collected tile recalls its explanation without a penalty")
	_check_collection_explanation(page)
	if _context == LAB:
		_check_collection_popover_passthrough(page)
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Restart")
	_check(counter.text == "已找到 0 / %d" % ids.size() and not first_thumbnail.visible and not first_label.visible, "restarting clears collected cards")
	var popup := page.get_node("HUD/Caption") as Control
	_check(is_zero_approx(tray.position.x), "restarting returns the strip to its first group")
	_check(popup.visible, "restart shows its new opening guidance")
	if _context == LAB:
		var timer := page.get_node("HUD/CollectionFeedbackTimer") as Timer
		timer.stop()
		timer.timeout.emit()
		_check(not popup.visible, "guidance hides instead of remaining beside the shelf")

func _check_collection_scroll_tray(page: Runner, tray: Control) -> void:
	var clip := tray.get_parent() as Control
	var hint := page.get_node("HUD/Hint") as Control
	_check(not page.has_node("HUD/PreviousGroup") and not page.has_node("HUD/NextGroup"), "the footer has no group navigation buttons")
	_check(not page.has_node("HUD/Caption/Latest"), "names are shown once, beneath their cards")
	_check(tray is HBoxContainer and clip.clip_contents and tray.get_child_count() == page.run.target_count(), "all cards use a single clippable row")
	var first := tray.get_child(0) as Control
	var last := tray.get_child(tray.get_child_count() - 1) as Control
	_check(first.position.y == last.position.y and first.position.x < last.position.x, "first and last cards share one row")
	_check(clip.get_global_rect().encloses(first.get_global_rect()) and not clip.get_global_rect().intersects(last.get_global_rect()), "the initial strip shows the first group without squeezing the whole collection")
	_check(hint.size.y >= 44.0 and hint.get_global_rect().position.y >= clip.get_global_rect().end.y, "the hint is placed below the strip")
	_check(is_equal_approx(hint.get_global_rect().get_center().x, page.get_global_rect().get_center().x), "the hint is centered in the footer")
	_check(hint.size.is_equal_approx(Vector2(250.0, 80.0)), "both extended collection layouts use the lab hint button size")
	var start := clip.get_global_rect().get_center() + Vector2(60.0, 0.0)
	var end := start - Vector2(120.0, 0.0)
	_screen_touch(start, 818, true)
	_screen_drag(end, 818, end - start)
	_screen_touch(end, 818, false)
	_check(tray.position.x < 0.0, "native touch drag scrolls the strip horizontally")
	var dragged_position := tray.position.x
	_mouse_drag(end, start)
	_check(is_zero_approx(tray.position.x), "desktop drag can return to the first cell")
	_mouse_drag(start, end)
	_check(is_equal_approx(tray.position.x, dragged_position), "desktop drag can scroll toward the remaining cards")
	_check(page.run.elapsed_ms == 0.0 and page.run.found.is_empty() and page.run.marking_id.is_empty(), "scrolling never hits or penalizes the scene")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Resume")
	_check(is_equal_approx(tray.position.x, dragged_position), "pausing and resuming preserves the current group")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Restart")
	_check(is_zero_approx(tray.position.x), "restarting before any find returns to the first group")

func _check_header_clock(page: Runner) -> void:
	var footer := page.get_node("HUD/CollectionFooter") as Control
	var clock := page.get_node("HUD/Countdown") as Label
	var title := page.get_node("HUD/Title") as Control
	var switch := page.get_node("HUD/RoomSwitch") as Button
	_check(clock.visible and not footer.get_global_rect().intersects(clock.get_global_rect()), "the countdown remains above the collection footer")
	_check(clock.get_global_rect().position.y >= title.get_global_rect().end.y, "the countdown sits below the title")
	var rail := page._hud.get_global_transform_with_canvas() * page._hud._countdown_rect(76.0)
	_check(switch.visible and switch.get_global_rect().position.y >= rail.end.y and not switch.get_global_rect().intersects(clock.get_global_rect()), "one room switch sits below the countdown rail")
	var photo := page._world.get_global_rect()
	_check(photo.encloses(switch.get_global_rect()) and switch.get_global_rect().position.x > photo.get_center().x and switch.get_global_rect().position.y - photo.position.y <= 16.0, "the room switch occupies the photo's top-right corner")
	_check(switch.text.is_empty() and switch.accessibility_name == "去洗手间", "the icon has an accessible destination without a visible label")
	_check(switch.icon != null and switch.icon.resource_path.ends_with("switch-room-bathroom.png"), "the outbound switch uses new bathroom artwork")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		_check(switch.get_theme_stylebox(state) is StyleBoxEmpty, "the room icon has no button frame in state " + state)
	_check(not page.has_node("HUD/Room_bedroom") and not page.has_node("HUD/Room_bathroom") and not page._world.has_node("RoomDoor"), "the room switch replaces tabs and photo controls")
	_check(switch.size.is_equal_approx(Vector2(64.0, 64.0)) and switch.get_theme_constant("icon_max_width") == 54, "the small room icon retains its 64-unit click area")
	var remaining := page.run.remaining_ratio()
	_check(clock.text == "01:40", "the rail shows the full shared time at the start")
	_advance(page, 2000.0)
	_check(clock.text == "01:38" and page.run.remaining_ratio() < remaining and is_equal_approx(page._hud._remaining, page.run.remaining_ratio()), "the shared clock drives the countdown and header meter")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Restart")

func _check_thumbnail_label(page: Runner, id: String) -> void:
	var card := _collection_tray(page).get_node("Clue_" + id)
	var label := card.get_node("ShortName") as Label
	var thumbnail := card.get_node("Thumbnail") as Control
	var expected_name := page.pack.target_text(id, "shortName")
	if expected_name.is_empty():
		expected_name = page.pack.target_text(id, "name")
	_check(thumbnail.visible and label.visible and label.text == expected_name and label.position.y >= thumbnail.position.y + thumbnail.size.y, "the identified name is displayed beneath its thumbnail")

func _check_collection_explanation(page: Runner) -> void:
	var panel := page.get_node("HUD/Caption") as Control
	var label := panel.get_node("Text") as Label
	var footer := page.get_node("HUD/CollectionFooter") as Control
	if _context in [COMBINED_BEDROOM, HOME_PREP, KITCHEN, FOREST]:
		var hint := page.get_node("HUD/Hint") as Control
		var strip := _collection_tray(page).get_parent() as Control
		_check(panel.visible and footer.get_global_rect().encloses(panel.get_global_rect()), "the shared explanation fits inside the footer")
		_check(panel.get_global_rect().end.y < strip.get_global_rect().position.y and strip.get_global_rect().end.y < hint.get_global_rect().position.y, "the detail card is above the strip and the hint is below")
		_check(panel.get_child_count() == 1 and panel.get_global_rect().encloses(label.get_global_rect()), "the explanation strip contains text alone")
		_check(is_equal_approx(panel.size.y, 44.0) and is_equal_approx(label.size.x, panel.size.x - 28.0) and label.horizontal_alignment == HORIZONTAL_ALIGNMENT_CENTER, "the strip is shorter and the text uses the previous photograph space")
		_check(not page.has_node("HUD/CollectionFeedbackTimer"), "the latest explanation remains available during navigation")
		return
	var timer := page.get_node("HUD/CollectionFeedbackTimer") as Timer
	_check(panel.visible and panel.get_global_rect().end.y < footer.get_global_rect().position.y and panel.mouse_filter == Control.MOUSE_FILTER_IGNORE and label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "the explanation is a non-blocking popover above the footer")
	_check(timer.one_shot and not timer.is_stopped() and timer.time_left <= 3.0, "the explanation has a short automatic dismissal")

func _check_collection_popover_passthrough(page: Runner) -> void:
	var panel := page.get_node("HUD/Caption") as Control
	var rect := panel.get_global_rect().grow(-6.0)
	var world_to_viewport := page._world.get_global_transform_with_canvas() * page._world.camera
	var point := Vector2.INF
	for y in range(ceili(rect.position.y), floori(rect.end.y), 4):
		for x in range(ceili(rect.position.x), floori(rect.end.x), 8):
			var candidate := Vector2(x, y)
			var world_point := world_to_viewport.affine_inverse() * candidate
			if not Rect2(Vector2.ZERO, Vector2(page.pack.world_size)).has_point(world_point):
				continue
			if page.pack.hit(world_point, 24.0).is_empty():
				point = candidate
				break
		if point.is_finite():
			break
	_check(point.is_finite(), "there is a blank interactive scene point below the popover")
	if point.is_finite():
		var elapsed := page.run.elapsed_ms
		_mouse_click(point, 0)
		_check(page.run.elapsed_ms == elapsed + page.run.miss_penalty_ms, "clicks pass through the popover into the scene")

func _check_room_switch(page: Runner, ids: Array[String]) -> void:
	var rooms := page.pack.room_ids()
	_check(rooms == ["bedroom", "bathroom"], "the same patrol opens both rooms")
	if rooms.size() != 2:
		return
	var tray := _collection_tray(page)
	var figure := tray.get_node("Clue_" + ids[0]) as Control
	var bathroom_card := tray.get_node("Clue_" + ids.back()) as Control
	var counter := page.get_node("HUD/Eyebrow") as Label
	var switch := page.get_node("HUD/RoomSwitch") as Button
	var bathroom_icon := switch.icon
	_click_control(page.get_node("HUD/Pause"))
	_check(switch.disabled and paused, "the room switch is disabled while paused")
	_click_control(switch)
	_check(page._room_id == rooms[0] and paused, "a backdrop click keeps the current room paused")
	await _click_pause_action(page, "Resume")
	_tap_at(page, _probes[ids[0]])
	_advance(page, page.run.mark_duration_ms - 100.0)
	var elapsed := page.run.elapsed_ms
	_switch_room(page, rooms[1], true)
	_check(page._room_id == rooms[1] and page.run.elapsed_ms == elapsed, "switching preserves the same clock")
	_check(switch.text.is_empty() and switch.accessibility_name == "回卧室", "the same top icon offers a return from the second room")
	_check(switch.icon != null and switch.icon != bathroom_icon and switch.icon.resource_path.ends_with("switch-room-bedroom.png"), "the return switch uses distinct bedroom artwork")
	var shade := page._world.get_node("RoomTransition") as ColorRect
	_check(shade.color.a > 0.0 and shade.mouse_filter == Control.MOUSE_FILTER_IGNORE, "changing rooms fades in without blocking scene taps")
	_check(page.run.marking_id == ids[0] and not page._world.accepts_target(ids[0]), "a pending circle stays in its originating room")
	_advance(page, 100.0)
	elapsed = page.run.elapsed_ms
	_check(page.run.found == [ids[0]], "a pending find is collected exactly once after switching")
	_check(counter.text == "已找到 1 / 10" and figure.visible and figure.get_node("Thumbnail").visible and bathroom_card.visible, "the strip keeps discoveries from both rooms")
	page._on_keyboard_target(ids[0])
	_check(page.run.elapsed_ms == elapsed and page.run.marking_id.is_empty(), "cross-room keyboard target is ignored")
	_tap_at(page, _empty_per_room[rooms[1]])
	_check(page.run.elapsed_ms == elapsed + page.run.miss_penalty_ms and page.run.penalty_age_ms == 0.0, "a miss costs the shared penalty in the second room")
	elapsed = page.run.elapsed_ms
	_switch_room(page, rooms[0])
	_check(page.run.elapsed_ms == elapsed and page.run.penalty_age_ms < 0.0 and page.run.miss_age_ms < 0.0, "switch clears the old penalty marker and retains spent time")
	_switch_room(page, rooms[1])
	_tap_at(page, _probes[ids.back()])
	_advance(page, page.run.mark_duration_ms)
	_check(page.run.found == [ids[0], ids.back()] and counter.text == "已找到 2 / 10", "second room uses its own hit mask")
	var clip := tray.get_parent() as Control
	_check(clip.get_global_rect().encloses(bathroom_card.get_global_rect()), "a bathroom find scrolls the shared shelf to its own card")
	var crop := (bathroom_card.get_node("Thumbnail") as TextureRect).texture as AtlasTexture
	_check(crop.atlas == page.pack.room_pack(rooms[1]).texture("scene"), "the bathroom thumbnail comes from the bathroom painting")
	var scroll := tray.position.x
	var caption := page.get_node("HUD/Caption/Text") as Label
	var bathroom_lesson := page.pack.target_text(ids.back(), "lesson")
	_switch_room(page, rooms[0])
	_check(tray.position.x == scroll and figure.get_node("Thumbnail").visible and bathroom_card.get_node("Thumbnail").visible, "returning retains both cards and the strip's scroll")
	_check(caption.text == bathroom_lesson and switch.icon == bathroom_icon, "returning preserves the explanation and restores the bathroom icon")
	var old_found := page.run.found.size()
	elapsed = page.run.elapsed_ms
	_tap_at(page, _probes[ids[0]])
	_check(page.run.found.size() == old_found and page.run.elapsed_ms == elapsed, "returning to a found hazard retains its completed state")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Restart")
	_check(page._room_id == rooms[0] and page.run.found.is_empty() and counter.text == "已找到 0 / 10", "restarting returns to the first room and clears the entire strip")

func _check_preparedness_rooms(page: Runner) -> void:
	var rooms := page.pack.room_ids()
	_check(rooms == ["living-room", "bedroom"], "the home inspection starts in the living room")
	if rooms.size() != 2:
		return
	var button := page.get_node("HUD/RoomSwitch") as Button
	var clock := page.get_node("HUD/Countdown") as Label
	var view := page._world.get_global_rect()
	var switch_box := button.get_global_rect()
	_check(view.encloses(switch_box) and switch_box.position.x > view.get_center().x and switch_box.position.y - view.position.y <= 16.0, "the room switch sits over the scene in the upper right")
	var bedroom_icon := page.pack.texture("roomSwitch:bedroom")
	_check(bedroom_icon != null and button.icon == bedroom_icon and button.text.is_empty() and button.flat and button.accessibility_name == "去卧室" and clock.text == "01:40", "the bedroom destination starts with its unframed icon and accessible name")
	_advance(page, 3000.0)
	_switch_room(page, rooms[1], true)
	_check(button.text == "回客厅" and button.icon == null and not button.flat and clock.text == "01:37", "the bedroom inherits time and offers the labeled return to the living room")
	_switch_room(page, rooms[0])
	_check(button.icon == bedroom_icon and button.text.is_empty() and button.flat, "returning to the living room restores the bedroom icon")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Restart")

func _check_forest_room_switch(page: Runner) -> void:
	var button := page.get_node("HUD/RoomSwitch") as Button
	var trail_icon := page.pack.texture("roomSwitch:trail")
	var clearing_icon := page.pack.texture("roomSwitch:clearing")
	_check(trail_icon != null and clearing_icon != null and trail_icon != clearing_icon, "each forest destination has its own icon")
	_check(button.icon == trail_icon and button.accessibility_name == "去步道", "the clearing offers the trail icon")
	var view := page._world.get_global_rect()
	var button_rect := button.get_global_rect()
	_check(view.encloses(button_rect) and button_rect.end.x == view.end.x - 16.0 and button_rect.position.y == view.position.y + 12.0, "the forest switch is inset in the scene's top-right corner")
	_switch_room(page, "trail", true)
	_check(button.icon == clearing_icon and button.accessibility_name == "回空地" and button.get_global_rect() == button_rect, "the same hit area shows the return icon")
	_check(button.text.is_empty() and button.flat, "the switch uses a frame-free icon")
	_switch_room(page, "clearing")
	_check(button.icon == trail_icon, "returning restores the trail icon")

func _check_kitchen_rooms(page: Runner) -> void:
	var rooms := page.pack.room_ids()
	_check(rooms == ["kitchen", "living-room", "corridor"], "the kitchen review contains three ordered scenes")
	if rooms.size() != 3:
		return
	var switch := page.get_node("HUD/RoomSwitch") as Button
	var expected := ["去客厅", "去楼道", "回厨房"]
	var clock := page.get_node("HUD/Countdown") as Label
	_check(clock.text == "01:30", "three rooms share a 90-second timer")
	for i in rooms.size():
		var destination_icon := page.pack.texture("roomSwitch:" + rooms[(i + 1) % rooms.size()])
		_check(page._room_id == rooms[i] and destination_icon != null and switch.icon == destination_icon and switch.text.is_empty() and switch.accessibility_name == expected[i], "the destination photo is visible and its accessible name is correct")
		var room_pack: Pack = page.pack.room_pack(rooms[i])
		_check(room_pack.skin.get("photoHeads", []).size() == 2 and room_pack.texture("photoHeadsBody") != null, "both photo heads draw behind the room body overlay")
		_check(room_pack.skin.has("photoHeadEmojiBox") and room_pack.texture("photoHeadEmoji:right") != null and room_pack.texture("photoHeadEmoji:wrong") != null, "both pictured reactions are configured for the room")
		for id in ["mother", "child"]:
			for pose in ["idle", "right", "wrong"]:
				_check(room_pack.texture("photoHead:" + id + ":" + pose) != null, "room has the configured pose: " + id + " " + pose)
		_click_control(switch)
		_check(page.run.elapsed_ms == 0.0 and page.run.found.is_empty(), "room switching never consumes time or counts a target")
	_check(page._room_id == rooms[0], "three-room navigation returns to the kitchen")
	var head: Dictionary = page.pack.skin["photoHeads"][0]
	var initial := page._world._photo_head_transform(head, 0)
	_check(page._world._photo_head_pose() == "idle", "an untouched room uses neutral head art")
	_advance(page, 360.0)
	var swinging := page._world._photo_head_transform(head, 0)
	_check(not swinging.is_equal_approx(initial), "the live idle head gently sways")
	_click_control(page.get_node("HUD/Pause"))
	_advance(page, 350.0)
	_check(page._world._photo_head_transform(head, 0).is_equal_approx(swinging), "pausing freezes head motion")
	await _click_pause_action(page, "Restart")
	_check(page._world._photo_head_transform(head, 0).is_equal_approx(initial) and page._world._photo_head_pose() == "idle", "retry resets head motion and expression")

func _fail_from_clock(page: Runner, ids: Array[String]) -> void:
	_advance(page, page.run.duration_ms - 100.0)
	_tap_at(page, _probes[ids[0]])
	_check(page.run.marking_id == ids[0], "valid nonfinal just before deadline")
	_advance(page, 100.0)
	_check(page.run.found == [ids[0]], "already accepted nonfinal counts at natural timeout")
	_assert_failed(page, ids.back())

func _fail_from_penalty(page: Runner, ids: Array[String]) -> void:
	for i in range(int(page.run.duration_ms / page.run.miss_penalty_ms) - 1):
		_tap_at(page, _empty_per_room[page._room_id], i % 2 == 0)
	_check(page.run.elapsed_ms == page.run.duration_ms - page.run.miss_penalty_ms and page.run.phase == Rules.Phase.PLAYING, "rapid misses deduct separately")
	_tap_at(page, _probes[ids[0]])
	_check(page.run.marking_id == ids[0], "nonfinal circle still starts after 9 misses")
	_tap_at(page, _empty_per_room[page._room_id])
	_check(page.run.found.is_empty(), "penalty exhaustion cancels a nonfinal in-flight circle")
	_assert_failed(page, ids[0])

func _assert_failed(page: Runner, id: String) -> void:
	var count := page.run.found.size()
	_check(page.run.phase == Rules.Phase.FAILED and page.run.elapsed_ms == page.run.duration_ms, "failure clamps immediately at deadline")
	_check(not page._world.ending_visible() and page._audio.last_cue == "failure" and page.get_node("Modal").visible, "failure shows a distinct card and original failure cue, never the safe painting")
	_tap_at(page, _probes[id], true)
	_check(page.run.found.size() == count and page.run.marking_id.is_empty(), "late pointer after timeout cannot mark")
	_advance(page, 1099.0)
	_check(_results.is_empty(), "brief failure presentation precedes parent settlement")
	_advance(page, 1.0)
	_advance(page, 2000.0)
	_check(_results == [[false, page.run.duration_ms / 1000.0]] and _exits.is_empty(), "one failed result, never won or exited")

func _exit_without_result(page: Runner) -> void:
	_click_control(page.get_node("HUD/Back"))
	_click_control(page.get_node("HUD/Back"))
	_advance(page, page.run.duration_ms)
	_check(_results.is_empty() and _exits.size() == 1, "back emits one exit and no reward or failure")

func _check_touch_gestures(page: Runner, target: Vector2) -> void:
	var scene_target := _viewport_point(page, target)
	var hint := (page.get_node("HUD/Hint") as Control).get_global_rect().get_center()
	# The web backend forwards the browser's identifier, which need not be zero.
	_screen_touch(hint, 813, true)
	_mouse_click(hint, InputEvent.DEVICE_ID_EMULATION)
	_screen_touch(hint, 813, false)
	_check(page._hud.hints_visible() and page.run.elapsed_ms == 0.0, "HUD touch opens hints without a scene penalty")
	_click_control(page.get_node("HUD/Hint"))

	var accumulated_before := Input.use_accumulated_input
	_screen_touch(scene_target, 814, true)
	_check(page.run.marking_id.is_empty() and not Input.use_accumulated_input, "touch down waits for release and preserves drag samples")
	_screen_drag(scene_target + Vector2(28, 0), 814)
	_screen_drag(scene_target, 814)
	_screen_touch(scene_target, 814, false)
	_check(page.run.marking_id.is_empty() and page.run.elapsed_ms == 0.0, "a drag back to its starting point has no outcome")
	_check(Input.use_accumulated_input == accumulated_before, "touch release restores input accumulation")

	_screen_touch(scene_target, 815, true)
	_screen_touch(scene_target, 815, false, true)
	_check(page.run.marking_id.is_empty() and page.run.elapsed_ms == 0.0, "a canceled tap has no outcome")

	_screen_touch(scene_target, 816, true)
	page.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(Input.use_accumulated_input == accumulated_before, "focus loss restores input accumulation")
	page.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	_screen_touch(scene_target, 816, false)
	_check(page.run.marking_id.is_empty() and page.run.elapsed_ms == 0.0, "focus loss cancels a pending tap")

	var at := _viewport_point(page, _empty_per_room[page._room_id])
	_screen_touch(at, 817, true)
	_mouse_click(at, InputEvent.DEVICE_ID_EMULATION)
	_check(page.run.elapsed_ms == 0.0, "an emulated click cannot act before touch release")
	_screen_touch(at + Vector2(2, 2), 817, false)
	_check(page.run.elapsed_ms == 5000.0, "one nonzero touch plus its emulated mouse costs only one penalty")
	_click_control(page.get_node("HUD/Pause"))
	await _click_pause_action(page, "Restart")

func _world_probes(page: Runner) -> Array[String]:
	_probes.clear()
	_empty_per_room.clear()
	var ids: Array[String] = []
	var room_ids := page.pack.room_ids()
	if room_ids.is_empty():
		ids = _probes_in_room(page, page.pack)
		ids.reverse()
		return ids
	for id in room_ids:
		_switch_room(page, id)
		ids.append_array(_probes_in_room(page, page.pack.room_pack(id)))
	_switch_room(page, room_ids[0])
	return ids

func _check_panorama_gestures(page: Runner, ids: Array[String]) -> void:
	var world := page._world
	var initial: Transform2D = world.camera
	var view := world.get_global_rect()
	var start := view.position + view.size * Vector2(0.78, 0.44)
	var end := view.position + view.size * Vector2(0.22, 0.44)
	_mouse_drag(start, end)
	_check(world.camera.origin.x < initial.origin.x - 10.0, "mouse drags across the same continuous street")
	_check(page.run.marking_id.is_empty() and page.run.elapsed_ms == 0.0 and page._room_id.is_empty(), "mouse drag neither marks nor changes the gameplay page")
	var settlement := world.safe_art() as AtlasTexture
	_check(settlement != null and settlement.region.position.x > 0.0 and is_equal_approx(settlement.region.size.aspect(), page.size.aspect()), "settlement art is an unstretched crop of the current street position")
	_screen_touch(end, 922, true)
	_screen_drag(start, 922, start - end)
	_screen_touch(start, 922, false)
	_check(world.camera.is_equal_approx(initial), "native touch drags back to exactly the same framing")
	_check(page.run.marking_id.is_empty() and page.run.elapsed_ms == 0.0, "touch drag doesn't charge a miss")
	var right_side := false
	var left_side := false
	for id in ids:
		var point: Vector2 = _probes[id]
		if (initial * point).x >= world.size.x:
			right_side = true
		else:
			left_side = true
	_check(left_side and right_side, "the same scene has recognized targets on both sides of the original viewport")

func _select_target_room(page: Runner, id: String) -> void:
	_switch_room(page, page.pack.room_for_target(id))

func _switch_room(page: Runner, destination: String, touch := false) -> void:
	if page._room_id == destination:
		return
	var switch := page.get_node_or_null("HUD/RoomSwitch") as Button
	_check(switch != null and switch.visible and not switch.disabled, "the top switch leads to " + destination)
	if not is_instance_valid(switch):
		return
	var rooms := page.pack.room_ids()
	var at := switch.get_global_rect().get_center()
	for _step in rooms.size():
		if page._room_id == destination:
			break
		var next := rooms[(rooms.find(page._room_id) + 1) % rooms.size()]
		var expected_label := ("回" if next == rooms.front() else "去") + page.pack.room_title(next)
		_check(switch.accessibility_name == expected_label, "the switch names its destination for assistive technology")
		if touch:
			_screen_touch(at, 819, true)
			_mouse_click(at, InputEvent.DEVICE_ID_EMULATION)
			_screen_touch(at, 819, false)
		else:
			_mouse_click(at, 0)
	_check(page._room_id == destination, "clicking the top switch reaches " + destination)

func _probes_in_room(page: Runner, pack: Pack) -> Array[String]:
	var ids: Array[String] = []
	var image := pack.texture("mask").get_image()
	var clear_rect := Rect2(4.0, 98.0, page.size.x - 8.0, page.size.y - 174.0)
	if bool(pack.presentation.get("collectionTray", false)):
		clear_rect.position.y = page._hud.header_height()
		var footer := page.get_node("HUD/CollectionFooter") as Control
		clear_rect.size.y = footer.position.y - clear_rect.position.y
	var world := page._world
	var pan := world._pan_progress
	var world_to_page := page.get_global_transform_with_canvas().affine_inverse() * world.get_global_transform_with_canvas()
	for target: Dictionary in page.pack.rules["targets"]:
		var id: String = target["id"]
		if not pack.owns_target(id):
			continue
		var color: Array = pack.skin["targets"][id]["color"]
		var bounds := pack.bounds(id)
		_pan_to_witness(page, bounds.get_center())
		var visible_transform := world_to_page * world.camera
		var at := Vector2.INF
		var best := INF
		# Independent from Pack.hit(): sample the imported image by exact RGB.
		for y in range(int(bounds.position.y), ceili(bounds.end.y), 3):
			for x in range(int(bounds.position.x), ceili(bounds.end.x), 3):
				var p := Vector2(x + 0.5, y + 0.5)
				var at_page := visible_transform * p
				if not clear_rect.has_point(at_page):
					continue
				var px := image.get_pixel(x, y)
				if px.r8 != color[0] or px.g8 != color[1] or px.b8 != color[2] or px.a8 < 128:
					continue
				var score := p.distance_squared_to(bounds.get_center())
				if score < best:
					best = score
					at = p
		_check(at.is_finite(), "there is a reachable exact mask witness for " + id)
		if at.is_finite():
			_probes[id] = at
			ids.append(id)
	if pack.skin.has("panorama"):
		world._pan_by((pan - world._pan_progress) * world._pan_range(), world._pan_progress)
	var empty_transform := world_to_page * world.camera
	for y in range(255, 1200, 41):
		for x in range(35, 685, 31):
			var p := Vector2(x + 0.5, y + 0.5)
			var at_page := empty_transform * p
			if clear_rect.has_point(at_page) and pack.hit(p, 24.0).is_empty():
				_empty_per_room[page._room_id] = p
				break
		if _empty_per_room.has(page._room_id):
			break
	_check(_empty_per_room.has(page._room_id), "reachable miss outside all exact mask targets")
	return ids

func _click_pause_action(page: Runner, action: String) -> void:
	var button := page.get_node("Modal/PauseLayer/PauseOverlay/Card/" + action) as Button
	_click_control(button)
	await process_frame
	await process_frame

func _click_control(control: Control) -> void:
	_mouse_click(control.get_global_rect().get_center(), 0)

func _tap_at(page: Runner, point: Vector2, touch := false) -> void:
	_pan_to_witness(page, point)
	var viewport_point := _viewport_point(page, point)
	if touch:
		_screen_touch(viewport_point, 517, true)
		_mouse_click(viewport_point, InputEvent.DEVICE_ID_EMULATION)
		_screen_touch(viewport_point, 517, false)
	else:
		_mouse_click(viewport_point, 0)

func _pan_to_witness(page: Runner, point: Vector2) -> void:
	if page.pack.skin.has("panorama"):
		var world := page._world
		var offset := (world.camera * point).x - world.size.x * 0.5
		world._pan_by(offset, world._pan_progress)

func _viewport_point(page: Runner, point: Vector2) -> Vector2:
	return page._world.get_global_transform_with_canvas() * (page._world.camera * point)

func _screen_touch(point: Vector2, index: int, pressed: bool, canceled := false) -> void:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.index = index
	event.pressed = pressed
	event.canceled = canceled
	root.push_input(event, true)

func _screen_drag(point: Vector2, index: int, relative := Vector2.ZERO) -> void:
	var event := InputEventScreenDrag.new()
	event.position = point
	event.relative = relative
	event.index = index
	root.push_input(event, true)

func _mouse_drag(start: Vector2, end: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.position = start
	press.global_position = start
	press.button_index = MOUSE_BUTTON_LEFT
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.pressed = true
	root.push_input(press, true)
	var motion := InputEventMouseMotion.new()
	motion.position = end
	motion.global_position = end
	motion.relative = end - start
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	var release := press.duplicate() as InputEventMouseButton
	release.position = end
	release.global_position = end
	release.pressed = false
	release.button_mask = 0
	root.push_input(release, true)

func _mouse_click(point: Vector2, device: int) -> void:
	var event := InputEventMouseButton.new()
	event.device = device
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.pressed = true
	root.push_input(event, true)
	var release := event.duplicate() as InputEventMouseButton
	release.pressed = false
	release.button_mask = 0
	root.push_input(release, true)

func _advance(page: Runner, ms: float) -> void:
	while ms > 0.0:
		var step := minf(100.0, ms)
		page._advance(step)
		ms -= step

func _check(condition: bool, text: String) -> void:
	if not condition:
		var issue := _context + ": " + text
		_errors.append(issue)
		printerr("FAIL ", issue)
