extends RefCounted
## What a main-scene component (src/game/component.gd) may read and call. It forwards to main
## because configure() swaps world/field/views/series on every new match, so a component
## must never cache them. Add a getter here when a component needs more; don't hand
## components `main` itself (that's how coin_toss.gd ended up touching 40+ of main's fields).

const Ranked := preload("res://src/sim/ranked.gd")
const World := preload("res://src/sim/world.gd")

var _main
var qb_election   # components/qb_election.gd (#857), set by main._ready (keeps main.gd under its size budget)
var seat_names    # components/seat_names.gd (#916): the host's seat table, which main.owner_name reads on a client
var screen_shake := true   # Settings → Camera "Screen shake and hit-stop" (#38), set by SettingsStore.apply_camera

func _init(main) -> void:
	_main = main

var world:
	get: return _main.world
var series:
	get: return _main.series
var field:
	get: return _main.field
var views:
	get: return _main.views
## The local human's athlete and the one they steer; -1 for a spectator (#868), who has neither.
var my_id: int:
	get: return -1 if _main.spectating() else _main.my_id
var controlled_id: int:
	get: return -1 if _main.spectating() else _main.controlled_id
var camera:
	get: return _main.camera
var ball_view: Node3D:
	get: return _main.ball_view
var sfx:   # components/sfx.gd: its big-hit test (#876) also drives the hit-stop and the crowd (#38)
	get: return _main.sfx
## Line-play results that should remain readable when name tags share the screen.
var contact_cues: Array:
	get: return _main.line_hud.labels if _main.line_hud != null else []
var team_colors: Array:
	get: return _main.TEAM_COLORS
var replay_active: bool:
	get: return _main.replay_active
var replay:   # src/sim/replay.gd
	get: return _main.replay
## The players-of-the-game presentation is over (main.finish_postgame).
var postgame_done: bool:
	get: return _main.postgame_done
var los_marker: MeshInstance3D:
	get: return _main.los_marker
var fd_marker: MeshInstance3D:
	get: return _main.fd_marker

func in_lobby() -> bool:
	return _main.in_lobby()

## #868: this client joined with Watch and never takes a seat (components/spectator.gd). It is
## true in the waiting lobby too. In the match main hands its keys to spectator.key() (#869 camera keys).
func spectating() -> bool:
	return _main.spectating()

## A snap is coming: pre-snap, and the match isn't over. Pre-snap prompts and art gate on this (#788).
func awaiting_snap() -> bool:
	return _main.world != null and _main.world.phase == World.Phase.PRESNAP \
		and (_main.series == null or not _main.series.is_final())

func pov_active() -> bool:
	return _main.pov_active()

## Mouse-equivalent aim motion in pixels (components/stick_aim.gd, #33): POV look, or the follow
## camera's orbit + aim range, exactly as a mouse move would do it.
func look(rel: Vector2) -> void:
	_main.look(rel)

func orbit_aim(rel: Vector2) -> void:
	_main.orbit_aim(rel)

var taunt_wheel:   # the #139 wheel (components/stick_aim.gd picks slices with the stick)
	get: return _main.taunt_wheel

## The athletes humans drive, as the bots see them (main._step_authoritative's list). A client's
## roster only seats itself, so it reads the host's seat table (#916).
func humans() -> Array:
	return [_main.controlled_id] + (seat_names.names.keys() if is_client() else _main.roster.humans())

func in_drill() -> bool:
	return _main.drill != null

## The practice kind (src/sim/drills.gd KINDS), "" in a match.
func practice_kind() -> String:
	return _main.drill.kind if _main.drill != null else ""

var drill:   # the practice drill (src/sim/drills.gd, or catch_duel.gd for "duel"), null in a match
	get: return _main.drill

## Start an offline practice session of `kind` (rebuilds the match, like the Training menu).
func start_practice(kind: String) -> void:
	_main.start_practice(kind)

var playbooks:   # components/playbook_caller.gd
	get: return _main.playbooks

## The pre-snap play-call menu is up (it owns the mouse).
func picking_play() -> bool:
	return _main.picking_play()

## The visible play picker's bounds in viewport coordinates, or an empty rectangle.
func play_picker_rect() -> Rect2:
	var picker: Control = _main.pres.overlay.picker
	return picker.get_global_rect() if picker.is_visible_in_tree() else Rect2()

## A launch option: a CLI flag or the menu's pick (main._cli_args), "" when missing.
func arg(key: String) -> String:
	return str(_main._cli_args().get(key, ""))

## A human action (local authority offline or as host, sent to the host as a client).
func do_action(action: Dictionary) -> bool:
	return _main.do_action(action)

func is_client() -> bool:
	return _main.is_client()

