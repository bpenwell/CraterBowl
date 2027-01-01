extends "res://tests/test_case.gd"
## #916: the host's seat table (components/seat_names.gd). A client keeps only athlete ids of its
## own world with cleaned names; the host sends the table whenever a slot changes owner or a viewer
## arrives, and stays quiet while nothing changes.

const SeatNames := preload("res://src/game/components/seat_names.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")
const Spectators := preload("res://src/net/spectators.gd")

class Network:
	var spectators := Spectators.new()
	var sent := []

	func broadcast_event(n: String, d: Dictionary) -> void:
		sent.append([n, d])

class Context:
	var world := World.new()
	var roster := Roster.new()
	var net := Network.new()
	var server := true
	var names := {1: "Ann", 22: "Ben"}   # player id -> display name, as main.owner_name resolves them

	func is_server() -> bool:
		return server

	func is_client() -> bool:
		return not server

	func owner_name(aid: int) -> String:
		var s: int = roster.slot_of_athlete(aid)
		return names.get(roster.slots[s]["owner"], "Bot") if s >= 0 else "Bot"

func test_clean_keeps_real_athletes_and_clean_names() -> void:
	var junk := {0: "Ann", 1: "  Ben\u202e  ", 2: 7, 3: "", "4": "Cy", -1: "Dee", 14: "Eve", 5: "A".repeat(40), 6: "\u0007"}
	assert_eq(SeatNames.clean(junk, 14), {0: "Ann", 1: "Ben", 5: "A".repeat(16)},
		"ints in range with a name left after cleaning, cut to 16; the rest drop")
	assert_eq(SeatNames.clean([0, "Ann"], 14), {}, "a table that isn't a Dictionary is empty")
	assert_eq(SeatNames.clean(null, 14), {})

func test_host_sends_on_every_owner_change_and_only_then() -> void:
	var ctx := Context.new()
	ctx.roster.build(ctx.world, 3)
	var seats := SeatNames.new()
	seats.ctx = ctx
	var host: int = ctx.roster.auto_assign(1)
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent, [["seats", {"s": {host: "Ann"}}]], "the first frame sends the table")
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent.size(), 1, "nothing changed: nothing sent")
	var ben: int = ctx.roster.auto_assign_team(22, 0)
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent.back(), ["seats", {"s": {host: "Ann", ben: "Ben"}}], "a joiner is sent to everyone")
	var slots: Array = ctx.roster.slots   # the #857 QB election swaps two owners
	var a: int = ctx.roster.slot_of_athlete(host)
	var b: int = ctx.roster.slot_of_athlete(ben)
	slots[a]["owner"] = 22
	slots[b]["owner"] = 1
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent.back(), ["seats", {"s": {host: "Ben", ben: "Ann"}}], "a swap renames both athletes")
	ctx.net.spectators.viewing[40] = true
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent.size(), 4, "a viewer arriving gets the table too")
	ctx.roster.release(22)
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent.back(), ["seats", {"s": {ben: "Ann"}}], "a leaver's athlete goes back to a bot")
	seats.on_configure()
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent.size(), 6, "a new match (rematch) re-sends even with the same owners")
	seats.free()

func test_client_names_from_the_table_only() -> void:
	var ctx := Context.new()
	ctx.server = false
	ctx.roster.build(ctx.world, 3)
	var seats := SeatNames.new()
	seats.ctx = ctx
	seats.on_frame(0.016)
	assert_eq(ctx.net.sent, [], "a client never sends a table")
	seats.on_world_event("seats", {"s": {0: "Ann", 1: "Ben", 9: "Ghost"}})
	assert_eq([seats.name_of(0), seats.name_of(1), seats.name_of(2), seats.name_of(9)], ["Ann", "Ben", "Bot", "Bot"],
		"seated athletes carry the host's names; others and ids outside this world are bots")
	seats.on_world_event("seats", {"s": "junk"})
	assert_eq(seats.name_of(0), "Bot", "a junk table seats nobody")
	seats.on_world_event("seats", {"s": {0: "Ann"}})
	seats.on_configure()
	assert_eq(seats.name_of(0), "Bot", "a new match waits for the host's next table")
	seats.free()
