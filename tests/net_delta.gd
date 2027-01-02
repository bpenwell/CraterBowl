extends SceneTree
## #793, one process over real ENet: the real main scene hosts a match with no lobby, and a bare
## NetSession joins and sends an input every tick, which carries its snapshot ack as a real client's
## does. Its packet handler plays a bad link: snapshots arrive LAG_FRAMES late (so the host's baseline
## trails the client's newest snapshot, as over the internet), every DROP_EVERY-th is lost and every
## HOLD_EVERY-th comes in after a newer one. Every snapshot it applies must be the host's frame for that
## tick, exactly: a delta rebuilt on the wrong baseline would differ. Deltas must make up most of them.
## Run: godot --headless -s res://tests/net_delta.gd -- --port=N --no-kickoff

const NetSession := preload("res://src/net/net_session.gd")
const Delta := preload("res://src/net/snapshot_delta.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")
const DROP_EVERY := 5
const HOLD_EVERY := 7
const LAG_FRAMES := 6     # 100 ms one way
const RUN_FRAMES := 540   # 9 s: the opening lineup, a 3 s play clock's snap and the live play

var main
var client
var ok := true
var f := 0
var seq := 0
var packets := 0
var dropped := 0
var late := 0
var queue := []   # [frame it arrives, sender, bytes]
var kind := ""   # of the packet being handed to the client
var applied := {"key": 0, "delta": 0, "live delta": 0}
var mismatched := []

func check(cond: bool, msg: String) -> void:
	print(("  NET OK   " if cond else "  NET FAIL ") + msg)
	if not cond:
		ok = false

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

func _physics_process(_dt: float) -> bool:
	f += 1
	if f == 2:
		_host_and_join()
	elif client != null:
		while not queue.is_empty() and queue[0][0] <= f:
			var packet: Array = queue.pop_front()
			kind = "delta" if packet[2][0] == Codec.DELTA else "key"
			client._on_packet(packet[1], packet[2])
		if client.my_athlete >= 0:
			seq += 1
			client.send_input(Vector2.ZERO, false, seq)
	if f == RUN_FRAMES:
		_verify()
	return false

func _host_and_join() -> void:
	var port := 26000 + randi() % 3000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.get_slice("=", 1))
	main._host_game(port, {"no_lobby": true, "playclock": 3.0})
	client = NetSession.new()
	root.add_child(client)
	client.api.peer_packet.disconnect(client._on_packet)
	client.api.peer_packet.connect(_lossy)
	client.snapshot_received.connect(_on_snap)
	client.join("127.0.0.1", port)

## The joiner's packet handler on a bad link.
func _lossy(from: int, bytes: PackedByteArray) -> void:
	if not Delta.is_snapshot(bytes):
		client._on_packet(from, bytes)
		return
	packets += 1
	if packets % DROP_EVERY == 0:
		dropped += 1
		return
	var due := f + LAG_FRAMES
	if packets % HOLD_EVERY == 0:
		due += 5   # behind the next one (2-4 ticks on): NetSession's tick rule must drop it
		late += 1
	queue.append([due, from, bytes])
	queue.sort_custom(func(a, b): return a[0] < b[0])

func _on_snap(s: Dictionary) -> void:
	var t: int = s["t"]
	applied[kind] += 1
	if kind == "delta" and s["ph"] == main.World.Phase.LIVE:
		applied["live delta"] += 1
	if client.deltas._got.get(t) != main.net.deltas._sent.get(t):
		mismatched.append(t)

func _verify() -> void:
	check(client.my_athlete >= 0, "the joiner was seated (athlete %d)" % client.my_athlete)
	check(dropped >= 10 and late >= 5, "its link lost %d of %d snapshots and delivered %d late" % [dropped, packets, late])
	check(applied["key"] >= 1 and applied["delta"] > 5 * applied["key"] and applied["live delta"] > 0,
		"it applied %d keyframes and %d deltas (%d in the live play)" % [applied["key"], applied["delta"], applied["live delta"]])
	check(mismatched.is_empty(), "every snapshot it applied is the host's frame for that tick (differ: %s)" % [mismatched])
	print("NET DELTA " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
