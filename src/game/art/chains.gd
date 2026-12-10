extends Node3D
## Sideline chains: the LOS and first-down sticks, each with its crew member, and the down box.
## Split out of presentation.gd (size budget, scripts/size_budget.txt), which builds one per field and calls update().

const RC := preload("res://src/game/render_cache.gd")
const Mats := preload("res://src/game/art/materials.gd")

var down_box: Label3D
var stick_a: Node3D
var stick_b: Node3D

func _init() -> void:
	name = "Chains"
	var orange := Mats.emissive(Color(1.0, 0.42, 0.08), 0.9)
	var pole := Mats.cloth(Color(0.1, 0.1, 0.12))
	stick_a = _stick(self, pole, orange)
	_sign(stick_a, "LOS")
	stick_b = _stick(self, pole, orange)
	_sign(stick_b, "1ST")
	var box := _stick(self, pole, orange)
	box.name = "DownBox"
	down_box = _sign(box, "")

## Hidden under a replay; otherwise the sticks stand at the line and the line to gain, and the box shows the down.
func update(s, field_width: float, replay_active: bool) -> void:
	visible = not replay_active
	if not visible:
		return
	var x: float = field_width + 4.5
	stick_a.position = Vector3(x, 0, -s.downs.los)
	stick_b.position = Vector3(x, 0, -s.downs.first_down_y)
	stick_b.visible = not s.downs.is_goal_to_go()
	var box: Node3D = down_box.get_parent()
	box.position = Vector3(x + 2.3, 0, -s.downs.los)
	down_box.text = str(s.downs.down)

func _sign(parent: Node3D, text: String) -> Label3D:
	var sign := Label3D.new()
	sign.text = text
	sign.font = Mats.number_font()
	sign.font_size = 72
	sign.pixel_size = 0.004
	sign.position = Vector3(-0.085, 2.55, 0)
	sign.rotation.y = -PI / 2.0
	sign.outline_size = 8
	sign.modulate = Color(1.0, 0.96, 0.82)
	parent.add_child(sign)
	return sign

func _stick(parent: Node3D, pole_mat: Material, top_mat: Material) -> Node3D:
	var s := Node3D.new()
	parent.add_child(s)
	var p := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.top_radius = 0.05
	c.bottom_radius = 0.05
	c.height = 2.55
	p.mesh = c
	p.material_override = pole_mat
	p.position.y = c.height * 0.5
	s.add_child(p)
	var t := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = Vector3(0.16, 0.44, 0.65)
	t.mesh = b
	t.material_override = top_mat
	t.position.y = 2.55
	s.add_child(t)
	_crew_member(s)
	return s

func _crew_member(parent: Node3D) -> void:
	var uniform := Mats.cloth(Color(0.98, 0.52, 0.08))
	var trousers := Mats.cloth(Color(0.12, 0.15, 0.2))
	var skin := Mats.cloth(Color(0.57, 0.34, 0.22))
	var shoes := Mats.cloth(Color(0.06, 0.07, 0.09))
	var reflective := Mats.cloth(Color(0.92, 0.95, 0.8))
	var crew := Node3D.new()
	crew.name = "ChainCrew"
	crew.position.x = 0.5
	parent.add_child(crew)
	# Only the torso casts: 13 casters per crew member blew the shadow budget (each caster is
	# redrawn per shadow split) and the limbs' shadows are invisible at the sideline.
	_crew_part(crew, Vector3(0, 1.24, 0), Vector3(0.31, 0.53, 0.47), uniform).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_crew_part(crew, Vector3(-0.005, 1.16, 0), Vector3(0.32, 0.055, 0.48), reflective)
	_crew_part(crew, Vector3(0, 1.63, 0), Vector3(0.24, 0.28, 0.26), skin)
	_crew_part(crew, Vector3(0, 1.78, 0), Vector3(0.27, 0.11, 0.29), shoes)
	_crew_part(crew, Vector3(-0.12, 1.75, 0), Vector3(0.25, 0.04, 0.25), shoes)
	for side in [-1, 1]:
		_crew_part(crew, Vector3(0, 0.52, side * 0.12), Vector3(0.2, 0.94, 0.19), trousers)
		_crew_part(crew, Vector3(-0.05, 0.08, side * 0.12), Vector3(0.32, 0.13, 0.2), shoes)
		_crew_part(crew, Vector3(-0.05, 1.29, side * 0.27), Vector3(0.19, 0.25, 0.17), uniform)
		var grip := _crew_part(crew, Vector3(-0.29, 1.28 + side * 0.11, side * 0.14),
			Vector3(0.46, 0.115, 0.12), skin)
		grip.rotation.z = -side * 0.35
		grip.rotation.y = -side * 0.48

func _crew_part(parent: Node3D, at: Vector3, dimensions: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = RC.sphere(0.5, 1.0, 12, 6)   # shared (was one SphereMesh per part)
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.material_override = material
	part.scale = dimensions
	part.position = at
	parent.add_child(part)
	return part
