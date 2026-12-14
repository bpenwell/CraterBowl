extends "res://tests/flow/segment.gd"
## #844: Esc exposes the online team vote in Q3, and a host with no human
## teammates can concede through that button. A bot never needs to vote.

var launch: Node
var previous_scene: Node

func setup() -> void:
	main.configure(3)
	launch = main.get_node("/root/Launch")
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main
	var port := 30000 + randi() % 8000
	main._host_game(port, {"no_lobby": true})
	check(main.is_server(), "forfeit menu fixture hosts on a random port")

func steps() -> Array:
	return [
		[2, _escape],
		[3, func():
			check(launch.menu_open() and _vote_button() == null, "Q1 menu hides forfeit")
			_escape()
			main.series.clock.start_next_half()
			main.series.score = [21, 7]],
		[5, _escape],
		[6, func():
			var vote := _vote_button()
			check(vote != null and vote.text == "VOTE TO FORFEIT", "Q3 menu offers the team vote")
			if vote != null:
				vote.pressed.emit()],
		[8, _finish],
	]

func _vote_button() -> Button:
	return launch._overlay.find_child("ForfeitVote", true, false) if launch.menu_open() else null

func _escape() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ESCAPE
	event.pressed = true
	main.get_viewport().push_input(event)

func _finish() -> void:
	check(main.series.is_final() and main.series.winner() == 1, "the only connected human concedes for team 0")
	check(main.series.score == [21, 7], "the vote leaves the football score intact")
	if launch.menu_open():
		launch._close_overlay()
	if main.net != null:
		main.net.peer.close()
		main.net.queue_free()
		main.net = null
	main.get_tree().current_scene = previous_scene
