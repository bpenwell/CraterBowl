extends RefCounted
## Distance fade and screen-space clearance for athlete name tags.

const CueLayout := preload("res://src/game/contact_cue_layout.gd")
const FADE_START := 17.0
const FADE_END := 34.0
const OUTLINE := 3.0
const CARRIER_HALF_WIDTH := 1.2
const CARRIER_HALF_HEIGHT := 1.15

static func alpha_at(distance: float) -> float:
	return 1.0 - smoothstep(FADE_START, FADE_END, distance)

static func tag_rect(anchor: Vector2, size: Vector2) -> Rect2:
	return Rect2((anchor - size * Vector2(0.5, 1.0)).round(), size)

static func clear_placed(tag: Rect2, occupied: Array[Rect2], count: int) -> Rect2:
	tag.position.y = CueLayout.clear_y(tag.grow(OUTLINE), occupied, count) + OUTLINE
	return tag

static func can_show(tag: Rect2, carrier: Rect2, viewport: Rect2) -> bool:
	var outlined := tag.grow(OUTLINE)
	return viewport.encloses(outlined) and (not carrier.has_area() or not carrier.intersects(outlined))

## The camera-facing bounds cover the body around its ground position, plus its jump lift.
static func carrier_rect(camera: Camera3D, feet: Vector3) -> Rect2:
	var center := feet + Vector3.UP * CARRIER_HALF_HEIGHT
	if camera.is_position_behind(center):
		return Rect2()
	var corner := camera.global_basis.x * CARRIER_HALF_WIDTH - camera.global_basis.y * CARRIER_HALF_HEIGHT
	var top_left := camera.unproject_position(center - corner)
	var bottom_right := camera.unproject_position(center + corner)
	return Rect2(top_left, bottom_right - top_left)
