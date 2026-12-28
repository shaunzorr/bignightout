class_name TransitVehicle
extends Node3D
## A bus or a train. The host drives. Riders walk inside in local space, without physics.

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
var to_pos := Vector3.ZERO
var to_yaw := 0.0
var velocity := Vector3.ZERO
var yaw := 0.0
var game: Node
# Host drive data.
var pts := PackedVector3Array()
var marks: Array = []            # train: station x. bus: [distance, name]
var dist := 0.0
var total := 0.0
var next_mark := 0
var wait := 0.0
var dir := 1.0
var _engine: AudioStreamPlayer3D


func setup(g: Node, i: int, k: String) -> void:
	game = g; tid = i; kind = k
	name = "T%d" % i
	process_physics_priority = -10
	if k == "bus":
		vis.append(VehicleMesh.bus())
		_box(Vector3(2.55, 2.9, 11.0), Vector3(0, 1.65, 0))
	else:
		length = 54.6
		half_w = 1.15
		floor_y = 1.0
		for c in 3:
			var v := VehicleMesh.train_car(c != 1)
			v.position.z = (c - 1) * 18.2
			if c == 2:
				v.rotation.y = PI
			vis.append(v)
		_box(Vector3(2.75, 3.3, 54.4), Vector3(0, 1.75, 0))
	for v in vis:
		add_child(v)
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
	return VehicleMesh.bus_seats() if kind == "bus" else VehicleMesh.train_seats()


func clamp_inside(p: Vector3) -> Vector3:
	var zmax := length * 0.5 - (0.7 if kind == "bus" else 1.6)
	var zmin := -zmax + (1.7 if kind == "bus" else 0.0)
	return Vector3(clampf(p.x, -half_w + 0.35, half_w - 0.35), floor_y, clampf(p.z, zmin, zmax))


## Where a player lands on exit. side: -1 left, 1 right.
func exit_point(local: Vector3) -> Vector3:
	if kind == "bus":
		return global_transform * Vector3(-2.3, 0.15, -3.8)
	# Trains stop at outer platforms.
	var z_out := signf(global_position.z - CityLayout.ZS[CityLayout.RAIL_ROW])
	var p := global_transform * Vector3(0, 0, local.z)
	if doors:
		return Vector3(p.x, CityLayout.PLATFORM_Y + 0.1, CityLayout.ZS[CityLayout.RAIL_ROW] + z_out * 4.6)
	return Vector3(p.x, CityLayout.PLATFORM_Y, CityLayout.ZS[CityLayout.RAIL_ROW] + z_out * 3.75)


func near_door(p: Vector3) -> bool:
	if kind == "bus":
		return p.distance_to(exit_point(Vector3.ZERO)) < 4.2 or absf((global_transform.affine_inverse() * p).x) < 3.2 and absf((global_transform.affine_inverse() * p).z) < 6.5
	var l := global_transform.affine_inverse() * p
	return absf(l.x) < 3.4 and absf(l.z) < length * 0.5 and absf(l.y - floor_y) < 1.2


# ---------------------------------------------------------------- host

func start_bus(offset: float) -> void:
	var path := PackedVector3Array()
	var n := CityLayout.BUS_ROUTE.size()
	var stops: Array = game.layout.bus_stops
	var run := 0.0
	for s in n:
		var a := CityLayout.node_pos(CityLayout.BUS_ROUTE[s])
		var b := CityLayout.node_pos(CityLayout.BUS_ROUTE[(s + 1) % n])
		var c := CityLayout.node_pos(CityLayout.BUS_ROUTE[(s + 2) % n])
		var d := (b - a).normalized()
		var d2 := (c - b).normalized()
		var p0 := a + d * 12.0 + CityLayout.left_of(d) * CityLayout.LANE
		var p1 := b - d * 12.0 + CityLayout.left_of(d) * CityLayout.LANE
		var p2 := b + d2 * 12.0 + CityLayout.left_of(d2) * CityLayout.LANE
		var base := run
		path.append(p0)
		run += p0.distance_to(p1)
		for st: Dictionary in stops:
			if st.seg == s:
				marks.append([base + st.along - 12.0, st.name])
		var ctrl := b + CityLayout.left_of(d) * CityLayout.LANE + CityLayout.left_of(d2) * CityLayout.LANE
		var prev := p1
		path.append(p1)
		for k in range(1, 9):
			var t := k / 9.0
			var q := p1.lerp(ctrl, t).lerp(ctrl.lerp(p2, t), t)
			path.append(q)
			run += prev.distance_to(q)
			prev = q
		run += prev.distance_to(p2)
	path.append(path[0])
	pts = path
	total = run
	marks.sort_custom(func(x: Array, y: Array) -> bool: return x[0] < y[0])
	dist = fposmod(offset * total, total)
	next_mark = 0
	for k in marks.size():
		if marks[k][0] > dist:
			next_mark = k
			break
	_place_bus()


