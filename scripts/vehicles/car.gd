class_name Car
extends VehicleBody3D
## Arcade car. Own raycast suspension and tyre forces on the rigid body (no VehicleWheel3D):
## the forces act near the centre of mass, so the car leans but does not flip in a corner.
## Origin on the ground at the centre, faces -Z.

## `impact` = speed change in m/s. For a person, it is the closing speed. A person that is hit at
## more than 2.5 m/s does not stop the car: the car passes through them for a moment.
signal crashed(impact: float, other: Node)

const G := 9.8
const LIFT := 0.35             # ray start above the wheel centre
const FREQ := 1.75             # suspension frequency, Hz
const SAG := G / (TAU * TAU * FREQ * FREQ)
const LAT_STIFF := 20.0        # 1/s, sideways slip that the tyres remove
const BRAKE := 11.0            # m/s2
const PERSON_LAYERS := 2 | 4
const DELAY_MAX := 40

## mass kg, t100 s, top m/s, grip
const TUNE := {
	"hatch": [1150.0, 8.4, 44.0, 1.08], "sedan": [1450.0, 7.8, 46.0, 1.08], "taxi": [1750.0, 8.9, 42.0, 1.02],
	"police": [1600.0, 6.6, 50.0, 1.18], "van": [1950.0, 8.9, 41.0, 0.98], "sport": [1350.0, 6.0, 55.0, 1.25],
}

var in_throttle: float = 0.0
var in_steer: float = 0.0
var in_handbrake: bool = false
var driver_drunk: float = 0.0

var simulated: bool = true:
	set(v):
		if v == simulated:
			return
		simulated = v
		_apply_mode()
var health: float = 100.0:
	set(v):
		health = clampf(v, 0.0, 100.0)
		_update_smoke()
var siren: bool = false
var lights_on: bool = false
var engine_on: bool = false

var style: String = "sedan"
var vis: Node3D

var _wheels: Array[Node3D] = []
var _wpos: PackedVector3Array = PackedVector3Array()
var _wdrop := PackedFloat32Array([0, 0, 0, 0])
var _r := 0.33
var _base := 2.7                # wheelbase
var _a0 := 4.0
var _top := 46.0
var _grip := 1.1
var _com_y := 0.4
var _size := Vector3(1.8, 1.45, 4.6)

var _steer := 0.0               # smoothed input, -1..1
var _angle := 0.0               # front wheel angle, rad
var _spin := PackedFloat32Array([0, 0])
var _braking := false
var _locked := false
var _slip := 0.0
var _grounded := 0
var _flip_t := 0.0
var _still_t := 0.0
var _prev_v := Vector3.ZERO
var _crash_cd := 0.0
var _passing: Dictionary = {}   # person -> seconds left of the collision exception
var _ray := PhysicsRayQueryParameters3D.new()
var _sweep := PhysicsShapeQueryParameters3D.new()

var _delay: Array[Vector2] = []
var _pull := 0.0
var _pull_to := 0.0
var _pull_t := 0.0

var _net_pos := Vector3.ZERO
var _net_rot := Quaternion.IDENTITY
var _net_vel := Vector3.ZERO
var _net_yaw := 0.0
var _net_age := 0.0
var _net_has := false

var _snd_engine: AudioStreamPlayer3D
var _snd_skid: AudioStreamPlayer3D
var _snd_siren: AudioStreamPlayer3D
var _rpm := 0.0
var _smoke: CPUParticles3D


func _init() -> void:
	collision_layer = 8
	collision_mask = 15
	contact_monitor = true
	max_contacts_reported = 4
	continuous_cd = true
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp = 0.4
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	var pm := PhysicsMaterial.new()
	pm.friction = 0.35
	pm.bounce = 0.12
	physics_material_override = pm


