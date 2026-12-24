extends "res://tests/test_case.gd"
## #885 connection quality (src/net/net_quality.gd): the warning thresholds and their hysteresis,
## the clamping of the host's `nq` table at the client's trust boundary, and the host's send.
## The real ENet numbers over a live connection are checked in tests/net_client.gd.

const Q := preload("res://src/net/net_quality.gd")
const NetSession := preload("res://src/net/net_session.gd")

class LocalHost extends NetSession:
	var sent := []   # [target peer, message, reliable] per send
	func _send(target: int, msg: Dictionary, reliable: bool) -> void:
		sent.append([target, msg.duplicate(true), reliable])
	func _peers() -> PackedInt32Array:
		return PackedInt32Array()   # nobody connected: only the host's own row gets sampled

func _client() -> NetSession:
	var c := NetSession.new()
	c.mode = NetSession.Mode.CLIENT
	c.host_athletes = 10
	return c

func test_flags_turn_on_above_enter_and_off_at_exit() -> void:
	assert_eq(Q.grade([150, 40, 2], 0), 0, "exactly at ENTER is still fine")
	assert_eq(Q.grade([151, 0, 0], 0), Q.LAG, "rtt over 150 ms")
	assert_eq(Q.grade([0, 41, 0], 0), Q.JITTER, "jitter over 40 ms")
	assert_eq(Q.grade([0, 0, 3], 0), Q.LOSS, "loss over 2 %")
	assert_eq(Q.grade([200, 50, 5], 0), Q.LAG | Q.JITTER | Q.LOSS, "all three at once")
	# Hysteresis: once on, a flag holds until its value is back at EXIT.
	assert_eq(Q.grade([130, 35, 2], Q.LAG | Q.JITTER | Q.LOSS), Q.LAG | Q.JITTER | Q.LOSS, "between EXIT and ENTER keeps the flags")
	assert_eq(Q.grade([130, 35, 2], 0), 0, "between EXIT and ENTER doesn't set them")
	assert_eq(Q.grade([120, 30, 1], Q.LAG | Q.JITTER | Q.LOSS), 0, "back at EXIT clears every flag")
	assert_eq(Q.grade([121, 10, 0], Q.LAG | Q.LOSS), Q.LAG, "each flag clears on its own value")

func test_a_link_on_the_line_does_not_blink() -> void:
	var bits := 0
	var seen := []
	for rtt in [140, 155, 145, 135, 125, 151, 119, 149]:
		bits = Q.grade([rtt, 0, 0], bits)
		seen.append(bits)
	assert_eq(seen, [0, 1, 1, 1, 1, 1, 0, 0], "one warning from 155 ms until it drops to 119 ms")

func test_name_tags_name_the_worst_flag() -> void:
	assert_eq(Q.worst(0), "")
	assert_eq(Q.worst(Q.JITTER), "JITTER")
	assert_eq(Q.worst(Q.LAG | Q.JITTER), "LAG")
	assert_eq(Q.worst(Q.LAG | Q.LOSS), "LOSS")

func test_clean_clamps_numbers_and_rejects_the_rest() -> void:
	assert_eq(Q.clean([48.6, 3, 0.4]), [49, 3, 0], "rounded ints")
	assert_eq(Q.clean([-5, 1e9, 250]), [0, Q.MAX_MS, 100], "clamped to 0..MAX_MS and 0..100 %")
	assert_eq(Q.clean([NAN, INF, -INF])[0], 0, "NaN can't sneak through")
	for bad in [null, 7, "48", [1, 2], [1, 2, 3, 4], [1, "2", 3], {0: 1}]:
		assert_eq(Q.clean(bad), [], "rejected %s" % str(bad))

func test_client_takes_a_clamped_table_from_the_host_only() -> void:
	var c := _client()
	c.quality.receive(1, {"k": "nq", "q": {0: [0, 0, 0], 3: [400.0, -2, 9000]}})
	assert_eq(c.quality.table, {0: [0, 0, 0], 3: [400, 0, 100]}, "host row and a clamped client row")
	assert_eq(c.quality.flags, {0: 0, 3: Q.LAG | Q.LOSS}, "flags graded from the clamped values")
	c.quality.receive(2, {"k": "nq", "q": {3: [20, 0, 0]}})
	assert_eq(c.quality.table[3], [400, 0, 100], "another client can't send a table")
	for bad in [{3: [20, 0]}, {3: [20, 0, 0], 10: [20, 0, 0]}, {-1: [1, 1, 1]}, {"3": [20, 0, 0]}, [1, 2, 3], null]:
		c.quality.receive(1, {"k": "nq", "q": bad})
		assert_eq(c.quality.table[3], [400, 0, 100], "malformed table %s dropped whole" % str(bad))
	c.quality.receive(1, {"k": "nq", "q": {3: [20, 0, 0]}})
	assert_eq(c.quality.table, {3: [20, 0, 0]}, "the next good table replaces it")
	assert_eq(c.quality.flags, {3: 0}, "and clears the recovered flags")
	c.free()

func test_host_ignores_tables_and_sends_its_own_once_a_second() -> void:
	var host := LocalHost.new()
	host.mode = NetSession.Mode.SERVER
	host.peer = ENetMultiplayerPeer.new()
	host.set_assignment(2, 4)
	host.quality.receive(2, {"k": "nq", "q": {4: [1, 1, 1]}})
	assert_true(host.quality.table.is_empty(), "a host never takes a table")
	host.sent.clear()
	assert_true(host.quality.step(0.016, 0), "the first frame samples")
	assert_eq(host.sent, [[2, {"k": "nq", "q": {0: [0, 0, 0]}}, false]], "one unreliable nq per seated peer, the host's row at rtt 0")
	assert_false_step(host, 0.5)
	assert_true(host.quality.step(0.6, 0), "again after SAMPLE_EVERY")
	host.peer = null
	host.free()

func test_offline_never_samples() -> void:
	var s := NetSession.new()
	assert_true(not s.quality.step(1.0), "no peer, no sample")
	assert_true(s.quality.table.is_empty() and s.quality.mine.is_empty() and s.quality.my_flags == 0, "nothing to show")
	s.free()

func assert_false_step(host, dt: float) -> void:
	assert_true(not host.quality.step(dt, 0), "no sample %.1f s after the last" % dt)
