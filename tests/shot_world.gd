extends Node3D
## Dev tool: renders the city from fixed cameras. godot --path . res://tests/shot_world.tscn -- seed out_dir
func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var sd := int(a[0]) if a.size() > 0 else 1
	var out: String = a[1] if a.size() > 1 else "user://"
	var only: String = a[2] if a.size() > 2 else ""
	var l := CityLayout.new(sd)
	var t := Time.get_ticks_msec()
	var b := CityBuilder.new()
	add_child(b)
	b.build(l)
	print("build ms ", Time.get_ticks_msec() - t, " shapes ", b.body.get_child_count(), " lamps ", b.lamps.size(), " trees ", b.trees.size(), " stops ", l.bus_stops.size(), " park ", l.parking.size())
	var s := NightSky.new()
	add_child(s)
	s.setup(l, b.lamps)
	s.set_quality(1)
	Mats.update_signals(2.0)
	var cam := Camera3D.new()
	cam.far = 1600
	cam.fov = 70
	add_child(cam)
	cam.current = true
	var v0 := CityLayout.venue_centre(0); var v1 := CityLayout.venue_centre(1); var v2 := CityLayout.venue_centre(2)
	var h: Dictionary = l.homes[0]
	var shots := {
		"aerial": [Vector3(-420, 190, 420), Vector3(100, 0, -60)],
		"street": [Vector3(-105, 1.8, -67), Vector3(-20, 4, -75)],
		"midtown": [Vector3(100, 1.8, -177), Vector3(180, 3, -183)],
		"club_out": [v0 + Vector3(6, 1.8, 30), v0 + Vector3(0, 4, 12)],
		"club_in": [v0 + Vector3(5, 2.4, 12), v0 + Vector3(-1, 1.5, -10)],
		"pub_in": [v1 + Vector3(8, 1.8, 7), v1 + Vector3(-3, 1.2, -6)],
		"party_in": [v2 + Vector3(7, 1.8, 7), v2 + Vector3(-4, 1, -5)],
		"suburb": [Vector3(840, 2.0, -178), Vector3(900, 3, -196)],
		"home": [h.pos + h.dir * 11 + Vector3(3, 1.9, 0), h.pos + Vector3(0, 2, 0)],
		"station": [Vector3(-125, 10.2, 46), Vector3(-80, 9.5, 38)],
		"under": [Vector3(-60, 1.8, 47), Vector3(-130, 7, 40)],
		"bridge": [Vector3(262, 3.0, -396), Vector3(340, 4, -402)],
		"river": [Vector3(283, 2.4, 100), Vector3(330, 2, 40)],
		"estate": [Vector3(-392, 1.8, 505), Vector3(-420, 5, 440)],
	}
	for k: String in shots:
		if only != "" and not k in only.split(","):
			continue
		cam.position = shots[k][0]
		cam.look_at(shots[k][1])
		s._scan = 0.0
		for f in 5:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/w_%s.png" % [out, k])
	get_tree().quit()
