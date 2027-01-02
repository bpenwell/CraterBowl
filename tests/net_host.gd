extends SceneTree
## Host the normal net smoke scenario, then give the joiner's team one possession
## so the client can exercise a handoff as the quarterback.

const Ranked := preload("res://src/sim/ranked.gd")

var main
## #934: NET_FIXTURE_DELAY=S holds the dead-ball fixture S s longer: a slow host fixture for net_client.gd's
## final-whistle wait (a huge S: a host that never sends awards). docs/TESTING.md has the runs.
var fixture_delay := float(OS.get_environment("NET_FIXTURE_DELAY"))
var saw_live := false
var threw_opening_pass := false
var presnap_time := 0.0
var prepared_handoff := false
var set_quarters := false
var reported_ids := false
var replay_start_tick := -1
var replay_start_frame := 0
var replay_start_position := Vector2.ZERO
var voted_rematch := false   # #26/#695: the host votes Shuffle at the final whistle
var checked_rematch := false
var host_team := -1
var peer_teams := {}   # peer -> team before the rematch
var reach_gap := -1.0       # #822: yd between the joiner and the hanging pass; < 0 = no pass hung
var reach_pressed := false  # the host's world saw the joiner reaching, from his wire input

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

func _physics_process(dt: float) -> bool:
	_rematch_step()
	_hang_reach_pass()
	if prepared_handoff or not main.is_server():
		return false
	if main.in_lobby():
		if not set_quarters:
			_key(KEY_Q)   # #130: no-op now (halves are gone); the client checks the lobby stayed quarters
			_key(KEY_H)   # 2.5 -> 3-min quarters
			_key(KEY_I)   # #108: disable the pass landing marker in the hosted match
			_key(KEY_O)   # #505: hide opponents' names on the joiner
			_key(KEY_R)   # #90: enable the private lobby's mercy rule
			set_quarters = true
		return false
	if not reported_ids:   # match started: the joiner's install id came in through the lobby (#102)
		reported_ids = true
		for peer in main.peer_installs:
			print("NET host got install id %s" % main.peer_installs[peer])
	if main.world.phase == main.World.Phase.LIVE:
		if not saw_live:   # #862: the joiner is on the other team, so it must never get this (net_client.gd checks)
			var pinged: bool = main.team_ping.relay(main.my_id, -1, Vector2(10, 30))   # outside assert(): release builds drop it (#985)
			assert(pinged, "the host's own ping is accepted")
		saw_live = true
		if not threw_opening_pass and main.world.ball.is_held_by(main.my_id):
			_throw_opening_pass()
	if saw_live and main.world.phase == main.World.Phase.DEAD and replay_start_tick < 0:
		_key(KEY_V)
		_key(KEY_SPACE)
		assert(main.replay_active and main.replay.paused, "host paused the instant replay")
		replay_start_tick = main.net_tick
		replay_start_frame = main.replay.frames.size()
		replay_start_position = main.world.get_athlete(main.controlled_id).position
		main.input_override = Vector2.RIGHT
		main.sprint_override = true
	if replay_start_tick >= 0 and main.net_tick == replay_start_tick + 12:
		assert(main.replay.frames.size() - replay_start_frame == 12 / main.Replay.FRAME_EVERY,
			"host recorded all six frames while the real client was connected")
		var local_athlete = main.world.get_athlete(main.controlled_id)
		assert(local_athlete.position.is_equal_approx(replay_start_position), "host movement was neutral while recording")
		main.input_override = null
		main.sprint_override = null
		_key(KEY_V)
	if saw_live and main.world.phase == main.World.Phase.PRESNAP:
		presnap_time += dt
		if presnap_time >= 2.0:
			main.series.start(1)
			main.ai.defense_enabled = false
			prepared_handoff = true
			main.world.event.connect(_finish_after_handoff)
	return false

