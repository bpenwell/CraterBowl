extends RefCounted
## Two different lines of scrimmage in the same recording and live match.

const RECORDED_LOS := 35.0
const LIVE_LOS := 55.0

static func setup(game) -> void:
	game.configure(7)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.huddles = false
	game.series.start(0, RECORDED_LOS)
	game.set_controlled(game.my_id)

static func next_presnap(game) -> void:
	var world = game.world
	var carrier = world.carrier()
	world._whistle("out_of_bounds", {"carrier": carrier.id, "team": carrier.team, "spot": carrier.position})
	game.series.start(0, LIVE_LOS)
	game._render()

static func live_art_visible(game) -> bool:
	return game.fd_marker.visible and game.pres.chains.visible and game.pres.barrier.visible \
		and game.route_art.get_node("RouteLines").visible

static func replay_art_hidden(game) -> bool:
	return not game.fd_marker.visible and not game.pres.chains.visible and not game.pres.barrier.visible \
		and not game.route_art.get_node("RouteLines").visible
