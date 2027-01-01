extends "res://tests/visual/harness.gd"
## #916: a joiner's name tags (#504) name whoever the host seated, from the host's seat table (the
## `seats` event, components/seat_names.gd), not from the joiner's own roster, which only ever seats
## the joiner on the first free slot (here athlete 0, the QB). Vega joined Orion's 3v3 and won the
## QB vote: Vega plays the QB, Orion the WR beside, Lyra an opponent, the rest are bots
## (`joiner-nameplates`). The halftime re-vote puts Orion back at QB: a new table swaps both tags
## (`joiner-nameplates-reseated`). Before #916 the joiner's own tag read the host's name and the
## host's read Bot.

const NetSession := preload("res://src/net/net_session.gd")

var game: Node3D
var tags: Node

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
	var center: float = game.world.field.width * 0.5
	_place(0, center, 41.0)   # the spots net_quality_test.gd shows three tags at
	_place(1, center - 5.5, 43.0)
	_place(3, center + 5.5, 44.0)
	game._render()
	game._render()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(center, 7.0, -22.0)
	camera.look_at(Vector3(center, 0.0, -55.0))
	camera.make_current()

	# A joiner as the wire leaves it: the host's lobby mirrored (peer 1 is the host), welcomed onto
	# athlete 0, then the host's seat table. No peer behind it, so nothing overwrites the state.
	game.lobby.add(1, "Orion")
	game.lobby.add(7, "Vega")
	game._ensure_net()
	var net = game.net
	net.set_process(false)   # no host-silence watchdog: nobody is on the other end
	net.mode = NetSession.Mode.CLIENT
	net.my_athlete = 0
	net.host_athletes = game.world.athletes.size()
	game._on_world_event("seats", {"s": {0: "Vega", 1: "Orion", 3: "Lyra"}})
	for frame in 12:
		await process_frame
	tags = game.get_node_or_null("AthleteNameplates/Overlay")
	check(_named(0, "Vega"), "our own tag names us: '%s'" % _text(0))
	check(_named(1, "Orion"), "the host's athlete carries the host's name: '%s'" % _text(1))
	check(_named(3, "Lyra"), "an opponent human is named: '%s'" % _text(3))
	check(_tag(2) != null and _tag(2).text == "Bot", "a bot stays Bot: '%s'" % _text(2))
	await capture("joiner-nameplates")

	# The re-vote: the host swaps the two slots and sends a new table; qb_elect moves us to athlete 1.
	game._on_world_event("seats", {"s": {0: "Orion", 1: "Vega", 3: "Lyra"}})
	net.my_athlete = 1
	game.my_id = 1
	game.set_controlled(1)
	for frame in 12:
		await process_frame
	check(_named(0, "Orion") and _named(1, "Vega"), "a reseat swaps both tags: '%s', '%s'" % [_text(0), _text(1)])
	check(_named(3, "Lyra") and _tag(2).text == "Bot", "the other seats keep their names")
	await capture("joiner-nameplates-reseated")
	net.mode = NetSession.Mode.OFFLINE
	finish()

func _place(id: int, x: float, yards: float) -> void:
	game.world.get_athlete(id).position = Vector2(x, yards)

func _tag(id: int) -> Label:
	return tags.get_node_or_null("Name%d" % id) as Label if tags != null else null

func _text(id: int) -> String:
	var tag := _tag(id)
	return tag.text if tag != null else "<none>"

func _named(id: int, expected: String) -> bool:
	var tag := _tag(id)
	return tag != null and tag.is_visible_in_tree() and tag.text == expected
