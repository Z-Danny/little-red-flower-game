extends Control

const HOME = preload("res://scenes/home.tscn")
const ARCHIPELAGO = preload("res://scenes/archipelago.tscn")
const ISLAND_MAP = preload("res://scenes/island_map.tscn")
const SETTLEMENT = preload("res://scenes/settlement.tscn")
const Save = preload("res://scripts/journey_save.gd")
const Catalog = preload("res://scripts/level_catalog.gd")
const IslandInfo = preload("res://scripts/island_info.gd")
const AssetPacks = preload("res://scripts/asset_packs.gd")
const ProgressDialog = preload("res://scenes/journey_progress.tscn")
const SettingsDialog = preload("res://scenes/journey_settings.tscn")
const JourneyAudio = preload("res://scripts/journey_audio.gd")
const Profiles = preload("res://scripts/journey_profiles.gd")
const HomeChallenges = preload("res://scripts/home_challenges.gd")
const HomeShortcuts = preload("res://scenes/home_shortcuts.tscn")
const EnergyCabinet = preload("res://scenes/energy_cabinet.tscn")
const EnergyCabinetDialog = preload("res://scripts/energy_cabinet.gd")
const Construction = preload("res://scripts/island_construction.gd")
const COMMUNITY = preload("res://scenes/island_community.tscn")
const FacilityCatalog = preload("res://scenes/facility_catalog.tscn")
const Seeds = preload("res://scripts/journey_seeds.gd")
const PageLayoutOverrides = preload("res://scripts/page_layout_overrides.gd")
const PageLayoutRuntime = preload("res://scripts/page_layout_runtime.gd")
const PageLayoutEditor = preload("res://scripts/page_layout_editor.gd")
const NAVIGATION_PAGES := [HOME, ARCHIPELAGO, ISLAND_MAP, COMMUNITY, SETTLEMENT]
const RUNNER_BUTTONS := [&"Back", &"BackButton", &"Pause", &"PauseButton", &"Hint", &"HintButton", &"Resume", &"PauseBack", &"ExitMap", &"Replay", &"Restart", &"FinishPractice", &"SkipIntro"]
const SAFE_GAP := 6.0
const PAGE_TRANSITION_SECONDS := 0.56
const WECHAT_MENU_FPS := 30
const WECHAT_GAMEPLAY_FPS := 60

var _asset_packs := AssetPacks.new()
var _journey_audio := JourneyAudio.new()
var _dialog: Control
var _dialog_origin: Control
var _focus_origin: Control
var _result_backdrop: Control
var _loading := false
var _save: Save
var _profiles := Profiles.new()
var _home_challenges := HomeChallenges.new()
var _construction := Construction.new()
var _seeds := Seeds.new()
var _catalog := Catalog.new()
var _screen: Control
var _island_index := 0
var _island: IslandInfo
var _active: Dictionary = {}
var _test_unlock := false
var _focus_level := ""
var _next_level := ""
var _wechat_safe_area: JavaScriptObject
var _wechat_performance: JavaScriptObject
var _wechat_fps := 0
var _authored_offsets: Dictionary[Control, Vector4] = {}
var _preview_safe_area: Variant = null
var _layout_storage := PageLayoutOverrides.new()
var _screen_layout: PageLayoutRuntime
var _dialog_layout: PageLayoutRuntime
var _intro_layout: PageLayoutRuntime
var _page_layout_editor: PageLayoutEditor
var _preview_saves: Dictionary[String, Save] = {}
var _layout_browser: JavaScriptObject
var _layout_open_callback: JavaScriptObject
var _layout_edit_callback: JavaScriptObject
var _layout_inspector_callback: JavaScriptObject
var _layout_navigation_pending := false

