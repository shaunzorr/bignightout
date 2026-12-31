class_name Player
extends CharacterBody3D
## One player. The owner simulates movement. Other peers interpolate.

const NET_BYTES := 16
const WALK := 3.7
const RUN := 6.7

var game: Game
var pid := 1
var nick := ""
var index := 0
var local := false
var model: CharacterModel
var tag: Label3D
var shape: CollisionShape3D
var yaw := 0.0
var speed := 0.0
var local_pos := Vector3.ZERO     # inside a bus or train
var sitting := -1
var team_offer: Array = []

# Local control.
var cam: Camera3D
var arm: SpringArm3D
var cam_yaw := 0.0
var cam_pitch := -0.12
var first_person := false
var ride_outside := false
var sens := 0.0024
var stamina := 1.0
var prompts: Array[Dictionary] = []
var hold_t := 0.0
var hold_key := ""
var mouse_idle := 0.0
var spectate := 0
var _send_t := 0.0
var _car_t := 0.0
var _scan_t := 0.0
var _step_t := 0.0
var _hit_cool := 0.0
var _river_cool := 0.0
var _sick_t := 40.0
var _sick := 0.0
var _fall_v := 0.0
var _t := 0.0
var _wish := Vector3.ZERO
var _last_car := -1
var _last_ride := -1
var _air := false
var _ground := true
var _to_pos := Vector3.ZERO
var _to_yaw := 0.0
var _pose_flags := 0
var _punch_cool := 0.0
var bot: Callable                 # tests drive the player through this


func setup(g: Game, id: int, n: String, k: int) -> void:
	game = g; pid = id; nick = n; index = k
	name = "P%d" % id
	local = id == g.me
	collision_layer = 2
	collision_mask = 1 | 4 | 8
	platform_floor_layers = 0
	floor_max_angle = 0.87
	floor_snap_length = 0.25
	shape = CollisionShape3D.new()
	var s := CapsuleShape3D.new()
	s.radius = 0.32; s.height = 1.75
	shape.shape = s
	shape.position.y = 0.88
	add_child(shape)
	model = CharacterModel.new()
	add_child(model)
	model.setup(k * 37 + 11, "player")
	position = g.layout.spawn_point(k)
	_to_pos = position
	tag = Label3D.new()
	tag.text = n
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 44
	tag.pixel_size = 0.005
	tag.outline_size = 12
	tag.position.y = 2.1
	tag.visibility_range_end = 45.0
	tag.visible = not local
	add_child(tag)


func _ready() -> void:
	if local:
		arm = SpringArm3D.new()
		arm.top_level = true
		arm.collision_mask = 1
		var sp := SphereShape3D.new()
		sp.radius = 0.2
		arm.shape = sp
		add_child(arm)
		cam = Camera3D.new()
		cam.fov = 72
		cam.far = 1500
		cam.near = 0.08
		arm.add_child(cam)
		cam.current = true
		var ear := AudioListener3D.new()
		cam.add_child(ear)
		ear.make_current()
	else:
		Voice.register_speaker(pid, model.head)


func state() -> Dictionary:
	return game.st[pid]


func world_pos() -> Vector3:
	return global_position


func teleport(p: Vector3) -> void:
	global_position = p
	_to_pos = p
	velocity = Vector3.ZERO
	_fall_v = 0.0
	reset_physics_interpolation()


func shove(v: Vector3, dmg: float) -> void:
	velocity += v
	if local:
		game.hud.hurt(clampf(dmg / 40.0, 0.2, 1.0))
		Sfx.play("hurt", -6.0)


func on_state() -> void:
	var s := state()
	var busy: bool = s.car >= 0 or s.ride >= 0
	shape.disabled = busy or s.state == "home"
	visible = s.state != "home"
	if s.car != _last_car:
		if s.car < 0:
			rotation = Vector3.ZERO
			model.position = Vector3.ZERO
			model.rotation = Vector3.ZERO
		elif local and game.cars.has(s.car):
			cam_yaw = game.cars[s.car].node.global_rotation.y
			cam_pitch = -0.2
		_last_car = s.car
	if s.ride != _last_ride:
		if s.ride >= 0:
			var t := game.transit[s.ride]
			local_pos = t.clamp_inside(t.local_from_world(global_position))
			_to_pos = local_pos
			_prev_yaw = t.yaw_at(local_pos)
			if local:
				cam_yaw = _prev_yaw
		sitting = -1
		rotation = Vector3.ZERO
		_last_ride = s.ride
	model.set_first_person(local and _fp())
	tag.modulate = Color.WHITE if s.team == 0 else Game.TEAM_COLORS[(int(s.team) - 1) % 4]
	if not local and game.st.has(game.me):
		Voice.set_radio(pid, game.same_team(pid, game.me) and pid != game.me and game.find_item(pid, "phone") >= 0 and game.find_item(game.me, "phone") >= 0)


