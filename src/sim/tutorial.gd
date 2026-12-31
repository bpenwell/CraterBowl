extends "res://src/sim/drills.gd"
## Guided tutorial (#24): five steps in order, move and sprint → catch → throw → tackle → block.
## Practice kind "tutorial" (the menu's first-launch offer, Training → Tutorial, `-- --practice=tutorial`).
##
## Each step is its own small world. build() reads the step from the kind ("tutorial" is step 0,
## "tutorial:N" step N), and a won step sets `portal` to the next one, so main rebuilds the field for
## it the way a training-ground portal does. A step waits until the player has done it once through
## the real controls; a miss (any whistle first, or STEP_TIME without a result) resets the rep.
## The prompts are sim text, so they name inputs as {sprint}, {throw}, {move}, {grab}...; the HUD fills
## in the player's bound key or pad input (Controls.fill).

const STEPS := ["move", "catch", "throw", "tackle", "block"]
const NAMES := {"move": "MOVE AND SPRINT", "catch": "CATCH", "throw": "THROW", "tackle": "TACKLE", "block": "BLOCK"}
const SPRINT_YARDS := 10.0       # move: yards to cover while actually sprinting
const CATCH_SPOT := Vector2(0.0, 14.0)   # catch: the ring, off (centre x, LOS)
const CATCHER_X := -8.0          # catch: you line up this far left of centre
const THROW_NEAR := 10.0         # catch: the passer lobs it to the ring once you're this close
const RUN_PACE := 0.7            # tackle: the runner jogs straight downfield
const RUNNER_X := 4.0            # tackle: his lane, right of centre
const STEP_TIME := 8.0           # a live rep with no result is a miss
const STEP_PAUSE := 1.5          # a won step's banner, then the next step
## [banner, coaching] when a rep misses.
const MISSES := {"move": ["DEAD BALL", "STAY IN BOUNDS AND KEEP SPRINTING"], "catch": ["NO CATCH", "GET UNDER THE BALL IN THE RING"],
	"throw": ["INCOMPLETE", "THROW IT FURTHER, RIGHT AT HIM"], "tackle": ["HE GOT AWAY", "GET IN FRONT OF HIM, THEN DIVE"],
	"block": ["SACKED", "HOLD GRAB AND MEET HIM HEAD-ON"]}
const WINS := {"move": "NICE RUN", "catch": "NICE CATCH", "throw": "COMPLETE", "tackle": "TACKLE", "block": "GREAT BLOCK"}

var step := 0
var done := false                # the last step is won: the tutorial is over
var won := false                 # this step is won (the next one loads after STEP_PAUSE)
var sprinted := 0.0              # move: yards sprinted this rep
var target := Vector2.INF        # catch: where the lob comes down (training_art draws the ring)
var _thrown := false

func step_name() -> String:
	return STEPS[step]

func build(world, k: String) -> int:
	kind = "tutorial"
	step = clampi(k.trim_prefix("tutorial:").to_int(), 0, STEPS.size() - 1)
	var cx: float = world.field.width / 2.0
	match step_name():
		"move":
			me = world.add_two_way(0, R.RB, cx, R.S, cx).id
		"catch":
			me = world.add_two_way(0, R.WR, cx + CATCHER_X, R.CB, cx + CATCHER_X).id
			# ponytail: the passer is an RB, so the bot QB read (PassingAI) never throws before we do.
			_qb = world.add_two_way(0, R.RB, cx, R.S, cx).id
			target = Vector2(cx, LOS) + CATCH_SPOT
		"throw":
			me = world.add_two_way(0, R.QB, cx, R.LB, cx).id
			_carrier = world.add_two_way(0, R.WR, cx, R.CB, cx).id   # your receiver, straight ahead on a go route
		"tackle":
			_carrier = world.add_two_way(0, R.RB, cx, R.S, cx).id
			me = world.add_two_way(1, R.QB, cx, R.LB, cx).id
		"block":
			me = world.add_two_way(0, R.C, cx, R.DL, cx).id
			_qb = world.add_two_way(0, R.QB, cx, R.LB, cx).id
			_rushers = [world.add_two_way(1, R.OL, cx, R.DL, cx).id]   # head-up: a straight rush reads MIDDLE, so a Grab ties him up
	_banner("STEP %d OF %d" % [step + 1, STEPS.size()], NAMES[step_name()], "up")
	return me

func start_rep(world) -> void:
	rep_over = false
	_pause = 0.0
	_thrown = false
	sprinted = 0.0
	var cx: float = world.field.width / 2.0
	world.setup_formation(LOS)
	match step_name():
		"move":
			world.start_live_with(me)
		"catch":
			world.start_live_with(_qb)
		"throw", "block":
			world.call_play("Curls")   # presnap: you snap it ({snap})
			if _carrier >= 0:
				world.route_of = {_carrier: "GO"}
		"tackle":
			world.get_athlete(_carrier).position = Vector2(cx + RUNNER_X, LOS - 2.0)
			world.get_athlete(me).position = Vector2(cx, LOS + 10.0)
			world.start_live_with(_carrier)

