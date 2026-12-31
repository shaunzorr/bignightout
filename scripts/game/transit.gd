class_name TransitVehicle
extends Node3D
## A bus or a train. It moves on a fixed path, so its place is one number: `dist` (metres along the bus path or the rail line).
## The host drives. Riders walk in vehicle space: x across, z along (front = -Z), y up from the rail or road.
## A train has 3 rigid cars on a curved line. Vehicle space runs through all of them. Use world_from_local(), basis_at() and
## local_from_world(), not global_transform. The front of a train always points to +s of the line.

const CAR_LEN := 18.2

var tid := 0
var kind := "bus"
var speed := 0.0
var doors := false
var stop_name := ""
var length := 11.0
var half_w := 1.1
var floor_y := 0.35
var bodies: Array[AnimatableBody3D] = []
var vis: Array[Node3D] = []
var xfs: Array[Transform3D] = []  # one for each car, world space
var velocity := Vector3.ZERO
var yaw := 0.0                    # of the middle
var game: Node
var dist := 0.0
var side := 1.0                   # train: track, +1 = right of the line direction
var dir := 1.0                    # train: direction along the line
var next_mark := 0
var wait := 0.0
var to_dist := 0.0                # clients: replicated place
var _path: Roads.Path
var _kf := 0
var _kr := 0
var _clear := 99.0
var _clear_t := 0.0
var _engine: AudioStreamPlayer3D
var _seats: Array[Vector3] = []


func setup(g: Node, i: int, k: String) -> void:
	game = g; tid = i; kind = k
	name = "T%d" % i
	process_physics_priority = -10
	if k == "bus":
		vis.append(VehicleMesh.bus())
		_box(Vector3(2.55, 2.9, 11.0), Vector3(0, 1.65, 0))
		_seats = VehicleMesh.bus_seats()
		_path = Roads.bus()
	else:
		length = CAR_LEN * 3.0
		half_w = 1.15
		floor_y = 1.0
		for c in 3:
			vis.append(VehicleMesh.train_car(c != 1))
			_box(Vector3(2.75, 3.3, 18.0), Vector3(0, 1.75, 0))
			for q in VehicleMesh.train_seats():
				_seats.append(q + Vector3(0, 0, (c - 1) * CAR_LEN))
	for v in vis:
		add_child(v)
		xfs.append(Transform3D.IDENTITY)
	VehicleMesh.set_lights(vis[0], true, false, false)
	_engine = Sfx.loop_on(self, "bus_engine" if k == "bus" else "train_run", -6.0, 70.0)
	if k == "train":
		_engine.unit_size = 12.0


func _box(s: Vector3, p: Vector3) -> void:
	var b := AnimatableBody3D.new()
	b.sync_to_physics = false
	b.collision_layer = 8
	b.collision_mask = 0
	b.set_meta("transit", self)
	var c := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = s
	c.shape = sh
	c.position = p
	b.add_child(c)
	add_child(b)
	bodies.append(b)


func set_doors(on: bool) -> void:
	if on == doors:
		return
	doors = on
	if kind == "bus":
		VehicleMesh.set_doors(vis[0], on)
	Sfx.play_at("bus_doors" if kind == "bus" else "train_chime", global_position + Vector3(0, 2, 0), -4.0)


func seats() -> Array[Vector3]:
	return _seats


func clamp_inside(p: Vector3) -> Vector3:
	var zmax := length * 0.5 - (0.7 if kind == "bus" else 1.6)
	var zmin := -zmax + (1.7 if kind == "bus" else 0.0)
	return Vector3(clampf(p.x, -half_w + 0.35, half_w - 0.35), floor_y, clampf(p.z, zmin, zmax))


# ---------------------------------------------------------------- vehicle space

func _car_of(z: float) -> int:
	return 0 if kind == "bus" else clampi(roundi(z / CAR_LEN) + 1, 0, 2)


