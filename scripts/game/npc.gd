class_name Npc
extends CharacterBody3D
## Street people. The host runs the AI. Clients interpolate snapshots.

const KINDS: Array[String] = ["civilian", "junkie", "mugger", "police", "bouncer", "dancer", "driver"]
const LINES := {
	"civilian": ["Wheeey!", "Is that my kebab?", "Taxi! TAXI!", "I love you, mate.", "Where's Karen gone?", "One more pub!", "I'm never drinking again.", "Have you seen my shoe?"],
	"tourist": ["Excuse me, where is the pier?", "Is the beach open at night?", "Which way to Club Regret?", "Smile! One more photo.", "They said it would be sunny."],
	"junkie": ["Spare some change, pal?", "Got 50p for the bus?", "Oi, come 'ere a sec.", "I just need two quid.", "Gizza quid!"],
	"junkie_mad": ["Give it 'ere!", "You think you're better than me?", "RAAAH!"],
	"mugger": ["Phone. Wallet. NOW.", "Don't be a hero.", "Nice pockets."],
	"mugger_flee": ["Cheers, mug!", "Ha ha, see ya!"],
	"police": ["Oi! Stop right there!", "You're nicked, sunshine!", "Evening all. STOP!"],
	"bouncer": ["You're barred.", "Not in those trainers.", "Out. NOW."],
	"driver": ["MY CAR!", "You muppet! Look what you did!", "I'm calling my lawyer!"],
	"hurt": ["Ow! What the hell?", "Help! POLICE!", "Leave it out!"],
}

var game: Node                 # Game
var id := 0
var kind := "civilian"
var look := 0
var model: CharacterModel
var state := "walk"
var hp := 100.0
var target := 0                # peer id
var yaw := 0.0
var speed := 0.0
var goal := Vector3.ZERO
var home := Vector3.ZERO
var timer := 0.0
var cool := 0.0
var loot: Array = []           # stolen item, or cash
var seen_at := 0.0             # clients: time of the last snapshot
var to_pos := Vector3.ZERO
var to_yaw := 0.0
var _say: Label3D
var _say_t := 0.0
var _stuck := 0.0
var face := PI                 # bouncers look this way
var tourist := false
# Walk on the pavement: metres `at` along edge `edge` in the travel direction. side +1 = left of it.
var edge := -1
var fwd := true
var side := 1.0
var at := 0.0
var way: Array[Vector3] = []
var _dry := true


func setup(g: Node, i: int, k: String, l: int, p: Vector3) -> void:
	game = g; id = i; kind = k; look = l
	name = "N%d" % i
	collision_layer = 4
	collision_mask = 1 | 8
	floor_max_angle = 0.9
	var c := CollisionShape3D.new()
	var s := CapsuleShape3D.new()
	s.radius = 0.32; s.height = 1.75
	c.shape = s
	c.position.y = 0.88
	add_child(c)
	model = CharacterModel.new()
	add_child(model)
	model.setup(l, k)
	position = p
	home = p; to_pos = p; goal = p
	state = {"junkie": "idle", "mugger": "lurk", "bouncer": "guard", "dancer": "dance"}.get(k, "walk")
	if k == "dancer":
		model.pose = "dance"
	yaw = randf() * TAU


func say(text: String) -> void:
	if _say == null:
		_say = Label3D.new()
		_say.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_say.position.y = 2.15
		_say.font_size = 40
		_say.pixel_size = 0.0055
		_say.outline_size = 12
		_say.no_depth_test = false
		_say.visibility_range_end = 30.0
		add_child(_say)
	_say.text = text
	_say.visible = true
	_say_t = 3.0


func bark(group: String) -> void:
	var a: Array = LINES[group]
	game.ev("say", [id, a[randi() % a.size()]])


