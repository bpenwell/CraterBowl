extends RefCounted
## #914: bot rushers going for a blocked punt or field goal. Before this no bot ever blocked one:
## the rushers stood through the snap's flight, were picked up at the line and were still there,
## 7-10 yd from the kicker, when the bot kicked, and a bot only dived inside AI_DIVE_RANGE of him.
## On the defense's `kick_block` share of kicks (its BotDifficulty), hashed from the kicker and the
## play so the same play always gets the same answer (no RNG state), its bot rushers go for it: out
## of a block each dashes free toward the kick (World.evade: a human's dash, one move charge), runs
## at the spot just in front of the kicker where the ball leaves, and dives at it inside
## AI_KICK_DIVE_RANGE. Out of range he never dives. A lone rusher against a spare blocker gets walled
## off, so all of them go together. Whether it's blocked is the sim's rule (kicking.gd step_air, #887).
## Host-side only, like every bot decision. Numbers: docs/features/kicking.md "Design decisions".

const T := preload("res://src/sim/tuning.gd")

const SALT := 914   # keeps this roll apart from the other hashed bot rolls on the same play

## True when the defense goes for the block on kicker `k`'s kick (`chance` 0..1 of kicks).
static func goes(world, k, chance: float) -> bool:
	return chance > 0.0 and posmod(hash([k.id, roundi(world.los_y * 10.0), k.jam_serial, SALT]), 1000) < chance * 1000.0

## Where the kick leaves: just in front of the kicker (kicks always go +y).
static func spot(k) -> Vector2:
	return k.position + Vector2(0, T.AI_KICK_BLOCK_AHEAD)

## Input for rusher `a` going for the block on kicker `k`'s kick.
static func rush(world, a, k) -> Dictionary:
	var to: Vector2 = spot(k) - a.position
	if a.engaged_with >= 0:
		world.evade(a.id, false, to)
	elif a.can_act() and to.length() <= T.AI_KICK_DIVE_RANGE:
		a.facing = to.normalized()
		world.tackle(a.id)
	return {"dir": to.normalized(), "sprint": true}
