extends Node3D
## Dev tool: pictures and a walk test of the bridges, landmarks, venues and stations.
## godot --path . res://tests/shot_landmarks.tscn -- shots out_dir [names,comma]
## godot --headless --path . res://tests/shot_landmarks.tscn -- walk

var world: Node3D


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var l := CityLayout.new(1)
	var t := Time.get_ticks_msec()
	if a.size() > 0 and a[0] == "time":
		var body := StaticBody3D.new()
		for f: Callable in [Landmarks.build, Venues.build, Railway.build]:
			t = Time.get_ticks_msec()
			f.call(self, body)
			print(f, " ms ", Time.get_ticks_msec() - t, " shapes ", body.get_child_count())
		add_child(body)
		var tris := 0
		var surf := 0
		var lights := 0
		for n: Node in find_children("*", "", true, false):
			if n is MeshInstance3D:
				surf += n.mesh.get_surface_count()
				if n.mesh is ArrayMesh:
					for i in n.mesh.get_surface_count():
						tris += n.mesh.surface_get_array_index_len(i) / 3
			elif n is Light3D:
				lights += 1
		print("triangles ", tris, " surfaces ", surf, " lights ", lights)
		get_tree().quit()
		return
	var b := CityBuilder.new()
	add_child(b)
	b.build(l)
	world = b
	print("build ms ", Time.get_ticks_msec() - t)
	if a.size() > 0 and a[0] == "walk":
		await _walk()
		get_tree().quit()
		return
	var s := NightSky.new()
	add_child(s)
	s.setup(l, b.lamps, b.lamp_colors)
	s.set_quality(1)
	var cam := Camera3D.new()
	cam.far = 2600
	cam.fov = 70
	add_child(cam)
	cam.current = true
	var shots := _shots()
	var only: PackedStringArray = a[2].split(",") if a.size() > 2 else PackedStringArray()
	for k: String in shots:
		var hit := only.is_empty()
		for o in only:
			hit = hit or k.begins_with(o)
		if not hit:
			continue
		cam.position = shots[k][0]
		if CityLayout.district(cam.position) != "river":
			cam.position.y = maxf(cam.position.y, CityLayout.height(cam.position.x, cam.position.z) + 1.6)
		cam.look_at(shots[k][1])
		s._scan = 0.0
		for f in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/l_%s.png" % [a[1], k])
	get_tree().quit()


