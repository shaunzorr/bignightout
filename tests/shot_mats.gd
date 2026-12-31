extends Node3D
## Renders material test views: godot --path . res://tests/shot_mats.tscn -- <view> <out.png> [wet] [night]
## Views: street, shops, sheet, far, far2, terrain, foliage, water, ground, houses, seafront

var bin := MeshBin.new()
var cam := Camera3D.new()


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var view: String = a[0] if a.size() > 0 else "street"
	var out: String = a[1] if a.size() > 1 else "user://shot.png"
	RenderingServer.global_shader_parameter_set("wet", float(a[2]) if a.size() > 2 else 0.35)
	RenderingServer.global_shader_parameter_set("night", float(a[3]) if a.size() > 3 else 1.0)
	Mats.setup()
	_env()
	add_child(cam)
	cam.fov = 65
	call("_v_" + view)
	bin.instance(self)
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out)
	print("saved ", out)
	get_tree().quit()


func _env() -> void:
	var e := Environment.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://shaders/night_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sm
	e.background_mode = Environment.BG_SKY
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.32, 0.36, 0.55)
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = 1.25
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_bloom = 0.04
	e.glow_hdr_threshold = 1.0
	e.ssao_enabled = true
	e.ssao_intensity = 1.6
	e.ssr_enabled = true
	e.ssr_max_steps = 48
	e.fog_enabled = true
	e.fog_light_color = Color(0.1, 0.075, 0.085)
	e.fog_density = 0.0016
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.12
	e.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = e
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation = Vector3(-0.75, -2.45, 0)
	moon.light_color = Color(0.55, 0.66, 1.0)
	moon.light_energy = 0.4
	add_child(moon)


func _lamp(p: Vector3, col := Color(1.0, 0.68, 0.36), energy := 5.0, reach := 13.0) -> void:
	var o := OmniLight3D.new()
	o.position = p; o.light_color = col; o.light_energy = energy; o.omni_range = reach
	o.shadow_enabled = false
	add_child(o)


func _street_lamp(p: Vector3) -> void:
	bin.cylinder(Mats.metal, p, 0.09, 0.05, 6.5, Color(0.2, 0.2, 0.22))
	bin.abox(Mats.glow_hot, p + Vector3(0, 6.5, 0), Vector3(0.5, 0.1, 0.25), Color(1.0, 0.62, 0.3), Vector2.ZERO, true)
	_lamp(p + Vector3(0, 6.1, 0), Color(1.0, 0.68, 0.36), 7.0, 17.0)


## Wall that faces +Z (dir = 1) or -Z, from x0 to x0 + n bays.
func _wall(style: int, x: float, z: float, y: float, bays: int, floors: int, seed_: int, dir := 1.0, tint := Color.WHITE, ground := 0) -> float:
	var d := Mats.facade_info(style)
	var w: float = d.bay * bays
	var a := Vector3(x, y, z); var b := Vector3(x + w, y, z)
	if dir < 0: var t := a; a = b; b = t
	var h := Vector3(0, d.floor * (floors - ground), 0)
	bin.quad(Mats.m("facade"), a, a + h, b + h, b, tint, Vector2(0, ground), Vector2(bays, floors), Vector2(seed_, style))
	return w


func _shops(x: float, z: float, n: int, seed_: int, dir := 1.0) -> void:
	var a := Vector3(x, 0.1, z); var b := Vector3(x + n * 6.0, 0.1, z)
	if dir < 0: var t := a; a = b; b = t
	var h := Vector3(0, 3.8, 0)
	bin.quad(Mats.m("shop"), a, a + h, b + h, b, Color.WHITE, Vector2.ZERO, Vector2(n, 1), Vector2(seed_, 0))
	bin.abox(Mats.m("stone"), (a + b) * 0.5 + Vector3(0, 3.85, 0.1 * dir), Vector3(n * 6.0, 0.2, 0.4), Color(0.85, 0.83, 0.78), Vector2.ZERO, true)


func _road(x0: float, x1: float, hw: float, cls: int) -> void:      # along X, centre z = 0
	bin.quad(Mats.m("road"), Vector3(x0, 0, hw), Vector3(x0, 0, -hw), Vector3(x1, 0, -hw), Vector3(x1, 0, hw), Color.WHITE, Vector2.ZERO, Vector2.ONE, Vector2(hw, cls))
	var b: MeshBin.Bucket = bin.buckets[Mats.m("road")]
	var k := b.uv.size() - 4
	b.uv[k] = Vector2(-hw, x0); b.uv[k + 1] = Vector2(hw, x0); b.uv[k + 2] = Vector2(hw, x1); b.uv[k + 3] = Vector2(-hw, x1)


