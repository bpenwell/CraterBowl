extends "res://tests/flow/segment.gd"
## #868: a client that joined with Watch sees the host's match and steers nothing. The session is
## a NetSession marked as a welcomed viewer that never connects (net_test.sh and
## tests/visual/spectator_watch_test.gd join a real host); snapshots go in through main._on_snapshot
## and the keys through the real handler. The local athlete main.configure() seats on this machine
## is the QB with the ball, so every player-only prompt, menu and aim would show if a gate failed.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Spectator := preload("res://src/game/components/spectator.gd")
const HOST_SPOT := Vector2(9.0, 27.0)   # where the host's snapshot puts the local athlete

var viewer: NetSession
var tick := 1000

func setup() -> void:
	main.configure(7)
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)
	viewer = NetSession.new()
	main.add_child(viewer)
	viewer.set_process(false)   # no host behind it: keep the silence watchdog out of the test
	viewer.mode = NetSession.Mode.CLIENT
	viewer.watching = true
	main.net = viewer
	main.spectator.requested = true
	_snapshot()

func steps() -> Array:
	return [[3, _watching], [12, _presnap], [14, _keys], [16, _live], [24, _teardown]]

## The host's state, with the local athlete moved: main must draw it there (#868 interpolates all).
func _snapshot() -> void:
	var me = main.world.get_athlete(main.my_id)
	var at: Vector2 = me.position
	me.position = HOST_SPOT
	tick += 6
	main._on_snapshot(Protocol.encode_snapshot(main.series, tick))
	me.position = at

func _watching() -> void:
	check(main.spectating() and not main.in_lobby(), "a welcomed viewer is spectating, not in the lobby")
	check(main.ctx.my_id == -1 and main.ctx.controlled_id == -1, "components see no athlete of the spectator's")
	var me = main.world.get_athlete(main.my_id)
	check(me.position.distance_to(HOST_SPOT) < 0.01,
		"the athlete this machine seated is drawn where the host's snapshot puts it (%s)" % str(me.position))

func _presnap() -> void:
	var w = main.world
	check(w.phase == w.Phase.PRESNAP and w.offense_team == w.get_athlete(main.my_id).team, "the local athlete's team has the ball")
	check(not main.pov_active() and not main.picking_play(), "no POV aim and no play-call menu")
	var overlay = main.pres.overlay
	check(not overlay.picker.visible and not overlay.me_panel.visible, "the overlay hides the play-call menu and the stamina panel")
	check(overlay.status_l.text == "", "no pre-snap prompt: '%s'" % overlay.status_l.text)
	check(overlay.bug.visible, "the scorebug shows the clock and score")
	check(not main.pres.ring.visible, "no controlled-athlete ring")
	check(main.spectator.tag.visible and main.spectator.tag.text.begins_with("SPECTATING"), "the SPECTATING tag is up")
	var pose: Array = Spectator.broadcast_pose(w.ball.position)
	check(main.camera.global_position.distance_to(pose[0]) < 0.05 and absf(main.camera.fov - pose[2]) < 0.05,
		"broadcast camera on the near sideline (%s fov %.1f)" % [str(main.camera.global_position), main.camera.fov])

func _keys() -> void:
	var picker_open: bool = main.play_picker_open
	for code in [KEY_X, KEY_U]:
		flow._key(code)
		check(not main.taunt_wheel.open, "%s opens no wheel for a spectator" % OS.get_keycode_string(code))
		flow._key(code, false)
	flow._key(KEY_Q)
	check(main.play_picker_open == picker_open, "Q leaves the play-call menu alone")
	var zoom: float = main.cam_zoom
	flow._wheel(true)
	check(main.cam_zoom == zoom, "the wheel doesn't zoom a follow camera the spectator doesn't use")

## Live with the local QB holding the ball behind the line: a seated player could throw now.
func _live() -> void:
	var w = main.world
	w.phase = w.Phase.LIVE
	w.ball.hold(main.my_id)
	check(w.can_throw(main.my_id) and not main.can_pass(), "the spectator can't throw for the QB holding the ball")
	main._render_frame()
	check(not main.arc_shown() and not main.pov_active(), "no throw arc and no POV aim while live")

func _teardown() -> void:
	main.spectator.requested = false
	main.net = null
	viewer.queue_free()
