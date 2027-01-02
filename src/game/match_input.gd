extends RefCounted
## Held controls sampled once per match physics tick.

const Controls := preload("res://src/ui/controls.gd")
const World := preload("res://src/sim/world.gd")

static func held(key: Key, launch: Node) -> bool:
	return launch.match_key_held(key) if launch != null else Input.is_key_pressed(key)

static func movement(launch: Node) -> Vector2:
	var dir := Vector2.ZERO
	if held(KEY_W, launch): dir.y += 1
	if held(KEY_S, launch): dir.y -= 1
	if held(KEY_D, launch): dir.x += 1
	if held(KEY_A, launch): dir.x -= 1
	return dir

static func read(dir: Vector2, blocked: bool, sprint_override, allow_reach: bool, launch: Node) -> Dictionary:
	blocked = blocked or typing()
	return {
		"dir": dir if not blocked else Vector2.ZERO,
		"sprint": not blocked and (sprint_override if sprint_override != null else held(KEY_SHIFT, launch)),
		"block": not blocked and (Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)
			or Input.is_key_pressed(Controls.PAD_ONLY_KEYS["grab"])),
		"low": not blocked and held(KEY_C, launch),
		"reach": not blocked and allow_reach and (Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
			or held(KEY_J, launch)),
		World.HUMAN: true,
	}

## A focused text box (the match chat, #863) has the keyboard: letters typed there aren't moves.
static func typing() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	return tree != null and tree.root.gui_get_focus_owner() is LineEdit
