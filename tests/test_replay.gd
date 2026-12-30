extends "res://tests/test_case.gd"

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Replay := preload("res://src/sim/replay.gd")
const FallTrack := preload("res://src/sim/fall_track.gd")
const AI := preload("res://src/sim/ai.gd")
const PlayerNode := preload("res://src/game/player.gd")
const ReplayBits := preload("res://src/game/replay_bits.gd")
const FieldMarkers := preload("res://src/game/components/field_markers.gd")
const Ball := preload("res://src/sim/ball.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := Tick.DT

func _rec() -> Array:
	var w := World.new()
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.start(0, 25.0)
	var r := Replay.new()
	r.attach(w)
	return [w, m, r]

func test_replay_field_line_uses_only_the_current_recorded_play() -> void:
	var s := _rec()
	var r: Replay = s[2]
	for i in 18: r.capture(s[0])
	r.plays = [{"start": 1, "end": 4, "los": 35.0}, {"start": 6, "end": 8}]
	r.time = 0.0
	assert_eq(FieldMarkers.recorded_los(r), INF, "before the recorded snap there is no line")
	r.time = 2.0
	assert_eq(FieldMarkers.recorded_los(r), 35.0, "the visible line uses the recording")
	r.time = 5.0
	assert_eq(FieldMarkers.recorded_los(r), INF, "the line disappears between plays")
	r.time = 7.0
	assert_eq(FieldMarkers.recorded_los(r), INF, "a legacy play without a line does not invent one")

func test_replay_evasion_records_both_spin_sides_and_dash() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var qb := w.find_role(0, 0)
	w.start_live_with(qb.id)
	for side in [-1, 1, 0]:
		qb.move_charge = 1.0
		var start := r.frames.size()
		assert_true(w.spin(qb.id, side) if side != 0 else w.evade(qb.id, false, qb.facing), "start the move")
		for i in 10:
			w.step({}, DT)
			r.capture(w)
		r.time = float(start + 2)
		var pose: Vector2 = r.sample().get("evasions", {}).get(qb.id, Vector2.ZERO)
		assert_eq(signf(pose.x), float(side), "the replay knows the spin side")
		assert_true(absf(pose.x) > 0.0 if side != 0 else pose.y > 0.0, "active move time was recorded")
		r.paused = true
		r.speed = 0.5
		r.advance(0.1)
		assert_eq(r.sample().get("evasions", {}).get(qb.id, Vector2.ZERO), pose, "a pause holds the pose")
		r.paused = false
		r.advance(1.0 / Replay.FPS)
		var stepped: Vector2 = r.sample().get("evasions", {}).get(qb.id, Vector2.ZERO)
		assert_near(stepped.length(), pose.length() - 0.5 / Replay.FPS, 0.001, "half-speed playback advances half a frame")
		qb.move_t = 0.0   # simulate a move interrupted before the next sample
		for i in 2: r.capture(w)
		r.time = float(r.frames.size() - 1)
		assert_true(r.sample().get("evasions", {}).is_empty(), "a stopped move releases the pose")

	var path := "user://test_replay_evasion.replay"
	assert_true(r.save(path), "the captured move data saves")
	var loaded := Replay.new()
	assert_true(loaded.load_file(path), "the captured move data loads")
	loaded.time = 2.0
	assert_true(loaded.sample().get("evasions", {}).get(qb.id, Vector2.ZERO).x < 0.0, "the saved spin still turns left")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_older_replay_has_no_evasion_pose() -> void:
	var path := "user://test_replay_v7_evasion.replay"
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 7, "frames": [PackedFloat32Array([0, 1, 2, 3, 5, 6, 0])]})
	f.close()
	var r := Replay.new()
	r.evasions[0] = {0: Vector2(-0.2, 0.0)}
	assert_true(r.load_file(path), "v7 still opens")
	assert_true(r.sample().get("evasions", {}).is_empty(), "older files stand or run with no recorded move")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_relayed_snap_and_ruling_bracket_client_samples() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var at := Vector2(10.0, w.los_y + 12.0)
	_play(w, r, 4)
	r.record_event("snap", {"qb": 1})
	w.phase = World.Phase.LIVE
	w.ball.position = Vector3(at.x, at.y, 1.0)
	for i in 14:
		r.capture(w)
	r.record_event("out_of_bounds", {"spot": at, "team": w.offense_team})

	assert_eq(r.plays.size(), 1, "host snap created a local play bracket")
	assert_eq(r.last_play()["start"], 2, "play starts after the presnap samples")
	assert_eq(r.last_play()["end"], 9, "host ruling closed the bracket")
	assert_true(r.last_play()["summary"].ends_with("out of bounds"), "host ruling is shown in the replay")
	assert_true(r.clip_play(0), "relayed play opens")
	assert_eq(r.sample()["phase"], World.Phase.LIVE)
	assert_eq(r.sample()["ball"], Vector3(at.x, at.y, 1.0))

## #376: a short rewind snaps away from the live get-up run; later samples still interpolate.
func test_replay_placement_releases_live_chase() -> void:
	var view := PlayerNode.new()
	view.place(Vector3(0, 0, -20.0), 0.0)
	view.chase_sim = true
	view.place(Vector3(0, 0, -20.5), 0.0)
	var recorded := Vector3(0, 0, -20.25)
	view.place_replay(recorded, Replay.F_GROUNDED)
	view.interpolate(0.0)
	assert_eq(view.position, recorded, "the first replay frame starts on the recording")
	assert_eq(view.replay_flags, Replay.F_GROUNDED, "the recording also provides the animation")
	assert_true(not view.chase_sim, "the live view stops jogging back to the sim spot")
	view.place_replay(Vector3(0, 0, -21.25), 0)
	view.interpolate(0.5)
	assert_eq(view.position, Vector3(0, 0, -20.75), "later replay samples interpolate normally")
	view.free()

