extends RefCounted
## Moves everyone who walks around town (AI residents and townsfolk) along their paths.
## A walker is a Dictionary with at least: id, node (Node3D), path (Array of Vector3), walk (bool).
## Everyone who walks is registered here, so movement can take the other walkers into account.
## Walkers turn at a limited rate, ease in and out of their speed, round corners a little, keep a
## small distance from each other and never stand still on a point for good.

const TURN = 7.0      # fastest turn, radians per second
const ACCEL = 2.2     # metres per second gained per second
const BRAKE = 3.0     # metres per second lost per second
const ROUND = 0.35    # a corner counts as passed this close to it; the limited turn rate rounds it
const SPACE = 0.8     # walkers closer than this nudge each other aside
const GAP = 0.46      # the closest two walkers may stand
const SIDE = 0.3      # the furthest a walker leaves its path line to make room
const STUCK = 1.2     # seconds without progress before a walker ignores the others
const GIVE_UP = 5.0   # seconds without progress before a walker skips its point

var walkers = []

func register(a):
	walkers.append(a)

func unregister(a):
	walkers.erase(a)

## A steady, slightly different pace for each walker (0.93 to 1.08 of the speed they are given).
func gait(a) -> float:
	return 0.93+(absi(hash(a.id))%7)*0.025

## Turns a walker that is standing still toward a heading, smoothly. Returns true once it faces it.
func face(a, yaw, dt, rate=3.2) -> bool:
	var diff = wrapf(yaw-a.node.rotation.y,-PI,PI)
	a.node.rotation.y += clampf(diff,-rate*dt,rate*dt)
	return absf(diff)<0.02

func flat(v) -> Vector3:
	return Vector3(v.x,0,v.z)

## Advances one walker toward a.path[0] at the given speed (metres per second).
## Returns true on the frame the walker reaches the last point of its path; a.walk is false from then on.
func step(a, dt, speed) -> bool:
	if a.path.is_empty():
		a.walk = false
		a.vel = 0.0
		return true
	var node = a.node
	var pos = node.position
	var target = a.path[0]
	if a.get("seg_to")!=target:
		a.seg_to = target
		a.seg_from = pos
	var last = a.path.size()==1
	var left = flat(target-pos).length()
	var aim = target
	var to = flat(aim-pos)
	var dir = to.normalized() if to.length()>0.001 else Vector3.ZERO
	# Ease out of the last stretch; ease in from a standstill.
	var run = speed*gait(a)
	var rest = left
	if a.path.size()<4:
		for i in range(1,a.path.size()): rest += flat(a.path[i]-a.path[i-1]).length()
		run = minf(run,sqrt(2.0*BRAKE*rest)+0.12)
	var vel = move_toward(a.get("vel",0.0),run,(ACCEL if run>a.get("vel",0.0) else BRAKE*2.0)*dt)
	# Turn at a limited rate; a sharp turn slows the walk.
	var align = 1.0
	if to.length()>0.03:
		var diff = wrapf(atan2(dir.x,dir.z)-node.rotation.y,-PI,PI)
		node.rotation.y += clampf(diff,-TURN*dt,TURN*dt)
		align = clampf(1.0-absf(diff)/1.6,0.12,1.0)
	# Keep clear of the others: push sideways, hold back when someone is in the way ahead.
	var push = Vector3.ZERO
	var block = 1.0
	a.ghost = maxf(a.get("ghost",0.0)-dt,0.0)
	if a.ghost<=0.0:
		for b in walkers:
			if b==a: continue
			var off = flat(pos-b.node.position)
			var d = off.length()
			if d>=SPACE or d<0.001: continue
			var away = off/d
			push += away*(SPACE-d)/SPACE
			if dir.dot(-away)>0.5:
				push += dir.cross(Vector3.UP)*(SPACE-d)/SPACE
				block = minf(block,clampf((d-GAP)/(SPACE-GAP),0.0,1.0))
	if last: push *= clampf(left/0.6,0.0,1.0)   # the last step onto the spot is not nudged away
	a.vel = vel
	var forward = dir*vel*align*block*dt
	if forward.length()>left: forward = dir*left
	var next = pos+forward
	# Making room for others never takes a walker further than SIDE from the line between the previous point and this one.
	var line = a.seg_from
	var shifted = next+push*0.9*dt
	if push!=Vector3.ZERO and flat(target-line).length()>0.1:
		var near = Geometry3D.get_closest_point_to_segment(flat(shifted),flat(line),flat(target))
		var off = flat(shifted)-near
		var now = flat(next)-Geometry3D.get_closest_point_to_segment(flat(next),flat(line),flat(target))
		if off.length()>SIDE and off.length()>now.length(): shifted = next
	next = shifted
	next.y = move_toward(pos.y,target.y,dt*1.5)
	var moved = flat(next-pos).length()
	node.position = next
	# Stuck guard: no progress for a while means ignore the others, then skip the point.
	if moved<0.04*dt:
		a.stall = a.get("stall",0.0)+dt
	else:
		a.stall = maxf(a.get("stall",0.0)-dt*2.0,0.0)
	if a.stall>STUCK: a.ghost = 2.0
	var skip = a.stall>GIVE_UP
	if skip: node.position = Vector3(target.x,node.position.y,target.z)
	var reached = flat(target-node.position).length()<0.03
	if reached or (not last and (flat(target-node.position).length()<ROUND)):
		a.path.pop_front()
		a.stall = 0.0
		if a.path.is_empty():
			a.walk = false
			a.vel = 0.0
			a.seg_to = null
			return true
	return false