## The bots are scripted so every step plays the same way: the passer and the QB stand, the runner
## jogs a straight lane, the rusher runs straight at the QB.
func override_inputs(world, inputs: Dictionary) -> void:
	match step_name():
		"catch":
			inputs[_qb] = {"dir": Vector2.ZERO, "sprint": false}
		"tackle":
			inputs[_carrier] = {"dir": Vector2(0.0, RUN_PACE), "sprint": false}
			world.get_athlete(_carrier).move_charge = 0.0   # ponytail: bot Moves spin or dash only on a charge; a first tackle shouldn't be juked
		"block":
			inputs[_qb] = {"dir": Vector2.ZERO, "sprint": false}
			if world.phase == world.Phase.LIVE:
				var r = world.get_athlete(_rushers[0])
				inputs[r.id] = {"dir": (world.get_athlete(_qb).position - r.position).normalized(), "sprint": false}

func on_event(n: String, d: Dictionary) -> void:
	if won or rep_over or done:
		return
	match step_name():
		"catch":
			if n == "catch" and d.get("by", -1) == me: _win()
		"throw":
			if n == "catch" and d.get("by", -1) == _carrier: _win()
		"tackle":
			if n == "tackle" and d.get("by", -1) == me: _win()
		"block":
			if n == "block" and d.get("blocker", -1) == me: _win()

func _win() -> void:
	won = true
	_pause = 0.0
	successes += 1
	last_result = WINS[step_name()]
	_banner(last_result, "TUTORIAL COMPLETE" if step == STEPS.size() - 1 else "STEP %d OF %d DONE" % [step + 1, STEPS.size()], "good")

func _miss() -> void:
	rep_over = true
	reps += 1
	var m: Array = MISSES[step_name()]
	last_result = "%s · TRY AGAIN" % m[0]
	_banner(m[0], m[1], "miss")

## Returns true when the rep should reset (main then calls start_rep).
func tick(world, dt: float) -> bool:
	if done:
		return false
	if won:
		_pause += dt
		if _pause >= STEP_PAUSE:
			if step < STEPS.size() - 1:
				portal = "tutorial:%d" % (step + 1)
			else:
				done = true
				last_result = "TUTORIAL COMPLETE"
		return false
	if rep_over:
		_pause += dt
		return _pause >= REP_PAUSE
	var a = world.get_athlete(me)
	if world.phase == world.Phase.DEAD:
		_miss()   # whistled before you did it (a step's win comes in its event, before the whistle)
		return false
	if world.phase != world.Phase.LIVE:
		return false
	match step_name():
		"move":
			if a.last_sprinting:
				sprinted += a.velocity.length() * dt
				if sprinted >= SPRINT_YARDS:
					_win()
			return false   # no clock: take your time
		"catch":
			if not _thrown and a.position.distance_to(target) <= THROW_NEAR:
				_thrown = world.throw(_qb, target, 0.5, true)   # a lob: lands on the ring
			return false   # no clock: the lob waits for you, and a dropped one whistles
	if world.play_time >= STEP_TIME:
		_miss()
	return false

# --- text for the HUD / overlay ------------------------------------------------

func label() -> String:
	return "TUTORIAL  STEP %d / %d  %s" % [step + 1, STEPS.size(), NAMES[step_name()]]

func card() -> Array:
	if done:
		return ["TUTORIAL COMPLETE", "MOVE · CATCH · THROW · TACKLE · BLOCK: YOU'VE GOT THE BASICS\nBACKSPACE GOES TO THE TRAINING GROUND\nTHE PAUSE MENU TAKES YOU BACK TO PLAY A MATCH"]
	var t := "STEP %d OF %d · %s" % [step + 1, STEPS.size(), NAMES[step_name()]]
	match step_name():
		"move":
			return [t, "MOVE WITH {move}\nHOLD {sprint} WHILE YOU MOVE TO SPRINT\nSPRINT %d YARDS" % int(SPRINT_YARDS)]
		"catch":
			return [t, "RUN TO THE RING WITH {move}\nTHE PASSER THROWS WHEN YOU GET CLOSE\nSTAND UNDER THE BALL AND IT'S YOURS · {snap} JUMPS"]
		"throw":
			return [t, "{snap} SNAPS THE BALL\nAIM WITH {aim}: LOOK HIGHER TO THROW FURTHER\nHOLD {throw} TO CHARGE, LET GO TO THROW TO YOUR RECEIVER"]
		"tackle":
			return [t, "STOP THE RUNNER\nGET IN FRONT OF HIM WITH {move}\nWHEN YOU'RE CLOSE, {tackle} DIVES TO TACKLE"]
	return [t, "YOU'RE THE CENTER · {snap} SNAPS THE BALL\nHOLD {grab} AND MEET THE RUSHER HEAD-ON\nKEEP HIM OFF YOUR QB"]

func status(world) -> String:
	if won or rep_over or done:
		return last_result
	match step_name():
		"move":
			return "SPRINTED %d / %d YD" % [int(sprinted), int(SPRINT_YARDS)]
		"catch":
			return "BALL'S UP · GET UNDER IT" if _thrown else "GET TO THE RING"
		"throw":
			return "{snap} TO SNAP" if world.phase == world.Phase.PRESNAP else "HOLD {throw}, LET GO TO THROW"
		"tackle":
			return "CLOSE IN, THEN {tackle} TO DIVE"
	return "{snap} TO SNAP" if world.phase == world.Phase.PRESNAP else "HOLD {grab} · MEET HIM"
