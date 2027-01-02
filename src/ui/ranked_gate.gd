extends RefCounted
## The menu's side of new-player protection (#29) and its ranked label. The matchmaker enforces the
## gate (`mm_server.gd` refuses a locked `competitive` enqueue); the menu only shows it, so a locked
## player sees why instead of queueing to be turned away.

const NP := preload("res://src/sim/new_player.gd")
const Ranked := preload("res://src/sim/ranked.gd")

static func locked(profile, mode: String) -> bool:
	return mode == "competitive" and not NP.ranked_unlocked(profile.level(), profile.games)

## The Online tab's queue row: a locked Ranked button is disabled, with the reason in a note under
## the row. Called while the row is the content's last child, so the note lands right below it.
static func lock(menu, b: Button, mode: String) -> void:
	if locked(menu.profile, mode):
		b.disabled = true
		menu._text(NP.lock_reason(menu.profile.level(), menu.profile.games)).name = "RankedLocked"

## A queue launch (Online tab, home PLAY selector): true = locked, and the footer says why.
static func refuse(menu, mode: String) -> bool:
	if locked(menu.profile, mode):
		menu._status(NP.lock_reason(menu.profile.level(), menu.profile.games))
		return true
	return false

## Your ranked label (`1024 Silver (1-0)`, `1032 Placement 3/5 (2-1)`), read by install id as the
## queue and the host key it (#102), claiming a record saved under the display name first (#969).
static func rating_line(ranked_path: String, profile, player_name: String) -> String:
	var rk := Ranked.new()
	rk.load_file(ranked_path)
	var key: String = Ranked.id_key(profile.install_id) if profile.install_id != "" else player_name
	rk.claim(key, player_name)
	return rk.label(key)