func test_scoreboard_samples_step_with_the_frame_and_survive_a_round_trip() -> void:
	var s := _rec()
	var w: World = s[0]
	var m: Match = s[1]
	var r: Replay = s[2]
	m.score = [3, 7]
	m.downs.apply({"type": "tackle", "spot": 29.0})
	for i in 2 * Replay.FRAME_EVERY:
		r.capture(w, PackedInt32Array(), m)
	assert_eq(r.scoreboard.samples.size(), 1, "identical recorded frames share a single scorebug sample")
	var first := r.scoreboard.at(0)
	m.start(1, 94.0)
	m.score = [3, 13]
	for i in Replay.FRAME_EVERY:
		r.capture(w, PackedInt32Array(), m)
	var next := r.scoreboard.at(2.0)
	assert_eq(first[Replay.Scoreboard.Column.DOWN], 2.0)
	assert_eq(first[Replay.Scoreboard.Column.AWAY], 7.0)
	assert_eq(first[Replay.Scoreboard.Column.POSSESSION], 0.0)
	assert_eq(first[Replay.Scoreboard.Column.FIRST_DOWN] - first[Replay.Scoreboard.Column.LOS], 6.0)
	assert_eq(next[Replay.Scoreboard.Column.POSSESSION], 1.0)
	assert_eq(next[Replay.Scoreboard.Column.AWAY], 13.0)
	assert_eq(next[Replay.Scoreboard.Column.FIRST_DOWN], next[Replay.Scoreboard.Column.GOAL], "the line to gain is now the goal line")
	assert_eq(r.scoreboard.at(1.99), first, "a fractional time before the change uses the earlier state")

	var path := "user://test_replay_scoreboard.replay"
	assert_true(r.save(path))
	var loaded := Replay.new()
	assert_true(loaded.load_file(path))
	assert_eq(loaded.scoreboard.at(2), next)
	assert_eq(loaded.scoreboard.at(0), first, "rewinding after load returns the earlier scorebug")
	_write_stamped(path, 7)
	assert_true(loaded.load_file(path))
	assert_true(loaded.scoreboard.at(0).is_empty(), "loading a prior clip discards the earlier clip's scoreboard")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_scoreboard_drops_a_malformed_optional_timeline() -> void:
	var board := Replay.Scoreboard.new()
	board.load_samples([PackedFloat64Array([0.0])], 1)
	assert_true(board.at(0).is_empty())
	var invalid := PackedFloat64Array()
	invalid.resize(Replay.Scoreboard.Column.COUNT)
	invalid[0] = 1.0
	board.load_samples([invalid], 1)
	assert_true(board.at(0).is_empty(), "a row outside the recording is ignored")

func test_capture_rate_and_contents() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	for i in 60:
		w.step({}, DT)
		r.capture(w)
	assert_eq(r.frames.size(), 30, "30 Hz from 60 Hz")
	var smp := r.sample()
	assert_true((smp["pos"][3] as Vector2).distance_to(w.athletes[3].position) < 0.01, "first frame matches")
	assert_eq(r.athlete_count(), 14)

## #374 / #198: frames record the engaged, catch-reach and fair-catch bits the replay view animates.
func _flags(r: Replay, i: int, frame := -1) -> int:
	r.time = float(r.frames.size() - 1 if frame < 0 else frame)
	return int(r.sample()["flags"][i])

func test_capture_records_block_catch_and_fair_catch_bits() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var push: int = w.athletes.find(w.athletes.filter(func(a): return a.role == 7).back())   # an OL on a DL
	w.athletes[push].engaged_with = w.athletes.filter(func(a): return a.role == 8)[0].id
	w.phase = World.Phase.LIVE
	w.fair_catch_id = w.athletes[9].id
	var wr: int = w.athletes.find(w.athletes.filter(func(a): return a.role == 2)[0])   # a WR catches
	var ol: int = w.athletes.find(w.athletes.filter(func(a): return a.role == 7)[0])   # an OL never reaches
	var lb: int = w.athletes.find(w.athletes.filter(func(a): return a.role == 4)[0])
	w.athletes[lb].engaged_with = w.athletes[8].id
	w.athletes[lb].velocity = Vector2(0.0, 9.0)   # an engaged pair running together: no push (#372)
	var at: Vector2 = w.athletes[wr].position
	w.athletes[ol].position = at + Vector2(1.0, 0.0)
	w.ball.state = Ball.State.IN_FLIGHT
	w.ball.position = Vector3(at.x, at.y + 3.0, 2.0)
	w.ball.velocity = Vector3(0.0, -15.0, -2.0)
	var bits := ReplayBits.of(w)
	for i in 2:
		r.capture(w, bits)
	assert_eq(bits.size(), w.athletes.size())
	assert_true(_flags(r, push) & Replay.F_PUSH != 0, "engaged blocker gets the push bit")
	assert_eq(_flags(r, 0) & Replay.F_PUSH, 0, "unengaged athlete has no push bit")
	assert_eq(_flags(r, lb) & Replay.F_PUSH, 0, "engaged at sprint pace: no push bit")
	assert_true(_flags(r, 9) & Replay.F_FAIR_CATCH != 0, "fair-catch signaler gets the signal bit")
	assert_eq(_flags(r, push) & Replay.F_FAIR_CATCH, 0, "only the signaler")
	assert_true(_flags(r, wr) & Replay.F_CATCH != 0, "receiver under the pass gets the reach bit")
	assert_eq(_flags(r, ol) & Replay.F_CATCH, 0, "a lineman never reaches")
	w.athletes[wr].engaged_with = w.athletes[ol].id
	w.athletes[wr].velocity = Vector2(0.0, 9.0)   # too fast to push, so only the engaged gate stops the reach
	assert_eq(ReplayBits.of(w)[wr], 0, "an engaged receiver doesn't reach")
	w.athletes[wr].engaged_with = -1
	# As live (#360): a diver reaches, a diver on a kick doesn't, an athlete on the turf doesn't.
	w.athletes[wr].dive_t = 0.2
	assert_true(ReplayBits.of(w)[wr] & Replay.F_CATCH != 0, "a diving receiver reaches")
	w.kicked = true
	assert_eq(ReplayBits.of(w)[wr], 0, "diving at a kick: no reach")
	w.kicked = false
	w.athletes[wr].dive_t = 0.0
	w.athletes[wr].recover_t = 0.5
	assert_eq(ReplayBits.of(w)[wr], 0, "lying on the turf: no reach")
	w.athletes[wr].recover_t = 0.0
	w.ball.state = Ball.State.HELD
	assert_eq(Array(ReplayBits.of(w)).count(Replay.F_CATCH), 0, "nothing in the air: no catch bits")
	for a in w.athletes:
		a.engaged_with = -1
	assert_eq(ReplayBits.of(w).size(), 0, "nobody pushing or reaching: no allocation")
	w.phase = World.Phase.DEAD
	for i in 2:
		r.capture(w)
	assert_eq(_flags(r, 9) & Replay.F_FAIR_CATCH, 0, "the signal shows only while the ball is live")

