extends "res://src/sim/player_motion.gd"
## An athlete on the field: motion + identity + dive/recover state.

enum Role { QB, C, WR, RB, LB, CB, S, OL, DL }
## Stumble tiers (#389). Wire and replay values: keep the order. TRIP (falls) is phase 3 (#391).
enum Stumble { NONE, BOBBLE, STUMBLE, TRIP }
const Tick := preload("res://src/sim/tick.gd")

var id: int = 0
var team: int = 0
var role: Role = Role.WR
var dive_t := 0.0
var recover_t := 0.0
var home_x := 0.0          # formation x for the current side
var off_role: Role = Role.WR
var def_role: Role = Role.LB
var off_x := 0.0
var def_x := 0.0
var engaged_with := -1   # id of blocker (on defender) or defender (on blocker)
var engage_t := 0.0
var immune_t := 0.0
var blocking := false
var reaching := false
var move_charge := 2.0
var move_t := 0.0
var spin_move := false
var jump_t := 0.0         # s left in the air; > 0 while jumping (#379)
var jump_chain_t := 0.0   # s left after landing in which another jump counts as chained
var spin_dir := 0          # -1 left, +1 right: which way the last spin turned (visual)
var emote_cd := 0.0        # taunt rate limit (cosmetic)
var set_lock := false    # pre-snap: held in stance until break_stance (defense)
var stumble_t := 0.0       # s left of a stumble (#389): speed eases back to full as it runs out
var stumble_tier := 0      # Stumble tier while stumble_t > 0
var trip_immune_t := 0.0   # s after a trip in which no new one starts (host-only, not on the wire)
# Line Play 2.0 (#518, src/sim/line_play.gd)
var leverage := 0.0        # engaged pair's bar on the defender: -1 rusher sheds .. +1 blocker pancakes
var last_read := 0         # LinePlay.Outcome of this athlete's last contact read (both sides; 0 = none)
var burst_t := 0.0         # s left of the SHED_BURST speed after beating a block
var juke_side := -1        # #519, on the defender, host-only: his stick side last tick (-1 = not read yet)
var mirror_t := 0.0        # s left of the open mirror window (0 = none)
var mirror_side := 0       # LinePlay.Side the open window wants the blocker on
var read_hist := []         # #840, host-only, kept across plays: his last AI_READ_MEMORY reads (height * 3 + side), what bots counter
var read_reps := 0         # contact reads he has had this match: the rep in a bot's hashed read (src/sim/ai_line_reads.gd)
# Press / jam (#35, src/sim/press.gd), host-only
var jam_ticks := 0         # ticks left of a jam windup (0 = none)
var jam_used := false      # one jam try a play
var jam_serial := 0        # formations set so far (World.setup_formation bumps it): mixes into the bots' hashed jam/release rolls
var jammed := false        # a jam landed on him this play (host-only): the bot QB reads around it (#803)
var jam_held := false      # Grab held last tick: a jam starts on the press, not the hold

func _init(p_id: int = 0, p_team: int = 0, p_role: Role = Role.WR, start: Vector2 = Vector2.ZERO, f = null) -> void:
	super(start, f)
	id = p_id
	team = p_team
	role = p_role
	home_x = start.x
	off_role = p_role
	def_role = p_role
	off_x = start.x
	def_x = start.x

## Switch to this side's role + formation x.
func set_side(on_offense: bool) -> void:
	role = off_role if on_offense else def_role
	home_x = off_x if on_offense else def_x

func is_diving() -> bool:
	return dive_t > 0.0

func is_grounded() -> bool:
	return recover_t > 0.0

func can_act() -> bool:
	return not is_diving() and not is_grounded()

## Turn toward dir without moving (stance-locked athletes can still look around).
func face(dir: Vector2) -> void:
	velocity = Vector2.ZERO
	if dir.length_squared() > 0.0001:
		facing = dir.normalized()

## Length of a stumble of this tier, in s.
static func stumble_time(tier: int) -> float:
	return T.BOBBLE_TIME if tier == Stumble.BOBBLE else T.STUMBLE_TIME

func is_stumbling() -> bool:
	return stumble_t > 0.0

## Speed multiplier from a stumble: the tier's floor right after the trip, easing back to 1.
func stumble_mult() -> float:
	if stumble_t <= 0.0:
		return 1.0
	var lo := T.BOBBLE_FLOOR if stumble_tier == Stumble.BOBBLE else T.STUMBLE_FLOOR
	return lerpf(lo, 1.0, smoothstep(0.0, 1.0, 1.0 - stumble_t / stumble_time(stumble_tier)))

## No spin, dash, dive or jump for STUMBLE_LOCK after a STUMBLE starts. Compared in whole ticks:
## the host's countdown is an accumulated float, the client's is ticks/60 from the snapshot.
func stumble_locked() -> bool:
	return stumble_tier >= Stumble.STUMBLE and roundi(stumble_t * Tick.HZ) > roundi((T.STUMBLE_TIME - T.STUMBLE_LOCK) * Tick.HZ)

## Start a stumble (tackling.gd check_trips decides the tier). A STUMBLE cancels a dash.
func trip(tier: int) -> void:
	stumble_tier = tier
	stumble_t = stumble_time(tier)
	trip_immune_t = T.TRIP_IMMUNE
	if tier >= Stumble.STUMBLE and move_t > 0.0 and not spin_move:
		move_t = 0.0

