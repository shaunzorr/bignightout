extends Node3D
## Dev tool: contact sheets of Props at night.
## godot --path . --resolution 400x360 res://tests/shot_props.tscn -- out_dir sheet [names...]
## sheet = list (names and triangle counts), trees (5, 20, 60 m), back (view from behind), big* (large cells), eye* (from eye height) or any title for a sheet of the given names.
var W := 400
var H := 360
var cam: Camera3D
var label: Label
var lamp: SpotLight3D


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var out: String = a[0] if a.size() > 0 else "user://"
	var sheet: String = a[1] if a.size() > 1 else "list"
	var want := a.slice(2)
	if want.is_empty():
		want = Props.names()
	if sheet.begins_with("big") or sheet.begins_with("eye"):
		W = 800; H = 700
	if sheet == "list":
		_list()
		get_tree().quit()
		return
	get_window().size = Vector2i(W, H)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	_stage()
	var imgs: Array[Image] = []
	if sheet == "trees":
		for n: String in (want if a.size() > 2 else PackedStringArray(["tree_plane", "tree_oak", "tree_birch", "tree_pine", "tree_palm", "tree_small"])):
			for d: float in [5.0, 20.0, 60.0]:
				var h := Props.mesh(n).get_aabb().end.y
				var fov := 75.0 if d < 10.0 else rad_to_deg(2.0 * atan(maxf(h, 7.0) * 0.62 / d))
				imgs.append(await _shot(n, Vector3(d * 0.35, 1.7, d * 0.94), Vector3(0, minf(h * 0.5, 4.0), 0), fov, "%s %d m, %d tris" % [n, d, _tris(Props.mesh(n))]))
		_save(imgs, 3, "%s/%s.png" % [out, sheet])
	else:
		var yaw := PI if sheet.begins_with("back") else 0.0
		for n: String in want:
			var box := Props.mesh(n).get_aabb()
			var c := box.get_center()
			var r := maxf(box.size.length() * 0.5, 0.25)
			var dir := Vector3(0.55, 0.32, 1.0).rotated(Vector3.UP, yaw).normalized()
			if sheet.begins_with("eye"):      # from eye height, in front
				imgs.append(await _shot(n, Vector3(box.size.x * 0.25, 1.65, box.end.z + maxf(box.size.x, 1.5) * 0.85), Vector3(0, 1.5, 0), 65.0, n))
				continue
			imgs.append(await _shot(n, c + dir * r / sin(deg_to_rad(20.0)) * 1.02, c, 40.0, "%s  %d" % [n, _tris(Props.mesh(n))]))
		_save(imgs, 2 if W > 400 else 5, "%s/%s.png" % [out, sheet])
	get_tree().quit()


func _tris(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		n += (m as ArrayMesh).surface_get_array_index_len(s) / 3
	return n


func _list() -> void:
	for n in Props.names():
		var t := Time.get_ticks_usec()
		var m := Props.mesh(n)
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		var bb := m.get_aabb()
		print("%-18s tris %5d surf %d  %.1f ms  y %.2f..%.2f size %.2f %.2f %.2f  shapes %d%s" % [n, _tris(m), m.get_surface_count(), ms, bb.position.y, bb.end.y, bb.size.x, bb.size.y, bb.size.z,
			Props.shapes(n).size(), "  <-- SURFACES" if m.get_surface_count() > 4 or m.get_surface_count() < 1 else ""])


func _stage() -> void:
	cam = Camera3D.new(); label = Label.new(); lamp = SpotLight3D.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.04, 0.09)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.36, 0.55)
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.25
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation = Vector3(-0.75, -2.45, 0)
	moon.light_color = Color(0.55, 0.66, 1.0)
	moon.light_energy = 0.4
	add_child(moon)
	lamp.light_color = Color(1.0, 0.72, 0.42)
	lamp.shadow_enabled = true
	lamp.spot_angle = 60.0
	lamp.spot_attenuation = 0.5
	add_child(lamp)
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(300, 300)
	var mi := MeshInstance3D.new()
	mi.mesh = floor_mesh
	Mats.setup()
	mi.material_override = Mats.m("paving")
	mi.position.y = -0.005
	add_child(mi)
	add_child(cam)
	cam.current = true
	cam.near = 0.02
	cam.far = 400
	label.position = Vector2(6, H - 28)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	add_child(label)
	get_viewport().msaa_3d = Viewport.MSAA_4X


func _shot(n: String, eye: Vector3, target: Vector3, fov: float, text: String) -> Image:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Props.mesh(n)
	mm.instance_count = 1
	mm.set_instance_transform(0, Transform3D.IDENTITY)
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	add_child(mi)
	cam.fov = fov
	cam.look_at_from_position(eye, target)
	var bb := mm.mesh.get_aabb()
	var r := maxf(bb.size.length(), 1.2)
	var side := (eye - target).normalized()
	lamp.position = bb.get_center() + Vector3(side.z * -0.8, 1.1, side.x * 0.8) * r + side * r * 0.95
	lamp.look_at(bb.get_center())
	lamp.spot_range = r * 4.0
	lamp.light_energy = 3.2
	label.text = text
	for f in 2:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGB8)
	mi.queue_free()
	await get_tree().process_frame
	return img


func _save(imgs: Array[Image], cols: int, path: String) -> void:
	var w := imgs[0].get_width()
	var h := imgs[0].get_height()
	var o := Image.create(w * mini(cols, imgs.size()), h * ceili(imgs.size() / float(cols)), false, Image.FORMAT_RGB8)
	for k in imgs.size():
		o.blit_rect(imgs[k], Rect2i(0, 0, w, h), Vector2i(k % cols * w, k / cols * h))
	o.save_png(path)
	print("saved ", path)
