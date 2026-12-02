extends RefCounted
## What a main-scene component (src/game/component.gd) may read and call. It forwards to main
## because configure() swaps world/field/views/series on every new match, so a component
## must never cache them. Add a getter here when a component needs more; don't hand
## components `main` itself (that's how coin_toss.gd ended up touching 40+ of main's fields).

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
var replay:
	get: return _main.replay
var los_marker: MeshInstance3D:
	get: return _main.los_marker
var fd_marker: MeshInstance3D:
	get: return _main.fd_marker

func in_lobby() -> bool:
	return _main.in_lobby()

func pov_active() -> bool:
	return _main.pov_active()

func in_drill() -> bool:
	return _main.drill != null

## The practice kind (src/sim/drills.gd KINDS), "" in a match.
func practice_kind() -> String:
	return _main.drill.kind if _main.drill != null else ""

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