func setup(new_style: String, color: Color) -> void:
	style = new_style if VehicleMesh.SPEC.has(new_style) else "sedan"
	for c in get_children():
		if c == vis or c is CollisionShape3D:
			remove_child(c)
			c.queue_free()
	vis = VehicleMesh.car(style, color)
	add_child(vis)
	_wheels.clear()
	for n: String in ["W_FL", "W_FR", "W_RL", "W_RR"]:
		_wheels.append(vis.get_node(n))
	_wpos.clear()
	for w in _wheels:
		_wpos.append(w.position)
	_r = VehicleMesh.wheel_radius(style)
	var ax := VehicleMesh.axles(style)
	_base = ax.y - ax.x
	_size = VehicleMesh.size(style)
	var t: Array = TUNE[style]
	mass = t[0]
	_top = t[2]
	_grip = t[3]
	# From dv/dt = a0 (1 - (v / top)^2): the time to 100 km/h fixes a0
	var q := 27.78 / _top
	_a0 = _top * 0.5 * log((1.0 + q) / (1.0 - q)) / float(t[1])
	_com_y = 0.30 + 0.09 * _size.y
	center_of_mass = Vector3(0, _com_y, 0)
	_build_hulls()


func _build_hulls() -> void:
	var sh := VehicleMesh._Shape.new(VehicleMesh.spec(style))
	var lo := PackedVector3Array()
	var hl := _size.z * 0.5
	var floor_y: float = sh.sill + 0.03
	for sg: float in [-1.0, 1.0]:
		for e: float in [-1.0, 1.0]:
			var w := sh.half(e * hl)
			lo.append(Vector3(sg * w, 0.40, e * hl))
			lo.append(Vector3(sg * (w - 0.08), sh.deck_y(e * hl) - 0.04, e * (hl - 0.05)))
			lo.append(Vector3(sg * sh.hw, 0.44, e * (hl - 0.5)))
			lo.append(Vector3(sg * (sh.hw - 0.06), floor_y, e * (hl - 0.75)))
			lo.append(Vector3(sg * (sh.hw - 0.05), sh.deck_y(e * (hl - 0.6)) - 0.05, e * (hl - 0.6)))
		lo.append(Vector3(sg * (sh.hw - 0.06), sh.deck_y(0.0) - 0.04, sh.gl[0]))
	var hi := PackedVector3Array()
	for sg: float in [-1.0, 1.0]:
		hi.append(sh.cabin(sh.gl[0], 0.0, sg) + Vector3(0, -0.1, 0))
		hi.append(sh.cabin(sh.gl[3], 0.0, sg) + Vector3(0, -0.1, 0))
		hi.append(sh.cabin(sh.gl[1], 1.0, sg) + Vector3(0, 0.04, 0))
		hi.append(sh.cabin(sh.gl[2], 1.0, sg) + Vector3(0, 0.04, 0))
	for pts: PackedVector3Array in [lo, hi]:
		var cs := CollisionShape3D.new()
		var sp := ConvexPolygonShape3D.new()
		sp.points = pts
		cs.shape = sp
		add_child(cs)
	_sweep = PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(_size.x + 0.1, _size.y * 0.8, _size.z + 0.3)
	_sweep.shape = box
	_sweep.collision_mask = PERSON_LAYERS


func _ready() -> void:
	_ray.collision_mask = 1 | 8
	_ray.exclude = [get_rid()]
	_sweep.exclude = [get_rid()]
	_prev_v = linear_velocity
	_apply_mode()
	_update_smoke()


func _apply_mode() -> void:
	freeze = not simulated
	if simulated:
		if _net_has:
			linear_velocity = _net_vel
			angular_velocity = global_basis.y * _net_yaw if is_inside_tree() else Vector3.ZERO
			_prev_v = _net_vel
		_net_has = false
		sleeping = false
		_still_t = 0.0
	else:
		_net_has = false
		_net_vel = linear_velocity
		_delay.clear()


## Moves a simulated car to a new place and stops it.
func put(xf: Transform3D) -> void:
	global_transform = xf
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_prev_v = Vector3.ZERO


## Forward speed in m/s (negative in reverse).
func forward_speed() -> float:
	return -global_basis.z.dot(velocity())


## Works in both modes (simulated or moved by the network).
func velocity() -> Vector3:
	return linear_velocity if simulated else _net_vel


# ------------------------------------------------------------------ simulation