func _ready() -> void:
	add_to_group("level_host")
	if OS.has_feature("web"):
		var host_window := JavaScriptBridge.get_interface("window")
		if host_window != null:
			_wechat_safe_area = host_window.redFlowerSafeArea
			_wechat_performance = host_window.redFlowerPerformance
			_layout_browser = host_window.GoOutLayoutEditor
		_asset_packs.sequential_downloads = _wechat_performance != null
		if _layout_browser != null:
			_construction = Construction.new("")
			_home_challenges = HomeChallenges.new("")
			var source: Variant = _layout_browser.getDocument()
			if source is String:
				_layout_storage.replace_document(source)
	resized.connect(_apply_page_safe_area)
	if _save == null:
		_load_profile_progress()
	else:
		_construction.migrate_existing_clears(_profiles.active_id, _catalog, _save)
	add_child(_asset_packs)
	add_child(_journey_audio)
	get_tree().node_added.connect(_route_screen_audio)
	_asset_packs.status_changed.connect(%Loading.set_status)
	if OS.has_feature("editor") or _layout_browser != null:
		_page_layout_editor = PageLayoutEditor.new()
		_page_layout_editor.name = "PageLayoutEditor"
		add_child(_page_layout_editor)
		_page_layout_editor.setup(self, _layout_browser)
		_page_layout_editor.editing_changed.connect(_notify_browser_editing)
	_show_home()
	if _layout_browser != null:
		_register_browser_editor()

func _swap(page: Control, preserve := false) -> Control:
	_dismiss_dialog()
	_screen_layout = null
	_intro_layout = null
	_sync_layout_editor()
	_journey_audio.stop_effect("action")
	_journey_audio.stop_effect("plant")
	if is_instance_valid(_result_backdrop):
		_result_backdrop.hide()
		_result_backdrop.queue_free()
		_result_backdrop = null
	if is_instance_valid(_screen):
		_screen.process_mode = Node.PROCESS_MODE_DISABLED
		for audio: AudioStreamPlayer in _screen.find_children("*", "AudioStreamPlayer", true, false):
			audio.stop()
		if preserve:
			_result_backdrop = _screen
		else:
			_screen.hide()
			_screen.queue_free()
	_screen = page
	_set_wechat_pacing(page.scene_file_path)
	_authored_offsets.clear()
	_journey_audio.set_navigation_active(page.scene_file_path in [HOME.resource_path, ARCHIPELAGO.resource_path, ISLAND_MAP.resource_path, COMMUNITY.resource_path])
	%Page.add_child(_screen)
	_apply_page_safe_area()
	return _screen

func _set_wechat_pacing(scene_path: String) -> void:
	if _wechat_performance == null:
		return
	var is_menu := NAVIGATION_PAGES.any(func(scene: PackedScene) -> bool: return scene.resource_path == scene_path)
	var target := WECHAT_MENU_FPS if is_menu else WECHAT_GAMEPLAY_FPS
	if _wechat_fps != target:
		_wechat_fps = target
		Engine.max_fps = target
		_wechat_performance.setPreferredFps(target)

func _install_page_layout(page: Control, id: String, dialog := false) -> void:
	var runtime := _make_page_layout(page, id)
	if dialog:
		_dialog_layout = runtime
	else:
		_screen_layout = runtime
	_sync_layout_editor()

func _make_page_layout(page: Control, id: String) -> PageLayoutRuntime:
	var runtime := PageLayoutRuntime.new()
	runtime.name = "PageLayoutRuntime"
	page.add_child(runtime)
	runtime.setup(page, id, _layout_storage, _layout_browser)
	return runtime

func _sync_layout_editor() -> void:
	if is_instance_valid(_page_layout_editor):
		var active := _screen_layout
		if is_instance_valid(_intro_layout):
			active = _intro_layout
		if is_instance_valid(_dialog_layout):
			active = _dialog_layout
		_page_layout_editor.set_target(active)
		if not _layout_navigation_pending and is_instance_valid(active) and _layout_browser != null and _layout_browser.notifyPage != null:
			_layout_browser.notifyPage(active.page_id)

func _register_browser_editor() -> void:
	var levels := []
	for id: String in _catalog.playable_ids():
		var entry := _catalog.entry_for(id)
		var island := _catalog.map_for(entry.island_id)
		levels.append({
			"id": id,
			"title": entry.title,
			"number": "%02d" % int(entry.number),
			"island_id": entry.island_id,
			"island_title": island.get("name", entry.island_id),
		})
	_layout_open_callback = JavaScriptBridge.create_callback(_on_browser_open)
	_layout_edit_callback = JavaScriptBridge.create_callback(_on_browser_edit)
	_layout_inspector_callback = JavaScriptBridge.create_callback(_on_browser_inspector)
	_layout_browser.register(JSON.stringify(levels), _layout_open_callback, _layout_edit_callback, _layout_inspector_callback)
	_sync_layout_editor()

