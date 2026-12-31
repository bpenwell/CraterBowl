extends RefCounted
## The private host's lobby keys. Setters enforce ownership, phase, and valid values.

const Lobby := preload("res://src/net/lobby.gd")
const Controls := preload("res://src/ui/controls.gd")
const LobbySeats := preload("res://src/net/lobby_seats.gd")

static func apply(lobby: Lobby, player: int, keycode: int) -> bool:
	match keycode:
		KEY_ENTER:
			return lobby.toggle_ready(player)
		KEY_V:
			return lobby.cycle_role_preference(player)   # #855
		KEY_F:
			return LobbySeats.request(lobby, player, LobbySeats.next_open(lobby, player))   # #856
		KEY_3:
			return lobby.set_setting(player, "size", 3)
		KEY_5:
			return lobby.set_setting(player, "size", 5)
		KEY_7:
			return lobby.set_setting(player, "size", 7)
		KEY_M:
			var modes := Lobby.MODES
			return lobby.set_setting(player, "mode", modes[(modes.find(lobby.settings["mode"]) + 1) % modes.size()])
		KEY_I:
			return lobby.set_setting(player, "pass_marker", not lobby.settings["pass_marker"])
		KEY_O:
			return lobby.set_setting(player, "opponent_names", not lobby.settings["opponent_names"])
		KEY_H:
			var choices := Lobby.QUARTER_MINUTES
			var i := (choices.find(lobby.settings["quarter_minutes"]) + 1) % choices.size()
			return lobby.set_setting(player, "quarter_minutes", choices[i])
		KEY_R:
			return lobby.set_setting(player, "mercy", not lobby.settings["mercy"])
		KEY_P:
			return lobby.set_setting(player, "hurry_up", not lobby.settings["hurry_up"])   # #152
	return false

static func hint(lobby: Lobby) -> String:
	var keys := "\nHost: [3/5/7] size   [M] mode   [%s] quarter length   [I] pass marker   [O] opponent names" % Controls.hint("pitch")
	if lobby.expected == 0 and lobby.settings["mode"] != "duel":
		keys += "   [R] mercy rule"
	return keys + "   [P] hurry-up" if lobby.expected == 0 and lobby.settings["mode"] == "classic" else keys
