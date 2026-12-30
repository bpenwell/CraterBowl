extends RefCounted
## Bot rushers juke in a grab (#839, part of #521; docs/design/line-play-v2.md Phase 5).
## An engaged bot rusher (the team without the ball) gets a beat every AI_JUKE_EVERY s of the
## engagement. On a hashed share of beats (his difficulty's `juke_rate`, %) he commits: his stick
## goes to a side of the blocker axis and stays there for the beat. Otherwise he squares up and
## pushes straight into the blocker. Back-to-back jukes change sides; a juke after a square beat
## takes a hashed side. `LinePlay.struggle` reads his stick as it reads a human's, so every juke
## opens the same MIRROR_WINDOW. The roll hashes the play (`jam_serial`), the athlete, his rep
## (`read_reps`) and the beat: no RNG state, so a replayed match repeats every juke.
## Host-only: AI.think writes it into bot inputs; human rushers keep their own stick.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const LinePlay := preload("res://src/sim/line_play.gd")

const ACROSS := 0.8   # stick across the blocker axis on a juke beat (JUKE_MIN 0.6 counts it)

## Overwrite the stick of every engaged bot rusher in `inputs` with his beat's side.
static func apply(world, inputs: Dictionary, profiles: Array) -> void:
	var team: int = world.possession_team()
	for id in inputs:
		var d = world.get_athlete(id)
		var b = world.get_athlete(d.engaged_with) if d.team != team and d.engaged_with >= 0 else null
		if b == null:
			continue
		var axis: Vector2 = (d.position - b.position).normalized()
		var s := side(d, profiles[d.team]["juke_rate"])
		if s != LinePlay.Side.MIDDLE:
			var across := ACROSS if s == LinePlay.Side.RIGHT else -ACROSS
			inputs[id]["dir"] = Vector2(axis.y, -axis.x) * across - axis * sqrt(1.0 - across * across)

## The LinePlay.Side engaged rusher `d` pushes to now, committing on `rate` % of beats.
static func side(d, rate: int) -> int:
	return beat_side(d, rate, roundi(d.engage_t * Tick.HZ) / maxi(1, roundi(T.AI_JUKE_EVERY * Tick.HZ)))

## His side for `beat` (0 = the grab's first beat: square, he has just been grabbed). His first
## contact of the match (`read_reps` 1: this grab's read is his first) he rushes straight.
static func beat_side(d, rate: int, beat: int) -> int:
	if beat <= 0 or d.read_reps < 2 or posmod(hash([d.id, d.jam_serial, d.read_reps, beat]), 100) >= rate:
		return LinePlay.Side.MIDDLE
	var last := beat_side(d, rate, beat - 1)
	if last != LinePlay.Side.MIDDLE:
		return LinePlay.Side.LEFT + LinePlay.Side.RIGHT - last   # change sides
	return LinePlay.Side.LEFT if hash([d.id, d.jam_serial, d.read_reps, beat, 1]) & 1 == 0 else LinePlay.Side.RIGHT
