extends "res://tests/test_case.gd"
## #522 Line Play clips (src/game/line_pose.gd): every read outcome, the pancake and the shed give
## each side its own kind from synced state, a snapshot copy (a joiner) and a replay frame get the
## same kind, and each outcome plays a distinct pair of clips.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const LinePose := preload("res://src/game/line_pose.gd")
const PlayerNode := preload("res://src/game/player.gd")
const ReplayBits := preload("res://src/game/replay_bits.gd")
const Replay := preload("res://src/sim/replay.gd")
const P := preload("res://src/net/protocol.gd")
const T := preload("res://src/sim/tuning.gd")
const K := LinePose.Kind
const DT := Tick.DT
const OL := 2
const DL := 3

## Records the clips line_pose asks for (player.gd's _play / _lie_prone).
class FakeView:
	var DIVE_CLIP := "Roll"
	var DIVE_RATE := 0.9
	var clips: Array = []
	func _play(n: String, _b := 0.18, _s := 1.0, _at := -1.0) -> void:
		clips.append(n)
	func _lie_prone(_left: float, _spd: float) -> void:
		clips.append("prone")

func _pair_world() -> World:
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	w.add_athlete(0, Athlete.Role.OL, Vector2(40, 24.6))
	w.add_athlete(1, Athlete.Role.DL, Vector2(40, 25.5))
	w.setup_formation(25.0)
	w.athletes[OL].position = Vector2(40, 24.6)
	w.athletes[DL].position = Vector2(40, 25.5)
	w.snap()
	w.athletes[OL].facing = Vector2(0, 1)
	return w

func _contact(ol_in: Dictionary, dl_in: Dictionary, dl_jump := false) -> World:
	var w := _pair_world()
	if ol_in.get("low", false):
		w.play_name = "Inside Zone"   # Low only chops on a run call (DRIVE, #520)
	var dl: Athlete = w.athletes[DL]
	if dl_in.has("dir"):
		dl.velocity = dl_in["dir"] * 5.0
	if dl_jump:
		dl.jump_t = T.JUMP_TIME
	w.step({OL: ol_in, DL: dl_in}, DT)
	return w

func _grab(dir: Vector2) -> Dictionary:
	return {"dir": dir, "block": true, World.HUMAN: true}

## Engaged on a tie, then the bar is set just short of full and one more tick finishes it.
func _bar(full: float) -> World:
	var w := _pair_world()
	w.step({OL: _grab(Vector2.ZERO)}, DT)
	w.athletes[DL].leverage = full
	w.step({OL: _grab(Vector2.ZERO)}, DT)
	return w

func _kinds(w: World) -> Array:
	return [LinePose.kind_of(w.athletes[OL], w.athletes), LinePose.kind_of(w.athletes[DL], w.athletes)]

## Every outcome by name -> [world right after it, blocker kind, rusher kind].
func _outcomes() -> Dictionary:
	return {
		"grab": [_contact({}, {"dir": Vector2(0, -1)}), K.GRAB, K.GRAB],
		"chop": [_contact({"low": true}, {"dir": Vector2(0, -1)}), K.CHOP, K.CHOPPED],
		"flip": [_contact({}, {"dir": Vector2(0, -1)}, true), K.FLIP, K.FLIPPED],
		"hurdle": [_contact({"low": true}, {"dir": Vector2(0, -1)}, true), K.HURDLED, K.HURDLE],
		"slip": [_contact({}, {"dir": Vector2(0.8, -0.6)}), K.BEATEN, K.SHED],
		"pancake": [_bar(1.0), K.PANCAKE, K.PANCAKED],
		"shed": [_bar(-1.0), K.BEATEN, K.SHED],
	}

func test_each_outcome_gives_each_side_its_kind() -> void:
	var all := _outcomes()
	for name in all:
		var o: Array = all[name]
		assert_eq(_kinds(o[0]), [o[1], o[2]], "%s: blocker %s, rusher %s" % [name, LinePose.NAMES[o[1]], LinePose.NAMES[o[2]]])

