extends "res://tests/test_case.gd"
## #164: SnapshotRate sends 30 Hz in LIVE, 15 Hz in PRESNAP/DEAD, and always on a phase change.

const World := preload("res://src/sim/world.gd")
const SnapshotRate := preload("res://src/net/snapshot_rate.gd")
const PRESNAP := World.Phase.PRESNAP
const LIVE := World.Phase.LIVE
const DEAD := World.Phase.DEAD

func test_rates_per_phase() -> void:
	var rate := SnapshotRate.new()
	var sent := []
	for t in range(0, 12):
		if rate.due(t, PRESNAP):
			sent.append(t)
	assert_eq(sent, [0, 4, 8], "15 Hz pre-snap")
	sent = []
	for t in range(12, 20):
		if rate.due(t, LIVE):
			sent.append(t)
	assert_eq(sent, [12, 14, 16, 18], "30 Hz live (12 is also the snap)")

## A tackle (LIVE -> DEAD) on a tick the 15 Hz slot skips still goes out on that tick.
func test_phase_change_on_a_non_due_tick_sends() -> void:
	var rate := SnapshotRate.new()
	assert_true(rate.due(4, LIVE), "first live tick")
	assert_true(rate.due(5, DEAD), "live -> dead on tick 5 (not a 15 Hz slot) sends")
	assert_true(not rate.due(6, DEAD), "then dead waits for its slot")
	assert_true(not rate.due(7, DEAD), "... still waiting")
	assert_true(rate.due(8, DEAD), "15 Hz slot")
	assert_true(rate.due(9, PRESNAP), "dead -> presnap on an odd tick sends")
	assert_true(rate.due(11, LIVE), "presnap -> live (the snap) on an odd tick sends")
