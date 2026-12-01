extends HBoxContainer
## Bot difficulty row (#264): Easy / Normal / Hard toggle buttons for the menu's vs-bots and
## host screens. The pick is saved in settings (bot_difficulty) and reaches the match as the
## `difficulty` launch option (same key as the --difficulty CLI flag); see with_difficulty().

const UITheme := preload("res://src/ui/ui_theme.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const HINTS := {"easy": "Bots read slowly, give receivers room and miss some throws",
	"normal": "The standard bots", "hard": "Bots read fast, cover tight and throw with zip"}

var buttons := {}   # level -> Button

## `settings` is the menu's SettingsStore; `save` persists it after a pick.
func _init(settings, save: Callable) -> void:
	name = "DifficultyPicker"
	add_theme_constant_override("separation", 8)
	var l := Label.new()
	l.text = "Bot level"
	l.custom_minimum_size = Vector2(120, 0)
	l.add_theme_font_override("font", UITheme.body_font())
	l.add_theme_font_size_override("font_size", 18)
	add_child(l)
	var group := ButtonGroup.new()
	var current := BotDifficulty.normalize(settings.bot_difficulty)
	for level in BotDifficulty.LEVELS:
		var b := Button.new()
		b.name = "Difficulty_" + level
		b.text = str(BotDifficulty.LABELS[level]).to_upper()
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = level == current
		b.tooltip_text = HINTS[level]
		b.pressed.connect(func():
			settings.bot_difficulty = level
			save.call())
		add_child(b)
		buttons[level] = b

## Launch options plus the picked level. Normal adds nothing, so a default launch is unchanged.
static func with_difficulty(opts: Dictionary, level) -> Dictionary:
	var lv := BotDifficulty.normalize(level)
	if lv != BotDifficulty.DEFAULT:
		opts["difficulty"] = lv
	return opts
