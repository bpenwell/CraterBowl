extends SceneTree
## Two-process net test (client side). Run with: -- --join=127.0.0.1 --port=N
## against a host started with: -- --host --port=N --playclock=4
## --host-loss (#56): join, print "NET HOSTLOSS ARMED" once in the match, then expect the
## host to be killed (net_test.sh does it) and assert we land on the menu with
## "Host disconnected". #86: within NetSession.DROP_AFTER (+ slack) of the host's last
## packet, after the "Connection to host lost…" banner (ENet alone took 5.8-9.7 s).
## #279: measured like the watchdog measures it: wall time from the last packet minus our own
## frame hitches beyond SILENCE_STEP_MAX, which the watchdog deliberately doesn't count.
## --host-loss --in-lobby (#175): the same, but armed after sitting unready in a quiet private
## lobby for QUIET_LOBBY (longer than DROP_AFTER: the host's heartbeat must keep it up).
## --watch (#868): join by the invite code as a spectator, the way the menu's WATCH button does:
## wait in the lobby without a seat (writes --lobby-file= so net_test.sh starts the player then),
## follow the 5v5 match from the broadcast camera, then leave through the Esc menu's Leave match.
## #898: its lobby screen reads `Watching: 1/4`. The player's lobby screen counts that process, then
## its own bare spectator joining (2/4) and hanging up (1/4) before it readies.

const ScoreColumn := preload("res://src/sim/replay_scoreboard.gd").Column
const SnapshotRate := preload("res://src/net/snapshot_rate.gd")

var main
var f := 0
var ok := true
var aid := -1
var snaps := 0
var echoed_input_seq := 0
var input_acks_valid := true
var start_x := INF
var max_dx := 0.0
var replay_start_frame := -1
var replay_frame_count := 0
var replay_input_seq := 0
var got_snap_event := false
var saw_snap_hike := false
var got_opening_tip := false
var opening_dead_snapshots := 0
var got_opening_interception := false
var saw_live := false
var opening_play_clock := -1.0
var next_play_clock := -1.0
var bad_snap_sent_at := -1
var bad_snap_rejected := false
var last_server_x := INF
var aid_before_swap := -1
var aid_before_pick := -1
var team_swap_rejected := false
var pick_rejected := false
var equipped_number := ""
var quick_chat_echoes: Array[String] = []
var ping_echoes := []          # #862: [target, spot] of our own pings the host sent back
var pings_from_others := 0     # pings from anyone else: the host (the other team) must never reach us
var first_team := -1
var saw_lobby := false
var spectator: NetSession
var spectator_snapshots := 0
var spectator_acks_empty := true
var spectator_saw_snap := false
var spectator_live := 0        # #891: LIVE snapshots the bare viewer got
var spectator_off_slot := 0    # ... on a tick no 15 Hz slot holds, in the phase of the one before
var spectator_phase := -1
var lobby_size := 0
var quarter_lobby_seen := false
var quarter_clock_seen := false
var pass_marker_off_in_lobby := false
var opponent_names_off_in_lobby := false   # #505
var role_preference_seen := false
var seat_seen := false        # #856: the client's F key took HOME QB/LB and the host echoed it
var seat_returned := false    # then back to Auto, so kickoff seats it as before
var watch_base := -1          # #898: viewer places in our first lobby state (net_test.sh's --watch process: 1)
var watch_stage := 0          # 1: our lobby screen counted the bare spectator in; 2: then out again
var ready_wait := 0           # frames the ready key has waited on that after the seat picks (-1: pressed)
var mercy_in_lobby := false
var lobby_code := ""
var lead_samples := 0
var was_locked := false     # C08d: joiner (defense) started in stance per host snapshot
var broke_stance := false   # host snapshot shows the lock cleared after our Space
var crossed_line := false   # predicted defender ever past the neutral zone
var defense_call_seen := false
var defense_recall_seen := false
var sent_timeout := false
var got_timeout_event := false
var timeout_confirmed := false
var requested_twins := false
var saw_twins := false
var requested_slants := false
var called_run := false
var sent_hot := false       # #347: remote QB pressed H then F on Slants
var saw_hot := false        # the host's snapshot names the hot receiver on OUT
var hot_cleared := false    # the audible to Inside Zone cleared it on the client
var sent_custom := false
var custom_seen := false   # a drawn custom play went to the host and came back (custom_call event + "*" snapshots)
const NET_BOOK := {"id": "pb1", "name": "Net Book", "side": "offense", "size": 5, "plays": [
	{"name": "Net Drawn", "kind": "pass", "formation": 1, "routes": {1: [Vector2(0, 6), Vector2(5, 9)], 2: "GO"}}]}