func _notify_browser_editing(enabled: bool) -> void:
	if _layout_browser != null and _layout_browser.notifyEditing != null:
		_layout_browser.notifyEditing(enabled)

func _on_browser_open(args: Array) -> bool:
	if args.size() != 2 or not args[0] is String or not args[1] is String:
		return false
	if _layout_navigation_pending or _loading or not _page_layout_editor.can_leave():
		_sync_layout_editor()
		return false
	_layout_navigation_pending = true
	_open_browser_page.call_deferred(args[0], args[1])
	return true

func _on_browser_edit(args: Array) -> void:
	if args.size() == 1 and args[0] is bool and is_instance_valid(_page_layout_editor):
		_page_layout_editor.set_editing.call_deferred(args[0])

func _on_browser_inspector(args: Array) -> void:
	if args.size() != 2 or not args[0] is String or not args[1] is String:
		return
	var payload: Variant = JSON.parse_string(args[1])
	if payload is Dictionary:
		_page_layout_editor.browser_command.call_deferred(args[0], payload)

func _open_browser_page(id: String, stage: String) -> void:
	if not _page_layout_editor.can_leave():
		_layout_navigation_pending = false
		_sync_layout_editor()
		return
	_page_layout_editor.set_editing(false)
	var source: Variant = _layout_browser.getDocument()
	if source is String:
		_layout_storage.replace_document(source)
	match stage:
		"home":
			_dismiss_dialog()
			await _run_transition(_show_home)
		"archipelago":
			_dismiss_dialog()
			await _run_transition(_enter_islands.bind(true))
		"progress":
			_dismiss_dialog()
			_show_progress()
		"settings":
			_dismiss_dialog()
			_show_settings()
		"map", "intro", "runner", "success", "failure":
			_dismiss_dialog()
			await _run_transition(_open_browser_level.bind(id, stage))
	await get_tree().process_frame
	_layout_navigation_pending = false
	_sync_layout_editor()

func _open_browser_level(id: String, stage: String) -> void:
	if _catalog.runner_for(id).is_empty():
		return
	var island_id: String = _catalog.entry_for(id).island_id
	var picker := ARCHIPELAGO.instantiate()
	var island: IslandInfo
	var index := 0
	for candidate: IslandInfo in picker.islands:
		if String(candidate.island_id) == island_id:
			island = candidate
			break
		index += 1
	picker.free()
	if island == null:
		return
	_test_unlock = true
	if not await _open_map(index, island):
		return
	match stage:
		"intro":
			_screen.inspect(id)
		"runner", "success", "failure":
			await _enter_level(id)
			if stage != "runner" and _active.get("id") == id:
				_show_result(stage == "success", 12.0, _screen)

func set_preview_safe_area(top_fraction: float, bottom_fraction: float, capsule_left_fraction: float, capsule_bottom_fraction: float) -> void:
	if OS.has_feature("editor"):
		_preview_safe_area = Vector4(top_fraction, bottom_fraction, capsule_left_fraction, capsule_bottom_fraction)
		_apply_page_safe_area()

func _apply_page_safe_area() -> void:
	if not is_instance_valid(_screen):
		return
	var area := Vector4(0.0, 0.0, 1.0, 0.0)
	if _wechat_safe_area != null:
		area = Vector4(float(_wechat_safe_area.topFraction()), float(_wechat_safe_area.bottomFraction()), float(_wechat_safe_area.capsuleLeftFraction()), float(_wechat_safe_area.capsuleBottomFraction()))
	elif _preview_safe_area != null:
		area = _preview_safe_area
	var fractions := Vector2(area.x, area.y)
	var insets := (fractions.clamp(Vector2.ZERO, Vector2(0.2, 0.2)) * size.y).round()
	if insets.x > 0.0:
		insets.x += SAFE_GAP
	var capsule := Vector2(
		clampf(area.z, 0.0, 1.0) * size.x,
		clampf(area.w, 0.0, 0.25) * size.y
	)
	if _screen.scene_file_path == ISLAND_MAP.resource_path:
		_screen.set_header_safe_area(maxf(0.0, insets.x - SAFE_GAP), capsule, insets.y)
	for child in _screen.get_children():
		if child is Control:
			_apply_control_safe_area(child, insets, capsule)
	if is_instance_valid(_screen_layout):
		_screen_layout.queue_apply()

