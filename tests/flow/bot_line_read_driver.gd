extends RefCounted
## #840: the local rusher (a DL) faces a Normal bot center in pass pro, 1.8 yd apart. He has
## dipped (held Low) into his last AI_READ_MEMORY blocks, so the center weighs HIGH over the dip,
## and the center's rep is set to the first one whose hashed pick is HIGH. A real dip from the
## keyboard then loses the read: WIN for the bot. Game flow and the renderer share this setup.

const Tick := preload("res://src/sim/tick.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const ReadAI := preload("res://src/sim/ai_line_reads.gd")
const T := preload("res://src/sim/tuning.gd")

var blocker
var rusher
var reads: Array = []   # outcome of every contact read from here on

func setup(game) -> bool:
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.configure(5)
	game.ai.set_difficulty("normal")
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	var world = game.world
	blocker = world.find_role(0, game.Athlete.Role.C)
	rusher = world.find_role(1, game.Athlete.Role.DL)
	if not game.roster.claim(game.LOCAL_PLAYER, game.roster.slot_of_athlete(rusher.id)) or not world.snap():
		return false
	game.my_id = rusher.id
	game.set_controlled(rusher.id)
	game.cam_yaw = game._camera_target_yaw()
	for frame in 30:
		world.step({}, Tick.DT)
	for athlete in world.athletes:
		if athlete != blocker and athlete != rusher:
			athlete.position.y = 30.0 if athlete.team == 0 else 50.0
	blocker.reset_state()
	rusher.reset_state()
	var center: float = world.field.width * 0.5
	blocker.position = Vector2(center, 39.6)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(center, 41.4)
	rusher.facing = Vector2.UP
	for i in T.AI_READ_MEMORY:
		ReadAI.remember(rusher, LinePlay.Height.LOW, LinePlay.Side.MIDDLE)
	blocker.read_reps = 0
	while ReadAI.choose(blocker, rusher, true, LinePlay.Mode.ANCHOR, [LinePlay.Height.MID, LinePlay.Side.MIDDLE],
			game.ai.profiles[0])[0] != LinePlay.Height.HIGH:
		blocker.read_reps += 1
	world.event.connect(func(n, d):
		if n == "read":
			reads.append(d["outcome"]))
	return world.block_mode() == LinePlay.Mode.ANCHOR and rusher.engaged_with < 0