func _car_z(c: int) -> float:
	return 0.0 if kind == "bus" else (c - 1) * CAR_LEN


func world_from_local(p: Vector3) -> Vector3:
	var c := _car_of(p.z)
	return xfs[c] * Vector3(p.x, p.y, p.z - _car_z(c))


func basis_at(p: Vector3) -> Basis:
	return xfs[_car_of(p.z)].basis


func yaw_at(p: Vector3) -> float:
	var z := basis_at(p).z
	return atan2(z.x, z.z)


func local_from_world(p: Vector3) -> Vector3:
	var best := Vector3.ZERO
	var bd := 1e18
	for c in xfs.size():
		var l := xfs[c].affine_inverse() * p
		if absf(l.z) < bd:
			bd = absf(l.z)
			best = l + Vector3(0, 0, _car_z(c))
	return best


## Where a player lands on exit.
func exit_point(local: Vector3, dz := 0.0) -> Vector3:
	if kind == "bus":
		return Roads.on_surface(xfs[0] * Vector3(-2.35, 0.6, Roads.BUS_DOOR_Z + dz))
	local.z += dz
	# The platforms are outside the tracks. Between stations: the deck between the tracks.
	var s := dist - local.z
	for t in CityLayout.stations:
		if absf(s - t.s) < CityLayout.platform_half + 3.0:
			return platform_point(t, s)
	return CityLayout.rail_at(s) + Vector3(0, 0.1, 0)


func platform_point(t: Dictionary, s: float) -> Vector3:
	var m := CityLayout.platform_half - 2.0
	s = clampf(s, t.s - m, t.s + m)
	var p := CityLayout.rail_at(s) - CityLayout.left_of(CityLayout.rail_dir(s)) * side * 4.8
	p.y = CityLayout.platform_y + 0.1
	return p


func near_door(p: Vector3) -> bool:
	var l := local_from_world(p)
	if kind == "bus":
		return absf(l.x) < 3.4 and absf(l.z) < 6.5 and absf(l.y) < 2.0
	return absf(l.x) < 3.6 and absf(l.z) < length * 0.5 and absf(l.y - floor_y) < 1.2


# ---------------------------------------------------------------- place

func _place() -> void:
	if kind == "bus":
		dist = fposmod(dist, _path.length)
		var sf := fposmod(dist + 3.2, _path.length)
		var sr := fposmod(dist - 3.2, _path.length)
		_kf = _path.find(sf, _kf)
		_kr = _path.find(sr, _kr)
		var p := _path.at(sf, _kf)
		var q := _path.at(sr, _kr)
		xfs[0] = Transform3D(Basis.looking_at((p - q).normalized()), (p + q) * 0.5)
	else:
		for c in 3:
			var s := dist - _car_z(c)
			var p := Roads.track(s + 6.4, side)
			var q := Roads.track(s - 6.4, side)
			xfs[c] = Transform3D(Basis.looking_at((p - q).normalized()), (p + q) * 0.5)
	var mid := xfs[xfs.size() / 2]
	global_transform = mid
	yaw = atan2(mid.basis.z.x, mid.basis.z.z)
	if xfs.size() > 1:
		for c: int in [0, 2]:
			bodies[c].global_transform = xfs[c]
			vis[c].global_transform = xfs[c]
		vis[2].rotate_object_local(Vector3.UP, PI)


func _names() -> void:
	stop_name = CityLayout.stations[next_mark].name if kind == "train" else Roads.bus_marks[next_mark][1]


# ---------------------------------------------------------------- host

func start_bus(offset: float) -> void:
	dist = offset * _path.length
	next_mark = 0
	for k in Roads.bus_marks.size():
		if Roads.bus_marks[k][0] > dist:
			next_mark = k
			break
	_names()
	to_dist = dist
	_place()


func start_train(track: float, station: int, d: float) -> void:
	side = track
	dir = d
	next_mark = station
	dist = CityLayout.stations[station].s
	to_dist = dist
	wait = 10.0
	_names()
	_place()
	set_doors(true)


