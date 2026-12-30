extends "res://tests/test_case.gd"
## #517: the Low input (C / LB) and Grab (`block`) round-trip from a client's send_input through
## the wire and the host's sanitizer into the input the host hands World.step.

const P := preload("res://src/net/protocol.gd")
const NetSession := preload("res://src/net/net_session.gd")

class Capture extends NetSession:
	var sent: Array = []
	func _send(_target: int, msg: Dictionary, _reliable: bool) -> void:
		sent.append(msg)

func _host() -> Capture:
	var host := Capture.new()
	host.mode = NetSession.Mode.SERVER
	host.release_fn = func(_peer_id): pass
	host.set_assignment(2, 0)
	return host

func _client() -> Capture:
	var c := Capture.new()
	c.mode = NetSession.Mode.CLIENT
	c.my_athlete = 0
	return c

func test_low_round_trips_client_to_host_input() -> void:
	var client := _client()
	var host := _host()
	client.send_input(Vector2.UP, false, 1, true, true)
	client.send_input(Vector2.UP, false, 2, false, false)
	assert_eq(client.sent.size(), 2, "two input packets")
	for msg in client.sent:
		host._on_packet(2, var_to_bytes(msg))   # the real wire encoding
	var first := host.take_input(0)
	assert_true(first["low"] and first["block"], "Low and Grab held reach the host (%s)" % str(first))
	var second := host.take_input(0)
	assert_true(not second["low"] and not second["block"], "released next tick")
	client.free()
	host.free()

func test_low_defaults_off_and_rejects_non_bools() -> void:
	assert_eq(P.sanitize_input({"dir": Vector2.ZERO})["low"], false, "old packets: no Low")
	assert_eq(P.sanitize_input({"dir": Vector2.ZERO, "low": 1})["low"], false, "int is not a flag")
	assert_eq(P.sanitize_input({"dir": Vector2.ZERO, "low": "yes"})["low"], false, "string is not a flag")
	assert_eq(P.sanitize_input(P.input_packet(Vector2.ZERO, false, 3, false, true))["low"], true, "real flag")

func test_packet_carries_one_more_flag_only() -> void:
	var pkt := P.input_packet(Vector2(0.5, 0.5), true, 9, true, true)
	assert_eq(pkt.keys(), ["k", "dir", "spr", "seq", "block", "low", "reach"], "input packet fields (#822 added the held reach)")
