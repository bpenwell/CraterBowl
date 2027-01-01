extends RefCounted
## #152: the private Classic hurry-up preset (Match.hurry_up, the host's [U] in the lobby). After an
## ordinary in-bounds dead ball (the offense's own runner tackled in bounds on a scrimmage down, with
## no flag, kick, timeout or one-minute warning, score, change of possession or period end) the next
## down lines up HURRY_UP_NEXT_PLAY_DELAY after the whistle with a HURRY_UP_PLAY_CLOCK play clock
## (Match._line_up_next_play). Everything else keeps NEXT_PLAY_DELAY and the full play clock.
## Host-side rules: clients get the play clock in snapshots. Pure.

const T := preload("res://src/sim/tuning.gd")

## Read at the dead ball, before Match.next_play consumes last_result.
static func applies(m) -> bool:
	if not m.hurry_up or m.state != m.State.SCRIMMAGE or m.world.is_chaos():
		return false
	var r: Dictionary = m.last_result
	var spot: float = r.get("spot", -1.0)
	return r.get("type", "") == "tackle" and r.get("team", -1) == m.downs.offense_team and spot >= 0.0 \
		and (m.downs.down < 4 or spot >= m.downs.first_down_y) and m.world.flags.is_empty() \
		and not m.world.kicked and not m._possession_changed and not m._stoppage and not m.clock.expired()

## Seconds from the whistle to the next down's lineup.
static func delay(m) -> float:
	return T.HURRY_UP_NEXT_PLAY_DELAY if applies(m) else T.NEXT_PLAY_DELAY