func _shots() -> Dictionary:
	var e := {}
	for r in CityLayout.edges:
		if r.bridge:
			e[r.name] = r
	var g := func(x: float, z: float, up: float) -> Vector3: return Vector3(x, CityLayout.height(x, z) + up, z)
	var p := func(k: int, x: Vector3, y: Vector3) -> Array: return [CityLayout.place_xf(k) * x, CityLayout.place_xf(k) * y]
	var drive := func(r: CityLayout.RoadEdge, s: float) -> Array: return [r.point(s, 2.6) + Vector3(0, 1.6, 0), r.point(s + 25, 1.0) + Vector3(0, 4.5, 0)]
	var st := func(k: int, x: Vector3, y: Vector3) -> Array:
		var q: Dictionary = CityLayout.stations[k]
		var xf := Transform3D(Basis(Vector3.UP, atan2(-q.dir.z, q.dir.x)), q.pos)
		return [xf * x, xf * y]
	var out := {
		"regret_side": [Vector3(66, 9.5, -385), Vector3(118, 20, -437)], "regret_drive": drive.call(e["Regret Bridge"], 4.0), "regret_walk": [e["Regret Bridge"].point(50, 8.0) + Vector3(0, 1.8, 0), e["Regret Bridge"].point(95, 8.0) + Vector3(0, 5, 0)],
		"old_side": [Vector3(100, 9.5, 5), Vector3(122, 20, -62)], "old_drive": drive.call(e["Old Bridge"], 6.0), "old_walk": [e["Old Bridge"].point(30, 8.0) + Vector3(0, 1.8, 0), e["Old Bridge"].point(60, 7.5) + Vector3(0, 6, 0)],
		"south_side": [Vector3(230, 12, 365), Vector3(172, 28, 306)], "south_drive": drive.call(e["South Crossing"], 8.0),
		"pier_gate": [Vector3(-219, 8.6, 606), Vector3(-225, 9, 640)], "pier_deck": [Vector3(-222, 8.4, 690), Vector3(-226, 11, 760)], "pier_head": [Vector3(-219, 9.0, 812), Vector3(-229, 16, 860)], "pier_shore": [Vector3(-343, 8, 690), Vector3(-225, 18, 830)],
		"arcade": [Vector3(-234, 8.2, 814), Vector3(-240, 9.2, 840)], "arcade_in": [Vector3(-240, 8.6, 829), Vector3(-244, 7.2, 845)], "wheel_top": [Vector3(-163, 60, 760), Vector3(-225, 25, 860)],
		"wheel_far": [Vector3(-60, 40, 480), Vector3(-213, 20, 830)], "kiosk": [g.call(-300, 621, 1.8), g.call(-300, 632, 2.0)],
		"light": [g.call(424, 650, 2.0), Vector3(452, 20, 688)], "light_far": [g.call(380, 560, 12.0), Vector3(452, 25, 688)],
		"view": [g.call(678, -325, 2.4), g.call(655, -314, 2.0)], "view2": [g.call(662, -317, 1.9), Vector3(-100, 5, 100)], "mast": [g.call(690, -440, 2), Vector3(710, 85, -496)],
		"sign": [g.call(440, -200, 6), Vector3(556, 40, -298)], "sign_far": [Vector3(280, 45, -60), Vector3(556, 40, -298)],
		"castle": [g.call(-476, -254, 2.4), g.call(-500, -282, 6)], "castle_air": [Vector3(-460, 50, -240), Vector3(-502, 18, -284)], "clock": [Vector3(-128, 12.5, -18), Vector3(-150, 27, -42)], "clock_air": [Vector3(-100, 34, 10), Vector3(-150, 20, -42)],
		"church": p.call(5, Vector3(14, 3.0, 34), Vector3(0, 13, 8)), "church_side": p.call(5, Vector3(-20, 5, 2), Vector3(0, 6, -4)),
		"docks": [Vector3(-845, 10, -430), Vector3(-900, 14, -480)], "docks_air": [Vector3(-960, 60, -330), Vector3(-900, 10, -470)], "ship": [Vector3(-893, 5.8, -455), Vector3(-930, 12, -495)],
		"power": [g.call(-668, -575, 2.0), Vector3(-700, 24, -628)], "gas": [g.call(-838, 420, 2.0), Vector3(-874, 14, 404)], "marina": [g.call(306, 612, 3.0), Vector3(272, 2, 640)], "marina_dock": [Vector3(280.5, 2.6, 660), Vector3(270, 2, 610)],
		"police": p.call(3, Vector3(9, 2.0, 21.5), Vector3(-5, 5, 8)), "hospital": p.call(4, Vector3(24, 2.2, 23.5), Vector3(-6, 9, 0)), "hospital_door": p.call(4, Vector3(4, 1.8, 26), Vector3(-6, 3.4, 8)),
		"club_out": p.call(0, Vector3(13, 2.0, 27), Vector3(-1, 7, 14)), "club_front": p.call(0, Vector3(0, 1.8, 30), Vector3(0, 6, 14)), "club_in": p.call(0, Vector3(6, 2.4, 13), Vector3(-1, 2.2, -10)), "club_bar": p.call(0, Vector3(-8, 1.8, 6), Vector3(-19, 1.8, -5)), "club_vip": p.call(0, Vector3(7, 2.0, 5), Vector3(19, 1.6, -7)), "club_exit": p.call(0, Vector3(-1, 1.8, -8), Vector3(1, 2.2, 14)),
		"pub_out": p.call(1, Vector3(9, 2.2, 26), Vector3(0, 5, 8)), "pub_garden": p.call(1, Vector3(20, 2.6, 15), Vector3(18, 0, -4)), "pub_in": p.call(1, Vector3(5, 1.8, 7.8), Vector3(-4, 1.5, -6)), "pub_fire": p.call(1, Vector3(1, 1.7, -2), Vector3(12, 1.4, 2.5)), "pub_left": p.call(1, Vector3(2, 1.7, 5), Vector3(-12, 1.3, -1)),
		"party_out": p.call(2, Vector3(8, 2.2, 25), Vector3(-1, 4, 8)), "party_in": p.call(2, Vector3(3.6, 1.8, 7), Vector3(-3.5, 1.3, -6)), "party_kitchen": p.call(2, Vector3(-2, 1.8, 1.5), Vector3(8, 1.2, -5)), "party_right": p.call(2, Vector3(-3, 1.8, 0), Vector3(9, 1.2, 5)), "party_back": p.call(2, Vector3(14, 6, -22), Vector3(-2, 1, -8)),
		"station": st.call(1, Vector3(-24, 2.9, 5.2), Vector3(20, 2.6, 5.4)), "station_out": st.call(1, Vector3(62, -5.6, 22), Vector3(30, 1.0, 4)), "station_foot": st.call(1, Vector3(54, -5.8, 7.5), Vector3(34, 0, 7.4)), "station_air": st.call(3, Vector3(60, 16, 46), Vector3(0, 0, 0)), "station_top": st.call(2, Vector3(24, 2.7, 5.5), Vector3(50, -6, 8.5)),
		"via_1": st.call(1, Vector3(110, -6, 20), Vector3(70, -3, 0)), "via_2": st.call(2, Vector3(-70, -6, 24), Vector3(-110, -3, 0)), "via_river": [Vector3(150, 9, 40), Vector3(190, 9, 72)], "via_end": [CityLayout.rail_at(24) + Vector3(0, 2.5, 0), CityLayout.rail_at(0) + Vector3(0, 1, 0)], "via_track": [CityLayout.rail_at(380) + Vector3(0, 2.5, 0), CityLayout.rail_at(430) + Vector3(0, 1, 0)],
		"city": [Vector3(-420, 120, 470), Vector3(-130, 10, 640)],
	}
	return out


