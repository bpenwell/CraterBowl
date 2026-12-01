extends "res://tests/visual/harness.gd"
## #503 (part of #12 C31): every athlete stands on a ground ring in its team color, and your own
## ring stays the distinct "you" marker. Checked pre-snap, mid-play (rings follow moving and
## falling athletes), on the training ground and in an instant replay. All team rings are one
## MultiMeshInstance3D: one draw, one material, no shadow.
## Captures: team-rings-presnap, team-rings-live, team-rings-replay.

const POS_TOL := 0.05   # m between a ring and its athlete's ground position

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.pov_enabled = false   # the follow camera, which frames your ring and the line around you
	game.ai.defense_enabled = false
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	await _frames(60)
	var rings = game.find_child("TeamRings", true, false)
	check(rings != null, "a TeamRings component is in the match scene")
	_check_rings(game, rings, "presnap")
	if rings != null:
		var mmi: MultiMeshInstance3D = rings.rings
		check(mmi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "team rings cast no shadow")
		check(game.find_children("*", "MultiMeshInstance3D", true, false).filter(
			func(n): return n.get_parent() == rings).size() == 1, "all team rings are one MultiMeshInstance3D")
		# Distinct "you" ring: bigger, dashed (the team rings are solid) and brighter.
		var you_mat := game.pres.ring.material_override as ShaderMaterial
		var dashes = you_mat.get_shader_parameter("dashes")   # null: the shader default (10)
		check(dashes == null or float(dashes) > 0.0, "your ring is dashed")
		check((game.pres.ring.mesh as QuadMesh).size.x > rings.SIZE + 0.5, "your ring is bigger than a team ring")
		check(not ("uniform float dashes" in str(mmi.material_override.shader.code)), "team rings are solid (no dashes)")
	await capture("team-rings-presnap")

	# Mid-play: snap through the real key path and let the athletes move.
	_press(game, KEY_SPACE)
	await _frames(45)
	check(game.world.phase == game.World.Phase.LIVE, "snap through the real key path")
	_check_rings(game, rings, "live")
	await capture("team-rings-live")

	game.start_practice("hub")
	await _frames(40)
	check(game.drill != null and game.drill.kind == "hub", "training ground loaded")
	_check_rings(game, rings, "training")

	# A different match size rebuilds the views: the rings re-size and keep their colors.
	game.configure(3)
	game.ai.defense_enabled = false
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	await _frames(20)
	_check_rings(game, rings, "3v3")

	# Instant replay of a real play: the rings follow the replay's views.
	game.configure(7)
	game.ai.defense_enabled = false
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	await _frames(5)
	_press(game, KEY_SPACE)
	await _frames(30)
	game.world.carrier().position = Vector2(26, 101.0)
	await _frames(5)
	check(game.world.phase == game.World.Phase.DEAD, "play over")
	_press(game, KEY_V)
	check(game.replay_active, "V starts the instant replay")
	game.replay.paused = true
	game.replay.time = game.replay.clip_start + 10.4   # fixed frame: the line just engaged
	await _frames(200)   # paused: the TOUCHDOWN banner expires and the camera settles
	_check_rings(game, rings, "replay")
	await capture("team-rings-replay")
	finish()

## The acceptance checks, run in each mode.
func _check_rings(game, rings, mode: String) -> void:
	if rings == null:
		check(false, "%s: no TeamRings component" % mode)
		return
	var views: Array = game.views
	check(rings.rings.multimesh.instance_count == views.size(), "%s: one ring per athlete (%d)" % [mode, views.size()])
	var bad_pos := []
	var bad_color := []
	for i in views.size():
		var v = views[i]
		var at = rings.ring_position(i)
		if i == game.controlled_id:
			check(at == null, "%s: no team ring under you (your own ring stands there)" % mode)
			continue
		var want: Vector3 = v.ground_position()
		if at == null or Vector2(at.x - want.x, at.z - want.z).length() > POS_TOL or at.y < 0.0 or at.y > 0.1:
			bad_pos.append(i)
		var c: Color = rings.ring_color(i)
		var want_c: Color = game.TEAM_COLORS[v.athlete.team]
		if absf(c.r - want_c.r) + absf(c.g - want_c.g) + absf(c.b - want_c.b) > 0.03:   # stored as half floats
			bad_color.append("%d:%s" % [i, c])
	check(bad_pos.is_empty(), "%s: every other athlete stands on his ring %s" % [mode, bad_pos])
	check(bad_color.is_empty(), "%s: every ring is in its athlete's team color %s" % [mode, bad_color])
	var pv: Node3D = game.player
	var at := Vector2(pv.global_position.x, pv.global_position.z)
	check(game.pres.ring.visible and Vector2(game.pres.ring.position.x, game.pres.ring.position.z).distance_to(at) < POS_TOL,
		"%s: your own ring is under you" % mode)

func _press(game, code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	game._unhandled_key_input(ev)

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
