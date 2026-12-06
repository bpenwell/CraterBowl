extends "res://tests/test_case.gd"

## #494: the matchmaker's `queued ok=false` reply must take the player back to the menu with
## "The matchmaker couldn't queue you" instead of SEARCHING... forever. The flow needs a
## running scene tree (menu -> main -> in-process matchmaker), so it runs headless as a child:
## tests/queue_rejected_flow.gd. `--quit-after` bounds the child if it hangs searching.
func test_rejected_queue_returns_to_the_menu_with_a_reason() -> void:
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--fixed-fps", str(Tick.RATE), "--quit-after", str(Tick.RATE * 20), "-s", "res://tests/queue_rejected_flow.gd"], out, true)
	var log: String = "".join(out)
	assert_true(code == 0 and log.contains("QUEUE REJECTED FLOW PASS"), "queue_rejected_flow.gd passes (exit %d): %s" % [code, _lines(log)])

func _lines(log: String) -> String:
	return " | ".join(Array(log.split("\n")).filter(func(l): return l.contains("QUEUE") or l.contains("ERROR")))
