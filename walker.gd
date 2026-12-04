extends RefCounted
## Moves everyone who walks around town (AI residents and townsfolk) along their paths.
## A walker is a Dictionary with at least: id, node (Node3D), path (Array of Vector3), walk (bool).
## Everyone who walks is registered here, so movement can take the other walkers into account.

var walkers = []

func register(a):
	walkers.append(a)

func unregister(a):
	walkers.erase(a)

## Advances one walker toward a.path[0] at the given speed (metres per second).
## Returns true on the frame the walker reaches the last point of its path; a.walk is false from then on.
func step(a, dt, speed) -> bool:
	var target = a.path[0]
	var direction = target-a.node.position
	if direction.length()>0.03:
		a.node.rotation.y = atan2(direction.x,direction.z)
	a.node.position = a.node.position.move_toward(target,dt*speed)
	if a.node.position.distance_to(target)<0.02:
		a.path.pop_front()
		if a.path.is_empty():
			a.walk = false
			return true
	return false
