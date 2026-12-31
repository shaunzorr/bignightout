extends Node
## Scripted play test. Start with: godot --headless --path . -- --auto=<mode>
## Modes: solo, world (traffic, driving, trains, people, police on the big map), host, join (two processes on one machine), shots=<dir>

var mode := ""
var main: Node
var g: Game
var me: Player
var axis := Vector2.ZERO
var held := {}
var fails := 0


func check(what: String, ok: bool) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func bot(a: String) -> Variant:
	if a == "axis":
		return axis
	return held.get(a, false)


func wait(t: float) -> void:
	await get_tree().create_timer(t).timeout


func until(f: Callable, t: float) -> bool:
	var e := 0.0
	while e < t:
		if f.call():
			return true
		await get_tree().physics_frame
		e += 1.0 / 60.0
	return false


func _ready() -> void:
	await get_tree().process_frame
	match mode.get_slice("=", 0):
		"solo": await _solo()
		"world": await _world(mode.get_slice("=", 1))
		"host": await _host()
		"join": await _join()
		"steam":
			SteamSvc.start()
			print("STEAM available=%s status=%s" % [SteamSvc.available, SteamSvc.status])
		"load":
			Net.solo()
			var t := Time.get_ticks_msec()
			Net.start_match(5)
			await until(func() -> bool: return main.game != null, 60.0)
			print("LOAD %d ms" % (Time.get_ticks_msec() - t))
		"shots": await _shots(mode.get_slice("=", 1))
	print("RESULT %d failures" % fails)
	get_tree().quit(fails)


func _begin() -> void:
	g = main.game
	me = g.players[g.me]
	me.bot = bot


func s() -> Dictionary:
	return g.st[g.me]


func height_ok(p: Vector3, tol := 0.4) -> bool:
	return absf(p.y - Roads.surface(p)) < tol


## A place on the pavement of the edge closest to p.
func pavement(p: Vector3) -> Vector3:
	var n := CityLayout.nearest_edge(p)
	var e := CityLayout.edges[n[0]]
	return Roads.pave_point(e, true, clampf(n[1], e.trim_a + 4.0, e.length - e.trim_b - 4.0), 1.0) + Vector3(0, 0.25, 0)


func look_to(d: Vector3) -> void:
	me.cam_yaw = atan2(-d.x, -d.z)


## The local player drives car e to q. Returns [arrived, largest height error, seconds].
func drive_to(e: CarEntry, q: Vector3, vmax: float, limit: float) -> Array:
	var pilot := Roads.Pilot.new()
	pilot.set_path(Roads.route(e.node.global_position, q, vmax))
	var goal := pilot.path.pts[-1]
	var worst := 0.0
	var t := 0.0
	while t < limit:
		for o: CarEntry in g.cars.values():
			if o.mode == "traffic" and o.node.global_position.distance_to(e.node.global_position) < 90.0:
				g.remove_car(o)
		pilot.drive(e.node, vmax)
		axis = Vector2(-e.node.in_steer, -e.node.in_throttle)
		s().hp = 100.0; s().drunk = 0.0; s().wanted = 0
		var p := e.node.global_position
		worst = maxf(worst, absf(p.y - Roads.surface(p)))
		if Vector2(p.x - goal.x, p.z - goal.z).length() < 9.0:
			break
		await get_tree().physics_frame
		t += 1.0 / 60.0
	axis = Vector2(0, 1)
	await until(func() -> bool: return e.node.forward_speed() < 1.5, 5.0)
	axis = Vector2.ZERO
	held.jump = true
	await wait(1.0)
	held.clear()
	return [t < limit, worst, t]


func _clear_threats() -> void:
	for n: Npc in g.npcs.values():
		if n.kind in ["junkie", "mugger"]:
			g.remove_npc(n.id)