func start_move(spin: bool, direction: Vector2) -> bool:
	if move_charge < 1.0 or move_t > 0.0 or not can_act() or is_jumping() or stumble_locked():
		return false
	if not direction.is_zero_approx():
		facing = direction.normalized()
	move_charge -= 1.0
	move_t = T.SPIN_TIME if spin else T.DASH_TIME
	spin_move = spin
	blocking = false
	return true

func is_spinning() -> bool:
	return move_t > 0.0 and spin_move

func is_jumping() -> bool:
	return jump_t > 0.0

## 0 at takeoff, 1 at landing (0 when not jumping). For poses that blend into the jump (#361).
func jump_progress() -> float:
	return 1.0 - jump_t / T.JUMP_TIME if jump_t > 0.0 else 0.0

## Feet height in yards: a parabola peaking at JUMP_HEIGHT mid-air.
func jump_height() -> float:
	var k := jump_progress()
	return 4.0 * T.JUMP_HEIGHT * k * (1.0 - k)

## Stamina the next jump would cost: more if chained right after a landing.
func jump_cost() -> float:
	return T.JUMP_CHAIN_STAMINA if jump_chain_t > 0.0 else T.JUMP_STAMINA

## Hop with the current velocity. Not mid-move, mid-air, in a block or without the stamina.
func start_jump() -> bool:
	var cost := jump_cost()
	if not can_act() or move_t > 0.0 or is_jumping() or engaged_with >= 0 or stamina < cost or stumble_locked():
		return false
	stamina -= cost
	blocking = false
	jump_t = T.JUMP_TIME
	return true

func start_dive() -> bool:
	if not can_act() or move_t > 0.0 or is_jumping() or stumble_locked():
		return false
	blocking = false
	dive_t = T.DIVE_TIME
	return true

func reset_state() -> void:
	dive_t = 0.0
	recover_t = 0.0
	engaged_with = -1
	engage_t = 0.0
	immune_t = 0.0
	blocking = false
	reaching = false
	move_t = 0.0
	jump_t = 0.0
	jump_chain_t = 0.0
	stumble_t = 0.0
	stumble_tier = Stumble.NONE
	trip_immune_t = 0.0
	leverage = 0.0
	last_read = 0
	burst_t = 0.0
	juke_side = -1
	mirror_t = 0.0
	jam_ticks = 0
	jam_used = false
	jammed = false
	velocity = Vector2.ZERO

## A dive and the time down after it run out without moving him (the dead ball's holder,
## held at the spot). Same timers as step().
func tick_down_in_place(dt: float) -> void:
	if dive_t > 0.0:
		dive_t = maxf(0.0, dive_t - dt)
		if dive_t <= 0.0:
			recover_t = T.DIVE_RECOVER
	elif recover_t > 0.0:
		recover_t = maxf(0.0, recover_t - dt)

func step(input: Vector2, wants_sprint: bool, dt: float, wants_block := false, speed_scale := 1.0) -> void:
	blocking = wants_block and can_act() and move_t <= 0.0 and not is_jumping()
	emote_cd = maxf(0.0, emote_cd - dt)
	jump_chain_t = maxf(0.0, jump_chain_t - dt)
	var burst := T.SHED_BURST if burst_t > 0.0 else 1.0   # beat a block (#518): this tick still bursts
	burst_t = maxf(0.0, burst_t - dt)
	# Stumble (#389): this tick runs at the multiplier from before the countdown, so the first
	# tick after a trip is at the tier's floor and the last one lands back on full speed.
	var stumble_scale := stumble_mult()
	if stumble_tier >= Stumble.STUMBLE and stumble_t > 0.0:
		wants_sprint = false
	trip_immune_t = maxf(0.0, trip_immune_t - dt)
	if stumble_t > 0.0:
		stumble_t -= dt
		if stumble_t <= 0.0001:   # float countdown: never leave a sliver of a stumble behind
			stumble_t = 0.0
			stumble_tier = Stumble.NONE
	if dive_t > 0.0:
		dive_t -= dt
		velocity = facing * (T.DIVE_SPEED * speed_scale)
		position = field.clamp_playable(position + velocity * dt)
		if dive_t <= 0.0:
			dive_t = 0.0
			recover_t = T.DIVE_RECOVER
		return
	if recover_t > 0.0:
		jump_t = 0.0   # knocked down mid-air (fumble hit): the jump is over
		move_t = 0.0   # and so is a dash or spin: it doesn't resume after the get-up (#463)
		recover_t = maxf(0.0, recover_t - dt)
		velocity = velocity.move_toward(Vector2.ZERO, T.DECEL * 2.0 * dt)
		position = field.clamp_playable(position + velocity * dt)
		return
	if jump_t > 0.0:
		# Committed: keep the takeoff velocity, no steering; land straight back into the run.
		position = field.clamp_playable(position + velocity * dt)
		jump_t = maxf(0.0, jump_t - dt)
		last_sprinting = false
		if jump_t <= 0.0:
			jump_chain_t = T.JUMP_CHAIN_WINDOW
		return
	if move_t > 0.0:
		velocity = facing * ((T.SPIN_SPEED if spin_move else T.DASH_SPEED) * speed_scale * stumble_scale)
		position = field.clamp_playable(position + velocity * dt)
		move_t = maxf(0.0, move_t - dt)
		last_sprinting = false
		return
	var reach_scale := T.CATCH_REACH_SPEED_SCALE if reaching else 1.0
	super.step(input, wants_sprint, dt, blocking, speed_scale * stumble_scale * burst * reach_scale)