# ---------------------------------------------------------------- walk test

func _walk() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	var jobs := []
	for q: Dictionary in CityLayout.stations:
		var xf := Transform3D(Basis(Vector3.UP, atan2(-q.dir.z, q.dir.x)), q.pos)
		for i in 2:
			var s := -1.0 if i == 0 else 1.0
			var en: float = q.ends[i]
			var foot := xf * Vector3(en * 52.5, 0, s * 7.35)
			jobs.append(["%s stairs %d up" % [q.name, i], [_on(foot), xf * Vector3(en * 48.5, 0, s * 7.35), xf * Vector3(en * 31, 1, s * 7.2), xf * Vector3(en * 5, 1, s * 5.2), xf * Vector3(-en * 30, 1, s * 5.2)], CityLayout.platform_y])
			jobs.append(["%s stairs %d down" % [q.name, i], [xf * Vector3(en * 20, 1.1, s * 5.2), xf * Vector3(en * 31, 1, s * 7.3), xf * Vector3(en * 48.5, 0, s * 7.35), foot], 0.0])
	for e in CityLayout.edges:
		if e.bridge:
			for o: float in [-7.9, 7.9, 0.0]:
				var pts := []
				for j in 14:
					pts.append(e.point(lerpf(1.0, e.length - 1.0, j / 13.0), o) + Vector3(0, 0.15, 0))
				jobs.append(["%s off %.1f" % [e.name, o], pts, 0.0])
	for v in 3:
		var xf := CityLayout.place_xf(v)
		var z := CityLayout.venue_size(v).z * 0.5
		jobs.append(["%s in" % CityLayout.places[v].name, [_on(xf * Vector3(0, 0, z + 5.0)), xf * Vector3(0, 0, z + 1), xf * Vector3(0, 0, z - 2), xf * Vector3(0, 0, 0)], xf.origin.y])
		jobs.append(["%s out" % CityLayout.places[v].name, [xf * Vector3(0, 0.1, 0), xf * Vector3(0, 0, z - 2), xf * Vector3(0, 0, z + 1), xf * Vector3(0, 0, z + 5.0)], 0.0])
	var py := Landmarks.pier_y()
	jobs.append(["pier", [_on(Vector3(-225, 0, 618)), Vector3(-225, py, 640), Vector3(-225, py, 815), Vector3(-240, py, 822), Vector3(-240, py, 834)], py])
	jobs.append(["wheel platform", [Vector3(-227, py + 0.1, 852), Vector3(-227, py, 865)], py + 0.9])
	jobs.append(["quay", [_on(Vector3(-862, 0, -505)), Transform3D(Basis(Vector3.UP, -1.9222), Vector3(-899, 4, -478)) * Vector3(8, 0, 2)], 4.0])
	jobs.append(["marina", [_on(Vector3(306, 0, 630)), Vector3(298, 0, 630), Vector3(280, 0, 630), Vector3(280.4, 0, 660)], 0.75])
	jobs.append(["viewpoint", [_on(Vector3(694, 0, -332)), Vector3(664.5, 0, -318.4)], CityLayout.height(664.5, -318.4)])
	jobs.append(["castle", [_on(Landmarks.site(-502, -284, 2.2) * Vector3(0, 0, 26)), Landmarks.site(-502, -284, 2.2) * Vector3(0, 0, 6)], CityLayout.height(-502, -284)])
	jobs.append(["clock tower", [_on(Vector3(-150, 0, -30)), Vector3(-150, 0, -42)], CityLayout.height(-150, -42) + 0.6])
	for v in [3, 4]:
		var xf := CityLayout.place_xf(v)
		jobs.append(["%s spawn" % CityLayout.places[v].name, [xf * Vector3(0, 0.2, CityLayout.places[v].d * 0.5 + 4), xf * Vector3(0, 0.2, CityLayout.places[v].d * 0.5 - 2)], xf.origin.y])
	var men := []
	for j: Array in jobs:
		var c := CharacterBody3D.new()
		c.collision_layer = 2
		c.collision_mask = 1
		c.floor_max_angle = deg_to_rad(50)
		c.floor_snap_length = 0.3
		var cs := CollisionShape3D.new()
		var cap := CapsuleShape3D.new()
		cap.radius = 0.32
		cap.height = 1.8
		cs.shape = cap
		cs.position.y = 0.9
		c.add_child(cs)
		add_child(c)
		c.global_position = (j[1][0] as Vector3) + Vector3(0, 0.3, 0)
		men.append({"c": c, "k": 1, "t": 0.0, "ok": false, "v": 0.0, "min": 1e9})
	var dt := 1.0 / 60.0
	for f in 60 * 45:
		await get_tree().physics_frame
		var busy := false
		for i in jobs.size():
			var q: Dictionary = men[i]
			var pts: Array = jobs[i][1]
			if q.k >= pts.size():
				continue
			busy = true
			var c: CharacterBody3D = q.c
			var d: Vector3 = pts[q.k] - c.global_position
			d.y = 0
			if d.length() < 0.35:
				q.k += 1
				q.t = 0.0
				if q.k == pts.size():
					q.ok = jobs[i][2] == 0.0 or absf(c.global_position.y - jobs[i][2]) < 0.35
				continue
			q.t += dt
			if q.t > 30.0:
				q.k = 99
				continue
			var v := d.normalized() * 6.0
			q.v = 0.0 if c.is_on_floor() else q.v - 15.0 * dt
			c.velocity = Vector3(v.x, q.v, v.z)
			c.move_and_slide()
		if not busy:
			break
	var bad := 0
	for i in jobs.size():
		var q: Dictionary = men[i]
		if not q.ok:
			bad += 1
			print("FAIL ", jobs[i][0], " at ", (q.c as Node3D).global_position, " step ", q.k, " want y ", jobs[i][2])
	print("walk: ", jobs.size() - bad, " of ", jobs.size(), " ok")


func _on(p: Vector3) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(Vector3(p.x, 13.8 if absf(p.y) < 0.01 or p.y > 14.0 else p.y + 1.0, p.z), Vector3(p.x, -5, p.z), 1)
	if CityLayout.height(p.x, p.z) > 11.0:
		q.from.y = CityLayout.height(p.x, p.z) + 2.0
	var h := get_world_3d().direct_space_state.intersect_ray(q)
	return h.position if h else Vector3(p.x, CityLayout.height(p.x, p.z), p.z)
