extends "res://src/game/component.gd"
## Drawn bodies keep a body apart (#458). The sim pushes overlapping athletes apart one pair at
## a time, once a tick, so in a crowd (a rusher driven into his blocker, a scrum on a loose
## ball, bodies getting up after the whistle) one pair's fix pushes into the next and the drawn
## torsos sink up to ~0.35 yd into each other. Each frame this spreads the drawn spots out to
## BODY_RADIUS * 2 and eases every body toward its spread spot, so one that gets up inside
## another steps out instead of popping. Display only: the sim keeps its spots, because trips,
## strips and pursuit are tuned on them (a strict sim moved trips and fumbles a lot: #458).
## Standing bodies and bodies on the turf pass through each other, as in the sim: a runner
## steps over a man who is down. A falling body (tackle_fall.gd, or its replay: replay_fall.gd) and one jogging back to his sim
## spot own their position and are left alone, and so does one the hit-stop holds (juice.gd, #38).

const T := preload("res://src/sim/tuning.gd")
const Replay := preload("res://src/sim/replay.gd")

const PASSES := 4      # spread passes a frame: enough for a scrum of eight to settle
const EASE_K := 20.0   # 1/s: a body eases out to his spread spot (about 0.15 s)
enum Kind { SKIP, STANDING, ON_TURF }

var _offset := {}   # view -> its drawn offset (Vector3) now
var _pts := PackedVector2Array()   # reused every frame
var _kinds := PackedByteArray()

func on_configure() -> void:
	_offset.clear()   # new views

func on_frame(delta: float) -> void:
	var views: Array = ctx.views
	_pts.resize(views.size())
	_kinds.resize(views.size())
	for i in views.size():
		_pts[i] = Vector2(views[i].position.x, views[i].position.z)
		_kinds[i] = kind_of(views[i])
	_pts = spread(_pts, _kinds)
	var k := 1.0 - exp(-EASE_K * delta)
	for i in views.size():
		var v = views[i]
		if _kinds[i] == Kind.SKIP:
			_offset.erase(v)
			continue
		var want := Vector3(_pts[i].x - v.position.x, 0.0, _pts[i].y - v.position.z)
		var off: Vector3 = _offset.get(v, Vector3.ZERO).lerp(want, k)
		_offset[v] = off
		v.position += off   # interpolate() set the sim spot this frame: the offset never piles up

## How a view's body takes part, live or in a replay.
static func kind_of(v) -> int:
	if v.is_falling() or v.replay_falling or v.chase_sim or v.process_mode == Node.PROCESS_MODE_DISABLED:
		return Kind.SKIP
	var down: bool = (v.replay_flags & Replay.F_GROUNDED) != 0 if v.replay_flags >= 0 else v.athlete.is_grounded()
	return Kind.ON_TURF if down else Kind.STANDING

## `pts` spread to at least BODY_RADIUS * 2 apart among bodies of one kind (a crowd still
## driving in settles within a few cm), PASSES passes, both moved half. SKIP points stay put.
static func spread(pts: PackedVector2Array, kinds: PackedByteArray) -> PackedVector2Array:
	var min_d := T.BODY_RADIUS * 2.0
	for _pass in PASSES:
		for i in pts.size():
			if kinds[i] == Kind.SKIP:
				continue
			for j in range(i + 1, pts.size()):
				if kinds[j] != kinds[i]:
					continue
				var delta := pts[j] - pts[i]
				var d := delta.length()
				if d < min_d:
					var n := delta / d if d > 0.0001 else Vector2(1, 0)
					var push := (min_d - d) * 0.5
					pts[i] -= n * push
					pts[j] += n * push
	return pts