## Files from before #374 (v2) carry only the dive / lying bits; they load and replay with the new bits off.
func test_v2_file_loads_with_new_bits_off() -> void:
	var path := "user://test_replay_v2.replay"
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 2, "meta": {}, "plays": [{"start": 0, "end": 1, "label": "old"}],
		"frames": [PackedFloat32Array([1, 0, 0, 0, 5.0, 6.0, 2.0]), PackedFloat32Array([1, 0, 0, 0, 7.0, 6.0, 1.0])]})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(path))
	assert_eq(_flags(r, 0, 0), Replay.F_GROUNDED)
	assert_eq(_flags(r, 0, 1), Replay.F_DIVING)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## #557: frames record who has the ball, a passer's two-hand hold and the flight direction, so
## playback seats the ball in the carrier's hand. The phase still reads back unchanged.
func test_capture_records_the_ball_holder_and_flight() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var qb := w.find_role(w.offense_team, 0)
	var rb := w.find_role(w.offense_team, 3)
	w.phase = World.Phase.LIVE
	w.ball.hold(qb.id)
	qb.position = Vector2(10.0, w.los_y - 5.0)
	w.ball.position = Vector3(10.0, w.los_y - 5.0, 1.0)
	for i in 2: r.capture(w)
	w.ball.hold(rb.id)
	for i in 2: r.capture(w)
	w.ball.state = Ball.State.IN_FLIGHT
	w.ball.holder_id = -1
	for step in 2:
		w.ball.position = Vector3(10.0 + step, w.los_y, 2.0)
		for i in 2: r.capture(w)
	w.ball.state = Ball.State.DEAD
	w.ball.position = Vector3(30.0, w.los_y, 0.0)
	w.phase = World.Phase.DEAD
	for i in 2: r.capture(w)

	r.time = 0.5
	assert_eq([r.ball_state()["state"], r.ball_state()["holder_id"], r.ball_state()["two_hand"]],
		[Ball.State.HELD, qb.id, true], "a passer holds it in both hands")
	assert_eq(r.sample()["phase"], World.Phase.LIVE, "the ball bits leave the phase alone")
	r.time = 1.0
	assert_eq([r.ball_state()["state"], r.ball_state()["holder_id"], r.ball_state()["two_hand"]],
		[Ball.State.HELD, rb.id, false], "a runner tucks it")
	for t in [2.5, 3.5]:   # the second is between the last flight frame and the dead ball
		r.time = t
		assert_eq([r.ball_state()["state"], r.ball_state()["holder_id"]], [Ball.State.IN_FLIGHT, -1])
		assert_eq(r.ball_state()["velocity"], Vector3(Replay.FPS, 0.0, 0.0), "flight direction at frame %.1f" % t)
	assert_eq(r.flight_trail(22).size(), 4, "the trail goes back to the launch")
	r.time = 2.0
	assert_eq(r.flight_trail(22), [Vector3(10.0, w.los_y, 2.0)], "and is shorter after a step back")
	r.time = 4.0
	assert_eq(r.flight_trail(3).size(), 2, "after the flight it runs out, oldest first")
	assert_eq([r.ball_state()["state"], r.sample()["phase"]], [Ball.State.DEAD, World.Phase.DEAD])
	r.speed = 0.5
	assert_near(r.play_delta(0.1), 0.05)
	r.paused = true
	assert_eq(r.play_delta(0.1), 0.0, "nothing moves on while paused")