var snapped_run := false
var motion_sent_at := -1    # #348: frame the remote QB pressed Z on Inside Zone
var motion_from := Vector2.ZERO
var saw_motion := false     # host snapshots carry the motion flag and the left WR jogging
var motion_snapped := false # ...then the snap
var motion_reset := false   # and the next down's snapshots clear the flag
var motion_reset_checked := false
var motion_los := 0.0
var sent_handoff := false
## #822: reach for the host's hanging pass (net_host.gd _offer_reach_catch). 0 waiting, 1 pressed
## at 2.4 yd, 2 released, 3 at 1.5 yd without reach, 4 pressed again, 5 done.
var reach_step := 0
var reach_step_at := 0
var host_flags_reach := false   # the latest snapshot's REACH_FLAG on our athlete
var reach_on_host := false      # press: the host's snapshot flagged us reaching...
var reach_predicted := false    # ...and our own prediction reached with it
var reach_off_host := false     # release: the flag cleared
var reach_missed := false       # 1.5 yd without reach: still in the air after REACH_MISS_FRAMES
var reach_caught := false       # held reach: the host's catch event names us
const REACH_MISS_FRAMES := 30
const CatchReach := preload("res://tests/flow/catch_reach_driver.gd")
const REACH_FLAG := preload("res://src/net/protocol.gd").REACH_FLAG
var handoff_to := -1
var remote_handoff_confirmed := false
var sent_grounding_throw := false
var got_grounding_flag := false
var checked_retreated_keeper := false
var xp_before := 0
var games_before := 0
var had_first_td := false
var had_first_win := false
var got_awards := false
var got_summary := false
var final_seen := false      # #934: the host's summary arrived (it follows the awards): the final checks are due
var got_contested_interception := false
var sideline_catch := false
var sideline_incomplete := false
var saw_grounded_breakup := false
var shared_td_line := false   # the host Ann's touchdown sits in the name-keyed summary (#200)
var rematch_voted_at := -1  # #26: frame we voted Rematch (the host votes at the final whistle)
var rematch_vote_us := -1
var rematch_frame := -1      # frame the host's `rematch` event arrived
var aid_before_rematch := -1
var rematch_after := -1.0    # s from our vote to the host's go
var team_before := -1
var seq_at_rematch := 0
var host_loss := false      # #56 mode
var in_lobby := false       # #175: the host dies while we wait in its lobby
var lobby_since_us := -1    # wall clock of the first lobby state
var armed_at := -1
var armed_us := -1          # wall clock at arming (physics frames lag it under load, #279)
var last_host_us := -1      # #86: wall clock of the last packet from the host (what resets the watchdog)
var stall_banner_seen := false
var lost_after := -1.0      # s (wall) from the last packet to host_lost
var own_hitch := 0.0        # #279: s of our own frame gaps past SILENCE_STEP_MAX since that packet
var lost_hitch := -1.0      # own_hitch when host_lost fired
var lost_silence := -1.0    # the watchdog's own clock (host_silence) when host_lost fired
var _frame_us := -1         # wall clock of the previous process frame
var _quitting := false
var watch_mode := false     # #868
var watch_lobby_at := -1    # frame the spectator's lobby screen was checked
var watch_live_at := -1     # frame spectator_started arrived
var watch_left_at := -1     # frame Leave match was pressed
const NetSession := preload("res://src/net/net_session.gd")
const HOST_LOSS_SLACK := 0.75   # s over DROP_AFTER: frame granularity + the kill landing mid-gap
const QUIET_LOBBY := NetSession.DROP_AFTER + 1.0   # s nothing changes in the lobby before the kill (#175)
## #934: the final checks run when the host's summary arrives, not at a fixed frame (frame 1500 lost its margin as host
## fixtures grew). This wall-clock cap (s since launch) only ends a host that never gets there: the flow ends ~30 s after
## launch on an idle box (frame ~1100), a hung fixture may wait 15 s (#822), so 90 s is well past it. net_test.sh's caps sit above it.
const FINAL_DEADLINE := 90.0

func check(cond: bool, msg: String) -> void:
	print(("  NET OK   " if cond else "  NET FAIL ") + msg)
	if not cond:
		ok = false

## A cue still playing at exit leaks in Godot 4.3's audio teardown; net_test.sh fails on that (#659).
func _quit_quietly(code: int) -> void:
	_quitting = true
	await load("res://tests/audio_drain.gd").quiet(self)
	quit(code)

func _on_snap(s: Dictionary) -> void:
	snaps += 1
	if aid >= 0:
		last_server_x = (s["a"] as PackedFloat32Array)[aid * 7]
		var seq: int = s.get("ack", {}).get(aid, 0)
		input_acks_valid = input_acks_valid and seq >= echoed_input_seq and seq <= main.predictor.seq
		echoed_input_seq = seq
		host_flags_reach = aid < (s["r"] as PackedInt32Array).size() / 3 and (s["r"][aid * 3 + 2] & REACH_FLAG) != 0
	if s.get("dc") == "edge_blitz" and main.world.defensive_call == "edge_blitz":
		defense_call_seen = true
	if main.series.clock.label() == "Q1 3:00" and main.series.clock.quarter_length == 180.0:
		quarter_clock_seen = true
	if got_opening_tip and bad_snap_sent_at < 0 and s["ph"] == main.World.Phase.DEAD:
		opening_dead_snapshots += 1
	if s["ph"] == 1:
		saw_live = true
	elif s["ph"] == 0:
		if not saw_live and opening_play_clock < 0.0:
			opening_play_clock = s["c"][2]
		elif saw_live and next_play_clock < 0.0:
			next_play_clock = s["c"][2]

## How many athletes on (`opponents`) the other team / my team would show a name tag's name.
func _names_shown(opponents: bool) -> int:
	var me = main.world.get_athlete(main.my_id)
	return main.world.athletes.filter(func(a): return me != null and (a.team != me.team) == opponents and main.ctx.shows_name(a.id)).size()

func _on_lobby(st: Dictionary) -> void:
	if not saw_lobby and st.get("phase", 1) == 0:
		saw_lobby = true
		var settings: Dictionary = st.get("settings", {})
		lobby_size = int(settings.get("size", 0))
		quarter_lobby_seen = settings.get("quarters") == true and settings.get("quarter_minutes") == 3
		pass_marker_off_in_lobby = st.get("settings", {}).get("pass_marker") == false
		opponent_names_off_in_lobby = settings.get("opponent_names") == false
		mercy_in_lobby = settings.get("mercy") == true
		lobby_code = str(st.get("code", ""))
		watch_base = st["watchers"] if st.get("watchers") is int else -1
		_connect_spectator.call_deferred()
		_key(KEY_V)
	elif saw_lobby and not role_preference_seen and st.get("phase", 1) == 0:
		var players: Dictionary = st.get("players", {})
		var me: Dictionary = players.get(main.net.api.get_unique_id(), {})
		if me.get("role_preference") == "QB":
			role_preference_seen = main.lobby.summary(true).contains("%s (QB)" % me["name"])
			main.lobby_key(KEY_F)   # #856: the host is on Auto, so the first open seat is HOME QB/LB
	elif role_preference_seen and not seat_returned and st.get("phase", 1) == 0:
		var me_id: int = main.net.api.get_unique_id()
		var me: Dictionary = st.get("players", {}).get(me_id, {})
		if not seat_seen and me.get("seat") == 0:
			seat_seen = main.LobbySeats.text(main.lobby, me_id).contains("HOME seats | QB/LB: %s · WR/CB 1: open" % me["name"])
			main.net.send_lobby_action({"a": "slot", "s": -1})
		elif seat_seen and me.get("seat") == -1:
			seat_returned = true   # _watch_count_step readies