## Give the real client a pass with pressure and no receiver near the aim point.
func _offer_grounding_throw() -> void:
	const Tick := preload("res://src/sim/tick.gd")
	main.series.start(1, 42.0)
	var world = main.world
	var qb = world.find_role(1, main.Athlete.Role.QB)
	world.start_live_with(qb.id)
	qb.position = Vector2(26.0, 37.0)
	world.find_role(0, main.Athlete.Role.LB).position = qb.position + Vector2(2.0, 0.0)
	world.step({}, 1.0 / Tick.HZ)
	for frame in 120:
		if world.forward_pass_thrown:
			break
		await physics_frame

func _throw_opening_pass() -> void:
	threw_opening_pass = true
	var world = main.world
	var qb = world.carrier()
	var tipper = world.find_role(1, main.Athlete.Role.LB)
	for a in world.athletes:
		a.position = Vector2(30.0, 25.0 + 3.0 * a.id)
		a.velocity = Vector2.ZERO
	qb.position = Vector2(12.0, world.los_y - 5.0)
	tipper.position = qb.position + Vector2(0.0, 4.25)
	world.throw(qb.id, qb.position + Vector2(0.0, 6.0), main.T.PLAYER_PASS_POWER)

func _finish_after_handoff(event: String, _data: Dictionary) -> void:
	if event != "handoff":
		return
	main.world.event.disconnect(_finish_after_handoff)
	# Let the joiner observe the handoff before setting up the final score.
	await create_timer(0.5).timeout
	await _offer_reach_catch()
	_send_contested_interception()
	await _send_sideline_results()
	await _show_dead_ball_drop()
	_record_retreated_keeper()
	await create_timer(0.45).timeout
	await _offer_grounding_throw()
	main.stats.award_stats.clear()
	_record_pass_before_seat_replacement()
	_record_run_before_seat_replacement()
	_record_fumbled_keeper()
	main.series.start(0, 95.0)
	main.world.event.emit("snap", {"qb": main.my_id})
	main.world.event.emit("touchdown", {"carrier": main.my_id, "spot": Vector2(26, 100), "team": 0, "points": 6})
	main.series.score = [6, 0]
	main.series.clock.half = 2
	main.series.clock.quarter = 4
	main.series.clock.remaining = 0.0
	main.world.phase = main.World.Phase.DEAD
	main.series.last_result = {"type": "incomplete"}
	main.next_play()

## #822: the joiner (team 1's QB, an eligible receiver) reaches online for a pass his WR threw. The
## ball hangs beside him, put back every tick before main steps the world (a SceneTree's
## _physics_process runs before the nodes'): 2.4 yd out, beyond even the held reach, until this
## host's world has seen his reach pressed and released over the wire, then 1.5 yd out, inside
## only the held reach. net_client.gd presses, releases, waits out a miss and catches. Ends at the catch.
func _offer_reach_catch() -> void:
	main.series.start(1, 30.0)
	var w = main.world
	var me = w.get_athlete(main.net.peer_athlete.values()[0])
	var wr = w.find_role(1, main.Athlete.Role.WR)
	for a in w.athletes:
		a.position = Vector2(4.0, 10.0 + 2.0 * a.id)   # everyone else on the near sideline, far from the ball
	me.position = Vector2(30.0, 40.0)
	wr.position = Vector2(30.0, 25.0)   # behind the line (30): a legal forward pass
	w.start_live_with(wr.id)
	var thrown: bool = w.throw(wr.id, me.position, main.T.PLAYER_PASS_POWER)   # outside assert(): release builds drop it (#985)
	assert(thrown, "the WR throws to the joiner")
	main.ai.offense_enabled = false   # nobody else runs to the ball
	reach_pressed = false
	reach_gap = 2.4
	for tick in 900:
		if w.ball.state != w.Ball.State.IN_FLIGHT:
			break
		await physics_frame
	print("NET host reach pass ended: %s (%s)" % ["caught by the joiner" if w.ball.is_held_by(me.id) else "not caught", main.last_whistle])
	reach_gap = -1.0
	main.ai.offense_enabled = true

