extends "res://tests/test_case.gd"
## #947: tests/port_pick.gd moves off a port a real ENet server holds, takes a free port on the
## first try, and gives up after its tries when every candidate is held.

const PortPick := preload("res://tests/port_pick.gd")

func _hold() -> Array:   # [ENet server, its port]
	var holder := ENetMultiplayerPeer.new()
	for attempt in 20:
		var p := 20000 + randi() % 10000
		if holder.create_server(p, 1) == OK:
			return [holder, p]
	return [holder, -1]

func test_a_held_first_port_moves_to_one_that_binds() -> void:
	var held: Array = _hold()
	assert_true(held[1] > 0, "test holds a UDP port with its own ENet server")
	var port := PortPick.free_port(20000, 29999, 1, held[1])
	assert_true(port > 0 and port != held[1], "moved off held port %d (got %d)" % [held[1], port])
	var mine := ENetMultiplayerPeer.new()
	assert_eq(mine.create_server(port, 1), OK, "an ENet server binds the picked port %d" % port)
	mine.close()
	held[0].close()

func test_a_free_first_port_binds_on_the_first_try() -> void:
	var held: Array = _hold()
	held[0].close()   # now free: the pick must keep it
	assert_eq(PortPick.free_port(20000, 29999, 1, held[1]), held[1], "a free first port is kept")

func test_span_skips_a_port_whose_neighbour_is_held() -> void:
	var held: Array = _hold()
	assert_true(PortPick.free_port(20000, 29999, 2, held[1] - 1) != held[1] - 1, "port + 1 held: move on")
	held[0].close()

func test_gives_up_when_every_try_is_held() -> void:
	var held: Array = _hold()
	assert_eq(PortPick.free_port(held[1], held[1], 1, 0, 3), -1, "only a held port in range: -1 after 3 tries")
	held[0].close()
