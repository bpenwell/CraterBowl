extends RefCounted
## Bot linemen's opening contact read (#840, part of #521; docs/design/line-play-v2.md Phase 5).
## At the engage tick `LinePlay.read_pair` takes a tagged bot's height and side from `choose`
## instead of his input, then resolves the hit with the same `LinePlay.read` a human gets.
## The pick is a weighted draw from a hash of the play (`jam_serial`, bumped once a formation),
## the athlete and his rep (`read_reps`): no RNG state, so a replayed match repeats every read.
## His natural read (what his input gives, as for a human: MID, the side he is moving to) weighs
## AI_READ_NATURAL_W, and each of the opponent's last `read_memory` reads (`read_hist`, kept for
## humans and bots alike; `read_memory` from his team's difficulty profile, which the tag carries,
## #902) adds AI_READ_COUNTER_W to every option that beats it. So a bot that has seen nothing plays
## straight, and one that has seen you repeat a read leans to its counter. A Hard bot adds `read_lean`
## to the counters of a habit (#952, `_lean`), so he answers a read you keep bringing more often than
## not, while mixed reads (and a bot's mostly straight ones) get Normal's weights.
## Host-only: the tag rides bot inputs, never the wire.

const T := preload("res://src/sim/tuning.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")

const KEY := "bot_read"

## Tag this tick's bot linemen (C/OL on the team with the ball, DL on the other team) with their
## team's difficulty profile.
static func tag(world, inputs: Dictionary, profiles: Array) -> void:
	var team: int = world.possession_team()
	for id in inputs:
		var a = world.get_athlete(id)
		var blocker: bool = a.team == team and (a.role == Athlete.Role.C or a.role == Athlete.Role.OL)
		if blocker or (a.team != team and a.role == Athlete.Role.DL):
			inputs[id][KEY] = profiles[a.team]

## [height weights by LinePlay.Height, side weights by LinePlay.Side] for bot `a` against `opp`,
## from his `natural` [height, side] and his difficulty profile `p`. 0 = not legal: a pass blocker (ANCHOR) never goes LOW, a bot
## in the air stays HIGH and a rusher slower than ENGAGE_FOE_MOVING stays MIDDLE (his natural read:
## the rules `LinePlay.height` / `side` apply to a human).
static func weights(a, opp, blocker: bool, mode: int, natural: Array, p: Dictionary) -> Array:
	var hw := [0, 0, 0]
	var sw := [0, 0, 0]
	hw[natural[0]] = T.AI_READ_NATURAL_W
	sw[natural[1]] = T.AI_READ_NATURAL_W
	var hn := [0, 0, 0]   # how often the opponent brought each height and each side
	var sn := [0, 0, 0]
	for code in opp.read_hist.slice(-p["read_memory"]):
		hn[code / 3] += 1
		sn[code % 3] += 1
	for v in 3:
		var hk: int = hn[v] * T.AI_READ_COUNTER_W + _lean(hn[v], v != LinePlay.Height.MID, p)
		var sk: int = sn[v] * T.AI_READ_COUNTER_W + _lean(sn[v], true, p)
		for o in 3:
			if LinePlay.beats(o, v):
				hw[o] += hk
			if _side_beats(blocker, o, v):
				sw[o] += sk
	if blocker and mode == LinePlay.Mode.ANCHOR:
		hw[LinePlay.Height.LOW] = 0
	if a.is_jumping():
		hw = _only(natural[0])
	if not blocker and a.velocity.length() < T.ENGAGE_FOE_MOVING:
		sw = _only(natural[1])
	return [hw, sw]

## #952: the profile's `read_lean` (Hard only) for a habit, a committed read (LOW, HIGH or a side) the
## opponent brought `n` times, more than half of the weighed memory: past the break-even where its
## counter starts to pay. MID is no habit: it is every athlete's default and a bot's natural read, and
## leaning LOW on a run of MIDs is the counter #902 found loses to a bot who plays straight.
static func _lean(n: int, committed: bool, p: Dictionary) -> int:
	return p["read_lean"] if committed and n * 2 > p["read_memory"] else 0

static func _only(option: int) -> Array:
	var w := [0, 0, 0]
	w[option] = 1
	return w

## Side `o` against a remembered committed side `v`: a blocker answers it by being on that side
## (a tie), a rusher by committing to the other one (a slip). A MIDDLE read teaches nothing.
static func _side_beats(blocker: bool, o: int, v: int) -> bool:
	if v == LinePlay.Side.MIDDLE:
		return false
	return o == v if blocker else o != LinePlay.Side.MIDDLE and o != v

## Bot `a`'s [height, side] against `opp` this rep, from his `natural` [height, side] and profile `p`.
static func choose(a, opp, blocker: bool, mode: int, natural: Array, p: Dictionary) -> Array:
	var w := weights(a, opp, blocker, mode, natural, p)
	return [_pick(w[0], hash([a.id, a.jam_serial, a.read_reps, 0])),
		_pick(w[1], hash([a.id, a.jam_serial, a.read_reps, 1]))]

static func _pick(w: Array, roll: int) -> int:
	var r := posmod(roll, w.reduce(func(s, x): return s + x, 0))
	for i in w.size():
		r -= w[i]
		if r < 0:
			return i
	return 0

## Record what `a` brought to a read (every athlete, human or bot): what the bots remember.
static func remember(a, height: int, side: int) -> void:
	a.read_hist.append(height * 3 + side)
	if a.read_hist.size() > T.AI_READ_MEMORY:
		a.read_hist.remove_at(0)
	a.read_reps += 1
