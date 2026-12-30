extends SceneTree
## Dev tool: simulate an all-bot game and print outcome stats.
## godot --headless --path . -s res://tools/bot_stats.gd [-- --minutes=4 --size=7 --level=hard --jam=0.7 --release=0.75 --reach=0]
## --jam / --release override both teams' press knobs (#35, src/sim/press.gd) after --level.
## --reach=0 turns off bot reach on contested passes (#823); RAW `reached` counts passes with a reach.
## RAW `pressures` (#939): sacks plus throws with a free defender inside AI_QB_PRESSURE of the passer.
const Tick := preload("res://src/sim/tick.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const T := preload("res://src/sim/tuning.gd")
func _initialize() -> void:
	var minutes := 4.0
	var size := 7
	var ai := AI.new()
	var knobs := {}
	for a in OS.get_cmdline_user_args():
		var v: String = a.split("=")[-1]
		if a.begins_with("--minutes="): minutes = float(v)
		if a.begins_with("--size="): size = int(v)
		if a.begins_with("--level="): ai.set_difficulty(v)
		if a.begins_with("--reach="): ai.reach_enabled = v != "0"
		if a.begins_with("--jam=") or a.begins_with("--release="): knobs[a.trim_prefix("--").split("=")[0]] = float(v)
	for t in 2:
		ai.profiles[t] = ai.profiles[t].merged(knobs, true)
	var w := World.new(); Roster.new().build(w, size)
	var m := Match.new(w); m.start(1 if OS.get_cmdline_user_args().has("--flip") else 0, 25.0)
	var ev := {}
	var gains := []
	var los0 := [25.0]
	w.event.connect(func(n, d):
		ev[n] = ev.get(n, 0) + 1
		if n == "throw" and w.athletes.any(func(x): return x.team != w.offense_team and x.can_act() and x.engaged_with < 0 \
				and x.position.distance_to(w.get_athlete(d["by"]).position) <= T.AI_QB_PRESSURE): ev["pressured"] = ev.get("pressured", 0) + 1
		if n == "jam": ev["jam_" + d["outcome"]] = ev.get("jam_" + d["outcome"], 0) + 1
		if n == "read": ev["read_" + LinePlay.LABELS[d["outcome"]]] = ev.get("read_" + LinePlay.LABELS[d["outcome"]], 0) + 1
		if n == "tackle" and w.get_athlete(d["carrier"]).role == Athlete.Role.QB and w.get_athlete(d["carrier"]).team == w.offense_team \
				and not w.forward_pass_thrown and not w.kicked and d["spot"].y < los0[0]: ev["sack"] = ev.get("sack", 0) + 1   # as Stats counts one
		if n == "tackle" or n == "out_of_bounds": gains.append(snappedf(d["spot"].y - los0[0], 0.1)))
	var dead_t := 0.0
	var reached := {}   # throw count -> true: passes on which someone reached
	for i in int(minutes * 60 * Tick.RATE):
		m.tick(Tick.DT); ai.presnap_tick(w, [], Tick.DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), Tick.DT)
		if w.athletes.any(func(x): return x.reaching): reached[ev.get("throw", 0)] = true
		if w.phase == World.Phase.DEAD:
			dead_t += Tick.DT
			if dead_t > 0.5: m.next_play(); dead_t = 0.0; los0[0] = w.los_y
	var throws: int = ev.get("throw", 0)
	print("events: ", ev)
	print("completion %%: %.0f" % (100.0 * ev.get("catch", 0) / maxf(1, throws)))
	print("gains: ", gains)
	print("yards/play: %.2f over %d plays" % [gains.reduce(func(a, g): return a + g, 0.0) / maxf(1, gains.size()), gains.size()])
	print("score: ", m.score)
	print("RAW throws=%d catch=%d int=%d plays=%d yards=%.1f points=%d jam=%d release=%d whiff=%d breakup=%d reached=%d blocks=%d sacks=%d pancakes=%d pressures=%d" % [throws, ev.get("catch", 0), ev.get("interception", 0), gains.size(),
		gains.reduce(func(a, g): return a + g, 0.0), m.score[0] + m.score[1], ev.get("jam_jam", 0), ev.get("jam_release", 0), ev.get("jam_whiff", 0),
		ev.get("breakup", 0), reached.size(), ev.get("block", 0), ev.get("sack", 0), ev.get("pancake", 0), ev.get("sack", 0) + ev.get("pressured", 0)])
	quit()