## #898: after the seat picks, when nothing else changes the lobby, our lobby screen counts the bare
## spectator's viewer place in (base + 1), then, once it hangs up, out (base): only the host's
## broadcast of that leave can bring the count down. It joins again for the live-viewer checks.
## We ready after that, or 300 frames on anyway, so a broken count fails its own check, not the flow.
func _watch_count_step() -> void:
	if not seat_returned or ready_wait < 0:
		return
	ready_wait += 1
	if watch_stage == 2 or ready_wait > 300:
		ready_wait = -1
		if watch_stage == 1:
			_connect_spectator()   # the count never came down: a viewer still comes back for the live checks
		main.lobby_key(KEY_ENTER)
	elif watch_base < 0 or not main.in_lobby():
		return
	elif watch_stage == 0 and main.hud.text.contains("Watching: %d/4" % (watch_base + 1)):
		watch_stage = 1
		spectator.peer.close()   # leaves the lobby, as the Esc menu's Leave match does
		spectator.queue_free()
	elif watch_stage == 1 and main.hud.text.contains("Watching: %d/4" % watch_base):
		watch_stage = 2
		_connect_spectator()

func _connect_spectator() -> void:
	var address: Dictionary = main.InviteCode.decode(lobby_code)
	spectator = NetSession.new()
	root.add_child(spectator)
	spectator.snapshot_received.connect(func(s):
		spectator_snapshots += 1
		spectator_acks_empty = spectator_acks_empty and s.get("ack", {}).is_empty()
		spectator_live += int(s["ph"] == main.World.Phase.LIVE)
		spectator_off_slot += int(s["t"] % SnapshotRate.EVERY_IDLE != 0 and s["ph"] == spectator_phase)
		spectator_phase = s["ph"])
	spectator.event_received.connect(func(event, _data):
		spectator_saw_snap = spectator_saw_snap or event == "snap")
	check(spectator.join(address["ip"], address["port"], true) == OK, "spectator connects by the same invite code")

func _on_welcome(id: int) -> void:
	aid = id
	if first_team < 0 and main.profile.install_id != "":   # once: net_test.sh matches this against what the host received (#102)
		print("NET client install id %s" % main.profile.install_id)
	if first_team < 0:
		first_team = main.world.get_athlete(id).team
		if not host_loss:
			main.net.quick_chat.received.connect(func(by, preset):
				if by == id:
					quick_chat_echoes.append(preset))
			main.net.quick_chat.send("invalid")
			main.net.quick_chat.send("nice_catch")
			main.net.quick_chat.send("my_bad")
			main.net.team_ping.received.connect(func(by, target, spot):
				if by == id:
					ping_echoes.append([target, spot])
				else:
					pings_from_others += 1)
			main.net.team_ping.send(99, Vector2(10, 20))    # no athlete 99 in a 5v5
			main.net.team_ping.send(-1, Vector2(1e6, 20))   # off the field
			main.net._send(1, {"k": "ping_at", "by": id, "t": -1, "p": Vector2(5, 5)}, true)   # only the host delivers
			main.net._send(1, {"k": "ping", "by": 0, "t": -1, "p": Vector2(10, 20)}, true)   # claims athlete 0: the host uses our seat
			main.net.team_ping.send(-1, Vector2(12, 20))    # inside the sender's 1 s cooldown
			main.text_chat.say("hello from the joiner", false)   # #863: through the host and back

func _on_event(n: String, _d: Dictionary) -> void:
	if n == "snap":
		got_snap_event = true
	if got_snap_event and bad_snap_sent_at < 0:
		if n == "incomplete" and _d.get("reason") == "breakup":
			got_opening_tip = true
		if n == "interception":
			got_opening_interception = true
	if n == "timeout" and _d.get("team") == 1 and _d.get("remaining") == 2:
		got_timeout_event = true
	if n == "handoff" and _d.get("by") == aid:
		handoff_to = int(_d["to"])
	if n == "catch" and _d.get("by") == aid and reach_step == 4:
		reach_caught = true
	if n == "interception" and _d.get("team") == 1 and (_d.get("at", Vector2.ZERO) as Vector2).y > 38.0:
		got_contested_interception = true
	if n == "catch" and (_d.get("at", Vector2.ZERO) as Vector2).x < 0.0:
		sideline_catch = true
	if n == "incomplete" and _d.get("reason") == "caught_out_of_bounds":
		sideline_incomplete = true
	if n == "flag" and _d.get("type") == "intentional_grounding":
		got_grounding_flag = true
	if n == "awards":
		got_awards = true
		var id_keys := func(m): return m is Dictionary and m.keys().all(func(k): return k is int)
		check(main.player_name == "Ann" and id_keys.call(_d["xp"]) and id_keys.call(_d.get("ctx")),
			"awards carry only athlete-id keys, no display-name entry (#156, #257)")
		var line: Dictionary = _d["ctx"].get(aid, {}).get("line", {})
		check(line.get("comp", 0.0) == 0.0 and line.get("pass_yds", 0.0) == 0.0,
			"replacement QB's network award excludes the previous player's completion and passing yards")
		check(line.get("car", 0.0) == 1.0 and line.get("rush_yds", 0.0) == 7.0,
			"QB's network award includes the fumbled keeper and excludes the previous player's run")
	if n == "rematch":
		aid_before_rematch = aid
		aid = main.my_id   # #695: a Shuffle moves us without a welcome; our acks follow the new athlete
		rematch_frame = f
		rematch_after = (Time.get_ticks_usec() - rematch_vote_us) / 1e6
		seq_at_rematch = echoed_input_seq
	if n == "summary":
		final_seen = true
		got_summary = _d.get("mine") is Dictionary and _d["mine"].has(aid)
		shared_td_line = _d.get("lines", []).any(func(l): return str(l).begins_with("Ann ") and str(l).contains("1TD"))
		check(_d.get("lines", []).any(func(l): return str(l).begins_with("P99 QB: 1/1 20yd 0TD 0INT")),
			"network match summary credits the original thrower's 20 yards on the fumbled completion")

func _initialize() -> void:
	host_loss = OS.get_cmdline_user_args().has("--host-loss")
	in_lobby = OS.get_cmdline_user_args().has("--in-lobby")
	watch_mode = OS.get_cmdline_user_args().has("--watch")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	if host_loss or watch_mode:
		current_scene = main   # like a real launch, so Launch.go_to_menu swaps it out

