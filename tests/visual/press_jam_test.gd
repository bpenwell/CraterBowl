extends "res://tests/visual/harness.gd"
## #35 press / jam: you are a CB in press, 1 yd in a WR's face at the line (offense bots off, so
## he holds his spot). Holding Grab (the pad's LT key main.gd reads every tick) winds you up;
## 0.25 s later the jam lands. Real main scene and sim, counted in sim ticks (one per frame at
## --fixed-fps 60), from a fixed camera beside the pair. Each outcome gets a new snap so the
## defender has one legal attempt and the ball is still behind the line.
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
	game.ai.defense_enabled = false   # keep the rush away from the press rep
	game.series.huddles = false
	game.series.start(1, 40.0)   # the bots have the ball: you defend
	world = game.world
	world.event.connect(func(n, d): if n == "jam": jams.append(d))
	var cb = world.find_role(world.offense_team ^ 1, Athlete.Role.CB)
	game.set_controlled(cb.id)
	cam = Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	await _snap()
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
	# RELEASE: the receiver dashes through the defender's first attempt on a new snap.
	await _next_rep()
	cb.position = wr.position + Vector2(0.0, 1.0)
	cb.facing = Vector2(0, -1)
	_aim(cb, wr)
	_grab(true)
	await _ticks(WINDUP_SHOT)
	check(cb.jam_ticks > 0 and cb.blocking, "Grab starts the release rep's windup")
	check(world.evade(wr.id, false, Vector2(0, 1)), "the WR dashes at the windup")
	await _ticks(Press.windup_ticks() - WINDUP_SHOT + 1)
	_grab(false)
	await _ticks(AFTER_HIT - 1)
	check(jams.size() == 2 and jams[1]["outcome"] == "release", "the dash beats the jam: %s" % str(jams))
	check(cb.is_stumbling(), "the CB stumbles")
	check(game.line_hud.cue_log == ["JAM", "RELEASE"], "cue: RELEASE (%s)" % str(game.line_hud.cue_log))
	_check_visible_cue("RELEASE")
	await capture("press-release")
	# WHIFF: a fresh press with the receiver out of reach.
	await _next_rep()
	cb.position = wr.position + Vector2(0.0, 3.0)
	cb.facing = Vector2(0, -1)
	_aim(cb, wr)
	_grab(true)
	await _ticks(WINDUP_SHOT)
	check(cb.jam_ticks > 0 and cb.blocking, "Grab starts the whiff rep's windup")
	await _ticks(Press.windup_ticks() - WINDUP_SHOT + 1)
	_grab(false)
	check(jams.size() == 3 and jams[2] == {"by": cb.id, "id": -1, "outcome": "whiff"}, "nobody in reach: %s" % str(jams))
	check(cb.is_stumbling() and cb.stumble_tier == Athlete.Stumble.BOBBLE, "the whiff makes the CB bobble")
	await _ticks(AFTER_HIT - 1)
	check(game.line_hud.cue_log == ["JAM", "RELEASE", "WHIFF"], "cue: WHIFF (%s)" % str(game.line_hud.cue_log))
	_check_visible_cue("WHIFF")
	await capture("press-whiff")
	finish()

func _next_rep() -> void:
	# Let the previous cue expire so it cannot push the next one out of frame.
	await _ticks(ceili(game.line_hud.CUE_TIME * Tick.HZ))
	game.series.start(1, 40.0)
	await _snap()

func _check_visible_cue(expected: String) -> void:
	var visible: Array[String] = []
	for label in game.line_hud.labels:
		if label.visible:
			visible.append(label.text)
	check(visible == [expected], "only %s is visible (%s)" % [expected, str(visible)])

func _snap() -> void:
	await _ticks(3)
	check(world.snap(), "the bots snap")
	await _ticks(3)
	check(Press.open(world), "the ball is live and the press window is open")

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