func _physics_process(delta: float) -> void:
	if vis == null:
		return
	if not simulated:
		_net_step(delta)
		return
	_crash_step(delta)
	_drive(delta)
	_prev_v = linear_velocity


## Raw input -> [throttle, steer] after the effect of alcohol.
func _inputs(delta: float) -> Vector2:
	var raw := Vector2(clampf(in_throttle, -1, 1), clampf(in_steer, -1, 1))
	if driver_drunk <= 0.01:
		_delay.clear()
		_pull = 0.0
		return raw
	var d := clampf(driver_drunk, 0.0, 1.0)
	_delay.append(raw)
	if _delay.size() > DELAY_MAX:
		_delay.pop_front()
	var last := _delay.size() - 1
	var steer := _delay[maxi(0, last - int(d * 17.0))].y           # up to 0.28 s
	var throttle := _delay[maxi(0, last - int(d * 10.0))].x
	var late := _delay[maxi(0, last - int(d * 32.0))].x             # brake comes up to 0.53 s late
	if raw.x < 0.0 or throttle < 0.0:
		throttle = minf(late, 0.0) if late < 0.0 else maxf(throttle, 0.0)
	_pull_t -= delta
	if _pull_t <= 0.0:
		_pull_t = randf_range(0.7, 2.2)
		_pull_to = randf_range(0.15, 0.55) * (-1.0 if randf() < 0.5 else 1.0) * d
	_pull = move_toward(_pull, _pull_to, delta * 0.8)
	return Vector2(throttle, clampf(steer * (1.0 + 0.35 * d) + _pull, -1, 1))