func test_no_kind_before_a_read_or_after_a_neutral_release() -> void:
	var w := _pair_world()
	assert_eq(_kinds(w), [K.NONE, K.NONE], "no read yet")
	w.step({OL: _grab(Vector2.ZERO)}, DT)
	for i in roundi(LinePlay.hold(w.block_mode()) / DT) + 2:   # the mode's hold (#520)
		w.step({OL: _grab(Vector2.ZERO)}, DT)
	assert_eq(w.athletes[DL].engaged_with, -1, "released at the mode's hold")
	assert_eq(_kinds(w), [K.NONE, K.NONE], "a timeout is no pancake and no shed")

func test_results_end_with_the_state() -> void:
	var w: World = _outcomes()["chop"][0]
	for i in roundi(T.CHOP_DOWN / DT) + 2:
		w.step({}, DT)
	var k := _kinds(w)   # up again face to face, the bot blocker may grab him: that's a new rep
	assert_true(k[0] != K.CHOP and k[1] != K.CHOPPED, "the chopped rusher is up: the chop is over (%s)" % [k])
	w = _outcomes()["shed"][0]
	for i in roundi(T.SHED_BURST_TIME / DT) + 2:
		w.step({}, DT)
	assert_eq(_kinds(w), [K.NONE, K.NONE], "the burst is over")

## A joiner rebuilds athletes from snapshots only: same kinds as the host.
func test_snapshot_copy_shows_the_same_kind() -> void:
	var all := _outcomes()
	for name in all:
		var w: World = all[name][0]
		var m := preload("res://src/sim/match.gd").new(w)
		var snap := P.encode_snapshot(m, 1)
		var copies := []
		for a in w.athletes:
			var c := Athlete.new(a.id, a.team, a.role)
			P.apply_athlete_state(c, snap, a.id)
			copies.append(c)
		assert_eq([LinePose.kind_of(copies[OL], copies), LinePose.kind_of(copies[DL], copies)], _kinds(w), "%s: joiner matches host" % name)

func test_replay_records_the_kind() -> void:
	var all := _outcomes()
	for name in all:
		var w: World = all[name][0]
		var bits := ReplayBits.of(w)
		assert_eq([Replay.line_kind_of(bits[OL]), Replay.line_kind_of(bits[DL])], _kinds(w), "%s: replay bits carry the kind" % name)
	var plain := _pair_world()
	assert_eq(ReplayBits.of(plain).size(), 0, "nobody in a line clip: no allocation")
	assert_true(K.size() - 1 <= Replay.F_LINE_MASK, "every kind fits the replay bits")
	assert_eq(Replay.stumble_tier_of(K.BEATEN << Replay.F_LINE_SHIFT), 0, "line bits clear of the stumble bits")

## Clips the view plays for `kind`, sampled over its first second (recovery `down_left` s).
func _clips(kind: int, down_left := 1.0) -> Array:
	var lp := LinePose.new()
	var v := FakeView.new()
	lp.update(null, null, kind << Replay.F_LINE_SHIFT, false, 0.0)
	for i in 30:
		lp.play(v, down_left)
		lp.update(null, null, kind << Replay.F_LINE_SHIFT, false, 1.0 / 30.0)
	var out := []
	for c in v.clips:
		if not out.has(c):
			out.append(c)
	return out

func test_each_outcome_plays_a_distinct_pair_of_clips() -> void:
	var all := _outcomes()
	var seen := {}
	for name in all:
		var o: Array = all[name]
		if name == "grab":
			assert_eq(_clips(K.GRAB), [], "grab keeps the view's push layer (its own clip)")
			continue
		var pair := [_clips(o[1]), _clips(o[2])]
		assert_true(not pair[0].is_empty() and not pair[1].is_empty(), "%s: both sides animate %s" % [name, pair])
		var key := str(pair)
		if not (name == "shed" and seen.get(key) == "slip"):   # slip and the bar's shed: the same burst free
			assert_true(not seen.has(key), "%s: clips %s differ from %s" % [name, pair, seen.get(key, "")])
		seen[key] = name
	assert_true(_clips(K.FLIPPED, 0.5).has("u2/LayToIdle"), "gets up as recovery ends")

func test_holding_grab_draws_no_shield_disc() -> void:
	var view := PlayerNode.new()
	assert_true(not ("block_shield" in view), "#526: no shield disc on the view")
	view.free()
