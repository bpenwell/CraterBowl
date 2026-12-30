extends "res://tests/flow/segment.gd"
## #561: a play that ends while the host watches a replay gets no tail. Nobody falls under a
## replay, so the tail would only show him standing.

func setup() -> void:
	main.configure(3)
	main.auto_next = false
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main._host_game(PortPick.free_port(30000, 49999), {"no_lobby": true})
	check(main.is_server(), "hosting")

func steps() -> Array:
	return [
		[2, func(): flow._key(KEY_SPACE)],
		[25, _run_out],
		[28, func():
			flow._key(KEY_V)
			flow._key(KEY_SPACE)
			check(main.replay_active and main.replay.paused, "the host pauses a replay")
			main.next_play()
			check(main.world.snap(), "the next down starts under it")],
		[51, _run_out],
		[80, _check_no_tail.bind("under the replay")],
		[81, func(): flow._key(KEY_V)],
		[110, _check_no_tail.bind("after it closes")],
		[111, func():
			main.net.peer.close()
			main.net.queue_free()
			main.net = null],
	]

func _run_out() -> void:
	var c = main.world.carrier()
	check(c != null, "the QB has the snap")
	if c != null:
		c.position.x = -0.5

func _check_no_tail(when: String) -> void:
	var p: Dictionary = main.replay.plays.back()
	check(main.replay.plays.size() == 2 and p.has("whistle") and main.replay.frames.size() > p.get("whistle", INF) + 10,
		"the second play is over, and recording goes on (%s)" % when)
	check(p["end"] == p.get("whistle", -1), "its clip ends at the whistle %s (%d, %d)" % [when, p["end"], p.get("whistle", -1)])
