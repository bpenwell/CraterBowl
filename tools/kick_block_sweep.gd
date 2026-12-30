extends SceneTree
## Dev tool (#914): bot rushers against bot punts, field goals and PATs, the sweep the issue measured.
## godot --headless --path . -s res://tools/kick_block_sweep.gd [-- --size=7 --level=normal --games=12 --kick_block=0.5]
## Sweep 1: 4th down from every LOS 12..goal-11 (12..89 in 7v7), at 4th & 3 and 4th & 8 (one kick each, run until dead).
## Sweep 2: `--games` all-bot games with 75 s quarters (start_match(seed), seeds 0..games-1).
## --kick_block overrides both teams' share of kicks a rusher goes for the block (ai_kick_rush.gd).
## Prints kicks and blocks by kind, kick-play outcomes (`OUTCOMES`) and the game scores.
const Tick := preload("res://src/sim/tick.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const OUTCOMES := ["fair_catch", "touchback", "kick_catch", "kick_out_of_bounds", "kick_downed", "tackle", "touchdown"]

var size := 7
var level := "normal"
var knobs := {}
var tally := {}      # kind -> [kicks, blocks]
var outcomes := {}   # event -> count, on punt / field goal plays after the kick
var scores := []

func _initialize() -> void:
	var games := 12
	for a in OS.get_cmdline_user_args():
		var v: String = a.split("=")[-1]
		if a.begins_with("--size="): size = int(v)
		if a.begins_with("--level="): level = v
		if a.begins_with("--games="): games = int(v)
		if a.begins_with("--kick_block="): knobs["kick_block"] = float(v)
	for los in range(12, int(_match().goal()) - 10):
		for dist in [3.0, 8.0]:
			var m := _match()
			m.start(0, float(los))
			m.downs.down = 4
			m.downs.first_down_y = minf(float(los) + dist, m.goal())
			m._setup_formation()
			_run(m, 900.0, true)
	for s in games:
		var m := _match()
		m.clock.quarter_length = 75.0
		m.start_match(s, false)
		_run(m, 600.0, false)
		scores.append(m.score)
	var total := [0, 0]
	for k in tally:
		total[0] += tally[k][0]
		total[1] += tally[k][1]
	print("OUTCOMES ", outcomes, " scores ", scores)
	print("KICKS size=%d level=%s %s total kicks=%d blocks=%d (%.1f%%)" % [size, level, tally, total[0], total[1], 100.0 * total[1] / maxf(1, total[0])])
	quit()

func _match() -> Match:
	var w := World.new()
	Roster.new().build(w, size)
	return Match.new(w)

## One play (`one_play`) or a whole game: bots on both sides, counting non-kickoff kicks and blocks.
func _run(m: Match, seconds: float, one_play: bool) -> void:
	var w := m.world
	var ai := AI.new()
	ai.set_difficulty(level)
	for t in 2:
		ai.profiles[t] = ai.profiles[t].merged(knobs, true)
	var kind := [""]
	w.event.connect(func(n, d):
		if n == "kick" and d["kind"] != "kickoff":
			kind[0] = "pat" if m.state == Match.State.TRY else d["kind"]
			tally[kind[0]] = tally.get(kind[0], [0, 0])
			tally[kind[0]][0] += 1
		elif n == "kick_blocked":
			tally[kind[0]][1] += 1
		elif n == "field_goal":
			outcomes["fg_good" if d["good"] else "fg_miss"] = outcomes.get("fg_good" if d["good"] else "fg_miss", 0) + 1
		elif n == "whistle" and w.kick_play == "punt" and w.kicked:
			outcomes["punt_net_yd"] = outcomes.get("punt_net_yd", 0.0) + snappedf(d["spot"].y - w.los_y, 0.1)
		elif n in OUTCOMES and w.kick_play == "punt" and (w.kicked or n == "tackle"):
			var key: String = n if w.kicked else "punter_tackled"
			outcomes[key] = outcomes.get(key, 0) + 1)
	var dead_t := 0.0
	for i in int(seconds * Tick.HZ):
		m.tick(Tick.DT)
		ai.presnap_tick(w, [], Tick.DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), Tick.DT)
		if w.phase == World.Phase.DEAD:
			if one_play:
				return
			dead_t += Tick.DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
				if m.is_final():
					return
