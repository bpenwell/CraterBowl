extends RefCounted
## Builds the ground reticle and the throw/kick arc dots (main.gd drives them in _update_arc).
## Split out of main.gd for the size budget (#783).

const ArtMats := preload("res://src/game/art/materials.gd")

## Adds the reticle and `count` arc dots under `parent`; returns [reticle, dots].
static func build(parent: Node, count: int) -> Array:
	var reticle := MeshInstance3D.new()
	reticle.name = "Reticle"
	var q := QuadMesh.new()
	q.size = Vector2(2.2, 2.2)
	q.orientation = PlaneMesh.FACE_Y
	reticle.mesh = q
	var rm := ArtMats.shader("res://src/game/art/ring.gdshader")
	rm.set_shader_parameter("color", Color(1.0, 1.0, 1.0, 0.9))
	rm.set_shader_parameter("dashes", 4.0)
	rm.set_shader_parameter("pulse", 1.0)
	reticle.material_override = rm
	reticle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(reticle)
	var dots: Array = []
	for i in count:
		var d := MeshInstance3D.new()
		var sm := SphereMesh.new()
		var r := lerpf(0.05, 0.11, float(i) / count)
		sm.radius = r
		sm.height = r * 2.0
		sm.radial_segments = 8
		sm.rings = 4
		d.mesh = sm
		d.material_override = ArtMats.emissive(Color(1.0, 0.9, 0.3).lerp(Color(1.0, 0.55, 0.15), float(i) / count), 3.0)
		d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		d.visible = false
		parent.add_child(d)
		dots.append(d)
	return [reticle, dots]
