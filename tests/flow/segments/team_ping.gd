extends "res://tests/flow/segment.gd"
## #862: team pings through the real input handler. B with the screen centre on a teammate marks
## him and the marker follows him; a second B inside the cooldown does nothing; B on open turf marks
## the spot; RB + Back does the same on a pad; the marker goes away after Ping.SHOW_SECONDS.

const Ping := preload("res://src/game/components/team_ping.gd")
const Tick := preload("res://src/sim/tick.gd")

var previous_scene: Node
var mate   # the teammate the first ping marks
var turf := Vector2.ZERO

func setup() -> void:
	main.configure(7)
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)
	main.play_picker_open = false
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch only turns pad buttons into keys in a match
	for a in main.world.athletes:
		if a.team == main.world.get_athlete(main.my_id).team and a.id != main.my_id and a.role == main.Athlete.Role.WR:
			mate = a
			break

func steps() -> Array:
	var expire := 20 + int(Ping.SHOW_SECONDS * Tick.HZ) + 10
	return [[2, _ping_teammate], [12, _follows_and_turf], [20, _pad], [expire, _expired]]

## Point the camera straight down at a field spot, as the follow camera would when looking there.
func _look_at(spot: Vector2) -> void:
	main.camera.global_position = Vector3(spot.x, 14.0, -spot.y + 9.0)
	main.camera.look_at(Vector3(spot.x, 0.0, -spot.y))

func _mine() -> Dictionary:
	return main.team_ping.pings.get(main.my_id, {})

func _ping_teammate() -> void:
	check(mate != null, "the local offense has a receiver to mark")
	_look_at(mate.position)
	flow._key(KEY_B)
	check(_mine().get("target", -2) == mate.id, "B on a teammate marks him (%s)" % [_mine()])
	var marker: Node3D = main.team_ping.find_child("Ping%d" % main.my_id, false, false)
	check(marker != null and marker.visible, "the ping marker shows on the sender's screen")
	check((marker.get_node("Name") as Label3D).text == main.owner_name(main.my_id), "labelled with the sender's name")
	turf = Vector2(main.field.width * 0.5, main.world.los_y + 30.0)
	_look_at(turf)
	flow._key(KEY_B)
	check(_mine().get("target", -2) == mate.id, "a second B inside %d ms is dropped" % Ping.COOLDOWN_MS)

func _follows_and_turf() -> void:
	var marker: Node3D = main.team_ping.find_child("Ping%d" % main.my_id, false, false)
	var view: Node3D = main.views[mate.id]
	view.global_position += Vector3(3.0, 0.0, 0.0)   # the drawn athlete moves (the next frame puts him back)
	main.team_ping.on_frame(0.0)
	check(Vector2(marker.position.x, marker.position.z).distance_to(Vector2(view.global_position.x, view.global_position.z)) < 0.01,
		"the marker follows the marked athlete's drawn position")
	main.team_ping._last_send.clear()   # the cooldown runs on the wall clock; headless frames run faster
	_look_at(turf)
	flow._key(KEY_B)
	check(_mine().get("target", -2) == -1 and _mine().get("spot", Vector2.INF).distance_to(turf) < 0.5,
		"B on open turf marks the spot (%s, want %s)" % [_mine(), turf])
	main.team_ping._last_send.clear()

func _pad() -> void:
	var spot := turf + Vector2(-8.0, -6.0)
	_look_at(spot)
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	_button(JOY_BUTTON_BACK, true)
	check(_mine().get("spot", Vector2.INF).distance_to(spot) < 0.5, "RB + Back pings on a pad (%s)" % [_mine()])
	check(not main.replay_active, "and doesn't open the instant replay")
	_button(JOY_BUTTON_BACK, false)
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	main.get_node("/root/Launch").pad_last = false

func _expired() -> void:
	var marker: Node3D = main.team_ping.find_child("Ping%d" % main.my_id, false, false)
	check(_mine().is_empty() and not marker.visible, "the ping is gone after %.0f s" % Ping.SHOW_SECONDS)
	main.get_tree().current_scene = previous_scene

func _button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
