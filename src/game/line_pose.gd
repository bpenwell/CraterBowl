extends RefCounted
## View-side Line Play 2.0 clips (#522) for player.gd: one readable clip per contact-read outcome
## (grab, chop, hurdle, flip) and for the leverage bar's pancake and shed. Lives here so player.gd
## (a shared switchboard, over its size budget #405) only calls in.
##
## The clip comes from synced athlete state only (kind_of): last_read, engaged_with, recover_t,
## burst_t, leverage and jump_t are all in the snapshot (protocol.gd), so a host, a joiner and a
## replay (Replay.F_LINE_SHIFT bits, recorded from the same kind_of) show the same thing. No world
## event is needed: a client that joins mid-play sees the clip from wherever the state is.
## Design: docs/design/line-play-v2.md Phase 6; behaviour: docs/features/line-play.md.

const T := preload("res://src/sim/tuning.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const Replay := preload("res://src/sim/replay.gd")

## What an athlete shows. The *ED / BEATEN kinds are the one the read went against.
## Wire value (Replay.F_LINE bits, 4 bits): append only.
enum Kind { NONE, GRAB, CHOP, CHOPPED, HURDLE, HURDLED, FLIP, FLIPPED, PANCAKE, PANCAKED, SHED, BEATEN }
const NAMES := ["", "grab", "chop", "chopped", "hurdle", "hurdled", "flip", "flipped", "pancake", "pancaked", "shed", "beaten"]

## A blocker's clip (chop, flip, pancake, beaten) needs its rusher showing the matching result
## this close (yd). The read leaves no link between them, only the shared last_read.
const NEAR := 3.0
## |leverage| at least this on a rusher whose block just ended: the bar finished it (pancake / shed).
## Quantised on the wire to 1/15 steps, so a full bar arrives as exactly +-1.
const FULL := 0.9
## A rusher (CHOPPED) or the hurdled blocker (HURDLED) is this long in its opening clip before
## lying prone (player.gd _lie_prone, which also pushes him up as recovery ends).
const CHOP_DIVE := 0.35     # s: the blocker's head-first dive at the knees (Roll launch, held)
const CHOP_RISE := 0.45     # s: then up through Crouch_Idle
const CHOP_SINK := 0.55     # m: the dive rides this much lower than the dive clip's launch
const ROLL_FROM := 0.12     # s into Roll: the chopped rusher pitches over the blocker...
const ROLL_TIME := 0.42     # s: ...and rolls onto his front
const HURDLE_LAND := 0.35   # s of NinjaJump_Land after the hurdle comes down
const HURDLE_TUCK := 0.45   # rad: forward lean at the top of the hurdle
const FLIP_TIME := 0.55     # s: the caught jumper's backflip
const FLIP_PIVOT := 0.9     # m: he turns over about his hips, not his feet
const FLIP_LIFT := 0.8      # m: and goes up this high doing it
const HEAVE_TIME := 0.6     # s: the blocker's scoop (FLIP) or drive-through (PANCAKE)
const SQUASH := 0.22        # pancaked: body squashed this much at the slam, then springs back
const SHED_TIME := 0.5      # s: the shed / slip burst (SHED_BURST_TIME)
const BEATEN_TIME := 0.5    # s: the beaten blocker staggers back
const GETUP_LEFT := 0.7     # s of recovery left: get up (player.gd uses the same for knockdowns)
## Grab lean (rad): both lean in; the side the bar favours leans further, the other is stood up.
const LEAN_BASE := 0.17
const LEAN_GAIN := 0.2
const EDGE_K := 10.0
const NO_ATHLETES := []

var kind: int = Kind.NONE
var t := 0.0        # s the view has shown this kind (display rate)
var edge := 0.0     # grab: smoothed bar from this athlete's side, + winning
var _air := false   # hurdle: still in the air (jump_pose for live views)

## Kinds an athlete shows from its own state alone.
static func _own(a) -> int:
	if a.engaged_with >= 0:
		return Kind.GRAB
	var r := int(a.last_read)
	var down: bool = a.is_grounded()
	match r:
		LinePlay.Outcome.CHOP:
			return Kind.CHOPPED if down else Kind.NONE
		LinePlay.Outcome.FLIP:
			return Kind.FLIPPED if down else Kind.NONE
		LinePlay.Outcome.HURDLE:
			if down:
				return Kind.HURDLED
			return Kind.HURDLE if a.is_jumping() or a.burst_t > 0.0 else Kind.NONE
		LinePlay.Outcome.SLIP:
			return Kind.SHED if a.burst_t > 0.0 and not down else Kind.NONE
		LinePlay.Outcome.WIN, LinePlay.Outcome.TIE:
			if down and a.leverage >= FULL:
				return Kind.PANCAKED
			if not down and a.burst_t > 0.0 and a.leverage <= -FULL:
				return Kind.SHED
	return Kind.NONE

## The clip `a` shows now, from synced state. `athletes`: everyone (a blocker finds his rusher).
static func kind_of(a, athletes: Array) -> int:
	if a == null or not ("last_read" in a) or int(a.last_read) == LinePlay.Outcome.NONE:
		return Kind.NONE
	var own := _own(a)
	if own != Kind.NONE or a.is_grounded():
		return own
	match int(a.last_read):
		LinePlay.Outcome.CHOP:
			return Kind.CHOP if _beside(a, athletes, Kind.CHOPPED) else Kind.NONE
		LinePlay.Outcome.FLIP:
			return Kind.FLIP if _beside(a, athletes, Kind.FLIPPED) else Kind.NONE
		LinePlay.Outcome.SLIP:
			return Kind.BEATEN if _beside(a, athletes, Kind.SHED) else Kind.NONE
		LinePlay.Outcome.WIN, LinePlay.Outcome.TIE:
			if _beside(a, athletes, Kind.PANCAKED):
				return Kind.PANCAKE
			return Kind.BEATEN if _beside(a, athletes, Kind.SHED) else Kind.NONE
	return Kind.NONE

## An opponent within NEAR with the same read shows `want`.
static func _beside(a, athletes: Array, want: int) -> bool:
	for o in athletes:
		if o.team != a.team and int(o.last_read) == int(a.last_read) and o.position.distance_to(a.position) < NEAR and _own(o) == want:
			return true
	return false

## Per render frame. Live (`replay_flags` < 0): kind_of the athlete; a replay: the recorded bits.
## `world`: the sim world (or a client's copy), null for menu / POTG stubs.
func update(a, world, replay_flags: int, air: bool, delta: float) -> void:
	var athletes: Array = world.athletes if world != null else NO_ATHLETES
	var k: int = Replay.line_kind_of(replay_flags) if replay_flags >= 0 else kind_of(a, athletes)
	if k != kind:
		kind = k
		t = 0.0
	else:
		t += delta
	_air = air if replay_flags < 0 else t < T.JUMP_TIME * 0.75   # replays have no jump yet (#380)
	var e := 0.0
	if kind == Kind.GRAB and replay_flags < 0:
		# The bar lives on the rusher; the blocker's own leverage stays 0, so this is the bar
		# from a's side either way.
		var p = _find(athletes, a.engaged_with)
		e = -a.leverage if a.leverage != 0.0 or p == null else p.leverage
	edge = lerpf(edge, e, 1.0 - exp(-EDGE_K * delta)) if kind == Kind.GRAB else 0.0

static func _find(athletes: Array, id: int):
	for o in athletes:
		if o.id == id:
			return o
	return null

## Is the view rolling through Roll on purpose (player.gd otherwise holds Roll at the dive launch)?
func rolling() -> bool:
	return kind == Kind.CHOPPED and t < ROLL_TIME

## Play this kind's clip on `view` (player.gd). `down_left`: s of recovery left (live recover_t;
## a replay passes INF and gets up when the recording does). False: nothing to show, or the
## one-shot is over and the view's usual clips take back over.
func play(view, down_left: float) -> bool:
	match kind:
		Kind.CHOP, Kind.HURDLED:
			if t < CHOP_DIVE:
				view._play(view.DIVE_CLIP, 0.06, view.DIVE_RATE)
			elif kind == Kind.HURDLED:
				view._lie_prone(down_left, 0.0)   # face down where the hurdler left him, then up
			elif t < CHOP_DIVE + CHOP_RISE:
				view._play("Crouch_Idle", 0.12)
			else:
				return false
		Kind.CHOPPED:
			if t < ROLL_TIME:
				view._play("Roll", 0.06, 1.0, ROLL_FROM)
			else:
				view._lie_prone(down_left, 0.0)
		Kind.HURDLE:
			if _air:
				var up := t < 0.12
				view._play("u2/NinjaJump_Start" if up else "u2/NinjaJump_Idle", 0.05, 1.8 if up else 1.0)
			elif t < T.JUMP_TIME + HURDLE_LAND:
				view._play("u2/NinjaJump_Land", 0.06, 1.8, 0.1)
			else:
				return false
		Kind.FLIPPED, Kind.PANCAKED:
			if down_left < GETUP_LEFT:
				view._play("u2/LayToIdle", 0.15, 1.6)   # starts face-up, as Hit_Knockback ends
			else:
				view._play("u2/Hit_Knockback", 0.04, 1.2 if kind == Kind.FLIPPED else 1.7)
		Kind.FLIP, Kind.PANCAKE:
			if t >= HEAVE_TIME:
				return false
			view._play("u2/Sword_Regular_A" if kind == Kind.FLIP else "u2/Sword_Dash", 0.06, 1.0 if kind == Kind.FLIP else 1.3)
		Kind.SHED:
			if t >= SHED_TIME:
				return false
			view._play("u2/Shield_Dash", 0.06, 1.4)
		Kind.BEATEN:
			if t >= BEATEN_TIME:
				return false
			view._play("u2/Idle_Shield_Break", 0.06, 1.6)
		_:
			return false   # NONE; GRAB keeps the view's push layer over its legs
	return true

## Procedural tweaks on the body node (after player.gd sets its base pose for the frame).
## Forward pitch is negative rotation.x (the body faces -Z).
func apply_body(body: Node3D) -> void:
	var squash := 1.0
	match kind:
		Kind.GRAB:
			body.rotation.x -= LEAN_BASE + LEAN_GAIN * edge
		Kind.CHOP, Kind.HURDLED:
			if t < CHOP_DIVE + 0.15:
				body.position.y -= CHOP_SINK * clampf(t / 0.12, 0.0, 1.0) * clampf((CHOP_DIVE + 0.15 - t) / 0.15, 0.0, 1.0)
		Kind.HURDLE:
			if _air:
				body.rotation.x -= HURDLE_TUCK * sin(PI * clampf(t / T.JUMP_TIME, 0.0, 1.0))
		Kind.FLIPPED:
			if t < FLIP_TIME:
				var k := t / FLIP_TIME
				var a := TAU * ease(k, -1.8)   # backflip: front comes up and over
				body.rotation.x += a
				body.position += Vector3(0.0, FLIP_PIVOT * (1.0 - cos(a)) + FLIP_LIFT * sin(PI * k), -FLIP_PIVOT * sin(a))
		Kind.PANCAKED:
			if t > 0.2 and t < 0.6:
				squash = 1.0 - SQUASH * sin(PI * (t - 0.2) / 0.4)
		Kind.PANCAKE:
			if t < HEAVE_TIME:
				body.rotation.x -= 0.35 * sin(PI * t / HEAVE_TIME)   # drives through him
		Kind.SHED:
			if t < SHED_TIME:
				body.rotation.x -= 0.35 * (1.0 - t / SHED_TIME)   # bursts out low
		Kind.BEATEN:
			if t < BEATEN_TIME:
				body.rotation.x += 0.25 * sin(PI * t / BEATEN_TIME)   # knocked back on his heels
	body.scale = Vector3(1.0 + (1.0 - squash) * 0.5, squash, 1.0 + (1.0 - squash) * 0.5)