func _pave(x0: float, x1: float, z0: float, z1: float, mat := "paving") -> void:
	bin.floor_rect(Mats.m(mat), x0, z0, x1, z1, 0.1)
	for z in [z0, z1]:
		bin.abox(Mats.m("concrete"), Vector3((x0 + x1) * 0.5, 0.05, z), Vector3(x1 - x0, 0.115, 0.14), Color(1.25, 1.22, 1.15))


func _v_street() -> void:
	_road(-60, 60, 4.6, 0)
	_pave(-60, 60, -7.8, -4.6)
	_pave(-60, 60, 4.6, 7.8)
	var x := -48.0
	var styles := [1, 0, 2, 5, 11, 1, 10, 4]
	for i in 8:
		var bays := 4
		var w: float = Mats.facade_info(styles[i]).bay * bays
		bin.quad(Mats.m("shop"), Vector3(x, 0.1, -7.8), Vector3(x, 3.9, -7.8), Vector3(x + w, 3.9, -7.8), Vector3(x + w, 0.1, -7.8), Color.WHITE, Vector2.ZERO, Vector2(2, 1), Vector2(i * 37 + 5, 0))
		bin.abox(Mats.m("stone"), Vector3(x + w * 0.5, 3.95, -7.7), Vector3(w, 0.2, 0.4), Color(0.85, 0.83, 0.78), Vector2.ZERO, true)
		_wall(styles[i], x, -7.8, 4.0, bays, 4, i * 53 + 7, 1.0, Color.WHITE, 1)
		x += w
	x = -48.0
	for i in 8:
		x += _wall([12, 2, 9, 0, 3, 5, 1, 15][i], x, 7.8, 0.1, 4, 3, i * 31 + 3, -1.0)
	for k in range(-3, 4):
		_street_lamp(Vector3(k * 16.0, 0.1, -5.0 if k % 2 == 0 else 5.0))
	_lamp(Vector3(-6, 3, -5.6), Color(1.0, 0.1, 0.5), 3.0, 8.0)
	_lamp(Vector3(9, 3, -5.6), Color(0.1, 0.7, 1.0), 3.0, 8.0)
	bin.floor_rect(Mats.m("zebra"), 12, -4.4, 15, 4.4, 0.014)
	var b: MeshBin.Bucket = bin.buckets[Mats.m("zebra")]
	for k in 4: b.uv[k] = Vector2(b.v[k].z, b.v[k].x)
	cam.position = Vector3(-17, 1.8, 3.4)
	cam.look_at(Vector3(6, 2.4, -7.0))


func _v_shops() -> void:
	_pave(-60, 60, -12, 0)
	_road(-60, 60, 5, 0)
	_shops(-24, -4.0, 8, 3)
	for i in 4: _wall([1, 2, 5, 0][i], -24 + i * 11.2, -4.0, 3.9, 4, 3, i * 9 + 4, 1.0, Color.WHITE, 1)
	for k in 3: _street_lamp(Vector3(-12 + k * 12, 0.1, -0.6))
	cam.position = Vector3(-6, 1.8, 4.5)
	cam.look_at(Vector3(-3.0, 2.6, -4))


func _v_houses() -> void:
	_road(-60, 60, 3.4, 0)
	_pave(-60, 60, -5.2, -3.4)
	bin.floor_rect(Mats.m("grass_flat"), -60, -30, 60, -5.2, 0.12)
	for i in 5:
		var x := -26.0 + i * 11.0
		var st: int = [12, 13, 12, 15, 13][i]
		var bays := 3
		var w := _wall(st, x, -10, 0.1, bays, 2, i * 7 + 5)
		var d := Mats.facade_info(st)
		var y: float = d.floor * 2 + 0.1
		bin.gable(Mats.m("roof_tile" if i % 2 == 0 else "roof_slate"), Mats.m("brick_red"), Transform3D(Basis.IDENTITY, Vector3(x + w * 0.5, y, -14)), w, 8, 3.2, 0.4, Color.WHITE, Color.WHITE)
		bin.quad(Mats.m("brick_red"), Vector3(x + w, 0.1, -10), Vector3(x + w, y, -10), Vector3(x + w, y, -18), Vector3(x + w, 0.1, -18), Color.WHITE, Vector2.ZERO, Vector2(8, y))
		bin.abox(Mats.m("hedge"), Vector3(x + 3, 0.6, -5.6), Vector3(5.5, 1.0, 0.6))
		bin.abox(Mats.m("wood"), Vector3(x + w + 0.7, 0.9, -10.5), Vector3(1.4, 1.7, 0.05))
	for k in 4: _street_lamp(Vector3(-22 + k * 14, 0.1, -3.7))
	cam.position = Vector3(-14, 2.2, 3)
	cam.look_at(Vector3(-4, 2.6, -10))


