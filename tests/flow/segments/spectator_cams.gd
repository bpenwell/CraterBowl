extends "res://tests/flow/segment.gd"
## #869: a spectator's camera keys, through the real handler (flow._key) and the pad through Launch.
## Q / E follow the previous / next athlete (wrapping), F the offense's QB, Space the broadcast.
## A picked athlete stays followed through a change of possession; the QB view stays on the QB
## through a new play and moves to the other team's QB on a change of possession; a picked athlete
## who is gone (a smaller match) drops the view to the broadcast. The session is a welcomed viewer
## that never connects, as in spectator_view.gd: the host's state goes in through
## main._on_snapshot, sent twice so the interpolation draws it exactly. A followed athlete who
## moves less than Spectator.TELEPORT eases into frame (FOLLOW_EASE), so those checks wait
## SETTLE frames; a new subject cuts, so those checks run two frames on.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Spectator := preload("res://src/game/components/spectator.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const SETTLE := 45   # frames: 1 - exp(-10 / 60) per frame leaves under 1 mm of a 12 m move

var viewer: NetSession
var previous_scene: Node
var tick := 1000
var qb0 := -1   # team 0's QB (team 0 has the ball first)
var qb1 := -1   # team 1's QB
var qb_spot := Vector3.ZERO

func setup() -> void:
	main.configure(7)
	main.series.start(0, 35.0)
	viewer = NetSession.new()
	main.add_child(viewer)
	viewer.set_process(false)   # no host behind it: keep the silence watchdog out of the test
	viewer.mode = NetSession.Mode.CLIENT
	viewer.watching = true
	main.net = viewer
	main.spectator.requested = true
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates gamepad input in the match scene
	_send()

func steps() -> Array:
	var f := 7 + SETTLE
	var g := f + 6 + SETTLE
	return [[3, _broadcast], [5, _cycle], [7, _follows_last],
		[f, _same_athlete], [f + 2, _quarterback], [f + 4, _qb_live], [f + 6, _next_play],
		[g, _qb_new_snap], [g + 2, _qb_changes_team],
		[g + 4, _pad], [g + 6, _pad_qb], [g + 8, _pad_broadcast], [g + 10, _gone], [g + 12, _teardown]]

## The host's state as two snapshots, the second one later: the interpolation draws it exactly.
## Encoded once: applying the first one moves the athletes to where the interpolation draws them.
func _send() -> void:
	var snap: Dictionary = Protocol.encode_snapshot(main.series, tick)
	for i in 2:
		tick += 30
		snap["t"] = tick
		main._on_snapshot(snap.duplicate(true))

func _cam_on(pose: Array) -> bool:
	return main.camera.global_position.distance_to(pose[0]) < 0.05 and absf(main.camera.fov - pose[2]) < 0.05

func _on_athlete(id: int) -> bool:
	return _cam_on(Spectator.follow_pose(main.views[id].global_position, main.world.get_athlete(id).team != main.world.offense_team))

func _where(id: int) -> String:
	return "camera %s, athlete drawn at %s" % [str(main.camera.global_position), str(main.views[id].global_position)]

func _broadcast() -> void:
	var spec = main.spectator
	check(main.spectating() and spec.view == Spectator.View.BROADCAST, "a spectator starts on the broadcast view")
	check(_cam_on(Spectator.broadcast_pose(main.world.ball.position)), "the broadcast camera is up (%s)" % str(main.camera.global_position))
	check(spec.tag.text.begins_with("SPECTATING  ·  BROADCAST\nQ/E ATHLETES  ·  F QB  ·  SPACE BROADCAST  ·  ESC MENU"),
		"the tag names the view and the camera keys: '%s'" % spec.tag.text)
	qb0 = main.world.find_role(0, Athlete.Role.QB).id
	flow._key(KEY_B)
	check(spec.view == Spectator.View.BROADCAST and main.team_ping.pings.is_empty(), "B (team ping, #862) does nothing for a spectator, who has no team")

func _cycle() -> void:
	var spec = main.spectator
	var n: int = main.world.athletes.size()
	for want in [[KEY_E, 0], [KEY_E, 1], [KEY_Q, 0], [KEY_Q, n - 1]]:
		flow._key(want[0])
		check(spec.view == Spectator.View.ATHLETE and spec.subject() == main.world.get_athlete(want[1]),
			"%s follows athlete %d (got %d)" % [OS.get_keycode_string(want[0]), want[1], spec.follow_id])

## Then team 1 takes over at the other 40: the formation moves and the followed athlete goes on offense.
func _follows_last() -> void:
	var spec = main.spectator
	var id: int = main.world.athletes.size() - 1
	var a = main.world.get_athlete(id)
	check(_on_athlete(id), "the camera cut to the last athlete (%s)" % _where(id))
	check(a.team == 1 and main.world.offense_team == 0, "the followed athlete is on defense")
	check(main.camera.global_position.z < main.views[id].global_position.z, "a defender's camera sits downfield of him, facing the offense")
	check(spec.tag.text.begins_with("SPECTATING  ·  %s  BOT\n" % Athlete.Role.find_key(a.role)), "the tag names who it follows: '%s'" % spec.tag.text)
	main.series.start(1, 60.0)
	_send()

