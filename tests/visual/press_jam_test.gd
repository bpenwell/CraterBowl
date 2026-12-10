extends "res://tests/visual/harness.gd"
## #35 press / jam: you are a CB in press, 1 yd in a WR's face at the line (offense bots off, so
## he holds his spot). Holding Grab (the pad's LT key main.gd reads every tick) winds you up;
## 0.25 s later the jam lands. Real main scene and sim, counted in sim ticks (one per frame at
## --fixed-fps 60), from a fixed camera beside the pair:
## - press-jam-windup: 0.1 s into the windup, your hands up (the `blocking` pose the WR reads).
## - press-jam: 0.25 s after the hit, the WR stumbling and the JAM cue (your team's colour) settled.
## - press-release: the WR dashes through a fresh windup; the CB stumbles under the RELEASE cue.
## - press-whiff: a fresh press at a WR 3 yd away; the CB bobbles under the WHIFF cue.
const Tick := preload("res://src/sim/tick.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Controls := preload("res://src/ui/controls.gd")
const Press := preload("res://src/sim/press.gd")
const WINDUP_SHOT := 6    # ticks into the windup
const AFTER_HIT := 15     # ticks after the hit: past the cue's pop (line_hud CUE_POP + 0.1 s)

var game
var world
var cam: Camera3D
var jams: Array = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.toss_cutscene = false
	game.configure(7)
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false   # nobody rushes the QB: the play stays live for the later scenarios
	game.series.huddles = false
	game.series.start(1, 40.0)   # the bots have the ball: you defend
	world = game.world
	world.event.connect(func(n, d): if n == "jam": jams.append(d))
	var cb = world.find_role(world.offense_team ^ 1, Athlete.Role.CB)
	game.set_controlled(cb.id)
	cam = Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	await _ticks(3)
	check(world.snap(), "the bots snap")
	await _ticks(3)
	var wr = null
	for r in world.athletes:
		if r.team == world.offense_team and r.role == Athlete.Role.WR and (wr == null or r.position.distance_to(cb.position) < wr.position.distance_to(cb.position)):
			wr = r
	cb.position = wr.position + Vector2(0.0, 1.0)   # in his face at the line
	cb.facing = Vector2(0, -1)
	_aim(cb, wr)
	_grab(true)
	await _ticks(WINDUP_SHOT)
	check(cb.jam_ticks > 0 and cb.blocking, "Grab winds you up, hands up (%d ticks left)" % cb.jam_ticks)
	await capture("press-jam-windup")
	await _ticks(Press.windup_ticks())
	_grab(false)
	check(jams.size() == 1 and jams[0] == {"by": cb.id, "id": wr.id, "outcome": "jam"}, "the jam lands on the WR: %s" % str(jams))
	await _ticks(AFTER_HIT - (Press.windup_ticks() - WINDUP_SHOT))
	check(wr.is_stumbling() and wr.stumble_tier == Athlete.Stumble.STUMBLE, "the WR stumbles")
	check(game.line_hud.cue_log == ["JAM"], "one cue: JAM (%s)" % str(game.line_hud.cue_log))
	await capture("press-jam")
	# RELEASE: let the stumble and its immunity pass, re-arm, then dash through the windup.
	await _ticks(45)
	cb.jam_used = false
	check(Press.open(world), "the play is still open for a second jam (phase %d)" % world.phase)
	cb.position = wr.position + Vector2(0.0, 1.0)
	cb.velocity = Vector2.ZERO
	wr.velocity = Vector2.ZERO
	_aim(cb, wr)
	_grab(true)
	await _ticks(WINDUP_SHOT)
	check(world.evade(wr.id, false, Vector2(0, 1)), "the WR dashes at the windup")
	await _ticks(Press.windup_ticks() - WINDUP_SHOT + 1)
	_grab(false)
	await _ticks(AFTER_HIT - 1)
	check(jams.size() == 2 and jams[1]["outcome"] == "release", "the dash beats the jam: %s" % str(jams))
	check(cb.is_stumbling(), "the CB stumbles")
	check(game.line_hud.cue_log == ["JAM", "RELEASE"], "cue: RELEASE (%s)" % str(game.line_hud.cue_log))
	await capture("press-release")
	# WHIFF: the WR is out of reach.
	await _ticks(45)
	wr.velocity = Vector2.ZERO
	cb.jam_used = false
	cb.velocity = Vector2.ZERO
	cb.position = wr.position + Vector2(0.0, 3.0)
	_aim(cb, wr)
	check(Press.can_jam(world, cb) and Press.open(world), "a third press is possible (phase %d, used %s, stumbling %s, move_t %.2f, engaged %d)" % [world.phase, cb.jam_used, cb.is_stumbling(), cb.move_t, cb.engaged_with])
	_grab(false)
	await _ticks(3)   # a clean release first: the jam starts on the press edge
	_grab(true)
	await _ticks(3)
	print("VISUAL DIAG key %s jam_ticks %d held %s phase %d" % [Input.is_key_pressed(Controls.PAD_ONLY_KEYS["grab"]), cb.jam_ticks, cb.jam_held, world.phase])
	await _ticks(Press.windup_ticks() - 2 + 40)
	_grab(false)
	await _ticks(AFTER_HIT - 1)
	check(jams.size() == 3 and jams[2]["outcome"] == "whiff", "nobody in reach: %s" % str(jams))
	check(game.line_hud.cue_log == ["JAM", "RELEASE", "WHIFF"], "cue: WHIFF (%s)" % str(game.line_hud.cue_log))
	await capture("press-whiff")
	finish()

func _grab(down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = Controls.PAD_ONLY_KEYS["grab"]
	ev.physical_keycode = ev.keycode
	ev.pressed = down
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

## Fixed camera beside the pair (sim y is -Z): from the offense's left, a little behind the WR.
func _aim(cb, wr) -> void:
	var mid := Vector3((cb.position.x + wr.position.x) * 0.5, 1.0, -(cb.position.y + wr.position.y) * 0.5)
	cam.global_position = mid + Vector3(-5.5, 1.6, 2.5)
	cam.look_at(mid + Vector3(0, 0.3, 0))
	cam.make_current()

## n sim ticks (frames at --fixed-fps 60).
func _ticks(n: int) -> void:
	for i in n:
		await physics_frame
