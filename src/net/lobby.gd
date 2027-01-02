extends RefCounted
## Private match lobby state. Pure; server-authoritative, mirrored to clients.

enum Phase { LOBBY, IN_GAME }
const SIZES := [3, 5, 7]
## #130: every match plays four quarters; the host picks only their length. 2.5 min keeps a
## game at the 10 minutes the old two 5-min halves ran. `quarters` stays in the dict (always
## true) so a pre-#130 client still reads the format right.
const QUARTER_MINUTES := [1.0, 2.0, 2.5, 3.0]
const DEFAULT_QUARTER_MINUTES := 2.5
const MatchConfig := preload("res://src/sim/match_config.gd")
const Roster := preload("res://src/sim/roster.gd")
const LobbySeats := preload("res://src/net/lobby_seats.gd")   # private seat picks (#856)
const Spectators := preload("res://src/net/spectators.gd")   # viewer places (#867)
const TextChatNet := preload("res://src/net/text_chat_net.gd")
const Settings := preload("res://src/ui/settings_store.gd")
const ANY_ROLE := "Any"
## The host's [M] cycles these. "duel" is 1v1 Catching (#698, src/sim/catch_duel.gd): two players.
const MODES := ["classic", "chaosball", "duel"]
const MODE_NAMES := {"classic": "", "chaosball": "Chaosball ", "duel": "1v1 Catching "}

var phase: Phase = Phase.LOBBY
var host_id := 1
var code := ""
var settings := {"size": 7, "mode": "classic", "quarters": true, "quarter_minutes": DEFAULT_QUARTER_MINUTES,
	"pass_marker": true, "opponent_names": true, "mercy": false}
var players := {}   # id -> {"name": String, "ready": bool, "role_preference": String, "seat": int (#856)}
var expected := 0   # queue matches: auto-start only once this many players are present
var watchers := 0   # #898: viewer places taken (the host's Spectators keeps it); -1 = this lobby takes no viewers
var notice := ""    # host-facing: why the last settings change was refused ("" = none)

## Seats in a match of `size` (both teams' slots) and `mode`; default to the current settings.
func capacity(size: int = -1, mode: String = "") -> int:
	if (settings["mode"] if mode == "" else mode) == "duel":
		return 2   # you and your rival
	return MatchConfig.get_config(settings["size"] if size < 0 else size)["slots"] * 2

func is_full() -> bool:
	return players.size() >= capacity()

## What a joiner turned away from a full lobby is told.
func full_reason() -> String:
	if settings["mode"] == "duel":
		return "Lobby full: 1v1 Catching seats 2 players"
	return "Lobby full: %dv%d seats %d players" % [settings["size"], settings["size"], capacity()]

func add(id: int, name: String = "") -> void:
	if not players.has(id):
		players[id] = {"name": name if name != "" else "Player %d" % (players.size() + 1),
			"ready": false, "role_preference": ANY_ROLE, "seat": LobbySeats.AUTO}

func remove(id: int) -> void:
	players.erase(id)

func set_ready(id: int, ready: bool) -> bool:
	if phase != Phase.LOBBY or not players.has(id):
		return false
	players[id]["ready"] = ready
	return true

func toggle_ready(id: int) -> bool:
	return players.has(id) and set_ready(id, not players[id]["ready"])

func set_name(id: int, name: String) -> bool:
	if not players.has(id):
		return false
	var n := clean_name(name)
	if n == "":
		return false
	players[id]["name"] = n
	return true

## A display name off the wire (#973: lobby `name` actions and `hello`): chat's junk filter (control, invisible
## and direction marks, TextChatNet.clean), then the menu's own name rules (Settings.clean_name: no `|`, the
## leaderboard's separator; 2-16 characters; not You, Bot or Host). "" when nothing usable is left.
static func clean_name(n) -> String:
	return Settings.clean_name(TextChatNet.clean(n))

func has_position_roles() -> bool:
	return settings["mode"] != "duel"

func role_preference(id: int) -> String:
	return players.get(id, {}).get("role_preference", ANY_ROLE)

func _role_options() -> Array[String]:
	var options: Array[String] = [ANY_ROLE]
	if has_position_roles():
		for i in MatchConfig.get_config(settings["size"])["slots"]:
			var role: String = Roster.ROLE_NAMES[Roster.PAIRS[i][0]]
			if role not in options:
				options.append(role)
	return options

func cycle_role_preference(id: int) -> bool:
	if phase != Phase.LOBBY or not players.has(id) or not has_position_roles():
		return false
	var options := _role_options()
	var next := (options.find(role_preference(id)) + 1) % options.size()
	players[id]["role_preference"] = options[next]
	return true

func _clear_unavailable_roles() -> void:
	var options := _role_options()
	for p in players.values():
		if not p is Dictionary:
			continue
		var role = p.get("role_preference")
		if not (role is String and role in options):
			p["role_preference"] = ANY_ROLE
	LobbySeats.clear_unavailable(self)

