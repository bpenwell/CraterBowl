extends SceneTree
## Snapshot wire-size bench (#164). AI vs AI, headless, deterministic (seed 1234, classic rules).
## For each team size it plays `--minutes` simulated minutes (default 2) and encodes a snapshot
## every SNAPSHOT_EVERY ticks, as the host does. Prints one `SNAPBENCH` line per size:
##   dict  = var_to_bytes(snapshot) + 1 (the protocol <= 34 wire format; SceneMultiplayer's raw byte included)
##   bin   = SnapshotCodec.encode(snapshot) + 1, a keyframe (protocol 35; 64: +1 B), `live` = its average over LIVE ticks only
##   egress = bytes/s to one client: dict at 30 Hz always (protocol 34), bin at the phase rate (35),
##            then deltas at the phase rate (#793, protocol 64)
##   delta = average packet the host actually sends one seated client at the phase rate (SnapshotDelta:
##           deltas on the client's ack, keyframes by its rules), `live` = over LIVE ticks only. The client
##           acks each snapshot `--rtt_ms` (default 100) after it went out.
##   phase = share of ticks in PRESNAP / LIVE / DEAD
## With `--viewers=N` (#891) it also drives two NetSession hosts with every other athlete seated (all acking
## like the client above) on the same snapshots, the second with N live viewers too, and prints `VIEWBENCH`:
##   host   = µs per player snapshot in broadcast_snapshot (encodes included), without / with the viewers
##   viewer = what the viewers add: host µs per second, encodes per second, bytes/s each, all viewers' share
##            of the host's snapshot egress. Runs on any commit with NetSession.spectators (#867).
##
##   godot --headless --path . -s res://tools/snapshot_bench.gd [-- --minutes=2 --rtt_ms=100 --viewers=4]
const World := preload("res://src/sim/world.gd")
const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Protocol := preload("res://src/net/protocol.gd")
const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const SECONDS_PER_MINUTE := 60.0
const SnapshotCodec := preload("res://src/net/snapshot_codec.gd")
const SnapshotRate := preload("res://src/net/snapshot_rate.gd")
const SnapshotDelta := preload("res://src/net/snapshot_delta.gd")
const NetSession := preload("res://src/net/net_session.gd")

## The encodes a host makes for anyone but its seated peers (the viewers).
class CountingDelta extends SnapshotDelta:
	var seated := {}
	var viewer_encodes := 0
	func encode(peer_id: int, snap: Dictionary) -> PackedByteArray:
		viewer_encodes += int(not seated.has(peer_id))
		return super(peer_id, snap)

## A host whose sends only count bytes per peer: the same encode as NetSession._send, no ENet.
class BenchHost extends NetSession:
	var bytes_to := {}
	func _send(target: int, msg: Dictionary, _reliable: bool) -> void:
		var b: PackedByteArray = msg["raw"] if msg.has("raw") else deltas.encode(target, msg)
		bytes_to[target] = bytes_to.get(target, 0) + b.size() + 1

func _bench_host(seated: int, viewers: int) -> BenchHost:
	var h := BenchHost.new()
	h.mode = NetSession.Mode.SERVER
	var d := CountingDelta.new()
	h.deltas = d
	for i in seated:
		h.peer_athlete[2 + i] = i + 1
		d.seated[2 + i] = true
	for i in viewers:
		h.spectators.viewing[100 + i] = true
	return h

