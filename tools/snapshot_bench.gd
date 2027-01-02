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
##
##   godot --headless --path . -s res://tools/snapshot_bench.gd [-- --minutes=2 --rtt_ms=100]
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

func _init() -> void:
	var seconds := 120.0
	var rtt_ms := 100.0
	for a in OS.get_cmdline_user_args():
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
				deltas.ack(0, in_flight.pop_front()[1])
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
		var secs := ticks / Tick.HZ
		print("SNAPBENCH %dv%d dict=%d B bin=%d B live=%d B delta=%d B live=%d B egress=%.1f->%.1f->%.1f KB/s phase=%d/%d/%d%% rtt=%d ms" % [
			size, size, dict_bytes / snaps, bin_bytes / snaps, live_bytes / maxi(live_snaps, 1), delta_bytes / maxi(delta_snaps, 1),
			delta_live_bytes / maxi(delta_live_snaps, 1), dict_bytes / secs / 1000.0, sent_bytes / secs / 1000.0,
			delta_bytes / secs / 1000.0, 100 * phase_ticks[0] / ticks, 100 * phase_ticks[1] / ticks, 100 * phase_ticks[2] / ticks, rtt_ms])
	quit()
