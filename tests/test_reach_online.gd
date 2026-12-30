extends "res://tests/test_case.gd"
## #822: the held catch reach (#821) online and in replays. A client's `reach` crosses the trust
## boundary (sanitize_input), the host's world applies it, the snapshot carries the reaching flag
## back, and the client predicts the same 80% run with it. Replay frames keep the pose (F_REACH,
## v11); older files load with reach off.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")
const T := preload("res://src/sim/tuning.gd")
const P := preload("res://src/net/protocol.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")
const Predictor := preload("res://src/net/client_predictor.gd")
const NetSession := preload("res://src/net/net_session.gd")
const Replay := preload("res://src/sim/replay.gd")
const DT := Tick.DT
const WR := 1   # the receiver's athlete id in _flight()

class LocalHost extends NetSession:
	func _send(_target: int, _msg: Dictionary, _reliable: bool) -> void:
		pass
	func _peers() -> PackedInt32Array:
		return PackedInt32Array()

## A released Classic pass far from everyone: in flight the whole test, nobody can catch it.
func _flight() -> Match:
	var w := World.new()
	var qb := w.add_athlete(0, Athlete.Role.QB, Vector2(20, 15))
	w.add_athlete(0, Athlete.Role.WR, Vector2(20, 35))
	w.start_live_with(qb.id)
	assert_true(w.throw(qb.id, Vector2(20, 35), 0.8), "release a real forward pass")
	w.ball.position = Vector3(12, 65, 18)
	w.ball.velocity = Vector3.ZERO
	return Match.new(w)

## The client's input as the host takes it: packet -> bytes -> NetSession._on_packet -> take_input.
func _over_wire(host: LocalHost, dir: Vector2, seq: int, reach) -> Dictionary:
	var pkt := P.input_packet(dir, false, seq, false, false)
	pkt["reach"] = reach
	host._on_packet(2, var_to_bytes(pkt))
	var inp := host.take_input(WR)
	inp[World.HUMAN] = true   # as main.gd: the host decides who is human
	return inp

func test_sanitize_input_takes_only_a_real_reach_flag() -> void:
	assert_true(P.sanitize_input(P.input_packet(Vector2.UP, false, 1, false, false, true))["reach"], "held")
	assert_eq(P.sanitize_input(P.input_packet(Vector2.UP, false, 1, false, false))["reach"], false, "released by default")
	for junk in ["yes", 1, 1.0, [true], {"r": true}, null]:
		assert_eq(P.sanitize_input({"dir": Vector2.ZERO, "seq": 1, "reach": junk})["reach"], false, "%s is not a held reach" % str(junk))
	assert_eq(P.sanitize_input({"dir": Vector2.ZERO})["reach"], false, "an older client's packet has no reach")

## Press, hold, release from a client: the host's athlete reaches only while the wire says so, and
## the snapshot's flag brings it back to every client.
func test_wire_reach_drives_the_host_and_returns_in_snapshots() -> void:
	var host_m := _flight()
	var client_m := _flight()
	var host := LocalHost.new()
	host.mode = NetSession.Mode.SERVER
	host.release_fn = func(_peer_id): pass
	host.set_assignment(2, WR)
	var seen := []
	for tick in 30:
		var held := tick >= 10 and tick < 20
		host_m.world.step({WR: _over_wire(host, Vector2.UP, tick + 1, held)}, DT)
		var snap := Codec.decode(Codec.encode(P.encode_snapshot(host_m, tick, host.acks())))
		assert_true(P.valid_snapshot(snap, 2), "tick %d snapshot is valid" % tick)
		P.apply_snapshot(client_m, snap)
		if tick in [9, 10, 19, 20]:
			seen.append([host_m.world.athletes[WR].reaching, client_m.world.athletes[WR].reaching])
	assert_eq(seen, [[false, false], [true, true], [true, true], [false, false]], "press, hold, release on host and client")
	assert_true(not client_m.world.athletes[0].reaching, "the passer never reaches")
	host.free()

## Determinism: the same held reach gives the same run whether the host reads it locally, from the
## wire, or the client predicts it, bit for bit, with the reach's 80% run cost.
func test_prediction_matches_the_host_bit_for_bit() -> void:
	var local := _flight()
	var wired := _flight()
	var predicted := _flight()
	var host := LocalHost.new()
	host.mode = NetSession.Mode.SERVER
	host.release_fn = func(_peer_id): pass
	host.set_assignment(2, WR)
	var dir := Vector2(0.6, 0.8)
	for tick in 40:
		var held := tick < 25
		local.world.step({WR: {"dir": dir, "reach": held, World.HUMAN: true}}, DT)
		wired.world.step({WR: _over_wire(host, dir, tick + 1, held)}, DT)
		var me: Athlete = predicted.world.athletes[WR]
		predicted.world.predict_step(me, dir, false, DT, false, held)
		if tick == 24:
			assert_true(me.reaching, "predicted reach while held")
			assert_near(me.velocity.length(), T.RUN_SPEED * T.CATCH_REACH_SPEED_SCALE, 0.01, "reach costs the predicted run 20%")
	var a: Athlete = local.world.athletes[WR]
	assert_eq(wired.world.athletes[WR].position, a.position, "wire input == local input")
	assert_eq(predicted.world.athletes[WR].position, a.position, "prediction == host")
	assert_eq(predicted.world.athletes[WR].stamina, a.stamina, "stamina too")
	assert_true(not predicted.world.athletes[WR].reaching, "released")
	assert_near(predicted.world.athletes[WR].velocity.length(), T.RUN_SPEED, 0.01, "full speed after release")
	host.free()

