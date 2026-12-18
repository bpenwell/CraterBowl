extends "res://tests/visual/harness.gd"
## #504: roster tags identify the controlled athlete, respect the host setting and clear the carrier.

var game: Node3D
var tags: Node
var local_id: int
var opponent_id: int

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(3)
	game.pov_enabled = false
	game.auto_next = false
	game.set_physics_process(false)
	game.series.start(0, 40.0)
	local_id = game.my_id
	game.lobby.add(game.LOCAL_PLAYER, "Orion")
	var rival := 7
	game.lobby.add(rival, "Vega")
	opponent_id = game.roster.auto_assign_team(rival, 1)
	var center: float = game.world.field.width * 0.5
	_place(local_id, center, 41.0)
	_place(1, center, 35.0)
	_place(2, center - 5.5, 50.0)
	_place(opponent_id, center + 5.5, 41.0)
	_place(4, center + 2.0, 75.0)
	_place(5, center - 5.0, 40.0)
	game.world.start_live_with(local_id)
	game._render()
	game._render()

	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(center, 7.0, -22.0)
	camera.look_at(Vector3(center, 0.0, -55.0))
	camera.make_current()
	for frame in 10:
		await process_frame
	tags = game.get_node_or_null("AthleteNameplates/Overlay")
	var own := _tag(local_id)
	var opponent := _tag(opponent_id)
	var faded := _tag(2)
	check(_named(own, "Orion"), "the controlled tag uses its lobby name")
	check(own != null and own.has_theme_color_override("font_color"), "your tag has the gold treatment")
	check(_named(opponent, "Vega"), "the opponent's lobby name is visible")
	check(_named(faded, "Bot") and faded.modulate.a > 0.0 and faded.modulate.a < 1.0, "a distant bot shows a faded name")
	check(_hidden(4), "the athlete beyond range has no visible tag")
	check(_hidden(1), "the foreground tag would cross the carrier and stays hidden")
	await capture("nameplates-on")

	game.lobby.set_name(rival, "Vega Prime")
	_place(5, center + 5.6, 41.5)
	game._render()
	game._render()
	for frame in 9:
		await process_frame
	check(_named(opponent, "Vega Prime"), "a lobby name change refreshes its existing tag")
	var nearby := _tag(5)
	check(_named(nearby, "Bot") and opponent != null and not nearby.get_global_rect().intersects(opponent.get_global_rect()),
		"closely spaced names stay readable")
	await capture("nameplate-renamed")

	check(game.lobby.set_setting(game.LOCAL_PLAYER, "opponent_names", false), "host turns off opponent names")
	for frame in 3:
		await process_frame
	check(_hidden(opponent_id) and _hidden(5), "opponent names disappear")
	check(_named(own, "Orion") and _named(faded, "Bot"), "your team keeps its names")
	await capture("nameplates-opponents-off")
	finish()

func _place(id: int, x: float, yards: float) -> void:
	game.world.get_athlete(id).position = Vector2(x, yards)

func _tag(id: int) -> Label:
	return tags.get_node_or_null("Name%d" % id) as Label if tags != null else null

func _named(tag: Label, expected: String) -> bool:
	return tag != null and tag.is_visible_in_tree() and tag.text == expected

func _hidden(id: int) -> bool:
	var tag := _tag(id)
	return tag != null and not tag.is_visible_in_tree()