func _physics_process(_dt: float) -> bool:
	if _quitting:
		return false
	f += 1
	if host_loss:
		return _host_loss_step()
	if watch_mode:
		return _watch_step()
	if f == 2:
		xp_before = main.profile.xp
		games_before = main.profile.games
		check(xp_before == 0 and games_before == 0 and main.profile.achievements.is_empty(),
			"the network award test starts with a fresh client profile")
		had_first_td = main.profile.achievements.has("first_td")
		had_first_win = main.profile.achievements.has("first_win")
		main.net.lobby_received.connect(_on_lobby)
		main.net.welcomed.connect(_on_welcome)
		main.net.snapshot_received.connect(_on_snap)
		main.net.event_received.connect(_on_event)
	_watch_count_step()
	if aid >= 0 and snaps > 3:
		var x: float = main.world.get_athlete(aid).position.x
		if start_x == INF:
			start_x = x
			main.do_action({"a": "defense", "p": "edge_blitz"})
			var me = main.world.get_athlete(aid)
			was_locked = me.set_lock or me.role == main.Athlete.Role.DL
			_key(KEY_SPACE)   # #142: one press alone does nothing on a set defender...
			_key(KEY_SPACE)   # ...the double-tap sends one snap action: break stance over the wire
			main.input_override = Vector2(1, 0)  # strafe right (legal presnap once roaming)
		if not broke_stance and not saw_live and main.world.phase == 0 and not main.world.get_athlete(aid).set_lock:
			broke_stance = true
		var a = main.world.get_athlete(aid)
		if main.world.phase == 0 and a.team != main.world.offense_team and a.position.y < main.world.los_y + 0.5 - 0.001:
			crossed_line = true

		max_dx = maxf(max_dx, x - start_x)
	# With prediction, the locally shown position leads the last raw server state while moving.
	if aid >= 0 and main.input_override == Vector2(1, 0) and last_server_x != INF and main.world.phase == 0:
		if main.world.get_athlete(aid).position.x - last_server_x > 0.02:
			lead_samples += 1
	if got_snap_event and not saw_snap_hike and main.world.phase == main.World.Phase.LIVE:
		var center = main.world.find_role(main.world.offense_team, main.Athlete.Role.C)
		if center != null:
			var pose = main.views[center.id].pose
			saw_snap_hike = pose != null and pose.hike_weight > 0.4 \
				and main.ball_view.global_position.y < main.T.BALL_CARRY_HEIGHT - 0.08
	if got_opening_tip and replay_start_frame < 0 and main.world.phase == main.World.Phase.DEAD:
		_key(KEY_V)
		check(main.replay_active and not main.replay.last_play().is_empty(), "V opens the host's first finished down")
		if main.replay_active:
			_key(KEY_SPACE)
		replay_start_frame = f
		replay_frame_count = main.replay.frames.size()
		replay_input_seq = main.predictor.seq
	if replay_start_frame >= 0 and f == replay_start_frame + 12:
		check(main.replay_active and main.replay.paused and main.predictor.seq == replay_input_seq,
			"joiner paused the clip and stopped sending movement")
		check(main.replay.frames.size() == replay_frame_count + 12 / main.Replay.FRAME_EVERY,
			"joiner continued recording during twelve ticks of replay")
		var recorded: PackedFloat64Array = main.replay.scoreboard.at(main.replay.frames.size() - 1)
		check(not recorded.is_empty() and recorded[ScoreColumn.HOME] == main.series.score[0]
			and recorded[ScoreColumn.AWAY] == main.series.score[1] and recorded[ScoreColumn.POSSESSION] == main.world.possession_team(),
			"joiner records the current host score and possession while its clip is paused")
		if main.replay_active:
			_key(KEY_V)
	# After the first play ends and the next presnap begins, try an illegal defense snap.
	if saw_live and bad_snap_sent_at < 0 and main.world.phase == 0:
		main.input_override = Vector2.ZERO
		main.do_action({"a": "snap"})
		main.do_action({"a": "recall_call"})
		bad_snap_sent_at = f
	if bad_snap_sent_at > 0 and f == bad_snap_sent_at + 30:
		bad_snap_rejected = main.world.phase == 0
		defense_recall_seen = main.world.defensive_call == "edge_blitz"
		aid_before_swap = aid
		main.do_action({"a": "team"})
	if bad_snap_sent_at > 0 and f == bad_snap_sent_at + 60:
		team_swap_rejected = aid == aid_before_swap and main.world.get_athlete(aid).team == first_team
		aid_before_pick = aid
		main.do_action({"a": "pick", "slot": 0})
	if bad_snap_sent_at > 0 and f == bad_snap_sent_at + 90:
		pick_rejected = aid == aid_before_pick and main.world.get_athlete(aid).team == first_team
		equipped_number = main.views[aid].number_text
	if bad_snap_sent_at > 0 and f > bad_snap_sent_at + 90:
		_test_remote_handoff()
	if remote_handoff_confirmed and reach_step < 5:
		_test_reach()
	if main.last_whistle == "BREAKUP" and main.world.phase == main.World.Phase.DEAD:
		var b = main.world.ball
		if b.holder_id < 0 and b.position.z > 0.3:
			saw_grounded_breakup = saw_grounded_breakup or is_equal_approx(main.ball_view.position.y, main.pres.Football.RADIUS)
	if remote_handoff_confirmed and not sent_grounding_throw and main.world.los_y == 42.0 and main.world.ball.is_held_by(aid):
		main.pov_enabled = false
		main.aim_point = Vector2(4.0, 22.0)
		sent_grounding_throw = true
		_key(KEY_J)
	if remote_handoff_confirmed and not checked_retreated_keeper:
		_check_retreated_keeper()
	if rematch_voted_at < 0 and (final_seen or Time.get_ticks_msec() > FINAL_DEADLINE * 1000.0):
		print("NET final checks at frame %d, %.1f s after launch (%s)" % [f, Time.get_ticks_msec() / 1000.0,
			"the host's summary arrived" if final_seen else "deadline, no summary from the host"])
		check(saw_grounded_breakup, "the client's elevated dead ball falls to turf after a breakup")
		check(saw_lobby and lobby_size == 5 and lobby_code.length() == 11, "joined by code into the private lobby (5v5, code %s)" % lobby_code)
		check(quarter_lobby_seen and quarter_clock_seen, "host lobby Q and H select three-minute quarters on both machines")
		check(pass_marker_off_in_lobby and not main.lobby.settings["pass_marker"], "host I disables the pass marker on the client through match start")
		check(opponent_names_off_in_lobby and _names_shown(true) == 0 and _names_shown(false) > 0,
			"host O hides opponents' names on the client; teammates' still show (#505)")
		check(role_preference_seen, "the host echoed the client's QB preference before ready")
		check(seat_seen and seat_returned, "the client's F key picked HOME QB/LB, its lobby listed it, and Auto gave it back (#856)")
		check(watch_base == 1 and watch_stage == 2, "the lobby counted the --watch process (%d) and our viewer joining and leaving (stage %d of 2, #898)" % [watch_base, watch_stage])
		check(mercy_in_lobby and main.series.mercy_enabled, "host R enables the mercy rule in the lobby and the live snapshot")
		check(aid >= 0, "readied up -> match started -> welcomed with athlete %d" % aid)
		check(first_team == 1, "joiner initially placed on the opponent team")
		check(quick_chat_echoes == ["nice_catch"], "the host rejects invalid and repeated presets and echoes the accepted one")
		check(ping_echoes == [[-1, Vector2(10, 20)]] and pings_from_others == 0,
			"the host drops bad, spoofed and over-rate pings, echoes the valid one under our seat, and keeps the other team's ping (%s, %d)" % [ping_echoes, pings_from_others])
		check(main.text_chat.lines.any(func(l): return str(l[0]) == "TEAM · Ann: hello from the joiner"),
			"the joiner's team text line comes back from the host into its chat log, host-named (#863)")
		_check_link_quality()
		check(main.match_size == 5 and main.world.athletes.size() == 10, "client adopted host's 5v5 (%d athletes)" % main.world.athletes.size())
		check(snaps > 20, "receiving snapshots (%d)" % snaps)
		check(input_acks_valid and echoed_input_seq > 0, "host acknowledges movement inputs in sequence")
		check(max_dx > 2.0, "own input moved own athlete on server (dx %.1f)" % max_dx)
		check(was_locked, "joiner on defense starts in stance")
		check(broke_stance, "defense Space broke stance via the host (snapshot lock cleared)")
		check(not crossed_line, "predicted defender never past the neutral zone")
		check(lead_samples > 10, "own athlete predicted ahead of server state (%d frames)" % lead_samples)
		check(replay_start_frame >= 0 and f > replay_start_frame + 12, "instant replay exercised on the connected joiner")
		check(saw_live and got_snap_event, "host auto-snap reached client (snapshot LIVE + reliable event)")
		check(saw_snap_hike, "the joiner draws the snap below carry height while the center follows through")
		check(got_opening_tip and not got_opening_interception, "host's opening short pass reaches the client as a breakup")
		check(opening_dead_snapshots >= 4, "snapshots continue through the host's instant replay (%d)" % opening_dead_snapshots)
		check(opening_play_clock > 0.0 and opening_play_clock <= 4.0,
			"lobby match opens with the host's short play clock (%.2f s)" % opening_play_clock)
		check(next_play_clock >= 3.0 and next_play_clock <= 4.0,
			"client sees the short play clock reset on the next down (%.2f s)" % next_play_clock)
		check(defense_recall_seen, "remote defender recalled the previous snap's call")
		check(defense_call_seen, "defensive selection reached host and returned in a snapshot")
		check(bad_snap_rejected, "defense snap rejected by server")
		check(team_swap_rejected, "legacy team request preserves the host assignment")
		check(equipped_number == "88", "my equipped #88 round-tripped through the host (%s)" % equipped_number)
		check(pick_rejected, "legacy slot request preserves the host assignment")
		check(timeout_confirmed and got_timeout_event, "remote T decrements only its team's timeouts and broadcasts the event")
		check(got_contested_interception, "the client receives the host's contested interception")
		check(sideline_catch and sideline_incomplete, "client receives both sideline catch rulings from the host")
		check(saw_twins, "remote QB's Twins Right choice returns in the host lineup")
		check(requested_slants and called_run, "remote QB audibles from Slants to Inside Zone in the play picker")
		check(saw_hot and hot_cleared, "remote QB's H/F hot route returns in host snapshots and the audible clears it (#347)")
		check(custom_seen, "remote QB calls a drawn play from a custom playbook; the host's custom_call event and \"*\" snapshots bring it back")
		check(saw_motion and motion_snapped and motion_reset,
			"remote QB's Z sends the left WR in motion (host flag + his jog), Space snaps, the next down clears it (#348) [sent %d saw %s snapped %s reset %s]" % [motion_sent_at, saw_motion, motion_snapped, motion_reset])
		check(remote_handoff_confirmed, "client QB hands off through G and sees the host's RB possession")
		check(remote_handoff_confirmed and main.controlled_id == aid, "online QB keeps the same athlete after the handoff")
		check(reach_on_host and reach_predicted, "held left click reaches online: the client predicts it and the host flags it back (#822)")
		check(reach_off_host, "releasing left click clears the host's reach flag")
		check(reach_missed, "without reach the host's pass hangs %d frames at 1.5 yd uncaught" % REACH_MISS_FRAMES)
		check(reach_caught, "holding reach again catches it on the host (catch event names the joiner) [step %d]" % reach_step)
		check(sent_grounding_throw and got_grounding_flag, "online J throw receives the host's grounding flag")
		check(checked_retreated_keeper, "received the host's retreated keeper snapshot")
		if not final_seen:   # #934: no final whistle, so the awards and rematch checks below can't pass: skip them
			check(false, "the host never sent its awards and summary within %.0f s of launch (frame %d; handoff confirmed %s, awards %s): a host fixture hung"
				% [FINAL_DEADLINE, f, remote_handoff_confirmed, got_awards])
			print("NET FLOW FAIL")
			_quit_quietly(1)
			return false
		var xp_delta: int = main.profile.xp - xp_before
		var games_delta: int = main.profile.games - games_before
		check(got_awards and xp_delta == 100 and games_delta == 1,
			"same-named losing client receives only its own 100 XP (award received: %s, XP: %+d, games: %+d)"
			% [got_awards, xp_delta, games_delta])
		check(main.profile.achievements.has("first_td") == had_first_td
			and main.profile.achievements.has("first_win") == had_first_win,
			"host's touchdown and win leave the client's achievements as they were")
		var mine: Array = main.match_overview()["my_lines"]
		check(got_summary and shared_td_line and not mine.any(func(l): return str(l).contains("1TD")),
			"same-named client's Your game leaves out the host Ann's touchdown line (%s)" % str(mine))
		# The earlier grounding fixture also records the local QB’s incomplete pass, and the #822 reach fixture his catch.
		check(mine.filter(func(l): return str(l).contains(" car ")) == ["QB: 0/1 0yd 0TD 0INT | 1 rec 0yd 0TD | 1 car 7yd 0TD"],
			"QB's Your game shows only the local player's fumbled keeper (%s)" % str(mine))
		_vote_rematch()
	if rematch_voted_at >= 0 and (f == rematch_voted_at + 600 or (rematch_frame >= 0 and f == rematch_frame + 60)):
		_check_rematch()
		check(spectator != null and spectator.watching and spectator.my_athlete == -1 and spectator.host_athletes == 10,
			"the 5v5 host welcomes the viewer without an athlete")
		check(spectator_snapshots > 0 and spectator_acks_empty and spectator_saw_snap,
			"the viewer receives live snapshots with empty input acks and snap events")
		check(spectator_live > 0 and spectator_off_slot == 0,
			"the viewer gets 15 Hz in LIVE too: every snapshot on a slot or a phase change (%d of %d LIVE, %d off a slot, #891)" % [spectator_live, spectator_snapshots, spectator_off_slot])
		print("NET FLOW " + ("PASS" if ok else "FAIL"))
		_quit_quietly(0 if ok else 1)
	return false