func _apply_control_safe_area(control: Control, insets: Vector2, capsule: Vector2) -> void:
	var top := control.is_in_group(&"wechat_top")
	var below_capsule := control.is_in_group(&"wechat_below_capsule")
	var left_of_capsule := control.is_in_group(&"wechat_left_of_capsule")
	var content_top := control.is_in_group(&"wechat_content_top")
	var scroll_top := control.is_in_group(&"wechat_scroll_top")
	var bottom := control.is_in_group(&"wechat_bottom")
	if not (top or below_capsule or left_of_capsule or content_top or scroll_top or bottom):
		return
	if not _authored_offsets.has(control):
		_authored_offsets[control] = Vector4(control.offset_left, control.offset_top, control.offset_right, control.offset_bottom)
	var authored: Vector4 = _authored_offsets[control]
	var shift := Vector2.ZERO
	var authored_top := control.anchor_top * size.y + authored.y
	if scroll_top or content_top:
		shift.y = insets.x
	elif bottom:
		shift.y = -insets.y
	else:
		shift.y = maxf(0.0, insets.x - authored_top)
		var right := control.anchor_right * size.x + authored.z
		var capsule_gap := capsule.x - SAFE_GAP
		if capsule.y > 0.0 and right > capsule_gap and authored_top + shift.y < capsule.y + SAFE_GAP:
			if left_of_capsule:
				shift.x = capsule_gap - right
			elif below_capsule:
				shift.y = capsule.y + SAFE_GAP - authored_top
	control.offset_left = authored.x + shift.x
	control.offset_right = authored.z + shift.x
	control.offset_top = authored.y + shift.y
	control.offset_bottom = authored.w + (0.0 if scroll_top else shift.y)

func _route_screen_audio(node: Node) -> void:
	if node is AudioStreamPlayer and is_instance_valid(_screen) and _screen.is_ancestor_of(node):
		node.playback_type = JourneyAudio.playback_type()
		if node.bus == &"Master":
			node.bus = JourneyAudio.MUSIC_BUS if String(node.name).contains("Music") else JourneyAudio.FX
	if not node is BaseButton:
		return
	var navigation := is_instance_valid(_screen) and _screen.is_ancestor_of(node) and NAVIGATION_PAGES.any(
		func(scene: PackedScene) -> bool: return scene.resource_path == _screen.scene_file_path
	)
	var in_dialog := is_instance_valid(_dialog) and _dialog.is_ancestor_of(node)
	if navigation or in_dialog:
		_connect_button_cue(node)
	elif is_instance_valid(_screen) and _screen.is_ancestor_of(node):
		_route_runner_button.call_deferred(node.get_instance_id())

func _route_runner_button(button_id: int) -> void:
	# Some runners name their generated controls just after adding them.
	var button := instance_from_id(button_id) as BaseButton
	if is_instance_valid(button) and button.is_inside_tree() and button.name in RUNNER_BUTTONS:
		button.set_meta(&"page_layout_selectable", true)
		_connect_button_cue(button)
		if is_instance_valid(_screen_layout):
			_screen_layout.queue_apply()

func _connect_button_cue(button: BaseButton) -> void:
	var cue := "button"
	if button.name in [&"Back", &"BackButton", &"Close", &"Resume", &"PauseBack", &"ExitMap"]:
		cue = "close"
	elif button.name in [&"Hint", &"HintButton"]:
		cue = "hint"
	elif button.name in [&"Pause", &"PauseButton", &"Plaque", &"Plant", &"Settings", &"Progress", &"SeedCounter", &"FlowerCounter"]:
		cue = "open"
	button.pressed.connect(_journey_audio.play_cue.bind(cue, "interface"))

