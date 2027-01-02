extends "res://tests/test_case.gd"
## #164: the binary snapshot codec (src/net/snapshot_codec.gd). Round trip within the documented
## quantization for every field, safe rejection of malformed buffers (the client's trust boundary),
## and a byte budget so a layout change that bloats the wire goes red. #793: the same for deltas.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const P := preload("res://src/net/protocol.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")
const Routes := preload("res://src/sim/routes.gd")
const T := preload("res://src/sim/tuning.gd")

## Byte budgets (encoded + SceneMultiplayer's 1 raw byte). Protocol 35 on 2026-12-10: a 7v7 live
## snapshot mid-play is ~400, the worst case below 465. Raise only with a reason in
## docs/design/netcode.md "Snapshot wire format".
const LIVE_7V7_BUDGET := 420
const WORST_7V7_BUDGET := 480
const LIVE_DELTA_7V7_BUDGET := 120   # #793: mid-play, against the snapshot 4 ticks (two sends) back
const POS_TOLERANCE := 0.005   # m: int16 centimetres round to half a centimetre

## A 7v7 bot game a few seconds into a live play: everyone moving, the ball in play.
func _live_match() -> Match:
	var w := World.new()
	w.set_ruleset("classic")
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.start_match(1234)
	var ai := AI.new()
	for i in Tick.HZ * 40:
		_step(m, ai)
		if w.phase == World.Phase.LIVE and w.play_time > 1.5:
			break
	return m

func _step(m: Match, ai: AI) -> void:
	m.tick(Tick.DT)
	ai.presnap_tick(m.world, [], Tick.DT, m.downs.down, m.downs.distance(), T.AI_SNAP_DELAY)
	m.world.step(ai.think(m.world, []), Tick.DT)

## #793: [baseline frame, delta bytes, frame] a few ticks into a live play: the delta of tick 104
## against tick 100.
func _live_delta() -> Array:
	var m := _live_match()
	var base := Codec.quantize(P.encode_snapshot(m, 100, {}))
	var ai := AI.new()
	for i in 4:
		_step(m, ai)
	var f := Codec.quantize(P.encode_snapshot(m, 104, {3: 77}))
	return [base, Codec.write_delta(f, base, 104, 4, {3: 77}), f]

## Every bit field full, longest names, fair catch, the largest tick and ack (as test_protocol's
## worst case).
func _worst_case(m: Match) -> Dictionary:
	var w := m.world
	var longest := func(names: Array) -> String:
		var out := ""
		for n in names:
			out = n if str(n).length() > out.length() else out
		return out
	w.play_name = longest.call(Routes.PLAY_NAMES + Routes.RUN_NAMES)
	w.kick_play = longest.call(World.KICK_CALLS + ["kickoff"])
	w.fair_catch_id = w.athletes.size() - 1
	w.handoff_cooldown = 0.1
	w.hold_t = 0.1
	w.streak = 3
	w.hot_route_id = 2
	m.score = [35, 28]
	for ath in w.athletes:
		w.route_of[ath.id] = Routes.ROUTE_NAMES[-1]
		ath.move_t = T.SPIN_TIME
		ath.move_charge = 2.0
		ath.jump_t = T.JUMP_TIME
		ath.recover_t = 5.0
		ath.dive_t = 5.0
		ath.last_read = 7
		ath.stamina = 0.37
		ath.engaged_with = w.athletes.size() - 1 - ath.id
	return P.encode_snapshot(m, (1 << 32) - 1, {13: (1 << 32) - 1})

