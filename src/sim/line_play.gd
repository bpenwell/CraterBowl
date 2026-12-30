extends RefCounted
## Line Play 2.0 (umbrella #15, design docs/design/line-play-v2.md). Pure, deterministic.
## #518 contact read: when a block forms, both athletes' height (Low input / jumping / neither)
## and side (move dir across the blocker->rusher axis) decide the opening hit.
## World only calls in (`World._step_blocks` -> `contact`); constants live in tuning.gd.

const T := preload("res://src/sim/tuning.gd")
const LineAI := preload("res://src/sim/ai_line.gd")
const ReadAI := preload("res://src/sim/ai_line_reads.gd")

## Height at contact. LOW beats MID, MID beats HIGH, HIGH beats LOW.
enum Height { MID, LOW, HIGH }
## Side in the blocker's frame (his left / right as he faces the rusher).
enum Side { MIDDLE, LEFT, RIGHT }
## Read outcome. Wire value (3 bits in the snapshot): keep the order, 0 = no read yet.
enum Outcome { NONE, WIN, TIE, CHOP, FLIP, HURDLE, SLIP }
## Blocking mode from the play call (#520 wires it up). In ANCHOR a blocker's LOW reads as MID.
enum Mode { DRIVE, ANCHOR }

const LABELS := ["", "WIN", "TIE", "CHOP", "FLIP", "HURDLE", "BEAT"]   # contact cue text (#523)

## An athlete's height at contact. In the air is HIGH even with Low held: he can't chop mid-jump.
static func height(low: bool, jumping: bool) -> int:
	if jumping:
		return Height.HIGH
	return Height.LOW if low else Height.MID

## The side `move_dir` takes across the blocker->rusher `axis` (unit), in the blocker's frame.
## A rusher standing still (speed < ENGAGE_FOE_MOVING) reads MIDDLE: the side game needs commitment.
static func side(move_dir: Vector2, axis: Vector2, speed: float = INF) -> int:
	if speed < T.ENGAGE_FOE_MOVING:
		return Side.MIDDLE
	var across := move_dir.dot(Vector2(axis.y, -axis.x))   # + = the blocker's right
	if absf(across) < T.READ_SIDE_DEADZONE:
		return Side.MIDDLE
	return Side.RIGHT if across > 0.0 else Side.LEFT

static func beats(a: int, b: int) -> bool:
	return (a == Height.LOW and b == Height.MID) or (a == Height.MID and b == Height.HIGH) \
		or (a == Height.HIGH and b == Height.LOW)

## The opening hit. Height first; on equal height the rusher wins only by going to a side the
## blocker isn't on, else it's a tie.
static func read(blocker_height: int, blocker_side: int, rusher_height: int, rusher_side: int, mode: int = Mode.DRIVE) -> int:
	var bh := blocker_height
	if mode == Mode.ANCHOR and bh == Height.LOW:
		bh = Height.MID   # pass pro: no chop
	if bh != rusher_height:
		if beats(bh, rusher_height):
			if rusher_height == Height.HIGH:
				return Outcome.FLIP
			return Outcome.CHOP if bh == Height.LOW else Outcome.WIN
		return Outcome.HURDLE if rusher_height == Height.HIGH and bh == Height.LOW else Outcome.SLIP
	if rusher_side != Side.MIDDLE and rusher_side != blocker_side:
		return Outcome.SLIP
	return Outcome.TIE

## Does this outcome start an engagement (a grab)?
static func grabs(outcome: int) -> bool:
	return outcome == Outcome.WIN or outcome == Outcome.TIE

## Leverage bar at the grab: the read's winner starts ahead.
static func start_leverage(outcome: int) -> float:
	return T.READ_WIN_LEVERAGE if outcome == Outcome.WIN else 0.0

