extends "res://src/game/component.gd"
## Live lines use the current drive. Replay uses only the field position saved with the play, and
## before its snap the recorded scorebug's line of scrimmage and line to gain (#570).

const Column := preload("res://src/sim/replay_scoreboard.gd").Column

var _was_replaying := false

func _ready() -> void:
	on_render()

func on_render() -> void:
	if ctx.replay_active:
		return
	var downs = ctx.series.downs
	ctx.los_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -downs.los)
	ctx.los_marker.show()
	ctx.fd_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -downs.first_down_y)
	ctx.fd_marker.visible = not downs.is_goal_to_go()

func on_frame(_delta: float) -> void:
	if ctx.replay_active:
		var row := presnap_row(ctx.replay)
		var los: float = row[Column.LOS] if not row.is_empty() else recorded_los(ctx.replay)
		ctx.los_marker.visible = is_finite(los)
		if ctx.los_marker.visible:
			ctx.los_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -los)
		ctx.fd_marker.visible = not row.is_empty() and row[Column.FIRST_DOWN] < row[Column.GOAL]   # not goal to go, as live
		if ctx.fd_marker.visible:
			ctx.fd_marker.position = Vector3(ctx.field.width * 0.5, 0.03, -row[Column.FIRST_DOWN])
	elif _was_replaying:
		on_render()
	_was_replaying = ctx.replay_active

## The recorded scorebug row (replay_scoreboard.gd) of a pre-snap frame on a Classic scrimmage down:
## the lines the live field drew then. Empty otherwise, or for a file without a scorebug (before v9).
static func presnap_row(replay) -> PackedFloat64Array:
	var row: PackedFloat64Array = replay.scoreboard.at(replay.time) if replay.phase() == 0 else PackedFloat64Array()
	return row if not row.is_empty() and row[Column.DOWN] > 0 else PackedFloat64Array()

## The recorded pre-snap line of scrimmage (presnap_row), or INF.
static func presnap_los(replay) -> float:
	var row := presnap_row(replay)
	return row[Column.LOS] if not row.is_empty() else INF

static func recorded_los(replay) -> float:
	if replay.plays.is_empty() or replay.frames.is_empty():
		return INF
	var play: Dictionary = replay.plays[replay.current_play()]
	if replay.time < play.get("start", INF) or replay.time > play.get("end", -INF):
		return INF
	var los = play.get("los", INF)
	return float(los) if los is float or los is int else INF
