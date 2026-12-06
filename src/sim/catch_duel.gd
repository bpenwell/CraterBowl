extends "res://src/sim/drills.gd"
## 1v1 Catching (#23, Gridiron's C17): you and a rival race to WIN catches off a bot QB's
## contested throws, on the 3v3 field. Practice kind "duel" (menu → Training → 1v1 Catching,
## or `-- --practice=duel`). Offline the rival is a bot; two humans (private lobby) is #698.
##
## A rep starts live with the QB holding the ball. THROW_AT later he throws a THROW_ANGLE arc
## to SPOTS[rep], an offset from the midpoint of the two catchers, so the throw goes wherever
## they drifted. The spots come in mirrored pairs: over a race neither side gets the short end.
## Before the throw the bot rival mirrors you across the middle of the field; RIVAL_REACT after
## it he runs to where the ball comes down. The nearest hands in reach take the ball (World's
## open-catch rule, below), a jump catches it higher, and a catch ends the rep.

const MatchConfig := preload("res://src/sim/match_config.gd")
const Passing := preload("res://src/sim/passing.gd")
const Steer := preload("res://src/sim/ai_steer.gd")
const WIN := 15
const DUEL_LOS := 20.0           # the catchers' start line (3v3 field: 60 yd long)
const SPREAD := 3.0              # each catcher starts this far off the middle
const QB_DEPTH := 6.0            # the QB stands this far behind the start line
const THROW_AT := 1.0            # s into the rep (under the bot QB's own 1.3 s read: he never throws first)
const THROW_ANGLE := 38.0        # degrees: 1.5-1.8 s of hang, so the quicker read wins the race
const RIVAL_REACT := 0.3         # s the bot rival takes to read the throw
## Landing spots off the catchers' midpoint (yd): two contested down the middle, three mirrored pairs.
const SPOTS := [Vector2(0, 11), Vector2(-6, 9), Vector2(6, 9), Vector2(0, 16),
	Vector2(-4, 14), Vector2(4, 14), Vector2(-8, 12), Vector2(8, 12)]

var rival := -1
var score := [0, 0]              # catches: [you, the rival]
var winner := -1                 # -1 racing, 0 you, 1 the rival (components/duel_result.gd shows it)
var spot := Vector2.INF          # where this rep's throw comes down (catch height)
var _thrown_at := -1.0           # play_time of the throw, -1 before it

func build(world, _k: String) -> int:
	kind = "duel"
	MatchConfig.apply_field(world.field, 3)   # the scaled field
	# ponytail: the open-catch rule (ball_flight.gd _try_catch_chaos: nearest hands in reach, either team,
	# no offense/defense contest) is behind this flag. It also lets a catcher throw, but a catch
	# whistles the rep dead on the next tick. A rules key of its own when this mode goes online (#698).
	world.rules["anyone_throws"] = true
	var cx: float = world.field.width / 2.0
	_qb = world.add_two_way(0, R.QB, cx, R.LB, cx).id
	me = world.add_two_way(0, R.WR, cx - SPREAD, R.CB, cx - SPREAD).id
	rival = world.add_two_way(1, R.WR, cx + SPREAD, R.CB, cx + SPREAD).id   # team 1: dressed as the opponent
	return me

func start_rep(world) -> void:
	rep_over = false
	_pause = 0.0
	spot = Vector2.INF
	_thrown_at = -1.0
	world.setup_formation(DUEL_LOS)
	var cx: float = world.field.width / 2.0
	world.get_athlete(_qb).position = Vector2(cx, DUEL_LOS - QB_DEPTH)
	world.get_athlete(me).position = Vector2(cx - SPREAD, DUEL_LOS)
	world.get_athlete(rival).position = Vector2(cx + SPREAD, DUEL_LOS)
	world.start_live_with(_qb)

## The QB stands and delivers; the bot rival shadows you, then chases the ball.
func override_inputs(world, inputs: Dictionary) -> void:
	inputs[_qb] = {"dir": Vector2.ZERO, "sprint": false}
	if world.phase != world.Phase.LIVE:
		return
	var r = world.get_athlete(rival)
	var to := spot
	if spot == Vector2.INF or world.play_time < _thrown_at + RIVAL_REACT:
		var h = world.get_athlete(me)
		to = Vector2(world.field.width - h.position.x, maxf(h.position.y, DUEL_LOS))
	inputs[rival] = Steer.arrive(r, to)

