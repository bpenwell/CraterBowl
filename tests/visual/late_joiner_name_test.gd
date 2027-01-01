extends "res://tests/visual/harness.gd"
## #973: the host's view of two players who join after kickoff, through the host's real `hello` path
## (NetSession._on_packet, no ENet peer behind them). Rookie's hello names them, so their tag reads
## `Rookie`; the other's hello carries only control and direction marks, which the host's clean drops,
## so that tag falls back to `P9`. Before #973 the host ignored the name and both read `P<peer id>`
## (and, through the #916 seat table, every client showed the same). Capture `late-joiner-names`.

const NetSession := preload("res://src/net/net_session.gd")
const Protocol := preload("res://src/net/protocol.gd")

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
	game.player_name = "Orion"   # a --no-lobby host: no lobby entry, its own name

	game._ensure_net()
	var net = game.net
	net.set_process(false)
	net.mode = NetSession.Mode.SERVER   # hosting without a socket: the joiners' packets are handed in below
	net.assign_fn = func(peer): return game.roster.auto_assign(peer)
	net.release_fn = func(peer): game.roster.release(peer)
	var rookie := _join(7, "Rookie")
	var junk := _join(9, "\u0007\u202e\u200b")
	var me: int = game.my_id
	check(rookie >= 0 and junk >= 0 and rookie != me and junk != me, "both joiners were seated after kickoff: %d, %d" % [rookie, junk])
	var center: float = game.world.field.width * 0.5
	_place(me, center, 41.0)   # the spots joiner_nameplates_test.gd shows three tags at
	_place(rookie, center - 5.5, 43.0)
	_place(junk, center + 5.5, 44.0)
	game._render()
	game._render()
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.global_position = Vector3(center, 7.0, -22.0)
	camera.look_at(Vector3(center, 0.0, -55.0))
	camera.make_current()
	for frame in 12:
		await process_frame
	tags = game.get_node_or_null("AthleteNameplates/Overlay")
	check(_text(rookie) == "Rookie", "the joiner's tag shows the name from its hello: '%s'" % _text(rookie))
	check(_text(junk) == "P9", "a hello name with nothing usable falls back to P<peer id>: '%s'" % _text(junk))
	check(_text(me) == "Orion", "the host's own tag: '%s'" % _text(me))
	await capture("late-joiner-names")
	net.mode = NetSession.Mode.OFFLINE
	finish()

## A peer connects and says hello (matching version, display name `display_name`); returns its athlete or -1.
func _join(id: int, display_name: String) -> int:
	var hello := Protocol.hello()
	hello["n"] = display_name
	game.net._on_peer_connected(id)
	game.net._on_packet(id, var_to_bytes(hello))
	return game.net.peer_athlete.get(id, -1)

func _place(id: int, x: float, yards: float) -> void:
	game.world.get_athlete(id).position = Vector2(x, yards)

func _text(id: int) -> String:
	var tag: Label = tags.get_node_or_null("Name%d" % id) as Label if tags != null else null
	return tag.text if tag != null else "(no tag)"
