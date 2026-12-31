class_name Game
extends Node3D
## One match. The host owns all rules. Clients send requests with req() and get events with ev().

signal over

const MATCH_TIME := 1080.0      # 02:00 to 06:00
const STYLES: Array[String] = ["hatch", "sedan", "taxi", "police", "van", "sport"]
const PLACE := [100, 75, 58, 45, 35, 28, 22, 18]
const TEAM_COLORS: Array[Color] = [Color(0.3, 0.8, 1), Color(1, 0.45, 0.7), Color(0.6, 1, 0.4), Color(1, 0.8, 0.3)]

var layout: CityLayout
var city: Node3D
var sky: NightSky
var hud: Control
var hosting := false
var running := false
var finished := false
var time_left := MATCH_TIME
var clock := 0.0
var me := 1
var players: Dictionary = {}      # peer -> Player
var st: Dictionary = {}           # peer -> state Dictionary
var cars: Dictionary = {}         # id -> CarEntry
var npcs: Dictionary = {}         # id -> Npc
var pickups: Dictionary = {}      # id -> {item, pos, node}
var transit: Array[TransitVehicle] = []
var pots: Dictionary = {}         # taxi shop index -> money
var results: Array = []
var auto_test := false
var police_at := Vector3.INF        # where arrested players stand, on a real floor
var hospital_at := Vector3.INF

var _next_car := 0
var _next_npc := 0
var _next_pick := 0
var _ready_ids: Dictionary = {}
var _snap_t := 0.0
var _think := 0
var _spawn_t := 0.0
var _police_t := 0.0
var _order := 0
var _boot := 0.0
var _teams := 0
var _venue_inv: Array[Transform3D] = []
var _junc: Dictionary = {}        # junction without lights -> [car id, time, edge]
# Obstacles for traffic: circles on the ground. id: car id, transit tid - 100, people -1000.
var _ob_p := PackedVector3Array()
var _ob_r := PackedFloat32Array()
var _ob_id := PackedInt32Array()
var _smp := PackedVector3Array()
var hit_id := 0                   # what path_clear() found


# ---------------------------------------------------------------- set-up

func build(seed_value: int) -> void:
	hosting = Net.is_host()
	me = Net.my_id()
	name = "Game"
	layout = CityLayout.new(seed_value)
	var stub := "--stub-city" in OS.get_cmdline_user_args()
	city = load("res://tests/stub_city.gd" if stub else "res://scripts/world/city_builder.gd").new()
	add_child(city)
	city.build(layout)
	for v in 3:
		_venue_inv.append(CityLayout.place_xf(v).affine_inverse())
	sky = NightSky.new()
	add_child(sky)
	sky.setup(layout, city.lamps, city.lamp_colors)
	var ids := Net.roster.keys()
	ids.sort()
	for k in ids.size():
		var pid: int = ids[k]
		st[pid] = {"hp": 100.0, "drunk": 65.0, "cash": 5.0, "items": [], "wanted": 0, "team": 0, "state": "ok", "car": -1, "seat": 0, "ride": -1,
			"home": k, "rank": 0, "how": "", "score": 0, "timer": 0.0, "paid": -1, "arrests": 0, "kos": 0}
		var p := Player.new()
		players[pid] = p
		p.setup(self, pid, String(Net.roster[pid]), k)
		add_child(p)
	for k in layout.parking.size():
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value + k * 101
		var style: String = ["hatch", "hatch", "sedan", "van", "sport", "sedan"][rng.randi() % 6]
		var e := _make_car(k, style, Color.from_hsv(rng.randf(), rng.randf_range(0.1, 0.85), rng.randf_range(0.15, 0.8)), layout.parking[k])
		e.mode = "parked"
	_next_car = 1000
	for k in 5:
		var t := TransitVehicle.new()
		add_child(t)
		t.setup(self, k, "bus" if k < 3 else "train")
		transit.append(t)
	for k in 3:
		transit[k].start_bus(0.05 + k / 3.0)
	transit[3].start_train(-1.0, 0, 1.0)
	transit[4].start_train(1.0, 3, -1.0)
	if hosting:
		_deal()
	Net.roster_changed.connect(_on_roster)
	if hosting:
		_ready_ids[1] = true
	else:
		_ready_up.rpc_id(1)


@rpc("any_peer", "reliable")
func _ready_up() -> void:
	_ready_ids[multiplayer.get_remote_sender_id()] = true


func _deal() -> void:
	var ids := st.keys()
	var keys := []
	for pid: int in ids:
		keys.append(st[pid].home)
	# Key mix-up: some players leave with the key of another player.
	if ids.size() > 1 and randf() < 0.75:
		var a := randi() % ids.size()
		var b := (a + 1 + randi() % (ids.size() - 1)) % ids.size()
		var tmp: int = keys[a]
		keys[a] = keys[b]; keys[b] = tmp
	var loadouts := [["car_key"], ["water", "bottle"], ["ticket"], ["kebab", "beer"], ["car_key"], ["coffee", "bottle"], ["ticket", "beer"], ["kebab", "water"]]
	loadouts.shuffle()
	for k in ids.size():
		var s: Dictionary = st[ids[k]]
		s.items = [["phone", 0]]
		if ids.size() == 1 and randf() < 0.3:
			add_pickup(["house_key", keys[k]], CityLayout.place_xf(layout.venue) * Vector3(randf_range(-6, 6), 0.1, randf_range(1, 5)))
			s["lost_key"] = true
		else:
			s.items.append(["house_key", keys[k]])
		for t: String in loadouts[k]:
			if t == "car_key":
				var e: CarEntry = cars[k]
				e.flat = ids.size() > 1 and randf() < 0.4
				s.items.append(["car_key", k])
			else:
				s.items.append([t, 0])
		s.cash = snappedf(randf_range(2.0, 9.0), 0.5)
		s.drunk = randf_range(55.0, 85.0)
	for p in layout.loot:
		if randf() < 0.55:
			add_pickup(_random_loot(p), p)


func _random_loot(p: Vector3) -> Array:
	var r := randf()
	if r < 0.48: return ["cash", snappedf(randf_range(0.5, 3.5), 0.5)]
	if r < 0.62: return ["bottle", 0]
	if r < 0.72: return ["water", 0]
	if r < 0.82: return ["beer", 0]
	if r < 0.88: return ["coffee", 0]
	if r < 0.93: return ["ticket", 0]
	var best := -1
	var bd := 90.0
	for id: int in cars:
		if id >= 10 and cars[id].mode == "parked" and cars[id].node.global_position.distance_to(p) < bd:
			bd = cars[id].node.global_position.distance_to(p)
			best = id
	return ["car_key", best] if best >= 0 else ["kebab", 0]


func _begin() -> void:
	running = true
	var pk := []
	for id: int in pickups:
		pk.append([id, pickups[id].item, pickups[id].pos])
	for pid: int in st:
		push(pid)
	ev("begin", [pk])
	for id: int in cars:
		if cars[id].flat:
			push_car(cars[id])
	_populate_venue()
	if "checkpoint" in layout.modifiers:
		for b in CityLayout.edges:
			if not b.bridge or not b.name in ["Regret Bridge", "South Crossing"]:
				continue
			var west := CityLayout.nodes[b.a].x < CityLayout.nodes[b.b].x
			var t0 := (b.trim_a if west else b.trim_b) + 5.0
			for s: float in [-1.0, 1.0]:
				# Half on the pavement. Cars and buses can still pass.
				var xf := Roads.car_xf(b, west, t0, s * (b.half + 0.35))
				xf.origin.y += 0.12
				var e := spawn_car("police", Color.WHITE, xf)
				e.idle = -1.0
				var c := spawn_npc("police", Roads.along(b, west, t0 + 5.0, s * (b.half + 1.2)) + Vector3(0, 0.2, 0))
				c.state = "guard"


func _populate_venue() -> void:
	var c := CityLayout.place_xf(layout.venue)
	var s := CityLayout.venue_size(layout.venue)
	for k in int([16, 9, 12][layout.venue]):
		var p := c * Vector3(randf_range(-0.2, 0.2) * s.x, 0.12, randf_range(-0.33, 0.03) * s.z)
		spawn_npc("dancer", p)
	if layout.venue < 2:
		for q: float in [-1.0, 1.0]:
			var b := spawn_npc("bouncer", c * Vector3(q * 2.7, 0.15, s.z * 0.5 + 0.9))
			b.face = CityLayout.places[layout.venue].yaw + PI
			b.yaw = b.face


func _make_car(id: int, style: String, color: Color, xf: Transform3D) -> CarEntry:
	var e := CarEntry.new()
	e.id = id; e.style = style; e.color = color
	e.node = Car.new()
	e.node.name = "C%d" % id
	e.node.setup(style, color)
	e.node.simulated = false
	add_child(e.node)
	e.node.global_transform = xf
	e.node.set_meta("car", id)
	e.to_pos = xf.origin
	e.pitch = xf.basis.get_euler().x
	e.yaw = xf.basis.get_euler().y
	e.to_yaw = e.yaw
	e.to_pitch = e.pitch
	e.node.crashed.connect(func(impact: float, other: Node) -> void: _on_crash(e, impact, other))
	cars[id] = e
	return e


