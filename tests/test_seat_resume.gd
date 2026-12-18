extends "res://tests/test_case.gd"
## #843: bot reservations, two-minute expiry, fresh credentials after a successful rejoin,
## install-id binding, and stats the bot earns during the gap.

const SeatResume := preload("res://src/net/seat_resume.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Lobby := preload("res://src/net/lobby.gd")
const Stats := preload("res://src/sim/stats.gd")

const ORIGINAL := 2
const RETURNING := 3
const OTHER := 4
const DROP_AT := 10.0
const LOOK := {"number": 88}
const INSTALL := "0000000000000002"
const OTHER_INSTALL := "00000000000000ff"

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
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 119.999, INSTALL), aid, "restore within the two-minute window")
	assert_eq(resume.stat_player(RETURNING), player, "the stat identity follows the new connection")
	assert_eq(ctx.owner_name(aid), "Riley")
	assert_eq(ctx.peer_looks.get(RETURNING), LOOK)
	assert_eq(ctx.peer_installs.get(RETURNING), INSTALL)
	var renewed := resume.issue(RETURNING)
	assert_true(renewed != token and SeatResume.valid_token(renewed), "restore rotates the private ticket")
	resume.drop(RETURNING, aid, DROP_AT + 119.999)
	assert_eq(resume.restore(OTHER, token, DROP_AT + 120.0, INSTALL), -1, "the old ticket cannot claim a new reservation")

func test_reservation_expires_at_two_minutes() -> void:
	var ctx := Context.new()
	var resume := SeatResume.new(ctx)
	var aid := ctx.roster.athlete_of(ORIGINAL)
	var token := resume.issue(ORIGINAL)
	var player := resume.stat_player(ORIGINAL)
	resume.drop(ORIGINAL, aid, DROP_AT)
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 120.0, INSTALL), -1, "ticket expires at the deadline")
	assert_eq(ctx.roster.auto_assign(RETURNING), aid, "an expired seat is open to normal assignment")
	resume.issue(RETURNING)
	assert_true(resume.stat_player(RETURNING) != player, "a new occupant starts with a fresh stat identity")

func test_ticket_is_bound_to_the_dropped_install() -> void:
	var ctx := Context.new()
	var resume := SeatResume.new(ctx)
	var aid := ctx.roster.athlete_of(ORIGINAL)
	var token := resume.issue(ORIGINAL)
	resume.drop(ORIGINAL, aid, DROP_AT)
	assert_eq(resume.restore(OTHER, token, DROP_AT + 1.0, OTHER_INSTALL), -1, "a different install with the right ticket is refused")
	assert_eq(resume.restore(OTHER, token, DROP_AT + 1.0, ""), -1, "a missing install id is refused when the seat has one")
	assert_eq(resume.restore(OTHER, token, DROP_AT + 1.0, 7), -1, "a malformed install id is refused")
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 2.0, INSTALL), aid, "the dropped install still reclaims the seat")

func test_unbound_reservation_accepts_the_ticket_alone() -> void:
	var ctx := Context.new()
	ctx.peer_installs.clear()   # joined mid-match: the host never learned the install id
	var resume := SeatResume.new(ctx)
	var aid := ctx.roster.athlete_of(ORIGINAL)
	var token := resume.issue(ORIGINAL)
	resume.drop(ORIGINAL, aid, DROP_AT)
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 1.0, OTHER_INSTALL), aid, "no recorded install: the ticket alone restores")
	assert_eq(ctx.peer_installs.get(RETURNING), OTHER_INSTALL, "the returning install id is adopted for ranked records")

func test_gap_stats_land_on_the_original_player() -> void:
	var ctx := Context.new()
	var resume := SeatResume.new(ctx)
	var stats := Stats.new()
	# Same lookup as GameContext.player_on_athlete: seat owner and athlete -> stat identity.
	stats.attach(ctx.world, ctx.owner_name, ctx.series, func(a: int) -> int:
		return resume.stat_player(ctx.roster.slots[ctx.roster.slot_of_athlete(a)]["owner"], a))
	var aid := ctx.roster.athlete_of(ORIGINAL)
	var token := resume.issue(ORIGINAL)
	var player := resume.stat_player(ORIGINAL)
	resume.drop(ORIGINAL, aid, DROP_AT)
	stats._on_event("breakup", {"by": aid})
	assert_true(not stats.award_stats.has(Roster.RESERVED_OWNER), "no stats pile up on the shared reserved owner")
	assert_eq(resume.restore(RETURNING, token, DROP_AT + 1.0, INSTALL), aid)
	assert_eq(resume.stat_player(RETURNING), player)
	assert_eq(stats.award_stats.get(player, {}).get("pbu", 0.0), 1.0, "a stat recorded during the gap lands on the original player")