func _show_home() -> void:
	var page := _swap(HOME.instantiate() as Control)
	_update_home_challenge(page)
	page.watch_seeds(_seeds, _profiles.active_id)
	page.show_unread(_home_challenges.unread_count(_profiles.active_id))
	page.settings_requested.connect(_show_settings)
	page.ranking_requested.connect(_show_progress.bind(true))
	page.journal_requested.connect(_show_progress)
	page.construction_requested.connect(_run_transition.bind(_show_community.bind(_show_home)))
	page.medals_requested.connect(_show_home_medals)
	page.messages_requested.connect(_show_home_messages.bind(page))
	page.energy_requested.connect(_show_energy_status)
	page.begin.connect(_start_journey)
	page.island_selection_requested.connect(_run_transition.bind(_enter_islands.bind(false)))
	page.test_run.connect(_run_transition.bind(_enter_islands.bind(true)))
	_install_page_layout(page, "home")

func _start_journey() -> void:
	await _run_transition(_resume_journey)

func _resume_journey() -> void:
	var id := _home_challenges.resume_level(_profiles.active_id, _catalog, _save)
	if id.is_empty():
		_enter_islands(false)
		return
	var island_id: String = _catalog.entry_for(id).island_id
	var route := _find_home_island(island_id)
	if route.is_empty() or not await _prepare_media("map:" + island_id):
		return
	_test_unlock = false
	_island_index = route.index
	_island = route.info
	_next_level = ""
	await _enter_level(id)

func _update_home_challenge(page: Control) -> void:
	var id := _home_challenges.resume_level(_profiles.active_id, _catalog, _save)
	var continuing := _home_challenges.has_started(_profiles.active_id) or _save.total(_catalog.playable_ids()) > 0
	page.update_challenge(_catalog.entry_for(id).get("title", ""), continuing)
	page.show_wallet(_construction.flowers_available(_profiles.active_id))

func _find_home_island(id: String) -> Dictionary:
	var picker := ARCHIPELAGO.instantiate()
	var route := {}
	for index in picker.islands.size():
		var island := picker.islands[index] as IslandInfo
		if String(island.island_id) == id:
			route = {"index": index, "info": island}
			break
	picker.free()
	return route

func _show_community(return_to: Callable) -> void:
	var page := _swap(COMMUNITY.instantiate() as Control)
	page.back_requested.connect(_run_transition.bind(return_to))
	page.watch_seeds(_seeds, _profiles.active_id)
	page.play_requested.connect(_start_journey)
	page.site_requested.connect(_build_community_site)
	page.catalog_requested.connect(_show_facility_catalog)
	_refresh_community()
	_install_page_layout(page, "community")

func _refresh_community() -> void:
	var profile_id := _profiles.active_id
	_screen.set_wallet(_construction.flowers_available(profile_id))
	for site_id in Construction.island_ids():
		var state := _construction.status(profile_id, _catalog, site_id)
		_screen.set_site(site_id, state, _construction_art(site_id, state))

func _enter_islands(test_unlock: bool) -> void:
	_test_unlock = test_unlock
	_show_islands(_show_home)

func _show_islands(return_to: Callable) -> void:
	var page := _swap(ARCHIPELAGO.instantiate() as Control)
	page.show_progress(_catalog, _save)
	page.selection_arriving.connect(_journey_audio.play_island_switch)
	page.back_requested.connect(_run_transition.bind(return_to))
	page.island_opened.connect(func(index: int, island: Resource) -> void:
		await _run_transition(_open_map.bind(index, island))
	)
	_install_page_layout(page, "archipelago")

func _open_map(index: int, island: Resource) -> bool:
	var info := island as IslandInfo
	if not await _prepare_media("map:" + String(info.island_id)):
		return false
	_island_index = index
	_island = info
	_focus_level = ""
	_next_level = ""
	_show_map()
	return true

func _show_map() -> void:
	_show_map_with_reward("")

func _show_map_with_reward(reward_cue: String) -> void:
	if _island == null:
		_show_islands(_show_home)
		return
	_active = {}
	var page := _swap(ISLAND_MAP.instantiate() as Control)
	var island_id := String(_island.island_id)
	page.setup(_island, _island_index, _catalog, _save, _test_unlock, _focus_level, _next_level, reward_cue.begins_with("plant"), false)
	page.set_wallet_flowers(_construction.flowers_available(_profiles.active_id))
	page.watch_seeds(_seeds, _profiles.active_id)
	_next_level = ""
	if not reward_cue.is_empty():
		_journey_audio.stop_effect("result")
		_journey_audio.play_cue(reward_cue, "plant")
	page.back_requested.connect(_run_transition.bind(_show_islands.bind(_show_map)))
	page.play_requested.connect(_play_level)
	page.home_requested.connect(_run_transition.bind(_show_home))
	page.construction_requested.connect(_run_transition.bind(_show_community.bind(_show_map)))
	page.intro_layout_changed.connect(_map_intro_layout.bind(page))
	_install_page_layout(page, "map/" + island_id)