func _on_roster() -> void:
	for pid: int in players.keys():
		if Net.roster.has(pid):
			continue
		if hosting:
			_eject(pid)
			for it: Array in st[pid].items:
				if it[0] == "house_key" or it[0] == "car_key":
					drop_item(it, players[pid].world_pos())
		for e: CarEntry in cars.values():
			for k in 4:
				if e.seats[k] == pid:
					e.seats[k] = 0
		Voice.unregister_speaker(pid)
		players[pid].queue_free()
		players.erase(pid)
		st.erase(pid)


# ---------------------------------------------------------------- frame

func _physics_process(delta: float) -> void:
	clock += delta
	if hosting and not running and not finished:
		_boot += delta
		var all := true
		for pid: int in Net.roster:
			all = all and _ready_ids.has(pid)
		if (all and _boot > 0.6) or _boot > 60.0:
			_begin()
	if not running:
		return
	if not police_at.is_finite():
		police_at = _with_floor(CityLayout.police_spawn())
		hospital_at = _with_floor(CityLayout.hospital_spawn())
	time_left = maxf(0.0, time_left - delta)
	Mats.update_signals(clock_time())
	for s: Dictionary in st.values():
		s.drunk = maxf(0.0, s.drunk - delta * 0.045)
	for t in transit:
		if hosting:
			if not _strike(t):
				t.drive(delta)
		else:
			t.client_move(delta)
	if hosting:
		_host_tick(delta)
	else:
		_client_tick(delta)


func clock_time() -> float:
	return MATCH_TIME - time_left


func _strike(t: TransitVehicle) -> bool:
	return (t.kind == "train" and "train_strike" in layout.modifiers) or (t.kind == "bus" and "bus_strike" in layout.modifiers)


func _process(_d: float) -> void:
	if running and Engine.get_process_frames() % 20 == 0:
		sky.set_time(1.0 - time_left / MATCH_TIME)


func _client_tick(delta: float) -> void:
	for e: CarEntry in cars.values():
		if e.mode == "traffic":
			e.to_pos += Vector3(-sin(e.to_yaw), tan(e.to_pitch), -cos(e.to_yaw)) * e.v * delta
			var n := e.node
			var p := n.global_position
			p = e.to_pos if p.distance_squared_to(e.to_pos) > 300.0 else p.lerp(e.to_pos, minf(1.0, delta * 8.0))
			e.yaw = lerp_angle(e.yaw, e.to_yaw, minf(1.0, delta * 8.0))
			e.pitch = lerpf(e.pitch, e.to_pitch, minf(1.0, delta * 8.0))
			_place_traffic(e, p)
	for id: int in npcs.keys():
		if clock - npcs[id].seen_at > 1.2:
			npcs[id].queue_free()
			npcs.erase(id)


func _host_tick(delta: float) -> void:
	_think += 1
	if _think % 4 == 0:
		_scan_obstacles()
	for id: int in npcs.keys():
		var n: Npc = npcs[id]
		if (id + _think) % 6 == 0:
			n.think(delta * 6.0)
		if npcs.has(id):
			n.move(delta)
	for e: CarEntry in cars.values():
		match e.mode:
			"traffic": _drive_traffic(e, delta)
			"police": _drive_police(e, delta)
			"loose":
				e.idle = e.idle + delta if e.node.linear_velocity.length() < 0.4 else 0.0
				if e.node.global_position.y < CityLayout.WATER_Y - 1.0:
					e.node.health = 0.0
				e.moved = true
				_brake(e.node)
				if Roads.lost(e.node.global_position):
					e.node.put(Roads.back_on_road(e.node.global_position))
				if e.idle > 1.5 or e.node.global_position.y < -8.0:
					e.mode = "parked"
					e.node.simulated = false
					e.last = e.node.net_state()
					push_car(e)
		if e.mode in ["player", "loose", "police"] and (e.id + _think) % 3 == 0:
			_run_over(e)
	for pid: int in st:
		_tick_player(pid, delta)
	_spawn_t -= delta
	if _spawn_t <= 0.0:
		_spawn_t = 0.35
		_manage_population()
	_police_t -= delta
	if _police_t <= 0.0:
		_police_t = 0.2
		_police_watch(0.2)
	_snap_t -= delta
	if _snap_t <= 0.0:
		_snap_t = 1.0 / 15.0
		_send_snapshots()
	var open := false
	for s: Dictionary in st.values():
		open = open or s.state != "home"
	if (not open or time_left <= 0.0) and not finished:
		_finish()


func _tick_player(pid: int, delta: float) -> void:
	var s: Dictionary = st[pid]
	if s.has("arrest"):
		s.arrest = maxf(0.0, s.arrest - delta * 0.4)
	match s.state:
		"down":
			s.timer -= delta
			if s.timer <= 0.0:
				s.cash = snappedf(s.cash * 0.5, 0.5)
				s.state = "ok"; s.hp = 60.0; s.wanted = 0
				s.drunk = maxf(0.0, s.drunk - 20.0)
				push(pid)
				ev("teleport", [pid, hospital_at])
				ev_to(pid, "toast", ["You wake up in hospital. Half your cash is gone.", 1])
		"jail":
			s.timer -= delta
			if s.timer <= 0.0:
				release(pid)
		"ok":
			if s.hp < 100.0 and s.hp > 0.0:
				s.hp = minf(100.0, s.hp + delta * 0.35)


# ---------------------------------------------------------------- messages

func ev(kind: String, data: Array) -> void:
	_ev.rpc(kind, data)


func ev_to(pid: int, kind: String, data: Array) -> void:
	if pid == me:
		_ev(kind, data)
	elif players.has(pid):
		_ev.rpc_id(pid, kind, data)


func req(action: String, data: Array = []) -> void:
	if hosting:
		_handle(me, action, data)
	else:
		_req.rpc_id(1, action, data)


@rpc("any_peer", "reliable")
func _req(action: String, data: Array) -> void:
	if hosting and running:
		_handle(multiplayer.get_remote_sender_id(), action, data)


func push(pid: int) -> void:
	_state.rpc(pid, st[pid])


@rpc("authority", "call_local", "reliable")
func _state(pid: int, s: Dictionary) -> void:
	if not players.has(pid):
		return
	if not hosting:
		st[pid] = s
	players[pid].on_state()


func push_car(e: CarEntry) -> void:
	_car_meta.rpc(e.id, e.mode, e.seats, e.locked, e.flat, e.last)


@rpc("authority", "call_local", "reliable")
func _car_meta(id: int, mode: String, seats: Array, locked: bool, flat: bool, last: Array) -> void:
	var e: CarEntry = cars.get(id)
	if e == null:
		return
	if not hosting:
		e.mode = mode; e.seats = seats; e.locked = locked; e.flat = flat
		if not last.is_empty():
			e.last = last
			if seats[0] != me:
				e.node.net_apply(last, 0.05)
	e.node.simulated = (mode == "player" and seats[0] == me) or (hosting and mode in ["loose", "police"])
	e.node.engine_on = mode in ["player", "traffic", "police"]
	e.node.lights_on = mode in ["player", "traffic", "police"]
	if not e.node.simulated:
		e.node.in_throttle = 0.0
		e.node.in_steer = 0.0


@rpc("any_peer", "unreliable_ordered")
func _cs(id: int, state: Array) -> void:
	var from := multiplayer.get_remote_sender_id()
	var e: CarEntry = cars.get(id)
	if e == null or e.node.simulated or state.size() < 3:
		return
	if (from == 1 and e.mode != "player") or e.seats[0] == from:
		e.last = state
		e.node.net_apply(state, 0.03)


@rpc("any_peer", "unreliable_ordered")
func _ps(data: PackedByteArray) -> void:
	var p: Player = players.get(multiplayer.get_remote_sender_id())
	if p and data.size() == Player.NET_BYTES:
		p.net_receive(data)


func _enc_pos(b: PackedByteArray, o: int, p: Vector3) -> void:
	b.encode_s16(o, clampi(roundi(p.x * 25.0), -32767, 32767))
	b.encode_s16(o + 2, clampi(roundi(p.y * 100.0), -32767, 32767))
	b.encode_s16(o + 4, clampi(roundi(p.z * 25.0), -32767, 32767))


func _dec_pos(b: PackedByteArray, o: int) -> Vector3:
	return Vector3(b.decode_s16(o) / 25.0, b.decode_s16(o + 2) / 100.0, b.decode_s16(o + 4) / 25.0)