func _drive(delta: float) -> void:
	var inp := _inputs(delta)
	var alive := engine_on and health > 0.0
	var throttle := inp.x
	if not alive and throttle > 0.0:
		throttle = 0.0
	# Parked and still: let the body sleep
	var idle := absf(throttle) < 0.03
	if idle and _still_t > 0.8:
		if linear_velocity.length() < 0.06 and angular_velocity.length() < 0.06:
			if not sleeping:
				sleeping = true
			_steer = move_toward(_steer, inp.y, 4.0 * delta)
			_angle = _steer * deg_to_rad(36.0)
			_braking = false
			_locked = in_handbrake
			return
		_still_t = 0.0
	if sleeping:
		sleeping = false
	var xf := global_transform
	var up := xf.basis.y
	var v := linear_velocity
	var vf := -xf.basis.z.dot(v)
	var vr := xf.basis.x.dot(v)
	var speed := v.length()

	# Pedals: brake first, then reverse
	var accel := 0.0
	var brake := 0.0
	if throttle > 0.03:
		if vf < -1.0:
			brake = throttle
		else:
			accel = throttle * _a0 * (1.0 - pow(maxf(vf, 0.0) / _top, 2.0))
	elif throttle < -0.03:
		if vf > 1.0:
			brake = -throttle
		elif alive:
			accel = throttle * _a0 * 0.75 * maxf(0.0, 1.0 - pow(minf(vf, 0.0) / 12.0, 2.0))
		else:
			brake = 1.0
	else:
		if speed < 1.5:
			brake = 0.6
		else:
			accel = -signf(vf) * (1.0 + absf(vf) * 0.025)
	_braking = brake > 0.05 and not (idle and speed < 1.5)
	_locked = in_handbrake

	# Steering: full lock when slow, limited to what the tyres can hold when fast
	var beta := atan2(vr, absf(vf)) if speed > 4.0 else 0.0
	var rate := 4.2 if absf(inp.y) > absf(_steer) else 6.5
	_steer = move_toward(_steer, inp.y, rate * delta)
	var hold := _grip * G
	var lim := minf(deg_to_rad(36.0), atan(_base * hold * 1.05 / maxf(vf * vf, 0.5)) + deg_to_rad(1.2))
	if in_handbrake or absf(beta) > 0.14:
		lim = maxf(lim, deg_to_rad(24.0))
	_angle = _steer * lim

	# Wheels
	var space := get_world_3d().direct_space_state
	var com := xf * center_of_mass
	var ax := VehicleMesh.axles(style)
	var w2 := TAU * TAU * FREQ * FREQ
	_grounded = 0
	_slip = 0.0
	for i in 4:
		var p := _wpos[i]
		var front := i < 2
		var share := (ax.y if front else -ax.x) / _base * 0.5
		var mw := mass * share
		var hard := xf * Vector3(p.x, _r + LIFT, p.z)
		_ray.from = hard
		_ray.to = hard - up * (LIFT + _r + SAG)
		var hit := space.intersect_ray(_ray)
		if hit.is_empty() or (hit["normal"] as Vector3).dot(up) < 0.35:
			_wdrop[i] = move_toward(_wdrop[i], SAG, delta)
			continue
		_grounded += 1
		var cp: Vector3 = hit["position"]
		var n: Vector3 = hit["normal"]
		var ext := hard.distance_to(cp) - LIFT - _r
		_wdrop[i] = clampf(ext, -0.12, SAG)
		var vc := v + angular_velocity.cross(cp - com)
		var ground: Object = hit["collider"]
		if ground is RigidBody3D:
			vc -= (ground as RigidBody3D).linear_velocity
		var load := mw * w2 * (SAG - ext) - mw * 2.0 * 0.5 * TAU * FREQ * clampf(vc.dot(n), -3.0, 3.0)
		if ext < -0.13:
			load += mw * w2 * 5.0 * (-0.13 - ext)
		load = clampf(load, 0.0, mw * G * 5.0)
		apply_force(n * load, cp - xf.origin)
		# Tyre
		var dir := -xf.basis.z
		if front:
			dir = dir.rotated(up, _angle)
		dir = (dir - n * dir.dot(n)).normalized()
		var side := dir.cross(n)
		var vl := vc.dot(dir)
		var vs := vc.dot(side)
		var mu := _grip * (0.97 if front else 1.06)
		var cap := mu * minf(load, mw * G * 1.8)
		var fl := accel * mw
		if brake > 0.0:
			fl = clampf(-vl * mw * 0.5 / delta + (dir.y * mw * G if absf(vl) < 0.5 else 0.0), -brake * BRAKE * mw, brake * BRAKE * mw)
		if in_handbrake and not front:
			fl = -clampf(vl * mw * 0.5 / delta, -4.5 * mw, 4.5 * mw)
			cap *= 0.52
		fl = clampf(fl, -cap, cap)
		var room := maxf(sqrt(maxf(cap * cap - fl * fl, 0.0)), cap * 0.4)
		var want := -vs * mw * LAT_STIFF + side.y * mw * G   # the second part holds the car on a side slope
		var fs := clampf(want, -room, room)
		if speed > 3.0:
			_slip = maxf(_slip, clampf((absf(vs) - 1.2) / 4.0, 0.0, 1.0))
		# Act a little below the centre of mass: some lean, no roll-over
		var at := cp - xf.origin + up * (_com_y * 0.42)
		apply_force(dir * fl + side * fs, at)
	if in_handbrake and speed > 4.0 and _grounded > 0:
		_slip = maxf(_slip, 0.6)

	# Stability: steer the yaw rate towards what the wheels ask for
	var yaw := angular_velocity.dot(up)
	if _grounded >= 2:
		var ask := clampf(vf * tan(_angle) / _base, -hold / maxf(absf(vf), 3.0) * 1.15, hold / maxf(absf(vf), 3.0) * 1.15)
		if in_handbrake:
			ask = clampf(vf * tan(_angle) / _base, -2.4, 2.4)
		var k := 1.6 if in_handbrake else 3.0
		var iz := mass * (_base * _base + 1.5) / 6.0
		apply_torque(up * (ask - yaw) * k * iz)
	elif _grounded == 0:
		# In the air: turn upright slowly
		apply_torque(up.cross(Vector3.UP) * mass * 1.5 - angular_velocity * mass * 0.4)

	# Upside down or on its side
	if up.y < 0.35 and speed < 3.0:
		_flip_t += delta
		if _flip_t > 2.5:
			_flip_t = 0.0
			var fw := -xf.basis.z
			fw.y = 0.0
			if fw.length() < 0.2:
				fw = up
				fw.y = 0.0
			global_transform = Transform3D(Basis.looking_at(fw.normalized()), xf.origin + Vector3(0, 0.7 if up.y > -0.3 else 0.2, 0))
			linear_velocity = Vector3.ZERO
			angular_velocity = Vector3.ZERO
	else:
		_flip_t = 0.0

	# Sleep
	if idle and speed < 0.06 and angular_velocity.length() < 0.06 and _grounded == 4:
		_still_t += delta
	else:
		_still_t = 0.0