func _solo() -> void:
	Net.solo()
	Net.start_match(4242)
	check("match begins", await until(func() -> bool: return main.game != null and main.game.running, 20.0))
	_begin()
	g.layout.modifiers.clear()
	await wait(1.0)
	check("on the venue floor", me.is_on_floor() and height_ok(me.global_position))
	# Walk out of the door.
	var venue := CityLayout.place_xf(g.layout.venue)
	var depth := CityLayout.venue_size(g.layout.venue).z * 0.5
	look_to(venue.basis.z)
	axis = Vector2(0, -1)
	s().drunk = 0.0
	me.teleport(venue * Vector3(0, 0.1, depth - 3.0))
	await wait(2.0)
	var out := (venue.affine_inverse() * me.global_position).z - depth
	check("walks out of the door (%.1f)" % out, out > 1.0)
	axis = Vector2.ZERO
	# Own car.
	var e: CarEntry = g.cars[0]
	s().items = [["phone", 0], ["car_key", 0], ["house_key", s().home]]
	me.teleport(e.node.global_transform * Vector3(2.0, 0.3, 0))
	await wait(0.4)
	check("prompt to drive", me.prompts.any(func(q: Dictionary) -> bool: return q.action == "enter"))
	g.req("enter", [0, true])
	await wait(0.2)
	check("in own car", s().car == 0 and e.node.simulated)
	var p0 := e.node.global_position
	# From the parking space to the lane: the bot does not look out for parked cars.
	var n0 := CityLayout.nearest_edge(p0)
	var road := CityLayout.edges[n0[0]]
	e.node.global_transform = Roads.car_xf(road, true, n0[1], road.lane).translated(Vector3(0, 0.15, 0))
	var far: Vector3 = p0
	for q in CityLayout.nodes:
		var ahead := (q - p0).normalized().dot(-e.node.global_basis.z) > 0.7      # the pilot cannot turn round in the street
		if ahead and q.distance_to(p0) > 70.0 and (far == p0 or q.distance_to(p0) < far.distance_to(p0)):
			far = q
	await drive_to(e, far, 14.0, 20.0)
	check("car drives (%.0f m, %.0f m/s)" % [e.node.global_position.distance_to(p0), e.node.velocity().length()], e.node.global_position.distance_to(p0) > 20.0)
	axis = Vector2.ZERO
	held.jump = true
	await wait(3.0)
	held.clear()
	g.req("exit")
	await wait(0.6)
	check("out of the car, on the ground (y %.2f)" % me.global_position.y, s().car == -1 and height_ok(me.global_position))
	check("car parks itself", await until(func() -> bool: return e.mode == "parked", 8.0))
	# Traffic.
	await wait(6.0)
	var tr := g.cars.values().filter(func(x: CarEntry) -> bool: return x.mode == "traffic")
	check("traffic runs (%d cars)" % tr.size(), tr.size() > 8)
	var moving := tr.filter(func(x: CarEntry) -> bool: return x.v > 2.0).size()
	check("traffic moves (%d)" % moving, moving > 3)
	check("people walk (%d)" % g.npcs.size(), g.npcs.size() > 15)
	# Bus.
	for k: int in [0, 3]:
		s().cash = 50.0; s().hp = 100.0; s().wanted = 0
		var t := g.transit[k]
		check("%s opens its doors" % t.kind, await until(func() -> bool: return t.doors and t.wait > 3.0, 90.0))
		_clear_threats()
		s().state = "ok"; s().hp = 100.0
		me.teleport(t.exit_point(Vector3.ZERO))
		await wait(0.3)
		check("%s prompt" % t.kind, me.prompts.any(func(q: Dictionary) -> bool: return q.action == "board"))
		g.req("board", [k])
		await wait(0.3)
		check("rides the %s" % t.kind, s().ride == k)
		var a := me.global_position
		await until(func() -> bool: return t.speed > 6.0, 40.0)
		check("moves with the %s" % t.kind, me.global_position.distance_to(a) > 5.0 and me.global_position.distance_to(t.global_position) < 30.0)
		await until(func() -> bool: return t.doors, 90.0)
		g.req("alight")
		await wait(0.8)
		check("leaves the %s (y %.2f)" % [t.kind, me.global_position.y], s().ride == -1 and me.is_on_floor() and (absf(me.global_position.y - CityLayout.platform_y) < 0.3 if k else height_ok(me.global_position)))
	# Station stairs: walk from the platform to the street.
	for q in 2:
		var stn := CityLayout.stations[1 + q]
		var end: Vector3 = stn.dir * float(stn.ends[q])
		var side := CityLayout.left_of(stn.dir) * (1.0 if q == 0 else -1.0)
		var top: Vector3 = stn.pos + end * (CityLayout.platform_half - 1.0) + side * 7.35
		me.teleport(Vector3(top.x, CityLayout.platform_y + 0.1, top.z))
		look_to(end)
		axis = Vector2(0, -1)
		var ground := await until(func() -> bool: return me.is_on_floor() and height_ok(me.global_position), 9.0)
		check("%s: walks down the stairs (y %.2f)" % [stn.name, me.global_position.y], ground)
		look_to(-end)
		check("%s: walks up the stairs" % stn.name, await until(func() -> bool: return absf(me.global_position.y - CityLayout.platform_y) < 0.15, 10.0))
		axis = Vector2.ZERO
	# Shop, item, fight.
	s().cash = 50.0; s().hp = 60.0; s().wanted = 0
	me.teleport(CityLayout.shops[0].pos + CityLayout.shops[0].dir * 1.6 + Vector3(0, 0.3, 0))
	await wait(0.2)
	g.req("shop", [0])
	check("buys a kebab", g.find_item(g.me, "kebab") >= 0)
	g.req("use", [g.find_item(g.me, "kebab")])
	check("kebab heals (%.0f)" % s().hp, s().hp > 95.0)
	var n := g.spawn_npc("civilian", me.global_position + Vector3(0, 0, -1.2))
	await wait(0.1)
	for k in 5:
		me.cam_yaw = 0.0
		if is_instance_valid(n) and n.state != "down":
			n.global_position = me.global_position + Vector3(0, 0, -1.2)
			me.punch()
		await wait(0.45)
	check("knocks out a civilian", not is_instance_valid(n) or n.state == "down")
	# Mugger.
	s().hp = 100.0; s().state = "ok"; s().cash = 20.0
	_clear_threats()
	me.teleport(pavement(Vector3(-300, 0, 230)))
	await wait(0.2)
	var m := g.spawn_npc("mugger", me.global_position + Vector3(9, 0, 0))
	m.cool = 0.0
	check("mugger steals", await until(func() -> bool: return is_instance_valid(m) and not m.loot.is_empty(), 12.0))
	# Police.
	s().hp = 100.0; s().cash = 20.0; s().wanted = 0
	var cop := g.spawn_npc("police", me.global_position + Vector3(8, 0, 0))
	g.crime(g.me, 3, me.global_position, "Test", true)
	check("wanted", s().wanted == 3)
	check("arrested", await until(func() -> bool: return s().state == "jail", 25.0))
	await wait(1.0)
	check("stands at the police station (%.1f m)" % me.global_position.distance_to(CityLayout.police_spawn()), me.is_on_floor() and me.global_position.distance_to(CityLayout.police_spawn()) < 30.0)
	check("released", await until(func() -> bool: return s().state == "ok", 45.0))
	# Police car chase.
	s().wanted = 4
	me.teleport(pavement(Vector3(-250, 0, 0)))
	check("police car sent", await until(func() -> bool: return g.cars.values().any(func(x: CarEntry) -> bool: return x.mode == "police" and x.target == g.me), 20.0))
	var near := await until(func() -> bool:
		s().hp = 100.0
		return s().state == "jail" or g.cars.values().any(func(x: CarEntry) -> bool: return x.mode == "police" and x.node.global_position.distance_to(me.global_position) < 25.0), 60.0)
	check("police car arrives", near)
	s().wanted = 0; s().state = "ok"; s().hp = 100.0
	# River.
	var river := Vector3.ZERO
	for x in range(0, 260, 4):
		if CityLayout.district(Vector3(x, 0, 200)) == "river" and CityLayout.district(Vector3(x + 50, 0, 200)) == "river":
			river = Vector3(x + 25, 0.5, 200)
			break
	check("river found (%s)" % river, river != Vector3.ZERO)
	for w: Vector3 in [river, Vector3(-1100, 0.5, 0)]:
		me.teleport(w)
		check("water throws the player out (%s)" % str(w), await until(func() -> bool: return me.is_on_floor() and me.global_position.y > 0.3 and me.global_position.distance_to(w) > 5.0, 8.0))
		await wait(3.2)
	# A car in the river.
	g.st[g.me].hp = 100.0
	e.node.global_position = river + Vector3(0, 2.5, 0)
	me.teleport(e.node.global_position + Vector3(2, 0, 0))
	e.seats = [0, 0, 0, 0]; e.flat = false
	g.req("enter", [0, true])
	check("car sinks, player swims", await until(func() -> bool: return s().car < 0 and me.is_on_floor() and me.global_position.y > 0.3, 10.0))
	check("sunk car is a wreck", e.node.health <= 0.0)
	# Death and hospital.
	g.damage(g.me, 500.0, 0)
	check("knocked out", s().state == "down")
	s().timer = 0.5
	await wait(1.0)
	check("hospital", s().state == "ok" and me.global_position.distance_to(CityLayout.hospital_spawn()) < 30.0 and me.is_on_floor() and height_ok(me.global_position))
	# Home.
	s().items = [["house_key", s().home]]
	var h: Dictionary = g.layout.homes[s().home]
	me.teleport(h.door + h.dir * 0.8 + Vector3(0, 0.4, 0))
	await wait(0.4)
	check("home prompt, stands at the door (%s)" % str(me.global_position - h.door), me.prompts.any(func(q: Dictionary) -> bool: return q.action == "home"))
	g.req("home", [s().home, false])
	await wait(0.6)
	check("match ends at home", g.finished and g.results.size() == 1 and g.results[0].home)
	Net.end_match()
	await wait(0.5)
	check("back in the lobby", main.game == null and main.menu.visible)
	Net.start_match(99)
	check("second match", await until(func() -> bool: return main.game != null and main.game.running, 20.0))


