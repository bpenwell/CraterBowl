extends "res://tests/flow/segment.gd"
## #504: a tag hidden over a carrier returns when the QB throws the ball.

var camera: Camera3D
var tag: Label

func setup() -> void:
	main.opening_kickoff = false
	main.configure(3)
	main.pov_enabled = false
	main.auto_next = false
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 45.0)
	var center: float = main.world.field.width * 0.5
	for athlete in main.world.athletes:
		athlete.position = Vector2(center - 12.0, 50.0 + athlete.id)
	main.world.get_athlete(main.my_id).position = Vector2(center, 41.0)
	main.world.get_athlete(1).position = Vector2(center, 35.0)
	main.world.start_live_with(main.my_id)
	camera = Camera3D.new()
	main.add_child(camera)
	camera.global_position = Vector3(center, 7.0, -22.0)
	camera.look_at(Vector3(center, 0.0, -55.0))
	camera.make_current()
	tag = main.get_node("AthleteNameplates/Overlay/Name1")

func steps() -> Array:
	return [
		[5, func():
			check(tag.text == "Bot" and not tag.is_visible_in_tree(), "foreground tag clears the carrier")
			main.aim_point = Vector2(main.world.field.width * 0.5 + 6.0, 62.0)
			flow._key(KEY_J)
			check(main.world.forward_pass_thrown, "J releases the pass")],
		[8, func():
			check(tag.is_visible_in_tree(), "the same tag returns when there is no carrier to cover")
			main.camera.make_current()
			camera.queue_free()],
	]