## Files from before v5 hold only the phase there: no holder, and the ball flies free as it did.
func test_v4_file_loads_without_a_ball_holder() -> void:
	var path := "user://test_replay_v4.replay"
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 4, "meta": {}, "plays": [],
		"frames": [PackedFloat32Array([2, 1, 2, 3, 5.0, 6.0, 0.0]), PackedFloat32Array([2, 1, 2, 3, 5.0, 6.0, 0.0])]})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(path))
	assert_eq([r.ball_state()["state"], r.ball_state()["holder_id"], r.ball_state()["two_hand"]], [-1, -1, false])
	assert_eq(r.sample()["phase"], World.Phase.DEAD)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_kickoff_tee_round_trips_and_follows_the_replay() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	w.setup_kickoff(20.0)
	var spot := w.kicker().position
	for i in 2: r.capture(w)
	assert_true(w.snap(), "the kickoff launches")
	for i in 2: r.capture(w)
	w.setup_formation(40.0)
	for i in 2: r.capture(w)

	var path := "user://test_replay_tee.replay"
	assert_true(r.save(path), "save the kickoff before, during, and after the kick")
	var replay := Replay.new()
	assert_true(replay.load_file(path), "load the saved kickoff")
	assert_true(replay.clip_play(0), "open the kickoff as an instant clip")
	var flight := replay.ball_state()
	assert_eq(flight["state"], Ball.State.IN_FLIGHT, "the instant clip starts during flight")
	assert_eq(flight.get("kickoff_spot", Vector2.INF), spot, "the empty tee stays at the kick's origin")
	assert_true(not flight.get("on_tee", false), "the ball has left the tee")
	replay.time = 2.0
	assert_eq(replay.ball_state().get("kickoff_spot", Vector2.INF), Vector2.INF, "scrimmage has no tee")
	replay.time = 0.0
	assert_true(replay.ball_state().get("on_tee", false), "seeking back returns the ball to the tee")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_older_replay_kickoff_has_no_tee_metadata() -> void:
	var path := "user://test_replay_v7_tee.replay"
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	var bits := (Ball.State.HELD + 1) << Replay.BALL_STATE_SHIFT | 1 << Replay.HOLDER_SHIFT
	f.store_var({"version": 7, "plays": [{"start": 1, "kick": "kickoff"}],
		"frames": [PackedFloat32Array([bits, 1, 2, 3, 5, 6, 0])]})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(path), "v7 still loads")
	assert_eq(r.ball_state()["holder_id"], 0, "the old hold still plays back")
	assert_true(not r.ball_state().get("on_tee", false), "an old recording has no tee bit")
	assert_eq(r.ball_state().get("kickoff_spot", Vector2.INF), Vector2.INF, "and no recorded tee spot")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## #558: a throw is recorded with its thrower and direction, on the first frame without the ball
## in his hands. It follows the playback time and survives saving. Older files have none.
func test_throws_are_recorded_and_follow_the_replay_clock() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var qb := w.find_role(w.offense_team, 0)
	for i in 3: r.capture(w)   # the throw comes between two recorded frames
	w.phase = World.Phase.LIVE
	w.event.emit("snap", {"qb": qb.id})
	w.ball.hold(qb.id)
	for i in 4: r.capture(w)
	assert_true(w.throw(qb.id, qb.position + Vector2(3.0, 20.0), 0.6), "the QB throws")
	for i in 80: r.capture(w)
	assert_eq(r.moves.size(), 1)
	r.time = 2.5
	assert_eq(r.ball_state()["state"], Ball.State.HELD)
	assert_eq(r.active_moves(), {}, "not thrown yet")
	r.time = 3.0
	assert_eq(r.ball_state()["state"], Ball.State.IN_FLIGHT, "the throw starts as the ball leaves his hands")
	assert_near(r.active_moves()[qb.id]["t"], 0.0)
	r.time = 9.0
	var move: Dictionary = r.sample()["moves"][qb.id]
	assert_eq(move["name"], "throw")
	assert_near(move["t"], 6.0 / Replay.FPS)
	assert_true(absf(move["dir"].angle_to(Vector2(3.0, 20.0))) < 0.02, "toward the target: %s" % move["dir"])
	r.time = 3.0 + Replay.FPS * Replay.MOVE_WINDOW
	assert_eq(r.active_moves(), {}, "over")

	var path := "user://test_replay_moves.replay"
	assert_true(r.save(path))
	var r2 := Replay.new()
	assert_true(r2.load_file(path))
	assert_eq(r2.moves, r.moves)
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 5, "meta": {}, "plays": [], "frames": r.frames})
	f.close()
	assert_true(r2.load_file(path))
	r2.time = 9.0   # mid-throw, in a file from before moves
	assert_eq(r2.sample()["moves"], {}, "a v5 file has no throws")
	assert_eq(r2.sample()["jump"][0], 0.0, "and no jump")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