func test_round_trip_every_field() -> void:
	var m := _live_match()
	assert_eq(m.world.phase, World.Phase.LIVE, "the bot game reached a live play")
	for snap in [P.encode_snapshot(m, 1234, {3: 77}), _worst_case(m)]:
		var got := Codec.decode(Codec.encode(snap))
		assert_true(P.valid_snapshot(got, 14), "decoded snapshot is valid")
		for key in snap:
			assert_true(got.has(key), "decoded has %s" % key)
		for key in ["k", "t", "ph", "off", "ms", "tp", "pf", "pt", "rf", "kk", "tw", "pl", "dc", "kp", "fc", "ack", "r", "s", "to"]:
			if snap.has(key):
				assert_eq(got.get(key), snap[key], "%s is exact" % key)
		for key in ["los", "hc"]:   # float32 on the wire (var_to_bytes sent doubles)
			assert_near(got[key], snap[key], 1e-5, "%s within float32" % key)
		assert_eq(got["d"], snap["d"], "downs exact")
		assert_eq(got["c"], snap["c"], "clock exact")
		assert_eq(got["cs"][0], snap["cs"][0], "streak exact")
		assert_near(got["cs"][1], snap["cs"][1], 1e-6, "hold time float32")
		var a: PackedFloat32Array = snap["a"]
		var ga: PackedFloat32Array = got["a"]
		assert_eq(ga.size(), a.size(), "athlete floats")
		for i in a.size() / 7:
			var o := i * 7
			for k in 4:   # position and velocity, cm and cm/s
				assert_near(ga[o + k], a[o + k], POS_TOLERANCE, "athlete %d field %d" % [i, k])
			var facing := Vector2(a[o + 4], a[o + 5])
			var gf := Vector2(ga[o + 4], ga[o + 5])
			assert_true(absf(facing.angle_to(gf)) <= PI / Codec.HEADING_STEPS + 1e-4, "athlete %d heading within half a step" % i)
			assert_near(ga[o + 6], a[o + 6], 1.0 / Codec.STAMINA_STEPS, "athlete %d stamina" % i)
		assert_near(got["b"][0], snap["b"][0], 0.0, "ball state")
		assert_near(got["b"][1], snap["b"][1], 0.0, "ball holder")
		for k in range(2, 8):
			assert_near(got["b"][k], snap["b"][k], POS_TOLERANCE, "ball field %d" % k)

## Applied on a client, the decoded snapshot puts every athlete within half a centimetre.
func test_applied_positions_within_a_centimetre() -> void:
	var host := _live_match()
	var client := _live_match()
	client.world.athletes[0].position = Vector2(-99, -99)
	P.apply_snapshot(client, Codec.decode(Codec.encode(P.encode_snapshot(host, 1, {}))))
	for i in host.world.athletes.size():
		assert_true(host.world.athletes[i].position.distance_to(client.world.athletes[i].position) < 0.01,
			"athlete %d within 1 cm" % i)
	assert_true(host.world.ball.position.distance_to(client.world.ball.position) < 0.01, "ball within 1 cm")

## A short, long, re-tagged or garbage buffer decodes to {} (or to something valid_snapshot can
## judge), never an engine error: test.sh fails the run on any ERROR line.
func test_malformed_input_is_rejected() -> void:
	var m := _live_match()
	var snap := _worst_case(m)
	var bytes := Codec.encode(snap)
	for n in bytes.size():
		assert_eq(Codec.decode(bytes.slice(0, n)), {}, "truncated to %d bytes" % n)
	var long := bytes.duplicate()
	long.append(0)
	assert_eq(Codec.decode(long), {}, "a trailing byte")
	var tagged := bytes.duplicate()
	tagged[0] = Codec.FORMAT + 1
	assert_eq(Codec.decode(tagged), {}, "another format byte")
	assert_eq(Codec.decode(PackedByteArray()), {}, "empty")
	assert_eq(Codec.decode(var_to_bytes({"k": "snap"})), {}, "a var_to_bytes dictionary")
	var huge := bytes.duplicate()
	huge[5] = 200   # athlete count past MAX_ATHLETES
	assert_eq(Codec.decode(huge), {}, "too many athletes")
	var varint := bytes.slice(0, 25)   # header (14) + first athlete's cm/heading/stamina (11), then a varint that never ends
	for i in 8:
		varint.append(0xFF)
	assert_eq(Codec.decode(varint), {}, "a varint past 32 bits")
	var name_at := bytes.size() - 1   # find the first name: "pl" holds the longest play name
	var pl := str(snap["pl"]).to_ascii_buffer()
	for i in bytes.size() - pl.size():
		if bytes.slice(i, i + pl.size()) == pl:
			name_at = i
			break
	var bad_name := bytes.duplicate()
	bad_name[name_at] = 0xC3
	assert_eq(Codec.decode(bad_name), {}, "a non-ASCII name byte")
	var rng := RandomNumberGenerator.new()
	rng.seed = 164
	for i in 300:   # fuzz: flip bytes after the header; whatever decodes must not crash the validator
		var junk := bytes.duplicate()
		for k in 6:
			junk[rng.randi_range(1, junk.size() - 1)] = rng.randi_range(0, 255)
		var got := Codec.decode(junk)
		if not got.is_empty() and P.valid_snapshot(got, 14):
			P.apply_snapshot(m, got)

