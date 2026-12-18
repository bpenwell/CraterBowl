extends "res://tests/test_case.gd"
## #861: validate preset IDs, derive the role on the host, and route only to teammates.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Chat := preload("res://src/game/components/quick_chat.gd")
const Presets := preload("res://src/net/quick_chat_presets.gd")

class Lines:
	var delivered := []

	func send_line(peer: int, athlete: int, preset: String) -> void:
		delivered.append([peer, athlete, preset])

class Network:
	var peer_athlete := {}
	var quick_chat := Lines.new()

class MatchStatus:
	func is_final() -> bool:
		return false

class Context:
	var world := World.new()
	var net := Network.new()
	var series := MatchStatus.new()
	var my_id := 0
	var replay_active := false

	func in_lobby() -> bool:
		return false

	func is_server() -> bool:
		return true

	func owner_name(_id: int) -> String:
		return "Casey"

func test_contextual_preset_names_and_invalid_ids() -> void:
	assert_eq(Presets.resolve("call", Athlete.Role.QB, true), "hot_route")
	assert_eq(Presets.resolve("call", Athlete.Role.WR, true), "open")
	assert_eq(Presets.resolve("call", Athlete.Role.CB, false), "blitz")
	assert_eq(Presets.resolve("nice_catch", Athlete.Role.C, true), "nice_catch")
	assert_eq(Presets.resolve("blitz", Athlete.Role.QB, true), "", "clients cannot claim a different role's callout")

func test_host_validates_limits_and_routes_chat_by_team() -> void:
	var ctx := Context.new()
	var qb := ctx.world.add_athlete(0, Athlete.Role.QB, Vector2.ZERO)
	var receiver := ctx.world.add_athlete(0, Athlete.Role.WR, Vector2.ZERO)
	var corner := ctx.world.add_athlete(1, Athlete.Role.CB, Vector2.ZERO)
	ctx.my_id = qb.id
	ctx.net.peer_athlete = {17: receiver.id, 23: corner.id}
	var chat := Chat.new()
	chat.ctx = ctx
	chat.line = Label.new()
	assert_true(not chat.relay(receiver.id, "hot_route"), "the host rejects a caller-provided role message")
	assert_true(not chat.relay(99, "nice_catch"), "an unknown athlete cannot speak")
	assert_true(chat.relay(receiver.id, "call"), "the receiver can send a preset through the host")
	assert_true(not chat.relay(receiver.id, "my_bad"), "another call from the same sender hits the cooldown")
	assert_eq(ctx.net.quick_chat.delivered, [[17, receiver.id, "open"]], "the sender gets an echo and the opponent receives nothing")
	assert_eq(chat.line.text, "TEAM · Casey: I'm open!", "the local teammate sees the received message")
	assert_true(chat.relay(corner.id, "call"), "a different sender has their own cooldown")
	assert_eq(ctx.net.quick_chat.delivered[-1], [23, corner.id, "blitz"], "the defender's call is resolved on the host")
	assert_eq(chat.line.text, "TEAM · Casey: I'm open!", "the local opponent does not see the defender's call")
	chat.line.free()
	chat.free()