func _world(part: String) -> void:
	Net.solo()
	Net.start_match(4242)
	check("match begins", await until(func() -> bool: return main.game != null and main.game.running, 60.0))
	_begin()
	g.layout.modifiers.clear()
	s().drunk = 0.0
	if part != "drive":
		await _world_streets()
	if part != "streets":
		await _world_drive()


func _world_streets() -> void:
	# Traffic and people in different parts of the map.
	for area: Array in [["downtown", Vector3(-150, 0, -120)], ["hill side", Vector3(420, 0, -330)], ["seafront", Vector3(-380, 0, 610)], ["river", Vector3(40, 0, 180)]]:
		me.teleport(pavement(area[1]))
		await wait(14.0)
		var past := {}
		var seen := 0
		var moved := 0
		var worst := 0.0
		var t0 := Time.get_ticks_usec()
		var wet := 0
		for k in 90:
			for w in 40:
				await get_tree().physics_frame
			s().hp = 100.0
			for x: CarEntry in g.cars.values():
				if x.mode != "traffic":
					continue
				var p := x.node.global_position
				var n := CityLayout.nearest_edge(p)
				var err := absf(p.y - CityLayout.edges[n[0]].at(n[1]).y)
				if err > worst:
					worst = err
					if err > 0.4:
						print("  height ", x.id, " ", p, " ", CityLayout.edges[n[0]].name, " ", err, " turn ", x.on_turn)
				# 24 s windows: a car may wait for one red light.
				if k % 36 == 0:
					past[x.id] = p
				elif k % 36 == 35 and past.has(x.id):
					seen += 1
					if p.distance_to(past[x.id]) > 12.0:
						moved += 1
					else:
						print("  stuck ", x.id, " ", p, " v ", x.v, " clear ", x.clear, " block ", x.block, " turn ", x.on_turn, " hold ", x.hold > g.clock, " lights ", CityLayout.has_lights(x.node_id), " s ", x.s, "/", x.lane.length)
			for n: Npc in g.npcs.values():
				var q := n.global_position
				if q.y < 0.2 or absf(q.y - Roads.surface(q)) > 1.2 and n.kind != "dancer" and n.state != "down":
					wet += 1
					print("  person ", n.kind, " ", n.state, " ", q, " ground ", Roads.surface(q))
		check("%s: traffic moves (%d of %d)" % [area[0], moved, seen], seen > 8 and moved > seen * 0.7)
		print("  %s: %.1f ms real time per tick, %d traffic cars" % [area[0], (Time.get_ticks_usec() - t0) / 3600000.0, g.cars.values().filter(func(x: CarEntry) -> bool: return x.mode == "traffic").size()])
		check("%s: wheels on the road (%.2f)" % [area[0], worst], worst < 0.4)
		check("%s: people stay on land (%d, %d people)" % [area[0], wet, g.npcs.size()], wet == 0 and g.npcs.size() > 10)
	# Police find the player.
	for area: Array in [["suburb", Vector3(700, 0, 0)], ["hill road", Vector3(560, 0, -410)], ["old town", Vector3(-300, 0, -300)]]:
		for x: CarEntry in g.cars.values():
			if x.mode == "police":
				g.remove_car(x)
		me.teleport(pavement(area[1]))
		var t := 0.0
		var ok := false
		while t < 75.0 and not ok:
			s().hp = 100.0; s().wanted = 4; s().state = "ok"; s().arrest = 0.0
			ok = g.cars.values().any(func(x: CarEntry) -> bool: return x.mode == "police" and x.node.global_position.distance_to(me.global_position) < 22.0)
			await get_tree().physics_frame
			t += 1.0 / 60.0
		check("police reach the player: %s (%.0f s)" % [area[0], t], ok)


