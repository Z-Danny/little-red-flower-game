extends RefCounted
## Puzzle coordinates stay in grid cells. Every intermediate cell is checked before a slide.

const GRID := Vector2i(5, 6)
const EXIT := Vector2i(2, 5)
const BOUNDS := Rect2i(Vector2i.ZERO, GRID)
const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

var pieces: Dictionary = {}
var collected: Array[String] = []
var required: Array[String] = []

static func is_valid(order: Dictionary, items: Dictionary) -> bool:
	var name: Variant = order.get("name")
	var requested: Variant = order.get("required")
	var layout: Variant = order.get("pieces")
	if not name is String or name.strip_edges().is_empty():
		return false
	if not requested is Array or requested.size() != 3 or not layout is Array:
		return false
	var targets := {}
	for item: Variant in requested:
		if not item is String or not items.has(item) or targets.has(item):
			return false
		targets[item] = true
	var occupied: Dictionary = {}
	var filled_cells := 0
	for entry: Variant in layout:
		if not entry is Dictionary:
			return false
		var item: Variant = entry.get("id")
		if not item is String or not items.has(item) or occupied.has(item):
			return false
		for key: String in ["x", "y", "width", "height"]:
			if not _is_cell_number(entry.get(key)):
				return false
		var rect := _rect(entry)
		if not rect.has_area() or not BOUNDS.encloses(rect):
			return false
		if targets.has(item) and rect.size != Vector2i.ONE:
			return false
		for other: Rect2i in occupied.values():
			if rect.intersects(other):
				return false
		occupied[item] = rect
		filled_cells += rect.get_area()
	for item: String in targets:
		if not occupied.has(item):
			return false
	return filled_cells < BOUNDS.get_area()

static func _is_cell_number(value: Variant) -> bool:
	return (value is int or value is float) and value >= 0 and value <= maxi(GRID.x, GRID.y) and value == int(value)

static func _rect(cell: Dictionary) -> Rect2i:
	return Rect2i(int(cell.x), int(cell.y), int(cell.width), int(cell.height))

func _init(order: Dictionary) -> void:
	required.assign(order.required)
	for cell: Dictionary in order.pieces:
		pieces[cell.id] = _rect(cell)

func max_steps(id: String, direction: Vector2i) -> int:
	if not pieces.has(id) or direction not in DIRECTIONS:
		return 0
	var next: Rect2i = pieces[id]
	var steps := 0
	next.position += direction
	while _fits(id, next):
		steps += 1
		next.position += direction
	return steps

func _fits(id: String, candidate: Rect2i) -> bool:
	if not BOUNDS.encloses(candidate):
		return false
	for other: String in pieces:
		if id != other and candidate.intersects(pieces[other]):
			return false
	return true

func move(id: String, direction: Vector2i, steps: int) -> bool:
	if steps < 1 or steps > max_steps(id, direction):
		return false
	var piece: Rect2i = pieces[id]
	piece.position += direction * steps
	pieces[id] = piece
	return true

func can_take(id: String) -> bool:
	return id in required and pieces.get(id) == Rect2i(EXIT, Vector2i.ONE)

func take(id: String) -> bool:
	if not can_take(id):
		return false
	pieces.erase(id)
	collected.append(id)
	return true

func is_done() -> bool:
	return collected.size() == required.size()
