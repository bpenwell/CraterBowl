extends RefCounted
## Line Play 2.0 feedback (#523): which contact cues to pop, read from World *state* only, so a
## joiner (who gets snapshots, never the host's `read` / `pancake` events) sees the same cues
## as the host. Call observe() once per sim tick (or per applied snapshot); it compares each
## defender's synced fields with the last call:
##   engaged_with  -1 -> partner        a grab: WIN or TIE (his last_read)
##   engaged_with  partner -> -1        PANCAKE (bar at +1, grounded) or SHED (bar at -1, or a
##                                      spin / dash out); a hold timeout or dead ball says nothing
##   last_read / burst_t / recover_t    CHOP, FLIP, HURDLE, BEAT: the reads that never pair up.
##                                      A repeat of the same outcome shows as a fresh jump of the
##                                      burst (BEAT, HURDLE) or knockdown timer (CHOP, FLIP).
## "Defender" = not on World.possession_team(): the side that carries the leverage bar.

const LinePlay := preload("res://src/sim/line_play.gd")
const O := LinePlay.Outcome

const PANCAKE := "PANCAKE"
const SHED := "SHED"
## Every cue text this can produce (docs and tests list them in this order).
const TEXTS := ["WIN", "TIE", "BEAT", "CHOP", "FLIP", "HURDLE", "PANCAKE", "SHED"]
## A timer that rises at least this much in one observe is a new hit, not snapshot jitter.
const JUMP := 0.25
## Partner search for a read that didn't pair: the blocker who shares the outcome, this close.
const PARTNER_DIST := 2.5
const BAR_END := 0.99   # |leverage| at or past this is a full bar (-1 / +1 after 5-bit quantising)

## id -> [last_read, engaged_with, burst_t, recover_t]
var _prev := {}

func reset() -> void:
	_prev.clear()

## Who won a cue: true when the blocker's side did (fill / colour the cue his way).
static func blocker_won(text: String) -> bool:
	return text in ["WIN", "CHOP", "FLIP", "PANCAKE"]

## Cues since the last call: [{text, blocker, defender}] (blocker -1 when no partner was found).
## The first call after reset() only records: no cues for state that was already there.
func observe(world) -> Array:
	var out := []
	var pt: int = world.possession_team()
	for a in world.athletes:
		var p = _prev.get(a.id)
		_prev[a.id] = [a.last_read, a.engaged_with, a.burst_t, a.recover_t]
		if p == null or a.team == pt:
			continue
		var was: int = p[1]
		if a.engaged_with >= 0 and a.engaged_with != was:
			out.append({"text": _label(a.last_read, "TIE"), "blocker": a.engaged_with, "defender": a.id})
			continue
		if was >= 0 and a.engaged_with < 0:
			var end := _end_text(a)
			if end != "":
				out.append({"text": end, "blocker": was, "defender": a.id})
			continue
		if a.engaged_with >= 0:
			continue
		var read: int = a.last_read
		if read not in [O.CHOP, O.FLIP, O.HURDLE, O.SLIP]:
			continue
		var timer_jump: bool = (a.burst_t - p[2] >= JUMP) if read in [O.HURDLE, O.SLIP] else (a.recover_t - p[3] >= JUMP)
		var partner := _partner(world, a)
		if read != p[0] or (timer_jump and partner >= 0):
			out.append({"text": _label(read, ""), "blocker": partner, "defender": a.id})
	return out

static func _label(outcome: int, fallback: String) -> String:
	var s: String = LinePlay.LABELS[outcome] if outcome >= 0 and outcome < LinePlay.LABELS.size() else ""
	return s if s != "" else fallback

## How a block that just ended ended, from the defender's state.
static func _end_text(d) -> String:
	if d.leverage >= BAR_END and d.recover_t > 0.0:
		return PANCAKE
	if d.leverage <= -BAR_END or d.move_t > 0.0:
		return SHED
	return ""

## The nearest opponent who shares `d`'s read (both sides store it), or -1.
static func _partner(world, d) -> int:
	var best := -1
	var best_d := PARTNER_DIST
	for o in world.athletes:
		if o.team == d.team or o.last_read != d.last_read:
			continue
		var dist: float = o.position.distance_to(d.position)
		if dist <= best_d:
			best_d = dist
			best = o.id
	return best