func _send_snapshots() -> void:
	if players.size() < 2:
		return
	var recs := []
	for n: Npc in npcs.values():
		var b := PackedByteArray()
		b.resize(16)
		b[0] = 1
		b.encode_u16(1, n.id & 0xffff)
		b[3] = Npc.KINDS.find(n.kind)
		b.encode_u16(4, n.look)
		_enc_pos(b, 6, n.global_position)
		b[12] = int(fposmod(n.yaw, TAU) / TAU * 255.0)
		b[13] = clampi(int(n.speed * 25.0), 0, 255)
		b[14] = maxi(0, n.pose_index())
		recs.append([n.global_position, b])
	for e: CarEntry in cars.values():
		if e.mode != "traffic":
			continue
		var b := PackedByteArray()
		b.resize(14)
		b[0] = 2
		b.encode_u16(1, e.id)
		_enc_pos(b, 3, e.node.global_position)
		b.encode_u16(9, int(fposmod(e.yaw, TAU) / TAU * 65535.0))
		b[11] = clampi(int(e.v * 8.0), 0, 255)
		b[12] = 1 if e.brake else 0
		b.encode_s8(13, clampi(roundi(e.pitch * 250.0), -127, 127))
		recs.append([e.node.global_position, b])
	var head := PackedByteArray()
	head.resize(4 + transit.size() * TransitVehicle.NET_BYTES)
	head.encode_float(0, time_left)
	for k in transit.size():
		transit[k].net_write(head, 4 + k * TransitVehicle.NET_BYTES)
	for pid: int in players:
		if pid == 1:
			continue
		var c: Vector3 = players[pid].world_pos()
		var out := head.duplicate()
		for r: Array in recs:
			if c.distance_squared_to(r[0]) < 48400.0:
				out.append_array(r[1])
		_snap.rpc_id(pid, out)
	for e: CarEntry in cars.values():
		if e.mode in ["loose", "police"] and e.node.simulated:
			_cs.rpc(e.id, e.node.net_state())


@rpc("authority", "unreliable_ordered")
func _snap(b: PackedByteArray) -> void:
	if not running:
		return
	time_left = b.decode_float(0)
	for k in transit.size():
		transit[k].net_read(b, 4 + k * TransitVehicle.NET_BYTES)
	var i := 4 + transit.size() * TransitVehicle.NET_BYTES
	while i < b.size():
		if b[i] == 1 and i + 16 <= b.size():
			var id := b.decode_u16(i + 1)
			var p := _dec_pos(b, i + 6)
			var n: Npc = npcs.get(id)
			if n == null:
				n = Npc.new()
				add_child(n)
				n.setup(self, id, Npc.KINDS[mini(b[i + 3], Npc.KINDS.size() - 1)], b.decode_u16(i + 4), p)
				n.yaw = b[i + 12] / 255.0 * TAU
				npcs[id] = n
			n.to_pos = p
			n.to_yaw = b[i + 12] / 255.0 * TAU
			n.speed = b[i + 13] / 25.0
			n.model.pose = CharacterModel.POSES[mini(b[i + 14], CharacterModel.POSES.size() - 1)]
			n.collision_layer = 0 if n.model.pose == "downed" else 4
			n.seen_at = clock
			i += 16
		elif b[i] == 2 and i + 14 <= b.size():
			var e: CarEntry = cars.get(b.decode_u16(i + 1))
			if e and e.mode == "traffic":
				e.to_pos = _dec_pos(b, i + 3)
				e.to_yaw = b.decode_u16(i + 9) / 65535.0 * TAU
				e.v = b[i + 11] / 8.0
				e.brake = b[i + 12] == 1
				e.to_pitch = b.decode_s8(i + 13) / 250.0
			i += 14
		else:
			break


@rpc("authority", "call_local", "reliable")
func _ev(kind: String, d: Array) -> void:
	match kind:
		"begin":
			running = true
			for r: Array in d[0]:
				_show_pickup(r[0], r[1], r[2])
			hud.on_begin()
			Sfx.ambience("city", -14.0)
			if "rain" in layout.modifiers:
				var r := AudioStreamPlayer.new()
				r.stream = load("res://audio/rain.wav")
				r.volume_db = -16.0
				add_child(r)
				r.finished.connect(r.play)
				r.play()
		"car":
			if not hosting:
				var e := _make_car(d[0], d[1], d[2], d[3])
				e.mode = d[4]
			_car_meta(d[0], d[4], cars[d[0]].seats, false, false, [])
		"carx":
			if cars.has(d[0]):
				cars[d[0]].node.queue_free()
				cars.erase(d[0])
		"pick":
			_show_pickup(d[0], d[1], d[2])
		"pickx":
			if pickups.has(d[0]):
				if pickups[d[0]].node:
					pickups[d[0]].node.queue_free()
				pickups.erase(d[0])
		"say":
			if npcs.has(d[0]):
				npcs[d[0]].say(d[1])
				if npcs[d[0]].kind != "civilian":
					Sfx.play_at("shout", npcs[d[0]].global_position, -8.0, randf_range(0.8, 1.15), 30.0)
		"npunch":
			if npcs.has(d[0]):
				npcs[d[0]].model.punch()
				Sfx.play_at("punch", npcs[d[0]].global_position, -4.0)
		"punch":
			if players.has(d[0]) and d[0] != me:
				players[d[0]].model.punch()
				Sfx.play_at("punch", players[d[0]].world_pos(), -4.0)
		"vomit":
			if players.has(d[0]):
				players[d[0]].model.vomit()
				Sfx.play_at("vomit", players[d[0]].world_pos(), -2.0)
		"sfx":
			Sfx.play_at(d[0], d[1])
		"teleport":
			if players.has(d[0]):
				players[d[0]].teleport(d[1])
		"push":
			if d[0] == me:
				players[me].shove(d[1], d[2])
		"toast":
			hud.toast(d[0], d[1])
		"feed":
			hud.feed(d[0])
		"beg":
			hud.toast("Junkie wants £2. Press [G] near them to pay, or run.", 1)
		"offer":
			players[me].team_offer = [d[0], clock + 20.0]
			hud.toast("%s wants to team up. Look at them and press [T]." % Net.roster.get(d[0], "?"), 0)
		"pot":
			pots[d[0]] = d[1]
		"home":
			hud.feed("%s got home: %s" % [Net.roster.get(d[0], "?"), d[2]])
			if d[0] == me:
				Sfx.play("success")
				hud.big("HOME!  #%d" % d[1], d[2])
		"end":
			results = d[0]
			running = false
			finished = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			hud.show_results(results)
			over.emit()


# ---------------------------------------------------------------- helpers

func in_vehicle(pid: int) -> bool:
	return st[pid].car >= 0 or st[pid].ride >= 0


func vehicle_speed(pid: int) -> float:
	if st[pid].car >= 0 and cars.has(st[pid].car):
		return cars[st[pid].car].velocity().length()
	if st[pid].ride >= 0:
		return maxf(5.0, transit[st[pid].ride].speed)
	return 0.0


func safe_zone(p: Vector3) -> bool:
	for v in 3:
		var l := _venue_inv[v] * p
		var s := CityLayout.venue_size(v)
		if absf(l.x) < s.x * 0.5 and absf(l.z) < s.z * 0.5 and absf(l.y) < s.y:
			return true
	return Roads.on_platform(p)


func same_team(a: int, b: int) -> bool:
	return a == b or (st.has(a) and st.has(b) and st[a].team > 0 and st[a].team == st[b].team)


func find_item(pid: int, t: String, data: Variant = null) -> int:
	var items: Array = st[pid].items
	for k in items.size():
		if items[k][0] == t and (data == null or items[k][1] == data):
			return k
	return -1


func give_item(pid: int, it: Array) -> bool:
	if it[0] == "cash":
		st[pid].cash += float(it[1])
		return true
	if st[pid].items.size() >= Items.MAX:
		return false
	st[pid].items.append(it)
	return true


func add_pickup(it: Array, p: Vector3) -> int:
	_next_pick += 1
	pickups[_next_pick] = {"item": it, "pos": p, "node": null}
	return _next_pick


func drop_item(it: Array, p: Vector3) -> void:
	var id := add_pickup(it, p + Vector3(randf_range(-0.5, 0.5), 0.05, randf_range(-0.5, 0.5)))
	ev("pick", [id, it, pickups[id].pos])


func _show_pickup(id: int, it: Array, p: Vector3) -> void:
	var n := Items.mesh(it[0])
	add_child(n)
	n.global_position = p
	pickups[id] = {"item": it, "pos": p, "node": n}


func spawn_car(style: String, color: Color, xf: Transform3D, mode := "parked") -> CarEntry:
	_next_car += 1
	var e := _make_car(_next_car, style, color, xf)
	e.mode = mode
	e.locked = false
	ev("car", [e.id, style, color, xf, mode])
	return e


func remove_car(e: CarEntry) -> void:
	ev("carx", [e.id])


func spawn_npc(kind: String, p: Vector3) -> Npc:
	_next_npc = (_next_npc + 1) % 65000
	var n := Npc.new()
	add_child(n)
	n.setup(self, _next_npc, kind, randi() % 400, p)
	npcs[_next_npc] = n
	return n