func _process(delta: float) -> void:
	if _say_t > 0.0:
		_say_t -= delta
		if _say_t <= 0.0:
			_say.visible = false
	if not game.hosting:
		var d := to_pos - position
		if d.length_squared() > 64.0:
			position = to_pos
		else:
			position += d * minf(1.0, delta * 9.0)
		yaw = lerp_angle(yaw, to_yaw, minf(1.0, delta * 9.0))
	rotation.y = yaw
	model.speed = speed


## The spawner puts the walker on a pavement: t metres from a on side s (left of a -> b = +1).
func start_walk(id_edge: int, forward: bool, s: float, t: float) -> void:
	edge = id_edge
	fwd = forward
	side = s if forward else -s
	at = t if forward else CityLayout.edges[edge].length - t
	goal = global_position


func pose_index() -> int:
	return CharacterModel.POSES.find(model.pose)


# ---------------------------------------------------------------- host AI

func hurt(dmg: float, by: int, push := Vector3.ZERO) -> void:
	if state == "down":
		return
	hp -= dmg
	velocity += push
	game.ev("sfx", ["hit", global_position])
	if hp <= 0.0:
		state = "down"
		timer = 28.0
		speed = 0.0
		model.pose = "downed"
		if by and kind != "junkie" and kind != "mugger":
			game.crime(by, 2 if kind == "police" else 1, global_position, "GBH")
		if not loot.is_empty():
			game.drop_item(loot, global_position)
			loot = []
		elif randf() < 0.6:
			game.drop_item(["cash", snappedf(randf_range(1.0, 7.0), 0.5)], global_position)
		return
	if by == 0:
		return
	target = by
	match kind:
		"civilian", "dancer":
			state = "fight" if randf() < 0.3 else "flee"
			model.pose = "normal"
			timer = 12.0
			bark("hurt")
			game.crime(by, 1, global_position, "Assault")
		"police":
			state = "chase"
			game.crime(by, 2, global_position, "Assaulting an officer", true)
		"mugger":
			if state != "flee":
				state = "fight"
			timer = 15.0
		_:
			state = "fight"
			timer = 18.0
			if kind == "bouncer":
				bark("bouncer")


