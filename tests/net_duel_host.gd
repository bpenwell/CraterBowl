extends SceneTree
## #698 net test, host side (scripts/net_test.sh, with tests/net_duel_client.gd): host a 1v1
## Catching lobby (-- --host --mode=duel --start-when-ready) and leave our own catcher idle, so
## the joiner's rival takes the throws. Once the joiner has a catch, jump the race to 0-14, so
## its next catch wins: the host's result card must say RIVAL WINS, with REMATCH for the host.
## #735: then the joiner presses its own REMATCH; its request must restart the race here, card
## cleared, score back to 0–0, both seats kept.
## Prints "NET DUEL HOST PASS" (net_test.sh greps it); the host is killed afterwards.

var main
var jumped := false
var won_at := -1
var ok := false   # the result card checks passed
var done := false
var f := 0

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)

func _physics_process(_dt: float) -> bool:
	f += 1
	if done or not main.is_server() or main.in_lobby():
		return false
	var d = main.drill
	if d == null or d.kind != "duel":
		print("NET DUEL HOST FAIL: the lobby started %s, not 1v1 Catching" % main.match_mode)
		done = true
		return false
	if not jumped and d.score[1] >= 1:
		jumped = true
		print("NET DUEL host: the joiner caught one (%s); jumping the race to 0-%d" % [d.label(), d.WIN - 1])
		d.score = [0, d.WIN - 1]
	var card = main.find_child("DuelResult", false, false)
	if won_at >= 0:
		if d.winner < 0 and not card.panel.visible:   # the joiner's REMATCH reached us
			done = true
			var again: bool = d.score == [0, 0] and main.my_id == d.me and main.net.peer_athlete.values().has(d.rival)
			print("NET DUEL host: the joiner's rematch restarted the race (%s), seats kept %s" % [d.label(), again])
			print("NET DUEL HOST " + ("PASS" if ok and again else "FAIL"))
		return false
	if d.winner >= 0 and card.panel.visible:
		won_at = f
		ok = jumped and d.winner == 1 and d.score == [0, d.WIN] and card.headline.text == "RIVAL WINS" \
			and card.rematch.visible and not card.training.visible and main.my_id == d.me
		print("NET DUEL host result: %s, %s; REMATCH %s, TRAINING GROUND %s" % [card.headline.text, d.label(),
			card.rematch.visible, card.training.visible])
	return false
