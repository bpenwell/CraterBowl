# Sourced by the harness scripts (#301): TICK_RATE is the sim tick rate, read from project.godot's
# physics_ticks_per_second (the `template` feature override since #532, else the plain key; tests/test_tick.gd
# keeps it equal to Tick.RATE in src/sim/tick.gd).
# Godot runs with --fixed-fps "$TICK_RATE" so one frame is one sim tick, whatever the rate.
# Run from the repo root (every caller cds there first).
TICK_RATE="$(tr -d '\r' < project.godot | sed -nE 's/^common\/physics_ticks_per_second(\.template)?=//p' | head -n 1)"
: "${TICK_RATE:?project.godot sets no physics/common/physics_ticks_per_second}"