## #885: the host's once-a-second `nq` table names both humans, a real non-zero round trip for us and
## rtt 0 for the host itself, every value clamped; our own ENet link to the host reads non-zero too;
## the Tab board's ping rows match it (one per human, no bots).
func _check_link_quality() -> void:
	var q = main.net.quality
	var clamped: bool = q.table.keys().all(func(k): return q.clean(q.table[k]) == q.table[k])
	check(q.mine.size() == 3 and q.mine[0] > 0 and q.clean(q.mine) == q.mine,
		"the client reads its own link to the host from ENet: %s (#885)" % [q.mine])
	check(q.table.size() == 2 and q.table.get(aid, [0])[0] > 0 and q.table.values().has([0, 0, 0]) and clamped,
		"the host's connection table: a non-zero rtt for us and the host's own row %s (#885)" % [q.table])
	var shown: PackedStringArray = main.ctx.net_hud.lines()
	var built: Dictionary = main.ctx.net_hud._shown   # the rows may be a frame behind a table that just landed
	# Names aren't checked: a client doesn't know who sits where yet (#915), so its own row reads Bot.
	check(shown.size() == 2 and Array(shown).any(func(l): return l.ends_with(" %d ms" % built.get(aid, [0])[0]))
		and Array(shown).any(func(l): return l.ends_with(" HOST")),
		"the Tab board's ping table lists both humans and no bots: %s (#885)" % [shown])