## #505: whether athlete `id`'s name tag (#504) shows its name to this machine. Teammates'
## always do; an opponent's only while the host's "Show opponent names" lobby setting is on.
## Streamer mode (#25, not built yet) hooks in here: it hides opponents' names locally too.
func shows_name(id: int) -> bool:
	var w = _main.world
	var a = w.get_athlete(id) if w != null else null
	var me = w.get_athlete(_main.my_id) if w != null else null
	return a == null or me == null or a.team == me.team or _main.lobby.settings["opponent_names"]

func is_server() -> bool:
	return _main.is_server()

var net:   # NetSession online, null offline (components/rematch.gd)
	get: return _main.net
var ranked: bool:
	get: return _main.ranked_match
var postgame_active: bool:
	get: return _main.postgame != null

func scorebug_rect() -> Rect2:
	var bug: Control = _main.pres.overlay.bug
	return bug.get_global_rect() if bug.is_visible_in_tree() else Rect2()

## The hold-Tab scoreboard (#885: components/net_quality_hud.gd hangs its ping list under it).
var scoreboard_held: bool:
	get: return _main.scoreboard_held

func scoreboard_rect() -> Rect2:
	var board: Control = _main.pres.overlay.scoreboard
	return board.get_global_rect() if board.is_visible_in_tree() else Rect2()

## #885: the connection warning after athlete `id`'s name tag ("" for none; components/net_quality_hud.gd).
func link_badge(id: int) -> String:
	return net_hud.badge(id) if net_hud != null else ""

var net_hud: Node:   # components/net_quality_hud.gd, found by its node name (main.gd keeps no var for it)
	get: return _main.get_node_or_null("NetQualityHud")

## #885's link warning pill (top left) in viewport coordinates, or an empty rectangle (#983: the
## hot-route prompt keeps clear of it).
func link_warning_rect() -> Rect2:
	var hud = net_hud
	return hud.warn.get_global_rect() if hud != null and hud.warn.is_visible_in_tree() else Rect2()

## #26: a new match in this session, every human on the same athlete unless a Shuffle (#695)
## `moves` them, old athlete -> new (main.start_rematch).
func start_rematch(moves: Dictionary = {}) -> void:
	_main.start_rematch(moves)

## #857: the host opened this match from a matchmaker order (casual, ranked or co-op queue).
func queue_match() -> bool:
	return _main.lobby.expected > 0

## #857: a QB election moved this machine's human onto athlete `aid` mid-match (-1: only others
## moved). The host re-sends every look, so each player's cosmetics follow them.
func reseat(aid: int) -> void:
	if aid >= 0:
		_main.my_id = aid
		_main.set_controlled(aid)
	if _main.is_server():
		_main._sync_looks()

## Host: a client's vote action, `pa` = [peer, athlete, action]: the #26 rematch or the #857 QB vote.
func take_vote(pa: Array, act) -> void:
	if act["a"] == "qb_vote":
		qb_election.vote_from(pa[1], act.get("c"))
	else:
		_main.rematch.vote_from(pa[0], act.get("s") is bool and act["s"])

# --- components/match_awards.gd: final-whistle records (#704) ---
var stats:
	get: return _main.stats
var roster:
	get: return _main.roster
var match_mode: String:
	get: return _main.match_mode
var local_player: int:   # the local human's player id (main.LOCAL_PLAYER)
	get: return _main.LOCAL_PLAYER
var peer_installs: Dictionary:   # host: peer id -> install id (#102)
	get: return _main.peer_installs
var profile:   # this machine's Cosmetics profile (XP, achievements, install id)
	get: return _main.profile
var profile_path: String:
	get: return _main.profile_path
var leaderboard_path: String:
	get: return _main.leaderboard_path
var ranked_path: String:
	get: return _main.ranked_path

## Display name of whoever controls athlete `aid` ("Bot" for AI).
func owner_name(aid: int) -> String:
	return _main.owner_name(aid)

## The player id seated on athlete `aid` (-1 = AI).
func player_on_athlete(aid: int) -> int:
	return _main._player_on_athlete(aid)

## This install's stable id (#102), minted on first use; persist_install_id() saves it with the profile.
func install_id() -> String:
	return _main.install_id()

func persist_install_id() -> void:
	_main._persist_install_id()

## #695: each seated human's rating in this machine's ranked records (player id -> rating;
## Ranked.START for a player with none), keyed as components/match_awards.gd keys them.
func ratings() -> Dictionary:
	var rk := Ranked.new()
	rk.load_file(_main.ranked_path)
	var out := {}
	for s in _main.roster.slots:
		if s["owner"] >= 0:
			out[s["owner"]] = rk.rating(_main.awards.ranked_key(s["owner"], s["athlete_id"]))
	return out
