extends "res://tests/test_case.gd"
## #862: the host checks a ping's sender and target, cools each sender down and routes it only
## to the sender's team; a ping near an athlete marks the athlete.

const World := preload("res://src/sim/world.gd")
const Field := preload("res://src/sim/field.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ping := preload("res://src/game/components/team_ping.gd")
const HeadlessMeshGuard := preload("res://src/game/headless_mesh_guard.gd")

class Deliveries:
	var sent := []

	func send_to(peer: int, by: int, target: int, spot: Vector2) -> void:
		sent.append([peer, by, target, spot])

class Network:
	var peer_athlete := {}
	var team_ping := Deliveries.new()

class MatchStatus:
	func is_final() -> bool:
		return false

class Context:
	var world := World.new()
	var field := Field.new()
	var net := Network.new()
	var series := MatchStatus.new()
	var views := []
	var my_id := 0
	var replay_active := false

	func in_lobby() -> bool:
		return false

	func is_server() -> bool:
		return true

	func owner_name(_id: int) -> String:
		return "Casey"

func test_host_checks_targets_limits_and_routes_by_team() -> void:
	var ctx := Context.new()
	var qb := ctx.world.add_athlete(0, Athlete.Role.QB, Vector2(10, 20))
	var receiver := ctx.world.add_athlete(0, Athlete.Role.WR, Vector2(20, 30))
	var corner := ctx.world.add_athlete(1, Athlete.Role.CB, Vector2(22, 31))
	ctx.my_id = qb.id
	ctx.net.peer_athlete = {17: receiver.id, 23: corner.id}
	var ping := Ping.new()
	ping.ctx = ctx
	assert_true(not ping.relay(99, -1, Vector2(10, 10)), "an unknown sender cannot ping")
	assert_true(not ping.relay(receiver.id, 99, Vector2(10, 10)), "an unknown athlete cannot be marked")
	assert_true(not ping.relay(receiver.id, -1, Vector2(1e6, 10)), "a spot off the field is dropped")
	assert_true(not ping.relay(receiver.id, -1, Vector2(NAN, 10)), "a NaN spot is dropped")
	assert_eq(ctx.net.team_ping.sent, [], "nothing rejected went out (and rejections don't start the cooldown)")
	assert_true(ping.relay(receiver.id, -1, Vector2(15, 40)), "the receiver marks a spot")
	assert_true(not ping.relay(receiver.id, -1, Vector2(16, 40)), "a second ping inside a second hits the cooldown")
	assert_eq(ctx.net.team_ping.sent, [[17, receiver.id, -1, Vector2(15, 40)]], "the sender gets the echo; the opponent gets nothing")
	assert_eq(ping.pings.keys(), [receiver.id], "the host's local teammate sees it")
	assert_eq(ping.pings[receiver.id]["spot"], Vector2(15, 40), "at the spot")
	assert_eq((ping._markers[receiver.id].get_node("Name") as Label3D).text, "Casey", "labelled with the sender's name")
	assert_true(ping.relay(corner.id, receiver.id, Vector2(0, 0)), "the corner marks the receiver (own cooldown)")
	assert_eq(ctx.net.team_ping.sent[-1], [23, corner.id, receiver.id, receiver.position],
		"an athlete ping carries the host's position for the athlete, not the client's spot")
	assert_eq(ping.pings.keys(), [receiver.id], "the opponent's ping never reaches the local player")
	HeadlessMeshGuard.free_node(ping)   # its marker holds a Label3D

func test_a_ping_near_an_athlete_marks_the_athlete() -> void:
	var ctx := Context.new()
	ctx.world.add_athlete(0, Athlete.Role.QB, Vector2(10, 20))
	var receiver := ctx.world.add_athlete(0, Athlete.Role.WR, Vector2(20, 30))
	var ping := Ping.new()
	ping.ctx = ctx
	assert_eq(ping.athlete_at(Vector2(21, 31)), receiver.id, "within %.0f yd: the athlete" % Ping.SNAP_RADIUS)
	assert_eq(ping.athlete_at(Vector2(25, 30)), -1, "farther: the spot")
	ping.free()
