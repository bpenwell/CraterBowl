extends RefCounted
## Identifiers are shared by the wheel and the host. The wire never carries player-entered text.

const Athlete := preload("res://src/sim/athlete.gd")

const CHOICES := ["call", "nice_catch", "good_stop", "my_bad"]
const LINES := {
	"hot_route": "Hot route!",
	"open": "I'm open!",
	"blitz": "Blitz!",
	"ready": "Ready here!",
	"nice_catch": "Nice catch!",
	"good_stop": "Good stop!",
	"my_bad": "My bad.",
}

static func resolve(choice: String, role: int, on_offense: bool) -> String:
	if choice not in CHOICES:
		return ""
	if choice != "call":
		return choice
	if not on_offense:
		return "blitz"
	match role:
		Athlete.Role.QB: return "hot_route"
		Athlete.Role.WR: return "open"
		_: return "ready"