func _world_drive() -> void:
	var e: CarEntry = g.cars[0]
	e.flat = false
	s().items = [["phone", 0], ["car_key", 0], ["house_key", s().home]]
	var south := CityLayout.edges.filter(func(x: CityLayout.RoadEdge) -> bool: return x.name == "South Crossing")[0] as CityLayout.RoadEdge
	var hill := CityLayout.edges.filter(func(x: CityLayout.RoadEdge) -> bool: return x.name == "Beacon Road" and x.dead)[0] as CityLayout.RoadEdge
	var foot: CityLayout.RoadEdge = null
	for id in CityLayout.adj[hill.a if CityLayout.adj[hill.a].size() > 1 else hill.b]:
		if id != hill.id:
			foot = CityLayout.edges[id]
	for leg: Array in [["over South Crossing", CityLayout.nodes[south.a] + Vector3(-60, 0, 0), CityLayout.nodes[south.b] + Vector3(60, 0, 0)],
			["up Beacon Road", foot.at(foot.length * 0.5), hill.at(hill.length - 14.0 if CityLayout.adj[hill.b].size() == 1 else 14.0)]]:
		var n := CityLayout.nearest_edge(leg[1])
		var road := CityLayout.edges[n[0]]
		var ahead := Roads.route(leg[1], leg[2])
		var fwd := road.dir(n[1]).dot(ahead.pts[2] - ahead.pts[0]) > 0.0
		var xf := Roads.car_xf(road, fwd, n[1] if fwd else road.length - n[1], road.lane)
		xf.origin.y += 0.2
		e.node.global_transform = xf
		me.teleport(xf * Vector3(2, 0.3, 0))
		await wait(0.2)
		g.req("enter", [0, true])
		await wait(0.2)
		var r := await drive_to(e, leg[2], 20.0, 90.0)
		check("drives %s (%.0f s, height error %.2f, health %.0f, at %s)" % [leg[0], r[2], r[1], e.node.health, e.node.global_position], r[0] and r[1] < 0.8)
		var p0 := e.node.global_position
		await wait(3.0)
		check("handbrake holds on the slope (%.2f m)" % e.node.global_position.distance_to(p0), e.node.global_position.distance_to(p0) < 0.6)
		g.req("exit")
		await wait(0.6)
		check("gets out on the slope (y %.2f, ground %.2f)" % [me.global_position.y, Roads.surface(me.global_position)], s().car < 0 and height_ok(me.global_position))
		check("car parks", await until(func() -> bool: return e.mode == "parked", 8.0))
	# Train through the curve between Riverside and Eastbank, in every car.
	var t := g.transit[4]
	t.dir = 1.0
	t.next_mark = 2
	t.dist = CityLayout.stations[2].s
	t.wait = 4.0
	t.set_doors(true)
	t._place()
	s().cash = 20.0; s().wanted = 0; s().hp = 100.0
	me.teleport(t.exit_point(Vector3(0, 0, 20)))
	await wait(0.3)
	check("stands on the platform", me.is_on_floor() and absf(me.global_position.y - CityLayout.platform_y) < 0.3)
	g.req("board", [4])
	await wait(0.3)
	check("on the train", s().ride == 4)
	var bad := 0.0
	var turned := 0.0
	var y0 := t.yaw
	axis = Vector2(0, -0.35)      # walk to the front while it moves
	while t.next_mark != 3 or t.wait <= 0.0:
		look_to(-t.basis_at(me.local_pos).z)
		var l := t.local_from_world(me.global_position)
		bad = maxf(bad, maxf(absf(l.x) - t.half_w, maxf(absf(l.z) - t.length * 0.5, absf(l.y - t.floor_y))))
		var line := CityLayout.rail_at(t.dist - l.z)
		bad = maxf(bad, Vector2(me.global_position.x - line.x, me.global_position.z - line.z).length() - 3.3)
		turned = maxf(turned, absf(wrapf(t.yaw - y0, -PI, PI)))
		await get_tree().physics_frame
	axis = Vector2.ZERO
	check("rider stays inside through the curve (%.2f, turned %.0f deg)" % [bad, rad_to_deg(turned)], bad < 0.05 and turned > 0.1)
	check("walked through the train (z %.1f)" % me.local_pos.z, me.local_pos.z < 0.0)
	g.req("alight")
	await wait(0.5)
	check("leaves on the platform (y %.2f)" % me.global_position.y, me.is_on_floor() and absf(me.global_position.y - CityLayout.platform_y) < 0.3)
	# Jump off between stations.
	t.wait = 0.5
	g.req("board", [4])
	await until(func() -> bool: return t.speed > 12.0, 30.0)
	g.req("alight")
	await wait(1.0)
	check("jump lands on the deck (y %.2f)" % me.global_position.y, s().ride < 0 and me.is_on_floor() and absf(me.global_position.y - CityLayout.rail_y) < 0.4)


