extends SceneTree
## godot --headless --fixed-fps 60 --path . -s tests/test_car.gd
## Uses load() so that it also runs before the class cache exists.

var CarS: GDScript
var fails := 0
var world: Node3D


func _init() -> void:
	_run()


func check(ok: bool, text: String) -> void:
	print(("PASS  " if ok else "FAIL  ") + text)
	if not ok:
		fails += 1


func tick(n: int = 1) -> void:
	for i in n:
		await physics_frame


func body(size: Vector3, pos: Vector3, rot := Vector3.ZERO) -> StaticBody3D:
	var b := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var s := BoxShape3D.new()
	s.size = size
	c.shape = s
	b.add_child(c)
	b.position = pos
	b.rotation = rot
	b.collision_layer = 1
	world.add_child(b)
	return b


func spawn(style: String, pos: Vector3, speed := 0.0) -> Node:
	var c: Node = CarS.new()
	c.setup(style, Color.RED)
	c.position = pos
	c.engine_on = true
	world.add_child(c)
	c.linear_velocity = Vector3(0, 0, -speed)
	return c


func _run() -> void:
	await process_frame
	CarS = load("res://scripts/vehicles/car.gd")
	world = Node3D.new()
	root.add_child(world)
	body(Vector3(6000, 2, 6000), Vector3(0, -1, 0))
	var styles := ["hatch", "sedan", "taxi", "police", "van", "sport"]

	# Rest height, then all six cars in parallel lanes
	var cars: Array[Node] = []
	for i in 6:
		cars.append(spawn(styles[i], Vector3(i * 40.0, 0.1, 0)))
	await tick(120)
	for c in cars:
		check(absf(c.global_position.y) < 0.03 and c.global_basis.y.y > 0.999, "%s rests on its wheels, y = %.3f" % [c.style, c.global_position.y])
	var t100 := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for c in cars:
		c.in_throttle = 1.0
	for k in 60 * 40:
		await tick()
		for i in 6:
			if t100[i] == 0.0 and cars[i].forward_speed() >= 27.78:
				t100[i] = (k + 1) / 60.0
	for i in 6:
		var top: float = cars[i].forward_speed()
		check(t100[i] >= 5.5 and t100[i] <= 9.5 and top > 38.0 and top < 57.0, "%s 0-100 km/h %.1f s, top speed %.1f m/s, drift %.2f m" % [styles[i], t100[i], top, cars[i].global_position.x - i * 40.0])
	# Braking from 100 km/h, then reverse
	var from: Array[Vector3] = []
	for c in cars:
		c.linear_velocity = Vector3(0, 0, -27.78)
		c.in_throttle = -1.0
		from.append(c.global_position)
	var stop := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for k in 60 * 6:
		await tick()
		for i in 6:
			if stop[i] == 0.0 and cars[i].forward_speed() < 0.8:
				stop[i] = cars[i].global_position.distance_to(from[i])
	for i in 6:
		check(stop[i] > 20.0 and stop[i] < 50.0, "%s brakes 100-0 km/h in %.1f m, then reverses at %.1f m/s" % [styles[i], stop[i], cars[i].forward_speed()])
		check(cars[i].forward_speed() < -3.0, "%s reverses after the brake" % styles[i])
	# Full lock at 25 m/s: no flip, no spin
	for c in cars:
		c.global_transform = Transform3D(Basis.IDENTITY, Vector3(c.global_position.x * 5.0, 0.0, 0))
		c.linear_velocity = Vector3(0, 0, -25)
		c.angular_velocity = Vector3.ZERO
		c.in_throttle = 0.4
		c.in_steer = 1.0
	var min_up := [1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
	var lat := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	var gs := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for k in 240:
		if k == 120:
			for c in cars:
				c.in_steer = -1.0
		await tick()
		for i in 6:
			min_up[i] = minf(min_up[i], cars[i].global_basis.y.y)
			if k == 100:
				gs[i] = absf(cars[i].angular_velocity.y) * cars[i].linear_velocity.length() / 9.8
			lat[i] = maxf(lat[i], absf(rad_to_deg(atan2(cars[i].global_basis.x.dot(cars[i].linear_velocity), absf(cars[i].forward_speed())))))
	for i in 6:
		check(min_up[i] > 0.97 and lat[i] < 20.0 and gs[i] > 0.6, "%s full-lock left-right at 25 m/s: max lean %.1f deg, max slide angle %.1f deg, %.2f g" % [styles[i], rad_to_deg(acos(min_up[i])), lat[i], gs[i]])
	for c in cars:
		c.queue_free()
	await tick(2)

	# Turn circle at 8 m/s. + steer must turn left (-X)
	var car := spawn("sedan", Vector3.ZERO, 8.0)
	car.in_steer = 1.0
	var yaw := 0.0
	var dist := 0.0
	for k in 180:
		car.in_throttle = clampf((8.0 - car.linear_velocity.length()) * 0.8, 0.0, 1.0)
		await tick()
		if k >= 60:
			yaw += car.angular_velocity.y / 60.0
			dist += car.linear_velocity.length() / 60.0
	check(yaw > 0.0 and dist / yaw < 10.0, "turn radius at 8 m/s: %.1f m (speed %.1f)" % [dist / absf(yaw), car.linear_velocity.length()])

	# Handbrake turn from 18 m/s
	car.global_transform = Transform3D.IDENTITY
	car.linear_velocity = Vector3(0, 0, -18)
	car.angular_velocity = Vector3.ZERO
	car.in_throttle = 0.0
	car.in_handbrake = true
	var slide := 0.0
	var turned := 0.0
	var up := 1.0
	for k in 90:
		await tick()
		turned += rad_to_deg(car.angular_velocity.y) / 60.0
		up = minf(up, car.global_basis.y.y)
		slide = maxf(slide, rad_to_deg(car.linear_velocity.angle_to(-car.global_basis.z)) if car.linear_velocity.length() > 3.0 else 0.0)
	check(turned > 60.0 and slide > 20.0 and up > 0.95, "handbrake turn: %.0f deg in 1.5 s, slide angle %.0f deg" % [turned, slide])
	car.in_handbrake = false
	car.in_steer = 0.0
	await tick(600)
	check(car.sleeping, "parked car sleeps (speed %.3f, up %.2f)" % [car.linear_velocity.length(), car.global_basis.y.y])
	car.in_throttle = 1.0
	await tick(30)
	check(car.linear_velocity.length() > 1.0, "throttle wakes it up")
	car.queue_free()

	# Drunk
	seed(7)
	var sober := spawn("sedan", Vector3(0, 0, 0), 15.0)
	var drunk: Array[Node] = []
	for i in 4:
		var d := spawn("sedan", Vector3(100.0 + i * 100.0, 0, 0), 15.0)
		d.driver_drunk = 1.0
		drunk.append(d)
	var off := 0.0
	for k in 300:
		await tick()
		for i in 4:
			off = maxf(off, absf(drunk[i].global_position.x - 100.0 - i * 100.0))
	check(absf(sober.global_position.x) < 0.3 and off > 3.0, "5 s straight at 15 m/s: sober %.2f m off line, drunk %.1f m" % [absf(sober.global_position.x), off])
	sober.linear_velocity = Vector3(0, 0, -15)
	drunk[0].linear_velocity = -drunk[0].global_basis.z * 15.0
	var a0: Vector3 = sober.global_position
	var b0: Vector3 = drunk[0].global_position
	sober.in_throttle = -1.0
	drunk[0].in_throttle = -1.0
	var sa := 0.0
	var sb := 0.0
	for k in 240:
		await tick()
		if sa == 0.0 and sober.forward_speed() < 0.8:
			sa = sober.global_position.distance_to(a0)
		if sb == 0.0 and drunk[0].forward_speed() < 0.8:
			sb = drunk[0].global_position.distance_to(b0)
	check(sb > sa + 3.0, "brake from 15 m/s: sober %.1f m, drunk %.1f m" % [sa, sb])
	sober.queue_free()
	for d in drunk:
		d.queue_free()

	# Kerb, ramp, self-righting
	var k1 := body(Vector3(20, 0.30, 20), Vector3(0, 0, -30))
	car = spawn("hatch", Vector3.ZERO, 12.0)
	car.in_throttle = 0.3
	up = 1.0
	for k in 180:
		await tick()
		up = minf(up, car.global_basis.y.y)
	check(car.global_position.z < -25.0 and up > 0.9 and car.health > 95.0, "0.15 m kerb at 12 m/s: z %.0f, health %.0f" % [car.global_position.z, car.health])
	k1.queue_free()
	car.in_throttle = 0.0
	car.global_transform = Transform3D(Basis(Vector3(0, 0, 1), PI), Vector3(0, 1.6, 0))
	car.linear_velocity = Vector3.ZERO
	car.angular_velocity = Vector3.ZERO
	await tick(330)
	check(car.global_basis.y.y > 0.98 and absf(car.global_position.y) < 0.1, "rights itself after a roll-over, up.y = %.2f" % car.global_basis.y.y)

	# Slope: a parked car stays
	var hill := body(Vector3(40, 2, 40), Vector3(500, 0, 0), Vector3(deg_to_rad(12), 0, 0))
	car.global_transform = Transform3D(hill.basis, hill.position + hill.basis.y * 1.05)
	car.linear_velocity = Vector3.ZERO
	await tick(60)
	var p0: Vector3 = car.global_position
	await tick(240)
	check(car.global_position.distance_to(p0) < 0.3, "parked on a 12 deg slope: moves %.2f m in 4 s" % car.global_position.distance_to(p0))
	car.queue_free()

	# Crash into a wall at 20 m/s
	body(Vector3(20, 6, 2), Vector3(0, 3, -40))
	car = spawn("sedan", Vector3.ZERO, 20.0)
	var hits: Array = []
	car.crashed.connect(func(f: float, o: Node) -> void: hits.append([f, o]))
	await tick(180)
	check(hits.size() > 0 and car.health < 70.0 and car.health > 5.0 and car.global_basis.y.y > 0.9, "wall at 20 m/s: impact %.1f, health %.0f" % [hits[0][0] if hits else 0.0, car.health])
	car.health = 20.0
	check(car.get_node_or_null("Smoke") != null, "smokes below 25 health")
	car.health = 0.0
	car.in_throttle = 1.0
	car.global_transform = Transform3D(Basis.IDENTITY, Vector3(60, 0, 0))
	car.linear_velocity = Vector3.ZERO
	await tick(60)
	check(car.linear_velocity.length() < 0.5, "engine is dead at 0 health")
	car.queue_free()

	# A person does not stop the car
	var man := CharacterBody3D.new()
	man.collision_layer = 2
	var mc := CollisionShape3D.new()
	mc.shape = CapsuleShape3D.new()
	mc.position.y = 1.0
	man.add_child(mc)
	man.position = Vector3(200, 0, -15)
	world.add_child(man)
	car = spawn("sedan", Vector3(200, 0, 0), 12.0)
	hits.clear()
	car.crashed.connect(func(f: float, o: Node) -> void: hits.append([f, o]))
	await tick(120)
	check(hits.size() == 1 and hits[0][1] == man and car.global_position.z < -17.0, "person hit once at %.1f m/s, car goes on to z %.0f" % [hits[0][0] if hits else 0.0, car.global_position.z])
	car.queue_free()

	# Network: 15 states/s with 80 ms of delay and 10 % loss
	var a := spawn("police", Vector3(400, 0, 0), 10.0)
	var b := spawn("police", Vector3(400, 0, 0))
	b.collision_layer = 0
	b.collision_mask = 0
	b.simulated = false
	a.siren = true
	a.lights_on = true
	var queue: Array = []
	var err := 0.0
	var jump := 0.0
	var ang := 0.0
	var prev := Vector3.ZERO
	var trail: Array[Vector3] = []
	for k in 480:
		a.in_throttle = 0.7
		a.in_steer = sin(k / 60.0 * 1.3) * 0.8
		if k % 4 == 0 and randf() > 0.1:
			queue.append([k + 5, a.net_state()])
		while queue and queue[0][0] <= k:
			b.net_apply(queue.pop_front()[1], 0.08)
		await tick()
		if k > 30:
			err = maxf(err, a.global_position.distance_to(b.global_position))
			ang = maxf(ang, rad_to_deg(a.global_basis.z.angle_to(b.global_basis.z)))
			trail.append(b.global_position)
			if trail.size() > 2:
				jump = maxf(jump, (trail[-1] - 2.0 * trail[-2] + trail[-3]).length())
	var bytes := var_to_bytes(a.net_state()).size()
	check(err < 1.2 and ang < 12.0 and jump < 0.25, "replication at %.0f m/s: max error %.2f m, %.1f deg, max step change %.2f m, %d bytes per state" % [a.linear_velocity.length(), err, ang, jump, bytes])
	check(b.siren and b.lights_on and b.engine_on and b.health == a.health, "flags and health replicate")
	var vb: Vector3 = b.velocity()
	b.simulated = true
	b.in_throttle = 0.5
	await tick(3)
	check((b.linear_velocity - vb).length() < 2.0 and vb.length() > 5.0, "takes over at %.1f m/s (network speed %.1f)" % [b.linear_velocity.length(), vb.length()])

	# Cost of 40 cars
	var many: Array[Node] = []
	for i in 40:
		var c := spawn(styles[i % 6], Vector3(-1000 - i * 8.0, 0, 0), 10.0)
		c.in_throttle = 0.5
		many.append(c)
	await tick(30)
	var ms := 0.0
	for k in 60:
		await tick()
		ms += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	print("INFO  40 driven cars: %.2f ms physics per tick" % (ms / 60.0))

	print("RESULT: %s (%d failures)" % ["OK" if fails == 0 else "FAILED", fails])
	quit(mini(fails, 1))