func drive(delta: float) -> void:
	var p0 := global_position
	if wait > 0.0:
		wait -= delta
		speed = 0.0
		velocity = Vector3.ZERO
		if wait <= 0.0:
			_depart()
		return
	if kind == "train":
		_drive_train(delta)
	else:
		_drive_bus(delta)
	_place()
	velocity = (global_position - p0) / delta


func _depart() -> void:
	set_doors(false)
	if kind == "bus":
		next_mark = (next_mark + 1) % Roads.bus_marks.size()
	else:
		var n := next_mark + int(dir)
		if n < 0 or n >= CityLayout.stations.size():
			dir = -dir
			n = next_mark + int(dir)
		next_mark = n
	_names()


func _arrive(t: float) -> void:
	wait = t
	speed = 0.0
	set_doors(true)


func _drive_train(delta: float) -> void:
	var goal: float = CityLayout.stations[next_mark].s
	var gap := absf(goal - dist)
	speed = minf(move_toward(speed, 24.0, delta * 1.7), sqrt(2.0 * 1.6 * maxf(gap - 0.05, 0.0)) + 0.15)
	dist = move_toward(dist, goal, speed * delta)
	if gap < 0.12:
		_arrive(14.0)


func _drive_bus(delta: float) -> void:
	var gap := fposmod(float(Roads.bus_marks[next_mark][0]) - dist, _path.length)
	if gap > _path.length - 5.0:
		gap = 0.0
	var v_max := minf(_path.vlim[_kf], sqrt(2.0 * 1.8 * gap) + 0.2)
	_clear_t -= delta
	if _clear_t <= 0.0:
		_clear_t = 0.1
		_clear = game.path_clear(_path, dist, _kf, 5.6, 7.0 + speed * 1.7, 1.3, tid - 100, null)
	v_max = minf(v_max, maxf(0.0, (_clear - 1.5) * 1.1))
	if _clear < 3.0 and v_max < 0.3 and randf() < delta * 0.4:
		game.ev("sfx", ["horn_bus", global_position])
	speed = move_toward(speed, v_max, delta * (2.0 if v_max > speed else 7.0))
	dist += speed * delta
	if gap < 0.4:
		_arrive(9.0)


# ---------------------------------------------------------------- network

const NET_BYTES := 10

func net_write(b: PackedByteArray, o: int) -> void:
	b.encode_float(o, dist)
	b.encode_half(o + 4, speed)
	b[o + 6] = (1 if doors else 0) | (2 if dir > 0.0 else 0)
	b[o + 7] = next_mark
	b.encode_u16(o + 8, clampi(int(wait * 100.0), 0, 65535))


func net_read(b: PackedByteArray, o: int) -> void:
	to_dist = b.decode_float(o)
	speed = b.decode_half(o + 4)
	dir = 1.0 if b[o + 6] & 2 else -1.0
	next_mark = mini(b[o + 7], (CityLayout.stations.size() if kind == "train" else Roads.bus_marks.size()) - 1)
	wait = b.decode_u16(o + 8) / 100.0
	_names()
	set_doors(b[o + 6] & 1 == 1)


func client_move(delta: float) -> void:
	var p0 := global_position
	to_dist += speed * (dir if kind == "train" else 1.0) * delta
	var gap := to_dist - dist
	if kind == "bus":
		gap = wrapf(gap, -_path.length * 0.5, _path.length * 0.5)
	dist += gap if absf(gap) > 20.0 else gap * minf(1.0, delta * 8.0)
	_place()
	velocity = (global_position - p0) / delta


func _process(_d: float) -> void:
	if _engine:
		var v := speed
		_engine.pitch_scale = clampf(0.7 + v * (0.05 if kind == "bus" else 0.02), 0.5, 2.0)
		if kind == "train":
			_engine.volume_db = -30.0 + minf(v, 12.0) * 2.0