## Reconcile replays pending inputs with their reach, so a snapshot never undoes the slower run.
func test_reconcile_replays_the_held_reach() -> void:
	var m := _flight()
	var me: Athlete = m.world.athletes[WR]
	var pred := Predictor.new()
	var start := [me.position, me.velocity, me.facing, me.stamina]
	for tick in 20:
		pred.record(Vector2.UP, false, DT, false, true)
		m.world.predict_step(me, Vector2.UP, false, DT, false, true)
	var predicted := me.position
	# The host's state from before any of them (nothing acked yet).
	me.position = start[0]
	me.velocity = start[1]
	me.facing = start[2]
	me.stamina = start[3]
	me.reaching = false
	pred.reconcile(me, 0, m.world)
	assert_true(me.reaching, "still reaching after the replay")
	assert_true(me.position.distance_to(predicted) < 0.0001, "replayed to the same spot (%s vs %s)" % [me.position, predicted])

## A client doesn't know the passer from snapshots; main.gd sets it from the host's throw event.
## The passer's own reach predicts nothing, as on the host.
func test_prediction_skips_the_passer_and_dead_balls() -> void:
	var m := _flight()
	var qb: Athlete = m.world.athletes[0]
	m.world.predict_step(qb, Vector2.UP, false, DT, false, true)
	assert_true(not qb.reaching, "the thrower can't reach for his own pass")
	m.world.ball.state = Ball.State.HELD
	m.world.predict_step(m.world.athletes[WR], Vector2.UP, false, DT, false, true)
	assert_true(not m.world.athletes[WR].reaching, "no pass in the air, no reach")

func test_snapshot_reach_bit_fits_beside_the_team_fields() -> void:
	assert_eq(P.REACH_FLAG & (P.TEAM_STUMBLE_MASK << P.TEAM_STUMBLE_SHIFT), 0, "clear of the stumble ticks")
	assert_eq(P.REACH_FLAG & (P.ENGAGED_MASK << P.ENGAGED_SHIFT), 0, "clear of the block partner")
	assert_true(P.REACH_FLAG > 255 and P.REACH_FLAG < 1 << P.ENGAGED_SHIFT, "above the team byte")

## Record a reach, save, load: the frames keep it for exactly the reaching athlete and ticks.
func test_replay_round_trip_restores_the_reach() -> void:
	var m := _flight()
	var w := m.world
	var r := Replay.new()
	r.attach(w)
	for tick in 40:
		w.step({WR: {"dir": Vector2.UP, "reach": tick >= 10 and tick < 30, World.HUMAN: true}}, DT)
		r.capture(w)
	var path := "user://test_reach_online.replay"
	assert_true(r.save(path), "saved")
	var back := Replay.new()
	assert_true(back.load_file(path), "loaded: %s" % back.load_error)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var reached := []
	for f in back.frames.size():
		back.time = float(f)
		var flags: Array = back.sample()["flags"]
		assert_eq(flags[0] & Replay.F_REACH, 0, "frame %d: the passer never reaches" % f)
		if flags[WR] & Replay.F_REACH:
			reached.append(f)
	# Frame f holds tick 2f + 1 (FRAME_EVERY 2): ticks 10..29 are frames 5..14.
	assert_eq(reached, range(5, 15), "reach recorded while held, gone on release")
	assert_eq(int(PackedFloat32Array([float(Replay.F_REACH | (Replay.F_REACH - 1))])[0]), Replay.F_REACH | (Replay.F_REACH - 1),
		"every flag bit up to the reach survives the frame's float32")

## A v10 file (before the reach bit) loads with nobody reaching, whatever its other flags.
func test_legacy_replay_loads_with_reach_off() -> void:
	assert_true(Replay.VERSION >= 11, "the reach bit is v11")
	var v10_flags := Replay.F_CATCH | Replay.F_JUMP_MAX << Replay.F_JUMP_SHIFT | Replay.F_LINE_MASK << Replay.F_LINE_SHIFT
	var path := "user://test_reach_legacy.replay"
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 10, "meta": {"size": 1}, "plays": [{"start": 0, "end": 1, "label": "old"}],
		"frames": [PackedFloat32Array([1, 0, 0, 0, 5.0, 6.0, float(v10_flags)]), PackedFloat32Array([1, 0, 0, 0, 5.0, 7.0, float(v10_flags)])]})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(path), "a v10 file loads: %s" % r.load_error)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	for t in [0.0, 0.5, 1.0]:
		r.time = t
		var flags: int = r.sample()["flags"][0]
		assert_eq(flags & Replay.F_REACH, 0, "no held reach at %.1f" % t)
		assert_eq(flags, v10_flags, "its own flags are intact")
