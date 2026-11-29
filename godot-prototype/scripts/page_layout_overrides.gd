extends RefCounted
## Page layout positions use Godot logical pixels. Optional text keeps its original whitespace.

const FILE := "res://data/page_layout_overrides.json"
const VERSION := 1
const MIN_COORDINATE := -2147483648
const MAX_COORDINATE := 2147483647
const MIN_FONT_SIZE := 8
const MAX_FONT_SIZE := 144
const MAX_DIMENSION := 8192
const FONT_FAMILIES := ["ui", "display"]
const OPTIONAL_FIELDS := ["text", "font_size", "font_family", "size", "tint", "hidden"]

var _path: String
var _pages: Dictionary = {}

func _init(path: String = FILE) -> void:
	_path = path
	var loaded := _read()
	if loaded.error == OK:
		_pages = loaded.pages
	else:
		push_warning("Could not read page layout overrides (%s)." % error_string(loaded.error))

func page(id: String) -> Dictionary:
	var saved: Dictionary = _pages.get(id, {})
	return saved.duplicate(true)

func replace_document(text: String) -> Error:
	var loaded := _parse_document(text)
	if loaded.error == OK:
		_pages = loaded.pages
	return loaded.error

static func encode_page(overrides: Dictionary) -> Dictionary:
	var entries := {}
	var paths := overrides.keys()
	paths.sort()
	for path: String in paths:
		var entry: Dictionary = overrides[path]
		var offset: Vector2i = entry.offset
		var next := {"offset": {"x": offset.x, "y": offset.y}}
		for field: String in OPTIONAL_FIELDS:
			if entry.has(field):
				next[field] = entry[field]
		entries[path] = next
	return entries

func save_page(id: String, overrides: Dictionary, expected: Dictionary) -> Error:
	if not _valid_page_id(id) or not _valid_page(overrides) or not _valid_page(expected):
		return ERR_INVALID_PARAMETER

	# Hold the reservation across the conflict check and same-filesystem rename.
	var lock_path := _path + ".lock"
	var error := DirAccess.make_dir_absolute(lock_path)
	if error != OK:
		return ERR_BUSY if DirAccess.dir_exists_absolute(lock_path) else error
	var temporary := lock_path.path_join("pages.tmp")
	error = _save_locked(id, overrides, expected, temporary)
	if FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	DirAccess.remove_absolute(lock_path)
	return error

func _save_locked(id: String, overrides: Dictionary, expected: Dictionary, temporary: String) -> Error:
	var loaded := _read()
	if loaded.error != OK:
		return loaded.error
	var latest: Dictionary = loaded.pages
	if latest.get(id, {}) != expected:
		return ERR_BUSY
	if overrides == expected:
		_pages = latest
		return OK
	if overrides.is_empty():
		latest.erase(id)
	else:
		latest[id] = overrides.duplicate(true)
	var write_result := _write(latest, temporary)
	if write_result == OK:
		_pages = latest
	return write_result

func _write(pages: Dictionary, temporary: String) -> Error:
	var serialized := {}
	var ids := pages.keys()
	ids.sort()
	for id: String in ids:
		serialized[id] = encode_page(pages[id])
	var output := FileAccess.open(temporary, FileAccess.WRITE)
	if output == null:
		return FileAccess.get_open_error()
	var document := {"schema_version": VERSION, "pages": serialized}
	var written := output.store_string(JSON.stringify(document, "  ", false) + "\n")
	output.flush()
	var error := output.get_error()
	output.close()
	if not written or error != OK:
		return ERR_FILE_CANT_WRITE if error == OK else error
	return DirAccess.rename_absolute(temporary, _path)

func _read() -> Dictionary:
	if not FileAccess.file_exists(_path):
		return {"error": OK, "pages": {}}
	var input := FileAccess.open(_path, FileAccess.READ)
	if input == null:
		return {"error": FileAccess.get_open_error()}
	var text := input.get_as_text()
	input.close()
	return _parse_document(text)

static func _parse_document(text: String) -> Dictionary:
	var invalid := {"error": ERR_FILE_CORRUPT}
	var json := JSON.new()
	if json.parse(text) != OK or not (json.data is Dictionary):
		return invalid
	var document: Dictionary = json.data
	var version: Variant = document.get("schema_version")
	var encoded: Variant = document.get("pages")
	if document.size() != 2 or not (version is int or version is float) or version != VERSION or not (encoded is Dictionary):
		return invalid
	var parsed := {}
	for id: String in encoded:
		var overrides: Variant = _decode_page(encoded[id])
		if not _valid_page_id(id) or overrides == null:
			return invalid
		parsed[id] = overrides
	return {"error": OK, "pages": parsed}

static func _decode_page(encoded: Variant) -> Variant:
	if not (encoded is Dictionary):
		return null
	var decoded := {}
	for path: String in encoded:
		var entry: Variant = encoded[path]
		if not _valid_node_path(path) or not _valid_entry(entry):
			return null
		var position: Variant = entry.get("offset")
		if not (position is Dictionary) or position.size() != 2:
			return null
		var x: Variant = position.get("x")
		var y: Variant = position.get("y")
		if not _valid_coordinate(x) or not _valid_coordinate(y):
			return null
		var next := {"offset": Vector2i(int(x), int(y))}
		for field: String in OPTIONAL_FIELDS:
			if entry.has(field):
				var value: Variant = entry[field]
				match field:
					"font_size": value = int(value)
					"size": value = {"width": int(value.width), "height": int(value.height)}
				next[field] = value
		decoded[path] = next
	return decoded

static func _valid_page(overrides: Dictionary) -> bool:
	for path: Variant in overrides:
		var entry: Variant = overrides[path]
		if not (path is String) or not _valid_node_path(path) or not _valid_entry(entry):
			return false
		if not (entry.get("offset") is Vector2i):
			return false
	return true

static func _valid_entry(entry: Variant) -> bool:
	if not (entry is Dictionary) or not entry.has("offset"):
		return false
	for field: Variant in entry:
		match field:
			"offset":
				pass
			"text":
				if not entry.text is String:
					return false
			"font_size":
				if not _valid_coordinate(entry.font_size) or entry.font_size < MIN_FONT_SIZE or entry.font_size > MAX_FONT_SIZE:
					return false
			"font_family":
				if entry.font_family not in FONT_FAMILIES:
					return false
			"size":
				if not is_valid_size(entry.size):
					return false
			"tint":
				if not is_valid_tint(entry.tint):
					return false
			"hidden":
				if not entry.hidden is bool:
					return false
			_:
				return false
	return true

static func _valid_page_id(id: String) -> bool:
	return not id.strip_edges().is_empty()

static func _valid_node_path(path: String) -> bool:
	if path.is_empty() or path.contains(":"):
		return false
	for segment in path.split("/"):
		if segment in ["", ".", ".."]:
			return false
	return true

static func _valid_coordinate(number: Variant) -> bool:
	if not (number is int or number is float):
		return false
	return number >= MIN_COORDINATE and number <= MAX_COORDINATE and number == floor(number)

static func is_valid_size(value: Variant) -> bool:
	if not value is Dictionary or value.size() != 2:
		return false
	for dimension: String in ["width", "height"]:
		var number: Variant = value.get(dimension)
		if not _valid_coordinate(number) or number < 1 or number > MAX_DIMENSION:
			return false
	return true

static func is_valid_tint(value: Variant) -> bool:
	return value is String and value.begins_with("#") and value.length() in [7, 9] and value.is_valid_html_color()