## #380: frames record the jump's time left. sample() hands it to the replay views, smooth between
## frames. The other flags are unaffected, including a stumble's.
func test_capture_records_the_jump() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var wr := w.find_role(w.offense_team, 2)
	w.phase = World.Phase.LIVE
	assert_true(w.jump(wr.id), "the receiver jumps")
	for i in 18:   # to the peak
		w.step({}, DT)
		r.capture(w)
	var flags := _flags(r, wr.id)
	assert_near(Replay.jump_left_of(flags), wr.jump_t, 0.5 / Tick.HZ + 0.001, "time left at the peak")
	assert_eq(flags & ((1 << Replay.F_JUMP_SHIFT) - 1), 0, "the jump bits leave the others alone")
	assert_eq(Replay.jump_left_of(_flags(r, w.find_role(1, 5).id)), 0.0, "a standing athlete records no jump")
	var at: int = r.frames.size() - 3
	var seen := []
	for t in [at, at + 0.5, at + 1]:
		r.time = t
		seen.append(r.sample()["jump"][wr.id])
	assert_true(seen[0] > seen[2] and seen[2] > 0.0, "in the air across both frames")
	assert_near(seen[1], (seen[0] + seen[2]) / 2.0, 0.0005, "smooth between frames")
	for i in 30:
		w.step({}, DT)
		r.capture(w)
	r.time = float(r.frames.size() - 1)
	assert_eq(r.sample()["jump"][wr.id], 0.0, "landed")
	assert_eq(r.sample()["landed"][wr.id].x, INF, "a while ago")
	var down := 0   # the first frame back on the ground
	for f in range(1, r.frames.size()):
		if Replay.jump_left_of(_flags(r, wr.id, f - 1)) > 0.0 and Replay.jump_left_of(_flags(r, wr.id, f)) == 0.0:
			down = f
	r.time = down + 3.0
	assert_near(r.sample()["landed"][wr.id].x, 3.0 / Replay.FPS, 0.001, "time since the landing, on the replay clock")
	r.time = down - 1.0
	assert_eq(r.sample()["landed"][wr.id].x, INF, "not landed while in the air, whatever was shown before")
	var o: int = Replay.HEADER + wr.id * Replay.PER_ATHLETE
	var fr: PackedFloat32Array = r.frames[down]
	fr[o + 1] += 6.0 / Replay.FPS
	r.frames[down] = fr
	r.time = down + 1.0
	r.speed = 0.25
	assert_near(r.sample()["landed"][wr.id].y, 6.0 + wr.speed(), 0.5, "the recorded speed, whatever the playback speed")
	assert_true(roundi(T.JUMP_TIME * Tick.HZ) <= Replay.F_JUMP_MAX, "a whole jump fits its bits")
	var all := Replay.stumble_bits(3, 1.0) | Replay.F_JUMP_MAX << Replay.F_JUMP_SHIFT | 15 << 13 | 31
	assert_eq(int(PackedFloat32Array([float(all)])[0]), all, "every flag bit survives the frame's float32")

## #562: speeds, and how long he has been diving or down, come from the frames. Neither the
## playback speed nor a pause or seek changes them.
func test_sample_reads_speed_and_time_down_from_the_frames() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var a = w.athletes[2]
	var b = w.athletes[3]
	for t in 60:
		a.position = Vector2(10.0, 20.0 + 9.0 * t / Tick.HZ)
		if t >= 58:
			b.position += Vector2(20.0, 0.0)   # moved to a new spot
		a.dive_t = 0.1 if t >= 20 and t < 30 else 0.0
		a.recover_t = 0.5 if t >= 30 else 0.0
		b.recover_t = 0.5 if t >= 40 else 0.0   # knocked down, no dive
		r.capture(w)
	r.speed = 0.25
	r.time = 4.5
	assert_near(r.sample()["vel"][a.id].y, 9.0, 0.01, "the recorded speed, at any playback speed")
	assert_eq(r.sample()["down"][a.id], Vector2.ZERO, "on his feet")
	r.time = 29.0
	assert_near(r.sample()["vel"][a.id].y, 9.0, 0.01, "and on the last frame")
	assert_eq(r.sample()["vel"][b.id], Vector2.ZERO, "a move to a new spot isn't a run")
	r.time = 12.0
	var dive: Vector2 = r.sample()["down"][a.id]
	assert_near(dive.x, 2.0 / Replay.FPS, 0.001, "diving since frame 10")
	assert_eq(dive.y, 1.0)
	r.time = 28.0   # straight from the dive to late on the turf
	var down: Vector2 = r.sample()["down"][a.id]
	assert_near(down.x, 13.0 / Replay.FPS, 0.001, "time down since frame 15, with nothing played in between")
	assert_eq(down.y, 1.0, "after a dive")
	assert_eq(r.sample()["down"][b.id].y, 0.0, "a knockdown isn't a dive")

func test_view_rate_follows_the_replay_clock() -> void:
	var r := Replay.new()
	for i in 60:
		r.frames.append(PackedFloat32Array([1, 0, 0, 0]))
	r.play_range(0, 59, 0.5)
	r.view_rate(0.02)
	r.advance(0.02)
	assert_near(r.view_rate(0.02), 0.5, 0.001, "the playback speed")
	r.slowmo_from = 0.0
	assert_near(r.view_rate(0.02), 0.5 * Replay.SLOWMO_SPEED, 0.001, "and slow motion")
	r.paused = true
	assert_eq(r.view_rate(0.02), 0.0, "paused: nothing runs")
	r.time = 10.0
	assert_eq(r.view_rate(0.02), 0.0, "a longer seek doesn't run the clips")
	r.step_frames(1)
	assert_near(r.view_rate(0.02), 1.0 / Replay.FPS / 0.02, 0.001, "a frame step runs them by one frame")
	assert_eq(r.view_rate(0.02), 0.0, "once")
	r.step_frames(-1)
	assert_near(r.view_rate(0.02), -1.0 / Replay.FPS / 0.02, 0.001, "and back")
	r.paused = false
	r.time = 59.0
	assert_eq(r.view_rate(0.02), 0.0, "stopped at the end")

## #382: a file stamped above Replay.VERSION came from a newer build whose layout this one may
## misread, so it's refused with a reason and the loaded replay stays as it was. The current
## version, older ones and unstamped (pre-version) files still load.
func _write_stamped(path: String, version) -> void:
	var d := {"meta": {"size": 7}, "plays": [{"start": 0, "end": 1, "label": "old"}],
		"frames": [PackedFloat32Array([1, 0, 0, 0, 5.0, 6.0, 2.0]), PackedFloat32Array([1, 0, 0, 0, 7.0, 6.0, 1.0])]}
	if version != null:
		d["version"] = version
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var(d)
	f.close()