func _same_athlete() -> void:
	var spec = main.spectator
	var id: int = main.world.athletes.size() - 1
	check(main.world.offense_team == 1 and main.world.get_athlete(id).team == 1, "team 1 has the ball now")
	check(spec.view == Spectator.View.ATHLETE and spec.follow_id == id, "the change of possession keeps the picked athlete")
	check(_on_athlete(id), "the camera followed him to the new formation (%s)" % _where(id))
	check(main.camera.global_position.z > main.views[id].global_position.z, "on offense it sits behind him, facing downfield")
	flow._key(KEY_F)
	check(spec.view == Spectator.View.QB, "F jumps to the quarterback")

## Then the snap: live, the QB drops back.
func _quarterback() -> void:
	var spec = main.spectator
	var qb = main.world.find_role(1, Athlete.Role.QB)
	check(qb != null and spec.subject() == qb and qb.id != qb0, "the QB view follows the offense's QB (team 1's)")
	check(_on_athlete(qb.id), "the camera cut to the QB (%s)" % _where(qb.id))
	check(spec.tag.text.begins_with("SPECTATING  ·  QB CAM  ·  QB  BOT\n"), "the tag says QB CAM: '%s'" % spec.tag.text)
	qb1 = qb.id
	qb_spot = main.views[qb1].global_position
	var w = main.world
	w.phase = w.Phase.LIVE
	w.ball.hold(qb1)
	qb.position += Vector2(0.0, -5.0)
	_send()

## Then the whistle, and the next down lines up (an incomplete pass: 2nd down at the same spot).
func _qb_live() -> void:
	check(main.views[qb1].global_position.distance_to(qb_spot) > 4.0, "the QB dropped back")
	check(main.spectator.subject().id == qb1, "the QB view stays on him during the play")
	main.world.phase = main.world.Phase.DEAD
	main.series.next_play()
	_send()

func _next_play() -> void:
	var w = main.world
	check(w.phase == w.Phase.PRESNAP and main.series.downs.down == 2 and w.offense_team == 1, "a new play lines up: 2nd down, team 1")
	check(main.spectator.view == Spectator.View.QB and main.spectator.subject().id == qb1, "the QB view survives the new play")

## Then team 0 gets the ball back.
func _qb_new_snap() -> void:
	check(_on_athlete(qb1), "the camera followed the QB to the new snap (%s)" % _where(qb1))
	main.series.start(0, 40.0)
	_send()

func _qb_changes_team() -> void:
	check(main.world.offense_team == 0 and main.spectator.subject().id == qb0, "a change of possession moves the QB view to team 0's QB")
	check(_on_athlete(qb0), "the camera cut to him (%s)" % _where(qb0))

## Pad: X / Y cycle (Y outside live play reaches main as H, #662), B the QB, A the broadcast.
func _pad() -> void:
	var spec = main.spectator
	_tap(JOY_BUTTON_Y)
	check(spec.view == Spectator.View.ATHLETE and spec.follow_id == (qb0 + 1) % main.world.athletes.size(),
		"pad Y follows the athlete after the QB (%d)" % spec.follow_id)
	_tap(JOY_BUTTON_X)
	check(spec.follow_id == qb0, "pad X goes back to the QB's athlete")

func _pad_qb() -> void:
	var spec = main.spectator
	check(spec.tag.text.ends_with("\nX/Y ATHLETES  ·  B QB  ·  A BROADCAST  ·  START MENU"), "after a pad press the tag names the pad buttons: '%s'" % spec.tag.text)
	_tap(JOY_BUTTON_B)
	check(spec.view == Spectator.View.QB, "pad B jumps to the QB")

## Then the last athlete of the 7v7 (id 13) is picked and the host's next match is a 3v3
## (main.adopt_host_rules rebuilds the match with main.configure).
func _pad_broadcast() -> void:
	_tap(JOY_BUTTON_A)
	check(main.spectator.view == Spectator.View.BROADCAST, "pad A goes back to the broadcast")
	main.get_tree().root.get_node("Launch").pad_last = false
	flow._key(KEY_Q)
	main.configure(3)

func _gone() -> void:
	check(main.spectator.view == Spectator.View.BROADCAST, "the picked athlete isn't in the 3v3: back to the broadcast")
	check(_cam_on(Spectator.broadcast_pose(main.world.ball.position)), "the broadcast camera is up again")

func _teardown() -> void:
	main.spectator.requested = false
	main.net = null
	viewer.queue_free()
	main.get_tree().current_scene = previous_scene

## A pad button press and release through Launch, which presses the button's default key.
func _tap(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