func _v_seafront() -> void:
	_road(-80, 80, 6.6, 1)
	_pave(-80, 80, -11, -6.6)
	var x := -50.0
	for i in 7:
		x += _wall([4, 5, 4, 4, 5, 4, 5][i], x, -11, 0.1, 4, 5, i * 13 + 2, 1.0, [Color(1, .82, .86), Color(1.05, .95, .8), Color(.8, 1, .95), Color(1, .96, .78), Color(.85, .95, 1), Color(.82, .9, 1.05), Color.WHITE][i])
	for k in range(-3, 4): _street_lamp(Vector3(k * 16.0, 0.1, -7))
	cam.position = Vector3(-22, 1.9, 5)
	cam.look_at(Vector3(6, 5.5, -11))


func _v_far() -> void:
	bin.floor_rect(Mats.m("asphalt"), -300, -300, 300, 100, 0)
	var x := -110.0
	for i in 16:
		x += _wall([6, 1, 8, 7, 11, 0, 10, 4, 3, 9, 6, 2, 5, 7, 8, 11][i], x, -160 - (i % 3) * 20, 0, 5, [18, 5, 20, 12, 14, 5, 7, 6, 11, 6, 22, 5, 5, 9, 16, 10][i], i * 17 + 3)
	cam.fov = 60
	cam.position = Vector3(0, 22, 20)
	cam.look_at(Vector3(0, 26, -160))


func _v_far2() -> void:      # grazing angle
	bin.floor_rect(Mats.m("asphalt"), -300, -300, 300, 100, 0)
	var x := -20.0
	for i in 10: x += _wall([6, 1, 8, 7, 11, 0, 10, 4, 3, 9][i], x, -8, 0, 6, [14, 4, 16, 10, 12, 4, 6, 5, 9, 5][i], i * 17 + 3)
	for k in 8: _street_lamp(Vector3(-10 + k * 18, 0, -5))
	cam.position = Vector3(-18, 5, 8)
	cam.look_at(Vector3(40, 12, -10))


func _v_sheet() -> void:
	var names := ["brick_red", "brick_yellow", "brick_dark", "stone", "render", "corrugated", "wood", "roof_tile", "roof_slate", "roof_flat", "concrete_wall", "bark", "hedge"]
	for i in names.size():
		var p := Vector3((i % 7) * 3.2 - 9.6, 1.5 + (i / 7) * 3.2, 0)
		bin.quad(Mats.m(names[i]), p + Vector3(-1.5, -1.5, 0), p + Vector3(-1.5, 1.5, 0), p + Vector3(1.5, 1.5, 0), p + Vector3(1.5, -1.5, 0), Color.WHITE, Vector2.ZERO, Vector2(3, 3))
	_lamp(Vector3(-5, 7.5, 3.0), Color(1.0, 0.68, 0.36), 6, 14); _lamp(Vector3(6, 7.0, 3.0), Color(1.0, 0.75, 0.5), 6, 14)
	_lamp(Vector3(0, 1.0, 2.0), Color(0.2, 0.6, 1.0), 2, 6)
	cam.position = Vector3(0, 3.2, 9.5)


func _v_ground() -> void:
	var names := ["asphalt", "paving", "setts", "concrete", "dirt", "sand", "gravel", "grass_flat"]
	for i in 8:
		var x := (i % 4) * 7.0 - 14.0
		var z := -8.0 if i < 4 else 0.0
		bin.floor_rect(Mats.m(names[i]), x, z - 7.8, x + 6.8, z, 0)
	for k in 6: _lamp(Vector3(-10 + (k % 3) * 10, 4.0, -12 + (k / 3) * 8), [Color(1.0, 0.68, 0.36), Color(1.0, 0.68, 0.36), Color(1, 0.2, 0.5), Color(1.0, 0.68, 0.36), Color(0.2, 0.7, 1), Color(1.0, 0.68, 0.36)][k], 5, 11)
	cam.position = Vector3(0, 3.0, 2.5)
	cam.look_at(Vector3(0, 0, -5))