func on_event(n: String, d: Dictionary) -> void:
	if n == "throw":
		spot = d.get("target", spot)
		return
	if rep_over or winner >= 0:
		return
	if n == "catch" or n == "interception":
		var side := 0 if d.get("by", -1) == me else 1
		score[side] += 1
		_end_rep(side == 0)
		last_result = "YOU CAUGHT IT" if side == 0 else "BOT CAUGHT IT"
		if score[side] >= WIN:
			winner = side
			last_result = "YOU WIN" if side == 0 else "BOT WINS"
		else:
			_banner(last_result, "%d – %d" % score, "good" if side == 0 else "miss")
	elif n in ["incomplete", "out_of_bounds", "tackle", "touchdown"]:
		_end_rep(false)
		last_result = "NOBODY CAUGHT IT"

func _end_rep(ok: bool) -> void:
	rep_over = true
	reps += 1
	successes += 1 if ok else 0

## Returns true when the next rep should start (main then calls start_rep).
func tick(world, dt: float) -> bool:
	if world.phase == world.Phase.LIVE:
		if rep_over and world.carrier() != null:
			world._whistle("duel_catch", {"carrier": world.ball.holder_id, "team": world.carrier().team})   # a catch ends the rep
		elif _thrown_at < 0.0 and world.play_time >= THROW_AT and world.ball.is_held_by(_qb):
			_throw(world)
	if winner >= 0:
		return false   # race over: the result screen offers a rematch
	session_t += dt
	if rep_over:
		_pause += dt
		return _pause >= REP_PAUSE
	return false

## THROW_ANGLE arc that comes down through catch height on this rep's spot.
func _throw(world) -> void:
	var qb = world.get_athlete(_qb)
	var mid: Vector2 = (world.get_athlete(me).position + world.get_athlete(rival).position) / 2.0
	var s: Vector2 = SPOTS[_play_i % SPOTS.size()]
	var f = world.field
	var to := Vector2(clampf(mid.x + s.x, 2.0, f.width - 2.0), clampf(mid.y + s.y, qb.position.y + 8.0, f.length - 2.0))
	var a := deg_to_rad(THROW_ANGLE)
	var lo := T.THROW_SPEED_MIN
	var hi := T.THROW_SPEED_MAX
	for i in 40:
		var v := (lo + hi) * 0.5
		if Passing.range_at(v, a, T.RELEASE_HEIGHT, T.CATCH_HEIGHT, world.gravity()) < qb.position.distance_to(to):
			lo = v
		else:
			hi = v
	_play_i += 1
	_thrown_at = world.play_time
	world.throw_dir(_qb, to - qb.position, THROW_ANGLE, inverse_lerp(T.THROW_SPEED_MIN, T.THROW_SPEED_MAX, hi))

func label() -> String:
	return "YOU %d – %d BOT  FIRST TO %d  %s" % [score[0], score[1], WIN, clock_text(session_t)]

func card() -> Array:
	if winner >= 0:
		return ["1V1 CATCHING", "RACE OVER: %s %d – %d" % [last_result, score[0], score[1]]]
	return ["1V1 CATCHING", "RACE THE BOT TO EVERY THROW\nNEAREST HANDS TAKE IT · JUMP TO CATCH IT HIGHER\nFIRST TO %d CATCHES WINS" % WIN]

func status(world) -> String:
	if winner < 0 and not rep_over and world.phase == world.Phase.LIVE:
		if _thrown_at < 0.0:
			return "THROW IN %.1f" % maxf(0.0, THROW_AT - world.play_time)
		return "BEAT HIM TO IT  ·  {snap} JUMPS"   # {snap}: the HUD names the bound key (Controls.fill)
	return last_result

## The result screen's lines: [headline, score and race time].
func result() -> Array:
	return [last_result, "%d – %d  ·  %s" % [score[0], score[1], clock_text(session_t)]]