func _crash_step(delta: float) -> void:
	_crash_cd -= delta
	var dv := (linear_velocity - _prev_v).length()
	if dv > 1.8 and get_contact_count() > 0:
		var other: Node = null
		for b in get_colliding_bodies():
			if b is Node3D and (other == null or not b is StaticBody3D):
				other = b
		# other = null: a static body of the city without a node.
		if _crash_cd <= 0.0:
			_crash_cd = 0.2
			_damage(dv)
			_sound("crash", clampf(-14.0 + dv * 1.4, -14.0, 4.0), randf_range(0.85, 1.15))
			crashed.emit(dv, other)
	# People
	for q: Variant in _passing.keys():
		_passing[q] -= delta
		if not is_instance_valid(q):
			_passing.erase(q)
		elif _passing[q] <= 0.0:
			remove_collision_exception_with(q)
			_passing.erase(q)
	var v := linear_velocity
	if v.length_squared() < 6.25:
		return
	_sweep.transform = global_transform.translated_local(Vector3(0, _size.y * 0.5, 0)).translated(v * delta * 2.0)
	for h: Dictionary in get_world_3d().direct_space_state.intersect_shape(_sweep, 8):
		var b := h["collider"] as CharacterBody3D
		if b == null or _passing.has(b) or is_ancestor_of(b):
			continue
		var to := b.global_position - global_position
		if to.dot(global_basis.y) > _size.y * 0.75:
			continue   # stands on the roof
		var local := global_transform.affine_inverse() * b.global_position
		var near := global_transform * Vector3(clampf(local.x, -_size.x * 0.5, _size.x * 0.5), local.y, clampf(local.z, -_size.z * 0.5, _size.z * 0.5))
		var dir := b.global_position - near
		dir.y = 0.0
		dir = dir.normalized() if dir.length() > 0.02 else v.normalized()
		var closing := (v - b.velocity).dot(dir)
		if closing > 2.5:
			_passing[b] = 1.2
			add_collision_exception_with(b)
			linear_velocity *= 0.96
			_sound("hit", 2.0, 0.8)
			crashed.emit(closing, b)


func _damage(impact: float) -> void:
	if impact > 3.0:
		health -= pow(impact - 3.0, 1.15) * 2.2


# ------------------------------------------------------------------ network

## [position, packed rotation + steer + flags, packed velocity + yaw rate + health]. About 48 bytes in an RPC.
func net_state() -> Array:
	var q := global_transform.basis.get_rotation_quaternion()
	var c := [q.x, q.y, q.z, q.w]
	var big := 0
	for i in 4:
		if absf(c[i]) > absf(c[big]):
			big = i
	var sg := signf(c[big])
	var a := big
	var s := 2
	for i in 4:
		if i != big:
			a |= _pack(c[i] * sg, 0.7072, 14) << s
			s += 14
	a |= _pack(_angle, 0.7, 8) << 44
	var flags := int(siren) | int(lights_on) << 1 | int(engine_on) << 2 | int(_braking) << 3 | int(_locked) << 4 | int(_slip > 0.3) << 5
	a |= flags << 52
	var v := velocity()
	var b := _pack(v.x, 80.0, 13) | _pack(v.y, 80.0, 13) << 13 | _pack(v.z, 80.0, 13) << 26
	b |= _pack(angular_velocity.dot(global_basis.y) if simulated else _net_yaw, 8.0, 11) << 39
	b |= int(ceilf(health)) << 50
	return [global_position, a, b]


