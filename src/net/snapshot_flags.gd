extends RefCounted
## The snapshot's packed pass and match flags ("pf"). One int keeps the packet size fixed.

const PASS_THROWN := 1
const CROSSED_LOS := 2
const MOTION := 4
const HUDDLE := 8
const HUDDLE_TWINS := 16
const DEF_HUDDLE := 32
const MERCY_RULE := 64
const MERCY_FINAL := 128
const KNOWN := PASS_THROWN | CROSSED_LOS | MOTION | HUDDLE | HUDDLE_TWINS | DEF_HUDDLE | MERCY_RULE | MERCY_FINAL

static func encode(match_game) -> int:
	var w = match_game.world
	return (PASS_THROWN if w.forward_pass_thrown else 0) | (CROSSED_LOS if w.ball_crossed_los else 0) \
		| (HUDDLE if w.huddle == w.Huddle.IN else 0) \
		| (HUDDLE_TWINS if w.huddle == w.Huddle.IN and w.offensive_formation() == w.Formation.TWINS_RIGHT else 0) \
		| (DEF_HUDDLE if w.def_huddle == w.Huddle.IN else 0) | (MOTION if w.motion_t >= 0.0 else 0) \
		| (MERCY_RULE if match_game.mercy_enabled else 0) | (MERCY_FINAL if match_game.mercy_ended else 0)

static func valid(flags: int, final: bool) -> bool:
	if flags & ~KNOWN:
		return false
	return (flags & MERCY_FINAL) == 0 or ((flags & MERCY_RULE) != 0 and final)

static func apply(match_game, flags: int) -> void:
	var w = match_game.world
	match_game.mercy_enabled = (flags & MERCY_RULE) != 0
	match_game.mercy_ended = (flags & MERCY_FINAL) != 0
	w.forward_pass_thrown = (flags & PASS_THROWN) != 0
	w.ball_crossed_los = (flags & CROSSED_LOS) != 0
	w.huddle = w.Huddle.IN if flags & HUDDLE else w.Huddle.NONE
	w.huddle_formation = w.Formation.TWINS_RIGHT if flags & HUDDLE_TWINS else w.Formation.BALANCED
	w.def_huddle = w.Huddle.IN if flags & DEF_HUDDLE else w.Huddle.NONE
	if ((flags & MOTION) != 0) != (w.motion_t >= 0.0):
		w.motion_t = 0.0 if flags & MOTION else -1.0   # route art and call locks; the host moves him