func test_newer_version_refused_with_reason() -> void:
	var path := "user://test_replay_newer.replay"
	_write_stamped(path, Replay.VERSION + 1)
	var r := Replay.new()
	r.frames = [PackedFloat32Array([0, 0, 0, 0])]
	assert_true(not r.load_file(path), "a newer build's file is refused")
	assert_true(r.load_error.contains("newer version") and r.load_error.contains("v%d" % (Replay.VERSION + 1))
		and r.load_error.contains("v%d" % Replay.VERSION), "reason names both versions: %s" % r.load_error)
	assert_eq(r.frames.size(), 1, "the refused file didn't replace what was loaded")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_current_older_and_unstamped_versions_load() -> void:
	var path := "user://test_replay_versions.replay"
	for v in [Replay.VERSION, 1, null]:
		_write_stamped(path, v)
		var r := Replay.new()
		r.load_error = "stale"
		assert_true(r.load_file(path), "version %s loads" % str(v))
		assert_eq(r.load_error, "", "no reason after a good load (version %s)" % str(v))
		assert_eq(r.frames.size(), 2)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_save_stamps_current_version_and_round_trips() -> void:
	var path := "user://test_replay_stamp.replay"
	var r := Replay.new()
	r.frames = [PackedFloat32Array([1, 0, 0, 0, 5.0, 6.0, 2.0])]
	r.meta = {"size": 7}
	assert_true(r.save(path))
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	assert_eq(f.get_var(false)["version"], Replay.VERSION, "save stamps Replay.VERSION")
	f.close()
	var r2 := Replay.new()
	assert_true(r2.load_file(path))
	assert_eq(r2.frames, r.frames)
	assert_eq(r2.meta, r.meta)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_unreadable_files_give_a_reason() -> void:
	var r := Replay.new()
	assert_true(not r.load_file("user://test_replay_missing.replay"))
	assert_true(r.load_error.contains("test_replay_missing.replay"), r.load_error)
	var path := "user://test_replay_bad_version.replay"
	_write_stamped(path, "five")
	assert_true(not r.load_file(path), "a non-integer version is not a replay")
	assert_true(r.load_error.contains("isn't a Crater Bowl replay"), r.load_error)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

func test_plays_bracketed() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	for i in 10: w.step({}, DT); r.capture(w)
	w.snap()
	for i in 40: w.step({}, DT); r.capture(w)
	w.event.emit("incomplete", {})
	for i in 10: w.step({}, DT); r.capture(w)
	assert_eq(r.plays.size(), 1)
	var p: Dictionary = r.plays[0]
	assert_eq(p["start"], 5)
	assert_eq(p["whistle"], 25)
	assert_eq(p["end"], 29, "its clip runs on to the last frame recorded since (#561)")
	assert_true(p["label"].ends_with("incomplete"))
	assert_eq(r.last_play(), p)

func test_player_interpolation_seek_speed() -> void:
	var r := Replay.new()
	for i in 10:
		r.frames.append(PackedFloat32Array([1, 0, 0, 0, float(i) * 2.0, 0.0, 0.0]))
	r.plays = [{"start": 0, "end": 4, "label": "a"}, {"start": 5, "end": 9, "label": "b"}]
	r.time = 2.5
	assert_near((r.sample()["pos"][0] as Vector2).x, 5.0, 0.001, "halfway between frames 2 and 3")
	r.seek_play(1)
	assert_near(r.time, 5.0)
	assert_eq(r.current_play(), 1)
	r.play_range(0, 4, 0.5)
	r.advance(2.0 / Replay.FPS)   # 2 frames of wall time at 0.5x = 1 frame
	assert_near(r.time, 1.0, 0.001, "speed scales")
	r.advance(10.0)
	assert_near(r.time, 4.0, 0.001, "clamped at clip end")
	assert_true(r.ended())

func test_save_load_and_size() -> void:
	var s := _rec()
	var w: World = s[0]
	var m: Match = s[1]
	var r: Replay = s[2]
	var ai := AI.new()
	var dead_t := 0.0
	for i in int(120.0 / DT):
		m.tick(DT)
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), DT)
		r.capture(w)
		if w.phase == World.Phase.DEAD:
			dead_t += DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
	r.meta = {"size": 7}
	for p in r.plays:   # as if every play ended in a long fall (75 samples) that doesn't compress at all
		r.falls.append({"id": 1, "at": PackedInt32Array(range(75)), "data": Crypto.new().generate_random_bytes(75 * FallTrack.STRIDE)})
	var path := "user://test_replay.replay"
	assert_true(r.save(path))
	var bytes := FileAccess.get_file_as_bytes(path).size()
	assert_true(bytes < 1_000_000, "2-min match < 1 MB (%d bytes)" % bytes)
	var r2 := Replay.new()
	assert_true(r2.load_file(path))
	assert_eq(r2.frames.size(), r.frames.size())
	assert_eq(r2.plays.size(), r.plays.size())
	assert_true(r2.plays.size() >= 5, "plays recorded (%d)" % r2.plays.size())
	assert_eq(r2.frames[100], r.frames[100])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("    replay: %d frames, %d plays, %d bytes" % [r.frames.size(), r.plays.size(), bytes])