func _fp() -> bool:
	var s := state()
	if s.state != "ok":
		return false
	return (s.ride >= 0 and not ride_outside) or (s.ride < 0 and first_person)


# ---------------------------------------------------------------- input

func _unhandled_input(e: InputEvent) -> void:
	if not local or not game.running:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		cam_yaw -= e.relative.x * sens
		cam_pitch = clampf(cam_pitch - e.relative.y * sens, -1.35, 1.2)
		mouse_idle = 0.0
	elif e.is_action_pressed("camera"):
		if state().ride >= 0:
			ride_outside = not ride_outside
		else:
			first_person = not first_person
		model.set_first_person(_fp())
	elif e.is_action_pressed("punch") and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if state().state == "home":
			spectate += 1
		elif state().state == "ok" and not game.in_vehicle(pid):
			punch()
	elif e.is_action_pressed("horn") and state().car >= 0 and state().seat == 0:
		var c: CarEntry = game.cars[state().car]
		if c.style == "police":
			c.node.siren = not c.node.siren
		else:
			game.req("horn")
	elif e.is_action_pressed("team"):
		var o := _look_player(8.0)
		if o:
			game.req("team", [o])
	elif e.is_action_pressed("give"):
		var o := _look_player(4.0)
		if o:
			game.req("give", ["player", o])
		else:
			var n := _near_npc(4.0, "junkie")
			if n:
				game.req("give", ["npc", n.id])
	elif e.is_action_pressed("drop"):
		game.req("drop", [game.hud.selected])
	else:
		for k in Items.MAX:
			if e.is_action_pressed("slot%d" % (k + 1)):
				var items: Array = state().items
				if k < items.size() and Items.INFO[items[k][0]].has("use") and state().state == "ok":
					game.req("use", [k])
				game.hud.selected = k


func punch() -> void:
	if _punch_cool > 0.0 or _sick > 0.0:
		return
	_punch_cool = 0.36
	model.punch()
	Sfx.play_at("punch", global_position, -4.0)
	yaw = cam_yaw
	game.req("punch", [Vector3(-sin(cam_yaw), 0, -cos(cam_yaw))])


func _look_player(r: float) -> int:
	var best := 0
	var bd := 0.6
	var f := Vector3(-sin(cam_yaw), 0, -cos(cam_yaw))
	for o: int in game.players:
		if o == pid or game.st[o].state == "home":
			continue
		var d: Vector3 = game.players[o].world_pos() - global_position
		if d.length() < r and d.normalized().dot(f) > bd:
			bd = d.normalized().dot(f); best = o
	return best


func _near_npc(r: float, kind: String) -> Npc:
	var best: Npc = null
	for n: Npc in game.npcs.values():
		if n.kind == kind and n.model.pose != "downed" and n.global_position.distance_to(global_position) < r:
			r = n.global_position.distance_to(global_position); best = n
	return best


func _axis() -> Vector2:
	if bot.is_valid():
		return bot.call("axis")
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return Vector2.ZERO
	return Input.get_vector("left", "right", "forward", "back")


func _held(a: String) -> bool:
	if bot.is_valid():
		return bot.call(a)
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed(a)


# ---------------------------------------------------------------- simulation

func _physics_process(delta: float) -> void:
	if not game.running:
		return
	var s := state()
	_t += delta
	if s.state == "home":
		if local:
			_spectate(delta)
		return
	if s.car >= 0 and game.cars.has(s.car):
		_in_car(s, delta)
	elif s.ride >= 0:
		_in_transit(s, delta)
	elif local:
		_on_foot(s, delta)
	else:
		if global_position.distance_squared_to(_to_pos) > 100.0:
			global_position = _to_pos
		global_position = global_position.lerp(_to_pos, minf(1.0, delta * 12.0))
		yaw = lerp_angle(yaw, _to_yaw, minf(1.0, delta * 12.0))
		model.rotation.y = yaw
		model.on_ground = _pose_flags & 1
		_pose(s, false)
	model.speed = speed
	model.drunk = clampf((s.drunk - 15.0) / 75.0, 0.0, 1.0)
	if local:
		_local_common(s, delta)


