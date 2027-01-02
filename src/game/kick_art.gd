extends Node3D
## #68 kick art: a stepped power meter beside your kicker while you line up a kick, and the
## kickoff tee the ball stands on until it's kicked. #469: the kicked ball's drawn launch
## starts where the kick meets it (the tee, or the kicker's foot) and blends onto the sim's
## flight, which starts inside his body (`world.kick`); #1018: replays too, on their own clock.
## Presentation only: it reads main.can_kick() / main.kick_power() and the world's kick state,
## and owns no rules.
## Change-driven: the meter's shader parameter is pushed only when the lit step count changes.

const RC := preload("res://src/game/render_cache.gd")
const Mats := preload("res://src/game/art/materials.gd")
const Football := preload("res://src/game/art/football.gd")
const Tick := preload("res://src/sim/tick.gd")

const STEPS := 10
const METER_SIZE := Vector2(0.75, 2.3)   # m: reads from the follow camera, a bit taller than an athlete
const METER_SIDE := 1.5    # m to the kicker's right, as the camera sees it
const METER_LIFT := 0.35   # m from the turf to the meter's bottom edge
## The tee stands where his swing (#424) meets it: his run-up (components/kick_runup.gd, #477)
## ends on his spot on the kick tick, the sim carries him ~0.3 yd on by contact (phase 0.1) and
## his right foot is then FOOT_AHEAD out in front. A little outside that foot's line, so the
## follow camera behind him sees the ball beside his legs, not through them (#68). It stood
## 0.7 yd to his left until #477, out of his right foot's line.
const TEE_AHEAD := 1.0     # yd downfield of the kicker's spot
const TEE_SIDE := -0.35    # yd toward -x (screen left with the camera behind him): negative, his right
const TEE_HEIGHT := 0.14   # m
const TEE_COLOR := Color(0.95, 0.42, 0.1)
## The ball stands on the tee, tipped back toward the kicker a little.
const TEE_TILT := 0.22     # rad
## #469: where a punt or field goal meets the foot, from the kicker's drawn feet: on the
## right foot's instep at contact (kick swing phase 0.1, foot bone ~0.72 yd ahead, 0.57 up).
const FOOT_AHEAD := 0.85   # yd along his facing
const FOOT_SIDE := 0.17    # yd to his right (the kicking foot)
const FOOT_HEIGHT := 0.65  # yd above the turf
## The drawn ball leaves that contact point and eases onto the sim's flight over this long.
## Short enough that a block or catch still meets the sim ball (the offset is gone by then).
const LAUNCH_BLEND := 0.25  # s

var meter: MeshInstance3D
var tee: MeshInstance3D
var lit := -1              # steps lit as last pushed to the shader (-1 = never)
var pushes := 0            # shader parameter pushes so far (tests: change-driven)
var _meter_mat: ShaderMaterial
var launch_from := Vector3.ZERO   # #469: where the drawn ball starts its flight
var launch_t := -1.0              # s since the kick while blending; < 0: not blending

func _init() -> void:
	name = "KickArt"
	meter = MeshInstance3D.new()
	meter.name = "KickMeter"
	var q := QuadMesh.new()
	q.size = METER_SIZE
	meter.mesh = q
	_meter_mat = Mats.shader("res://src/game/art/kick_meter.gdshader")
	_meter_mat.set_shader_parameter("steps", STEPS)
	meter.material_override = _meter_mat
	meter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	meter.visible = false
	add_child(meter)
	tee = MeshInstance3D.new()
	tee.name = "KickTee"
	tee.mesh = RC.cone(0.045, 0.12, TEE_HEIGHT)
	tee.material_override = RC.mat(TEE_COLOR)
	tee.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tee.visible = false
	add_child(tee)

## Steps lit for a kick power 0..1: ceil(power * STEPS), at least one, at most all.
static func steps_for(power: float) -> int:
	return clampi(ceili(clampf(power, 0.0, 1.0) * STEPS - 0.0001), 1, STEPS)

## Kickoff, before the kick: the ball belongs on the tee, not in the kicker's hand.
static func ball_on_tee(w) -> bool:
	return w.kick_play == "kickoff" and not w.kicked and w.phase == w.Phase.PRESNAP and w.ball.holder_id >= 0

## Called by presentation._process (after main has placed the views and camera), before
## the ball's own update: main has drawn the ball at its sim (interpolated) position.
func update(main, w, rec: Dictionary) -> void:
	_update_meter(main)
	_update_tee(main, w, rec)
	if main.replay_active:
		launch_t = -1.0   # a live blend ends under a replay
		_replay_launch(main, rec)
	else:
		_update_launch(main, w)

## The kick event (presentation.on_event): swing the kicker's leg (#424) and start the
## ball's drawn launch from where the kick meets it (#469): the ball on the tee as it was
## last drawn, or the kicker's right instep.
func on_kick(main, by: int, kind: String) -> void:
	if by < 0 or by >= main.views.size():
		return
	var kv: Node3D = main.views[by]
	kv.kick_swing()
	launch_from = main.ball_view.global_position if kind == "kickoff" else foot_point(kv.global_position, kv.rotation.y)
	launch_t = 0.0

