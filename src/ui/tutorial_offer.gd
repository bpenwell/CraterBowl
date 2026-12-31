extends RefCounted
## First-launch tutorial offer (#24). Once the welcome screen has a name, the menu asks whether to
## play the guided tutorial (src/sim/tutorial.gd) before going home. Either answer saves
## `tutorial_done` in settings.cfg, so it's asked once; Training → Tutorial reruns it any time.
## It fills the welcome panel in place (the menu stays on "welcome": no PLAY button behind it).

const UITheme := preload("res://src/ui/ui_theme.gd")

## Welcome's Continue: the offer if it was never answered, else home.
static func open(menu) -> void:
	if menu.settings().tutorial_done:
		_home(menu)
		return
	for c in menu.content.get_children():
		menu.content.remove_child(c)
		c.queue_free()
	menu._status("")
	menu._refresh_profile()   # the header shows the name just picked (show_screen does it for home)
	menu.content.add_child(UITheme.heading("New to the crater?", 40, UITheme.CYAN))
	menu._text("A two-minute tutorial teaches the basics in five steps: move and sprint, catch, throw, tackle and block. Each step waits until you've done it once. You can replay it any time from Training.")
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	menu.content.add_child(row)
	var play: Button = menu._button("Play the tutorial", func(): answer(menu, true), row)
	play.name = "PlayTutorial"
	menu._button("Skip", func(): answer(menu, false), row).name = "SkipTutorial"
	play.grab_focus.call_deferred()

static func answer(menu, play: bool) -> void:
	menu.settings().tutorial_done = true
	menu.launch.save_settings()
	if play:
		menu.launch.start_game({"practice": "tutorial"})
	else:
		_home(menu)

static func _home(menu) -> void:
	menu.current = ""
	menu.show_screen("home")
	menu.play_button.grab_focus.call_deferred()
