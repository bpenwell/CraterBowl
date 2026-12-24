extends "res://tests/test_case.gd"
## #856: private-lobby seat picks (src/net/lobby_seats.gd). The host grants a free seat, refuses a
## taken one (the first request it processes wins, the loser keeps their seat and gets a note), the
## lobby text shows held and open seats, and kickoff puts every picker on their roster slot.
## The network race through real packets: tests/net_lobby_seats.gd (net_test.sh).

const Lobby := preload("res://src/net/lobby.gd")
const LobbySeats := preload("res://src/net/lobby_seats.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func _lobby(size: int, count: int) -> Lobby:
	var lobby := Lobby.new()
	lobby.settings["size"] = size
	for id in range(1, count + 1):
		lobby.add(id, "P%d" % id)
	return lobby

func test_first_request_wins_and_the_loser_keeps_their_seat() -> void:
	var lobby := _lobby(3, 3)
	assert_eq(LobbySeats.seats(lobby), [0, 1, 2, 7, 8, 9], "3v3 seats: HOME 0-2, AWAY 7-9")
	assert_true(LobbySeats.request(lobby, 3, 8))
	assert_true(LobbySeats.request(lobby, 2, 9) and LobbySeats.request(lobby, 3, 9),
		"both requests for seat 9 change the lobby (a grant, then a note)")
	assert_eq([LobbySeats.seat_of(lobby, 2), LobbySeats.seat_of(lobby, 3)], [9, 8],
		"the first request processed wins; the second player keeps seat 8")
	assert_eq(lobby.players[3]["seat_note"], "AWAY WR/CB 2 is taken: P2 got it first. You keep AWAY WR/CB 1.")
	assert_eq(lobby.players[2]["seat_note"], "", "the winner has no note")
	assert_true(LobbySeats.request(lobby, 3, LobbySeats.AUTO))
	assert_eq([LobbySeats.seat_of(lobby, 3), lobby.players[3]["seat_note"]], [LobbySeats.AUTO, ""],
		"a later request goes through and clears the note")

func test_requests_are_validated() -> void:
	var lobby := _lobby(3, 2)
	for bad in [3, 6, 10, -2, "1", 1.0, null]:
		assert_true(not LobbySeats.request(lobby, 2, bad), "seat %s isn't in a 3v3" % str(bad))
	assert_true(not LobbySeats.request(lobby, 99, 1), "only lobby players pick")
	assert_eq(LobbySeats.seat_of(lobby, 2), LobbySeats.AUTO)
	lobby.expected = 2
	assert_true(not LobbySeats.request(lobby, 2, 1), "queue matches seat by the matchmaker's teams")
	lobby.expected = 0
	lobby.phase = Lobby.Phase.IN_GAME
	assert_true(not LobbySeats.request(lobby, 2, 1), "picks lock at kickoff")
	lobby.phase = Lobby.Phase.LOBBY
	assert_true(lobby.set_setting(1, "mode", "duel") and not LobbySeats.request(lobby, 2, 0), "1v1 Catching has no seats")

func test_next_open_skips_held_seats_and_wraps_through_auto() -> void:
	var lobby := _lobby(3, 2)
	assert_true(LobbySeats.request(lobby, 1, 0))
	assert_eq(LobbySeats.next_open(lobby, 2), 1, "Auto -> the first seat nobody holds")
	assert_true(LobbySeats.request(lobby, 2, 9))
	assert_eq(LobbySeats.next_open(lobby, 2), LobbySeats.AUTO, "after the last seat comes Auto")
	assert_eq(LobbySeats.next_open(lobby, 1), 1, "the host's own key moves on to the next free seat")
	var full := _lobby(3, 6)
	for id in range(1, 6):
		LobbySeats.request(full, id, [0, 1, 2, 7, 8][id - 1])
	assert_eq(LobbySeats.next_open(full, 6), 9, "the last open seat")
	assert_eq(LobbySeats.next_open(full, 5), 9, "a seated player can move to it too")
	LobbySeats.request(full, 6, 9)
	assert_eq(LobbySeats.next_open(full, 5), LobbySeats.AUTO, "nothing open: back to Auto")

func test_text_shows_held_and_open_seats_and_only_my_note() -> void:
	var lobby := _lobby(3, 2)
	LobbySeats.request(lobby, 1, 0)
	LobbySeats.request(lobby, 2, 0)
	var text := LobbySeats.text(lobby, 2)
	assert_true(text.contains("HOME seats | QB/LB: P1 · WR/CB 1: open · WR/CB 2: open"), text)
	assert_true(text.contains("AWAY seats | QB/LB: open · WR/CB 1: open · WR/CB 2: open"), text)
	assert_true(text.contains("HOME QB/LB is taken: P1 got it first. You keep Auto."), "the refused player sees why")
	assert_true(not LobbySeats.text(lobby, 1).contains("is taken"), "nobody else sees that note")
	lobby.expected = 2
	assert_eq(LobbySeats.text(lobby, 1), "", "queue lobbies show no seats")

func test_size_change_and_wire_state_drop_seats_that_dont_exist() -> void:
	var host := _lobby(7, 3)
	LobbySeats.request(host, 1, 1)
	LobbySeats.request(host, 2, 13)
	LobbySeats.request(host, 3, 7)
	var client := Lobby.new()
	client.from_dict(bytes_to_var(var_to_bytes(host.to_dict())))
	assert_eq([LobbySeats.seat_of(client, 1), LobbySeats.seat_of(client, 2)], [1, 13], "the mirror shows the host's seats")
	var junk := host.to_dict()
	junk["players"][1]["seat"] = "QB"
	junk["players"][2]["seat"] = 40
	junk["players"][3]["seat_note"] = 5
	client.from_dict(junk)
	assert_eq([LobbySeats.seat_of(client, 1), LobbySeats.seat_of(client, 2), client.players[3]["seat_note"]],
		[LobbySeats.AUTO, LobbySeats.AUTO, ""], "junk from the wire reads as Auto with no note")
	assert_true(host.set_setting(1, "size", 3))
	assert_eq([LobbySeats.seat_of(host, 1), LobbySeats.seat_of(host, 2), LobbySeats.seat_of(host, 3)],
		[1, LobbySeats.AUTO, 7], "3v3 keeps WR/CB and AWAY QB/LB, drops 7v7's AWAY OL/S")

func test_claim_seats_pickers_and_moves_a_displaced_host() -> void:
	var lobby := _lobby(3, 4)
	var roster := Roster.new()
	roster.build(World.new(), 3)
	roster.auto_assign(1)   # configure() auto-seats the host on HOME QB/LB
	LobbySeats.request(lobby, 2, 0)   # a guest takes that seat
	LobbySeats.request(lobby, 3, 9)
	lobby.phase = Lobby.Phase.IN_GAME
	var picks := LobbySeats.claim(lobby, roster, 1)
	assert_eq(picks, {2: roster.slots[0]["athlete_id"], 3: roster.slots[5]["athlete_id"]},
		"AWAY seat 9 is roster slot 5 in a 3v3")
	assert_eq(roster.slot_of_player(2), 0, "the guest got the host's default seat")
	assert_true(roster.slot_of_player(1) >= 0 and roster.slot_of_player(1) not in [0, 5], "the host moved to a free seat")
	assert_eq(roster.slot_of_player(4), -1, "an Auto guest is seated later, as before")
	lobby.expected = 3
	assert_eq(LobbySeats.claim(lobby, roster, 1), {}, "queue matches ignore picks")
