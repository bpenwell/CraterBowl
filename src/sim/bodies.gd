extends RefCounted
## Body collisions (#458). Every athlete is a circle of BODY_RADIUS; overlaps push both apart
## equally, BODY_PASSES times a tick, so a crowd (a scrum on a loose ball, a line of engaged
## blockers) settles instead of each pair's fix pushing into the next. In live play a runner and
## a body on the turf pass through each other: that contact is a trip (World._check_trips).
## After the whistle everyone collides, and the frozen ball holder keeps his spot.
## Pure: World.step() calls resolve() every tick.

const T := preload("res://src/sim/tuning.gd")

## Push overlapping bodies apart. Returns how far opponents' bodies moved the ball carrier this
## tick toward his own goal (+ = driven back), for forward progress.
static func resolve(w) -> float:
	var min_d := T.BODY_RADIUS * 2.0
	var pushed := 0.0
	var c = w.carrier()
	var live: bool = w.phase == w.Phase.LIVE
	var frozen: int = w.ball.holder_id if w.phase == w.Phase.DEAD else -1
	var athletes: Array = w.athletes
	for _pass in T.BODY_PASSES:
		for i in athletes.size():
			var a = athletes[i]
			for j in range(i + 1, athletes.size()):
				var o = athletes[j]
				if live and a.is_grounded() != o.is_grounded():
					continue
				var delta: Vector2 = o.position - a.position
				var d := delta.length()
				if d < min_d:
					var n := delta / d if d > 0.0001 else Vector2(1, 0)
					var wa := 0.0 if a.id == frozen else (1.0 if o.id == frozen else 0.5)   # a's share of the push
					var push := min_d - d
					a.position -= n * push * wa
					o.position += n * push * (1.0 - wa)
					if c and a.team != o.team and (a == c or o == c):
						var moved: float = (-n.y * wa if a == c else n.y * (1.0 - wa)) * push
						pushed -= moved * w.attack_sign(c.team)
	return pushed
