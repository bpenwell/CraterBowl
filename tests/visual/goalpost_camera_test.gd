extends "res://tests/visual/harness.gd"
## #272 Backed up on your own 1, the follow camera sits behind the end line, and the near
## goalpost's uprights used to cut two bars through the play. Lined up for a snap at the own 1
## (default zoom and the 1.6x far zoom), the camera is past the near post looking at the field,
## so that post is hidden and the far one still stands. On defense against the same backed-up
## offense the near post is only background, so it stays. Back at midfield it's shown again.
## Each capture waits for the camera to settle (#124).

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("/root/Launch")
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.configure(7)
	game.ai.defense_enabled = false
	game.pov_enabled = false   # the follow camera (receiver/runner/defender view)

	for shot in [["goalpost-own-1-default", 1.0], ["goalpost-own-1-max", 1.6]]:
		game.set_camera_zoom(shot[1])
		_new_play(0, 1.0)
		await _line_up()
		await _settle()
		_check_posts(shot[0], true)
		await capture(shot[0])

	_new_play(1, 1.0)   # you defend; the offense is backed up on its own 1
	await _settle()
	check(game.player.athlete.team != game.world.offense_team, "on defense")
	_check_posts("defense vs own 1", false)
	await capture("goalpost-own-1-defense")

	_new_play(0, 30.0)
	await _settle()
	_check_posts("offense at the 30", false)
	launch.settings.set("camera_zoom", 1.0)
	finish()

## Goalpost0 stands behind the offense (z > 0), Goalpost1 at the end it attacks.
func _check_posts(what: String, near_hidden: bool) -> void:
	var near: Node3D = game.field_root.get_node("Goalpost0")
	var far: Node3D = game.field_root.get_node("Goalpost1")
	var cam: Camera3D = game.camera
	var past := cam.global_position.z > near.global_position.z
	check(past == near_hidden, "%s: camera z %.1f %s the near post (z %.1f)" % [what, cam.global_position.z, "past" if past else "inside", near.global_position.z])
	check(near.visible == not near_hidden, "%s: near goalpost %s" % [what, "hidden" if near_hidden else "shown"])
	check(far.visible, "%s: far goalpost shown" % what)

func _new_play(offense: int, los: float) -> void:
	game.series.start(offense, los)
	game.series.clock.new_play()   # fresh :20 each scene, nowhere near delay of game
	game.set_controlled(game.my_id)
	game.play_picker_open = false

## Call a play so the offense breaks the huddle and lines up (src/sim/huddle.gd).
func _line_up() -> void:
	game.do_action({"a": "play", "p": "Mesh"})
	for i in 400:
		if game.world.huddle == game.world.Huddle.NONE:
			break
		await process_frame

## Run frames until the camera has stopped moving (position and zoom easing).
func _settle() -> void:
	var last: Transform3D = game.camera.global_transform
	var still := 0
	for frame in 400:
		await process_frame
		var t: Transform3D = game.camera.global_transform
		var moved: bool = t.origin.distance_to(last.origin) > 0.0001 or not t.basis.is_equal_approx(last.basis)
		last = t
		still = 0 if moved or game.cam_zoom_shown != game.cam_zoom else still + 1
		if still >= 3:
			print("VISUAL INFO camera settled after %d frames" % frame)
			break
	await process_frame
