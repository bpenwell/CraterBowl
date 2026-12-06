extends "res://tests/test_case.gd"
## #696: matchmaker handlers read every peer field typed (Wire.get_*), so a wrong-typed value gets
## its default or a rejection instead of a script error. Before, `game == "chaosball"`,
## `in_game == true` and `int(players)` raised on a mistyped value and aborted the handler, so the
## sender got no reply. Each case asserts the handler ran to its reply; test.sh also fails on any
## SCRIPT ERROR line.

const P := preload("res://src/net/protocol.gd")
const Wire := preload("res://src/net/wire_check.gd")
const BAD := [1, 2.5, true, "x", [1], {"a": 1}, null, Vector2(1, 2), INF]

class FakeMM extends "res://src/net/mm_server.gd":
	var sent := []   # [peer id, message]
	func _now() -> float:
		return 0.0
	func _send(id: int, msg: Dictionary) -> void:
		sent.append([id, msg])

func _enq(fields: Dictionary) -> FakeMM:
	var s := FakeMM.new()
	var msg := {"k": "enq", "mode": "casual", "size": 5, "v": P.local_version()}
	msg.merge(fields, true)
	s._on_packet(7, var_to_bytes(msg))
	return s

func _register(fields: Dictionary) -> FakeMM:
	var s := FakeMM.new()
	var info := {"code": "AAAAA-BBBBB", "size": 5}
	info.merge(fields, true)
	s._on_packet(7, var_to_bytes({"k": "register", "info": info}))
	return s

func _reply(s: FakeMM) -> Dictionary:
	return s.sent.back()[1] if s.sent.size() == 1 else {}

func test_typed_reads_return_the_default_on_a_wrong_type() -> void:
	var d := {"s": "hi", "i": 3, "f": 1.5, "b": true}
	assert_eq([Wire.get_str(d, "s"), Wire.get_int(d, "i"), Wire.get_num(d, "f"), Wire.get_num(d, "i"), Wire.get_flag(d, "b")],
		["hi", 3, 1.5, 3.0, true], "right types pass through")
	for bad in BAD:
		var w := {"v": bad}
		if not (bad is String):
			assert_eq(Wire.get_str(w, "v", "dflt"), "dflt", "get_str of %s" % str(bad))
		if not (bad is int):
			assert_eq(Wire.get_int(w, "v", 9), 9, "get_int of %s" % str(bad))
		if not (bad is bool):
			assert_true(not Wire.get_flag(w, "v"), "get_flag of %s" % str(bad))
		if not (bad is int or (bad is float and is_finite(bad))):
			assert_eq(Wire.get_num(w, "v", 4.0), 4.0, "get_num of %s" % str(bad))
	assert_eq(Wire.get_str({}, "missing", "dflt"), "dflt", "a missing key is the default too")

## Optional enq fields of the wrong type fall back to their defaults (size 7, as before); the
## player is still queued.
func test_enq_with_mistyped_optional_fields_queues_with_defaults() -> void:
	for bad in BAD:
		var s := _enq({"game": bad, "size": bad if not (bad is int) else "5", "rating": bad if not Wire.finite_number(bad) else "x",
			"name": bad if not (bad is String) else 5, "party": bad if not (bad is String) else 5,
			"party_size": bad if not (bad is int) else "2", "seat": bad if not (bad is String) else 5})
		var why := "enq with %s" % str(bad)
		assert_eq(_reply(s), {"k": "queued", "ok": true, "n": 1}, why + ": queued, one reply")
		if s.mm.queue.size() == 1:
			var e: Dictionary = s.mm.queue[0]
			assert_eq([e["game"], e["size"], e["rating"], e["name"], e["party"], e["party_size"], e["seat"]],
				["classic", 7, 1000.0, "P7", "", 1, ""], why + ": defaults")
		s.free()

## A mode of the wrong type rejects the player, with a reply.
func test_enq_with_mistyped_mode_is_refused() -> void:
	for bad in BAD:
		var s := _enq({"mode": bad if not (bad is String) else 5})
		assert_eq(_reply(s), {"k": "queued", "ok": false, "n": 0}, "enq mode=%s: refused, one reply" % str(bad))
		s.free()

## Control: the well-typed values still work, a Chaosball queuer still gets Chaosball.
func test_enq_well_typed_chaosball() -> void:
	var s := _enq({"game": "chaosball", "rating": 1200, "name": "Ann", "party": "abc", "party_size": 2})
	assert_eq(_reply(s).get("ok"), true, "queued")
	var e: Dictionary = s.mm.queue[0]
	assert_eq([e["game"], e["size"], e["rating"], e["name"], e["party"], e["party_size"]],
		["chaosball", 3, 1200.0, "Ann", "abc", 2], "typed values kept")
	s.free()

func test_register_with_mistyped_optional_fields_lists_defaults() -> void:
	for bad in BAD:
		var s := _register({"in_game": bad if not (bad is bool) else "true", "players": bad if not (bad is int) else "4",
			"name": bad if not (bad is String) else 5, "mode": bad if not (bad is String) else 5})
		var why := "register with %s" % str(bad)
		assert_eq(_reply(s), {"k": "registered", "ok": true}, why + ": registered, one reply")
		var rows: Array = s.registry.listing(0.0)
		if rows.size() == 1:
			assert_eq([rows[0]["in_game"], rows[0]["players"], rows[0]["name"], rows[0]["mode"]],
				[false, 1, "Match", "classic"], why + ": defaults")
		s.free()

func test_register_with_mistyped_code_or_size_is_refused() -> void:
	for bad in BAD + [1234567]:
		var s := _register({"code": bad if not (bad is String) else "x"})
		assert_eq(_reply(s), {"k": "registered", "ok": false}, "register code=%s: refused" % str(bad))
		s.free()
		s = _register({"size": bad if not (bad is int) else 4})
		assert_eq(_reply(s), {"k": "registered", "ok": false}, "register size=%s: refused" % str(bad))
		s.free()

## Control: a real host's lobby (lobby_advertiser.lobby_info) lists as sent.
func test_register_well_typed() -> void:
	var s := _register({"name": "Ann's match", "mode": "chaosball", "players": 4, "in_game": true})
	assert_eq(_reply(s), {"k": "registered", "ok": true})
	var row: Dictionary = s.registry.listing(0.0)[0]
	assert_eq([row["code"], row["name"], row["size"], row["mode"], row["players"], row["max"], row["in_game"]],
		["AAAAA-BBBBB", "Ann's match", 5, "chaosball", 4, 10, true], "typed values kept")
	s.free()
