extends RefCounted
## #319: VISUAL_FREEZE=1 makes two renders of a visual case the same pixels. scripts/visual_test.sh
## sets it; tests/visual/harness.gd calls apply() before the case builds anything. Presentation
## only, and without the variable nothing here runs, so the game looks exactly as it does.
##   - seed(): randf()/randi() and the engine's Math::rand repeat run to run: the athletes' idle
##     phase (player.gd), camera shake, CPUParticles3D seeds (tackle dust, fireworks, confetti),
##     the coin toss, lobby codes, test ports.
##   - shader TIME stays under 0.1 ms: the GL renderer re-reads time_rollover_secs every frame and
##     wraps TIME at it (crowd, ribbon boards, ring, line marker, LOS barrier).
##   - wall-clock and drifting backgrounds read `on`: menu music (playback position), the crowd bed
##     (#875, which also can't leak at exit then), the button sounds (#893), the home lobby's camera drift and beam pulse.
static var on := OS.get_environment("VISUAL_FREEZE") == "1"

static func apply() -> void:
	if not on:
		return
	seed(319)
	ProjectSettings.set_setting("rendering/limits/time/time_rollover_secs", 0.0001)
