extends RefCounted
## #839: the local player is the center in a pass-pro grab on a Normal bot DL, bar neutral, Grab
## (RMB) held. The rusher's rep (`read_reps`, what his hashed rhythm keys on; his first contact is
## straight) is set to the first one that jukes on beat 1, so his first juke lands AI_JUKE_EVERY
## into the grab every run.
## Game flow and the renderer share this setup.

const Tick := preload("res://src/sim/tick.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const JukeAI := preload("res://src/sim/ai_line_jukes.gd")

var blocker
var rusher
var side := 0   # LinePlay.Side of his beat-1 juke, in the center's frame
var key := 0    # the move key that puts the center's stick on that side (offense camera: D = his right)

func setup(game) -> bool:
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.configure(5)
	game.ai.set_difficulty("normal")
	game.ai.offense_enabled = false
	game.series.start(0, 40.0)
	var world = game.world
	blocker = world.find_role(0, game.Athlete.Role.C)
	rusher = world.find_role(1, game.Athlete.Role.DL)
	if not game.roster.claim(game.LOCAL_PLAYER, game.roster.slot_of_athlete(blocker.id)) or not world.snap():
		return false
	game.my_id = blocker.id
	game.set_controlled(blocker.id)
	game.cam_yaw = game._camera_target_yaw()
	for frame in 30:
		world.step({}, Tick.DT)
	for athlete in world.athletes:
		if athlete != blocker and athlete != rusher and athlete != world.carrier():
			athlete.position.y = 30.0 if athlete.team == 0 else 55.0
	blocker.reset_state()
	rusher.reset_state()
	var center: float = world.field.width * 0.5
	blocker.position = Vector2(center, 39.6)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(center, 40.5)
	rusher.facing = Vector2.UP
	world.step({}, Tick.DT)
	var rate: int = game.ai.profiles[1]["juke_rate"]
	while JukeAI.beat_side(rusher, rate, 1) == LinePlay.Side.MIDDLE:
		rusher.read_reps += 1
	side = JukeAI.beat_side(rusher, rate, 1)
	key = KEY_D if side == LinePlay.Side.RIGHT else KEY_A
	grab(true)
	return rusher.engaged_with == blocker.id and is_zero_approx(rusher.leverage) \
		and world.block_mode() == LinePlay.Mode.ANCHOR

static func grab(held: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = held
	Input.parse_input_event(event)
	Input.flush_buffered_events()
