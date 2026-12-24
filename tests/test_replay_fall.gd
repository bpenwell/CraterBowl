extends "res://tests/test_case.gd"
## #561: recorded tackle falls (src/sim/fall_track.gd), clips that run on past the whistle, the
## slow motion around it, and touchdown celebrations. tests/visual/replay_fall_test.gd plays them.

const Replay := preload("res://src/sim/replay.gd")
const FallTrack := preload("res://src/sim/fall_track.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const TackleFall := preload("res://src/game/art/tackle_fall.gd")
const Main := preload("res://src/game/main.gd")
const PlayerNode := preload("res://src/game/player.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const CelebrationPose := preload("res://src/game/art/celebration_pose.gd")
const ReplayMotion := preload("res://src/game/components/replay_motion.gd")
const ReplayFall := preload("res://src/game/art/replay_fall.gd")
const DT := Tick.DT
const PATH := "user://test_replay_fall.replay"

func _rec() -> Array:
	var w := World.new()
	Roster.new().build(w, 7)
	Match.new(w).start(0, 25.0)
	var r := Replay.new()
	r.attach(w)
	return [w, r]

## Record `n` frames in `phase`.
func _frames(w: World, r: Replay, n: int, phase := World.Phase.DEAD) -> void:
	w.phase = phase
	for i in n * Replay.FRAME_EVERY:
		r.capture(w)

## Frames 0-9 live, then the whistle.
func _whistled(w: World, r: Replay, event := "tackle") -> Dictionary:
	r.record_event("snap", {"qb": 1})
	_frames(w, r, 10, World.Phase.LIVE)
	r.record_event(event, {"carrier": 1, "team": w.offense_team, "spot": Vector2(20.0, w.los_y + 30.0)})
	return r.plays.back()

# --- clips ---

func test_clip_runs_on_past_the_whistle() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[1]
	var p := _whistled(w, r)
	assert_eq([p["whistle"], p["end"]], [10, 10], "it ends at the whistle until more is recorded")
	var summary: String = p["summary"]
	_frames(w, r, 5)
	assert_eq(r.last_play_index(), 0, "V in the tail finds the play")
	assert_true(r.clip_play(0, 0.5))
	assert_eq(r.stop_at, 14.0, "and shows it up to now")
	_frames(w, r, 95)
	assert_eq(p["end"], 14, "opening it cut the live fall short, so the clip doesn't run past that")
	assert_eq(p["summary"], summary, "the summary settled at the whistle")
	assert_eq(r.highlights(), [0])

## The tail covers a tackled carrier's get-up, or after a touchdown a get-up and then the celebration.
func test_tail_length() -> void:
	for case in [["tackle", Replay.TAIL], ["touchdown", Replay.TD_TAIL]]:
		var s := _rec()
		var p := _whistled(s[0], s[1], case[0])
		_frames(s[0], s[1], 200)
		assert_eq([p["whistle"], p["end"]], [10, 10 + case[1]], "%s: the whole tail, and no more" % case[0])
	var up := _up_at()
	assert_true(float(Replay.TAIL) / Replay.FPS >= up, "he is up (%.3f s)" % up)
	assert_true(float(Replay.TD_TAIL) / Replay.FPS >= up + CelebrationPose.DURATION, "and has celebrated")

## When a tackled carrier is back on his feet (s after the whistle).
func _up_at() -> float:
	var v = PlayerNode.new()
	v.setup(Athlete.new(), Color.RED)
	v._ready()   # unit tests run before the tree processes
	var up: float = TackleFall.RISE_DEAD + v.anim.get_animation(TackleFall.RISE_CLIP).length / TackleFall.RISE_SPEED_DEAD
	v.free()
	return up

## A clip never shows a frame of the next play: he'd jump to his new spot.
func test_tail_stops_at_the_next_play() -> void:
	for lines_up in [true, false]:
		var s := _rec()
		var w: World = s[0]
		var r: Replay = s[1]
		var p := _whistled(w, r)
		_frames(w, r, 20)   # frames 10-29
		if lines_up:
			_frames(w, r, 5, World.Phase.PRESNAP)
			_frames(w, r, 60)
		else:
			r.record_event("snap", {"qb": 1})   # at once, with no frame lined up
			_frames(w, r, 40, World.Phase.LIVE)
		assert_eq(p["end"], 29, "it stops on the dead ball's last frame (lines up: %s)" % lines_up)

func test_slow_motion_covers_the_contact() -> void:
	var r := Replay.new()
	for i in 300:
		r.frames.append(PackedFloat32Array([1, 0, 0, 0]))
	r.plays = [{"start": 0, "whistle": 100, "end": 154, "label": "a", "highlight": true},
		{"start": 200, "end": 290, "label": "before v10", "highlight": true}]
	for case in [[0, 100], [1, 290]]:   # an older play ended at the whistle
		var whistle: int = case[1]
		assert_true(r.clip_play(case[0], 1.0, true))
		for at in [[whistle - 31.0, 1.0], [whistle - 30.0, Replay.SLOWMO_SPEED], [whistle + 14.9, Replay.SLOWMO_SPEED], [whistle + 15.0, 1.0]]:
			r.time = at[0]
			assert_near(r.effective_speed(), at[1], 0.001, "play %d, %+.1f frames from the whistle" % [case[0], at[0] - whistle])
	assert_true(r.clip_play(0, 1.0))
	r.time = 100.0
	assert_near(r.effective_speed(), 1.0, 0.001, "not a highlight: no slow motion")
	r.clip_play(0, 1.0, true)
	r.play_range(90, 150)
	r.slowmo_from = 90.0
	r.time = 140.0
	assert_near(r.effective_speed(), Replay.SLOWMO_SPEED, 0.001, "another clip doesn't keep the last one's end point")

## The automatic replay starts once he is up, and before the next play.
func test_auto_replay_waits_for_the_get_up() -> void:
	var up := _up_at()
	assert_true(Main.AUTO_REPLAY_DELAY > up, "%.2f s, after he is up at %.3f s" % [Main.AUTO_REPLAY_DELAY, up])
	assert_true(Main.AUTO_REPLAY_DELAY < Main.NEXT_PLAY_DELAY - 2.0 * DT, "and before the next play")

# --- falls ---

func _pose(k: float) -> Dictionary:
	var places := []
	for i in FallTrack.JOINTS:
		places.append(Vector3(0.1 * k, -0.02 * i, 0.9))
	var rots := []
	for i in FallTrack.BONES.size():
		rots.append(Quaternion(Vector3(1.0, 0.1 * i, 0.5).normalized(), k + 0.05 * i))
	return {"ground": Vector2(20.0 + k, -30.0), "yaw": 3.0 + 0.2 * k, "pelvis": Vector3(20.0 + k, 1.0 - k, -30.0),
		"secure": 1.0 - 0.5 * k, "places": places, "rots": rots}

func _assert_pose(got: Dictionary, want: Dictionary, what: String) -> void:
	assert_true(got["ground"].distance_to(want["ground"]) < 0.0001 and got["pelvis"].distance_to(want["pelvis"]) < 0.0001,
		"%s: on the ground at %s, pelvis at %s" % [what, got["ground"], got["pelvis"]])
	assert_near(angle_difference(got["yaw"], want["yaw"]), 0.0, 0.0001, what + ": yaw")
	assert_near(got["secure"], want["secure"], 0.0001, what + ": hug")
	var off := 0.0
	for i in FallTrack.JOINTS:
		off = maxf(off, got["places"][i].distance_to(want["places"][i]))
	assert_true(off < 0.0001, "%s: joints %.6f off" % [what, off])
	off = 0.0
	for i in FallTrack.BONES.size():
		off = maxf(off, got["rots"][i].angle_to(want["rots"][i]))
	assert_true(off < 0.002, "%s: bones %.6f rad off" % [what, off])

func _track() -> Dictionary:
	var t := FallTrack.start(3)
	FallTrack.add(t, 10, _pose(0.0))
	FallTrack.add(t, 11, _pose(0.2))
	FallTrack.add(t, 14, _pose(0.8))   # a slow computer drew nothing for two frames
	return t

func test_fall_bones_are_the_ragdolls_first() -> void:
	assert_eq(FallTrack.BONES.slice(0, FallTrack.JOINTS), TackleFall.BONES.map(func(b): return b[0]), "the ones whose places are stored")
	assert_eq(FallTrack.STRIDE, FallTrack.ROTS + FallTrack.BONES.size() * 8)

func test_fall_interpolates_between_its_samples() -> void:
	var t := _track()
	assert_true(FallTrack.is_valid(t))
	for at in [[10.0, 0.0], [10.5, 0.1], [11.0, 0.2], [12.5, 0.5], [13.9, 0.78], [14.0, 0.8], [8.0, 0.0], [20.0, 0.8]]:
		_assert_pose(FallTrack.sample(t, at[0]), _pose(at[1]), "frame %.1f" % at[0])

## It blends in before contact. It blends out only if he's up by then: cut short on the turf, it cuts.
func test_fall_weight() -> void:
	var up := _track()
	FallTrack.add(up, 15, _pose(0.0))   # pelvis 1 yd up
	for at in [[6.9, 0.0], [8.5, 0.5], [10.0, 1.0], [15.0, 1.0], [16.5, 0.5], [18.1, 0.0]]:
		assert_near(FallTrack.weight(up, at[0]), at[1], 0.001, "up again, frame %.1f" % at[0])
	assert_eq(FallTrack.weight(_track(), 14.01), 0.0, "still down at the end: a cut")

func test_falls_survive_saving() -> void:
	var s := _rec()
	var r: Replay = s[1]
	_frames(s[0], r, 30)
	r.falls.append(_track())
	assert_true(r.save(PATH))
	var r2 := Replay.new()
	assert_true(r2.load_file(PATH))
	assert_eq(r2.falls, r.falls)
	assert_eq(r2.falls_at(12.5).keys(), [3], "his fall shows")
	_assert_pose(FallTrack.sample(r2.falls_at(12.5)[3], 12.5), _pose(0.5), "loaded")
	assert_eq(r2.falls_at(20.0), {}, "and is over")
	assert_eq(r2.spot(3, -1), s[0].athletes[3].position, "a spot before the first frame is the first frame's")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

## A file can hold anything. A fall that can't be played is dropped, and the rest still load.
func test_bad_falls_are_ignored() -> void:
	var s := _rec()
	_frames(s[0], s[1], 3)
	var good := _track()
	var cut: Dictionary = good.duplicate()
	cut["data"] = good["data"].slice(0, good["data"].size() - 1)
	var short: Dictionary = good.duplicate()
	short["at"] = PackedInt32Array([10, 11])
	var backward: Dictionary = good.duplicate()
	backward["at"] = PackedInt32Array([10, 14, 11])
	var negative: Dictionary = good.duplicate()
	negative["at"] = PackedInt32Array([-1, 11, 14])
	var nan: Dictionary = good.duplicate()
	var bytes: PackedByteArray = good["data"].duplicate()
	bytes.encode_float(FallTrack.STRIDE + FallTrack.PELVIS_Y, NAN)
	nan["data"] = bytes
	var typed: Dictionary = good.duplicate()
	typed["data"] = Array(good["data"])
	var nobody: Dictionary = good.duplicate()
	nobody["id"] = 99
	var before: Dictionary = good.duplicate()
	before["id"] = -1
	var empty := {"id": 3, "at": PackedInt32Array(), "data": PackedByteArray()}
	var bad := [cut, short, backward, negative, nan, typed, nobody, before, empty, {}, {"id": 3}, 7, "fall", null, []]
	for falls in [bad + [good], "nope", 5, null, {}]:
		var f := FileAccess.open_compressed(PATH, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
		f.store_var({"version": 8, "meta": {}, "plays": [], "moves": [], "falls": falls, "frames": s[1].frames})
		f.close()
		var r := Replay.new()
		assert_true(r.load_file(PATH), "the file loads")
		assert_eq(r.falls.size(), 1 if falls is Array else 0, "only the good fall (%s)" % typeof(falls))
		for t in [0.0, 12.5, 99.0]:
			r.falls_at(t)
	var zeros := _track()
	bytes = zeros["data"]
	for i in range(FallTrack.PLACES, bytes.size()):
		if i % FallTrack.STRIDE >= FallTrack.PLACES:
			bytes[i] = 0
	zeros["data"] = bytes
	assert_true(FallTrack.is_valid(zeros))
	assert_true(FallTrack.sample(zeros, 10.5)["rots"].all(func(q): return q.is_normalized()), "a zero turn is no turn")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

## A file's zero hip scale can't zero the drawn hips: the skeleton couldn't pose them.
func test_zero_hip_scale_still_draws() -> void:
	for scale in [Vector3.ZERO, Vector3(1.0, 0.0, 1.0)]:
		var hips := ReplayFall.hips(Quaternion(Vector3.UP, 1.0), scale)
		assert_true(hips.determinant() > 0.0, "hips at scale %s are drawn" % scale)
	assert_eq(ReplayFall.hips(Quaternion.IDENTITY, Vector3.ONE), Basis.IDENTITY, "a real scale is kept")

## #888: falls_at looks only at the falls that start near `t` (binary search), and still finds what
## a scan of every fall finds, at every quarter frame of a long match: blends in and out, cuts, the
## longest fall, and a second fall that starts while another is showing.
func test_falls_at_finds_what_a_scan_of_every_fall_does() -> void:
	var r := Replay.new()
	for n in 60:   # one every 50 frames, every 3rd one the longest there can be
		var t := FallTrack.start(n % 5)
		var length: int = [3, 40, FallTrack.LONGEST][n % 3]
		var start := 100 + n * 50 + n % 4
		FallTrack.add(t, start, _pose(0.5))
		FallTrack.add(t, start + length, _pose(float(n % 2)))   # up at the end (pelvis 1 yd), or still down
		r.falls.append(t)
	var wrong := []
	var two := 0
	for q in (100 + 60 * 50 + FallTrack.LONGEST + 10) * 4:
		var at := q / 4.0
		var want := {}
		for f in r.falls:
			if FallTrack.weight(f, at) > 0.0:
				want[f["id"]] = f
		var got := r.falls_at(at)
		if got.size() != want.size() or want.keys().any(func(id): return not is_same(got.get(id), want[id])):
			wrong.append(at)
		two += 1 if got.size() > 1 else 0
	assert_eq(wrong.slice(0, 5), [], "falls_at differs from the scan at these frames (%d in all)" % wrong.size())
	assert_true(two > 0, "some frames show two falls at once")

## Recorded falls are in the order they start. A file's are sorted on load, whatever order it holds
## them in, and a fall longer than LONGEST is dropped like any other that can't be played (#888).
func test_loaded_falls_are_sorted_and_no_longer_than_any_recorded() -> void:
	var s := _rec()
	_frames(s[0], s[1], 3)
	var late := _track()   # athlete 3, frames 10-14
	var early := FallTrack.start(2)
	FallTrack.add(early, 2, _pose(0.0))
	FallTrack.add(early, 4, _pose(1.0))
	var longest := FallTrack.start(1)
	FallTrack.add(longest, 20, _pose(0.0))
	FallTrack.add(longest, 20 + FallTrack.LONGEST, _pose(1.0))
	var too_long := FallTrack.start(4)
	FallTrack.add(too_long, 0, _pose(0.0))
	FallTrack.add(too_long, FallTrack.LONGEST + 1, _pose(1.0))
	var f := FileAccess.open_compressed(PATH, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": Replay.VERSION, "meta": {}, "plays": [], "moves": [], "falls": [longest, late, too_long, early],
		"frames": s[1].frames})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(PATH))
	assert_eq(r.falls.map(func(t): return t["id"]), [2, 3, 1], "by start, without the one longer than LONGEST")
	assert_eq(r.falls_at(3.0).keys(), [2])
	assert_eq(r.falls_at(12.0).keys(), [3])
	assert_eq(r.falls_at(20.0 + FallTrack.LONGEST - 1).keys(), [1], "the longest one shows to its end")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

## Files from before v10 have no falls, celebrations or tail.
func test_v7_file_has_no_falls_or_tail() -> void:
	var s := _rec()
	_frames(s[0], s[1], 12)
	var f := FileAccess.open_compressed(PATH, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": 7, "meta": {}, "plays": [{"start": 0, "end": 9, "label": "old"}],
		"moves": [[2, "throw", 1, Vector2(0, 5)]], "frames": s[1].frames})
	f.close()
	var r := Replay.new()
	assert_true(r.load_file(PATH))
	assert_eq(r.falls, [])
	assert_eq(r.falls_at(5.0), {})
	r.time = 3.0
	assert_eq(r.active_moves()[1]["name"], "throw", "its throws still play")
	assert_true(r.clip_play(0, 1.0, true))
	assert_eq(r.stop_at, 9.0, "its clip ends where it did")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

