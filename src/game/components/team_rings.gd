extends "res://src/game/component.gd"
## Team-colored ground rings under every athlete (#503, part of #12 C31). All rings are one
## MultiMeshInstance3D: one shared quad, one unshaded additive shader, the team color per
## instance, no shadow. Your own athlete gets no team ring: the dashed, bigger "you" ring in
## presentation.gd stands there instead, so it stays the one distinct marker (#141).
## Per frame only the instance transforms move (value types, no allocations); colors are
## re-sent only when a view's team color changes (a new match or drill).

const Mats := preload("res://src/game/art/materials.gd")
const RC := preload("res://src/game/render_cache.gd")
const SIZE := 1.5        # m across; the "you" ring is 2.2
const LIFT := 0.03       # above the turf, under the "you" ring (0.035)
var HIDDEN := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3.ZERO)   # zero scale: drawn as nothing

var rings: MultiMeshInstance3D
var _colors := PackedColorArray()   # color per instance at the last push

func _ready() -> void:
	name = "TeamRings"
	rings = MultiMeshInstance3D.new()
	rings.name = "TeamRingMesh"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = RC.ground_quad(Vector2(SIZE, SIZE))
	rings.multimesh = mm
	rings.material_override = Mats.shader("res://src/game/art/team_ring.gdshader")
	rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rings)

func on_frame(_delta: float) -> void:
	var views: Array = ctx.views
	var mm := rings.multimesh
	if mm.instance_count != views.size():
		mm.instance_count = views.size()
		_colors.resize(views.size())
		_colors.fill(Color(0, 0, 0, 0))
	var me: int = ctx.controlled_id
	for i in views.size():
		var v = views[i]
		if v.athlete == null:
			mm.set_instance_transform(i, HIDDEN)
			continue
		var c: Color = v.color   # the jersey color: main.TEAM_COLORS[team]
		if _colors[i] != c:
			_colors[i] = c
			mm.set_instance_color(i, c)
		if i == me or not v.is_visible_in_tree():
			mm.set_instance_transform(i, HIDDEN)
		else:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, v.ground_position() + Vector3(0, LIFT, 0)))

## Where instance i's ring sits, or null when it's hidden (tests).
func ring_position(i: int):
	var t := rings.multimesh.get_instance_transform(i)
	return null if t.basis.get_scale().length() < 0.001 else t.origin

func ring_color(i: int) -> Color:
	return rings.multimesh.get_instance_color(i)