func _pose(s: Dictionary, sit: bool) -> void:
	if s.state == "down":
		model.pose = "downed"
	elif s.state == "jail":
		model.pose = "cuffed"
	else:
		model.pose = "sit" if sit else "normal"


func _on_foot(s: Dictionary, delta: float) -> void:
	var ax := _axis()
	var dr := clampf((s.drunk - 15.0) / 75.0, 0.0, 1.0)
	var can: bool = s.state == "ok" and _sick <= 0.0
	if s.state == "jail":
		can = true
	var wish := Vector3(ax.x, 0, ax.y).rotated(Vector3.UP, cam_yaw)
	if ax.length() > 0.1 and dr > 0.05:
		wish = wish.rotated(Vector3.UP, dr * 0.55 * sin(_t * 1.3) + dr * 0.3 * sin(_t * 0.47 + 2.0))
	if not can:
		wish = Vector3.ZERO
	var sprint: bool = _held("sprint") and stamina > 0.02 and ax.length() > 0.1 and s.state == "ok"
	var boost: float = 1.0 if game.clock > s.get("coffee", 0.0) else 0.3
	stamina = clampf(stamina + (-delta * 0.11 * boost if sprint else delta * 0.13), 0.0, 1.0)
	var v := RUN if sprint else WALK
	if s.hp < 30.0:
		v *= 0.8
	_wish = _wish.lerp(wish, minf(1.0, delta * lerpf(14.0, 3.2, dr)))
	var accel := 30.0 if is_on_floor() else 7.0
	velocity.x = move_toward(velocity.x, _wish.x * v, accel * delta)
	velocity.z = move_toward(velocity.z, _wish.z * v, accel * delta)
	velocity.y -= 20.0 * delta
	if is_on_floor() and can and s.state == "ok" and _held("jump"):
		velocity.y = 6.9
	_fall_v = minf(_fall_v, velocity.y)
	move_and_slide()
	if s.state == "jail":
		var c := game.police_at
		if Vector2(global_position.x - c.x, global_position.z - c.z).length() > 4.5:
			global_position = c
	if Roads.lost(global_position):
		teleport(Roads.back_on_pavement(global_position))
	if is_on_floor():
		if _fall_v < -12.5 and not Roads.in_water(global_position):
			game.req("fall", [(-_fall_v - 12.0) * 9.0])
		_fall_v = 0.0
	speed = Vector2(velocity.x, velocity.z).length()
	if speed > 0.4:
		yaw = lerp_angle(yaw, atan2(-velocity.x, -velocity.z), minf(1.0, delta * 11.0))
	model.rotation.y = yaw
	model.on_ground = is_on_floor()
	_pose(s, false)
	_step_t -= delta * speed
	if _step_t <= 0.0 and is_on_floor() and speed > 1.0:
		_step_t = 1.75
		Sfx.play_at("footstep", global_position, -14.0, 1.0, 18.0)
	# Vehicles that hit the player.
	_hit_cool -= delta
	if _hit_cool <= 0.0 and s.state == "ok":
		for e: CarEntry in game.cars.values():
			if e.mode == "parked":
				continue
			var ev := e.velocity()
			if ev.length() > 4.0:
				_check_hit(e.node.global_transform.affine_inverse() * global_position, ev, Vector2(1.15, 2.6), e.seats[0])
		for t in game.transit:
			if t.speed > 3.0:
				_check_hit(t.local_from_world(global_position), t.velocity, Vector2(1.5, t.length * 0.5 + 0.3), 0)


## l = the player in vehicle space.
func _check_hit(l: Vector3, v: Vector3, half: Vector2, by: int) -> void:
	if absf(l.x) > half.x or absf(l.z) > half.y or l.y > 1.6 or l.y < -1.5:
		return
	_hit_cool = 1.0
	velocity = v * 0.75 + Vector3(0, 4.0, 0)
	global_position += Vector3(0, 0.1, 0)
	Sfx.play_at("hit", global_position, 2.0)
	game.hud.hurt(1.0)
	game.req("runover", [(v.length() - 2.5) * 5.5, by])


