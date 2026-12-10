extends RefCounted
## Touchdown celebration poses and body motion. The view calls these after the
## scorer is up, using the remaining time on the celebration clock.

const DURATION := 1.5
const HOP_CLIP := "u2/Yes"   # fist pump, with no arms-out frame at the top
const FLIP_LAND_BLEND := 0.23   # s left, allowing the ordinary blend to finish by landing

static func clip(kind: String, remaining: float) -> String:
	match kind:
		"hop": return HOP_CLIP
		"flip": return "Idle" if remaining <= FLIP_LAND_BLEND else "Crouch_Idle"
		_: return "Dance"

## How far into its clip (clip()) a celebration `elapsed` s old is: the flip's landing clip starts late.
## A replayed view seeks there, on the replay's clock (#561).
static func clip_at(kind: String, elapsed: float) -> float:
	return elapsed - (DURATION - FLIP_LAND_BLEND) if kind == "flip" and DURATION - elapsed <= FLIP_LAND_BLEND else elapsed

static func apply(body: Node3D, kind: String, remaining: float) -> void:
	var t := DURATION - remaining
	match kind:
		"spin": body.rotation.y = t * TAU * 2.0
		"hop": body.position.y = hop_lift(t)
		"flip":
			body.rotation.x = t * TAU / DURATION
			body.position.y = sin(t / DURATION * PI) * 1.4

## Three whole hops in the celebration window so the last one lands on the turf (#468).
static func hop_lift(t: float) -> float:
	return absf(sin(t * TAU)) * 0.9
