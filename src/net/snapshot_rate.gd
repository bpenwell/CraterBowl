extends RefCounted
## How often the host sends a snapshot (#164): 30 Hz while the ball is live, 15 Hz in PRESNAP and
## DEAD, where athletes walk, huddle or stand. Clients draw others INTERP_DELAY (0.1 s) in the past,
## so a 15 Hz stream (one every 67 ms) still always has a snapshot on each side of the drawn time.
## Measured split of an AI match: about 25-45% LIVE, so this is a third or more of the egress.

const World := preload("res://src/sim/world.gd")
const EVERY_LIVE := 2   # physics ticks (60 Hz sim -> 30 Hz)
const EVERY_IDLE := 4   # 15 Hz

static func due(tick: int, phase: int) -> bool:
	return tick % (EVERY_LIVE if phase == World.Phase.LIVE else EVERY_IDLE) == 0
