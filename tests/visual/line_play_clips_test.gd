extends "res://tests/visual/harness.gd"
## #522: every Line Play result has its own clip (src/game/line_pose.gd). A center meets a rusher
## well clear of the other linemen, once per result, in the real match scene:
##   line-grab     both grab; the bar is +0.6 for the center, who leans in while the rusher is stood up
##   line-chop     the center dives at the knees; the rusher is upended over him (Roll)
##   line-hurdle   the rusher tucks over the chopping center (NinjaJump); the center eats turf
##   line-flip     the center scoops the jumper (Sword_Regular_A) and flips him over backwards
##   line-pancake  a full bar: the center drives through (Sword_Dash), the rusher slammed flat (Hit_Knockback)
##   line-shed     an empty bar: the rusher bursts out low (Shield_Dash), the center staggers (Idle_Shield_Break)
##   line-grab-ready  #526: a center holding Grab shows hands out, no blue shield disc
## Deterministic: the sim steps and the two views (their _process and AnimationPlayer) advance by
## hand at 60 Hz, so the frame doesn't depend on how fast the renderer runs.

const Tick := preload("res://src/sim/tick.gd")
const T := preload("res://src/sim/tuning.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const LinePose := preload("res://src/game/line_pose.gd")
const K := LinePose.Kind
const Y := 55.0   # yd: the rep runs here, 15 yd from the line, so nobody else joins in

var game
var world
var blocker
var defender
var camera: Camera3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(5)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await physics_frame
	var snap := InputEventKey.new()
	snap.keycode = KEY_SPACE
	snap.pressed = true
	game._unhandled_key_input(snap)
	world = game.world
	check(world.phase == world.Phase.LIVE, "Space snaps the ball")
	game.set_physics_process(false)
	game.set_process(false)   # views are driven below; no interpolation at a renderer-dependent fraction
	for i in 35:
		world.step({}, Tick.DT)
	blocker = world.find_role(0, game.Athlete.Role.C)
	defender = world.find_role(1, game.Athlete.Role.DL)
	check(blocker != null and defender != null, "both linemen are on the field")
	if blocker == null or defender == null:
		finish()
		return
	for a in [blocker, defender]:
		var v = game.views[a.id]
		v.set_process(false)
		v.anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	camera = Camera3D.new()
	game.add_child(camera)
	camera.make_current()

	# Grab: a tie, then the bar at +0.6 for the center.
	_reset()
	_tick({blocker.id: _grab()})
	check(defender.engaged_with == blocker.id and defender.last_read == LinePlay.Outcome.TIE, "grab: a tie engages")
	defender.leverage = 0.6
	_run_ticks(20, {blocker.id: _grab()})
	_expect("grab", K.GRAB, K.GRAB)
	var bv = game.views[blocker.id]
	check(bv.pose.push_weight > 0.5 and bv.line_pose.edge > 0.4, "grab: hands on, the center has the edge (%.2f)" % bv.line_pose.edge)
	check(bv.body.rotation.x < game.views[defender.id].body.rotation.x - 0.1, "grab: the winner leans in further")
	await _shoot("line-grab")

	# Chop and hurdle need a run call: Low reads as MID while pass blocking (ANCHOR, #520).
	var pass_call: String = world.play_name
	world.play_name = "Inside Zone"
	check(world.block_mode() == LinePlay.Mode.DRIVE, "a run call blocks DRIVE")
	# Chop: the center goes LOW into a running rusher.
	_reset()
	defender.velocity = Vector2(0, -5)
	_tick({blocker.id: {"low": true}, defender.id: {"dir": Vector2(0, -1)}})
	check(defender.last_read == LinePlay.Outcome.CHOP and defender.is_grounded(), "chop: the read is a chop")
	_run_ticks(11, {})
	_expect("chop", K.CHOP, K.CHOPPED)
	_clip(defender, "Roll", "chop: the rusher is upended")
	_clip(blocker, "Roll", "chop: the center dives")
	await _shoot("line-chop")

	# Hurdle: the rusher jumps over the chop.
	_reset()
	defender.velocity = Vector2(0, -5)
	defender.jump_t = T.JUMP_TIME
	_tick({blocker.id: {"low": true}, defender.id: {"dir": Vector2(0, -1)}})
	check(defender.last_read == LinePlay.Outcome.HURDLE and blocker.is_grounded(), "hurdle: the read is a hurdle")
	_run_ticks(13, {defender.id: {"dir": Vector2(0, -1)}})
	_expect("hurdle", K.HURDLED, K.HURDLE)
	_clip(defender, "u2/NinjaJump_Idle", "hurdle: the rusher tucks over")
	await _shoot("line-hurdle")
	world.play_name = pass_call

	# Flip: a MID center catches the jumper.
	_reset()
	defender.velocity = Vector2(0, -5)
	defender.jump_t = T.JUMP_TIME
	_tick({defender.id: {"dir": Vector2(0, -1)}})
	check(defender.last_read == LinePlay.Outcome.FLIP and defender.is_grounded(), "flip: the read is a flip")
	_run_ticks(15, {})
	_expect("flip", K.FLIP, K.FLIPPED)
	_clip(defender, "u2/Hit_Knockback", "flip: the rusher is thrown")
	_clip(blocker, "u2/Sword_Regular_A", "flip: the center scoops")
	check(game.views[defender.id].body.rotation.x > 1.0, "flip: he is upside down (%.2f rad)" % game.views[defender.id].body.rotation.x)
	await _shoot("line-flip")

	# Pancake: the bar fills.
	_reset()
	_tick({blocker.id: _grab()})
	defender.leverage = 1.0
	_tick({blocker.id: _grab()})
	check(defender.engaged_with == -1 and defender.is_grounded(), "pancake: the bar floors him")
	_run_ticks(17, {})
	_expect("pancake", K.PANCAKE, K.PANCAKED)
	_clip(defender, "u2/Hit_Knockback", "pancake: slammed on his back")
	_clip(blocker, "u2/Sword_Dash", "pancake: the center drives through")
	await _shoot("line-pancake")

	# Shed: the bar empties and the rusher bursts past.
	_reset()
	_tick({blocker.id: _grab()})
	defender.leverage = -1.0
	_tick({blocker.id: _grab(), defender.id: {"dir": Vector2(0.7, -0.7)}})
	check(defender.engaged_with == -1 and defender.burst_t > 0.0, "shed: free with the burst")
	_run_ticks(9, {defender.id: {"dir": Vector2(0.7, -0.7)}})
	_expect("shed", K.BEATEN, K.SHED)
	_clip(defender, "u2/Shield_Dash", "shed: the rusher bursts out")
	_clip(blocker, "u2/Idle_Shield_Break", "shed: the center is beaten")
	await _shoot("line-shed")

	# #526: holding Grab with nobody to take on.
	_reset()
	defender.position = Vector2(defender.position.x + 8.0, Y + 6.0)
	_run_ticks(20, {blocker.id: _grab()})
	check(blocker.blocking and blocker.engaged_with == -1, "ready: holding Grab, not engaged")
	check(not ("block_shield" in bv), "ready: no shield disc on the view")
	check(bv.pose.push_weight > 0.9 and bv._cur == "Crouch_Idle", "ready: crouched with hands out (%s)" % bv._cur)
	await _shoot("line-grab-ready", Vector3(4.0, 1.6, 2.2))
	finish()

func _grab() -> Dictionary:
	return {"dir": Vector2.ZERO, "block": true, game.World.HUMAN: true}

## The pair, face to face and fresh, well clear of the line.
func _reset() -> void:
	var x: float = world.field.width * 0.5
	for a in [blocker, defender]:
		a.recover_t = 0.0
		a.engaged_with = -1
		a.last_read = 0
		a.burst_t = 0.0
		a.leverage = 0.0
		a.jump_t = 0.0
		a.immune_t = 0.0
		a.move_t = 0.0
		a.stumble_t = 0.0
		a.blocking = false
		a.velocity = Vector2.ZERO
	blocker.position = Vector2(x, Y - 0.45)
	blocker.facing = Vector2.DOWN
	defender.position = Vector2(x, Y + 0.45)
	defender.facing = Vector2.UP
	defender.immune_t = 10.0   # the bot center would grab him while they stand
	_run_ticks(30, {})   # settle the views on the new spot (teleport snap, clips back to idle)
	for a in [blocker, defender]:   # the bots may have turned them while they stood
		a.velocity = Vector2.ZERO
		a.engaged_with = -1
		a.last_read = 0
		a.immune_t = 0.0
	blocker.position = Vector2(x, Y - 0.45)
	blocker.facing = Vector2.DOWN
	defender.position = Vector2(x, Y + 0.45)
	defender.facing = Vector2.UP

## One sim tick, then the two views by the same 1/60 s.
func _tick(inputs: Dictionary) -> void:
	world.step(inputs, Tick.DT)
	game._render()
	for a in [blocker, defender]:
		var v = game.views[a.id]
		v.interpolate(1.0)
		v._process(Tick.DT)
		v.anim.advance(Tick.DT)

func _run_ticks(n: int, inputs: Dictionary) -> void:
	for i in n:
		_tick(inputs)

func _expect(what: String, bk: int, dk: int) -> void:
	var got := [game.views[blocker.id].line_pose.kind, game.views[defender.id].line_pose.kind]
	check(got == [bk, dk], "%s: views show %s / %s (got %s / %s)" % [what, LinePose.NAMES[bk], LinePose.NAMES[dk], LinePose.NAMES[got[0]], LinePose.NAMES[got[1]]])

func _clip(a, clip: String, what: String) -> void:
	var cur: String = game.views[a.id]._cur
	check(cur == clip, "%s (%s)" % [what, cur])

## Side-on camera at the pair, then the PNG.
func _shoot(name: String, off := Vector3(4.4, 1.5, 0.6)) -> void:
	var mid: Vector2 = (blocker.position + defender.position) * 0.5
	var focus := Vector3(mid.x, 0.8, -mid.y)
	camera.look_at_from_position(focus + off, focus)
	await capture(name)