func _in_car(s: Dictionary, delta: float) -> void:
	var e: CarEntry = game.cars[s.car]
	var c := e.node
	var seats := VehicleMesh.car_seats(e.style)
	var sp: Vector3 = seats[mini(s.seat, seats.size() - 1)]
	var drv: bool = s.seat == 0
	global_transform = c.global_transform * Transform3D(Basis.IDENTITY, sp - Vector3(0, CharacterModel.DRIVE_SEAT_Y, 0))
	model.rotation = Vector3.ZERO
	model.pose = "drive"
	model.on_ground = true
	speed = 0.0
	if not local or not drv:
		return
	var ax := _axis()
	c.in_throttle = 0.0 if e.flat else -ax.y
	c.in_steer = -ax.x
	c.in_handbrake = _held("jump")
	c.driver_drunk = clampf((s.drunk - 15.0) / 75.0, 0.0, 1.0)
	_car_t -= delta
	if _car_t <= 0.0:
		_car_t = 0.05
		e.last = c.net_state()
		if game.players.size() > 1:
			game._cs.rpc(e.id, e.last)
	if Roads.lost(c.global_position):
		c.put(Roads.back_on_road(c.global_position))
	if c.global_position.y < CityLayout.WATER_Y - 0.6:
		_drown()


func _in_transit(s: Dictionary, delta: float) -> void:
	var t := game.transit[s.ride]
	var ty := t.yaw_at(local_pos)
	if local:
		var ax := _axis()
		var w := Vector3(ax.x, 0, ax.y).rotated(Vector3.UP, cam_yaw - ty)
		if ax.length() > 0.1:
			sitting = -1
		if sitting >= 0:
			local_pos = t.seats()[sitting]
			speed = 0.0
		else:
			local_pos = t.clamp_inside(local_pos + w * 2.6 * delta)
			speed = 2.6 * ax.length()
		if ax.length() > 0.1:
			yaw = lerp_angle(yaw, atan2(-w.x, -w.z), delta * 9.0)
		if sitting >= 0:
			yaw = _seat_yaw(t)
		cam_yaw += wrapf(ty - _prev_yaw, -PI, PI)
		_prev_yaw = ty
	else:
		local_pos = local_pos.lerp(_to_pos, minf(1.0, delta * 10.0))
		yaw = lerp_angle(yaw, _to_yaw, delta * 10.0)
		sitting = 0 if _pose_flags & 2 else -1
	global_transform = Transform3D(t.basis_at(local_pos), t.world_from_local(local_pos - Vector3(0, CharacterModel.SIT_SEAT_Y if sitting >= 0 else 0.0, 0)))
	model.rotation = Vector3(0, yaw, 0)
	model.on_ground = true
	_pose(s, sitting >= 0)


var _prev_yaw := 0.0


func _seat_yaw(t: TransitVehicle) -> float:
	if t.kind == "bus":
		return 0.0
	return PI * 0.5 if local_pos.x > 0 else -PI * 0.5


func _drown() -> void:
	if _river_cool <= 0.0:
		_river_cool = 3.0
		game.req("river")


func _local_common(s: Dictionary, delta: float) -> void:
	_punch_cool -= delta
	_river_cool -= delta
	mouse_idle += delta
	Voice.transmit = Input.is_action_pressed("voice")
	if Roads.in_water(global_position) and s.car < 0 and s.ride < 0:
		_drown()
	# Vomit.
	_sick = maxf(0.0, _sick - delta)
	if s.drunk > 62.0 and s.state == "ok" and s.car < 0:
		_sick_t -= delta * (s.drunk / 70.0)
		if _sick_t <= 0.0:
			_sick_t = randf_range(45.0, 80.0)
			_sick = 1.3
			game.req("vomit")
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.12
		_scan(s)
	_use_prompts(delta)
	_send_t -= delta
	if _send_t <= 0.0 and game.players.size() > 1:
		_send_t = 0.05
		var b := PackedByteArray()
		b.resize(NET_BYTES)
		var p := local_pos if s.ride >= 0 else global_position
		b.encode_float(0, p.x); b.encode_float(4, p.y); b.encode_float(8, p.z)
		b.encode_u16(12, int(fposmod(yaw, TAU) / TAU * 65535.0))
		b[14] = clampi(int(speed * 25.0), 0, 255)
		b[15] = (1 if model.on_ground else 0) | (2 if sitting >= 0 else 0)
		game._ps.rpc(b)


func net_receive(b: PackedByteArray) -> void:
	var p := Vector3(b.decode_float(0), b.decode_float(4), b.decode_float(8))
	if not p.is_finite() or p.length() > 4000.0:
		return
	_to_pos = p
	_to_yaw = b.decode_u16(12) / 65535.0 * TAU
	speed = b[14] / 25.0
	_pose_flags = b[15]