## Host-only, lobby-only, validated.
## Shrinking below the players already present is refused (nobody gets kicked); `notice` says why.
func set_setting(by: int, key: String, value) -> bool:
	if by != host_id or phase != Phase.LOBBY:
		return false
	var new_size: int = settings["size"]
	var new_mode: String = settings["mode"]
	match key:
		"size":
			if not (value is int and SIZES.has(value)):
				return false
			new_size = value
		"quarter_minutes":
			if not valid_quarter_minutes(value):
				return false
			value = float(value)
		"pass_marker", "opponent_names":
			if not (value is bool):
				return false
		"mercy":
			if not value is bool or expected > 0 or new_mode == "duel":
				return false
		"mode":
			if not (value is String and value in MODES):
				return false
			if value == "chaosball":
				new_size = 3   # Chaosball is 3v3
			new_mode = value
		_:
			return false
	if players.size() > capacity(new_size, new_mode):
		var what: String = "1v1 Catching" if new_mode == "duel" else "%s%dv%d" % [MODE_NAMES[new_mode], new_size, new_size]
		notice = "Can't switch to %s: %d players here, %d seats. Someone has to leave first." % [
			what, players.size(), capacity(new_size, new_mode)]
		return false
	notice = ""
	settings["size"] = new_size
	settings[key] = value
	if key == "size" or key == "mode":
		_clear_unavailable_roles()
	for id in players:
		players[id]["ready"] = id == host_id and players[id]["ready"]   # settings changed: re-ready
	return true

func all_ready() -> bool:
	# A plain lobby needs 2 players; a queue match starts at the size the matchmaker formed,
	# which for co-op vs bots can be the host alone (#263).
	if players.size() < (expected if expected > 0 else 2):
		return false
	for id in players:
		if not players[id]["ready"]:
			return false
	return true

func start() -> bool:
	if phase != Phase.LOBBY or not all_ready():
		return false
	phase = Phase.IN_GAME
	return true

func to_dict() -> Dictionary:
	return {"phase": phase, "host": host_id, "code": code, "settings": settings.duplicate(), "players": players.duplicate(true),
		"watchers": -1 if expected > 0 else watchers}

func from_dict(d: Dictionary) -> void:
	phase = int(d.get("phase", 0))
	host_id = int(d.get("host", 1))
	code = str(d.get("code", ""))
	var s = d.get("settings", {})
	if s is Dictionary:
		# A pre-#130 host's halves settings ("quarters": false, "half_minutes") read as quarters.
		var qmin = s.get("quarter_minutes", DEFAULT_QUARTER_MINUTES)
		var marker = s.get("pass_marker", true)
		var opp_names = s.get("opponent_names", true)
		var mercy = s.get("mercy", false)
		settings = {"size": int(s.get("size", 7)),
			"mode": s["mode"] if s.get("mode") is String and s["mode"] in MODES else "classic", "quarters": true,
			"quarter_minutes": float(qmin) if valid_quarter_minutes(qmin) else DEFAULT_QUARTER_MINUTES,
			"pass_marker": marker if marker is bool else true,
			"opponent_names": opp_names if opp_names is bool else true, "mercy": mercy if mercy is bool else false}
	var p = d.get("players", {})
	players = p.duplicate(true) if p is Dictionary else {}
	var w = d.get("watchers", -1)
	watchers = clampi(w, -1, Spectators.CAPACITY) if w is int else -1
	_clear_unavailable_roles()

func summary(show_roles := false) -> String:
	var names := PackedStringArray()
	for id in players:
		var role := " (%s)" % role_preference(id) if show_roles and has_position_roles() else ""
		names.append("%s%s%s" % [players[id]["name"], role, " ✓" if players[id]["ready"] else ""])
	if settings["mode"] == "duel":
		return "1v1 Catching, first to 15 catches | %d/%d players%s | %s" % [players.size(), capacity(), watching(), ", ".join(names)]
	var roster := " | " + ", ".join(names)
	if show_roles and not names.is_empty():
		var rows := PackedStringArray()
		for start in range(0, names.size(), 4):
			rows.append(", ".join(names.slice(start, start + 4)))
		roster = "\n" + "\n".join(rows)
	var mode_txt: String = MODE_NAMES[settings["mode"]]
	return "%s%dv%d, %s-min quarters | Pass marker %s | Opponent names %s | Mercy rule %s | %d/%d players%s%s" % [mode_txt, settings["size"],
		settings["size"], String.num(settings["quarter_minutes"]), "on" if settings["pass_marker"] else "off",
		"on" if settings["opponent_names"] else "off", "on" if settings["mercy"] else "off",
		players.size(), capacity(), watching(), roster]

## #898: " | Watching: 1/4" (viewer places taken) where viewers can join; "" in a queue match.
func watching() -> String:
	return "" if expected > 0 or watchers < 0 else " | Watching: %d/%d" % [watchers, Spectators.CAPACITY]

## A supported quarter length in minutes (int or float: 2 and 2.0 both count).
static func valid_quarter_minutes(value) -> bool:
	return (value is int or value is float) and QUARTER_MINUTES.has(float(value))