func think(delta: float) -> void:
	## Called on the host at 10 Hz.
	cool -= delta
	timer -= delta
	# Nobody walks into the water.
	var speed_was := speed
	_dry = true
	if global_position.y < 2.0:
		var step := global_position + (goal - global_position).limit_length(1.5)
		_dry = CityLayout.height(step.x, step.z) > 0.25 or CityLayout.height(step.x, step.z) > CityLayout.height(global_position.x, global_position.z)
	elif speed_was > 0.05 and Roads.near_river(global_position):
		var step := global_position + (goal - global_position).limit_length(1.5)
		var ray := PhysicsRayQueryParameters3D.create(step + Vector3(0, 1.5, 0), step - Vector3(0, 2.5, 0), 1)
		_dry = not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()
	var t: Player = game.players.get(target)
	var tp := t.world_pos() if t else Vector3.ZERO
	var gap := global_position.distance_to(tp) if t else 9999.0
	var ok: bool = t != null and game.st[target].state == "ok"
	speed = 0.0
	match state:
		"down":
			if timer <= 0.0:
				game.remove_npc(id)
			return
		"dance":
			return
		"guard":
			return
		"walk":
			_follow(1.35 if kind != "police" else 1.6, Vector3.INF)
			if kind == "police":
				_police_look()
			elif randf() < 0.0025:
				bark("tourist" if tourist else "civilian")
		"idle":
			if kind == "junkie":
				_find_target(13.0)
				if target:
					state = "beg"
					timer = 14.0
					bark("junkie")
				elif randf() < 0.01:
					goal = home + Vector3(randf_range(-6, 6), 0, randf_range(-6, 6))
				elif global_position.distance_to(goal) > 1.2:
					speed = 0.9
		"beg":
			if not ok or gap > 26.0 or game.in_vehicle(target):
				_calm()
			else:
				goal = tp
				speed = 2.4 if gap > 1.9 else 0.0
				if gap < 3.0 and cool <= 0.0:
					game.ev_to(target, "beg", [id])
					cool = 5.0
				if timer <= 0.0:
					if randf() < 0.65:
						state = "fight"
						timer = 14.0
						bark("junkie_mad")
					else:
						_calm()
		"lurk":
			_find_target(24.0)
			if target:
				state = "stalk"
				timer = 25.0
		"stalk":
			if not ok or gap > 45.0 or timer <= 0.0 or game.in_vehicle(target):
				_calm()
			else:
				goal = tp
				speed = 5.9 if gap < 12.0 else 2.6
				if gap < 12.0 and cool <= 0.0:
					bark("mugger")
					cool = 6.0
				if gap < 1.5:
					game.mug(target, self)
					state = "flee"
					timer = 40.0
					bark("mugger_flee")
		"fight":
			if not ok or gap > 32.0 or timer <= 0.0 or game.in_vehicle(target):
				_calm()
			else:
				goal = tp
				speed = 4.3 if gap > 1.25 else 0.0
				if gap < 1.5 and cool <= 0.0:
					cool = 1.15
					game.ev("npunch", [id])
					game.damage(target, {"junkie": 9.0, "bouncer": 20.0, "mugger": 13.0}.get(kind, 7.0), 0, (tp - global_position).normalized() * 3.0, "beaten up by a %s" % kind)
		"flee":
			_follow(5.4 if kind == "mugger" else 4.6, tp if t else Vector3.INF)
			if timer <= 0.0 or gap > 90.0:
				if kind == "mugger" and not loot.is_empty():
					game.remove_npc(id)
				else:
					_calm()
		"chase":
			if t == null or game.st[target].wanted <= 0 or game.st[target].state in ["jail", "home"]:
				_calm()
			elif gap > 75.0:
				_calm()
			else:
				goal = tp
				speed = 6.1 if gap > 1.3 else 0.0
				if cool <= 0.0 and gap < 25.0:
					bark("police"); cool = 7.0
				if game.in_vehicle(target):
					if gap < 3.2 and game.vehicle_speed(target) < 2.0:
						game.arrest_progress(target, delta)
				elif gap < 1.9:
					game.arrest_progress(target, delta)


func _calm() -> void:
	target = 0
	state = {"junkie": "idle", "mugger": "lurk", "bouncer": "guard"}.get(kind, "walk")
	if kind == "bouncer":
		position = home
		yaw = face
	goal = global_position
	edge = -1
	cool = 4.0
	timer = 0.0


func _find_target(r: float) -> void:
	target = 0
	if cool > 0.0:
		return
	var best := r
	for pid: int in game.players:
		if game.st[pid].state != "ok" or game.in_vehicle(pid) or game.safe_zone(game.players[pid].world_pos()):
			continue
		var d := global_position.distance_to(game.players[pid].world_pos())
		if d < best:
			best = d; target = pid


func _police_look() -> void:
	for pid: int in game.players:
		if game.st[pid].wanted > 0 and game.st[pid].state in ["ok", "down"] and global_position.distance_to(game.players[pid].world_pos()) < 45.0:
			target = pid
			state = "chase"
			bark("police")
			return


## Walk along the pavements. threat = run away from there (or INF).
func _follow(v: float, threat: Vector3) -> void:
	speed = v
	if edge < 0:
		_join(threat)
	if _stuck > 1.2:
		_stuck = 0.0
		way.clear()
		_turn_back()
	elif global_position.distance_to(Vector3(goal.x, global_position.y, goal.z)) > 1.3:
		return
	if not way.is_empty():
		goal = way.pop_front()
		return
	var e := CityLayout.edges[edge]
	var end := e.length - (e.trim_b if fwd else e.trim_a)
	if at >= end - 0.2:
		_corner(threat)
		return
	at = minf(at + 9.0, end)
	goal = Roads.pave_point(e, fwd, at, side)


