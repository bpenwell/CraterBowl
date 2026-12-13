extends RefCounted
## Lobby keys and the host/client ready and role-preference paths.

const Lobby := preload("res://src/net/lobby.gd")
const NetSession := preload("res://src/net/net_session.gd")

static func handle(lobby: Lobby, net: NetSession, player: int, keycode: int) -> void:
	if net.mode == NetSession.Mode.CLIENT:
		if keycode == KEY_ENTER:
			net.send_lobby_action({"a": "ready"})
		elif keycode == KEY_V and lobby.has_position_roles():
			net.send_lobby_action({"a": "role_next"})
		return
	var changed := false
	match keycode:
		KEY_ENTER: changed = lobby.toggle_ready(player)
		KEY_V: changed = lobby.cycle_role_preference(player)
		KEY_3: changed = lobby.set_setting(player, "size", 3)
		KEY_5: changed = lobby.set_setting(player, "size", 5)
		KEY_7: changed = lobby.set_setting(player, "size", 7)
		KEY_M:
			changed = lobby.set_setting(player, "mode", Lobby.MODES[(Lobby.MODES.find(lobby.settings["mode"]) + 1) % Lobby.MODES.size()])
		KEY_I:
			changed = lobby.set_setting(player, "pass_marker", not lobby.settings["pass_marker"])
		KEY_O: changed = lobby.set_setting(player, "opponent_names", not lobby.settings["opponent_names"])   # #505
		KEY_H:
			var choices := Lobby.QUARTER_MINUTES
			var i := (choices.find(lobby.settings["quarter_minutes"]) + 1) % choices.size()
			changed = lobby.set_setting(player, "quarter_minutes", choices[i])
	if changed:
		net.broadcast_lobby(lobby.to_dict())
