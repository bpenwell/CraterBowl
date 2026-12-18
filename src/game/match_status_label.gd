extends Label
## Fit private-lobby text to the viewport while keeping the match HUD's layout.

const GUTTER := 16.0

var _lobby_source := ""
var _lobby_text := ""

func _init() -> void:
	position = Vector2(GUTTER, GUTTER)

func set_lobby_layout(enabled: bool) -> void:
	var wrap := TextServer.AUTOWRAP_WORD_SMART if enabled else TextServer.AUTOWRAP_OFF
	if autowrap_mode == wrap:
		return
	autowrap_mode = wrap
	set_anchor_and_offset(SIDE_RIGHT, 1.0 if enabled else 0.0, -GUTTER if enabled else GUTTER)

func show_lobby(value: String) -> void:
	if value != _lobby_source:
		_lobby_source = value
		# Keep the checkmark next to the name when the roster wraps.
		_lobby_text = value.replace(" ✓", "\u00a0✓")
	if text != _lobby_text:
		text = _lobby_text
