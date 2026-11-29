extends RefCounted
## A single cover transform for art, actors, rings, endings and inverse mask input.

static func cover(view_size: Vector2, world_size: Vector2, required := Rect2()) -> Transform2D:
	var factor := maxf(view_size.x / world_size.x, view_size.y / world_size.y)
	if required.has_area():
		# Extremely tall windows may need less zoom to fit the authored evidence.
		factor = minf(factor, minf(view_size.x / required.size.x, view_size.y / required.size.y))
	var origin := (view_size - world_size * factor) * 0.5
	if required.has_area():
		origin = origin.clamp(-required.position * factor, view_size - required.end * factor)
	return Transform2D(0.0, Vector2(factor, factor), 0.0, origin)

## Keep evidence below the header and above the tray while allowing horizontal overflow.
static func panorama(view_size: Vector2, world_size: Vector2, view_width: float,
		progress: float, required := Rect2()) -> Transform2D:
	var factor := maxf(view_size.x / minf(view_width, world_size.x), view_size.y / world_size.y)
	if required.has_area():
		var vertical_limit := view_size.y / required.size.y
		factor = maxf(view_size.x / world_size.x, minf(factor, vertical_limit))
	var extent := world_size * factor
	var origin := Vector2(lerpf(0.0, view_size.x - extent.x, progress), (view_size.y - extent.y) * 0.5)
	if required.has_area():
		var top_limit := -required.position.y * factor
		var bottom_limit := view_size.y - required.end.y * factor
		if top_limit <= bottom_limit:
			origin.y = clampf(origin.y, top_limit, bottom_limit)
	return Transform2D(0.0, Vector2(factor, factor), 0.0, origin)

static func pointer_radius(touch: bool, visual_scale: float) -> float:
	return minf(24.0, (10.0 if touch else 6.0) / visual_scale) if visual_scale > 0.0 else 0.0
