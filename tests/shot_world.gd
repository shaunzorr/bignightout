extends Node3D
## Dev tool: renders the city from fixed cameras.
## godot --path . res://tests/shot_world.tscn -- seed out_dir [names,comma] [quality]
func street(edge_name: String, f: float, off: float, up := 1.75, back := false, k := 0) -> Array:
	var n := 0
	for e in CityLayout.edges:
		if e.name == edge_name and e.length > 60:
			if n == k:
				var s := e.length * f
				var p := e.point(s, off) + Vector3(0, up, 0)
				var d := e.dir(s) * (-1.0 if back else 1.0)
				return [p, p + d * 10.0 + Vector3(0, e.at(s + (-10.0 if back else 10.0)).y - e.at(s).y + 0.35, 0)]
			n += 1
	return [Vector3(0, 80, 0), Vector3(50, 0, 0)]


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[1] if a.size() > 1 else "user://"
	var only: String = a[2] if a.size() > 2 else ""
	var l := CityLayout.new(int(a[0]) if a.size() > 0 else 1)
	var t := Time.get_ticks_msec()
	var b := CityBuilder.new()
	add_child(b)
	b.build(l)
	print("build ms ", Time.get_ticks_msec() - t, " lamps ", b.lamps.size(), " nodes ", b.get_child_count())
	var s := NightSky.new()
	add_child(s)
	s.setup(l, b.lamps, b.lamp_colors)
	s.set_quality(int(a[3]) if a.size() > 3 else 1)
	Mats.update_signals(2.0)
	var cam := Camera3D.new()
	cam.far = 2600
	cam.fov = 70
	add_child(cam)
	cam.current = true
	var h: Dictionary = l.homes[0]
	var v := func(k: int, p: Vector3, q: Vector3) -> Array: return [CityLayout.place_xf(k) * p, CityLayout.place_xf(k) * q]
	var shots := {
		"aerial": [Vector3(-260, 260, 760), Vector3(80, 0, -100)], "aerial2": [Vector3(300, 130, 330), Vector3(-200, 10, -60)], "aerial3": [Vector3(1000, 160, 520), Vector3(500, 0, -200)],
		"high": street("High Street", 0.3, 6.5), "market": street("Market Street", 0.5, -2.0), "regent": street("Regent Street", 0.4, 6.8), "prom": street("Marine Parade", 0.4, 6.6, 1.75, false, 2),
		"prom2": street("Marine Parade", 0.6, -6.6, 2.2, true, 5), "castle": street("Castle Street", 0.4, 1.0), "tanner": street("Tanner Street", 0.4, 5.5), "larch": street("Larch Drive", 0.4, 5.5), "acacia": street("Acacia Avenue", 0.5, -2.0),
		"beacon": street("Beacon Road", 0.5, 0.0, 2.0), "quay": street("Quayside", 0.4, 6.0, 1.8, false, 2), "wharf": street("Wharf Street", 0.4, 5.0), "docks": street("Dock Road", 0.5, 3.0, 2.0, false, 3),
		"circus": [Vector3(-128, 11.6, 14), Vector3(-160, 9, -50)], "home": [h.door + h.dir * 9 + Vector3(2, 1.7, 0), h.pos + Vector3(0, 2.6, 0)], "view": [Vector3(690, 52, -330), Vector3(-100, 5, 0)],
		"bridge1": [Vector3(62, 10, -380), Vector3(110, 14, -436)], "bridge2": [Vector3(75, 9, -10), Vector3(125, 10, -62)], "bridge3": [Vector3(130, 9, 360), Vector3(180, 12, 305)], "station": [Vector3(-262, 17.2, 108), Vector3(-200, 16, 98)],
		"pier": [Vector3(-160, 9, 640), Vector3(-225, 12, 840)], "castle2": [Vector3(-440, 26, -330), Vector3(-502, 24, -284)], "dockship": [Vector3(-850, 9, -420), Vector3(-920, 12, -490)], "light": [Vector3(400, 8, 650), Vector3(452, 18, 688)],
		"church": v.call(5, Vector3(10, 3, 30), Vector3(0, 9, 0)), "hosp": v.call(4, Vector3(16, 2.5, 27), Vector3(0, 6, 0)), "police": v.call(3, Vector3(12, 2.5, 25), Vector3(0, 5, 0)), "pubin": v.call(1, Vector3(8, 1.8, 7), Vector3(-3, 1.2, -6)), "partyin": v.call(2, Vector3(7, 1.8, 7), Vector3(-4, 1, -5)),
		"club": v.call(0, Vector3(9, 2, 30), Vector3(0, 4, 12)), "pub": v.call(1, Vector3(8, 2, 22), Vector3(0, 3, 8)), "party": v.call(2, Vector3(7, 2, 22), Vector3(0, 2, 6)), "clubin": v.call(0, Vector3(5, 2.4, 12), Vector3(-1, 1.5, -10)), "park": [Vector3(-285, 10, 250), Vector3(-240, 9, 200)],
	}
	for k: String in shots:
		if only != "" and not k in only.split(","):
			continue
		cam.position = shots[k][0]
		cam.position.y = maxf(cam.position.y, CityLayout.height(cam.position.x, cam.position.z) + 1.5)
		cam.look_at(shots[k][1])
		s._scan = 0.0
		for f in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		print("%s draws %d tris %d" % [k, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
		get_viewport().get_texture().get_image().save_png("%s/w_%s.png" % [out, k])
	get_tree().quit()