func _map_intro_layout(level_id: String, map: Control) -> void:
	var previous := _intro_layout
	_intro_layout = null
	if not level_id.is_empty():
		_intro_layout = _make_page_layout(map.get_node("%Intro"), "intro/" + level_id)
	_sync_layout_editor()
	if is_instance_valid(previous):
		previous.clear_applied()
		map.get_node("%Intro").remove_child(previous)
		previous.queue_free()

func _show_progress(open_ranking := false) -> void:
	var dialog := _open_dialog(ProgressDialog)
	if dialog == null: return
	dialog.closed.connect(_journey_audio.play_cue.bind("close", "interface"))
	dialog.display(_catalog, _save, _profiles, _construction)
	if open_ranking:
		dialog.show_ranking()
	dialog.active_player_changed.connect(func() -> void:
		_load_profile_progress()
		_refresh_progress()
		dialog.display(_catalog, _save, _profiles, _construction)
		_dialog_layout.queue_apply()
	)
	_install_page_layout(dialog, "journey_progress", true)

func _refresh_progress() -> void:
	if _screen.has_method("refresh_progress"):
		_screen.refresh_progress(_save)
		if _screen.scene_file_path == ISLAND_MAP.resource_path:
			_screen.set_wallet_flowers(_construction.flowers_available(_profiles.active_id))
	elif _screen.scene_file_path == HOME.resource_path:
		_update_home_challenge(_screen)
	if is_instance_valid(_screen_layout):
		_screen_layout.queue_apply()

func _show_settings() -> void:
	var dialog := _open_dialog(SettingsDialog)
	if dialog == null: return
	dialog.closed.connect(_journey_audio.play_cue.bind("close", "interface"))
	dialog.display(_journey_audio.music_muted, _journey_audio.effects_muted, _save.total(_catalog.playable_ids()))
	dialog.sound_changed.connect(func(music_off: bool, effects_off: bool) -> void:
		var reenabled := _journey_audio.effects_muted and not effects_off
		var saved := _journey_audio.set_toggles(music_off, effects_off)
		dialog.update_sound(music_off, effects_off, saved)
		_dialog_layout.queue_apply()
		if reenabled:
			_journey_audio.play_cue("button")
	)
	dialog.reset_confirmed.connect(func() -> void:
		var ok := _save.reset() == OK
		if ok:
			var construction_reset := _construction.reset_progress(_profiles.active_id)
			var journey_reset := _home_challenges.reset_progress(_profiles.active_id)
			var seeds_reset := _seeds.reset_progress(_profiles.active_id)
			ok = construction_reset and journey_reset and seeds_reset
			_refresh_progress()
		dialog.after_reset(ok)
		_dialog_layout.queue_apply()
	)
	_install_page_layout(dialog, "journey_settings", true)

func _load_profile_progress() -> void:
	var profile_id := _profiles.active_id
	if _layout_browser == null:
		_save = _profiles.current_save()
	else:
		if not _preview_saves.has(profile_id):
			_preview_saves[profile_id] = _profiles.current_save().memory_copy() as Save
		_save = _preview_saves[profile_id]
	_construction.migrate_existing_clears(_profiles.active_id, _catalog, _save)

func _construction_art(island_id: String, state: Dictionary) -> Texture2D:
	return Construction.art_for(island_id, int(state.stage))

func _build_community_site(site_id: String) -> void:
	var profile_id := _profiles.active_id
	var state := _construction.status(profile_id, _catalog, site_id)
	if state.stage == state.stage_count:
		return
	if not state.can_build:
		_screen.show_insufficient_flowers()
		return
	if not _construction.build(profile_id, _catalog, site_id):
		_screen.show_site_feedback(site_id, "保存失败，请重试")
		return
	_screen.transform_site(site_id, func() -> void:
		_refresh_community()
		_journey_audio.play_cue("plant", "plant")
	)

