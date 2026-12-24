extends RefCounted
## Private-lobby seat picks (#856). Before kickoff a player picks a seat (team + roster slot);
## the host grants a free one and refuses a taken one, so with two requests for the same seat
## the first one the host processes wins and the other player keeps the seat they had.
## A seat is `team * STRIDE + slot` in Roster.PAIRS order, AUTO (-1) = seated at kickoff as before.
## Lives in the lobby state: players[id]["seat"], and players[id]["seat_note"] says why the last
## request was refused. Queue matches seat by the matchmaker's teams, 1v1 Catching has no seats.
## Static helpers over an untyped Lobby (src/net/lobby.gd preloads this file).

const Roster := preload("res://src/sim/roster.gd")
const MatchConfig := preload("res://src/sim/match_config.gd")
const AUTO := -1
const STRIDE := 7   # Roster.PAIRS.size(): a seat keeps its number when the match size changes
const TEAMS := ["HOME", "AWAY"]

## Picks apply to this lobby (also after kickoff, when the host claims them).
static func available(lobby) -> bool:
	return lobby.has_position_roles() and lobby.expected == 0

## Players can still pick.
static func enabled(lobby) -> bool:
	return available(lobby) and lobby.phase == lobby.Phase.LOBBY

## Every seat in the current match size, HOME then AWAY.
static func seats(lobby) -> Array[int]:
	var out: Array[int] = []
	for team in 2:
		for i in MatchConfig.get_config(lobby.settings["size"])["slots"]:
			out.append(team * STRIDE + i)
	return out

static func seat_of(lobby, id: int) -> int:
	var seat = lobby.players.get(id, {}).get("seat", AUTO)
	return seat if seat is int else AUTO

## Who picked `seat`, or -1.
static func holder(lobby, seat: int) -> int:
	if seat == AUTO:
		return -1
	for id in lobby.players:
		if seat_of(lobby, id) == seat:
			return id
	return -1

static func label(seat: int) -> String:
	if seat == AUTO:
		return "Auto"
	return "%s %s" % [TEAMS[seat / STRIDE], _roles(seat)]

## "QB/LB"; a pair the roster has twice is numbered ("WR/CB 1", "WR/CB 2").
static func _roles(seat: int) -> String:
	var pair: Array = Roster.PAIRS[seat % STRIDE]
	var same := range(Roster.PAIRS.size()).filter(func(j): return Roster.PAIRS[j][0] == pair[0] and Roster.PAIRS[j][2] == pair[2])
	var roles := "%s/%s" % [Roster.ROLE_NAMES[pair[0]], Roster.ROLE_NAMES[pair[2]]]
	return roles if same.size() == 1 else "%s %d" % [roles, same.find(seat % STRIDE) + 1]

## Host: player `id` asks for `seat` (AUTO gives theirs up). True when the lobby state changed:
## granted, or refused with a note for them (a seat someone else holds; they keep their own).
static func request(lobby, id: int, seat) -> bool:
	if not enabled(lobby) or not lobby.players.has(id) or not seat is int:
		return false
	if seat != AUTO and seat not in seats(lobby):
		return false
	var taken := holder(lobby, seat)
	if taken >= 0 and taken != id:
		lobby.players[id]["seat_note"] = "%s is taken: %s got it first. You keep %s." % [
			label(seat), lobby.players[taken]["name"], label(seat_of(lobby, id))]
		return true
	lobby.players[id]["seat"] = seat
	lobby.players[id]["seat_note"] = ""
	return true

## The seat `id`'s pick key asks for: the next open seat after theirs, wrapping through Auto.
static func next_open(lobby, id: int) -> int:
	var order: Array[int] = [AUTO]
	order.append_array(seats(lobby))
	var at := order.find(seat_of(lobby, id))
	for k in range(1, order.size() + 1):
		var seat := order[(at + k) % order.size()]
		if holder(lobby, seat) < 0:
			return seat
	return AUTO

## Size or mode change, or state from the wire: drop seats that don't exist (or junk) back to Auto.
static func clear_unavailable(lobby) -> void:
	var valid: Array = seats(lobby) if available(lobby) else []
	for p in lobby.players.values():
		if p is Dictionary:
			if not (p.get("seat", AUTO) is int and p.get("seat", AUTO) in valid):
				p["seat"] = AUTO
			if not p.get("seat_note", "") is String:
				p["seat_note"] = ""

## Lobby HUD lines: each team's seats with who holds them, then `me`'s refusal note.
static func text(lobby, me: int) -> String:
	if not enabled(lobby):
		return ""
	var out := ""
	for team in 2:
		var cells := PackedStringArray()
		for seat in seats(lobby):
			if seat / STRIDE == team:
				var who := holder(lobby, seat)
				cells.append("%s: %s" % [_roles(seat), lobby.players[who]["name"] if who >= 0 else "open"])
		out += "\n%s seats | %s" % [TEAMS[team], " · ".join(cells)]
	var note := str(lobby.players.get(me, {}).get("seat_note", ""))
	return out + ("\n" + note if note != "" else "")

## Host at kickoff, `roster` built for this lobby: put every picker in their seat and return
## {player id: athlete id}. The host was auto-seated by configure(); a picker takes that seat
## from them, and a host left without one takes a free seat afterwards.
static func claim(lobby, roster, host: int) -> Dictionary:
	var out := {}
	if not available(lobby):
		return out
	var per_team: int = roster.slots.size() / 2
	for id in lobby.players:
		var seat := seat_of(lobby, id)
		if seat == AUTO or seat % STRIDE >= per_team:
			continue
		var slot: int = seat / STRIDE * per_team + seat % STRIDE
		var owner: int = roster.slots[slot]["owner"]
		if owner >= 0 and owner != id:
			roster.release(owner)
		if roster.claim(id, slot):
			out[id] = roster.slots[slot]["athlete_id"]
	if roster.slot_of_player(host) < 0:
		roster.auto_assign(host)
	return out
