extends RefCounted
## Bot difficulty profiles (#264). Pure data + math; `ai.gd` reads one profile per team.
## The original #264 knobs kept the previous values on Normal:
## - decision timing: `read_delay` (s) shifts the QB's read time and max hold
## - coverage tightness: `cover_reaction` / `cover_trail` (man coverage lag and cushion),
##   `zone_squeeze` (zone landmark shaded toward the nearest receiver) and `chasers` (defenders
##   per side who break on a thrown ball; was a fixed 2)
## - throw accuracy: `throw_miss` (yd a lead spot can miss by) and `pass_power` (velocity)
## - zone reads (#951): `curls_read` (s) = how much earlier the QB starts his 7v7 Curls read against
##   the built-in Cover 2, before the flat defender settles under the curl (#988: net of `read_delay`,
##   Hard earliest, Easy latest)
## - carrier moves (#208): `moves` scales how often a bot carrier answers a dive (ai_moves.gd)
## - line play (#838): `mirror_delay` (s) and `mirror_miss` (%) tune bot linemen's juke reactions;
##   `juke_rate` (%, #839) = share of beats an engaged bot rusher jukes on (ai_line_jukes.gd);
##   `read_memory` (#902) = how many of the opponent's last contact reads a bot lineman weighs
##   toward their counters and `read_lean` (#952) = what a habit (a committed read in more than
##   half of that memory) adds to its counters (ai_line_reads.gd)
## - press (#35, press.gd): `jam` = share of plays a bot CB jams a receiver at the line,
##   `release` = share of jam windups a receiver answers with a dash. Normal never jams, so an
##   all-Normal bot game has no jams and stays as it was; it still answers a human's jam.
## - kick blocks (#914, ai_kick_rush.gd): `kick_block` = share of punts and field goals a bot
##   defense goes for the block on (its rushers dash free and dive at the kick).
## Host-side only: bots run on the host and clients never see the setting (no wire change).
## Numbers and what didn't work: docs/features/bots.md "Difficulty".

const T := preload("res://src/sim/tuning.gd")

const LEVELS := ["easy", "normal", "hard"]
const DEFAULT := "normal"
const LABELS := {"easy": "Easy", "normal": "Normal", "hard": "Hard"}
const ZONE_RADIUS := 8.0   # yd: a zone defender only squeezes a receiver this close to his landmark

const PROFILES := {
	"easy": {"level": "easy", "read_delay": 0.5, "throw_miss": 2.5, "pass_power": T.AI_QB_PASS_POWER,
		"cover_reaction": 0.5, "cover_trail": 1.8, "zone_squeeze": 0.0, "chasers": 1, "moves": 0.5,
		"mirror_delay": T.AI_MIRROR_DELAYS[0], "mirror_miss": T.AI_MIRROR_MISS[0], "juke_rate": T.AI_JUKE_RATE[0],
		"read_memory": T.AI_READ_MEMORIES[0], "read_lean": T.AI_READ_LEANS[0],
		"jam": 0.0, "release": 0.0, "kick_block": T.AI_KICK_BLOCK[0], "curls_read": T.AI_QB_CURLS_COVER_2_READS[0]},
	"normal": {"level": "normal", "read_delay": 0.0, "throw_miss": 0.0, "pass_power": T.AI_QB_PASS_POWER,
		"cover_reaction": T.AI_COVER_REACTION, "cover_trail": T.AI_COVER_TRAIL, "zone_squeeze": 0.0, "chasers": 2, "moves": 1.0,
		"mirror_delay": T.AI_MIRROR_DELAYS[1], "mirror_miss": T.AI_MIRROR_MISS[1], "juke_rate": T.AI_JUKE_RATE[1],
		"read_memory": T.AI_READ_MEMORIES[1], "read_lean": T.AI_READ_LEANS[1],
		"jam": 0.0, "release": 0.5, "kick_block": T.AI_KICK_BLOCK[1], "curls_read": T.AI_QB_CURLS_COVER_2_READS[1]},
	"hard": {"level": "hard", "read_delay": -0.3, "throw_miss": 0.0, "pass_power": 0.75,
		"cover_reaction": 0.1, "cover_trail": 0.3, "zone_squeeze": 0.2, "chasers": 2, "moves": 1.5,
		"mirror_delay": T.AI_MIRROR_DELAYS[2], "mirror_miss": T.AI_MIRROR_MISS[2], "juke_rate": T.AI_JUKE_RATE[2],
		"read_memory": T.AI_READ_MEMORIES[2], "read_lean": T.AI_READ_LEANS[2],
		"jam": 0.15, "release": 0.75, "kick_block": T.AI_KICK_BLOCK[2], "curls_read": T.AI_QB_CURLS_COVER_2_READS[2]},
}

## A known level name, else Normal (CLI and saved settings are untrusted strings).
static func normalize(level) -> String:
	var s := str(level).to_lower()
	return s if PROFILES.has(s) else DEFAULT

static func profile(level) -> Dictionary:
	return PROFILES[normalize(level)]

## Deterministic miss for a bot throw: up to `throw_miss` yards off the lead spot, in a
## direction and size hashed from the snap spot and the moment of release (no RNG state).
static func miss(p: Dictionary, los_y: float, play_time: float) -> Vector2:
	var m: float = p["throw_miss"]
	if m <= 0.0:
		return Vector2.ZERO
	var h := absf(sin(los_y * 12.9898 + play_time * 78.233) * 43758.5453)
	var h2 := h * 7.13
	return Vector2.from_angle(TAU * (h - floorf(h))) * m * (0.4 + 0.6 * (h2 - floorf(h2)))

## Zone landmark shaded toward the nearest eligible receiver within ZONE_RADIUS of it, by
## `zone_squeeze` of the gap. Squeeze 0 (Normal) is the landmark itself.
static func zone_spot(p: Dictionary, world, target: Vector2) -> Vector2:
	var k: float = p["zone_squeeze"]
	if k == 0.0:
		return target
	var near := Vector2.INF
	var nd := ZONE_RADIUS
	for r in world.athletes:
		if r.team == world.offense_team and world.is_eligible_receiver(r) and r.position.distance_to(target) < nd:
			nd = r.position.distance_to(target)
			near = r.position
	return target if near == Vector2.INF else target + (near - target) * k