# --- B04a: play summaries, highlights, clip controls ---
func _play(w: World, r: Replay, frames: int) -> void:
	for i in frames:
		w.step({}, DT)
		r.capture(w)

func test_play_summary_yards_and_context() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	r.context = "Q1 2:00, 1st & 10 at OWN 25"
	_play(w, r, 4)
	var los := w.los_y
	w.snap()
	_play(w, r, 20)
	w.event.emit("tackle", {"carrier": 99, "team": w.offense_team, "spot": Vector2(20, los + 6.4)})
	var p: Dictionary = r.plays[0]
	assert_near(p["yards"], 6.4, 0.01)
	assert_eq(p["summary"], "run for 6 yd")
	assert_true(not (p["highlight"]), "short run is not a highlight")
	assert_eq(p["label"], "Play 1 (Q1 2:00, 1st & 10 at OWN 25): run for 6 yd")

func test_highlight_tags() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var los := w.los_y
	# 1: long pass gain
	w.snap(); _play(w, r, 10)
	w.event.emit("throw", {"by": 1}); _play(w, r, 10)
	w.event.emit("tackle", {"carrier": 5, "team": w.offense_team, "spot": Vector2(20, los + 31.0)})
	# 2: touchdown
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("touchdown", {"carrier": 5, "team": w.offense_team, "spot": Vector2(20, w.field.goal_line_b() + 3.0)})
	# 3: interception
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("throw", {"by": 1}); w.event.emit("interception", {"by": 9, "team": 1 - w.offense_team})
	_play(w, r, 10)
	w.event.emit("tackle", {"carrier": 9, "team": 1 - w.offense_team, "spot": Vector2(20, los + 10.0)})
	# 4: sack (QB tackled behind the line, no throw)
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	var qb: int = 1
	w.event.emit("tackle", {"carrier": qb, "team": w.offense_team, "spot": Vector2(20, los - 7.0), "sack": true})   # the sim's flag (#911)
	# 5: incomplete
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("incomplete", {})
	assert_eq(r.plays.size(), 5)
	assert_eq(r.plays[0]["summary"], "pass for 31 yd")
	assert_true(r.plays[0]["highlight"], "20+ yd play is a highlight")
	assert_true(r.plays[1]["summary"].begins_with("TOUCHDOWN"), r.plays[1]["summary"])
	assert_near(r.plays[1]["yards"], w.field.goal_line_b() - los, 0.01, "TD yards stop at the goal line")
	assert_true(r.plays[2]["summary"].begins_with("INTERCEPTION"), r.plays[2]["summary"])
	assert_eq(r.plays[3]["summary"], "SACK: loss of 7")
	assert_true(not (r.plays[4]["highlight"]))
	assert_true(r.plays[4]["label"].ends_with("incomplete"))
	assert_eq(r.highlights(), [0, 1, 2, 3])
	r.time = float(r.plays[1]["start"])
	assert_eq(r.next_highlight(), 2, "next highlight after the current play")
	r.time = float(r.plays[4]["start"])
	assert_eq(r.next_highlight(), 0, "wraps")

func _synthetic() -> Replay:
	var r := Replay.new()
	for i in 200:
		r.frames.append(PackedFloat32Array([1, 0, 0, 0, float(i), 0.0, 0.0]))
	r.plays = [{"start": 0, "end": 90, "label": "a", "highlight": true},
		{"start": 100, "end": 140, "label": "b"}, {"start": 150, "end": 199, "label": "c", "highlight": true}]
	return r

## #564: a fielded kick's return isn't a turnover, but losing the ball on one is.
func test_real_turnovers_keep_their_labels() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var los := w.los_y
	# a kick return that loses the ball back is still a turnover (#564)
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("kick", {"by": 1, "kind": "kickoff"})
	w.event.emit("kick_catch", {"by": 9, "team": 1 - w.offense_team, "at": Vector2(20, 90)})
	w.event.emit("recovery", {"by": 1, "team": w.offense_team, "turnover": true})
	w.event.emit("tackle", {"carrier": 1, "team": w.offense_team, "spot": Vector2(20, 70)})
	assert_eq(r.plays[0]["summary"], "FUMBLE LOST: change of possession")
	assert_true(r.plays[0]["highlight"])
	# losing the ball with no kick fielded is still a turnover
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("tackle", {"carrier": 9, "team": 1 - w.offense_team, "spot": Vector2(20, los)})
	assert_eq(r.plays[1]["summary"], "TURNOVER: change of possession")
	assert_true(r.plays[1]["highlight"])

## #564: return yards count from the goal line at most, a return can lose yards, and a tackled
## kicker (the snap's qb) isn't sacked.
func test_kick_play_yards_and_no_sack() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var goal := w.field.goal_line_b()
	for ret in [[goal + 1.0, goal - 10.0, "kickoff return for 10 yd"], [60.0, 60.0, "kickoff return for no gain"],
			[60.0, 63.0, "kickoff return for a loss of 3"]]:
		w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
		w.event.emit("kick", {"by": 1, "kind": "kickoff"})
		w.event.emit("kick_catch", {"by": 9, "team": 1 - w.offense_team, "at": Vector2(20, ret[0])})
		w.event.emit("tackle", {"carrier": 9, "team": 1 - w.offense_team, "spot": Vector2(20, ret[1])})
		assert_eq(r.plays[-1]["summary"], ret[2])
		assert_true(not r.plays[-1]["highlight"], ret[2])
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("kick", {"by": 1, "kind": "punt"})
	w.event.emit("kick_blocked", {"by": 9, "team": 1 - w.offense_team, "at": Vector2(20, w.los_y)})
	w.event.emit("tackle", {"carrier": 1, "team": w.offense_team, "spot": Vector2(20, w.los_y - 7.0)})
	assert_eq(r.plays[-1]["tags"], ["BLOCKED PUNT"], "the punter falls on his blocked punt: no SACK")