# ---------------------------------------------------------------- camera

func _process(delta: float) -> void:
	if not local or cam == null or not game.running:
		return
	var s := state()
	if s.state == "home":
		return
	var dr := clampf((s.drunk - 15.0) / 75.0, 0.0, 1.0)
	var at := global_position + Vector3(0, 1.62, 0)
	var length := 3.3
	var side := 0.45
	if s.car >= 0 and game.cars.has(s.car):
		var c: Car = game.cars[s.car].node
		at = c.global_position + Vector3(0, 1.55, 0)
		length = 6.2
		side = 0.0
		if first_person:
			at = global_transform * Vector3(0, 1.02, -0.12)
			length = 0.0
		var v: float = c.velocity().length()
		cam.fov = lerpf(cam.fov, 72.0 + minf(v, 45.0) * 0.45, delta * 4.0)
		if mouse_idle > 1.2 and v > 3.0:
			cam_yaw = lerp_angle(cam_yaw, c.global_rotation.y, delta * 2.6)
			cam_pitch = lerpf(cam_pitch, -0.16, delta * 1.5)
	elif s.ride >= 0:
		if ride_outside:
			at = game.transit[s.ride].world_from_local(local_pos * Vector3(0, 0, 1)) + Vector3(0, 3.0, 0)
			length = 15.0
			side = 0.0
		else:
			at = global_position + Vector3(0, 1.2 + CharacterModel.SIT_SEAT_Y if sitting >= 0 else 1.62, 0)
			length = 0.0
		cam.fov = lerpf(cam.fov, 72.0, delta * 4.0)
	else:
		cam.fov = lerpf(cam.fov, 72.0 + (6.0 if speed > 5.0 else 0.0), delta * 5.0)
		if s.state == "down":
			at = global_position + Vector3(0, 0.7, 0)
		if first_person and s.state == "ok":
			length = 0.0
	var roll := dr * 0.07 * sin(_t * 0.9)
	var pit := cam_pitch + dr * 0.035 * sin(_t * 0.7 + 1.0)
	arm.global_transform = Transform3D(Basis.from_euler(Vector3(pit, cam_yaw + dr * 0.04 * sin(_t * 0.6), 0)), at)
	if length > 0.0 and side > 0.0:
		arm.global_position += arm.global_basis.x * side
	arm.spring_length = length
	arm.collision_mask = 1 if length > 0.0 else 0
	cam.rotation.z = roll
	_cam_above_ground()


## The terrain has one side only: keep the camera over it.
func _cam_above_ground() -> void:
	var c := cam.global_position
	var g := CityLayout.height(c.x, c.z)
	if c.y < g + 0.25 and global_position.y > CityLayout.height(global_position.x, global_position.z) - 1.0:
		c.y = g + 0.25
		cam.global_position = c


func _spectate(delta: float) -> void:
	var list := []
	for o: int in game.players:
		if o != pid and game.st[o].state != "home":
			list.append(o)
	if list.is_empty():
		arm.global_transform = Transform3D(Basis.from_euler(Vector3(-0.2, _t * 0.1, 0)), game.layout.homes[state().get("in_house", state().home)].pos + Vector3(0, 6, 0))
		arm.spring_length = 14.0
		return
	var t: Player = game.players[list[spectate % list.size()]]
	arm.global_transform = Transform3D(Basis.from_euler(Vector3(cam_pitch, cam_yaw, 0)), t.global_position + Vector3(0, 1.8, 0))
	arm.spring_length = 6.0
	game.hud.spectating = t.nick


# ---------------------------------------------------------------- interaction

func _add(key: String, text: String, action: String, data: Array, hold := 0.0) -> void:
	for p in prompts:
		if p.key == key:
			return
	prompts.append({"key": key, "text": text, "action": action, "data": data, "hold": hold})