## #26: at FINAL the vote is open to both humans; our F (#695: Shuffle) makes it 2 of 2 with the host's.
func _vote_rematch() -> void:
	check(main.rematch.shown.get("of") == 2 and main.rematch.layer.visible,
		"the host's rematch vote reached the client at FINAL (%s)" % str(main.rematch.shown))
	team_before = main.world.get_athlete(aid).team if aid >= 0 else -1
	rematch_voted_at = f
	rematch_vote_us = Time.get_ticks_usec()
	var ev := InputEventKey.new()
	ev.keycode = KEY_F   # the Shuffle key: dive's (does nothing after the whistle)
	ev.pressed = true
	main.rematch._unhandled_key_input(ev)
	check(main.rematch.voted and main.rematch.shuffle and main.rematch.holds(), "F votes Shuffle, and the post-game holds for the vote")

## #26/#695: the Shuffle passed and the host started a new match on this session: the host rated
## us 1500 (itself unrated), so the draft moved us from team 1 to team 0 on a new athlete with no
## new welcome; a fresh 0-0 match, our #88 look kept, and the host still taking our inputs.
func _check_rematch() -> void:
	check(rematch_frame >= 0 and rematch_after >= 0.0 and rematch_after < 10.0,
		"2 of 2 voted: the host started the rematch %.2f s after our vote" % rematch_after)
	var old_aid := aid_before_rematch
	var me = main.world.get_athlete(aid)
	check(aid == main.my_id and aid != old_aid and main.controlled_id == aid and main.net.my_athlete == aid and me != null and me.team == 0 and team_before == 1,
		"the Shuffle re-drafted us by rating: athlete %d team %d -> athlete %d team %d" % [old_aid, team_before, aid, me.team if me else -1])
	check(main.series.score == [0, 0] and not main.series.is_final() and main.postgame == null and not main.rematch.layer.visible,
		"the rematch is a fresh match: 0-0, not final, post-game and vote closed")
	check(main.series.mercy_enabled and not main.series.mercy_ended, "the rematch keeps the mercy setting")
	check(main.views[aid].number_text == "88", "our #88 look carried into the rematch (%s)" % main.views[aid].number_text)
	check(input_acks_valid and echoed_input_seq > seq_at_rematch,
		"the host keeps acknowledging our inputs after the rematch (seq %d -> %d)" % [seq_at_rematch, echoed_input_seq])

func _check_retreated_keeper() -> void:
	var world = main.world
	if world.los_y != 37.0 or not world.ball.is_held_by(aid) or world.get_athlete(aid).position.y > world.los_y:
		return
	checked_retreated_keeper = true
	check(world.ball_crossed_los and not main.can_pass() and not main.pov_active(),
		"snapshot closes the passing preview behind the line after a keeper crosses")
	_key(KEY_J)
	check(not main.charging and world.ball.is_held_by(aid), "retreated online keeper presses J without starting a throw")

