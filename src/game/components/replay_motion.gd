extends "res://src/game/component.gd"
## View-only motion that replays show (#561). Live, it records each tackle fall as it's drawn
## (art/replay_fall.gd) and the moment a touchdown celebration starts. In a replay, it plays the
## falls. (The replayed views read celebrations from Replay.sample() themselves.)

const ReplayFall := preload("res://src/game/art/replay_fall.gd")
const CelebrationPose := preload("res://src/game/art/celebration_pose.gd")
const Tick := preload("res://src/sim/tick.gd")
const ReplayBits := preload("res://src/game/replay_bits.gd")
const SEEK := 3.0   # frames in one tick: more than this is a seek, so don't draw what's in between

var _falls := {}       # athlete index -> his ReplayFall, or null when his rig can't show one
var _rising := {}      # athlete index -> true while his live view gets up to celebrate
var _shown := false    # a fall is on screen
var _from := 0.0       # replay times as of the last two ticks: draw between them, as the views do
var _to := 0.0

func on_configure() -> void:
	for f in _falls.values():
		if is_instance_valid(f):
			f.stop()   # still recording into the old match's replay (#889)
	_falls = {}   # they went with the old views
	_rising = {}

func _fall(i: int):
	if not _falls.has(i):
		_falls[i] = ReplayFall.build(ctx.views[i], i)
	return _falls[i]

## Runs after presentation.gd has started the fall. A replaying view never falls.
func on_world_event(_name: String, data: Dictionary) -> void:
	var i := int(data.get("carrier", -1))
	if i >= 0 and i < ctx.views.size() and ctx.views[i].is_falling():
		var f = _fall(i)
		if f != null:
			f.record(ctx.replay)

## Live only. A celebration starts on the first tick that runs its clock: a scorer who is down
## gets up first (#426). Don't check for a dead ball: a joiner hears of the touchdown before the
## snapshot that says so.
func on_render() -> void:
	for i in ctx.views.size():
		var v = ctx.views[i]
		if v.rising() and not _rising.has(i):   # he starts getting up on this tick (#561)
			ctx.replay.record_get_up(i)
		if v.rising():
			_rising[i] = true
		else:
			_rising.erase(i)
		if v.is_celebrating() and is_equal_approx(v.celebrate_t, CelebrationPose.DURATION - Tick.DT):
			ctx.replay.record_celebration(i, v.celebrate_kind, Tick.DT)

func _physics_process(_delta: float) -> void:
	if ctx.replay_active or _shown:
		_from = _to
		_to = ctx.replay.time
		if absf(_to - _from) > SEEK:
			_from = _to
			for v in ctx.views:
				v.snap_carry = true

## After main placed the views, before they animate. A view stays a replay's until its next live
## sync, so it keeps the fall until then and no frame shows him on his feet.
func on_frame(_delta: float) -> void:
	if not (ctx.replay_active or _shown):
		return
	_shown = false
	var t := lerpf(_from, _to, Engine.get_physics_interpolation_fraction())
	var tracks: Dictionary = ctx.replay.falls_at(t)
	for i in ctx.views.size():
		var f = _fall(i) if tracks.has(i) and ctx.views[i].replay_flags >= 0 else null
		if f != null:
			f.show_fall(tracks[i], t, ctx.replay)
			_shown = true
		elif _falls.get(i) != null:
			_falls[i].hide_fall()

## One replay tick, with the view's push / catch bits on frame ticks (#374). main.gd calls it.
func record() -> void:
	var r = ctx.replay
	if ctx.replay_active:
		r.end_tail()   # falls aren't drawn under a replay, so there's none to show (#561)
	r.capture(ctx.world, ReplayBits.of(ctx.world) if r.frame_due() else PackedInt32Array(), ctx.series if ctx.drill == null else null)