# --- celebrations ---

func test_celebration_is_recorded_and_follows_the_replay_clock() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[1]
	var qb := w.find_role(w.offense_team, 0)
	_frames(w, r, 2, World.Phase.LIVE)
	r.record_event("snap", {"qb": qb.id})
	_frames(w, r, 3, World.Phase.LIVE)
	r.record_event("throw", {"by": qb.id, "target": qb.position + Vector2(0, 20)})   # frame 5
	_frames(w, r, 5, World.Phase.LIVE)
	r.record_event("touchdown", {"carrier": qb.id, "team": w.offense_team})   # frame 10
	_frames(w, r, 1)
	r.record_celebration(qb.id, "flip", DT)   # a tick into it on frame 10
	_frames(w, r, 53)
	assert_eq(r.moves.size(), 2)
	r.time = 9.0
	assert_eq(r.active_moves()[qb.id]["name"], "throw", "before it, his last move is the throw")
	r.time = 10.0
	var move: Dictionary = r.sample()["moves"][qb.id]
	assert_eq([move["name"], move["kind"]], ["celebrate", "flip"], "then the celebration, though the throw is recent")
	assert_near(move["t"], DT, 0.0001, "a tick in, as live")
	for t in [54.4, 20.0, 40.0, 30.0]:   # any order
		r.time = t
		assert_near(r.active_moves()[qb.id]["t"], DT + (t - 10.0) / Replay.FPS, 0.0001, "frame %.1f" % t)
	r.time = 54.6   # 1.5 s in
	assert_eq(r.active_moves(), {}, "over")
	assert_true(r.save(PATH))
	var r2 := Replay.new()
	assert_true(r2.load_file(PATH))
	assert_eq(r2.moves, r.moves)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

