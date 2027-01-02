extends "res://src/game/component.gd"
## #477: the kicker's run-up before a kickoff, a field goal or a PAT. View only, like
## body_spacing.gd: the sim still kicks from the kicker's own spot on the tick it always did.
## This draws him up to START behind that spot and brings him in, so on the kick tick he stands
## on his own spot, where the swing (#424) starts and meets the ball (the tee a stride ahead,
## kick_art.gd, or his own hands on a field goal).
## When the kick comes is known for a bot: a bot-run kickoff goes when the play clock runs out,
## a field goal SNAP_TIME + AI_KICK_HOLD after the snap, and the run-up ends on that tick. A
## human kicks on the press, which nothing can foresee: his run-up starts with the kickoff's play
## clock or the snap, as early as it can, and he waits set at the ball. A press before he gets
## there blends the rest out over a few frames (CUT_K).
## Replays show the recorded swing (replay_anim.gd), not a run-up.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const AI := preload("res://src/sim/ai.gd")
const KickArt := preload("res://src/game/kick_art.gd")

## Where the run-up starts, from the spot he kicks from, in view space (kicks travel -z: +z is
## behind him, -x to his left). A kickoff comes in soccer style from behind and to the left of
## the tee; a field goal straight back, since he holds the ball himself.
const START := {"kickoff": Vector3(-0.7, 0.0, 2.0), "fg": Vector3(0.0, 0.0, 1.2)}
const KICKOFF_TIME := 0.6   # s: two strides
const CUT_K := 25.0         # 1/s: what's left of a run-up the kick cut short blends out (~0.12 s)

var kicker := -1             # athlete id while his kick is coming, else -1
var kind := ""               # "kickoff" or "fg"
var lead := 0.0              # s the lead-in has run: the play clock since the kickoff lined up, or the play since the snap
var bot_run := false         # nobody human on the kicking team: the play clock kicks it off
var offset := Vector3.ZERO   # the drawn offset from his sim spot this frame
var _view := -1              # whose view `offset` moves (it outlives the kick while it blends out)
var _clock := -INF           # the play clock last tick

## How long the run-up takes (s). A field goal's spans the snap to a bot's kick.
static func run_time(k: String) -> float:
	return KICKOFF_TIME if k == "kickoff" else T.SNAP_TIME + T.AI_KICK_HOLD["fg"]

## Seconds until the kick, as far as the view can know; <= 0: it can come now. A bot-run kickoff
## goes on the tick its play clock runs out (clock.gd), a bot field goal on the tick after the
## play has run its hold (ai_kick.gd reads world.play_time, which `lead` adds up the same way).
## Near the kick the ticks are counted with the sim's own float steps, so the run-up lands on
## the kick's tick, not one early where a sum like 0.5 comes out a hair short.
static func eta(k: String, lead_s: float, play_clock: float, bots: bool) -> float:
	if not bots:
		return run_time(k) - lead_s   # a human: in over run_time, then set at the ball
	var n := 0
	if k == "kickoff":
		if play_clock > KICKOFF_TIME + 0.1:
			return play_clock
		while play_clock > 0.0:
			play_clock = maxf(0.0, play_clock - Tick.DT)
			n += 1
		return n * Tick.DT
	n = 1
	while lead_s < run_time(k):
		lead_s += Tick.DT
		n += 1
	return n * Tick.DT

## His drawn offset from his sim spot `t` s before the kick: START until the run-up, then in from
## rest, reaching the plant (zero) at three quarters of his top speed.
static func offset_at(k: String, t: float) -> Vector3:
	var p := clampf(1.0 - t / run_time(k), 0.0, 1.0)
	return START[k] * (1.0 - p * p * (2.0 - p))

func on_configure() -> void:
	kicker = -1
	_view = -1
	offset = Vector3.ZERO

## Per tick: whose kick is coming, and how long its lead-in has run.
func on_render() -> void:
	var w = ctx.world
	var clock: float = ctx.series.clock.play_clock
	var k = w.kicker()
	kicker = -1
	if KickArt.ball_on_tee(w):
		kind = "kickoff"
		kicker = w.ball.holder_id
		lead += Tick.DT if clock < _clock else 0.0   # only while the play clock runs: not under the coin toss
	elif w.kick_play == "fg" and not w.kicked and k != null and w.phase != w.Phase.DEAD \
			and (w.phase == w.Phase.PRESNAP or w.snap_in_flight() or w.ball.is_held_by(k.id)):
		kind = "fg"
		kicker = k.id
		lead = lead + Tick.DT if w.phase == w.Phase.LIVE else 0.0
	else:
		lead = 0.0
	_clock = clock
	if kicker >= 0:
		bot_run = AI.offense_is_bot(w, ctx.humans())
		_view = kicker

func on_frame(delta: float) -> void:
	if ctx.replay_active or _view < 0 or _view >= ctx.views.size():
		return
	if kicker >= 0:
		var f := Engine.get_physics_interpolation_fraction()   # views are drawn (1 - f) ticks behind the sim
		offset = offset_at(kind, eta(kind, lead, _clock, bot_run) + (1.0 - f) * Tick.DT)
	else:
		offset *= exp(-CUT_K * delta)   # kicked before he got there, or the play is over
		if offset.length_squared() < 1e-6:
			offset = Vector3.ZERO
			_view = -1
			return
	ctx.views[_view].position += offset   # interpolate() set his sim spot this frame: it never piles up