func _hang_reach_pass() -> void:
	var w = main.world
	if reach_gap < 0.0 or w.ball.state != w.Ball.State.IN_FLIGHT:
		return
	var me = w.get_athlete(main.net.peer_athlete.values()[0])
	if me.reaching:
		reach_pressed = true
	elif reach_pressed:
		reach_gap = 1.5   # pressed and released: now only the held reach gets there
	w.ball.position = Vector3(me.position.x + reach_gap, me.position.y, main.T.CATCH_HEIGHT)
	w.ball.velocity = Vector3(0.0, 0.5, 0.0)

## Resolve the live sim race against a receiver and let its event reach the client.
func _send_contested_interception() -> void:
	main.series.start(0, 25.0)
	var w = main.world
	var qb = w.find_role(0, main.Athlete.Role.QB)
	for a in w.athletes:
		a.position = Vector2(4.0, 22.0 + 3.0 * a.id)
	qb.position = Vector2(20.0, 20.0)
	w.find_role(0, main.Athlete.Role.WR).position = Vector2(20.95, 40.0)
	w.find_role(1, main.Athlete.Role.CB).position = Vector2(20.0, 40.0)
	w.start_live_with(qb.id)
	var thrown: bool = w.throw(qb.id, Vector2(20.0, 40.0), main.T.PLAYER_PASS_POWER)
	assert(thrown)
	for tick in 90:
		if w.ball.state != w.Ball.State.IN_FLIGHT:
			break
		w.step({}, 1.0 / w.Tick.HZ)

## Same airborne pass, opposite rulings based on where the receiver stands.
func _send_sideline_results() -> void:
	var w = main.world
	for receiver_x in [0.55, -0.55]:
		main.series.start(0, 25.0)
		var qb = w.find_role(0, main.Athlete.Role.QB)
		for a in w.athletes:
			a.position = Vector2(32.0, 26.0 + 2.0 * a.id)
		qb.position = Vector2(5.0, 20.0)
		w.start_live_with(qb.id)
		var thrown: bool = w.throw(qb.id, Vector2(-0.75, 38.0), 0.8)
		assert(thrown)
		for tick in 100:
			if w.ball.position.x < -0.2 or w.phase == w.Phase.DEAD:
				break
			w.step({}, 1.0 / w.Tick.HZ)
		w.find_role(0, main.Athlete.Role.WR).position = Vector2(receiver_x, w.ball.position.y)
		w.step({}, 1.0 / w.Tick.HZ)
		await create_timer(0.25).timeout

## Broadcast an elevated breakup and leave the dead-ball hold on screen for the client.
func _show_dead_ball_drop() -> void:
	main.series.start(0, 40.0)
	var w = main.world
	var qb = w.find_role(0, main.Athlete.Role.QB)
	for a in w.athletes:
		a.position = Vector2(30.0, 25.0 + 3.0 * a.id)
	qb.position = Vector2(12.0, 35.0)
	w.find_role(1, main.Athlete.Role.CB).position = Vector2(13.0, 45.0)
	w.start_live_with(qb.id)
	var thrown: bool = w.throw(qb.id, Vector2(12.0, 50.0), main.T.PLAYER_PASS_POWER)
	assert(thrown)
	var saved_auto_next: bool = main.auto_next
	main.auto_next = false
	await create_timer(1.6 + fixture_delay).timeout
	main.auto_next = saved_auto_next

## Let the real client observe the host's crossing state after it has retreated.
func _record_retreated_keeper() -> void:
	main.series.start(1, 37.0)
	var world = main.world
	var qb = world.find_role(1, main.Athlete.Role.QB)
	world.start_live_with(qb.id)
	qb.position = Vector2(6.0, world.los_y + 2.0)
	world.step({}, 1.0 / world.Tick.HZ)
	qb.position.y = world.los_y - 3.0
	world.step({}, 1.0 / world.Tick.HZ)

