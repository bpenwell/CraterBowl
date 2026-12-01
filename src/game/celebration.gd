extends RefCounted
## A touchdown celebration: its clip, and the body motion on top of it (player.gd). Live views run
## it off celebrate_t, replayed views off the replay's clock (#561).

const TIME := 1.5   # s
const HOP_CLIP := "u2/Yes"   # Moon Hop: a fist pump as he bounces; the Jump loop held both arms straight out (#455)

static func clip(kind: String) -> String:
	return {"hop": HOP_CLIP, "flip": "Roll"}.get(kind, "Dance")

## Moon Hop height (yd) t s into the 1.5 s celebration: three whole hops, so it ends on the
## turf (sin(6t) left him 0.37 m up at the end, then dropped him in one frame, #468).
static func hop_lift(t: float) -> float:
	return absf(sin(t * TAU)) * 0.9

## Spin, hop or flip the body `t` s in. The dance is all in its clip.
static func move(body: Node3D, kind: String, t: float) -> void:
	match kind:
		"spin": body.rotation.y = t * TAU * 2.0
		"hop": body.position.y = hop_lift(t)
		"flip":
			body.rotation.x = t * TAU / TIME
			body.position.y = sin(t / TIME * PI) * 1.4
