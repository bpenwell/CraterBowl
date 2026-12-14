extends "res://tests/test_case.gd"
## #843: bot reservations, two-minute expiry, and fresh credentials after a successful rejoin.

const SeatResume := preload("res://src/net/seat_resume.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Lobby := preload("res://src/net/lobby.gd")

const ORIGINAL := 2
const RETURNING := 3
const OTHER := 4
const DROP_AT := 10.0
const LOOK := {"number": 88}
const INSTALL := "0000000000000002"

class Context extends RefCounted:
	var world := World.new()
	var roster := Roster.new()
	var series := Match.new(world)
	var lobby := Lobby.new()
	var net := {"lobby": lobby}
	var match_mode := "classic"
	var peer_looks := {ORIGINAL: LOOK}
	var peer_installs := {ORIGINAL: INSTALL}

	func _init() -> void:
		roster.build(world, 3)
		roster.auto_assign(1)
		roster.auto_assign(ORIGINAL)
		lobby.add(ORIGINAL, "Riley")

	func owner_name(aid: int) -> String:
		var owner: int = roster.slots[roster.slot_of_athlete(aid)]["owner"]
		return lobby.players.get(owner, {}).get("name", "Bot")

func test_dropped_seat_admits_only_its_ticket() -> void:
	var ctx := Context.new()
	var resume := SeatResume.new(ctx)
	var aid := ctx.roster.athlete_of(ORIGINAL)
	var token := resume.issue(ORIGINAL)
	var player := resume.stat_player(ORIGINAL)
	assert_true(SeatResume.valid_token(token), "seated player receives a 128-bit ticket")
	assert_eq(resume.restore(RETURNING, token, DROP_AT), -1, "an active ticket cannot be used twice")
	resume.drop(ORIGINAL, aid, DROP_AT)
	assert_true(aid not in ctx.roster.humans(), "the reserved seat runs as a bot")
	assert_true(not ctx.roster.claim(OTHER, ctx.roster.slot_of_athlete(aid)), "regular claim cannot take the seat")
	assert_true(ctx.roster.auto_assign(OTHER) != aid, "auto assignment skips the reservation")
	assert_eq(resume.restore(RETURNING, ["invalid"], DROP_AT), -1, "reject a non-string token")
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 119.999), aid, "restore within the two-minute window")
	assert_eq(resume.stat_player(RETURNING), player, "the stat identity follows the new connection")
	assert_eq(ctx.owner_name(aid), "Riley")
	assert_eq(ctx.peer_looks.get(RETURNING), LOOK)
	assert_eq(ctx.peer_installs.get(RETURNING), INSTALL)
	var renewed := resume.issue(RETURNING)
	assert_true(renewed != token and SeatResume.valid_token(renewed), "restore rotates the private ticket")
	resume.drop(RETURNING, aid, DROP_AT + 119.999)
	assert_eq(resume.restore(OTHER, token, DROP_AT + 120.0), -1, "the old ticket cannot claim a new reservation")

func test_reservation_expires_at_two_minutes() -> void:
	var ctx := Context.new()
	var resume := SeatResume.new(ctx)
	var aid := ctx.roster.athlete_of(ORIGINAL)
	var token := resume.issue(ORIGINAL)
	var player := resume.stat_player(ORIGINAL)
	resume.drop(ORIGINAL, aid, DROP_AT)
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 120.0), -1, "ticket expires at the deadline")
	assert_eq(ctx.roster.auto_assign(RETURNING), aid, "an expired seat is open to normal assignment")
	resume.issue(RETURNING)
	assert_true(resume.stat_player(RETURNING) != player, "a new occupant starts with a fresh stat identity")
