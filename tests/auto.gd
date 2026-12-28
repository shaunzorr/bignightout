extends Node
## Scripted play test. Start with: godot --headless --path . -- --auto=<mode>
## Modes: solo, host, join (two processes on one machine), shots=<dir>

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
	check("on the venue floor", me.is_on_floor() and absf(me.global_position.y - 0.08) < 0.1)
	# Walk out of the door.
	var z0 := me.global_position.z
	me.cam_yaw = PI
	axis = Vector2(0, -1)
	s().drunk = 0.0
	var c := CityLayout.venue_centre(g.layout.venue)
	me.teleport(c + Vector3(0, 0.1, CityLayout.venue_size(g.layout.venue).z * 0.5 - 3.0))
	await wait(2.0)
	check("walks out of the door (%.1f)" % me.global_position.z, me.global_position.z > c.z + CityLayout.venue_size(g.layout.venue).z * 0.5 + 1.0)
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
	axis = Vector2(0, -1)
	await wait(4.0)
	check("car drives (%.0f m, %.0f m/s)" % [e.node.global_position.distance_to(p0), e.node.velocity().length()], e.node.global_position.distance_to(p0) > 20.0)
	axis = Vector2.ZERO
	held.jump = true
	await wait(3.0)
	held.clear()
	g.req("exit")
	await wait(0.6)
	check("out of the car, on the ground (y %.2f)" % me.global_position.y, s().car == -1 and me.global_position.y < 0.5 and me.global_position.y > -0.1)
	check("car parks itself", await until(func() -> bool: return e.mode == "parked", 8.0))
	# Traffic.
	await wait(6.0)
	var tr := g.cars.values().filter(func(x: CarEntry) -> bool: return x.mode == "traffic")
	check("traffic runs (%d cars)" % tr.size(), tr.size() > 8)
	var moving := tr.filter(func(x: CarEntry) -> bool: return x.v > 2.0).size()
	check("traffic moves (%d)" % moving, moving > 3)
	check("people walk (%d)" % g.npcs.size(), g.npcs.size() > 15)
	# Bus.
	for k: int in [0, 2]:
		s().cash = 50.0; s().hp = 100.0; s().wanted = 0
		var t := g.transit[k]
		check("%s opens its doors" % t.kind, await until(func() -> bool: return t.doors, 90.0))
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
		check("leaves the %s (y %.2f)" % [t.kind, me.global_position.y], s().ride == -1 and (absf(me.global_position.y - (CityLayout.PLATFORM_Y if k else 0.08)) < 0.4))
	# Station stairs: walk from the platform to the street.
	var st: Array = CityLayout.STATIONS[1]
	me.teleport(Vector3(st[1] + CityLayout.PLATFORM_HALF - 1.0, CityLayout.PLATFORM_Y + 0.1, 40 + 7.35))
	me.cam_yaw = -PI * 0.5
	axis = Vector2(0, -1)
	await wait(6.5)
	check("walks down the stairs (y %.2f)" % me.global_position.y, me.global_position.y < 0.3)
	me.cam_yaw = PI * 0.5
	await wait(9.0)
	check("walks up the stairs (y %.2f)" % me.global_position.y, me.global_position.y > 8.2)
	axis = Vector2.ZERO
	# Shop, item, fight.
	s().cash = 50.0; s().hp = 60.0; s().wanted = 0
	me.teleport(g.layout.shops[0].pos + g.layout.shops[0].dir * 1.6 + Vector3(0, 0.2, 0))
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
	me.teleport(Vector3(CityLayout.XS[3] + 40, 0.2, CityLayout.ZS[7] + 7))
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
	check("released", await until(func() -> bool: return s().state == "ok", 45.0))
	# Police car chase.
	s().wanted = 4
	me.teleport(Vector3(CityLayout.XS[4] + 40, 0.2, CityLayout.ZS[4] + 7))
	check("police car sent", await until(func() -> bool: return g.cars.values().any(func(x: CarEntry) -> bool: return x.mode == "police" and x.target == g.me), 20.0))
	var near := await until(func() -> bool:
		s().hp = 100.0
		return s().state == "jail" or g.cars.values().any(func(x: CarEntry) -> bool: return x.mode == "police" and x.node.global_position.distance_to(me.global_position) < 25.0), 60.0)
	check("police car arrives", near)
	s().wanted = 0; s().state = "ok"; s().hp = 100.0
	# River.
	me.teleport(Vector3(330, 0.5, 100))
	check("river throws the player out", await until(func() -> bool: return me.global_position.y > -0.5 and (me.global_position.x < 290 or me.global_position.x > 370), 6.0))
	# Death and hospital.
	g.damage(g.me, 500.0, 0)
	check("knocked out", s().state == "down")
	s().timer = 0.5
	await wait(1.0)
	check("hospital", s().state == "ok" and me.global_position.distance_to(CityLayout.hospital_spawn()) < 3.0)
	# Home.
	s().items = [["house_key", s().home]]
	var h: Dictionary = g.layout.homes[s().home]
	me.teleport(h.pos + h.dir * 0.8 + Vector3(0, 0.2, 0))
	await wait(0.4)
	check("home prompt, stands at the door (%s)" % str(me.global_position - h.pos), me.prompts.any(func(q: Dictionary) -> bool: return q.action == "home"))
	g.req("home", [s().home, false])
	await wait(0.6)
	check("match ends at home", g.finished and g.results.size() == 1 and g.results[0].home)
	Net.end_match()
	await wait(0.5)
	check("back in the lobby", main.game == null and main.menu.visible)
	Net.start_match(99)
	check("second match", await until(func() -> bool: return main.game != null and main.game.running, 20.0))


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
		g.ev("teleport", [pid, h.pos + h.dir * 0.8 + Vector3(0, 0.2, 0)])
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
	var c := CityLayout.venue_centre(g.layout.venue)
	if part == "a":
		me.cam_yaw = 0.5
		await wait(0.6)
		await _snap(dir, "spawn")
		me.teleport(c + Vector3(4, 0.2, 19))
		me.cam_yaw = -0.6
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
		me.teleport(h.pos + h.dir * 5.0 + Vector3(0, 0.3, 0))
		me.cam_yaw = atan2(h.dir.x, h.dir.z) + 0.25
		await wait(0.5)
		await _snap(dir, "home")
	else:
		for k: int in [0, 2]:
			var t := g.transit[k]
			s().cash = 20.0; s().drunk = 0.0
			t.wait = 30.0
			if k == 0:
				t.dist = float(t.marks[0][0]) - 0.1
				t.next_mark = 0
				t._place_bus()
			t.set_doors(true)
			me.teleport(t.exit_point(Vector3.ZERO) + Vector3(0, 0, 0))
			me.cam_yaw = t.yaw - 0.9 if k == 0 else 0.5
			await wait(0.4)
			await _snap(dir, "%s_out" % t.kind)
			g.req("board", [k])
			await wait(0.3)
			me.cam_yaw = t.yaw + (PI if k == 0 else 0.0)
			await _snap(dir, "%s_in" % t.kind)
			g.req("alight")
			await wait(0.2)