## The kicking foot's contact point for a kicker drawn with his feet at `feet`, turned `yaw`.
static func foot_point(feet: Vector3, yaw: float) -> Vector3:
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	return Vector3(feet.x, FOOT_HEIGHT, feet.z) + fwd * FOOT_AHEAD + right * FOOT_SIDE

## Ease the drawn ball from the contact point onto the sim's flight (smoothstep, so it
## leaves the foot gently and joins the sim path without a kink). Only while it's in flight:
## a block, catch or dead ball ends the blend.
func _update_launch(main, w) -> void:
	if launch_t < 0.0:
		return
	if int(w.ball.state) != 1 or launch_t >= LAUNCH_BLEND:   # 1: in flight
		launch_t = -1.0
		return
	var bv: Node3D = main.ball_view
	bv.global_position = launch_point(bv.global_position)
	launch_t += get_process_delta_time()

## Where to draw the ball `launch_t` s into the blend, given where the sim has it.
func launch_point(sim: Vector3) -> Vector3:
	return launch_from.lerp(sim, smoothstep(0.0, LAUNCH_BLEND, launch_t))

## #1018: a replayed kick leaves the same contact point, blended over LAUNCH_BLEND of recorded time
## after the latest `kick` move (the swing's, #477): held on pause, slowed in slow motion, right
## after a seek. The tee for a kickoff (placed at the recorded kick spot), else the right instep of
## the kicker where the recording has him on the kick. Files with no kick moves (before v10) draw
## the recorded ball.
func _replay_launch(main, rec: Dictionary) -> void:
	var r = main.replay
	var t := drawn_frame(r)
	var kick := []
	for mv in r.moves:
		if mv[1] == "kick":
			if mv[0] > t:
				break   # kicks are recorded in order
			kick = mv
	if kick.is_empty() or rec.state != 1 or kick[2] >= main.views.size():   # 1: in flight
		return
	var s: float = (t - kick[0]) / r.FPS
	if s >= LAUNCH_BLEND:
		return
	var from: Vector3
	if kick.size() > 4 and kick[4] == "kickoff":
		from = ball_transform().origin
	else:
		var at: Vector2 = r.spot(kick[2], int(kick[0]))
		from = foot_point(Vector3(at.x, 0.0, -at.y), main.views[kick[2]].rotation.y)
	var bv = main.ball_view
	bv.global_position = from.lerp(bv.global_position, smoothstep(0.0, LAUNCH_BLEND, s))

## The replay time (frames) its views are drawn at this frame: interpolate() draws them between
## the last two ticks' samples, (1 - f) of a tick's advance behind `time` (none while paused).
static func drawn_frame(r) -> float:
	return r.time - (1.0 - Engine.get_physics_interpolation_fraction()) * r.play_delta(Tick.DT) * r.FPS

func _update_meter(main) -> void:
	var show: bool = not main.replay_active and main.can_kick()
	meter.visible = show
	if not show:
		return
	set_steps(steps_for(main.kick_power()))
	var kv: Node3D = main.views[main.controlled_id]
	var right := Vector3.RIGHT
	if main.camera:
		right = main.camera.global_basis.x
		right.y = 0.0
		right = right.normalized() if right.length_squared() > 0.0001 else Vector3.RIGHT
	meter.global_position = kv.global_position + right * METER_SIDE + Vector3(0, METER_LIFT + METER_SIZE.y * 0.5, 0)

## Push the lit count to the shader only when it changed.
func set_steps(n: int) -> void:
	if n == lit:
		return
	lit = n
	pushes += 1
	_meter_mat.set_shader_parameter("lit", n)

func _update_tee(main, w, rec: Dictionary) -> void:
	if not rec.is_empty():
		var holder: int = rec.holder_id
		var spot = rec.kickoff_spot
		if rec.on_tee and holder >= 0 and holder < main.views.size():
			var at: Vector2 = main.replay.spot(holder, int(main.replay.time))   # not his view: that runs up (#995)
			_place_tee(Vector3(at.x, 0, -at.y))
		elif spot is Vector2 and spot.is_finite():
			_place_tee(Vector3(spot.x, 0, -spot.y))
		else:
			tee.hide()
		return
	if w.kick_play != "kickoff":
		tee.hide()
		return
	if ball_on_tee(w):
		var k = w.get_athlete(w.ball.holder_id)   # his spot, not his view: that runs up to it (#477)
		_place_tee(Vector3(k.position.x, 0, -k.position.y))
	else:
		# Kicked: the tee stays where the ball left it for the rest of the play.
		_place_tee(Vector3(w.kick_spot.x, 0, -w.kick_spot.y))

func _place_tee(origin: Vector3) -> void:
	tee.global_position = Vector3(origin.x - TEE_SIDE, TEE_HEIGHT * 0.5, origin.z - TEE_AHEAD)
	tee.show()

## The ball's transform standing on the tee: long axis up, tipped back toward the kicker.
func ball_transform() -> Transform3D:
	var basis := Basis(Vector3.RIGHT, -PI * 0.5 + TEE_TILT)
	var top := tee.global_position + Vector3(0, TEE_HEIGHT * 0.5, 0)
	return Transform3D(basis, top + basis.z * (Football.HALF_LENGTH * 0.85))
