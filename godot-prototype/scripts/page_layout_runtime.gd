extends Node

const PageLayoutOverrides = preload("res://scripts/page_layout_overrides.gd")
const LIVE_TEXT := [&"Count", &"Totals", &"Player", &"SeedCount", &"WalletCount", &"Clock", &"Time", &"Step", &"State"]
const RUNNER_CHROME := ["Hud", "HUD", "Interface", "Guide", "Modal", "Paused", "PauseOverlay", "Clues", "Notice"]
const EDITOR_FONTS := {
	"ui": preload("res://assets/ui/flower-ui.woff2"),
	"display": preload("res://assets/settlement_ui/flower-display.woff2"),
}

var page: Control
var page_id: String
var committed: Dictionary = {}
var draft: Dictionary = {}
var save_message := ""

var _storage: PageLayoutOverrides
var _browser: JavaScriptObject
var _applied: Dictionary = {}
var _refresh_queued := false
var _applying := false

func setup(target_page: Control, id: String, storage: PageLayoutOverrides, browser: JavaScriptObject = null) -> void:
	page = target_page
	page_id = id
	_storage = storage
	_browser = browser
	committed = storage.page(page_id)
	draft = committed.duplicate(true)
	page.resized.connect(queue_apply)
	get_tree().node_added.connect(_on_node_added)
	apply_draft()
	queue_apply()

func targets() -> Array[Control]:
	var result: Array[Control] = []
	for control: Control in page.find_children("*", "Control", true, false):
		var path := path_for(control)
		if path.is_empty() or control.size.x <= 0.0 or control.size.y <= 0.0:
			continue
		var hidden_by_draft: bool = _applied.get(path, {}).get("hidden_applied", false)
		if control.is_visible_in_tree() or (hidden_by_draft and control.get_parent() is CanvasItem and control.get_parent().is_visible_in_tree()):
			result.append(control)
	return result

func path_for(control: Control) -> String:
	if not page.is_ancestor_of(control):
		return ""
	var relative := String(page.get_path_to(control))
	var selectable := control.has_meta(&"page_layout_selectable")
	if relative.contains("@") or (control.owner == null and not selectable) or control is ReferenceRect:
		return ""
	if page_id.begins_with("map/") and (relative == "Intro" or relative.begins_with("Intro/")):
		return ""
	if page_id.begins_with("runner/") and not (selectable or can_edit_font(control) or _runner_chrome(relative)):
		return ""
	return relative if relative != "Map/Painting" else ""

func base_text(control: Control) -> Variant:
	var applied: Dictionary = _applied.get(path_for(control), {})
	var current: Variant = _read_text(control)
	if not applied.is_empty() and applied.control == control and current == applied.text_applied:
		return applied.text_base
	return current

func can_edit_font(control: Control) -> bool:
	return control is Label or control is RichTextLabel or control is Button or control is LinkButton

func font_size_for(control: Control) -> int:
	return control.get_theme_font_size(_font_size_key(control))

func can_edit_size(control: Control) -> bool:
	return (not control.get_parent() is Container or control.top_level) and (control.get_class() != &"Control" or control.has_meta(&"page_layout_selectable"))

func can_hide(control: Control) -> bool:
	if control.mouse_filter != Control.MOUSE_FILTER_IGNORE or control.get_child_count() > 0:
		return false
	var parent := control.get_parent()
	while parent != null and parent != page:
		if parent is BaseButton:
			return false
		parent = parent.get_parent()
	# Hide decorative leaves only. Keep navigation, modal shields and feedback available.
	return control is TextureRect or control is NinePatchRect or control is Separator

func _runner_chrome(path: String) -> bool:
	return path.get_slice("/", 0) in RUNNER_CHROME

func _on_node_added(node: Node) -> void:
	if node is Control and is_instance_valid(page) and page.is_ancestor_of(node):
		queue_apply()

func queue_apply() -> void:
	if _applying or _refresh_queued or (draft.is_empty() and _applied.is_empty()):
		return
	_refresh_queued = true
	apply_draft.call_deferred()

func apply_draft() -> void:
	_refresh_queued = false
	if not is_instance_valid(page) or _applying:
		return
	_applying = true
	var paths := draft.duplicate()
	for path: String in _applied:
		if not paths.has(path):
			paths[path] = {}
	for path: String in paths:
		_apply_target(path, paths[path])
	_applying = false

func restore() -> void:
	draft = committed.duplicate(true)
	apply_draft()

func clear_applied() -> void:
	draft.clear()
	apply_draft()

func save() -> Error:
	save_message = ""
	var result := ERR_UNAVAILABLE
	if OS.has_feature("editor"):
		result = _storage.save_page(page_id, draft, committed)
	elif _browser != null:
		result = _save_in_browser()
	if result == OK:
		committed = draft.duplicate(true)
	return result

func refresh_browser_document() -> Error:
	if _browser == null:
		return OK
	var source: Variant = _browser.getDocument()
	if not source is String:
		return ERR_CANT_OPEN
	var result := _storage.replace_document(source)
	if result == OK:
		committed = _storage.page(page_id)
		restore()
	return result