func _host() -> void:
	Net.my_name = "Hosty"
	Net.host_lan()
	check("client joins", await until(func() -> bool: return Net.roster.size() == 2, 40.0))
	Net.start_match(777)
	check("both load", await until(func() -> bool: return main.game != null and main.game.running, 60.0))
	_begin()
	s().drunk = 0.0
	var o: int = g.players.keys().filter(func(x: int) -> bool: return x != 1)[0]
	var them: Player = g.players[o]
	await wait(1.0)
	# Client scripts a walk. The host must see it.
	var p := them.global_position
	check("host sees the client move", await until(func() -> bool: return them.global_position.distance_to(p) > 2.0, 10.0))
	await until(func() -> bool: return g.st[o].car >= 0, 15.0)
	check("client is in a car", g.st[o].car >= 0)
	var c: CarEntry = g.cars[g.st[o].car]
	var q := c.node.global_position
	await wait(3.0)
	check("host sees the car move (%.1f m)" % c.node.global_position.distance_to(q), c.node.global_position.distance_to(q) > 8.0)
	check("client leaves the car", await until(func() -> bool: return g.st[o].car < 0, 12.0))
	# Team up.
	me.teleport(them.global_position + Vector3(1.2, 0.2, 0))
	g.req("team", [o])
	check("team made", await until(func() -> bool: return g.same_team(1, o), 8.0))
	# Knock out, client revived by the host.
	g.damage(o, 500.0, 1)
	await wait(0.5)
	me.teleport(them.global_position + Vector3(0.8, 0.2, 0))
	g.req("revive", [o])
	check("revive", g.st[o].state == "ok")
	await wait(1.0)
	s().items.append(["house_key", s().home])
	for pid: int in g.st:
		var h: Dictionary = g.layout.homes[s().home]
		g.ev("teleport", [pid, h.door + h.dir * 0.8 + Vector3(0, 0.4, 0)])
	await wait(1.0)
	g.req("home", [s().home, false])
	check("friend may use my sofa", await until(func() -> bool: return g.finished, 10.0))
	check("both got home", g.results.all(func(r: Dictionary) -> bool: return r.home))
	await wait(1.5)
	Net.end_match()
	await wait(1.0)