func _test_remote_handoff() -> void:
	var w = main.world
	var me = w.get_athlete(aid)
	if me == null or me.team != 1:
		return
	if saw_motion and not motion_snapped and w.phase == w.Phase.LIVE:
		motion_snapped = true
		motion_los = w.los_y
	if motion_snapped and not motion_reset_checked and w.los_y != motion_los:   # the next down (its presnap is brief here)
		motion_reset_checked = true
		motion_reset = w.motion_t < 0.0
	if w.offense_team != 1 or me.role != main.Athlete.Role.QB:
		return
	if not sent_timeout and w.phase == w.Phase.PRESNAP:
		_key(KEY_T)
		sent_timeout = true
	if sent_timeout and main.series.clock.timeouts == [3, 2]:
		timeout_confirmed = true
	if timeout_confirmed and w.phase == w.Phase.PRESNAP and not requested_twins:
		main.do_action({"a": "formation", "f": w.Formation.TWINS_RIGHT})
		requested_twins = true
	if requested_twins and w.phase == w.Phase.PRESNAP and w.offensive_formation() == w.Formation.TWINS_RIGHT:
		saw_twins = true
	if saw_twins and w.phase == w.Phase.PRESNAP:
		if not requested_slants:
			requested_slants = _press_play_card("Slants")
		elif not sent_hot and w.play_name == "Slants" and w.route_of.values().has("SLANT"):
			_key(KEY_H)   # left WR
			_key(KEY_F)   # SLANT -> OUT
			sent_hot = true
		elif sent_hot and not saw_hot:
			saw_hot = w.hot_route_id == w.receivers_in_order()[0].id and w.route_of.get(w.hot_route_id) == "OUT"
		elif saw_hot and not custom_seen and (w.play_name == "Slants" or not main.playbooks.books["offense"].is_empty()):
			if main.playbooks.books["offense"].is_empty():
				main.playbooks.use_book("offense", NET_BOOK)
			elif not sent_custom:
				sent_custom = _press_play_card("Net Drawn")
			elif w.play_name == "Net Drawn" and not w.custom_play.is_empty() and w.route_of.values().any(func(r): return r is PackedVector2Array):
				custom_seen = true
				main.playbooks.use_book("offense", {})
		elif not called_run and custom_seen:
			called_run = _press_play_card("Inside Zone")
	if called_run and w.play_name == "Inside Zone" and w.hot_route_id == -1:
		hot_cleared = true
	if called_run and not snapped_run and w.phase == w.Phase.PRESNAP and w.play_name == "Inside Zone":   # #348: Z first
		var wr = w.receivers_in_order()[0]
		if motion_sent_at < 0:
			motion_from = wr.position
			_key(KEY_Z)
			motion_sent_at = f
		elif not saw_motion:
			saw_motion = w.motion_t >= 0.0 and wr.position.distance_to(motion_from) > 0.3
	if not snapped_run and w.phase == w.Phase.PRESNAP and w.play_name == "Inside Zone" and motion_sent_at >= 0 			and (saw_motion or f > motion_sent_at + 120):
		_key(KEY_SPACE)
		snapped_run = true
	if snapped_run and not sent_handoff and w.handoff_receiver(aid) != null:
		_key(KEY_G)
		sent_handoff = true
	var back = w.find_role(1, main.Athlete.Role.RB)
	remote_handoff_confirmed = remote_handoff_confirmed or (
		sent_handoff and back != null and back.id == handoff_to and w.ball.is_held_by(back.id))

## #822: press, release, miss and catch against net_host.gd's hanging pass, through left click.
func _test_reach() -> void:
	if reach_caught:   # the catch ended the pass: let go
		CatchReach.mouse(false)
		reach_step = 5
		return
	var w = main.world
	var me = w.get_athlete(aid)
	if me == null or w.phase != w.Phase.LIVE or w.ball.state != w.Ball.State.IN_FLIGHT or not w.forward_pass_thrown:
		return
	var gap: float = Vector2(w.ball.position.x, w.ball.position.y).distance_to(me.position)
	match reach_step:
		0:
			if me.team == w.offense_team and gap > 2.0 and gap < 3.0:
				CatchReach.mouse(true)
				reach_step = 1
		1:
			reach_predicted = reach_predicted or me.reaching   # our own prediction (reconcile replays the held reach)
			if host_flags_reach and reach_predicted:
				reach_on_host = true
				CatchReach.mouse(false)
				reach_step = 2
		2:
			if not host_flags_reach and not me.reaching:
				reach_off_host = true
				reach_step = 3
				reach_step_at = -1
		3:
			if gap < 1.8 and reach_step_at < 0:
				reach_step_at = f
			if reach_step_at >= 0 and f >= reach_step_at + REACH_MISS_FRAMES:
				reach_missed = not w.ball.is_held_by(aid)
				CatchReach.mouse(true)
				reach_step = 4

func _press_play_card(name: String) -> bool:
	var overlay = main.pres.overlay
	if not overlay.picker.visible and main.world.phase == 0 and not main.play_picker_open:
		_key(KEY_Q)   # a call closes the menu: reopen it to audible (shows next frame)
		return false
	if overlay.picker.visible:
		for button in overlay.picker_grid.get_children():
			if button.visible and button.text == name:
				button.pressed.emit()
				return true
	return false

## #56: in the match, then the host dies -> back on the menu saying why.
func _host_loss_step() -> bool:
	if f == 2:
		main.net.welcomed.connect(_on_welcome)
		main.net.snapshot_received.connect(_on_snap)
		main.net.api.peer_packet.connect(_on_host_packet)
		main.net.lobby_received.connect(func(_st):
			if lobby_since_us < 0:
				lobby_since_us = Time.get_ticks_usec())
		process_frame.connect(_count_own_hitch)
		main.net.host_stalled.connect(func():
			var b = main.get_node_or_null("LinkBanner")
			stall_banner_seen = b != null and b.visible, CONNECT_DEFERRED)
		main.net.host_lost.connect(func():
			lost_after = (Time.get_ticks_usec() - last_host_us) / 1000000.0
			lost_hitch = own_hitch
			lost_silence = main.net.host_silence)
	var quiet := 0.0 if lobby_since_us < 0 else (Time.get_ticks_usec() - lobby_since_us) / 1000000.0
	var lobby_ready: bool = in_lobby and aid < 0 and quiet >= QUIET_LOBBY and is_instance_valid(main) and main.in_lobby()
	var match_ready := not in_lobby and aid >= 0 and snaps > 5
	if armed_at < 0 and (lobby_ready or match_ready) and current_scene == main:
		armed_at = f
		armed_us = Time.get_ticks_usec()
		print("NET HOSTLOSS ARMED")
		for a in OS.get_cmdline_user_args():   # stdout is buffered: tell net_test.sh via a file
			if a.begins_with("--armed-file="):
				FileAccess.open(a.get_slice("=", 1), FileAccess.WRITE).store_string("armed\n")
	var scene = current_scene
	var on_menu: bool = scene != null and scene.scene_file_path == "res://scenes/menu.tscn" and scene.get("status_label") != null
	if on_menu or f == 3000:
		var silent := (Time.get_ticks_usec() - last_host_us) / 1000000.0
		print("NET HOSTLOSS detected %.2fs after the host's last packet, %.2fs of it our own hitches past %.2fs/frame; watchdog clock %.2fs (menu up after %.2fs)" % [lost_after, lost_hitch, NetSession.SILENCE_STEP_MAX, lost_silence, silent])
		if in_lobby:
			check(armed_at > 0, "%.0fs in a quiet lobby without a drop before the host died (%.1fs in the lobby in all)" % [QUIET_LOBBY, quiet])
		else:
			check(armed_at > 0, "in the match (athlete %d, %d snapshots) before the host died" % [aid, snaps])
		check(on_menu, "client left the frozen match for the menu after losing the host (%.1fs after arming)" % ((Time.get_ticks_usec() - armed_us) / 1000000.0))
		var status: String = scene.status_label.text if on_menu else ""
		check(status == "Host disconnected", "menu status says why: '%s'" % status)
		var bound: float = NetSession.DROP_AFTER + HOST_LOSS_SLACK
		var detect := lost_after - lost_hitch   # #279: the host's silence, not our scheduler's
		check(lost_after > 0.0 and detect <= bound, "host loss detected within %.2fs of the last packet, own hitches excluded (%.2fs)" % [bound, detect])
		check(stall_banner_seen, "'Connection to host lost…' showed before the drop")
		print("NET HOSTLOSS " + ("PASS" if ok else "FAIL"))
		_quit_quietly(0 if ok else 1)
	return false