func _scan(s: Dictionary) -> void:
	prompts.clear()
	if s.state != "ok" or _sick > 0.0:
		return
	var p := global_position
	if s.car >= 0:
		_add("F", "Get out", "exit", [])
		return
	if s.ride >= 0:
		var t := game.transit[s.ride]
		_add("F", "Get off" if t.speed < 3.0 else "JUMP OFF (it will hurt)", "alight", [], 0.0 if t.speed < 3.0 else 1.0)
		if sitting < 0:
			var seats := t.seats()
			var best := 0.95
			for k in seats.size():
				var d := Vector2(seats[k].x - local_pos.x, seats[k].z - local_pos.z).length()
				if d < best:
					best = d
					prompts = prompts.filter(func(q: Dictionary) -> bool: return q.key != "E")
					_add("E", "Sit down", "_sit", [k])
		return
	# Other players.
	for o: int in game.players:
		if o == pid:
			continue
		var os: Dictionary = game.st[o]
		var d := p.distance_to(game.players[o].world_pos())
		if os.state == "down" and d < 2.4:
			_add("E", "Help %s up" % game.players[o].nick, "revive", [o], 3.0)
			_add("R", "Rob %s" % game.players[o].nick, "rob", [o], 1.8)
		elif os.state == "jail" and d < 4.0:
			_add("E", "Bail out %s (£5)" % game.players[o].nick, "bail", [o], 1.0)
	# Home doors.
	for h in game.layout.homes.size():
		var hd: Dictionary = game.layout.homes[h]
		if p.distance_to(hd.door) > 2.4:
			continue
		for o: int in game.st:
			if game.st[o].home == h and game.same_team(pid, o):
				if game.find_item(pid, "house_key", h) >= 0:
					_add("E", "Go home" if o == pid else "Crash at %s's" % game.players[o].nick, "home", [h, false])
				else:
					_add("E", "Break the window (no key)", "home", [h, true], 7.0)
	# Things on the ground.
	var bd := 1.9
	var bid := -1
	for id: int in game.pickups:
		var d: float = p.distance_to(game.pickups[id].pos)
		if d < bd:
			bd = d; bid = id
	if bid >= 0:
		_add("E", "Take: %s" % Items.title(game.pickups[bid].item), "pick", [bid])
	# Shops.
	for k in CityLayout.shops.size():
		var sh: Dictionary = CityLayout.shops[k]
		if p.distance_to(sh.pos) < 3.2:
			match String(sh.type):
				"kebab": _add("E", "Buy a kebab (£3.50)", "shop", [k])
				"offy": _add("E", "Buy water (£1.50)", "shop", [k])
				"atm": _add("E", "Take out £10", "shop", [k], 2.0)
				"ticket": _add("E", "Buy a day ticket (£4)", "shop", [k])
				"taxi": _add("E", "Taxi home: pay £5. Pot £%.0f of £%.0f" % [game.pots.get(k, 0.0), game.taxi_fare()], "shop", [k], 0.4)
	# Transit.
	for t in game.transit:
		if t.doors and t.near_door(p):
			var fare := "ticket" if game.find_item(pid, "ticket") >= 0 else ("£2" if t.kind == "bus" else "£3")
			_add("F", "Get on the %s (%s)" % [t.kind, fare], "board", [t.tid])
	# Cars.
	var best: CarEntry = null
	bd = 3.6
	for e: CarEntry in game.cars.values():
		var d := p.distance_to(e.node.global_position)
		if d < bd:
			bd = d; best = e
	if best:
		var name_s := best.style.capitalize()
		var key: bool = game.find_item(pid, "car_key", best.id) >= 0
		var behind := (best.node.global_transform.affine_inverse() * p).z > 1.6
		if best.flat and behind and best.mode == "player":
			_add("E", "Push start", "push", [best.id], 3.0)
		if best.mode == "traffic" or best.mode == "police":
			if best.velocity().length() < 5.0:
				_add("F", "Steal the %s" % name_s, "enter", [best.id, true], 0.7)
		elif best.seats[0] != 0:
			_add("F", "Get in as passenger", "enter", [best.id, false])
		elif best.locked and not key:
			_add("F", "Break in: %s" % name_s, "hotwire", [best.id], 5.0)
		else:
			_add("F", "Drive the %s" % name_s, "enter", [best.id, true])


func _use_prompts(delta: float) -> void:
	var active := ""
	for q in prompts:
		var act: String = {"E": "interact", "F": "vehicle", "R": "rob"}[q.key]
		if q.hold <= 0.0:
			if Input.is_action_just_pressed(act) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
				do_prompt(q)
				return
		elif _held(act):
			active = q.key
			if hold_key != q.key:
				hold_key = q.key
				hold_t = 0.0
			hold_t += delta / q.hold
			if hold_t >= 1.0:
				hold_t = -0.5
				do_prompt(q)
				return
	if active == "":
		hold_key = ""
		hold_t = 0.0


func do_prompt(q: Dictionary) -> void:
	if q.action == "_sit":
		sitting = q.data[0]
	else:
		game.req(q.action, q.data)
	prompts.clear()
	_scan_t = 0.25