func _join() -> void:
	Net.my_name = "Clienty"
	await wait(1.0)
	Net.join_lan("127.0.0.1")
	check("joined", await until(func() -> bool: return Net.roster.size() == 2, 20.0))
	check("match begins", await until(func() -> bool: return main.game != null and main.game.running, 80.0))
	_begin()
	await wait(1.5)
	axis = Vector2(1, 0)
	await wait(1.5)
	axis = Vector2.ZERO
	check("sees people (%d)" % g.npcs.size(), g.npcs.size() > 5)
	me.teleport(g.cars[1].node.global_transform * Vector3(2.0, 0.3, 0))
	await wait(0.5)
	g.req("hotwire", [1])
	check("client gets in the car", await until(func() -> bool: return s().car == 1, 5.0))
	axis = Vector2(0, -1)
	await wait(4.0)
	check("client drives", g.cars[1].node.velocity().length() > 5.0 or g.cars[1].node.health < 100.0)
	axis = Vector2.ZERO
	held.jump = true
	await wait(2.5)
	held.clear()
	g.req("exit")
	check("client gets out", await until(func() -> bool: return s().car < 0, 5.0))
	check("sees traffic", g.cars.values().any(func(x: CarEntry) -> bool: return x.mode == "traffic"))
	check("team offer arrives", await until(func() -> bool: return not me.team_offer.is_empty(), 10.0))
	g.req("team", [1])
	check("in the team", await until(func() -> bool: return g.same_team(1, g.me), 5.0))
	check("knocked out", await until(func() -> bool: return s().state == "down", 10.0))
	check("helped up", await until(func() -> bool: return s().state == "ok", 10.0))
	check("host is home", await until(func() -> bool: return g.st[1].state == "home", 15.0))
	await wait(0.5)
	g.req("home", [g.st[1].home, false])
	check("results", await until(func() -> bool: return g != null and g.finished, 10.0))
	check("back to the lobby", await until(func() -> bool: return main.game == null, 10.0))


