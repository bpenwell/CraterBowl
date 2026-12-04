extends RefCounted
## #482: a bot QB's pre-snap read. A linebacker or DB walked up into the box shows a blitz, so
## the QB hot-routes the wideout nearest him to a SLANT (World.hot_route, one per play): a quick
## throw into the space the blitzer leaves. It reads only what anyone at the line can see, the
## defenders' positions, never the hidden defensive call. A built-in blitz walks its LB up to show
## this look (#674, DefensivePlaybook "show"); so do a human defender walking up and custom spots.

const Athlete := preload("res://src/sim/athlete.gd")
const World := preload("res://src/sim/world.gd")

const SHOW_DEPTH := 3.0       # yards off the ball; linebackers line up at 5
const BOX_HALF_WIDTH := 5.0   # yards either side of the ball; corners line up wide over the WRs
const ROUTE := "SLANT"

## Every presnap tick of a bot offense once both teams are lined up. It does nothing once the play
## has a hot route, or when the QB can't hot-route (run, kick, custom play, Chaosball).
static func read(world, qb) -> void:
	if world.hot_route_id >= 0 or world.huddle != World.Huddle.NONE or world.def_huddle != World.Huddle.NONE \
			or not world.can_hot_route(qb):
		return
	var blitzer = shown_blitzer(world)
	if blitzer == null:
		return
	var best = null
	for r in world.receivers_in_order():
		if r.role != Athlete.Role.WR or world.route_of.get(r.id) == ROUTE:
			continue
		if best == null or absf(r.position.x - blitzer.position.x) < absf(best.position.x - blitzer.position.x):
			best = r
	if best != null:
		world.hot_route(qb, best.id, ROUTE)

## The first non-lineman defender within SHOW_DEPTH of the line inside the box, or null.
static func shown_blitzer(world):
	var cx: float = world.field.width * 0.5
	for d in world.athletes:
		if d.team != world.offense_team and d.role != Athlete.Role.DL \
				and d.position.y - world.los_y <= SHOW_DEPTH and absf(d.position.x - cx) <= BOX_HALF_WIDTH:
			return d
	return null
