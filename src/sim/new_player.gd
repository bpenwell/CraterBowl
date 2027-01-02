extends RefCounted
## New-player protection (#29): the ranked gate, placement games and the casual matchmaker's
## experience weight. Every tuning value for them lives here. Pure: the matchmaker (the gate),
## `ranked.gd` (placement K and label) and the menu (locked Ranked button) all read these.

const RANKED_LEVEL := 5        # ranked unlocks at this level (Cosmetics.level())...
const RANKED_GAMES := 10       # ...or after this many finished matches (profile.games), whichever comes first
const PLACEMENT_GAMES := 5     # a season's first ranked games: tier hidden, rating moves by the widened K
const PLACEMENT_K_MULT := 2.0  # placement K = Ranked.K * this (64)
const CASUAL_GAMES_WEIGHT := 5.0   # casual matchmaker: rating points one game played is worth...
const CASUAL_GAMES_CAP := 100      # ...counted up to this many games (at most +500)

static func ranked_unlocked(level: int, games: int) -> bool:
	return level >= RANKED_LEVEL or games >= RANKED_GAMES

## Why the matchmaker refused a ranked enqueue, and the menu's locked-Ranked note.
static func lock_reason(level: int, games: int) -> String:
	return "Ranked unlocks at level %d or after %d matches. You: level %d, %d matches." % [RANKED_LEVEL, RANKED_GAMES, level, games]

## The casual matchmaker's skill estimate: rating plus experience, so a newcomer at 1000 meets
## other newcomers before a casual regular who never played ranked (also 1000).
static func casual_skill(rating: float, games: int) -> float:
	return rating + CASUAL_GAMES_WEIGHT * clampi(games, 0, CASUAL_GAMES_CAP)