## #868: the spectator's lobby, live broadcast view and exit, through main's real paths.
func _watch_step() -> bool:
	if f == 2:
		main.net.snapshot_received.connect(func(_s): snaps += 1)
		main.net.spectator_started.connect(func(): watch_live_at = f)
		main.net.welcomed.connect(func(id): check(false, "a spectator is never seated (welcomed onto athlete %d)" % id))
	var scene = current_scene
	if watch_lobby_at < 0 and scene == main and main.in_lobby() and not main.lobby.players.is_empty() \
			and main.hud.text.contains(main.spectator.LOBBY_LINE):
		watch_lobby_at = f
		check(main.spectating() and main.net.my_athlete == -1 and not main.net.watching, "Watch waits in the lobby without a seat")
		check(main.hud.text.contains("Ann") and not main.hud.text.contains("ready. Starts"), "the lobby lists the players and offers the spectator no ready key: %s" % main.hud.text.c_escape())
		check(not main.lobby.players.has(main.net.api.get_unique_id()), "the host's lobby gives the spectator no player place")
		check(main.hud.text.contains("Watching: 1/4"), "the spectator's lobby counts its own viewer place (#898)")
		_key(KEY_ENTER)   # a player's ready key: send_lobby_action drops it for a viewer
		print("NET WATCH lobby")
		for a in OS.get_cmdline_user_args():   # stdout is buffered: tell net_test.sh via a file
			if a.begins_with("--lobby-file="):
				FileAccess.open(a.get_slice("=", 1), FileAccess.WRITE).store_string("lobby\n")
	if watch_live_at >= 0 and watch_left_at < 0 and f >= watch_live_at + 120 and snaps > 20:
		_check_watching()
		var esc := InputEventKey.new()   # through Launch._input, as a real Esc press
		esc.keycode = KEY_ESCAPE
		esc.pressed = true
		Input.parse_input_event(esc)
		watch_left_at = f
	var launch = root.get_node_or_null("Launch")
	if watch_left_at >= 0 and f == watch_left_at + 5:
		check(launch != null and launch.menu_open(), "Esc opens the match menu for a spectator")
		var leave: Button = null
		if launch != null and launch.menu_open():
			for b in launch._overlay.find_children("*", "Button", true, false):
				if b.text == "LEAVE MATCH":
					leave = b
		check(leave != null, "the match menu offers Leave match")
		if leave != null:
			leave.pressed.emit()
	var on_menu: bool = scene != null and scene.scene_file_path == "res://scenes/menu.tscn" and scene.get("status_label") != null
	if on_menu or f == 3600:
		check(watch_lobby_at > 0 and watch_live_at > watch_lobby_at, "the spectator waited in the lobby, then the match started (frames %d, %d)" % [watch_lobby_at, watch_live_at])
		check(on_menu and scene.status_label.text == "", "Leave match returns the spectator to the menu with no error")
		print("NET WATCH " + ("PASS" if ok else "FAIL"))
		_quit_quietly(0 if ok else 1)
	return false

func _check_watching() -> void:
	check(main.spectating() and not main.in_lobby() and main.net.watching and main.net.my_athlete == -1,
		"the spectator follows the match without a seat after %d snapshots" % snaps)
	check(main.match_size == 5 and main.world.athletes.size() == 10, "the spectator rebuilt for the host's 5v5 (%dv%d)" % [main.match_size, main.match_size])
	var smp: Dictionary = main.interp.sample(main.interp.drawn_t)
	var drawn := range(main.world.athletes.size()).filter(func(i):
		return main.world.athletes[i].position.distance_to(Vector2(smp["xy"][i * 2], smp["xy"][i * 2 + 1])) < 0.01)
	check(drawn.size() == 10, "all 10 athletes, %d (this machine's) included, are drawn from the host's snapshots (%d)" % [main.my_id, drawn.size()])
	var cam: Camera3D = main.camera
	check(cam.global_position.x < -10.0 and cam.global_position.y > 10.0 and absf(cam.fov - 40.0) < 1.0,
		"the broadcast camera watches from beyond the near sideline (%s fov %.1f)" % [str(cam.global_position), cam.fov])
	check(main.ctx.my_id == -1 and not main.pov_active() and not main.pres.ring.visible and not main.pres.overlay.picker.visible,
		"no athlete, aim, ring or play-call menu is the spectator's")
	check(main.pres.overlay.bug.visible and main.pres.overlay.clock_l.text.begins_with("Q"), "the scorebug shows the clock (%s)" % main.pres.overlay.clock_l.text)
	_key(KEY_X)
	check(not main.taunt_wheel.open, "a spectator's taunt key does nothing")

## Any packet from the host resets the watchdog (NetSession._heard_host), so it's the reference.
func _on_host_packet(from: int, _bytes: PackedByteArray) -> void:
	if from == 1:
		last_host_us = Time.get_ticks_usec()
		own_hitch = 0.0

## #279: the watchdog counts each frame as at most SILENCE_STEP_MAX, so when this process is
## starved (CI load) its clock runs behind the wall. Count that excess, only the part after the
## last packet, so the wall-clock bound checks the host's silence and not our scheduler.
func _count_own_hitch() -> void:
	var now := Time.get_ticks_usec()
	if _frame_us >= 0 and last_host_us >= 0:
		var gap := (now - maxi(_frame_us, last_host_us)) / 1000000.0   # this frame's wall time since the packet
		own_hitch += maxf(0.0, gap - NetSession.SILENCE_STEP_MAX)
	_frame_us = now

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	main._unhandled_key_input(event)
