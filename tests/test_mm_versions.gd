extends "res://tests/test_case.gd"
## #222: during a rollout the matchmaker serves every version in `--accept-versions`, but a match,
## a queue group and a server-browser listing only ever hold one version. Drives the real
## mm_server handlers (clock and socket stubbed) and the pure queue and registry.

const MM := preload("res://src/net/matchmaker.gd")
const MMServer := preload("res://src/net/mm_server.gd")
const Registry := preload("res://src/net/lobby_registry.gd")
const P := preload("res://src/net/protocol.gd")

class FakeMM extends "res://src/net/mm_server.gd":
	var clock := 0.0
	var sent := []   # [peer id, message]
	func _init() -> void:
		api = SceneMultiplayer.new()   # non-null so _process runs; it has no peer and sends nothing
	func _now() -> float:
		return clock
	func _send(id: int, msg: Dictionary) -> void:
		sent.append([id, msg])

func _enq(s: FakeMM, id: int, v) -> void:
	s.clock = id * 0.1
	s._on_packet(id, var_to_bytes({"k": "enq", "mode": "casual", "size": 3, "rating": 1000.0, "name": "P%d" % id, "v": v}))

func _reply(s: FakeMM, id: int) -> Dictionary:
	var to := s.sent.filter(func(x): return x[0] == id)
	return to.back()[1] if not to.is_empty() else {}

func test_accept_flag_parses_ints() -> void:
	assert_eq(MMServer.accept_flag(PackedStringArray(["--port=1", "--accept-versions=31,32"])), [31, 32])
	assert_eq(MMServer.accept_flag(PackedStringArray(["--accept-versions=x,33,"])), [33], "junk entries dropped")
	assert_eq(MMServer.accept_flag(PackedStringArray()), [], "no flag: only the build's own version")

## Two v32 and two v31 players queue on a matchmaker that accepts both: two matches, one per
## version. v30 and v33 are outside the set and refused with the #165 reasons.
func test_two_versions_queue_but_never_share_a_match() -> void:
	var s := FakeMM.new()
	s.protocol_version = 32
	s.accept_versions = [31]
	_enq(s, 1, 32)
	_enq(s, 2, 31)
	_enq(s, 3, 32)
	_enq(s, 4, 31)
	_enq(s, 5, 30)
	_enq(s, 6, 33)
	_enq(s, 7, 31.0)   # a float isn't a version
	for id in [1, 2, 3, 4]:
		assert_eq(_reply(s, id).get("k"), "queued", "player %d queued" % id)
	assert_eq(_reply(s, 5), {"k": "refused", "why": P.version_refusal(30, 32), "v": 32}, "v30 refused")
	assert_eq(_reply(s, 5).get("why"), "Update Crater Bowl to play online (server is v32, you have v30)")
	assert_eq(_reply(s, 6).get("why"), "This server runs an older Crater Bowl (server is v32, you have v33)")
	assert_eq(_reply(s, 7).get("k"), "refused", "float v refused")
	assert_eq(s.mm.queue.size(), 4, "only accepted versions queued")
	s.clock = MM.CASUAL_WAIT + 1.0
	s._process(0.0)
	var formed := {}   # version -> player ids
	for h in s.pending:
		var m: Dictionary = s.pending[h]["match"]
		var ids: Array = m["players"].duplicate()
		ids.sort()
		formed[m["v"]] = ids
		for e in m["entries"]:
			assert_eq(e["v"], m["v"], "player %d is on the match's version" % e["id"])
	assert_eq(formed, {32: [1, 3], 31: [2, 4]}, "one match per version")
	s.free()

## Pure queue: six 3v3 casual players, three per version, never fill one full match together.
func test_queue_groups_by_version() -> void:
	var mm := MM.new()
	for i in 6:
		mm.enqueue(i + 1, "casual", 3, 1000, 0.0, "", "", 1, "classic", "", 31 + i % 2)
	assert_eq(mm.tick(0.1).size(), 0, "3 + 3 of different versions is not a full 3v3")
	var ms := mm.tick(MM.CASUAL_WAIT + 0.1)
	assert_eq(ms.size(), 2, "after the wait, one short match per version")
	for m in ms:
		assert_eq(m["players"].size(), 3)
		for e in m["entries"]:
			assert_eq(e["v"], m["v"])

## Server browser: a v32 client sees v32 lobbies; a lobby or client from before #222 (no v) still
## sees and is seen by everyone, as before.
func test_listing_hides_other_versions() -> void:
	var r := Registry.new()
	r.register(1, {"code": "AAAAA-BBBBB", "size": 5}, 0.0, 32)
	r.register(2, {"code": "CCCCC-DDDDD", "size": 5}, 0.0, 31)
	r.register(3, {"code": "EEEEE-FFFFF", "size": 5}, 0.0)
	var codes := func(v: int) -> Array:
		var c: Array = r.listing(1.0, v).map(func(e): return e["code"])
		c.sort()
		return c
	assert_eq(codes.call(32), ["AAAAA-BBBBB", "EEEEE-FFFFF"], "v32 sees v32 and unversioned")
	assert_eq(codes.call(31), ["CCCCC-DDDDD", "EEEEE-FFFFF"], "v31 sees v31 and unversioned")
	assert_eq(codes.call(-1), ["AAAAA-BBBBB", "CCCCC-DDDDD", "EEEEE-FFFFF"], "an unversioned client sees all")
	var s := FakeMM.new()
	s._on_packet(9, var_to_bytes({"k": "register", "info": {"code": "GGGGG-HHHHH", "size": 3}, "v": 31}))
	s._on_packet(8, var_to_bytes({"k": "list", "v": 32}))
	assert_eq(_reply(s, 8).get("list"), [], "the matchmaker reads v off list and register")
	s._on_packet(8, var_to_bytes({"k": "list", "v": 31}))
	assert_eq(_reply(s, 8).get("list", []).size(), 1)
	s.free()