func remove_npc(id: int) -> void:
	if npcs.has(id):
		npcs[id].queue_free()
		npcs.erase(id)


func _scan_obstacles() -> void:
	_ob_p.clear(); _ob_r.clear(); _ob_id.clear()
	for e: CarEntry in cars.values():
		if e.mode == "parked" and not e.moved:
			continue
		var x := e.node.global_transform
		for z: float in [-1.35, 1.35]:
			_ob_p.append(x.origin + x.basis.z * z)
			_ob_r.append(1.05)
			_ob_id.append(e.id)
	for t in transit:
		if t.kind == "bus":
			for z: float in [-4.2, -1.4, 1.4, 4.2]:
				_ob_p.append(t.global_position + t.global_basis.z * z)
				_ob_r.append(1.4)
				_ob_id.append(t.tid - 100)
	for n: Npc in npcs.values():
		if n.state != "down" and n.state != "dance":
			_ob_p.append(n.global_position)
			_ob_r.append(0.45)
			_ob_id.append(-1000)
	for pid: int in players:
		if not in_vehicle(pid) and st[pid].state != "home":
			_ob_p.append(players[pid].world_pos())
			_ob_r.append(0.5)
			_ob_id.append(-1000)


## Free metres along a path in front of a vehicle at s. front = half length, half = half width. next = the path after this one, or null = loop.
func path_clear(path: Roads.Path, s: float, k: int, front: float, reach: float, half: float, owner_id: int, next: Roads.Path) -> float:
	const STEP := 1.8
	_smp.clear()
	var n := ceili(reach / STEP)
	for i in n:
		var q := s + front + 0.6 + i * STEP
		if q > path.length:
			q -= path.length
			if next:
				if q > next.length:
					break
				_smp.append(next.at(q, next.find(q, 0)))
				continue
		k = path.find(q, k)
		_smp.append(path.at(q, k))
	n = _smp.size()
	hit_id = 0
	if n == 0:
		return 99.0
	var mid := _smp[n / 2]
	var far := reach * 0.6 + 3.0
	far *= far
	var best := n
	for j in _ob_p.size():
		var p := _ob_p[j]
		if p.distance_squared_to(mid) > far or _ob_id[j] == owner_id:
			continue
		var r := half + _ob_r[j]
		r *= r
		for i in best:
			var d := _smp[i] - p
			if d.x * d.x + d.z * d.z < r and absf(d.y) < 3.0:
				best = i
				hit_id = _ob_id[j]
				break
	return 99.0 if best == n else best * STEP


## No car, bus or person within r.
func _free_road(p: Vector3, r: float) -> bool:
	for q in _ob_p:
		if q.distance_squared_to(p) < r * r:
			return false
	return true


# ---------------------------------------------------------------- damage, crime, police

func damage(pid: int, dmg: float, by: int, push_v := Vector3.ZERO, cause := "") -> void:
	var s: Dictionary = st[pid]
	if s.state != "ok" or not running:
		return
	s.hp -= dmg
	s.wake = clock + 0.5
	if push_v != Vector3.ZERO:
		ev_to(pid, "push", [pid, push_v, dmg])
	if s.hp <= 0.0:
		s.hp = 0.0
		s.state = "down"
		s.timer = 35.0
		_eject(pid)
		var who := String(Net.roster.get(pid, "?"))
		if by and by != pid:
			st[by].kos += 1
			ev("feed", ["%s was knocked out by %s" % [who, Net.roster.get(by, "?")]])
		else:
			ev("feed", ["%s was %s" % [who, cause if cause != "" else "knocked out"]])
	push(pid)


func mug(pid: int, n: Npc) -> void:
	var s: Dictionary = st[pid]
	var steal: Array = []
	var opts := []
	for k in s.items.size():
		if s.items[k][0] != "bottle":
			opts.append(k)
	if s.cash >= 3.0 and (opts.is_empty() or randf() < 0.5):
		steal = ["cash", snappedf(s.cash * 0.6, 0.5)]
		s.cash -= steal[1]
	elif not opts.is_empty():
		steal = s.items.pop_at(opts[randi() % opts.size()])
	damage(pid, 8.0, 0, Vector3.ZERO, "mugged")
	if not steal.is_empty():
		n.loot = steal
		ev_to(pid, "toast", ["Mugged! They took: %s. Knock them out to get it back." % Items.title(steal), 1])
	push(pid)


func crime(pid: int, stars: int, p: Vector3, what: String, sure := false) -> void:
	if not st.has(pid) or st[pid].state != "ok":
		return
	var seen := sure or _cop_near(p, 60.0) or randf() < 0.35
	if not seen:
		return
	var s: Dictionary = st[pid]
	if "crackdown" in layout.modifiers:
		stars += 1
	var w := mini(5, maxi(s.wanted, 0) + stars) if s.wanted < stars + 1 else mini(5, s.wanted + (1 if randf() < 0.5 else 0))
	s.heat = 0.0
	if w != s.wanted:
		s.wanted = w
		ev_to(pid, "toast", ["%s! Police want you." % what, 1])
		push(pid)


func _cop_near(p: Vector3, r: float) -> bool:
	for n: Npc in npcs.values():
		if n.kind == "police" and n.state != "down" and n.global_position.distance_to(p) < r:
			return true
	for e: CarEntry in cars.values():
		if e.style == "police" and e.mode != "player" and e.node.global_position.distance_to(p) < r:
			return true
	return false


func arrest_progress(pid: int, delta: float) -> void:
	var s: Dictionary = st[pid]
	if s.state == "down" or s.state != "ok":
		return
	s.arrest = s.get("arrest", 0.0) + delta * 1.4
	if s.arrest > 1.6:
		_bust(pid)


func _bust(pid: int) -> void:
	var s: Dictionary = st[pid]
	_eject(pid)
	s.arrest = 0.0
	s.state = "jail"
	s.timer = 14.0 + 5.0 * s.wanted
	s.wanted = 0
	s.arrests += 1
	var fine := snappedf(s.cash * 0.5, 0.5)
	s.cash -= fine
	var b := find_item(pid, "bottle")
	if b >= 0:
		s.items.remove_at(b)
	s.drunk = maxf(0.0, s.drunk - 25.0)
	push(pid)
	ev("teleport", [pid, police_at + CityLayout.place_xf(3).basis.x * ((pid % 5) - 2) * 0.6 + Vector3(0, 0.1, 0)])
	ev("feed", ["%s was arrested" % Net.roster.get(pid, "?")])
	ev_to(pid, "toast", ["BUSTED. Fine: £%.2f. A friend can bail you out for £5." % fine, 1])
	ev_to(pid, "sfx", ["busted", police_at])


func release(pid: int) -> void:
	st[pid].state = "ok"
	st[pid].timer = 0.0
	push(pid)
	ev_to(pid, "toast", ["Released. Go home.", 0])


func _police_watch(dt: float) -> void:
	for pid: int in st:
		var s: Dictionary = st[pid]
		if s.state != "ok":
			continue
		var p: Vector3 = players[pid].world_pos()
		var near := _cop_near(p, 50.0)
		if s.car >= 0 and s.seat == 0 and near and cars.has(s.car):
			var v := vehicle_speed(pid)
			s.sus = s.get("sus", 0.0) + dt * (maxf(0.0, s.drunk - 22.0) / 32.0 if v > 3.0 else 0.0)
			if s.sus > 3.0:
				s.sus = 0.0
				crime(pid, 2, p, "Drunk driving", true)
			if v > 25.0 and s.wanted == 0:
				crime(pid, 1, p, "Speeding", true)
		elif s.has("sus"):
			s.sus = maxf(0.0, s.sus - dt * 0.5)
		if s.wanted > 0:
			if near:
				s.heat = 0.0
			else:
				s.heat = s.get("heat", 0.0) + dt
				if s.heat > 13.0:
					s.wanted -= 1
					s.heat = 5.0
					if s.wanted == 0:
						ev_to(pid, "toast", ["You lost the police.", 0])
					push(pid)
			_dispatch(pid, s.wanted, p)


func _dispatch(pid: int, wanted: int, p: Vector3) -> void:
	var have := 0
	var patrol: CarEntry = null
	for e: CarEntry in cars.values():
		if e.mode == "police" and e.target == pid:
			have += 1
		elif e.mode == "traffic" and e.style == "police" and e.node.global_position.distance_to(p) < 160.0:
			patrol = e
	var need: int = [0, 0, 1, 2, 3, 4][wanted]
	if patrol and wanted >= 1:
		need = maxi(need, 1)
	if have >= need:
		return
	if patrol:
		_pursue(patrol, pid)
		return
	if randf() > 0.12:
		return
	for _k in 12:
		var a := randf() * TAU
		var n := CityLayout.nearest_node(p + Vector3(cos(a), 0, sin(a)) * randf_range(110.0, 220.0))
		var e2 := CityLayout.edges[CityLayout.adj[n][randi() % CityLayout.adj[n].size()]]
		var fwd := randf() < 0.5
		var xf := Roads.car_xf(e2, fwd, randf_range(minf(14.0, e2.length * 0.4), maxf(e2.length - 14.0, e2.length * 0.6)), e2.lane)
		var d := xf.origin.distance_to(p)
		if d > 95.0 and d < 260.0 and _nearest_player(xf.origin) > 70.0 and _free_road(xf.origin, 9.0):
			xf.origin.y += 0.15
			_pursue(spawn_car("police", Color.WHITE, xf, "police"), pid)
			return