## Find the closest pavement.
func _join(threat: Vector3) -> void:
	way.clear()
	var n := CityLayout.nearest_edge(global_position)
	if n.is_empty():
		edge = CityLayout.adj[CityLayout.nearest_node(global_position)][0]
		at = 0.0
	else:
		edge = n[0]
		fwd = randf() < 0.5
		if threat.is_finite():
			var e := CityLayout.edges[edge]
			fwd = e.at(n[1] + 10.0).distance_squared_to(threat) > e.at(n[1] - 10.0).distance_squared_to(threat)
		at = Roads.s_of(CityLayout.edges[edge], fwd, n[1])
		side = (1.0 if n[2] >= 0.0 else -1.0) * (1.0 if fwd else -1.0)
	goal = Roads.pave_point(CityLayout.edges[edge], fwd, at, side)


func _turn_back() -> void:
	fwd = not fwd
	side = -side
	at = maxf(0.0, CityLayout.edges[edge].length - at)
	goal = global_position


## At a junction: round the corner on the same pavement, or cross roads first.
func _corner(threat: Vector3) -> void:
	var e := CityLayout.edges[edge]
	var node := e.b if fwd else e.a
	var next := Roads.corners(edge, fwd, side)
	if next.is_empty():
		_turn_back()
		at += 3.0
		return
	var pick := 0
	if threat.is_finite():
		var best := -1.0
		for k in next.size():
			var f := CityLayout.edges[next[k]]
			var d := Roads.along(f, f.a == node, 25.0, 0.0).distance_squared_to(threat)
			if d > best:
				best = d; pick = k
	elif randf() < 0.3:
		pick = randi() % next.size()
	# The way goes over the mouths of the roads in between.
	for k in pick:
		var f := CityLayout.edges[next[k]]
		var out := f.a == node
		way.append(Roads.pave_point(f, out, Roads.trim_at(f, node), side))
		way.append(Roads.pave_point(f, out, Roads.trim_at(f, node), -side))
	edge = next[pick]
	e = CityLayout.edges[edge]
	fwd = e.a == node
	at = Roads.trim_at(e, node)
	way.append(Roads.pave_point(e, fwd, at, side))
	goal = way.pop_front()


func move(delta: float) -> void:
	## Host, every physics frame.
	if global_position.y < CityLayout.WATER_Y - 0.7 or Roads.lost(global_position):
		game.remove_npc(id)
		return
	if state == "down" or state == "dance" or state == "guard":
		velocity = velocity.move_toward(Vector3(0, -5, 0), delta * 20.0)
		if velocity.length_squared() > 26.0 or not is_on_floor():
			move_and_slide()
		return
	var d := goal - global_position
	d.y = 0
	var want := Vector3.ZERO
	if speed > 0.05 and d.length() > 0.3 and _dry:
		want = d.normalized() * speed
		if _stuck > 0.25:
			want = want.rotated(Vector3.UP, 1.1 if id % 2 else -1.1)
		yaw = lerp_angle(yaw, atan2(-want.x, -want.z), delta * 8.0)
	elif target and game.players.has(target):
		var f: Vector3 = game.players[target].world_pos() - global_position
		yaw = lerp_angle(yaw, atan2(-f.x, -f.z), delta * 8.0)
	velocity.x = move_toward(velocity.x, want.x, delta * 22.0)
	velocity.z = move_toward(velocity.z, want.z, delta * 22.0)
	velocity.y -= 22.0 * delta
	var p0 := global_position
	move_and_slide()
	if want != Vector3.ZERO:
		var moved := Vector2(global_position.x - p0.x, global_position.z - p0.z).length()
		_stuck = _stuck + delta if moved < speed * delta * 0.3 else maxf(0.0, _stuck - delta * 0.6)