func _place_bus() -> void:
	var p := _at(dist + 3.2)
	var q := _at(dist - 3.2)
	position = (p + q) * 0.5
	var d := p - q
	yaw = atan2(-d.x, -d.z)
	rotation.y = yaw


func _at(s: float) -> Vector3:
	s = fposmod(s, total)
	for k in pts.size() - 1:
		var l := pts[k].distance_to(pts[k + 1])
		if s <= l:
			return pts[k].lerp(pts[k + 1], s / maxf(l, 0.001))
		s -= l
	return pts[0]


func start_train(track: float, station: int, d: float) -> void:
	dir = d
	yaw = -PI * 0.5 * d
	rotation.y = yaw
	position = Vector3(float(CityLayout.STATIONS[station][1]), CityLayout.DECK_Y, CityLayout.ZS[CityLayout.RAIL_ROW] + track * CityLayout.TRACK)
	next_mark = station
	wait = 10.0
	stop_name = CityLayout.STATIONS[station][0]
	set_doors(true)


func drive(delta: float) -> void:
	var p0 := position
	if kind == "train":
		_drive_train(delta)
	else:
		_drive_bus(delta)
	velocity = (position - p0) / delta


func _drive_train(delta: float) -> void:
	if wait > 0.0:
		wait -= delta
		speed = 0.0
		if wait <= 0.0:
			set_doors(false)
			next_mark += int(dir)
			if next_mark < 0 or next_mark >= CityLayout.STATIONS.size():
				dir = -dir
				next_mark += int(dir) * 2
			stop_name = CityLayout.STATIONS[next_mark][0]
		return
	var tx := float(CityLayout.STATIONS[next_mark][1])
	var gap := absf(tx - position.x)
	var v_max := sqrt(2.0 * 1.6 * maxf(gap - 0.05, 0.0)) + 0.15
	speed = minf(move_toward(speed, 24.0, delta * 1.7), v_max)
	position.x = move_toward(position.x, tx, speed * delta)
	if gap < 0.12:
		wait = 14.0
		speed = 0.0
		set_doors(true)


func _drive_bus(delta: float) -> void:
	if wait > 0.0:
		wait -= delta
		speed = 0.0
		if wait <= 0.0:
			set_doors(false)
			next_mark = (next_mark + 1) % marks.size()
			stop_name = marks[next_mark][1]
		return
	stop_name = marks[next_mark][1]
	var gap := fposmod(float(marks[next_mark][0]) - dist, total)
	if gap > total - 5.0:
		gap = 0.0
	var turn := absf(wrapf(_yaw_at(dist + 9.0) - yaw, -PI, PI))
	var v_max := minf(15.0 if turn < 0.12 else 5.0, sqrt(2.0 * 2.2 * gap) + 0.2)
	var fwd := -global_basis.z
	var clear: float = game.clear_ahead(global_position + fwd * 5.5, fwd, 1.5, 16.0, self)
	v_max = minf(v_max, maxf(0.0, (clear - 2.0) * 1.1))
	if clear < 15.0 and v_max < 0.3 and randf() < delta * 0.4:
		game.ev("sfx", ["horn_bus", global_position])
	speed = move_toward(speed, v_max, delta * (2.0 if v_max > speed else 7.0))
	dist = fposmod(dist + speed * delta, total)
	_place_bus()
	if gap < 0.4:
		wait = 9.0
		speed = 0.0
		set_doors(true)


func _yaw_at(s: float) -> float:
	var d := _at(s + 1.0) - _at(s - 1.0)
	return atan2(-d.x, -d.z)


func eta() -> float:
	return wait


# ---------------------------------------------------------------- both

func client_move(delta: float) -> void:
	var p0 := position
	to_pos += velocity * delta
	if position.distance_squared_to(to_pos) > 400.0:
		position = to_pos
		yaw = to_yaw
	else:
		position = position.lerp(to_pos, minf(1.0, delta * 8.0))
		yaw = lerp_angle(yaw, to_yaw, minf(1.0, delta * 8.0))
	rotation.y = yaw
	speed = (position - p0).length() / delta


func _process(_d: float) -> void:
	if _engine:
		_engine.pitch_scale = clampf(0.7 + speed * (0.05 if kind == "bus" else 0.02), 0.5, 2.0)
		if kind == "train":
			_engine.volume_db = -30.0 + minf(speed, 12.0) * 2.0
