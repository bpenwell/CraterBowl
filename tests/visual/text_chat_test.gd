extends "res://tests/visual/harness.gd"
## #863: the text chat over a pre-snap match. `text-chat-open`: the box open on the all channel with
## a half-typed line, over team, all and mute-note lines. `text-chat-log`: the box closed, the recent
## lines still showing. Lines are fed straight to the component, so nothing depends on time or frames.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.opening_kickoff = false
	game.configure(7)
	game.series.start(0, 35.0)
	game.set_controlled(game.my_id)
	game.mouse_captured_override = false
	game.play_picker_open = false
	await _frames(12)
	var chat = game.text_chat
	chat.receive(1, "Riley", "Running the slant, look for me early", false)
	chat.receive(9, "Okafor", "gg so far, nice drive", true)
	chat.receive(2, "Sam", "On it. Blitz is coming from the left", false)
	chat._submit("/mute Okafor")
	var key := InputEventKey.new()
	key.keycode = KEY_Y
	key.pressed = true
	chat._unhandled_key_input(key)
	chat._input(_tab())
	chat.box.insert_text_at_caret("Nice catch")
	await _frames(4)
	check(chat.typing() and chat.to_all and chat._entry.visible, "the box is open on the all channel")
	check(chat.lines.size() == 4 and chat.lines[-1][0] == "Muted Okafor (only for you)", "team, all and the mute note are in the log")
	await capture("text-chat-open")
	chat.close()
	await _frames(4)
	check(not chat.typing() and not chat._entry.visible and chat.log_view.get_parsed_text().contains("Riley"), "closed: the recent lines stay up")
	await capture("text-chat-log")
	await finish()

func _tab() -> InputEventKey:
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = true
	return tab

func _frames(count: int) -> void:
	for i in count:
		await process_frame