func _init() -> void:
	var seconds := 120.0
	var rtt_ms := 100.0
	var viewers := 0
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--viewers="):
			viewers = int(a.trim_prefix("--viewers="))
		if a.begins_with("--minutes="):
			seconds = float(a.trim_prefix("--minutes=")) * SECONDS_PER_MINUTE
		if a.begins_with("--rtt_ms="):
			rtt_ms = float(a.trim_prefix("--rtt_ms="))
	var rtt_ticks := roundi(rtt_ms / 1000.0 * Tick.HZ)
	for size in [7, 5, 3]:
		var world := World.new()
		var ai := AI.new()
		world.set_ruleset("classic")
		Roster.new().build(world, size)
		var series := Match.new(world)
		series.start_match(1234)
		var dt := Tick.DT
		var dead := 0.0
		var rate := SnapshotRate.new()
		var dict_bytes := 0
		var snaps := 0
		var bin_bytes := 0
		var live_bytes := 0
		var live_snaps := 0
		var sent_bytes := 0
		var deltas := SnapshotDelta.new()
		var in_flight := []   # [tick the ack reaches the host, snapshot tick]
		var delta_bytes := 0
		var delta_snaps := 0
		var delta_live_bytes := 0
		var delta_live_snaps := 0
		var phase_ticks := [0, 0, 0]
		var hosts := [_bench_host(size * 2 - 1, 0), _bench_host(size * 2 - 1, viewers)] if viewers > 0 else []
		var host_us := [0, 0]
		var ticks := int(Tick.HZ * seconds)
		for i in ticks:
			series.tick(dt)
			if world.phase == World.Phase.DEAD and not series.is_final():
				dead += dt
				if dead > 2.0:
					dead = 0.0
					series.next_play()
			ai.presnap_tick(world, [], dt, series.downs.down, series.downs.distance(), T.AI_SNAP_DELAY)
			world.step(ai.think(world, []), dt)
			phase_ticks[world.phase] += 1
			if i % 2 == 0:
				var snap := Protocol.encode_snapshot(series, i, {0: i})
				dict_bytes += var_to_bytes(snap).size() + 1
				var n := SnapshotCodec.encode(snap).size() + 1
				bin_bytes += n
				snaps += 1
				if world.phase == World.Phase.LIVE:
					live_bytes += n
					live_snaps += 1
			while not in_flight.is_empty() and in_flight[0][0] <= i:
				var acked: int = in_flight.pop_front()[1]
				deltas.ack(0, acked)
				for h in hosts:
					for id in h.peer_athlete:
						h.deltas.ack(id, acked)
			if rate.due(i, world.phase):
				var snap := Protocol.encode_snapshot(series, i, {0: i})
				sent_bytes += SnapshotCodec.encode(snap).size() + 1
				var n := deltas.encode(0, snap).size() + 1
				delta_bytes += n
				delta_snaps += 1
				if world.phase == World.Phase.LIVE:
					delta_live_bytes += n
					delta_live_snaps += 1
				in_flight.append([i + rtt_ticks, i])
				for k in hosts.size():   # alternate which host goes first, so neither always gets a warm cache
					var h: int = k if delta_snaps % 2 == 0 else 1 - k
					var copy := snap.duplicate(true)
					var t0 := Time.get_ticks_usec()
					hosts[h].broadcast_snapshot(copy)
					host_us[h] += Time.get_ticks_usec() - t0
		var secs := ticks / Tick.HZ
		print("SNAPBENCH %dv%d dict=%d B bin=%d B live=%d B delta=%d B live=%d B egress=%.1f->%.1f->%.1f KB/s phase=%d/%d/%d%% rtt=%d ms" % [
			size, size, dict_bytes / snaps, bin_bytes / snaps, live_bytes / maxi(live_snaps, 1), delta_bytes / maxi(delta_snaps, 1),
			delta_live_bytes / maxi(delta_live_snaps, 1), dict_bytes / secs / 1000.0, sent_bytes / secs / 1000.0,
			delta_bytes / secs / 1000.0, 100 * phase_ticks[0] / ticks, 100 * phase_ticks[1] / ticks, 100 * phase_ticks[2] / ticks, rtt_ms])
		if viewers > 0:
			var out := [0, 0]   # snapshot bytes: seated peers, viewers (host with viewers)
			for id in hosts[1].bytes_to:
				out[int(not hosts[1].peer_athlete.has(id))] += hosts[1].bytes_to[id]
			print("VIEWBENCH %dv%d seated=%d viewers=%d host=%.0f/%.0f us per snapshot viewer=%.0f us/s %.1f encodes/s %.2f KB/s each %.0f%% of egress" % [
				size, size, size * 2 - 1, viewers, host_us[0] / float(delta_snaps), host_us[1] / float(delta_snaps),
				(host_us[1] - host_us[0]) / secs, hosts[1].deltas.viewer_encodes / secs, out[1] / float(viewers) / secs / 1000.0,
				100.0 * out[1] / (out[0] + out[1])])
		for h in hosts:
			h.free()
	quit()
