extends "res://tests/test_case.gd"
## #262: original bot names cover all roster slots and stay separate from human credit.

const Presentation := preload("res://src/game/potg_presentation.gd")
const Potg := preload("res://src/sim/potg.gd")
const World := preload("res://src/sim/world.gd")
const Roster := preload("res://src/sim/roster.gd")
const Stats := preload("res://src/sim/stats.gd")

func test_every_7v7_athlete_has_a_distinct_repeatable_bot_name() -> void:
	var world := World.new()
	Roster.new().build(world, 7)
	var names := {}
	for athlete in world.athletes:
		var display := Presentation.bot_name(athlete.id)
		assert_true(display.length() <= 16 and not display.is_empty() and display != "CPU", "an original tag fits the card")
		assert_true(not names.has(display), "each athlete has a different tag")
		assert_eq(Presentation.bot_name(athlete.id), display, "the same roster ID keeps the same tag")
		names[display] = true
	assert_eq(names.size(), 14)

func test_a_human_named_bot_keeps_their_name_after_the_seat_frees() -> void:
	var world := World.new()
	Roster.new().build(world, 7)
	var players := {0: 1}
	var stats := Stats.new()
	stats.attach(world, func(_id): return "Bot", null, func(id): return players.get(id, -1))
	stats._add(0, "pass_yds", 250)
	players.erase(0)
	stats._add(0, "pass_yds", 20)
	stats._add(7, "rush_yds", 100)
	var picks := Presentation.decorate(Potg.pick(stats.athletes, -1), {}, stats.athletes)
	assert_eq(picks[0]["name"], "Bot", "the recorded human name survives a bot takeover")
	assert_eq(picks[1]["name"], "OrbitSweep", "the bot gets the tag for its roster ID")
	assert_eq(picks[1]["owner"], "Bot", "the tag changes presentation only")
	assert_true(not picks[0].has("human_owner"), "the wire entry carries the same fields")