func _v_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var f := func(x: float, z: float) -> float:
		return 14.0 * exp(-(pow(x - 8, 2) + pow(z + 30, 2)) / 260.0) + 1.2 * sin(x * 0.13) * cos(z * 0.11) + (6.0 * smoothstep(-34, -37, z) if x < -8 else 0.0)
	for zi in range(-60, 20):
		for xi in range(-50, 50):
			for q: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var x := float(xi + q.x); var z := float(zi + q.y)
				st.set_color(Color(smoothstep(-14, -22, x) * smoothstep(-10, 5, z), smoothstep(2.5, 1.0, absf(x - 4 - 3 * sin(z * 0.15))), 0))
				st.set_normal(Vector3(f.call(x - 0.5, z) - f.call(x + 0.5, z), 1.0, f.call(x, z - 0.5) - f.call(x, z + 0.5)).normalized())
				st.add_vertex(Vector3(x, f.call(x, z), z))
	st.set_material(Mats.m("terrain"))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	add_child(mi)
	for p: Vector3 in [Vector3(2, 5, 6), Vector3(-14, 6, 2), Vector3(16, 8, -8), Vector3(-6, 7, -18), Vector3(-20, 8, -30), Vector3(8, 18, -20)]: _lamp(p, Color(1.0, 0.72, 0.42), 7, 20)
	cam.position = Vector3(-2, 5, 17)
	cam.look_at(Vector3(0, 3.5, -20))


func _v_foliage() -> void:
	bin.floor_rect(Mats.m("grass_flat"), -30, -30, 30, 10, 0)
	var r := RandomNumberGenerator.new()
	for t in 3:
		var n: String = ["leaves", "pine", "palm"][t]
		var c := Vector3(-6 + t * 6, 4.2, -4)
		bin.cylinder(Mats.m("bark"), c - Vector3(0, 4.2, 0), 0.28, 0.16, 4.5)
		for k in 60:
			var a := r.randf() * TAU
			var e := r.randf_range(-0.5, 1.2)
			var d := Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e))
			var u := d
			var s := u.cross(Vector3.UP).normalized() * 0.8
			var p := c + d * (0.2 if t == 2 else r.randf_range(0.4, 1.3))
			bin.quad(Mats.m(n), p - s, p - s + u * 1.6, p + s + u * 1.6, p + s, Color.WHITE * r.randf_range(0.6, 1.0), Vector2(0, 1), Vector2(1, 0), Vector2(0.6, 0))
	bin.abox(Mats.m("hedge"), Vector3(0, 0.6, -1), Vector3(14, 1.2, 0.8))
	_lamp(Vector3(-4, 5.5, 0), Color(1.0, 0.68, 0.36), 7, 14); _lamp(Vector3(6, 4, -8), Color(1.0, 0.6, 0.3), 7, 14); _lamp(Vector3(4, 5, 0), Color(1, 0.8, 0.6), 4, 12)
	cam.position = Vector3(0, 2.0, 7)
	cam.look_at(Vector3(0, 3.4, -4))


func _v_water() -> void:
	bin.floor_rect(Mats.m("water"), -400, -600, 400, 2, 0, Color(0, 0, 0))
	bin.quad(Mats.m("water"), Vector3(-60, 0.01, 6), Vector3(-60, 0.01, -2), Vector3(60, 0.01, -2), Vector3(60, 0.01, 6), Color(1, 0, 0))
	var x := -110.0
	for i in 12: x += _wall([6, 1, 8, 7, 11, 0, 10, 4, 3, 9, 6, 2][i], x, -220, 2, 6, [18, 5, 20, 12, 14, 5, 7, 6, 11, 6, 22, 5][i], i * 17 + 3)
	bin.floor_rect(Mats.m("sand"), -60, 4, 60, 20, 0.05)
	for k in 3: _lamp(Vector3(-12 + k * 12, 5, 6), Color(1.0, 0.68, 0.36), 6, 14)
	cam.position = Vector3(0, 3, 11)
	cam.look_at(Vector3(0, 2, -60))
