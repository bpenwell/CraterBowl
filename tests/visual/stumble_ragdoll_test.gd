extends "res://tests/visual/harness.gd"
## #390 stumble phase 2, high quality: the QB sprints over a diver who missed and STUMBLEs; his
## spine, head and free arm go loose (stumble_ragdoll.gd) while the pelvis and legs keep the
## run, and his trailing foot plants ahead (stumble_pose.gd catch-step). Same real scene and
## play as stumble_test.gd. Captures, counted in sim ticks from the stumble:
## - stumble-ragdoll-peak: 0.12 s in: catch-step planted, chest pitched on, loose arm.
## - stumble-ragdoll-settled: 0.65 s in: the simulator is off, back in the clip's run.
## Every frame of the stumble: the pelvis offset from the view (sim) spot moves < MAX_PELVIS_DRIFT
## yd, and no bone moves more than MAX_BONE_STEP yd in a frame (the feet against the pelvis:
## a sprinting swing foot moves about that fast in the clip alone). Then the V
## instant replay must take the same path: the ragdoll starts from the recording's bits.
const Tick := preload("res://src/sim/tick.gd")

const T := preload("res://src/sim/tuning.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Quality := preload("res://src/game/art/quality.gd")
const StumbleRagdoll := preload("res://src/game/art/stumble_ragdoll.gd")
const PEAK_TICK := 7        # 0.12 s: the catch-step's peak (stumble_pose.gd STEP_PEAK)
const SETTLED_TICK := 39    # 0.65 s: past the stumble and the simulator's LIFE
const MAX_PELVIS_DRIFT := 0.15   # yd/frame (#390 Accept)
const MAX_BONE_STEP := 0.3       # yd/frame (#390 Accept)
const SIDE := Vector3(3.6, 1.0, -2.6)   # his front-right (forward is -Z): the diver gets up on his left
const TRACKED := ["pelvis", "spine_03", "Head", "hand_l", "hand_r", "foot_l", "foot_r"]

var game
var world
var cam: Camera3D
var stumbles: Array = []

func _initialize() -> void:
	_run.call_deferred()

func _aim(view) -> void:
	var mid: Vector3 = view.global_position + Vector3.UP
	cam.global_position = mid + Basis(Vector3.UP, view.global_rotation.y) * SIDE
	cam.look_at(mid)
	cam.make_current()

func _ticks(n: int) -> void:
	for i in n:
		if game.controlled_id >= 0 and game.views.size() > game.controlled_id:
			_aim(game.views[game.controlled_id])
		await physics_frame

## The pose on screen (world): modifier results exist only during the skeleton update, so
## sample it there (skeleton_updated), as player.gd pins the ball.
var shown := {}

func _sample(sk: Skeleton3D) -> void:
	for b in TRACKED:
		shown[b] = (sk.global_transform * sk.get_bone_global_pose(sk.find_bone(b))).origin

func _bone_w(_view, bone: String) -> Vector3:
	return shown[bone]

func _run() -> void:
	Quality.set_level("high")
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
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	world = game.world
	world.event.connect(func(n, d): if n == "stumble": stumbles.append(d))
	cam = Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	await _ticks(5)
	_key(KEY_SPACE)
	check(world.phase == game.World.Phase.LIVE, "Space snaps")
	var lane := Vector2(world.field.width * 0.5, world.los_y + 14.0)
	var lb = world.find_role(1, Athlete.Role.LB)
	lb.position = lane - Vector2(T.DIVE_SPEED * T.DIVE_TIME, 0.0)
	lb.velocity = Vector2.ZERO
	lb.facing = Vector2(1, 0)
	check(world.tackle(lb.id), "the LB dives across the lane")
	await _ticks(40)
	var qb = world.carrier()
	check(qb != null and qb.id == game.controlled_id, "the human QB holds the snap")
	qb.position = lb.position - Vector2(0.0, 3.5)
	game.input_override = Vector2(0, 1)
	game.sprint_override = true
	var view = game.views[qb.id]
	check(view.stumble_rag != null and not view.stumble_rag.running, "idle before the trip: no simulator running")
	view._skel.skeleton_updated.connect(_sample.bind(view._skel))
	for i in 60:
		_aim(view)
		await physics_frame
		if not stumbles.is_empty():
			break
	check(stumbles.size() == 1 and stumbles[0]["tier"] == Athlete.Stumble.STUMBLE, "one STUMBLE (%s)" % str(stumbles))

	# Every frame through the stumble: drift and jump limits, plus what the layers are doing.
	var last := {}
	var worst_step := 0.0
	var worst_at := ""
	var worst_drift := 0.0
	var max_infl := 0.0
	var ran := false
	var stepped := 0.0
	for tick in range(1, SETTLED_TICK):
		_aim(view)
		await process_frame   # --fixed-fps 60: one frame per sim tick
		var rag = view.stumble_rag
		ran = ran or rag.running
		if rag.running:
			max_infl = maxf(max_infl, rag._sim.influence)
		var pel := _bone_w(view, "pelvis")
		for b in TRACKED:
			# Feet swing about as fast as this in the clip's own sprint, more in the catch-step:
			# judge them against the pelvis. The simulated bones are judged in the world.
			var p := _bone_w(view, b) - (pel if b.begins_with("foot") else Vector3.ZERO)
			if last.has(b) and p.distance_to(last[b]) > worst_step:
				worst_step = p.distance_to(last[b])
				worst_at = "%s at tick %d" % [b, tick]
			last[b] = p
		var off := Vector2(pel.x - view.global_position.x, pel.z - view.global_position.z)
		if last.has("_off"):
			worst_drift = maxf(worst_drift, off.distance_to(last["_off"]))
		last["_off"] = off
		if tick == PEAK_TICK:
			check(rag.running and rag._sim.is_simulating_physics(), "peak: the upper body is simulated")
			check(StumbleRagdoll.running_now(self) == 1, "peak: one simulator on the field")
			check(view.stumble.step > 0.6, "peak: catch-step weight %.2f" % view.stumble.step)
			# The planted foot is out ahead of the pelvis along his run.
			var fwd: Vector3 = -view.global_basis.z
			var foot := _bone_w(view, "foot_" + view.stumble.step_side)
			stepped = (foot - pel).dot(fwd)
			check(stepped > 0.2, "peak: the %s foot is planted %.2f yd ahead of the pelvis" % [view.stumble.step_side, stepped])
			check(foot.y < 0.25, "peak: the catch-step foot is on the ground (%.2f yd up)" % foot.y)
			await capture("stumble-ragdoll-peak")
			last.clear()   # capture() renders an extra frame
	check(ran, "the simulator ran during the stumble")
	check(max_infl > 0.35 and max_infl <= StumbleRagdoll.MAX_INFLUENCE + 0.001, "influence peaks at %.2f (<= %.2f)" % [max_infl, StumbleRagdoll.MAX_INFLUENCE])
	check(worst_step < MAX_BONE_STEP, "no bone jumps: worst %.3f yd/frame, %s (< %.2f)" % [worst_step, worst_at, MAX_BONE_STEP])
	check(worst_drift < MAX_PELVIS_DRIFT, "the pelvis keeps to the view (sim) spot: drifts %.3f yd/frame at worst (< %.2f)" % [worst_drift, MAX_PELVIS_DRIFT])
	check(not view.stumble_rag.running and not view.stumble_rag._sim.active, "settled: simulator off and idle")
	check(StumbleRagdoll.running_now(self) == 0, "settled: none left running")
	await capture("stumble-ragdoll-settled")

	game.input_override = null
	game.sprint_override = null
	qb.position.x = -0.5
	await _ticks(3)
	check(world.phase == game.World.Phase.DEAD, "QB stepped out")
	await _replay_part(qb, view)
	_cap_part()
	finish()

## V replays the play at half speed: the ragdoll starts from the recording's flags, as live.
func _replay_part(qb, view) -> void:
	_key(KEY_V)
	check(game.replay_active, "V starts the instant replay")
	var ran := false
	for n in 900:
		_aim(view)
		await process_frame
		ran = ran or view.stumble_rag.running
		if ran and not view.stumble_rag.running:
			break
	check(ran and qb.stumble_t == 0.0, "replay: the ragdoll ran from the recording's bits")

## CAP: a third stumbling athlete keeps the procedural lean only.
func _cap_part() -> void:
	var started := 0
	for id in [1, 2, 3]:
		var v = game.views[id]
		v.stumble.tier = Athlete.Stumble.STUMBLE
		v.stumble.weight = 0.5
		v.stumble.elapsed = 0.01
		v.stumble_rag.update(Tick.DT)
		started += 1 if v.stumble_rag.running else 0
	check(started == StumbleRagdoll.CAP, "cap: %d of 3 started (CAP %d)" % [started, StumbleRagdoll.CAP])
	for id in [1, 2, 3]:
		game.views[id].stumble_rag.stop()
	Quality.set_level("medium")
	var v = game.views[4]
	v.stumble.tier = Athlete.Stumble.STUMBLE
	v.stumble.weight = 0.5
	v.stumble.elapsed = 0.01
	v.stumble_rag.update(Tick.DT)
	check(not v.stumble_rag.running and v.stumble_rag._sim == null, "medium: no simulator built")
	Quality.set_level("high")

func _key(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	game._unhandled_key_input(ev)
