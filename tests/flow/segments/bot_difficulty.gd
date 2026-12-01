extends "res://tests/flow/segment.gd"
## #264 bot difficulty through the real host flow: the main menu's "Vs bots" screen, the
## Difficulty row's HARD button and KICK OFF give the launch options; those options (what
## Launch.start_game hands the game scene) configure the match, and a real bot offense then
## plays a snap on the Hard profile (its QB throws at Hard's pass power).

const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const Settings := preload("res://src/ui/settings_store.gd")

class Rec:
	var opts := {}
	var settings := Settings.new()
	var saves := 0
	func start_game(o: Dictionary) -> void: opts = o
	func save_settings() -> void: saves += 1

var rec := Rec.new()
var launch: Node
var old_options := {}
var throws: Array = []
var menu: Control
var old_home_mode := ""

func setup() -> void:
	launch = flow.root.get_node("Launch")
	old_options = launch.options
	menu = load("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	# The menu saves its home mode when the setting differs from what it shows; match it so the
	# menu never writes the real settings file (smoke.sh guards user data).
	old_home_mode = launch.settings.home_mode
	launch.settings.home_mode = menu.mode_id
	flow.root.add_child(menu)   # a frame to settle (its first screen grabs focus deferred)

func _pick_hard_and_launch() -> void:
	menu.launch = rec
	menu.show_screen("bots")
	var picker = menu.content.find_child("DifficultyPicker", true, false)
	check(picker != null and picker.buttons["normal"].button_pressed, "vs bots screen shows the Difficulty row on Normal")
	if picker != null:
		picker.buttons["hard"].pressed.emit()
	check(rec.settings.bot_difficulty == "hard" and rec.saves == 1, "picking Hard saves it in settings")
	_press(menu, "7v7")
	_press(menu, "Kick off")
	check(rec.opts == {"size": "7", "mode": "classic", "difficulty": "hard"}, "kick off launches with difficulty=hard: %s" % str(rec.opts))
	menu.queue_free()
	launch.settings.home_mode = old_home_mode
	launch.options = rec.opts   # what Launch.start_game hands the game scene
	main.configure(int(rec.opts["size"]), "", str(rec.opts["mode"]))
	check(main.ai.profiles == [BotDifficulty.profile("hard"), BotDifficulty.profile("hard")], "the match's bots run the Hard profile")
	main.series.start(1, 50.0)   # bots on offense: the local player defends
	main.world.event.connect(func(n, d):
		if n == "throw":
			throws.append(d))

func _press(m: Control, text: String) -> void:
	for b in m.content.find_children("*", "Button", true, false):
		if b.text.to_upper() == text.to_upper():
			b.pressed.emit()
			return
	check(false, "no %s button" % text)

func steps() -> Array:
	return [
		[1, _pick_hard_and_launch],
		[1500, func():   # huddle, jog out and the defense's huddle (#542) come before the snap
			check(not throws.is_empty(), "the Hard bot offense snapped and threw")
			if not throws.is_empty():
				check(is_equal_approx(throws[0]["power"], BotDifficulty.profile("hard")["pass_power"]),
					"the bot QB threw at Hard's pass power (%.2f)" % throws[0]["power"])
			launch.options = old_options
			main.configure(7)
			check(main.ai.profiles[0]["level"] == "normal", "without the option the next match is Normal again")],
	]