func _snap(dir: String, n: String) -> void:
	g.hud.set("_map_pin", n == "map")
	for k in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/g_%s.png" % [dir, n])


func _shots(dir: String) -> void:
	var part := mode.get_slice("=", 2)
	if part == "menu":
		await wait(1.0)
		get_viewport().get_texture().get_image().save_png(dir + "/g_menu.png")
		return
	Net.solo()
	Net.start_match(4242)
	await until(func() -> bool: return main.game != null and main.game.running, 60.0)
	_begin()
	var c := CityLayout.place_xf(g.layout.venue)
	if part == "a":
		me.cam_yaw = 0.5
		await wait(0.6)
		await _snap(dir, "spawn")
		me.teleport(c * Vector3(4, 0.4, 19))
		me.cam_yaw = CityLayout.places[g.layout.venue].yaw - 0.6
		s().drunk = 20.0
		await wait(1.0)
		await _snap(dir, "street")
		await _snap(dir, "map")
	elif part == "b":
		s().drunk = 0.0
		var e: CarEntry = g.cars[0]
		g.st[g.me].items.append(["car_key", 0])
		me.teleport(e.node.global_transform * Vector3(2.0, 0.3, 0))
		await wait(0.2)
		g.req("enter", [0, true])
		axis = Vector2(0, -1)
		await wait(2.5)
		s().wanted = 3
		await _snap(dir, "drive")
		s().wanted = 0
		axis = Vector2.ZERO
		g.req("exit")
		var h: Dictionary = g.layout.homes[s().home]
		me.teleport(Roads.on_surface(h.door + h.dir * 5.0, 0.3))
		me.cam_yaw = atan2(h.dir.x, h.dir.z) + 0.25
		await wait(0.5)
		await _snap(dir, "home")
	else:
		for k: int in [0, 3]:
			var t := g.transit[k]
			s().cash = 20.0; s().drunk = 0.0
			t.wait = 30.0
			if k == 0:
				t.dist = float(Roads.bus_marks[0][0]) - 0.1
				t.next_mark = 0
				t._place()
			t.set_doors(true)
			me.teleport(t.exit_point(Vector3.ZERO) + Vector3(0, 0, 0))
			me.cam_yaw = t.yaw - 0.9
			await wait(0.4)
			await _snap(dir, "%s_out" % t.kind)
			g.req("board", [k])
			await wait(0.3)
			me.cam_yaw = t.yaw + (PI if k == 0 else 0.0)
			await _snap(dir, "%s_in" % t.kind)
			g.req("alight")
			await wait(0.2)
