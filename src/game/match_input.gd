extends RefCounted
## Held controls sampled once per match physics tick.

const Controls := preload("res://src/ui/controls.gd")
const World := preload("res://src/sim/world.gd")

static func read(dir: Vector2, blocked: bool, sprint_override, allow_reach: bool, launch: Node) -> Dictionary:
	blocked = blocked or typing()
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

## A focused text box (the match chat, #863) has the keyboard: letters typed there aren't moves.
static func typing() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	return tree != null and tree.root.gui_get_focus_owner() is LineEdit