func _pursue(e: CarEntry, pid: int) -> void:
	e.mode = "police"
	e.target = pid
	e.moved = true
	e.pilot.set_path(Roads.Path.new())
	e.cool = 0.0
	e.fails = 0
	e.sees = false
	e.cops_out = false
	e.idle = 0.0
	e.last = e.node.net_state()
	push_car(e)
	e.node.siren = true


## Nobody drives: stop the car, also on a hill.
func _brake(c: Car) -> void:
	var v := c.forward_speed()
	c.in_throttle = -0.35 * signf(v) if absf(v) > 1.2 else 0.0
	c.in_steer = 0.0
	c.in_handbrake = true


func _drive_police(e: CarEntry, delta: float) -> void:
	var c := e.node
	var s: Dictionary = st.get(e.target, {})
	var chase: bool = not s.is_empty() and s.wanted > 0 and s.state == "ok"
	if not chase:
		c.siren = false
		_brake(c)
		e.idle += delta
		if e.idle > 12.0 and _nearest_player(c.global_position) > 60.0:
			remove_car(e)
		return
	c.siren = true
	var tp: Vector3 = players[e.target].world_pos()
	var p := c.global_position
	var gap := p.distance_to(tp)
	var on_foot := not in_vehicle(e.target)
	if (e.id + _think) % 15 == 0:
		e.sees = gap < 60.0 and _in_sight(p, tp)
	e.cool -= delta
	var direct := gap < 14.0 or (e.sees and gap < 45.0)
	if not direct and (e.cool <= 0.0 or e.pilot.done()):
		e.cool = randf_range(3.0, 4.5)
		e.pilot.set_path(Roads.route(p, tp))
	if e.reverse > 0.0:
		e.reverse -= delta
		c.in_throttle = -1.0
		c.in_steer = -signf(c.in_steer)
		c.in_handbrake = false
		return
	var v := c.linear_velocity.length()
	c.in_handbrake = false
	var top := 27.0
	if on_foot and gap < 24.0:
		top = maxf(0.0, (gap - 7.0) * 0.8)
	if direct:
		var goal := tp
		if s.car >= 0 and cars.has(s.car):
			goal += cars[s.car].velocity() * 0.35
		Roads.Pilot.steer(c, goal, top)
	else:
		e.pilot.drive(c, top)
	if on_foot and gap < 14.0 and v < 3.0 and not e.cops_out:
		e.cops_out = true
		for q: float in [-1.7, 1.7]:
			var n := spawn_npc("police", c.global_transform * Vector3(q, 0.2, 0))
			n.target = e.target
			n.state = "chase"
	if on_foot and gap < 14.0:
		return
	e.stuck = e.stuck + delta if v < 1.2 else 0.0
	if s.car >= 0 and gap < 9.0 and vehicle_speed(e.target) < 2.2:
		arrest_progress(e.target, delta * 0.8)
	elif e.stuck > 1.6:
		e.stuck = 0.0
		e.reverse = 1.3
		e.cool = 0.0
		c.in_steer = signf(c.in_steer) if absf(c.in_steer) > 0.1 else (1.0 if randf() < 0.5 else -1.0)
		e.fails += 1
		if e.fails > 5 and _nearest_player(p) > 45.0:
			remove_car(e)
			return
	if p.y < CityLayout.WATER_Y - 1.0 or Roads.lost(p):
		remove_car(e)


func _in_sight(p: Vector3, q: Vector3) -> bool:
	var r := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.3, 0), q + Vector3(0, 1.2, 0), 1)
	return get_world_3d().direct_space_state.intersect_ray(r).is_empty()


func _run_over(e: CarEntry) -> void:
	var v := e.velocity()
	var sp := v.length()
	if sp < 4.5:
		return
	var inv := e.node.global_transform.affine_inverse()
	for n: Npc in npcs.values():
		if n.state == "down":
			continue
		var l := inv * n.global_position
		if absf(l.x) < 1.25 and absf(l.z) < 2.7 and absf(l.y) < 1.8:
			n.hp = 0.0 if sp > 7.0 else n.hp - 40.0
			var by: int = e.seats[0] if e.mode == "player" else 0
			n.hurt(1.0, by, v * 0.7 + Vector3(0, 3.5, 0))
			if by:
				crime(by, 2, n.global_position, "Hit and run")


func _on_crash(e: CarEntry, impact: float, other: Node) -> void:
	if impact < 5.0 or not running or other is CharacterBody3D:
		return
	if e.mode == "player" and e.seats[0] == me:
		var oid := -1
		if other and other.has_meta("car"):
			oid = other.get_meta("car")
		req("crash", [e.id, impact, oid])


func _eject(pid: int) -> void:
	var s: Dictionary = st[pid]
	if s.car >= 0 and cars.has(s.car):
		var e: CarEntry = cars[s.car]
		e.seats[s.seat] = 0
		if s.seat == 0:
			e.mode = "loose"
			e.idle = 0.0
			e.node.siren = false
			push_car(e)
		else:
			push_car(e)
		s.car = -1
		push(pid)
		ev("teleport", [pid, _exit_spot(e, s.seat)])
	elif s.ride >= 0:
		var t := transit[s.ride]
		s.ride = -1
		push(pid)
		var at := t.exit_point(players[pid].local_pos)
		for dz: float in [0.0, 1.4, -1.4, 2.8, -2.8, 4.2]:
			if free_spot(t.exit_point(players[pid].local_pos, dz)):
				at = t.exit_point(players[pid].local_pos, dz)
				break
		ev("teleport", [pid, at])


func _exit_spot(e: CarEntry, seat: int) -> Vector3:
	var x := e.node.global_transform
	var q := 1.0 if seat in [0, 2] else -1.0
	var from := x.origin + Vector3(0, 0.9, 0)
	for l: Vector3 in [Vector3(q * 1.75, 0, 0.2), Vector3(-q * 1.75, 0, 0.2), Vector3(0, 0, 3.2), Vector3(0, 0, -3.2)]:
		var p := x * l
		var ray := PhysicsRayQueryParameters3D.create(from, p + Vector3(0, 0.9, 0), 1 | 8, [e.node.get_rid()])
		var space := get_world_3d().direct_space_state
		if not space.intersect_ray(ray).is_empty():
			continue
		# The ground can be higher or lower than the car.
		ray = PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.2, 0), p - Vector3(0, 3.0, 0), 1)
		var hit := space.intersect_ray(ray)
		p.y = (hit.position.y if not hit.is_empty() else Roads.surface(p)) + 0.12
		if free_spot(p):
			return p
	return x.origin + Vector3(0, 1.9, 0)


## True if a person can stand at p (feet).
func free_spot(p: Vector3) -> bool:
	if _body == null:
		_body = PhysicsShapeQueryParameters3D.new()
		var c := CapsuleShape3D.new()
		c.radius = 0.28; c.height = 1.5
		_body.shape = c
		_body.collision_mask = 1 | 8
	_body.transform = Transform3D(Basis.IDENTITY, p + Vector3(0, 1.05, 0))
	return get_world_3d().direct_space_state.intersect_shape(_body, 1).is_empty()


var _body: PhysicsShapeQueryParameters3D


# ---------------------------------------------------------------- traffic and people

func _nearest_player(p: Vector3) -> float:
	var best := 99999.0
	for pid: int in players:
		if st[pid].state != "home":
			best = minf(best, p.distance_to(players[pid].world_pos()))
	return best


func _active_players() -> Array:
	return st.keys().filter(func(pid: int) -> bool: return st[pid].state != "home")


func _manage_population() -> void:
	var act := _active_players()
	if act.is_empty():
		return
	var traffic := 0
	for e: CarEntry in cars.values():
		var d := _nearest_player(e.node.global_position)
		if e.mode == "traffic":
			traffic += 1
			if d > 275.0:
				remove_car(e)
		elif e.id >= 1000 and e.mode == "parked" and e.idle >= 0.0 and d > 200.0 and e.seats == [0, 0, 0, 0]:
			remove_car(e)
	var pid: int = act[randi() % act.size()]
	var c: Vector3 = players[pid].world_pos()
	if traffic < mini(18 + act.size() * 5, 42):
		_spawn_traffic(c)
	var people := 0
	for n: Npc in npcs.values():
		if n.kind == "dancer" or n.kind == "bouncer" or n.state == "guard":
			continue
		people += 1
		if _nearest_player(n.global_position) > 150.0:
			remove_npc(n.id)
	if people < mini(16 + act.size() * 7, 58):
		_spawn_person(c)


