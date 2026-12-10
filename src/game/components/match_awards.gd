extends "res://src/game/component.gd"
## Final-whistle records (out of main.gd, #704): the persistent leaderboard, the ranked Elo update
## (keyed by install id, #102) and XP + achievements on each machine's own profile. The host (or
## offline) records at "final" and broadcasts "ranked" / "awards"; a client applies what it gets.
## final_text() is the FINAL HUD's tail; main.match_overview() reads the four lines.

const Leaderboard := preload("res://src/sim/leaderboard.gd")
const Ranked := preload("res://src/sim/ranked.gd")
const Cosmetics := preload("res://src/sim/cosmetics.gd")
const Achievements := preload("res://src/sim/achievements.gd")

var my_ranks := ""
var ranked_line := ""
var xp_line := ""
var achievement_line := ""

func on_match_event(n: String, _d: Dictionary) -> void:
	if n != "final" or ctx.is_client() or ctx.in_drill():
		return
	my_ranks = _record_leaderboard()
	var ratings := {}
	if ctx.ranked:
		var r := _record_ranked()
		var rk := Ranked.new()
		rk.load_file(ctx.ranked_path)
		ctx.profile.season_rewards = rk.rewards.get(ranked_key(ctx.local_player, ctx.my_id), [])
		ratings = r["ratings"]
		ranked_line = _ranked_text(r)
		print("RANKED: %s" % str(r))
		if ctx.is_server():
			ctx.net.broadcast_event("ranked", r)
	var awards := _match_awards(ratings)
	_apply_award(awards["xp"], awards["ctx"])
	if ctx.is_server():
		ctx.net.broadcast_event("awards", awards)

func on_world_event(n: String, d: Dictionary) -> void:
	if n == "ranked":
		ranked_line = _ranked_text(d)
		ctx.persist_install_id()
	if n == "awards" and d.get("xp") is Dictionary:
		_apply_award(d["xp"], d.get("ctx", {}) if d.get("ctx") is Dictionary else {})

## The FINAL HUD's lines after the summary: ranks, rating, XP, achievements (each only when set).
func final_text() -> String:
	var out := ""
	if my_ranks != "":
		out += "\nYOUR RANKS: " + my_ranks
	for l in [ranked_line, xp_line, achievement_line]:
		if l != "":
			out += "\n" + l
	return out

## Host/offline: fold this match into the persistent leaderboard; return your ranks.
func _record_leaderboard() -> String:
	var lb := Leaderboard.new()
	lb.load_file(ctx.leaderboard_path)
	lb.record_match(ctx.stats.to_dict(), ctx.ranked)
	lb.save(ctx.leaderboard_path)
	var me: String = ctx.owner_name(ctx.my_id)
	var ranks := []
	for k in ctx.stats.lines:
		if k.get_slice("|", 0) == me:
			var pos: String = k.get_slice("|", 1)
			ranks.append("%s #%d" % [pos, lb.rank_of(me, pos)])
	return ", ".join(ranks)

## Ranked record key for player `owner` (seated on athlete `aid`): their install id, or, for a peer that
## never sent one (older build), their display name as before #102.
func ranked_key(owner: int, aid: int) -> String:
	if owner == ctx.local_player:
		return Ranked.id_key(ctx.install_id())
	if ctx.peer_installs.has(owner):
		return Ranked.id_key(ctx.peer_installs[owner])
	return ctx.owner_name(aid)

## Host: Elo update for every human by final team. Returns {"deltas", "labels", "ratings"}, each keyed by
## athlete id: every machine finds its own line by my_id, and nobody's install id leaves the host.
func _record_ranked() -> Dictionary:
	var rk := Ranked.new()
	rk.load_file(ctx.ranked_path)
	rk.ensure_season(Ranked.season_id(Time.get_unix_time_from_system()))
	var teams := [[], []]
	var names := {}
	var key_of := {}   # athlete id -> record key
	for s in ctx.roster.slots:
		if s["owner"] >= 0:
			var key := ranked_key(s["owner"], s["athlete_id"])
			var nm: String = ctx.owner_name(s["athlete_id"])
			rk.claim(key, nm)
			key_of[s["athlete_id"]] = key
			names[key] = nm
			if not teams[s["team"]].has(key):
				teams[s["team"]].append(key)
	var w: int = ctx.series.winner()
	var deltas := rk.record_match(teams[0], teams[1], 0.5 if w < 0 else (1.0 if w == 0 else 0.0), names)
	rk.save(ctx.ranked_path)
	ctx.persist_install_id()
	var out := {"deltas": {}, "labels": {}, "ratings": {}}
	for aid in key_of:
		if deltas.has(key_of[aid]):
			out["deltas"][aid] = deltas[key_of[aid]]
			out["labels"][aid] = rk.label(key_of[aid])
			out["ratings"][aid] = rk.rating(key_of[aid])
	return out

func _ranked_text(r: Dictionary) -> String:
	var deltas = r.get("deltas", {})
	var labels = r.get("labels", {})
	var my_id: int = ctx.my_id
	if not (deltas is Dictionary and labels is Dictionary and deltas.has(my_id) and labels.has(my_id)):
		return ""
	return "RATING %s (%+d)" % [str(labels[my_id]), int(round(float(deltas[my_id])))]

## XP and achievement context per human, addressed to their athlete at final.
func _match_awards(ratings: Dictionary) -> Dictionary:
	var xp := {}
	var context := {}
	var roster = ctx.roster
	var recipients: Array = roster.humans() if not roster.slots.is_empty() else [ctx.my_id]
	var winner: int = ctx.series.winner()
	for aid in recipients:
		var team: int = ctx.world.get_athlete(aid).team
		var line: Dictionary = ctx.stats.award_stats.get(ctx.player_on_athlete(aid), {})
		var won := winner == team
		xp[aid] = Cosmetics.award_xp(line, won)
		context[aid] = {"line": line, "won": won, "deficit": ctx.series.max_deficit[team],
			"rating": ratings.get(aid, 0.0), "mode": ctx.match_mode}
	return {"xp": xp, "ctx": context}

## Every machine credits only its own player's local profile (XP + achievements), keyed by athlete id.
func _apply_award(xp: Dictionary, contexts: Dictionary = {}) -> void:
	var my_id: int = ctx.my_id
	var amount = xp.get(my_id)
	if not (amount is int and amount >= 0 and amount <= Cosmetics.MAX_MATCH_XP):
		return
	var context = contexts.get(my_id)
	if contexts.has(my_id) and not Achievements.valid_match_context(context):
		return
	var profile = ctx.profile
	var total: int = amount
	profile.games += 1
	var unlocked := []
	if context is Dictionary:
		var c: Dictionary = context.duplicate()
		c["games"] = profile.games
		for a in Achievements.evaluate(c, profile.achievements):
			profile.achievements.append(a["id"])
			unlocked.append(a["name"])
			total += int(a["xp"])
	var gained: int = profile.add_xp(total)
	profile.save(ctx.profile_path)
	xp_line = "XP +%d (Level %d%s)" % [total, profile.level(), " - LEVEL UP!" if gained > 0 else ""]
	achievement_line = ("ACHIEVEMENTS: " + ", ".join(unlocked)) if not unlocked.is_empty() else ""
