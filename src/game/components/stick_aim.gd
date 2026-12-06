extends "res://src/game/component.gd"
## Right-stick aim (#33). Each frame it reads the stick (`Controls.right_stick()`, tracked by
## Launch's pad layer from any pad) and turns the tilt into the motion a mouse would make, so
## stick and mouse drive one aim and whichever moved last wins:
## - passer POV: X turns the throw, Y lofts it (`main.look`, mouse look);
## - otherwise (kicks, a non-QB throw, the camera when not aiming): X orbits the camera, Y sets
##   the aim range (`main.orbit_aim`, a captured mouse);
## - taunt wheel open: it picks a slice (`taunt_wheel.drag`).
## Not while the Esc menu, a replay, the lobby or the play-call menu has the input.
## The math (shape, step) is static/pure so tests/test_stick_aim.gd checks it on its own.

const Controls := preload("res://src/ui/controls.gd")

const DEADZONE := 0.2     # radial; tilt is rescaled so it starts at 0 on the deadzone edge
const RATE := 15.0        # 1/s easing toward the stick (1 - exp(-k*dt)): steady, no felt lag
const LOOK_PX := 900.0    # mouse pixels per second at full tilt: POV look and the taunt wheel
## Follow camera at full tilt: 600 px/s x 0.004 rad/px = 2.4 rad/s of orbit,
## 140 px/s x 0.22 yd/px = about 31 yd/s of aim range (the whole 2 to 65 yd in about 2 s).
const FOLLOW_PX := Vector2(600.0, 140.0)

var tilt := Vector2.ZERO  # eased tilt after the deadzone, length 0..1

func on_frame(delta: float) -> void:
	var launch := get_node_or_null("/root/Launch")
	var blocked: bool = ctx.replay_active or ctx.in_lobby() or ctx.picking_play() \
		or (launch != null and launch.menu_open())
	var t := step(Vector2.ZERO if blocked else Controls.right_stick(), delta)
	if t == Vector2.ZERO:
		return   # stick at rest: no aim work (change-driven)
	if ctx.taunt_wheel.open:
		ctx.taunt_wheel.drag(t * LOOK_PX)
	elif ctx.pov_active():
		ctx.look(t * LOOK_PX)
	else:
		ctx.orbit_aim(t * FOLLOW_PX)

## Raw stick -> 0..1 tilt: zero inside the deadzone, full at the rim, direction kept.
static func shape(raw: Vector2) -> Vector2:
	var l := raw.length()
	if l <= DEADZONE:
		return Vector2.ZERO
	return raw / l * minf(1.0, (l - DEADZONE) / (1.0 - DEADZONE))

## Eases `tilt` toward this frame's stick and returns it times delta (scale by LOOK_PX or
## FOLLOW_PX for mouse pixels). Exactly ZERO once the stick is back at rest.
func step(raw: Vector2, delta: float) -> Vector2:
	var want := shape(raw)
	tilt = tilt.lerp(want, 1.0 - exp(-RATE * delta))
	if want == Vector2.ZERO and tilt.length() < 0.01:
		tilt = Vector2.ZERO
	return tilt * delta
