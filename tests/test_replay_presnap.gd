extends "res://tests/test_case.gd"
## #570: a replayed pre-snap frame poses the views as live did: a still lineman, and a set LB, crouch
## in the huddle and lined up, and an instant replay opens on that stance at the snap. Its markers
## come from the recorded scorebug: the line of scrimmage and line to gain, before the snap only.
## One real match down with huddles, recorded as main.gd does (replay_motion.gd).

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Replay := preload("res://src/sim/replay.gd")
const Huddle := preload("res://src/sim/huddle.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const PlayerNode := preload("res://src/game/player.gd")
const FieldMarkers := preload("res://src/game/components/field_markers.gd")
const Column := preload("res://src/sim/replay_scoreboard.gd").Column
const LOS := 35.0
const HUDDLE_FRAMES := 6
const LINED_UP_FRAMES := 6

func test_replayed_presnap_frames_use_the_stance() -> void:
	var rec := _record()
	var w: World = rec[0]
	var r: Replay = rec[1]
	var c := w.find_role(0, Athlete.Role.C)
	var views := {}
	for a in [c, w.find_role(0, Athlete.Role.WR), w.find_role(1, Athlete.Role.DL), w.find_role(1, Athlete.Role.LB)]:
		var v = PlayerNode.new()
		v.setup(a, Color(0.8, 0.2, 0.2), w)
		v._ready()
		views[a.role] = v
	var start: int = r.plays[0]["start"]
	for at in [2.0, float(HUDDLE_FRAMES + 2)]:   # in the huddle, then lined up
		r.time = at
		_show(r, views)
		assert_eq(views[Athlete.Role.C]._cur, "Crouch_Idle", "frame %d: the center is in his stance" % at)
		assert_eq(views[Athlete.Role.DL]._cur, "Crouch_Idle", "frame %d: the DL is in his stance" % at)
		assert_eq(views[Athlete.Role.LB]._cur, "Crouch_Idle", "frame %d: the set LB crouches" % at)
		assert_eq(views[Athlete.Role.WR]._cur, "Idle", "frame %d: a wideout stands" % at)
	assert_true(r.clip_play(0, 0.5), "the instant replay opens")
	assert_eq(r.time, float(start), "at the snap")
	var smp := r.sample()
	assert_true(smp["phase"] == World.Phase.LIVE and smp["stance"], "the snap's frame is live and shows the stance")
	_show(r, views)
	assert_eq(views[Athlete.Role.C]._cur, "Crouch_Idle", "the instant replay opens on the center's stance")
	r.time = float(start + 2)
	assert_true(not r.sample()["stance"], "after the snap: no stance")
	_show(r, views)
	assert_eq(views[Athlete.Role.C]._cur, "Idle", "then he stands, as live")
	for v in views.values():
		v.free()

func test_presnap_markers_come_from_the_recorded_scorebug() -> void:
	var rec := _record()
	var r: Replay = rec[1]
	for at in [2.0, float(HUDDLE_FRAMES + 2)]:
		r.time = at
		var row := FieldMarkers.presnap_row(r)
		assert_true(not row.is_empty(), "frame %d: a pre-snap scorebug row" % at)
		assert_eq([row[Column.LOS], row[Column.FIRST_DOWN]], [LOS, LOS + 10.0], "frame %d: its line of scrimmage and line to gain" % at)
		assert_eq(FieldMarkers.presnap_los(r), LOS, "frame %d: the barrier's line" % at)
	r.time = float(r.plays[0]["start"])
	assert_true(FieldMarkers.presnap_row(r).is_empty() and FieldMarkers.presnap_los(r) == INF, "none from the snap on")
	r.time = 2.0
	r.scoreboard.samples = []   # a file from before the scorebug (v9)
	assert_true(FieldMarkers.presnap_row(r).is_empty() and FieldMarkers.presnap_los(r) == INF, "none without a scorebug")

## [world, replay]: frames in the huddle, lined up, then the snap and a moment of the play.
func _record() -> Array:
	var w := World.new()
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.huddles = true
	m.start(0, LOS)
	assert_eq(w.huddle, World.Huddle.IN, "the offense is in its huddle")
	var r := Replay.new()
	r.attach(w)
	for i in HUDDLE_FRAMES * Replay.FRAME_EVERY:
		r.capture(w, PackedInt32Array(), m)
	Huddle.line_up_now(w)
	for i in LINED_UP_FRAMES * Replay.FRAME_EVERY:
		r.capture(w, PackedInt32Array(), m)
	assert_true(w.snap(), "the snap")
	for i in 10 * Replay.FRAME_EVERY:
		w.step({}, Tick.DT)
		r.capture(w, PackedInt32Array(), m)
	assert_eq(r.plays.size(), 1, "one recorded play")
	return [w, r]

## Each view shows the replay's current sample, standing at its recorded speed.
func _show(r: Replay, views: Dictionary) -> void:
	var smp := r.sample()
	for v in views.values():
		var i: int = v.athlete.id
		v.place_replay(Vector3(smp["pos"][i].x, 0, -smp["pos"][i].y), smp["flags"][i], smp, i)
		v._choose_replay_anim(smp["vel"][i].length())