func _save_in_browser() -> Error:
	var baseline := JSON.stringify(PageLayoutOverrides.encode_page(committed))
	var changes := JSON.stringify(PageLayoutOverrides.encode_page(draft))
	var response: Variant = _browser.savePage(page_id, baseline, changes)
	if not response is String:
		return ERR_CANT_CONNECT
	var reply: Variant = JSON.parse_string(response)
	if not reply is Dictionary:
		return ERR_FILE_CORRUPT
	if not reply.get("ok", false):
		save_message = String(reply.get("message", ""))
		return ERR_BUSY if reply.get("conflict", false) else ERR_CANT_CREATE
	return _storage.replace_document(JSON.stringify(reply.get("document")))

func _apply_target(path: String, entry: Dictionary) -> void:
	var control := page.get_node_or_null(NodePath(path)) as Control
	if not is_instance_valid(control) or path_for(control) != path:
		_applied.erase(path)
		return
	var offsets := _offsets(control)
	var tint_property := &"modulate" if control.has_meta(&"page_layout_tint_children") else &"self_modulate"
	var current_tint: Color = control.get(tint_property)
	var state: Dictionary = _applied.get(path, {})
	if state.is_empty() or state.control != control:
		var original: Variant = _read_text(control)
		state = {
			"control": control,
			"base": offsets,
			"applied": offsets,
			"text_base": original,
			"text_applied": original,
			"tint_base": current_tint,
			"tint_applied": current_tint,
			"visible_base": control.visible,
			"visible_applied": control.visible,
			"hidden_applied": false,
		}
		if not control.item_rect_changed.is_connected(queue_apply):
			control.item_rect_changed.connect(queue_apply)
			control.minimum_size_changed.connect(queue_apply)
			control.visibility_changed.connect(queue_apply)
	var base: Vector4 = state.base
	for index: int in 4:
		if not is_equal_approx(offsets[index], state.applied[index]):
			base[index] = offsets[index]
	var movement: Vector2i = entry.get("offset", Vector2i.ZERO)
	var desired := base + Vector4(movement.x, movement.y, movement.x, movement.y)
	if entry.has("size") and can_edit_size(control):
		var anchors := Vector2(control.anchor_right - control.anchor_left, control.anchor_bottom - control.anchor_top)
		var natural_size := Vector2(base.z - base.x, base.w - base.y) + control.get_parent_area_size() * anchors
		var requested_size := Vector2(entry.size.width, entry.size.height).max(control.get_combined_minimum_size())
		var resize := requested_size - natural_size
		desired += Vector4(0.0, 0.0, resize.x, resize.y)
	if not offsets.is_equal_approx(desired):
		control.offset_left = desired.x
		control.offset_top = desired.y
		control.offset_right = desired.z
		control.offset_bottom = desired.w
	var current: Variant = _read_text(control)
	if current != state.text_applied:
		state.text_base = current
	var next: Variant = entry.get("text", state.text_base)
	if current is String and next is String and current != next:
		control.set("text", next)
	if can_edit_font(control):
		_apply_font(control, entry, state)
	if current_tint != state.tint_applied:
		state.tint_base = current_tint
	if control.visible != state.visible_applied:
		state.visible_base = control.visible
	var tint: Color = Color.html(entry.tint) if entry.has("tint") else state.tint_base
	if current_tint != tint:
		control.set(tint_property, tint)
	var hide: bool = entry.get("hidden", false) and can_hide(control)
	var visible: bool = state.visible_base and not hide
	if control.visible != visible:
		control.visible = visible
	state.tint_applied = tint
	state.visible_applied = visible
	state.hidden_applied = hide and state.visible_base
	state.base = base
	state.applied = _offsets(control)
	state.text_applied = _read_text(control)
	if entry.is_empty():
		_applied.erase(path)
	else:
		_applied[path] = state

func _offsets(control: Control) -> Vector4:
	return Vector4(control.offset_left, control.offset_top, control.offset_right, control.offset_bottom)

func _font_size_key(control: Control) -> StringName:
	return &"normal_font_size" if control is RichTextLabel else &"font_size"

func _font_key(control: Control) -> StringName:
	return &"normal_font" if control is RichTextLabel else &"font"

func _apply_font(control: Control, entry: Dictionary, state: Dictionary) -> void:
	var size_key := _font_size_key(control)
	var font_key := _font_key(control)
	var current_size: Variant = control.get_theme_font_size(size_key) if control.has_theme_font_size_override(size_key) else null
	var current_font: Variant = control.get_theme_font(font_key) if control.has_theme_font_override(font_key) else null
	if not state.has("size_base") or state.size_applied != current_size:
		state["size_base"] = current_size
	if not state.has("font_base") or state.font_applied != current_font:
		state["font_base"] = current_font
	var next_size: Variant = entry.get("font_size", state.size_base)
	var next_font: Variant = EDITOR_FONTS[entry.font_family] if entry.has("font_family") else state.font_base
	if current_size != next_size:
		if next_size == null:
			control.remove_theme_font_size_override(size_key)
		else:
			control.add_theme_font_size_override(size_key, next_size)
	if current_font != next_font:
		if next_font == null:
			control.remove_theme_font_override(font_key)
		else:
			control.add_theme_font_override(font_key, next_font)
	state["size_applied"] = next_size
	state["font_applied"] = next_font

func _read_text(control: Control) -> Variant:
	if control.name in LIVE_TEXT or control.has_meta(&"page_layout_dynamic_text"):
		return null
	if control is Label or control is RichTextLabel or control is Button or control is LinkButton:
		return control.get("text")
	return null
