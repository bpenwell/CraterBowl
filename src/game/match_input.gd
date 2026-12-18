extends RefCounted
## Held controls sampled once per match physics tick.

const Controls := preload("res://src/ui/controls.gd")
const World := preload("res://src/sim/world.gd")

static func read(dir: Vector2, blocked: bool, sprint_override, allow_reach: bool, launch: Node) -> Dictionary:
	return {
		"dir": dir if not blocked else Vector2.ZERO,
		"sprint": not blocked and (sprint_override if sprint_override != null else Input.is_key_pressed(KEY_SHIFT)),
		"block": not blocked and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
			or Input.is_key_pressed(Controls.PAD_ONLY_KEYS["grab"])),
		"low": not blocked and Input.is_key_pressed(KEY_C),
		"reach": not blocked and allow_reach and (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
			or (launch.throw_held() if launch != null else Input.is_key_pressed(KEY_J))),
		World.HUMAN: true,
	}