func _show_facility_catalog() -> void:
	var dialog := _open_dialog(FacilityCatalog)
	if dialog == null:
		return
	var pages: Array[Dictionary] = []
	for id in Construction.island_ids():
		pages.append(_construction.status(_profiles.active_id, _catalog, id))
	dialog.show_facilities(pages)
	dialog.closed.connect(_journey_audio.play_cue.bind("close", "interface"))
	_install_page_layout(dialog, "community/catalog", true)

func _show_home_medals() -> void:
	var dialog := _open_dialog(HomeShortcuts)
	if dialog != null:
		dialog.setup_medals(_construction.medals(_profiles.active_id, _catalog))
		_finish_home_shortcut(dialog, "home/medals")

func _show_home_messages(page: Control) -> void:
	var dialog := _open_dialog(HomeShortcuts)
	if dialog != null:
		dialog.setup_messages(_home_challenges.messages(_profiles.active_id))
		_home_challenges.mark_messages_read(_profiles.active_id)
		page.show_unread(0)
		_finish_home_shortcut(dialog, "home/messages")

func _show_energy_status(insufficient := false) -> void:
	var dialog := _open_dialog(EnergyCabinet) as EnergyCabinetDialog
	if dialog != null:
		var profile_id := _profiles.active_id
		dialog.setup(_seeds, profile_id, insufficient)
		dialog.refill_requested.connect(_claim_energy_refill.bind(dialog, profile_id))
		_finish_home_shortcut(dialog, "seeds/empty" if insufficient else "home/energy")

func _claim_energy_refill(dialog: EnergyCabinetDialog, profile_id: String) -> void:
	var at := Seeds.now()
	if _seeds.count(profile_id, at) != 0:
		return
	if _seeds.add(profile_id, EnergyCabinetDialog.REFILL_AMOUNT, at):
		dialog.closed.emit()
	else:
		dialog.show_save_error()

func _finish_home_shortcut(dialog: Control, page_id: String) -> void:
	dialog.closed.connect(_journey_audio.play_cue.bind("close", "interface"))
	_install_page_layout(dialog, page_id, true)

func _open_dialog(scene: PackedScene) -> Control:
	if is_instance_valid(_dialog) or _loading: return null
	_focus_origin = get_viewport().gui_get_focus_owner()
	_dialog_origin = _screen
	_dialog_origin.process_mode = Node.PROCESS_MODE_DISABLED
	_dialog = scene.instantiate() as Control
	%DialogLayer.add_child(_dialog)
	_dialog.closed.connect(_dismiss_dialog)
	return _dialog

func _dismiss_dialog() -> void:
	if not is_instance_valid(_dialog): return
	_dialog.hide()
	_dialog.process_mode = Node.PROCESS_MODE_DISABLED
	_dialog.queue_free()
	_dialog = null
	_dialog_layout = null
	_sync_layout_editor()
	if is_instance_valid(_dialog_origin): _dialog_origin.process_mode = Node.PROCESS_MODE_INHERIT
	if is_instance_valid(_focus_origin) and _focus_origin.is_visible_in_tree(): _focus_origin.grab_focus()
	_focus_origin = null
	_dialog_origin = null

func _run_transition(action: Callable) -> void:
	if _loading or is_instance_valid(_dialog):
		return
	_loading = true
	var old_screen := _screen
	var old_mode := old_screen.process_mode
	var old_focus := get_viewport().gui_get_focus_owner()
	old_screen.process_mode = Node.PROCESS_MODE_DISABLED
	%Loading.begin()
	await get_tree().create_timer(PAGE_TRANSITION_SECONDS).timeout
	await action.call()
	%Loading.finish()
	if old_screen == _screen:
		old_screen.process_mode = old_mode
		if is_instance_valid(old_focus) and old_focus.is_visible_in_tree():
			old_focus.grab_focus()
	_loading = false

func _prepare_media(key: String) -> bool:
	if not _asset_packs.needs_download(key):
		return true
	%Loading.set_message("正在加载素材", "正在连接…")
	await get_tree().process_frame
	var ready := await _asset_packs.ensure_for(key)
	if ready:
		%Loading.set_message("下一站，轮到你了", "")
	else:
		%Loading.set_message("素材无法加载", "请检查网络后再试")
		await get_tree().create_timer(1.8).timeout
	return ready

func restart_current_runner() -> void:
	if not _active.is_empty():
		_play_level(_active.id, true)

