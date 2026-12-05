extends RefCounted
## What a main-scene component (src/game/component.gd) may read and call. It forwards to main
## because configure() swaps world/field/views/series on every new match, so a component
## must never cache them. Add a getter here when a component needs more; don't hand
## components `main` itself (that's how coin_toss.gd ended up touching 40+ of main's fields).

const Ranked := preload("res://src/sim/ranked.gd")

var _main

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
var my_id: int:
	get: return _main.my_id
var controlled_id: int:
	get: return _main.controlled_id
var camera:
	get: return _main.camera
var team_colors: Array:
	get: return _main.TEAM_COLORS
var replay_active: bool:
	get: return _main.replay_active

func in_lobby() -> bool:
	return _main.in_lobby()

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

## #26: a new match in this session, every human on the same athlete unless a Shuffle (#695)
## `moves` them, old athlete -> new (main.start_rematch).
func start_rematch(moves: Dictionary = {}) -> void:
	_main.start_rematch(moves)

var roster:
	get: return _main.roster

## #695: each seated human's rating in this machine's ranked records (player id -> rating;
## Ranked.START for a player with none), keyed as main._record_ranked keys them.
func ratings() -> Dictionary:
	var rk := Ranked.new()
	rk.load_file(_main.ranked_path)
	var out := {}
	for s in _main.roster.slots:
		if s["owner"] >= 0:
			out[s["owner"]] = rk.rating(_main.ranked_key(s["owner"], s["athlete_id"]))
	return out
