extends "res://src/game/component.gd"
## Impact juice (#38): a big hit (a tackle at sfx.gd BIG_HIT_SPEED, #876) or a strip holds the picture
## for a beat (hit-stop) and kicks the camera (shake); a touchdown or an interception only kicks it (no
## impact to hold on). An ordinary tackle gets neither: the carrier's own contact freeze (tackle_fall.gd
## HIT_STOP) is his alone.
##
## View-only, so online play, replays and determinism are untouched:
## - The hit-stop holds the drawn athletes and ball where they were: each view stops processing (clips,
##   skeleton, pose layers) and is put back on its held transform every frame, after main interpolated
##   it and before anything follows it (camera, rings, name tags, body_spacing.gd leaves held views
##   alone). Only main's frame loop pins them (on_frame): a test that places the views by hand with
##   main's process off keeps its placement. The 60 Hz sim never waits, and neither do the calls main
##   makes on a view each tick (sync, the celebration clock). When the hold lets go, the views pick
##   the sim up where it is now: a dead ball has stopped everyone, so only a live turnover catches
##   up, under a yard.
##   A falling view (the tackled carrier) is never held, and one that goes down during a hold is let go
##   at once: tackle_fall.gd freezes his contact frame itself, replay_fall.gd records his fall from the
##   drawn skeleton (a held one draws nothing, so the replay's fall would start late and jump), and
##   its ragdoll aims the hit from where he is (moving him back made the impulse NaN, #1026).
##   A held view's clips resume where they stopped, a hold's length behind the sim: only locomotion
##   and tackler dives, whose replays come from the sim frames.
## - The shake is an offset in the camera's own plane on top of wherever main put the camera, decaying
##   by 1 - exp(-k*dt), a fixed wobble in its own clock (so a capture repeats).
## World events drive both, so online clients get the same. Nothing under an instant replay (#567).
## Settings → Camera "Screen shake and hit-stop" (ctx.screen_shake) turns both off. Cost: an early
## return a frame at rest; up to 15 transforms a frame while a hold lasts.

## What each moment kicks: [hit-stop (s), shake (yd)]. A tackle is "big_hit" only at BIG_HIT_SPEED.
const KICKS := {
	"big_hit": [0.10, 0.15],
	"touchdown": [0.0, 0.10],      # no hold: the scorer's celebration clip is replayed on the sim clock
	"interception": [0.0, 0.08],
	"fumble": [0.07, 0.08],        # live: short, so the catch-up stays small
}
const SHAKE_K := 8.0                  # 1/s: 6% of the kick is left after 0.35 s
const SHAKE_HZ := Vector2(17.0, 13.0) # sideways / vertical wobble
const SETTLED := 0.002                # yd: a shake this small is over

var stop_left := 0.0   # s of hit-stop left
var shake := 0.0       # shake amplitude now (yd)
var shake_t := 0.0     # s since the last kick: the wobble's phase
var kicks := {}        # moment -> times it kicked (tests read it)
var frozen := false    # tests: the hold and the shake stay as they are (no clock) for a capture
var _held := []        # [node, transform, process_mode] for this hold
var _framed := false   # main ran on_frame this frame (so the ball gets pinned after presentation.gd too)
var _applied := Vector3.ZERO   # the offset added to the camera last frame, and where that left it:
var _cam_at := Vector3.INF     # if nobody moved the camera since, take it off before the next one

## The moment world event `n` is: "big_hit" for a tackle at BIG_HIT_SPEED, "" for any other tackle.
static func moment(n: String, big_hit: bool) -> String:
	return ("big_hit" if big_hit else "") if n == "tackle" else n

## What moment `m` kicks, [hit-stop s, shake yd]: nothing for an ordinary tackle ("") or with the setting off.
static func kick_for(m: String, on: bool) -> Array:
	return KICKS.get(m, [0.0, 0.0]) if on else [0.0, 0.0]

## The shake `dt` s later: the same at any frame rate, exactly 0 once it's below SETTLED.
static func decay(amp: float, dt: float) -> float:
	var a := amp * exp(-SHAKE_K * dt)
	return a if a >= SETTLED else 0.0

## The camera offset (camera axes, yd) at amplitude `amp`, `t` s into the shake.
static func offset(amp: float, t: float) -> Vector3:
	return Vector3(sin(TAU * SHAKE_HZ.x * t), sin(TAU * SHAKE_HZ.y * t + 1.7), 0.0) * amp

func _ready() -> void:
	name = "Juice"

func on_configure() -> void:
	release()   # the old views are gone
	shake = 0.0

func on_world_event(n: String, d: Dictionary) -> void:
	if ctx.replay_active:
		return
	var m := moment(n, n == "tackle" and ctx.sfx != null and ctx.sfx.is_big_hit(n, d))
	var k := kick_for(m, ctx.screen_shake)
	if k[1] <= 0.0:
		return
	kicks[m] = kicks.get(m, 0) + 1
	shake = maxf(shake, k[1])
	shake_t = 0.0
	if k[0] <= 0.0:
		return
	if _held.is_empty():
		_hold()
	stop_left = maxf(stop_left, k[0])

func _hold() -> void:
	var nodes: Array = ctx.views.filter(func(v): return not falling(v))
	if ctx.ball_view != null:
		nodes.append(ctx.ball_view)
	for n in nodes:
		_held.append([n, n.transform, n.process_mode])
		n.process_mode = Node.PROCESS_MODE_DISABLED

## True while view `v` goes down (tackle_fall.gd, its ragdoll included).
static func falling(v: Node) -> bool:
	return v.has_method("is_falling") and v.is_falling()

## Let go of the hold: everything held runs again.
func release() -> void:
	for h in _held:
		if is_instance_valid(h[0]):
			h[0].process_mode = h[2]
	_held.clear()
	stop_left = 0.0

## True while the hit-stop holds the picture.
func holding() -> bool:
	return not _held.is_empty()

## Puts the held views back; one that went down since the hold began runs again, where it is.
func _put_back() -> void:
	for h in _held.duplicate():
		if not is_instance_valid(h[0]):
			continue
		if falling(h[0]):
			h[0].process_mode = h[2]
			_held.erase(h)
		else:
			h[0].transform = h[1]

## Per frame, right after main interpolated the views (this component registers first).
func on_frame(_delta: float) -> void:
	_put_back()
	_framed = true

## After main and presentation.gd placed the camera and the ball this frame. The hold's clock runs
## here, so it lets go on time even with main's process off.
func _process(delta: float) -> void:
	if _framed:
		_put_back()   # presentation.gd turns a loose or flying ball; a hold keeps it still
		_framed = false
	if not _held.is_empty():
		stop_left -= 0.0 if frozen else delta
		if stop_left <= 0.0 or ctx.replay_active:
			release()
	var cam: Camera3D = ctx.camera
	if cam == null or (shake <= 0.0 and _applied == Vector3.ZERO):
		return
	if cam.position == _cam_at:
		cam.position -= _applied   # nobody placed the camera since our last offset (main's process off)
	_applied = Vector3.ZERO if ctx.replay_active else cam.basis * offset(shake, shake_t)
	cam.position += _applied
	_cam_at = cam.position
	if ctx.replay_active:
		shake = 0.0
	elif not frozen:
		shake_t += delta
		shake = decay(shake, delta)
