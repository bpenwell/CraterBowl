extends "res://tests/test_case.gd"
## #873: name the players while preserving the recorded ruling and yards.

const PlayFeed := preload("res://src/game/components/play_feed.gd")

class MatchStatus:
	var final := false

	func is_final() -> bool:
		return final

class Context:
	var lobby := false
	var drill := false
	var replay_active := false
	var series := MatchStatus.new()

	func in_lobby() -> bool:
		return lobby

	func in_drill() -> bool:
		return drill

func test_completed_pass_and_run_use_recorded_yardage() -> void:
	assert_eq(PlayFeed.describe({"summary": "pass for 12 yd", "yards": 12.1}, "Ann", "Ben", "Ben", "tackle"),
		"Ann to Ben for 12 yd")
	assert_eq(PlayFeed.describe({"summary": "run for a loss of 3", "yards": -3.2}, "", "", "Casey", "out_of_bounds"),
		"Run by Casey for a loss of 3 yd, out of bounds")
	assert_eq(PlayFeed.describe({"summary": "run for no gain", "yards": 0.2}, "", "", "Casey", "tackle"),
		"Run by Casey for no gain")

func test_other_results_keep_the_recorded_ruling() -> void:
	assert_eq(PlayFeed.describe({"summary": "pass incomplete"}, "Ann", "", "", "incomplete"), "Pass incomplete")
	assert_eq(PlayFeed.describe({"summary": "INTERCEPTION: change of possession", "tags": ["INTERCEPTION"]},
		"Ann", "", "Casey", "tackle"), "INTERCEPTION: change of possession")
	assert_eq(PlayFeed.describe({"summary": "TOUCHDOWN: pass for 20 yd", "tags": ["TOUCHDOWN"]},
		"Ann", "Ben", "Ben", "touchdown"), "TOUCHDOWN: pass for 20 yd")
	assert_eq(PlayFeed.describe({"summary": "kick good from 31 yd", "kick": "fg"}, "", "", "", "field_goal"),
		"Kick good from 31 yd")
	assert_eq(PlayFeed.describe({}, "", "", "", ""), "")

func test_result_visibility_follows_the_live_match() -> void:
	var feed := PlayFeed.new()
	var context := Context.new()
	feed.ctx = context
	feed.line = Label.new()
	feed._set_line("Pass incomplete")
	assert_true(feed.line.visible)
	context.replay_active = true
	feed.on_frame(0.0)
	assert_true(not feed.line.visible, "instant replay hides the live line")
	context.replay_active = false
	feed.on_frame(0.0)
	assert_true(feed.line.visible, "returning live restores the last result")
	context.lobby = true
	feed.on_frame(0.0)
	assert_true(not feed.line.visible, "the lobby hides the live line")
	context.lobby = false
	context.drill = true
	feed.on_frame(0.0)
	assert_true(not feed.line.visible, "training hides the live line")
	context.drill = false
	context.series.final = true
	feed.on_frame(0.0)
	assert_true(not feed.line.visible, "postgame hides the live line")
	feed.on_configure()
	assert_eq(feed.line.text, "", "a new match clears the result")
	feed.line.free()
	feed.free()