static func _pack(x: float, lim: float, bits: int) -> int:
	var half := (1 << (bits - 1)) - 1
	return int(roundf(clampf(x / lim, -1.0, 1.0) * half)) + half


static func _unpack(p: int, shift: int, lim: float, bits: int) -> float:
	var half := (1 << (bits - 1)) - 1
	return float(((p >> shift) & ((1 << bits) - 1)) - half) / half * lim


## Call once for each received state. `delta` = age of the state in seconds (0 if unknown).
## The car then moves by itself between states.
func net_apply(state: Array, delta: float) -> void:
	if simulated or state.size() < 3:
		return
	var a: int = state[1]
	var b: int = state[2]
	var big := a & 3
	var c := [0.0, 0.0, 0.0, 0.0]
	var s := 2
	var sum := 0.0
	for i in 4:
		if i != big:
			c[i] = _unpack(a, s, 0.7072, 14)
			sum += c[i] * c[i]
			s += 14
	c[big] = sqrt(maxf(0.0, 1.0 - sum))
	_net_pos = state[0]
	_net_rot = Quaternion(c[0], c[1], c[2], c[3]).normalized()
	_angle = _unpack(a, 44, 0.7, 8)
	var flags := (a >> 52) & 63
	siren = flags & 1
	lights_on = flags & 2
	engine_on = flags & 4
	_braking = flags & 8
	_locked = flags & 16
	_slip = 0.6 if flags & 32 else 0.0
	_net_vel = Vector3(_unpack(b, 0, 80.0, 13), _unpack(b, 13, 80.0, 13), _unpack(b, 26, 80.0, 13))
	_net_yaw = _unpack(b, 39, 8.0, 11)
	var hp := float((b >> 50) & 127)
	if absf(hp - health) >= 1.0:
		health = hp
	_net_age = clampf(delta, 0.0, 0.25)
	if not _net_has or global_position.distance_to(_net_pos) > 8.0:
		global_transform = Transform3D(Basis(_net_rot), _net_pos)
	_net_has = true


func _net_step(delta: float) -> void:
	if not _net_has:
		return
	_net_age += delta
	# Extrapolate for a short time only, then stop if no more states come
	var t := minf(_net_age, 0.35)
	var turn := Quaternion(Vector3.UP, _net_yaw * t)
	var mid := Quaternion(Vector3.UP, _net_yaw * t * 0.5)
	var goal := _net_pos + mid * _net_vel * t
	var goal_rot := turn * _net_rot
	var step := _net_vel * delta if _net_age < 0.35 else Vector3.ZERO
	var k := 1.0 - exp(-14.0 * delta)
	var pos := global_position + step
	pos += (goal - pos) * k
	var rot := (Quaternion(Vector3.UP, _net_yaw * delta) * global_transform.basis.get_rotation_quaternion()).slerp(goal_rot, k)
	global_transform = Transform3D(Basis(rot.normalized()), pos)


# ------------------------------------------------------------------ looks and sound

func _process(delta: float) -> void:
	if vis == null:
		return
	var vf := forward_speed()
	var cam := get_viewport().get_camera_3d()
	var far := cam != null and cam.global_position.distance_squared_to(global_position) > 90.0 * 90.0
	VehicleMesh.set_lights(vis, lights_on, _braking, siren)
	_sounds(vf, far, delta)
	if far:
		return
	_spin[0] = fposmod(_spin[0] + vf / _r * delta, TAU)
	if not _locked:
		_spin[1] = fposmod(_spin[1] + vf / _r * delta, TAU)
	for i in 4:
		var front := i < 2
		var b := Basis(Vector3.RIGHT, -_spin[0 if front else 1])
		if front:
			b = Basis(Vector3.UP, _angle) * b
		var drop: float = _wdrop[i] if simulated else 0.0
		_wheels[i].transform = Transform3D(b, _wpos[i] - Vector3(0, drop, 0))


func _sfx() -> Node:
	return get_node_or_null("/root/Sfx")


func _sound(sound: String, volume_db: float, pitch: float) -> void:
	var s := _sfx()
	if s and s.has_method("play_at"):
		s.play_at(sound, global_position, volume_db, pitch)