## #793: a delta rebuilds its exact frame on the baseline it names and nothing on any other; every
## truncation, a trailing byte, a value past its field's width and random flips are rejected or harmless.
func test_delta_round_trip_and_malformed_input() -> void:
	var live := _live_delta()
	var base: Array = live[0]
	var bytes: PackedByteArray = live[1]
	var f: Array = live[2]
	assert_eq(Codec.base_tick(bytes), 100, "the delta names its baseline tick")
	var got := Codec.read(bytes, base)
	assert_eq(got[0], 104, "tick")
	assert_eq(got[1], f, "the exact frame back")
	assert_eq(got[2], {3: 77}, "acks")
	var snap := Codec.to_dict(got)
	assert_true(P.valid_snapshot(snap, 14), "a valid snapshot")
	assert_eq(Codec.quantize(snap), f, "its snapshot quantizes to the same frame (what the ring compares)")
	assert_eq(Codec.read(Codec.write_key(f, 104, {3: 77}))[1], f, "so does a keyframe")
	assert_eq(Codec.read(bytes), [], "no baseline")
	var short := (base[0] as PackedInt64Array).slice(0, (base[0] as PackedInt64Array).size() - Codec.ATHLETE.size())
	assert_eq(Codec.read(bytes, [short, base[1]]), [], "a baseline with another athlete count")
	assert_eq(Codec.decode(bytes), {}, "decode takes keyframes only")
	for n in bytes.size():
		assert_eq(Codec.read(bytes.slice(0, n), base), [], "delta truncated to %d bytes" % n)
	var long := bytes.duplicate()
	long.append(0)
	assert_eq(Codec.read(long, base), [], "a trailing byte")
	var wide: PackedInt64Array = (f[0] as PackedInt64Array).duplicate()
	wide[2] = 300   # pf is one byte
	assert_eq(Codec.read(Codec.write_delta([wide, f[1]], base, 104, 4, {}), base), [], "a value past its field's width")
	var rng := RandomNumberGenerator.new()
	rng.seed = 793
	var m := _live_match()
	for i in 300:   # fuzz: flip bytes after the header; whatever decodes must not crash the validator
		var junk := bytes.duplicate()
		for k in 4:
			junk[rng.randi_range(1, junk.size() - 1)] = rng.randi_range(0, 255)
		var fuzzed := Codec.read(junk, base)
		if not fuzzed.is_empty() and P.valid_snapshot(Codec.to_dict(fuzzed), 14):
			P.apply_snapshot(m, Codec.to_dict(fuzzed))

## Plant check: grow the layout (e.g. positions back to float32) and these go red.
func test_snapshot_size_budget() -> void:
	var m := _live_match()
	var live := Codec.encode(P.encode_snapshot(m, 1234, {3: 77})).size() + 1
	var worst := Codec.encode(_worst_case(m)).size() + 1
	print("    7v7 snapshot bytes: live %d (budget %d), worst %d (budget %d)" % [live, LIVE_7V7_BUDGET, worst, WORST_7V7_BUDGET])
	assert_true(live <= LIVE_7V7_BUDGET, "live 7v7 snapshot %d B > budget %d" % [live, LIVE_7V7_BUDGET])
	assert_true(worst <= WORST_7V7_BUDGET, "worst-case 7v7 snapshot %d B > budget %d" % [worst, WORST_7V7_BUDGET])
	var delta: int = _live_delta()[1].size() + 1
	print("    7v7 live delta bytes: %d (budget %d)" % [delta, LIVE_DELTA_7V7_BUDGET])
	assert_true(delta <= LIVE_DELTA_7V7_BUDGET, "live 7v7 delta %d B > budget %d" % [delta, LIVE_DELTA_7V7_BUDGET])
