class_name Npc
extends CharacterBody3D
## Street people. The host runs the AI. Clients interpolate snapshots.

const KINDS: Array[String] = ["civilian", "junkie", "mugger", "police", "bouncer", "dancer", "driver"]
const LINES := {
	"civilian": ["Wheeey!", "Is that my kebab?", "Taxi! TAXI!", "I love you, mate.", "Where's Karen gone?", "One more pub!", "I'm never drinking again.", "Have you seen my shoe?"],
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
	if k == "bouncer":
		yaw = PI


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
			_wander(1.35 if kind != "police" else 1.6)
			if kind == "police":
				_police_look()
			elif randf() < 0.0025:
				bark("civilian")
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
			var away := (global_position - tp) if t else Vector3.FORWARD
			away.y = 0
			if goal.distance_to(global_position) < 2.0 or _stuck > 0.5:
				var n := CityLayout.neighbours(CityLayout.nearest_node(global_position))
				var best := global_position + away.normalized() * 20.0
				var score := -99999.0
				for m in n:
					var q := CityLayout.node_pos(m) + Vector3(6.8, 0, 6.8)
					var sc := q.distance_to(tp) - q.distance_to(global_position) * 0.5 + randf() * 15.0
					if sc > score:
						score = sc; best = q
				goal = best
				_stuck = 0.0
			speed = 5.4 if kind == "mugger" else 4.6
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
		yaw = PI
	goal = global_position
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


func _wander(v: float) -> void:
	speed = v
	if global_position.distance_to(Vector3(goal.x, global_position.y, goal.z)) < 1.5 or _stuck > 1.2:
		_stuck = 0.0
		# Pavement corners round the blocks. Cross at junctions only.
		var n := CityLayout.nearest_node(global_position)
		var opts := CityLayout.neighbours(n)
		var c := CityLayout.node_pos(n)
		var sx := signf(global_position.x - c.x)
		var sz := signf(global_position.z - c.z)
		if absf(global_position.x - c.x) > 9.0 or absf(global_position.z - c.z) > 9.0:
			goal = c + Vector3(sx * 7.0, 0, sz * 7.0) + Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
		elif not opts.is_empty():
			var m := CityLayout.node_pos(opts[randi() % opts.size()])
			var d := (m - c).normalized()
			if absf(d.x) > 0.5:
				goal = Vector3(m.x - d.x * 7.0, 0, c.z + sz * 7.0)
			else:
				goal = Vector3(c.x + sx * 7.0, 0, m.z - d.z * 7.0)


func move(delta: float) -> void:
	## Host, every physics frame.
	if state == "down" or state == "dance" or state == "guard":
		velocity = velocity.move_toward(Vector3(0, -5, 0), delta * 20.0)
		if velocity.length_squared() > 26.0 or not is_on_floor():
			move_and_slide()
		return
	var d := goal - global_position
	d.y = 0
	var want := Vector3.ZERO
	if speed > 0.05 and d.length() > 0.3:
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
	if global_position.y < -3.0:
		game.remove_npc(id)