func _spawn_traffic(c: Vector3) -> void:
	for _k in 8:
		var n := CityLayout.nearest_node(c + Vector3(randf_range(-240, 240), 0, randf_range(-240, 240)))
		var id := CityLayout.adj[n][randi() % CityLayout.adj[n].size()]
		var road := CityLayout.edges[id]
		if not road.drivable() or (road.cls == "lane" and randf() < 0.7):
			continue
		var fwd := randf() < 0.5
		var path := Roads.lane(id, fwd)
		var s := randf_range(3.0, maxf(4.0, path.length - 18.0))
		var k := path.find(s, 0)
		var q := path.at(s, k)
		if _nearest_player(q) < 110.0 or q.distance_to(c) > 255.0 or not _free_road(q, 12.0):
			continue
		var r := randf()
		var pol := 0.11 if "crackdown" in layout.modifiers else 0.06
		var style: String = "police" if r < pol else ("taxi" if r < 0.2 else ["hatch", "sedan", "hatch", "van", "sedan", "sport"][randi() % 6])
		var col := Color(0.02, 0.02, 0.025) if style == "taxi" else Color.from_hsv(randf(), randf_range(0.0, 0.8), randf_range(0.1, 0.8))
		var e := spawn_car(style, col, Transform3D(Basis.looking_at((path.pts[k + 1] - path.pts[k]).normalized()), q), "traffic")
		e.edge = id; e.fwd = fwd
		_plan(e)
		e.s = s
		e.k = k
		e.v = minf(8.0, path.vlim[k])
		return


## Puts the car at the start of its edge and selects the next one.
func _plan(e: CarEntry) -> void:
	var road := CityLayout.edges[e.edge]
	e.node_id = road.b if e.fwd else road.a
	e.next = Roads.next_edge(e.edge, e.fwd)
	e.nfwd = CityLayout.edges[e.next].a == e.node_id
	e.lane = Roads.lane(e.edge, e.fwd)
	e.turn = Roads.turn(e.edge, e.fwd, e.next, e.nfwd)
	e.on_turn = false
	e.s = 0.0
	e.k = 0


func _drive_traffic(e: CarEntry, delta: float) -> void:
	var path := e.turn if e.on_turn else e.lane
	if (e.id + _think) % 6 == 0:
		_look_ahead(e, path, delta * 6.0)
	var left := path.length - e.s
	var vmax := minf(path.vlim[e.k], maxf(0.0, (e.clear - 1.3) * 1.3))
	if not e.on_turn:
		vmax = minf(vmax, sqrt(e.turn.vlim[0] * e.turn.vlim[0] + 5.0 * left))
		if left < 34.0 and left > 2.0 and _must_stop(e, left):
			e.hold = clock + 1.5
			vmax = minf(vmax, sqrt(6.0 * maxf(0.0, left - 2.9)))
	e.brake = vmax < e.v - 0.5 or e.v < 0.2
	e.v = move_toward(e.v, vmax, delta * (3.0 if vmax > e.v else 9.0))
	e.s += e.v * delta
	if e.s >= path.length:
		var rest := e.s - path.length
		if e.on_turn:
			if _junc.has(e.node_id) and _junc[e.node_id][0] == e.id:
				_junc.erase(e.node_id)
			e.edge = e.next
			e.fwd = e.nfwd
			_plan(e)
			path = e.lane
		else:
			e.on_turn = true
			path = e.turn
			e.k = 0
		e.s = rest
	e.k = path.find(e.s, e.k)
	var d := path.pts[e.k + 1] - path.pts[e.k]
	var f := minf(1.0, delta * (4.0 + e.v))
	e.yaw = lerp_angle(e.yaw, atan2(-d.x, -d.z), f)
	e.pitch = lerpf(e.pitch, atan2(d.y, Vector2(d.x, d.z).length()), f)
	_place_traffic(e, path.at(e.s, e.k))


## Signals, or give way at a junction without them: one car (or one queue) at a time.
func _must_stop(e: CarEntry, left: float) -> bool:
	if CityLayout.has_lights(e.node_id):
		var sg := Mats.signal_state(CityLayout.light_axis(e.node_id, e.edge), CityLayout.lights[e.node_id].parity, clock_time())
		return sg == 2 or (sg == 1 and left > 7.0)
	if CityLayout.adj[e.node_id].size() < 3 or left > 11.0:
		return false
	var h: Array = _junc.get(e.node_id, [])
	if h.is_empty() or h[0] == e.id or h[2] == e.edge or clock - h[1] > 6.0 or not cars.has(h[0]) or cars[h[0]].mode != "traffic":
		if h.is_empty() or h[0] != e.id:
			_junc[e.node_id] = [e.id, clock, e.edge]
		return false
	return true


func _look_ahead(e: CarEntry, path: Roads.Path, dt: float) -> void:
	e.clear = path_clear(path, e.s, e.k, 2.25, 4.0 + e.v * 1.6, 0.95, e.id, Roads.lane(e.next, e.nfwd) if e.on_turn else e.turn)
	if e.clear > 3.0 or e.v > 0.5:
		e.block = 0.0
		return
	# Behind a car that waits for a signal, or a bus at its stop: wait too.
	if cars.has(hit_id) and cars[hit_id].hold > clock:
		e.hold = cars[hit_id].hold
		return
	if hit_id >= -100 and hit_id < 0 and transit[hit_id + 100].doors:
		return
	e.block += dt
	var p := e.node.global_position
	if e.block > 3.0 and randf() < 0.05:
		ev("sfx", ["horn", p])
	if e.block > (3.0 if e.on_turn else 7.0):
		# Do not stay stuck for ever. Never push people.
		var ahead := p - e.node.global_basis.z * 3.0
		for pid: int in players:
			if players[pid].world_pos().distance_to(ahead) < 4.0:
				return
		e.clear = 6.0


func _place_traffic(e: CarEntry, p: Vector3) -> void:
	e.node.global_transform = Transform3D(Basis.from_euler(Vector3(e.pitch, e.yaw, 0)), p)
	e.node.kinematic_visuals(e.v, e.brake)


func _spawn_person(c: Vector3) -> void:
	for _k in 6:
		var n := CityLayout.nearest_node(c + Vector3(randf_range(-120, 120), 0, randf_range(-120, 120)))
		var id := CityLayout.adj[n][randi() % CityLayout.adj[n].size()]
		var road := CityLayout.edges[id]
		if road.pave <= 0.0 or (road.bridge and randf() < 0.6):
			continue
		var t := randf_range(road.trim_a, road.length - road.trim_b)
		var side := 1.0 if randf() < 0.5 else -1.0
		var p := Roads.pave_point(road, true, t, side) + Vector3(0, CityLayout.KERB + 0.08, 0)
		var near := _nearest_player(p)
		if near < 38.0 or near > 130.0:
			continue
		var zone := CityLayout.district(p)
		var junk := 0.12
		var mug := 0.08
		match zone:
			"estate", "docks":
				junk = 0.36; mug = 0.1
			"suburb", "eastbank", "hill":
				junk = 0.08; mug = 0.2
			"seafront":
				junk = 0.06; mug = 0.05
			"oldtown", "park", "wood":
				junk = 0.16; mug = 0.12
		var f := 1.6 if "football" in layout.modifiers else 1.0
		var r := randf()
		var kind := "civilian"
		if r < junk * f:
			kind = "junkie"
		elif r < (junk + mug) * f:
			kind = "mugger"
		elif r > (0.88 if "crackdown" in layout.modifiers else 0.94):
			kind = "police"
		var who := spawn_npc(kind, p)
		who.tourist = kind == "civilian" and zone == "seafront"
		who.start_walk(id, randf() < 0.5, side, t)
		return


# ---------------------------------------------------------------- requests

func _near(pid: int, p: Vector3, r: float) -> bool:
	return players[pid].world_pos().distance_to(p) < r