## #578: picking up a blocked kick isn't a fumble, but a real fumble after it still is.
func test_fumble_after_a_blocked_kick_is_lost() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	var dfn := 1 - w.offense_team
	w.event.emit("snap", {"qb": 1}); _play(w, r, 10)
	w.event.emit("kick", {"by": 1, "kind": "fg"})
	w.event.emit("kick_blocked", {"by": 9, "team": dfn, "at": Vector2(20, 60)})
	w.event.emit("recovery", {"by": 9, "team": dfn, "turnover": true, "at": Vector2(20, 58)})
	w.event.emit("fumble", {"carrier": 9, "by": 1})
	w.event.emit("recovery", {"by": 1, "team": w.offense_team, "turnover": true})
	w.event.emit("tackle", {"carrier": 1, "team": w.offense_team, "spot": Vector2(20, 50)})
	assert_eq(r.plays[0]["summary"], "BLOCKED KICK + FUMBLE LOST: change of possession")

func test_highlight_clip_slowmo_and_reel() -> void:
	var r := _synthetic()
	assert_true(r.clip_play(0, 1.0, true))
	assert_near(r.slowmo_from, 60.0, 0.001, "slow motion from 1 s before the whistle (#561: test_replay_fall.gd)")
	assert_near(r.effective_speed(), 1.0, 0.001)
	r.time = 70.0
	assert_near(r.effective_speed(), Replay.SLOWMO_SPEED, 0.001, "slow-mo finish")
	assert_true(r.start_reel(r.highlights()))
	assert_near(r.time, 0.0)
	assert_eq(r.reel, [2])
	r.advance(100.0)
	assert_true(r.ended())
	assert_true(r.next_in_reel(), "reel moves to the next highlight")
	assert_near(r.time, 150.0)
	r.advance(100.0)
	assert_true(not (r.next_in_reel()), "reel done")
	assert_true(not (r.clip_play(7)), "bad index refused")

func test_frame_step_progress_and_old_files() -> void:
	var r := _synthetic()
	r.clip_play(1, 0.5)
	r.step_frames(-5)
	assert_near(r.time, 100.0, 0.001, "frame-step clamps to the clip start")
	r.step_frames(3)
	assert_near(r.time, 103.0, 0.001)
	r.step_frames(1000)
	assert_near(r.time, 140.0, 0.001, "and to the clip end")
	assert_near(r.progress(), 1.0, 0.001)
	r.time = 120.0
	assert_near(r.progress(), 0.5, 0.001)
	assert_true(r.clip_play(2, -1.0))
	assert_near(r.speed, 0.5, 0.001, "spd <= 0 keeps the current speed")
	# Pre-B04 files: plays have no highlight key.
	r.plays = [{"start": 0, "end": 10, "label": "Play 1 - tackle"}]
	assert_eq(r.highlights(), [])
	assert_eq(r.next_highlight(), -1)

func test_recording_a_later_play_preserves_the_paused_clip() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[2]
	w.snap()
	_play(w, r, 24)
	w.event.emit("incomplete", {})
	assert_true(r.clip_play(0, 0.5), "first play is available for instant replay")
	r.paused = true
	var clip_frame := r.time
	var clip_end := r.stop_at
	var next_start := r.frames.size()

	w.setup_formation(25.0)
	w.snap()
	_play(w, r, 26)
	w.event.emit("incomplete", {})
	assert_eq(r.frames.size(), next_start + 13, "next play records at 30 Hz")
	assert_eq(r.plays[1]["start"], next_start, "second play starts at its own first frame")
	assert_eq(r.plays[1]["end"], next_start + 13, "second play closes after its own frames")
	r.advance(DT)
	assert_eq(r.time, clip_frame, "earlier instant replay stays paused")
	assert_eq(r.stop_at, clip_end, "the earlier clip keeps its original end")

func test_old_halves_clock_is_rewritten_on_load() -> void:
	var path := "user://test_replay_old_halves.replay"
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 7, "frames": [PackedFloat32Array([0, 1, 2, 3, 5, 6, 0])], "plays": [
		{"start": 0, "end": 0, "context": "H1 4:12, 3rd & 4 at OWN 30", "label": "Play 7 (H1 4:12, 3rd & 4 at OWN 30): run"},
		{"start": 0, "end": 0, "context": "H2 0:30", "label": "Play 8 (H2 0:30): pass"},
		{"start": 0, "end": 0, "context": "Q3 1:00", "label": "Play 9 (Q3 1:00): sack"},
		{"start": 0, "end": 0, "label": "Play 1"}]})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(path), "old file opens")
	assert_eq(r.plays[0]["context"], "1ST HALF 4:12, 3rd & 4 at OWN 30", "H1 context")
	assert_eq(r.plays[0]["label"], "Play 7 (1ST HALF 4:12, 3rd & 4 at OWN 30): run", "H1 label")
	assert_eq(r.plays[1]["context"], "2ND HALF 0:30", "H2 context")
	assert_eq(r.plays[1]["label"], "Play 8 (2ND HALF 0:30): pass", "H2 label")
	assert_eq(r.plays[2]["label"], "Play 9 (Q3 1:00): sack", "quarters untouched")
	assert_true(not r.plays[3].has("context"), "no context key invented")
