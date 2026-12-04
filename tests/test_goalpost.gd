extends "res://tests/test_case.gd"
## #272 src/game/art/goalpost.gd: a goalpost hides only while the camera is past it looking back
## at the field (the follow camera backed up on your own 1). A camera past the posts looking
## outward (a field-goal replay chasing the ball through) and any camera on the field side
## still see it. The real follow camera on the own 1 is covered in
## tests/visual/goalpost_camera_test.gd.
## #673 src/game/art/field_art.gd: the drawn crossbar and uprights stand in the plane the sim
## judges field goals on (Field.posts_y()), at the crossbar height and upright span it uses.

const Goalpost := preload("res://src/game/art/goalpost.gd")
const FieldArt := preload("res://src/game/art/field_art.gd")
const Field := preload("res://src/sim/field.gd")
const T := preload("res://src/sim/tuning.gd")
const HeadlessMeshGuard := preload("res://src/game/headless_mesh_guard.gd")
const NEAR_Z := 10.0     # the post origin on the end line behind the offense: away from the field is +z
const FAR_Z := -110.0    # the end it attacks: away from the field is -z
const CM := 0.03

func test_hides_only_when_the_camera_is_past_it_looking_at_the_field() -> void:
	# [camera, look at, near post blocks, far post blocks, what]
	for c in [
		[Vector3(26.7, 6, 13.0), Vector3(26.7, 0, 4.0), true, false, "backed up on the own 1, looking downfield"],
		[Vector3(26.7, 6, 11.0), Vector3(26.7, 0, 2.0), true, false, "between the crossbar and the base"],
		[Vector3(26.7, 6, 9.9), Vector3(26.7, 0, 2.0), true, false, "level with the flags' front face"],
		[Vector3(26.7, 6, 9.8), Vector3(26.7, 0, 1.0), false, false, "inside the posts: the post is behind the lens"],
		[Vector3(26.7, 6, -20.0), Vector3(26.7, 0, 5.0), false, false, "defense looking back at the backed-up offense"],
		[Vector3(-12.0, 10, -113.0), Vector3(26.7, 8, -116.0), false, false, "broadcast replay past the far posts, ball flying outward"],
		[Vector3(26.7, 6, -122.0), Vector3(26.7, 0, -105.0), false, true, "defense backed up on its own 1 (far end)"],
	]:
		var cam := Transform3D(Basis.looking_at(c[1] - c[0]), c[0])
		assert_eq(Goalpost.blocks_view(cam, NEAR_Z, 1.0), c[2], "%s: near post" % c[4])
		assert_eq(Goalpost.blocks_view(cam, FAR_Z, -1.0), c[3], "%s: far post" % c[4])

func test_crossbar_and_uprights_stand_in_the_plane_the_sim_judges() -> void:
	var field := Field.new()
	var root := Node3D.new()
	FieldArt.build(root, field, [Color.YELLOW, Color.CYAN])
	# [post, world z of the judged plane, what]: the far end is the live one, the near end mirrors it.
	for c in [["Goalpost1", -field.posts_y(), "far"], ["Goalpost0", field.endzone_depth, "near"]]:
		var gp: Node3D = root.get_node(c[0])
		var bar: Node3D = gp.get_node("Crossbar")
		var at: Vector3 = gp.transform * bar.position
		assert_near(at.z, c[1], CM, "%s crossbar z on the posts plane" % c[2])
		assert_near(at.y, T.CROSSBAR_HEIGHT, CM, "%s crossbar at the sim's height" % c[2])
		assert_near(at.x, field.width / 2.0, CM, "%s crossbar centered" % c[2])
		for side in ["L", "R"]:
			var up: Vector3 = gp.transform * (gp.get_node("Upright" + side) as Node3D).position
			assert_near(up.z, c[1], CM, "%s upright %s z on the posts plane" % [c[2], side])
			assert_near(absf(up.x - field.width / 2.0), field.upright_span() / 2.0, CM, "%s upright %s at the sim's span" % [c[2], side])
	# Hold the meshes past their instances, or the dummy renderer logs "m" is null (#179).
	var meshes := root.find_children("*", "MeshInstance3D", true, false).map(func(m): return m.mesh)
	HeadlessMeshGuard.free_node(root)
	meshes.clear()
