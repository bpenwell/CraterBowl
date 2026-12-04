extends RefCounted
## #190: the bots' 2-point chart. Pure and deterministic: (the scoring team's margin after
## the touchdown, seconds left on the quarter clock, quarter) -> 1 (kick the PAT) or 2 (go
## for two). A bot offense applies it on the try's presnap (Match.huddle -> choose_try);
## humans choose with 1 / 2 as before. Host-only: clients get the call through the synced
## try_points, so it needs no Protocol.VERSION bump. Feature doc: docs/features/kicking.md.

## Margins that go for two late. Down 2 ties, down 5 leaves a field goal to tie, down 10
## leaves a touchdown and two to tie; up 1, 4 or 5 grows the lead to 3, 6 or 7.
const GO_FOR_TWO := [-10, -5, -2, 1, 4, 5]
const LATE_QUARTER := 4        # the last regulation quarter (overtime is sudden death, no try)
const LATE_SECONDS := 150.0    # "late" = this much or less on its clock (all of a default quarter)

static func points(diff: int, time_left: float, quarter: int) -> int:
	return 2 if quarter == LATE_QUARTER and time_left <= LATE_SECONDS and diff in GO_FOR_TWO else 1