func _handle(pid: int, action: String, d: Array) -> void:
	if not st.has(pid) or not running:
		return
	var s: Dictionary = st[pid]
	var p: Vector3 = players[pid].world_pos()
	if s.state == "ok":
		match action:
			"enter": _enter(pid, int(d[0]), bool(d[1]))
			"exit":
				if s.car >= 0:
					ev("sfx", ["car_door", p])
				_eject(pid)
			"hotwire":
				var e: CarEntry = cars.get(int(d[0]))
				if e and e.mode == "parked" and _near(pid, e.node.global_position, 6.0):
					e.locked = false
					crime(pid, 1, p, "Car theft")
					ev("sfx", ["glass", p])
					_enter(pid, e.id, true)
			"push":
				var e: CarEntry = cars.get(int(d[0]))
				if e and e.flat and _near(pid, e.node.global_position, 6.0):
					if e.seats[0] == 0:
						ev_to(pid, "toast", ["Someone must sit in the driver seat.", 1])
						return
					e.flat = false
					push_car(e)
					ev("sfx", ["engine_start", e.node.global_position])
					ev_to(e.seats[0], "toast", ["Push start! The engine runs.", 0])
			"board": _board(pid, int(d[0]))
			"alight":
				if s.ride >= 0:
					var t := transit[s.ride]
					if t.speed > 3.0:
						_eject(pid)
						damage(pid, minf(60.0, t.speed * 3.0), 0, t.velocity * 0.3, "thrown from a %s" % t.kind)
					else:
						_eject(pid)
			"shop": _shop(pid, int(d[0]))
			"pick":
				var id := int(d[0])
				if pickups.has(id) and _near(pid, pickups[id].pos, 4.0):
					if give_item(pid, pickups[id].item):
						ev("sfx", ["coin" if pickups[id].item[0] == "cash" else "pickup", p])
						ev("pickx", [id])
						push(pid)
					else:
						ev_to(pid, "toast", ["Your pockets are full. Drop something with [Q].", 1])
			"use": _use(pid, int(d[0]))
			"drop":
				if int(d[0]) >= 0 and int(d[0]) < s.items.size():
					drop_item(s.items.pop_at(int(d[0])), p)
					push(pid)
			"give": _give(pid, String(d[0]), int(d[1]))
			"team": _team(pid, int(d[0]))
			"home": _home(pid, int(d[0]), bool(d[1]))
			"revive":
				var o := int(d[0])
				if st.has(o) and st[o].state == "down" and _near(pid, players[o].world_pos(), 4.0):
					st[o].state = "ok"
					st[o].hp = 40.0
					push(o)
					ev("feed", ["%s helped %s up" % [Net.roster[pid], Net.roster[o]]])
			"rob":
				var o := int(d[0])
				if st.has(o) and st[o].state == "down" and _near(pid, players[o].world_pos(), 4.0):
					_rob(pid, o)
			"bail":
				var o := int(d[0])
				if st.has(o) and st[o].state == "jail" and s.cash >= 5.0 and _near(pid, players[o].world_pos(), 6.0):
					s.cash -= 5.0
					push(pid)
					release(o)
			"horn":
				if s.car >= 0 and cars.has(s.car):
					ev("sfx", ["horn", cars[s.car].node.global_position])
			"punch": _punch(pid, d[0])
			"crash": _crash(pid, int(d[0]), float(d[1]), int(d[2]))
	match action:
		"runover":
			var by := int(d[1])
			damage(pid, clampf(float(d[0]), 0.0, 200.0), by if st.has(by) else 0, Vector3.ZERO, "hit by traffic")
			if st.has(by) and by != pid:
				crime(by, 2, p, "Hit and run")
		"fall":
			damage(pid, clampf(float(d[0]), 0.0, 100.0), 0, Vector3.ZERO, "defeated by gravity")
		"river": _river(pid)
		"vomit":
			s.drunk = maxf(0.0, s.drunk - 9.0)
			ev("vomit", [pid])
			push(pid)


func _enter(pid: int, id: int, want_drive: bool) -> void:
	var e: CarEntry = cars.get(id)
	var s: Dictionary = st[pid]
	if e == null or in_vehicle(pid) or not _near(pid, e.node.global_position, 7.0):
		return
	if e.mode == "traffic" or e.mode == "police":
		if e.velocity().length() > 5.0 or not want_drive:
			return
		# Carjack.
		var n := spawn_npc("police" if e.style == "police" else "driver", _exit_spot(e, 0))
		n.target = pid
		n.state = "chase" if e.style == "police" else "fight"
		n.timer = 14.0
		n.bark("police" if e.style == "police" else "driver")
		crime(pid, 3 if e.style == "police" else 1, e.node.global_position, "Carjacking")
		e.locked = false
		e.node.siren = false
	var has_key := find_item(pid, "car_key", id) >= 0
	if e.locked and not has_key and e.seats == [0, 0, 0, 0]:
		ev_to(pid, "toast", ["Locked. Hold [F] to break in.", 1])
		ev_to(pid, "sfx", ["door_locked", players[pid].world_pos()])
		return
	var seat := e.free_seat(want_drive)
	if seat < 0:
		return
	e.locked = false
	e.seats[seat] = pid
	if seat == 0:
		e.last = e.node.net_state()
		e.mode = "player"
	s.car = id
	s.seat = seat
	push_car(e)
	push(pid)
	ev("sfx", ["car_door", e.node.global_position])
	if seat == 0:
		if e.flat:
			ev_to(pid, "toast", ["Flat battery. Another player must push the car: hold [E] behind it.", 1])
		else:
			ev("sfx", ["engine_start", e.node.global_position])
		if s.drunk > 30.0:
			ev_to(pid, "toast", ["You are drunk. The car will not go where you want, and the police will notice.", 1])


func _board(pid: int, tid: int) -> void:
	if tid < 0 or tid >= transit.size() or in_vehicle(pid):
		return
	var t := transit[tid]
	var s: Dictionary = st[pid]
	if not t.doors or not t.near_door(players[pid].world_pos()) or s.wanted >= 3:
		return
	var fare := 2.0 if t.kind == "bus" else 3.0
	if find_item(pid, "ticket") >= 0:
		pass
	elif s.cash >= fare:
		s.cash -= fare
		ev_to(pid, "sfx", ["ticket", players[pid].world_pos()])
	elif t.kind == "bus":
		ev_to(pid, "toast", ["Driver: \"£2. No money, no ride.\"", 1])
		return
	elif randf() < 0.4:
		crime(pid, 1, players[pid].world_pos(), "Fare dodging", true)
	s.ride = tid
	push(pid)


func _shop(pid: int, k: int) -> void:
	if k < 0 or k >= CityLayout.shops.size() or not _near(pid, CityLayout.shops[k].pos, 6.0):
		return
	var s: Dictionary = st[pid]
	var buy := func(price: float, it: String) -> void:
		if s.cash < price:
			ev_to(pid, "toast", ["You need £%.2f." % price, 1])
		elif give_item(pid, [it, 0]):
			s.cash -= price
			ev("sfx", ["coin", CityLayout.shops[k].pos])
			push(pid)
		else:
			ev_to(pid, "toast", ["Your pockets are full.", 1])
	match String(CityLayout.shops[k].type):
		"kebab": buy.call(3.5, "kebab")
		"offy": buy.call(1.5, "water")
		"ticket": buy.call(4.0, "ticket")
		"atm":
			if s.has("atm"):
				ev_to(pid, "toast", ["Card declined. Overdraft limit reached.", 1])
			else:
				s.atm = true
				s.cash += 10.0
				ev("sfx", ["coin", CityLayout.shops[k].pos])
				push(pid)
		"taxi":
			if s.wanted > 0:
				ev_to(pid, "toast", ["The cabbie does not want trouble with the police.", 1])
				return
			var pay := minf(5.0, s.cash)
			if pay < 0.5:
				ev_to(pid, "toast", ["You have no cash.", 1])
				return
			s.cash -= pay
			var pot: float = pots.get(k, 0.0) + pay
			push(pid)
			ev("sfx", ["coin", CityLayout.shops[k].pos])
			if pot >= taxi_fare():
				pot = 0.0
				for o: int in st:
					if st[o].state == "ok" and not in_vehicle(o) and _near(o, CityLayout.shops[k].pos, 9.0):
						_arrive(o, "shared a taxi")
			ev("pot", [k, pot])


func taxi_fare() -> float:
	return 25.0 if players.size() == 1 else 35.0


func _use(pid: int, k: int) -> void:
	var s: Dictionary = st[pid]
	if k < 0 or k >= s.items.size():
		return
	match String(s.items[k][0]):
		"kebab":
			s.hp = minf(100.0, s.hp + 45.0); s.drunk = maxf(0.0, s.drunk - 8.0)
			ev("sfx", ["eat", players[pid].world_pos()])
		"water":
			s.drunk = maxf(0.0, s.drunk - 20.0)
			ev("sfx", ["drink", players[pid].world_pos()])
		"coffee":
			s.drunk = maxf(0.0, s.drunk - 12.0); s.coffee = clock + 45.0
			ev("sfx", ["drink", players[pid].world_pos()])
		"beer":
			s.drunk = minf(100.0, s.drunk + 15.0); s.hp = minf(100.0, s.hp + 20.0)
			s.items[k] = ["bottle", 0]
			ev("sfx", ["drink", players[pid].world_pos()])
			push(pid)
			return
		_:
			return
	s.items.remove_at(k)
	push(pid)


func _give(pid: int, what: String, id: int) -> void:
	var s: Dictionary = st[pid]
	if s.cash < 2.0:
		ev_to(pid, "toast", ["You do not have £2.", 1])
		return
	if what == "npc" and npcs.has(id) and _near(pid, npcs[id].global_position, 4.5):
		s.cash -= 2.0
		npcs[id].cool = 60.0
		npcs[id].target = 0
		npcs[id].state = "walk"
		ev("say", [id, "You're a legend, mate."])
	elif what == "player" and st.has(id) and _near(pid, players[id].world_pos(), 4.5):
		s.cash -= 2.0
		st[id].cash += 2.0
		push(id)
		ev_to(id, "toast", ["%s gave you £2." % Net.roster[pid], 0])
	else:
		return
	ev("sfx", ["coin", players[pid].world_pos()])
	push(pid)