## Give the real client the QB seat between another player's throw and catch.
func _record_pass_before_seat_replacement() -> void:
	main.series.start(1, 25.0)
	var world = main.world
	var qb = world.find_role(1, main.Athlete.Role.QB)
	var receiver = world.find_role(1, main.Athlete.Role.WR)
	var slot: int = main.roster.slot_of_athlete(qb.id)
	var replacement: int = main.roster.slots[slot]["owner"]
	var original := 99
	assert(replacement > 1 and replacement != original)
	main.roster.release(replacement)
	main.roster.claim(original, slot)
	world.event.emit("snap", {"qb": qb.id})
	world.event.emit("throw", {"by": qb.id})
	main.roster.release(original)
	main.roster.claim(replacement, slot)
	world.event.emit("catch", {"by": receiver.id})
	var defender = world.find_role(0, main.Athlete.Role.LB)
	receiver.position = Vector2(5.0, 45.0)
	defender.position = receiver.position
	world._fumble(receiver, defender)
	world.ball.position.z = 0.0
	world._step_loose(0.0)
	world.event.emit("out_of_bounds", {"carrier": defender.id, "spot": Vector2(0, 50), "team": 0})

## Replace the keeper after the snap, then leave the field for a 10-yard gain.
func _record_run_before_seat_replacement() -> void:
	main.series.start(1, 25.0)
	var world = main.world
	var qb = world.find_role(1, main.Athlete.Role.QB)
	var slot: int = main.roster.slot_of_athlete(qb.id)
	var replacement: int = main.roster.slots[slot]["owner"]
	var original := 99
	main.roster.release(replacement)
	main.roster.claim(original, slot)
	world.snap()
	while world.snap_in_flight():
		world.step({}, 1.0 / world.Tick.HZ)
	main.roster.release(original)
	main.roster.claim(replacement, slot)
	qb.position = Vector2(-0.5, 35.0)
	world.step({}, 1.0 / world.Tick.HZ)

## The current QB earns this carry even though the defense recovers.
func _record_fumbled_keeper() -> void:
	main.series.start(1, 25.0)
	var world = main.world
	var qb = world.find_role(1, main.Athlete.Role.QB)
	var defender = world.find_role(0, main.Athlete.Role.LB)
	world.snap()
	while world.snap_in_flight():
		world.step({}, 1.0 / world.Tick.HZ)
	qb.position = Vector2(5.0, world.los_y + 7.0)
	defender.position = qb.position
	world._fumble(qb, defender)
	world.ball.position.z = 0.0
	world._step_loose(0.0)
	defender.position.x = -0.5
	world.step({}, 1.0 / world.Tick.HZ)

## #695: once the whistle opens the vote, rate the joiner 1500 in this host's ranked records (we
## have none: Ranked.START) and vote Shuffle with F (the client's Shuffle passes it). Then print
## both humans' teams before and after: the draft puts the higher rating on team 0, so the two
## swap sides. net_test.sh asserts the line; the seats must agree across roster, net and main.
func _rematch_step() -> void:
	if not voted_rematch and main.rematch.tally != null:
		voted_rematch = true
		host_team = main.world.get_athlete(main.my_id).team
		var rk := Ranked.new()
		rk.load_file(main.ranked_path)
		for peer in main.net.peer_athlete:
			peer_teams[peer] = main.world.get_athlete(main.net.peer_athlete[peer]).team
			rk.get_player(Ranked.id_key(main.peer_installs[peer]))["rating"] = 1500.0
		rk.save(main.ranked_path)
		var ev := InputEventKey.new()
		ev.keycode = KEY_F
		ev.pressed = true
		main.rematch._unhandled_key_input(ev)
	if voted_rematch and not checked_rematch and main.series.score == [0, 0]:
		checked_rematch = true
		var teams := []
		var synced: bool = main.roster.athlete_of(main.LOCAL_PLAYER) == main.my_id and main.controlled_id == main.my_id
		for peer in peer_teams:
			synced = synced and main.roster.athlete_of(peer) == main.net.peer_athlete[peer]
			teams.append("peer team %d -> %d" % [peer_teams[peer], main.world.get_athlete(main.net.peer_athlete[peer]).team])
		print("NET host rematch shuffled by rating: host team %d -> %d, %s%s" % [host_team, main.world.get_athlete(main.my_id).team,
			", ".join(teams), "" if synced else " (SEATS OUT OF SYNC: roster vs net %s)" % main.net.peer_athlete])

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	main._unhandled_key_input(event)
