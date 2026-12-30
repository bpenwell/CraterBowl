extends Node
## Menu and HUD sounds on the UI bus (#893): a soft tick when the mouse moves onto a button or keyboard /
## gamepad navigation moves the focus, and a click when a button is pressed. One hook covers every
## menu screen, the Esc overlay and the in-match play-call menu: Launch (the autoload) owns this node,
## which wires each BaseButton as it enters the tree. A focus change that no nav key caused (a screen
## grabbing focus, a click focusing its button) stays quiet. The UI bus sends to Master
## (default_bus_layout.tres), so the Master and UI volume settings cover these (#874).
## The two sounds are original: tools/sfx/synth_cues.gd synthesizes them (assets/sfx/CREDITS.md).

const VisualFreeze := preload("res://src/game/visual_freeze.gd")
const BUS := &"UI"
## Cue -> [stream, volume_db]: quiet, so a sweep across a row of buttons doesn't clatter.
const CUES := {
	"tick": [preload("res://assets/sfx/ui_tick.wav"), -16.0],
	"click": [preload("res://assets/sfx/ui_click.wav"), -10.0],
}
const NAV := [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_focus_next", &"ui_focus_prev"]

var players := {}   # cue -> AudioStreamPlayer (one each: a repeat restarts it)
var played := {}    # cue -> times played, counted even when silent (tests read it)
## #650: a sound still playing when a Dummy-driver run quits leaks in Godot 4.3's audio teardown, so
## --headless runs and visual cases stay silent, like the menu music and the crowd bed. A test that
## checks real playback turns this off and drains audio before quitting (tests/audio_drain.gd).
var silent := DisplayServer.get_name() == "headless" or VisualFreeze.on
var _nav_frame := -1   # process frame of the last nav key press

func _init() -> void:
	name = "UiSounds"

func _ready() -> void:
	for cue in CUES:
		var p := AudioStreamPlayer.new()
		p.name = "Ui_" + cue
		p.stream = CUES[cue][0]
		p.volume_db = CUES[cue][1]
		p.bus = BUS
		add_child(p)
		players[cue] = p
	get_tree().node_added.connect(_on_node_added)
	get_viewport().gui_focus_changed.connect(_on_focus)

func _on_node_added(n: Node) -> void:
	if n is BaseButton and not n.pressed.is_connected(_on_press):   # re-added (reparented): wired already
		n.pressed.connect(_on_press)
		n.mouse_entered.connect(_on_hover.bind(n))

func _on_press() -> void:
	play("click")

func _on_hover(b: BaseButton) -> void:
	if not b.disabled:
		play("tick")

## Runs for each event just before the GUI handles it, so _on_focus can tell a focus move made by this
## nav press (one tick) from one made by a click, a screen grabbing focus or code later on (quiet).
func _input(e: InputEvent) -> void:
	_nav_frame = -1
	if e.is_action_type() and e.is_pressed():
		for a in NAV:
			if e.is_action_pressed(a, true):   # a held key repeats: each move ticks
				_nav_frame = Engine.get_process_frames()

func _on_focus(_c: Control) -> void:
	if Engine.get_process_frames() == _nav_frame:
		_nav_frame = -1
		play("tick")

func play(cue: String) -> void:
	played[cue] = played.get(cue, 0) + 1
	if not silent:
		players[cue].play()

## For pickers that aren't buttons (#932: the coin-toss cards, the radial wheels): plays `c` when `on`
## and returns `on`, so a caller can pass a result through. Quiet without Launch or a SceneTree (unit tests).
static func cue(c: String, on := true) -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	var ui = tree.root.get_node_or_null(^"Launch/UiSounds") if tree else null
	if on and ui:
		ui.play(c)
	return on
