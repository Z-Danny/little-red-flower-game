extends Control
## Construction map shown as one scene, with its own scrollable level list.

signal level_selected(id: String)
signal construction_requested

const Catalog = preload("res://scripts/level_catalog.gd")
const Save = preload("res://scripts/journey_save.gd")
const Painted = preload("res://scripts/painted_chrome.gd")
const STAR_FULL := preload("res://assets/ui/island-progress-star-full.webp")
const STAR_EMPTY := preload("res://assets/ui/island-progress-star-empty.webp")

var _rows: Dictionary = {}
var _resume_id := ""
var _focus_before_levels: Control

@onready var _levels: ColorRect = %Levels

func _ready() -> void:
	for button: Button in [%Resume, %Browse, %SiteLabel, %CloseLevels]:
		Painted.action(button)
	%SiteArt.pressed.connect(construction_requested.emit)
	%SiteLabel.pressed.connect(construction_requested.emit)
	%Resume.pressed.connect(func() -> void:
		if not _resume_id.is_empty():
			level_selected.emit(_resume_id)
	)
	%Browse.pressed.connect(open_levels)
	%CloseLevels.pressed.connect(close_levels)

func setup(layout: Dictionary) -> void:
	%RegionArt.texture = load(layout.region_image) as Texture2D
	for entry: Dictionary in layout.stops:
		var id: String = entry.id
		var row := Button.new()
		row.name = "Level_" + id.replace("-", "_")
		row.custom_minimum_size.y = 55.0
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_theme_constant_override("icon_max_width", 27)
		row.pressed.connect(level_selected.emit.bind(id))
		row.set_meta(&"page_layout_selectable", true)
		%Rows.add_child(row)
		_rows[id] = row
	show()

func has_level(id: String) -> bool:
	return _rows.has(id)

func refresh_progress(catalog: Catalog, save: Save, test_unlock: bool) -> void:
	var completed := 0
	var playable := 0
	var first_complete := ""
	_resume_id = ""
	for id: String in _rows:
		var entry := catalog.entry_for(id)
		var status := catalog.status_for(id, save, test_unlock)
		var row: Button = _rows[id]
		var suffix := ""
		if not catalog.runner_for(id).is_empty():
			playable += 1
		match status:
			"complete":
				completed += 1
				if first_complete.is_empty():
					first_complete = id
			"available":
				if _resume_id.is_empty():
					_resume_id = id
			"locked":
				suffix = "  未解锁"
			_:
				suffix = "  筹备中"
		row.icon = STAR_FULL if status == "complete" else STAR_EMPTY
		row.text = String(entry.title) + suffix
		row.accessibility_name = row.text + ("，已完成" if status == "complete" else "")
	if _resume_id.is_empty():
		_resume_id = first_complete
	%Resume.disabled = _resume_id.is_empty()
	%Browse.text = "★ %d/%d  关卡" % [completed, playable]
	%Browse.accessibility_name = "关卡，已完成 %d 关，共 %d 关" % [completed, playable]

func set_construction(state: Dictionary, art: Texture2D) -> void:
	var stage: int = state.stage
	var total: int = state.stage_count
	var facility: String = state.facility
	%SiteArt.texture_normal = art
	var progress := "待建设" if stage == 0 else "%d级" % stage
	%SiteLabel.text = "%s  %s" % [facility, progress]
	%SiteArt.accessibility_name = %SiteLabel.text
	%Governance.text = "片区治理  %d/%d" % [stage, total]
	%GovernanceBar.max_value = maxi(1, total)
	%GovernanceBar.value = stage
	%SiteAction.visible = stage < total
	%SiteAction.text = "%s  %d 朵" % ["建造" if stage == 0 else "升级", state.next_cost]

func set_seeds(count: int) -> void:
	%SeedCount.text = str(count)
	%SeedCount.get_parent().tooltip_text = "体力 %d 点" % count

func layout_hud(header_bottom: float, bottom_inset: float) -> void:
	%GovernanceHud.position.y = header_bottom + 8.0
	%Actions.offset_bottom = -maxf(bottom_inset, 20.0)
	%Actions.offset_top = %Actions.offset_bottom - 64.0

func focus_site() -> void:
	%SiteLabel.grab_focus()

func open_levels(focus_id := "") -> void:
	if not _levels.visible:
		_focus_before_levels = get_viewport().gui_get_focus_owner()
	_levels.show()
	%Actions.hide()
	focus_level(_resume_id if focus_id.is_empty() else focus_id)

func close_levels() -> void:
	_levels.hide()
	%Actions.show()
	if is_instance_valid(_focus_before_levels) and _focus_before_levels.is_visible_in_tree():
		_focus_before_levels.grab_focus()
	else:
		%Browse.grab_focus()
	_focus_before_levels = null

func dismiss_levels() -> bool:
	if not _levels.visible:
		return false
	close_levels()
	return true

func focus_level(id: String) -> void:
	if not _levels.visible:
		%Resume.grab_focus()
		return
	var row: Button = _rows.get(id)
	if not is_instance_valid(row):
		%CloseLevels.grab_focus()
		return
	row.grab_focus()
	%LevelScroll.ensure_control_visible.call_deferred(row)