class StubView:
	var celebrate_kind := "flip"
	var celebrate_t := CelebrationPose.DURATION - DT   # the first tick that runs its clock
	func is_celebrating() -> bool:
		return celebrate_t > 0.0
	func rising() -> bool:
		return false

class StubCtx:
	var replay
	var world
	var views: Array

## A joiner hears of the touchdown before the snapshot that makes the ball dead.
func test_joiner_records_a_celebration_before_the_ball_is_dead() -> void:
	var s := _rec()
	_frames(s[0], s[1], 5, World.Phase.LIVE)
	var motion := ReplayMotion.new()
	motion.ctx = StubCtx.new()
	motion.ctx.replay = s[1]
	motion.ctx.world = s[0]
	motion.ctx.views = [StubView.new()]
	motion.on_render()
	motion.ctx.views[0].celebrate_t -= DT
	motion.on_render()
	motion.free()
	assert_eq(s[1].moves.size(), 1, "recorded, once")

## As live (#426), the next play ends it early, also once that play is live.
func test_celebration_ends_with_its_dead_ball() -> void:
	var s := _rec()
	var w: World = s[0]
	var r: Replay = s[1]
	_frames(w, r, 10)
	r.record_celebration(1, "dance", DT)
	_frames(w, r, 10)
	_frames(w, r, 5, World.Phase.PRESNAP)
	_frames(w, r, 10, World.Phase.LIVE)
	for at in [[15.0, true], [19.9, true], [20.0, false], [30.0, false]]:
		r.time = at[0]
		assert_eq(r.active_moves().has(1), at[1], "frame %.1f" % at[0])