func _loop(p: AudioStreamPlayer3D, sound: String, on: bool, dist: float) -> AudioStreamPlayer3D:
	if on and p == null:
		var s := _sfx()
		if s and s.has_method("loop_on"):
			p = s.loop_on(self, sound, 0.0, dist)
	if p and p.playing != on:
		p.playing = on
	return p


func _sounds(vf: float, far: bool, delta: float) -> void:
	var run := engine_on and health > 0.0 and not far
	_snd_engine = _loop(_snd_engine, "engine", run, 60.0)
	if run and _snd_engine:
		# Five gears: revs climb inside each gear
		var x := absf(vf) / _top * 5.0
		var gear := floorf(minf(x, 4.0))
		var part := clampf(x - gear, 0.0, 1.0)
		var rpm := (0.18 + 0.82 * part) if gear < 1.0 else (0.45 + 0.55 * part)
		if simulated:
			rpm = maxf(rpm, absf(in_throttle) * 0.35)
		_rpm = lerpf(_rpm, rpm, 1.0 - exp(-9.0 * delta))
		_snd_engine.pitch_scale = 0.65 + 1.15 * _rpm
		_snd_engine.volume_db = -11.0 + 7.0 * _rpm
	_snd_skid = _loop(_snd_skid, "skid", _slip > 0.12 and not far, 60.0)
	if _snd_skid and _snd_skid.playing:
		_snd_skid.volume_db = linear_to_db(clampf(_slip, 0.05, 1.0)) - 3.0
		_snd_skid.pitch_scale = 0.85 + 0.25 * _slip
	_snd_siren = _loop(_snd_siren, "siren", siren, 160.0)


func _update_smoke() -> void:
	if not is_inside_tree():
		return
	var on := health < 25.0
	if on and _smoke == null:
		_smoke = CPUParticles3D.new()
		_smoke.name = "Smoke"
		_smoke.amount = 22
		_smoke.lifetime = 1.8
		_smoke.local_coords = false
		_smoke.position = Vector3(0, VehicleMesh.spec(style)["deck"][1].y + 0.08, -_size.z * 0.36)
		_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		_smoke.emission_box_extents = Vector3(0.4, 0.02, 0.2)
		_smoke.direction = Vector3.UP
		_smoke.spread = 18.0
		_smoke.gravity = Vector3(0.2, 0.9, 0)
		_smoke.initial_velocity_min = 0.8
		_smoke.initial_velocity_max = 1.6
		_smoke.scale_amount_min = 0.7
		_smoke.scale_amount_max = 1.3
		var cv := Curve.new()
		cv.add_point(Vector2(0, 0.35))
		cv.add_point(Vector2(1, 1.0))
		_smoke.scale_amount_curve = cv
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 0.55))
		g.set_color(1, Color(1, 1, 1, 0.0))
		_smoke.color_ramp = g
		_smoke.mesh = _smoke_mesh()
		add_child(_smoke)
	if _smoke:
		_smoke.emitting = on
		_smoke.color = Color(0.45, 0.45, 0.47) if health > 0.0 else Color(0.07, 0.07, 0.07)


static var _smoke_quad: QuadMesh

static func _smoke_mesh() -> QuadMesh:
	if _smoke_quad == null:
		var tex := GradientTexture2D.new()
		tex.width = 64
		tex.height = 64
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(0.5, 0.0)
		var g := Gradient.new()
		g.set_color(0, Color.WHITE)
		g.set_color(1, Color(1, 1, 1, 0))
		tex.gradient = g
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		m.vertex_color_use_as_albedo = true
		m.albedo_texture = tex
		_smoke_quad = QuadMesh.new()
		_smoke_quad.size = Vector2(1.1, 1.1)
		_smoke_quad.material = m
	return _smoke_quad


## Traffic: the game places the car itself. This only feeds the wheels, lamps and sounds.
func kinematic_visuals(v: float, brake: bool) -> void:
	_net_has = false
	_net_vel = -global_basis.z * v
	_braking = brake