## Read blocker `b` against rusher `d` from their live state and this tick's inputs. A bot lineman
## (input tagged `ReadAI.KEY` with his team's difficulty profile) brings the height and side
## `ReadAI.choose` picks (#840, #902); both sides' reads are remembered for the bots' next picks.
static func read_pair(b, d, b_input: Dictionary, d_input: Dictionary, mode: int = Mode.DRIVE) -> int:
	var axis: Vector2 = (d.position - b.position).normalized()
	var bhs := [height(b_input.get("low", false) == true, b.is_jumping()), side(b_input.get("dir", Vector2.ZERO), axis)]
	var rhs := [height(d_input.get("low", false) == true, d.is_jumping()),
		side(d_input.get("dir", Vector2.ZERO), axis, d.velocity.length())]
	if mode == Mode.ANCHOR and bhs[0] == Height.LOW:
		bhs[0] = Height.MID   # pass pro reads a LOW blocker as MID (`read`): remember what counted
	if b_input.has(ReadAI.KEY):
		bhs = ReadAI.choose(b, d, true, mode, bhs, b_input[ReadAI.KEY])
	if d_input.has(ReadAI.KEY):
		rhs = ReadAI.choose(d, b, false, mode, rhs, d_input[ReadAI.KEY])
	ReadAI.remember(b, bhs[0], bhs[1])
	ReadAI.remember(d, rhs[0], rhs[1])
	return read(bhs[0], bhs[1], rhs[0], rhs[1], mode)

## Apply a read to the pair. Returns true when they engage (grab); the caller links them.
## Chop / flip knock the rusher down; hurdle grounds the blocker; slip and hurdle free the rusher
## with SHED_BURST and the usual immunity, and the beaten blocker can't re-engage for a while.
static func apply(outcome: int, b, d) -> bool:
	b.last_read = outcome
	d.last_read = outcome
	match outcome:
		Outcome.WIN, Outcome.TIE:
			d.leverage = start_leverage(outcome)
			d.juke_side = -1
			d.mirror_t = 0.0
			return true
		Outcome.CHOP:
			d.recover_t = T.CHOP_DOWN
		Outcome.FLIP:
			d.recover_t = T.FLIP_DOWN
		Outcome.HURDLE, Outcome.SLIP:
			d.burst_t = T.SHED_BURST_TIME
			d.immune_t = T.BLOCK_IMMUNITY
			b.immune_t = T.BLOCKER_BEATEN
			if outcome == Outcome.HURDLE:
				b.recover_t = T.CHOP_MISS_DOWN
	return false

# ---- #519 leverage bar: the rusher jukes, the blocker mirrors ----

## What the bar did this tick.
enum Bar { HOLD, SHED, PANCAKE }

## Which side of the blocker axis a stick points, counting only a firm push (JUKE_MIN) across it.
static func stick_side(dir: Vector2, axis: Vector2) -> int:
	var across := dir.dot(Vector2(axis.y, -axis.x))
	if absf(across) < T.JUKE_MIN:
		return Side.MIDDLE
	return Side.RIGHT if across > 0.0 else Side.LEFT

## One tick of an engaged pair's bar (stored on the defender `d`). A juke is the rusher's stick
## reaching a side it wasn't on last tick; it opens a MIRROR_WINDOW. The blocker's stick on the
## same side inside the window: +MIRROR_GAIN. The window running out: -JUKE_GAIN. A new juke
## while a window is open settles the old one as missed first. `bias` is the passive drift per
## second (run/pass modes, #520). Returns SHED at -1, PANCAKE at +1, else HOLD.
static func struggle(b, d, b_input: Dictionary, d_input: Dictionary, dt: float, bias: float = 0.0) -> int:
	var axis: Vector2 = (d.position - b.position).normalized()
	var r_side := stick_side(d_input.get("dir", Vector2.ZERO), axis)
	if d.juke_side >= 0 and r_side != Side.MIDDLE and r_side != d.juke_side:
		if d.mirror_t > 0.0:
			d.leverage -= T.JUKE_GAIN
		d.mirror_t = T.MIRROR_WINDOW
		d.mirror_side = r_side
	d.juke_side = r_side
	if d.mirror_t > 0.0:
		var matched: bool = LineAI.mirrors(b, d, b_input) if b_input.has(LineAI.MIRROR_PROFILE) \
			else stick_side(b_input.get("dir", Vector2.ZERO), axis) == d.mirror_side
		if matched:
			d.leverage += T.MIRROR_GAIN
			d.mirror_t = 0.0
		else:
			d.mirror_t = maxf(0.0, d.mirror_t - dt)
			if d.mirror_t <= 0.0:
				d.leverage -= T.JUKE_GAIN
	d.leverage = clampf(d.leverage + bias * dt, -1.0, 1.0)
	if d.leverage <= -1.0:
		return Bar.SHED
	if d.leverage >= 1.0:
		return Bar.PANCAKE
	return Bar.HOLD