func _team(pid: int, o: int) -> void:
	if o == pid:
		if st[pid].team:
			st[pid].team = 0
			push(pid)
			ev("feed", ["%s left the team" % Net.roster[pid]])
		return
	if not st.has(o) or not _near(pid, players[o].world_pos(), 8.0):
		return
	if clock - float(_offers.get([o, pid], -99.0)) < 20.0:
		_offers.erase([o, pid])
		var t: int = st[o].team if st[o].team else st[pid].team
		if t == 0:
			_teams += 1
			t = _teams
		st[pid].team = t
		st[o].team = t
		push(pid)
		push(o)
		ev("feed", ["%s and %s are now a team" % [Net.roster[pid], Net.roster[o]]])
		ev("sfx", ["success", players[pid].world_pos()])
	else:
		_offers[[pid, o]] = clock
		ev_to(o, "offer", [pid])
		ev_to(pid, "toast", ["Offer sent to %s." % Net.roster[o], 0])


var _offers := {}


func _home(pid: int, h: int, smash: bool) -> void:
	if h < 0 or h >= layout.homes.size() or not _near(pid, layout.homes[h].door, 4.5):
		return
	var s: Dictionary = st[pid]
	var own: bool = s.home == h
	if not own:
		var ok := false
		for o: int in st:
			ok = ok or (st[o].home == h and same_team(pid, o))
		if not ok:
			return
	if find_item(pid, "house_key", h) < 0 and not smash:
		var mate_in := false
		for o: int in st:
			mate_in = mate_in or (same_team(pid, o) and st[o].state == "home" and st[o].get("in_house", -1) == h)
		if not mate_in:
			ev_to(pid, "toast", ["No key for this door. Hold [E] to break your window.", 1])
			ev_to(pid, "sfx", ["door_locked", layout.homes[h].door])
			return
	if smash:
		ev("sfx", ["glass", layout.homes[h].door])
		crime(pid, 1, layout.homes[h].door, "Burglary")
	s.in_house = h
	_arrive(pid, "climbed in the window" if smash else ("own bed, own key" if own else "slept on a friend's sofa"))


func _arrive(pid: int, how: String) -> void:
	var s: Dictionary = st[pid]
	if s.state == "home":
		return
	_order += 1
	s.state = "home"
	s.rank = _order
	s.how = how
	s.wanted = 0
	push(pid)
	ev("home", [pid, _order, how])


func _rob(pid: int, o: int) -> void:
	var v: Dictionary = st[o]
	if v.cash >= 1.0:
		st[pid].cash += v.cash
		ev_to(pid, "toast", ["You took £%.2f." % v.cash, 0])
		v.cash = 0.0
	elif not v.items.is_empty():
		var it: Array = v.items[randi() % v.items.size()]
		if give_item(pid, it):
			v.items.erase(it)
			ev_to(pid, "toast", ["You took: %s." % Items.title(it), 0])
	push(pid); push(o)


func _punch(pid: int, dir: Vector3) -> void:
	var s: Dictionary = st[pid]
	if clock < s.get("punch_t", 0.0):
		return
	s.punch_t = clock + 0.36
	ev("punch", [pid])
	var p: Vector3 = players[pid].world_pos()
	var bottle := find_item(pid, "bottle")
	var dmg := 45.0 if bottle >= 0 else 24.0
	var hit := false
	dir.y = 0
	dir = dir.normalized()
	for o: int in players:
		if o == pid or in_vehicle(o) or st[o].state != "ok":
			continue
		var d: Vector3 = players[o].world_pos() - p
		if d.length() < 2.0 and d.normalized().dot(dir) > 0.4:
			damage(o, dmg * 0.7, pid, dir * 5.0)
			ev("sfx", ["hit", players[o].world_pos()])
			crime(pid, 1, p, "Assault")
			hit = true
			break
	if not hit:
		for n: Npc in npcs.values():
			var d := n.global_position - p
			if n.state != "down" and d.length() < 2.1 and d.normalized().dot(dir) > 0.35:
				n.hurt(dmg, pid, dir * 4.5)
				hit = true
				break
	if hit and bottle >= 0 and randf() < 0.5:
		s.items.remove_at(bottle)
		ev("sfx", ["glass", p])
		push(pid)


func _crash(pid: int, id: int, impact: float, other: int) -> void:
	if st[pid].car != id:
		return
	if impact > 11.0:
		for o: int in cars[id].seats:
			if o:
				damage(o, minf(75.0, (impact - 10.0) * 3.2), 0, Vector3.ZERO, "wrapped round a lamp post")
	if impact > 6.0:
		crime(pid, 1, cars[id].node.global_position, "Dangerous driving")
	var e: CarEntry = cars.get(other)
	if e and e.mode == "traffic":
		var kick: Vector3 = cars[id].velocity()
		e.mode = "loose"
		e.locked = false
		e.idle = 0.0
		e.last = e.node.net_state()
		push_car(e)
		e.node.linear_velocity = -e.node.global_basis.z * e.v * 0.5 + kick * 0.45
		var n := spawn_npc("police" if e.style == "police" else "driver", _exit_spot(e, 0))
		n.target = pid
		n.timer = 12.0
		n.state = "chase" if e.style == "police" else "fight"
		n.bark("driver" if e.style != "police" else "police")


## p on the floor below it, or the closest pavement if there is none.
func _with_floor(p: Vector3) -> Vector3:
	var ray := PhysicsRayQueryParameters3D.create(p + Vector3(0, 1.5, 0), p - Vector3(0, 2.5, 0), 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	return Roads.back_on_pavement(p) if hit.is_empty() else hit.position + Vector3(0, 0.15, 0)


func _river(pid: int) -> void:
	var s: Dictionary = st[pid]
	if s.state == "down":
		ev("teleport", [pid, dry_land(players[pid].world_pos())])
	if s.state != "ok":
		return
	var p: Vector3 = players[pid].world_pos()
	if s.car >= 0:
		# The car is lost. Everybody swims.
		var e: CarEntry = cars[s.car]
		var crew := e.seats.filter(func(o: int) -> bool: return o != 0 and o != pid)
		_eject(pid)
		for o: int in crew:
			_eject(o)
			_swim(o, p)
		e.mode = "loose"
		e.node.health = 0.0
		e.last = e.node.net_state()
		push_car(e)
	_swim(pid, p)


## A place on the bank with a floor and room to stand. CityLayout.shore() can be some metres short at a quay wall.
func dry_land(p: Vector3) -> Vector3:
	var q := CityLayout.shore(p)
	var d := Vector3(q.x - p.x, 0, q.z - p.z).normalized()
	var space := get_world_3d().direct_space_state
	for k in 10:
		var c := q + d * (k * 1.5)
		var ray := PhysicsRayQueryParameters3D.create(c + Vector3(0, 2.0, 0), c - Vector3(0, 3.0, 0), 1)
		var hit := space.intersect_ray(ray)
		if not hit.is_empty() and hit.position.y > 0.6 and free_spot(hit.position + Vector3(0, 0.1, 0)):
			return hit.position + Vector3(0, 0.15, 0)
	return Roads.back_on_pavement(p)


func _swim(pid: int, p: Vector3) -> void:
	var s: Dictionary = st[pid]
	s.drunk = maxf(0.0, s.drunk - 30.0)
	var lost := ""
	if not s.items.is_empty():
		var k: int = randi() % s.items.size()
		var it: Array = s.items[k]
		if it[0] != "house_key":
			s.items.remove_at(k)
			lost = " You lost: %s." % Items.title(it)
	push(pid)
	ev("teleport", [pid, dry_land(p)])
	ev_to(pid, "toast", ["You fell in the water. Very sobering.%s" % lost, 1])
	damage(pid, 20.0, 0, Vector3.ZERO, "swept out to sea")


func _finish() -> void:
	if finished:
		return
	finished = true
	var rows := []
	for pid: int in st:
		var s: Dictionary = st[pid]
		var sc := 0
		if s.state == "home":
			sc = PLACE[mini(s.rank - 1, PLACE.size() - 1)]
			for o: int in st:
				if o != pid and same_team(pid, o) and st[o].state == "home":
					sc += 20
		sc += int(s.cash) + s.kos * 5 - s.arrests * 10
		rows.append({"name": Net.roster.get(pid, "?"), "id": pid, "home": s.state == "home", "rank": s.rank, "how": s.how if s.state == "home" else "slept rough",
			"cash": s.cash, "arrests": s.arrests, "score": maxi(0, sc), "team": s.team})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.score > b.score)
	ev("end", [rows])
