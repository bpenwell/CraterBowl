extends RefCounted
## Draw the existing aim meshes from a velocity in sim space.

const Passing := preload("res://src/sim/passing.gd")

static func draw(reticle: MeshInstance3D, dots: Array, from: Vector3, velocity: Vector3, gravity: float, spot: Vector2) -> void:
	reticle.position = Vector3(spot.x, 0.05, -spot.y)
	var flight_time := Passing.time_to_height(velocity, from.z, 0.0, gravity)
	for i in dots.size():
		var t := flight_time * float(i + 1) / dots.size()
		var p := from + velocity * t + Vector3(0.0, 0.0, -0.5 * gravity * t * t)
		dots[i].position = Vector3(p.x, p.z, -p.y)
		dots[i].visible = true