## Seconds down for a pancake that filled the bar in `fill_t` engaged seconds: faster = longer,
## easing to PANCAKE_DOWN_MIN at the block mode's whole hold (`hold(mode)`, #531).
static func pancake_down(fill_t: float, mode: int) -> float:
	var k := clampf(inverse_lerp(T.PANCAKE_FAST_FILL, hold(mode), fill_t), 0.0, 1.0)
	return lerpf(T.PANCAKE_DOWN_MAX, T.PANCAKE_DOWN_MIN, k)

## End the block on a full bar. The caller (World) has already released a SHED the usual way
## (immunity, BLOCKER_BEATEN); the rusher also gets the burst. A PANCAKE floors the rusher and
## costs the blocker nothing: no BLOCKER_BEATEN, he can block again at once. `mode` sets the hold
## the pancake's down-time scales on.
static func finish(bar: int, b, d, mode: int) -> void:
	if bar == Bar.SHED:
		d.burst_t = T.SHED_BURST_TIME
	elif bar == Bar.PANCAKE:
		d.recover_t = pancake_down(d.engage_t, mode)
		d.engaged_with = -1
		b.engaged_with = -1
		d.immune_t = T.BLOCK_IMMUNITY
	d.mirror_t = 0.0

## Leverage on the wire: 5 bits, 0..30 across [-1, 1] (#519); even steps so 0 and +-0.4 are exact.
const LEVERAGE_STEPS := 30

static func quantize_leverage(v: float) -> int:
	return clampi(roundi((v + 1.0) * 0.5 * LEVERAGE_STEPS), 0, LEVERAGE_STEPS)

static func dequantize_leverage(q: int) -> float:
	return float(q) / LEVERAGE_STEPS * 2.0 - 1.0

# ---- #520 run / pass block modes (from the play call) ----

## DRIVE on a run call; ANCHOR on a pass call, kicks, returns and Chaosball (`World.block_mode`).
static func mode_for(run_call: bool) -> int:
	return Mode.DRIVE if run_call else Mode.ANCHOR

## Seconds an engagement lasts before the neutral release.
static func hold(mode: int) -> float:
	return T.DRIVE_HOLD if mode == Mode.DRIVE else T.ANCHOR_HOLD

## Fraction of the rusher's displacement taken from the blocker while engaged.
static func drive(mode: int) -> float:
	return T.DRIVE_BLOCK_DRIVE if mode == Mode.DRIVE else T.BLOCK_DRIVE

## Passive leverage drift per second (`struggle`'s bias): a run block leans toward the pancake.
static func bar_bias(mode: int) -> float:
	return T.DRIVE_BAR_BIAS if mode == Mode.DRIVE else 0.0

## This tick's slide of an engaged pair along the blocker->rusher axis; the caller moves both by
## it. DRIVE: the blocker drives the rusher back DRIVE_PUSH yd/s. ANCHOR: the blocker gives
## ANCHOR_GIVE yd/s, scaled by how hard the rusher's stick pushes into him (a rusher who isn't
## rushing doesn't move him).
static func slide(b, d, d_input: Dictionary, mode: int, dt: float) -> Vector2:
	var axis: Vector2 = (d.position - b.position).normalized()
	if mode == Mode.DRIVE:
		return axis * T.DRIVE_PUSH * dt
	var push := clampf(-axis.dot(d_input.get("dir", Vector2.ZERO)), 0.0, 1.0)
	return axis * -T.ANCHOR_GIVE * push * dt