func _play_level(id: String, restarting := false) -> void:
	await _run_transition(_enter_level.bind(id, restarting))

func _enter_level(id: String, restarting := false) -> void:
	var entry := _catalog.entry_for(id)
	if not _catalog.can_play(id, _save, _test_unlock) or _island == null or entry.get("island_id") != String(_island.island_id):
		return
	var paid := not _test_unlock and not restarting
	if paid and _seeds.count(_profiles.active_id) < _seeds.play_cost:
		_show_energy_status.call_deferred(true)
		return
	if not restarting and not await _prepare_media(id): return
	var scene := load(_catalog.runner_for(id)) as PackedScene
	if scene == null:
		return
	var player := scene.instantiate() as Control
	if player.has_method("configure"):
		# The screen bus controls the global mute. Hunt also uses the flag to
		# decide whether to schedule its local cues or settlement sound.
		var run_entry := entry.duplicate()
		run_entry["muted"] = _journey_audio.effects_muted if entry.engine != "scene-hunt" else false
		player.configure(run_entry)
	if paid and not _seeds.spend(_profiles.active_id):
		player.free()
		_show_energy_status.call_deferred(true)
		return
	_active = entry
	_focus_level = id
	if not _test_unlock:
		_home_challenges.remember_level(_profiles.active_id, id)
	player.finished.connect(_show_result.bind(player), CONNECT_ONE_SHOT)
	player.exited.connect(_run_transition.bind(_show_map))
	if player.has_signal("cue_requested"):
		player.cue_requested.connect(_journey_audio.play_cue.bind("action"))
	_journey_audio.stop_effect("result")
	_swap(player)
	_install_page_layout(player, "runner/" + id)

func _show_result(won: bool, elapsed_seconds: float, player: Control) -> void:
	if _active.is_empty() or player != _screen:
		return
	var id: String = _active.id
	var preview := _layout_browser != null and _test_unlock
	var first_clear := won and not preview and _save.flowers_for(id) == 0
	var fixed := int(_active.fixed_reward) if _active.fixed_reward != null else 0
	var reference := float(_active.reference_seconds) if _active.reference_seconds != null else 0.0
	var result := {}
	if won:
		result = {"score": 3, "delta": 3, "saved": false} if preview else _save.claim(id, elapsed_seconds, reference, fixed)
	_next_level = _catalog.next_for(id, _save, _test_unlock) if first_clear else ""
	result["total"] = _save.total(_catalog.playable_ids()) + (int(result.get("delta", 0)) if preview else 0)
	result["fixed"] = fixed > 0
	if won and not _test_unlock and int(result.get("score", 0)) > 0:
		_construction.record_clear(_profiles.active_id, id, _catalog, int(result.get("score", 0)))
	var balance := _construction.flowers_available(_profiles.active_id)
	if not preview:
		result["total"] = balance
	var detail: Dictionary = player.result_detail() if player.has_method("result_detail") else {}
	var engine: String = _active.engine
	var already_played := player.scene_file_path == Catalog.RUNNERS["configured-v1"] or (not won and engine in ["scene-hunt", "disaster-v1"])
	var award := int(result.get("delta", 0))
	var reward_cue := ""
	if first_clear and _save.flowers_for(id) > 0:
		reward_cue = "plant-unlock" if not _test_unlock and not _next_level.is_empty() else "plant"
	elif award > 0 and not preview:
		reward_cue = "count"
	var keep_world := (not won or not detail.get("safe_art") is Texture2D) and player.has_method("prepare_result_backdrop")
	if keep_world:
		player.prepare_result_backdrop()
		detail["live_backdrop"] = true
	var result_scene: PackedScene = detail.get("result_scene", SETTLEMENT)
	var page := _swap(result_scene.instantiate() as Control, keep_world)
	page.show_outcome(won, elapsed_seconds, result, _active, detail)
	page.replay_requested.connect(_play_level.bind(id))
	page.map_requested.connect(_run_transition.bind(_show_map_with_reward.bind(reward_cue)))
	_install_page_layout(page, "settlement/" + id + ("/success" if won else "/failure"))
	if not already_played and (not ("audio_muted" in player) or not player.audio_muted):
		_journey_audio.play_cue("victory" if won else "failure", "result")
