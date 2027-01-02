extends "res://tests/flow/segment.gd"
## #567: the host pauses a replay (real V / Space / . keys) and the live match scores under it. The match logic
## runs (whistle, ruling), but no banner, shake, fireworks, crowd or sound shows, and the carrier glow sits under
## the replayed holder, not the live one. The huddle that broke under it doesn't clap on V; the next live event shows.

var qb_id := -1
var sfx_base := {}
var fireworks := 0
var tick_at := 0
var excite := 0.0

func setup() -> void:
	main.configure(3)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.pov_enabled = false
	main._host_game(PortPick.free_port(30000, 49999), {"no_lobby": true})
	check(main.is_server(), "replay live TD fixture is hosting")
	main.series.start(0, 40.0)

func _fireworks() -> int:   # presentation's own particles are its fireworks (impact dust has its own node)
	return main.pres.get_children().filter(func(c): return c is CPUParticles3D).size()

func steps() -> Array:
	return [
		[2, func(): flow._key(KEY_SPACE)],
		[40, func():
			var qb = main.world.carrier()
			check(qb != null and main.world.phase == main.World.Phase.LIVE, "Space snapped to the host QB (replay live TD)")
			if qb != null:
				qb_id = qb.id
				qb.position.x = -0.5],   # out of bounds: the play to replay
		[42, func():
			check(main.world.phase == main.World.Phase.DEAD, "the first play is over")
			main.next_play()],   # the next down huddles before the replay opens
		[44, func():
			check(main.world.huddle == main.world.Huddle.IN, "the offense is in its huddle when V opens the replay")
			flow._key(KEY_V)
			flow._key(KEY_SPACE)
			for i in 5:
				flow._key(KEY_PERIOD)
			var b: Dictionary = main.replay.ball_state()
			check(main.replay_active and main.replay.paused and b.holder_id == qb_id and main.replay.phase() == 1,
				"paused on a live frame of the replay, the QB holding (%s, phase %d)" % [b, main.replay.phase()])
			check(main.world.snap(), "the next down breaks its huddle and starts under the replay")
			main.set_controlled(main.world.find_role(0, main.Athlete.Role.WR).id)   # the glow skips your own player
			sfx_base = main.sfx.played.duplicate()
			fireworks = _fireworks()
			tick_at = main.net_tick
			excite = main.pres.excite
			var c = main.world.carrier()
			c.position.y = main.world.field.goal_line_b() + 2.0],   # the live QB scores on the next tick
		[48, func():
			var w = main.world
			check(w.phase == main.World.Phase.DEAD and main.last_whistle == "TOUCHDOWN"
				and main.series.last_result.get("type", "") == "touchdown" and main.net_tick > tick_at,
				"the live touchdown is ruled under the replay (%s)" % main.last_whistle)
			var pres = main.pres
			check(main.replay_active and not pres.overlay.banner.visible, "no TOUCHDOWN banner over the replay")
			check(main.get_node("Juice").shake == 0.0 and pres.excite <= excite, "no shake or crowd roar over the replay (%.2f, %.2f)" % [main.get_node("Juice").shake, pres.excite])
			check(_fireworks() == fireworks, "no fireworks over the replay")
			check(main.sfx.played == sfx_base, "no whistle over the replay (%s -> %s)" % [sfx_base, main.sfx.played])
			var glow: Vector3 = pres.carrier_glow.position
			var held: Vector3 = main.views[qb_id].global_position
			var at: Vector2 = w.get_athlete(qb_id).position   # the live scorer, in the end zone
			var live := Vector3(at.x, 0, -at.y)
			check(pres.carrier_glow.visible and Vector2(glow.x, glow.z).distance_to(Vector2(held.x, held.z)) < 0.01
				and Vector2(glow.x, glow.z).distance_to(Vector2(live.x, live.z)) > 10.0,
				"the carrier glow is under the replayed QB, not the live scorer (%s, %s, %s)" % [glow, held, live])
			flow._key(KEY_V)
			check(not main.replay_active, "V returns to the live match")
			main._on_world_event("interception", {})],
		[50, func():
			var pres = main.pres
			check(pres.overlay.banner.visible and pres.overlay.banner.text == "INTERCEPTION" and main.get_node("Juice").shake > 0.0,
				"back live, the next event's banner and shake show (%s)" % pres.overlay.banner.text)
			check(main.sfx.played.get("catch", 0) == sfx_base.get("catch", 0) + 1, "back live, its sound plays")
			check(not pres.carrier_glow.visible, "back live, no glow on the dead ball")
			check(main.sfx.played.get("clap", 0) == sfx_base.get("clap", 0), "the huddle that broke under the replay doesn't clap after it")
			if main.net != null:
				main.net.peer.close()
				main.net.queue_free()
				main.net = null],
	]
