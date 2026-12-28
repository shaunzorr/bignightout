class_name CityBuilder
extends Node3D
## Builds meshes and collision for the whole map from CityLayout.

const RH := CityLayout.ROAD_HALF
const EDGE := CityLayout.EDGE
const KERB := CityLayout.KERB
const BRICKS: Array[Color] = [Color(0.42, 0.22, 0.16), Color(0.5, 0.36, 0.26), Color(0.34, 0.2, 0.17), Color(0.55, 0.5, 0.42), Color(0.38, 0.36, 0.36), Color(0.48, 0.3, 0.22)]
const TOWERS: Array[Color] = [Color(0.16, 0.18, 0.22), Color(0.25, 0.25, 0.27), Color(0.2, 0.22, 0.2), Color(0.3, 0.27, 0.24), Color(0.12, 0.14, 0.19)]
const NEON: Array[Color] = [Color(1, 0.12, 0.45), Color(0.1, 0.8, 1), Color(1, 0.55, 0.1), Color(0.35, 1, 0.35), Color(0.7, 0.25, 1)]
const SHOP_NAMES := ["CHICKEN LAND", "VAPE NATION", "BET MATES", "POUND PALACE", "TAN & DELIVER", "CODFATHER", "KEBABYLON", "PAWN STARS", "CURL UP & DYE", "SOFA SO GOOD", "THAI TANIC", "LORD OF THE FRIES", "WOK THIS WAY", "NAILS 4 U", "CASH IN HAND", "JUST JUNK IT", "FLOOR FILLERS", "BREW'D AWAKENING"]
const BILLBOARDS := ["DRINK RESPONSIBLY\n(LOL)", "LOST YOUR KEYS?\nTOUGH LUCK", "NIGHT BUS N7\nMOSTLY ON TIME", "HAVE YOU TEXTED\nYOUR EX TONIGHT?", "BIG DAVE'S KEBABS\nMEAT*  *PROBABLY", "PC PLOD SAYS:\nGO HOME"]

var layout: CityLayout
var body: StaticBody3D
var lamps: Array[Vector3] = []
var trees: Array[Transform3D] = []
var rng := RandomNumberGenerator.new()
var bin: MeshBin          # architecture of the current cell
var prop: MeshBin         # small props of the current cell
var home_doors: Dictionary = {}


func build(l: CityLayout) -> void:
	layout = l
	Mats.setup()
	rng.seed = l.seed_value * 7919 + 13
	body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	_ground()
	_roads()
	for i in CityLayout.XS.size() - 1:
		for j in CityLayout.ZS.size() - 1:
			if i != CityLayout.RIVER_COL:
				_cell(i, j)
	_river()
	_railway()
	_signals()
	_street_furniture()
	_shops()
	_outskirts()
	_lamp_meshes()
	_tree_meshes()
	add_child(body)   # Last: each shape added to a live body rebuilds the whole body.


func collide(xf: Transform3D, size: Vector3) -> void:
	var s := BoxShape3D.new()
	s.size = size
	var c := CollisionShape3D.new()
	c.shape = s
	c.transform = xf
	body.add_child(c)


func abox(centre: Vector3, size: Vector3) -> void:
	collide(Transform3D(Basis.IDENTITY, centre), size)


func label(text: String, pos: Vector3, yaw: float, size: float, col: Color, energy := 2.0, dist := 160.0, parent: Node3D = null) -> Label3D:
	var t := Label3D.new()
	t.text = text
	t.font_size = 96
	t.pixel_size = size / 96.0
	t.outline_size = 0
	t.modulate = Color(col.r * energy, col.g * energy, col.b * energy)
	t.position = pos
	t.rotation.y = yaw
	t.double_sided = false
	t.visibility_range_end = dist
	(parent if parent else self).add_child(t)
	return t


func omni(pos: Vector3, col: Color, energy: float, reach: float, dist := 90.0, parent: Node3D = null) -> OmniLight3D:
	var o := OmniLight3D.new()
	o.position = pos
	o.light_color = col
	o.light_energy = energy
	o.omni_range = reach
	o.distance_fade_enabled = true
	o.distance_fade_begin = dist
	o.distance_fade_length = 25.0
	(parent if parent else self).add_child(o)
	return o


# ---------------------------------------------------------------- ground and roads

func _ground() -> void:
	var x0 := CityLayout.XS[0] - 260.0
	var x1: float = CityLayout.XS[-1] + 260.0
	var z0 := CityLayout.ZS[0] - 260.0
	var z1: float = CityLayout.ZS[-1] + 260.0
	var r0 := CityLayout.RIVER_X0
	var r1 := CityLayout.RIVER_X1
	var zc := (z0 + z1) * 0.5
	abox(Vector3((x0 + r0) * 0.5, -5, zc), Vector3(r0 - x0, 10, z1 - z0))
	abox(Vector3((r1 + x1) * 0.5, -5, zc), Vector3(x1 - r1, 10, z1 - z0))
	abox(Vector3((r0 + r1) * 0.5, -7, zc), Vector3(r1 - r0, 4, z1 - z0))
	var m := MeshBin.new()
	var g := Color(0.8, 0.8, 0.8)
	m.floor_rect(Mats.grass, x0, z0, r0, z1, -0.03, g)
	m.floor_rect(Mats.grass, r1, z0, x1, z1, -0.03, g)
	m.floor_rect(Mats.flat, r0, z0, r1, z1, -5.0, Color(0.05, 0.05, 0.04))
	m.floor_rect(Mats.water, r0, z0, r1, z1, CityLayout.WATER_Y)
	var st := Color(0.2, 0.19, 0.18)
	m.quad(Mats.flat, Vector3(r0, -5, z1), Vector3(r0, 0.08, z1), Vector3(r0, 0.08, z0), Vector3(r0, -5, z0), st)
	m.quad(Mats.flat, Vector3(r1, -5, z0), Vector3(r1, 0.08, z0), Vector3(r1, 0.08, z1), Vector3(r1, -5, z1), st)
	m.instance(self, 0.0, false)


func _road_h(m: MeshBin, x0: float, x1: float, z: float, y := 0.0) -> void:
	m.quad(Mats.road, Vector3(x0, y, z - RH), Vector3(x1, y, z - RH), Vector3(x1, y, z + RH), Vector3(x0, y, z + RH),
		Color(0, (x1 - x0) / 200.0, 0), Vector2(-RH, 0), Vector2(RH, x1 - x0))


func _road_v(m: MeshBin, z0: float, z1: float, x: float) -> void:
	m.quad(Mats.road, Vector3(x - RH, 0, z1), Vector3(x - RH, 0, z0), Vector3(x + RH, 0, z0), Vector3(x + RH, 0, z1),
		Color(0, (z1 - z0) / 200.0, 0), Vector2(-RH, 0), Vector2(RH, z1 - z0))


func _roads() -> void:
	var xs := CityLayout.XS
	var zs := CityLayout.ZS
	var m := MeshBin.new()
	for j in zs.size():
		for i in xs.size():
			var n := Vector2i(i, j)
			var p := CityLayout.node_pos(n)
			m.floor_rect(Mats.road, p.x - RH, p.z - RH, p.x + RH, p.z + RH, 0.0, Color(0.25, 0, 0))
			if CityLayout.has_edge(n, n + Vector2i.RIGHT):
				_road_h(m, p.x + RH, xs[i + 1] - RH, p.z)
				if has_lights(n):
					for x: float in [p.x + RH + 1.2, xs[i + 1] - RH - 4.2]:
						m.quad(Mats.road, Vector3(x, 0.012, p.z - RH), Vector3(x + 3.0, 0.012, p.z - RH), Vector3(x + 3.0, 0.012, p.z + RH), Vector3(x, 0.012, p.z + RH),
							Color(0.75, 0, 0), Vector2(-RH, 0), Vector2(RH, 3))
				_lamps_along(p, CityLayout.node_pos(n + Vector2i.RIGHT), j != CityLayout.RAIL_ROW)
			if j + 1 < zs.size():
				_road_v(m, p.z + RH, zs[j + 1] - RH, p.x)
				_lamps_along(p, CityLayout.node_pos(n + Vector2i.DOWN), true)
	# Outer pavements.
	var c := Color(0.5, 0, 0)
	var a := 9.0
	var X0 := xs[0]; var X1: float = xs[-1]; var Z0 := zs[0]; var Z1: float = zs[-1]
	for r: Array in [[X0 - a, Z0 - a, CityLayout.RIVER_X0, Z0 - RH], [CityLayout.RIVER_X1, Z0 - a, X1 + a, Z0 - RH], [X0 - a, Z1 + RH, CityLayout.RIVER_X0, Z1 + a], [CityLayout.RIVER_X1, Z1 + RH, X1 + a, Z1 + a],
			[X0 - a, Z0 - RH, X0 - RH, Z1 + RH], [X1 + RH, Z0 - RH, X1 + a, Z1 + RH]]:
		var ctr := Vector3((r[0] + r[2]) * 0.5, KERB * 0.5, (r[1] + r[3]) * 0.5)
		m.abox(Mats.road, ctr, Vector3(r[2] - r[0], KERB, r[3] - r[1]), c)
	m.instance(self, 0.0, false)


func _lamps_along(a: Vector3, b: Vector3, on: bool) -> void:
	if not on:
		return
	var d := (b - a).normalized()
	var length := a.distance_to(b)
	var n := int((length - 24.0) / 27.0)
	for k in n + 1:
		var s := 12.0 + (length - 24.0) * k / maxf(1.0, n)
		var side := 1.0 if k % 2 == 0 else -1.0
		lamps.append(a + d * s + CityLayout.left_of(d) * side * 5.7)


static func has_lights(n: Vector2i) -> bool:
	return n.x >= 2 and n.x <= 8 and n.y >= 2 and n.y <= 9


# ---------------------------------------------------------------- cells

func _cell(i: int, j: int) -> void:
	bin = MeshBin.new()
	prop = MeshBin.new()
	var r := CityLayout.cell_rect(i, j)
	var o := EDGE - RH
	var c := Vector3(r.get_center().x, KERB * 0.5, r.get_center().y)
	var sz := Vector3(r.size.x + o * 2, KERB, r.size.y + o * 2)
	bin.abox(Mats.road, c, sz, Color(0.5, 0, 0))
	abox(c, sz)
	match CityLayout.cell_type(i, j):
		"downtown": _downtown(r)
		"midtown": _midtown(r)
		"suburb": _suburb(i, j)
		"industrial": _industrial(r)
		"estate": _estate(r)
		"park": _park(r)
		"parade": _parade(r)
		"club": _venue_cell(r, 0)
		"bar": _venue_cell(r, 1)
		"party": _venue_cell(r, 2)
		"police": _civic(r, "POLICE", Color(0.2, 0.4, 1.0))
		"hospital": _civic(r, "ST. JAMESON'S HOSPITAL", Color(1.0, 0.25, 0.25))
	bin.instance(self)
	prop.instance(self, 260.0, false)


## One building block with facade, roof, collision.
func building(cx: float, cz: float, w: float, d: float, h: float, tint: Color, style: int, y0 := KERB) -> void:
	var sd := float(rng.randi_range(0, 900))
	var ex := Vector2(sd, style)
	var x0 := cx - w * 0.5
	var x1 := cx + w * 0.5
	var z0 := cz - d * 0.5
	var z1 := cz + d * 0.5
	var y1 := y0 + h
	var f := Mats.facade
	bin.quad(f, Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), tint, Vector2.ZERO, Vector2(w, h), ex)
	bin.quad(f, Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), tint, Vector2(200, 0), Vector2(200 + w, h), ex)
	bin.quad(f, Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), tint, Vector2(400, 0), Vector2(400 + d, h), ex)
	bin.quad(f, Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), tint, Vector2(600, 0), Vector2(600 + d, h), ex)
	bin.floor_rect(Mats.flat, x0, z0, x1, z1, y1, tint * 0.4)
	abox(Vector3(cx, y0 + h * 0.5, cz), Vector3(w, h, d))
	if h > 8.0:
		var pc := tint * 0.7
		for e: Array in [[cx, z1, w + 0.5, 0.4], [cx, z0, w + 0.5, 0.4]]:
			bin.abox(Mats.flat, Vector3(e[0], y1 + 0.35, e[1]), Vector3(e[2], 0.9, e[3]), pc, Vector2.ZERO, true)
		for e: Array in [[x0, cz, 0.4, d], [x1, cz, 0.4, d]]:
			bin.abox(Mats.flat, Vector3(e[0], y1 + 0.35, e[1]), Vector3(e[2], 0.9, e[3]), pc, Vector2.ZERO, true)


func _downtown(r: Rect2) -> void:
	var alley := 5.0
	var nx := 2 if rng.randf() < 0.5 else 3
	var w := (r.size.x - alley * (nx - 1)) / nx
	var d := (r.size.y - alley) * 0.5
	for a in nx:
		for b in 2:
			var cx := r.position.x + w * (a + 0.5) + alley * a
			var cz := r.position.y + d * (b + 0.5) + alley * b
			var h := rng.randf_range(16, 38) if rng.randf() < 0.6 else rng.randf_range(45, 105)
			var t: Color = TOWERS[rng.randi() % TOWERS.size()]
			var office := rng.randf() < 0.65
			if not office:
				t = BRICKS[rng.randi() % BRICKS.size()]
				h = minf(h, 34.0)
			var st := 10 if office else 11
			if h > 44.0:
				building(cx, cz, w, d, 10.5, t, st)
				building(cx, cz, w * 0.78, d * 0.78, h - 10.5, t, 0, 10.5 + KERB)
				for q in 4:
					bin.abox(Mats.glow_hot, Vector3(cx + w * 0.36 * (1 if q % 2 else -1), h + 1.4, cz + d * 0.36 * (1 if q > 1 else -1)), Vector3(0.5, 0.5, 0.5), Color(1, 0.05, 0.02))
				bin.abox(Mats.metal, Vector3(cx, h + 5, cz), Vector3(0.4, 10, 0.4), Color(0.2, 0.2, 0.2))
			else:
				building(cx, cz, w, d, h, t, st)
				for q in rng.randi_range(1, 3):
					bin.abox(Mats.flat, Vector3(cx + rng.randf_range(-0.3, 0.3) * w, h + 1.1, cz + rng.randf_range(-0.3, 0.3) * d), Vector3(3, 2.2, 2.5), Color(0.2, 0.2, 0.21))
			_neon(cx, r.end.y if b == 1 else r.position.y, w, b == 1)
			if h > 24 and h < 44 and rng.randf() < 0.45:
				_billboard(Vector3(cx, h + 1.0, r.end.y - 2.0 if b == 1 else r.position.y + 2.0), b == 1)
	_alley_props(r, alley)


func _neon(cx: float, z: float, w: float, south: bool) -> void:
	var s := 1.0 if south else -1.0
	var yaw := 0.0 if south else PI
	var col: Color = NEON[rng.randi() % NEON.size()]
	label(SHOP_NAMES[rng.randi() % SHOP_NAMES.size()], Vector3(cx + rng.randf_range(-0.2, 0.2) * w, 3.35, z + s * 0.12), yaw, 0.62, col, 2.4)
	if rng.randf() < 0.6:
		var x := cx + (0.42 if rng.randf() < 0.5 else -0.42) * w
		bin.abox(Mats.flat, Vector3(x, 7.0, z + s * 0.8), Vector3(0.35, 4.4, 1.2), Color(0.05, 0.05, 0.06), Vector2.ZERO, true)
		for q: float in [-1.0, 1.0]:
			bin.abox(Mats.glow_hot, Vector3(x + q * 0.19, 7.0, z + s * 0.8), Vector3(0.03, 4.1, 0.95), col * 0.8)
	if rng.randf() < 0.5:
		bin.abox(Mats.flat, Vector3(cx, 3.9, z + s * 0.9), Vector3(w * 0.35, 0.15, 1.8), col * 0.35, Vector2.ZERO, true)


func _billboard(p: Vector3, south: bool) -> void:
	var s := 1.0 if south else -1.0
	bin.abox(Mats.flat, p + Vector3(0, 4, 0), Vector3(11, 5.4, 0.4), Color(0.08, 0.08, 0.09), Vector2.ZERO, true)
	var col: Color = NEON[rng.randi() % NEON.size()]
	bin.abox(Mats.glow, p + Vector3(0, 4, s * 0.22), Vector3(10.4, 4.8, 0.04), col * 0.4)
	for x: float in [-4.0, 4.0]:
		bin.abox(Mats.metal, p + Vector3(x, 0.7, 0), Vector3(0.3, 2, 0.3), Color(0.2, 0.2, 0.2))
	label(BILLBOARDS[rng.randi() % BILLBOARDS.size()], p + Vector3(0, 4, s * 0.3), 0.0 if south else PI, 1.0, Color.WHITE, 1.6, 320.0)


func _alley_props(r: Rect2, alley: float) -> void:
	var z := r.get_center().y
	for k in 5:
		var x := lerpf(r.position.x + 4, r.end.x - 4, rng.randf())
		var s := 1.0 if rng.randf() < 0.5 else -1.0
		var zz := z + s * (alley * 0.5 - 0.6)
		if rng.randf() < 0.6:
			var c: Color = [Color(0.1, 0.25, 0.12), Color(0.12, 0.14, 0.3), Color(0.15, 0.15, 0.15)][rng.randi() % 3]
			prop.abox(Mats.flat, Vector3(x, 0.72, zz), Vector3(1.9, 1.25, 1.0), c)
			prop.abox(Mats.flat, Vector3(x, 1.4, zz), Vector3(2.0, 0.12, 1.1), c * 0.6)
			abox(Vector3(x, 0.75, zz), Vector3(1.9, 1.35, 1.0))
		else:
			for q in 4:
				prop.cylinder(Mats.flat, Vector3(x + rng.randf_range(-0.8, 0.8), KERB, zz + rng.randf_range(-0.2, 0.3)), 0.32, 0.1, 0.5, Color(0.03, 0.03, 0.035), 7)
	omni(Vector3(r.get_center().x, 4.5, z), Color(1.0, 0.6, 0.3), 1.6, 13.0, 70.0)
	prop.abox(Mats.glow_hot, Vector3(r.get_center().x, 4.5, z), Vector3(0.4, 0.15, 0.25), Color(1, 0.6, 0.3))


func _midtown(r: Rect2) -> void:
	var gap := 7.0
	var d := (r.size.y - gap) * 0.5
	for side in 2:
		var cz := r.position.y + d * 0.5 if side == 0 else r.end.y - d * 0.5
		var x := r.position.x
		var cut := rng.randf_range(0.3, 0.7) * r.size.x + r.position.x
		while x < r.end.x - 6.0:
			var w := minf(rng.randf_range(13, 24), r.end.x - x)
			if r.end.x - x - w < 9.0:
				w = r.end.x - x
			if x < cut and x + w > cut:
				cut = -9999.0
				w = maxf(8.0, w - 4.5)
				_mid_building(x + w * 0.5, cz, w, d, side == 1)
				x += w + 4.5
				continue
			_mid_building(x + w * 0.5, cz, w, d, side == 1)
			x += w
	_alley_props(r, gap)


func _mid_building(cx: float, cz: float, w: float, d: float, south: bool) -> void:
	var h: float = [9.6, 12.6, 12.6, 15.6][rng.randi() % 4]
	var t: Color = BRICKS[rng.randi() % BRICKS.size()]
	building(cx, cz, w, d, h, t, 11 if rng.randf() < 0.75 else 1)
	var z := cz + d * 0.5 if south else cz - d * 0.5
	if rng.randf() < 0.45:
		label(SHOP_NAMES[rng.randi() % SHOP_NAMES.size()], Vector3(cx, 3.35, z + (0.12 if south else -0.12)), 0.0 if south else PI, 0.55, NEON[rng.randi() % NEON.size()], 1.6)
	if rng.randf() < 0.6:
		bin.abox(Mats.flat, Vector3(cx + w * 0.3, h + 1.0, cz), Vector3(1.4, 1.9, 0.8), t * 0.8)
		for q in 3:
			bin.cylinder(Mats.flat, Vector3(cx + w * 0.3 - 0.4 + q * 0.4, h + 1.9, cz), 0.13, 0.1, 0.5, Color(0.4, 0.2, 0.13), 6)


func _suburb(i: int, j: int) -> void:
	var r := CityLayout.cell_rect(i, j)
	bin.floor_rect(Mats.grass, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.01, Color(1, 1, 1))
	var mid := r.get_center().y
	for l in CityLayout.house_lots(i, j):
		_house(l, mid)


func _house(l: Dictionary, mid: float) -> void:
	var c: Vector3 = l.centre
	var dir: Vector3 = l.dir
	var w: float = l.w
	var xf := Transform3D(Basis(Vector3.UP, 0.0 if dir.z > 0 else PI), c + Vector3(0, KERB, 0))
	var t: Color = [Color(0.5, 0.3, 0.22), Color(0.72, 0.66, 0.56), Color(0.45, 0.25, 0.19), Color(0.62, 0.6, 0.58), Color(0.56, 0.42, 0.32)][rng.randi() % 5]
	var ex := Vector2(rng.randi_range(0, 900), 2)
	var bw := 9.9
	var bh := 5.6
	bin.box(Mats.facade, xf * Transform3D(Basis.IDENTITY, Vector3(0, bh * 0.5, 0)), Vector3(bw, bh, 8.0), t, ex)
	collide(xf * Transform3D(Basis.IDENTITY, Vector3(0, bh * 0.5 + 1.0, 0)), Vector3(bw, bh + 2.0, 8.0))
	var rc: Color = [Color(0.22, 0.12, 0.09), Color(0.13, 0.13, 0.15), Color(0.2, 0.16, 0.13)][rng.randi() % 3]
	bin.gable(Mats.flat, Mats.facade, xf * Transform3D(Basis.IDENTITY, Vector3(0, bh, 0)), bw, 8.0, 2.9, 0.45, rc, t, Vector2(ex.x, 4))
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(3.2, 8.4, 0)), Vector3(0.9, 1.8, 0.7), t * 0.7)
	# Door, frame, porch, step, lamp.
	var dc := Color.from_hsv(rng.randf(), 0.75, 0.45)
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(-2.2, 1.1, 4.0)), Vector3(1.35, 2.3, 0.12), Color(0.8, 0.8, 0.78))
	bin.box(Mats.metal, xf * Transform3D(Basis.IDENTITY, Vector3(-2.2, 1.05, 4.04)), Vector3(1.0, 2.1, 0.12), dc)
	prop.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(-2.2, 1.65, 4.11)), Vector3(0.6, 0.35, 0.01), Color(0.9, 0.7, 0.35) * rng.randf_range(0.1, 0.9))
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(-2.2, 2.55, 4.6)), Vector3(2.0, 0.14, 1.3), rc, Vector2.ZERO, true)
	prop.box(Mats.glow_hot, xf * Transform3D(Basis.IDENTITY, Vector3(-1.3, 2.1, 4.1)), Vector3(0.14, 0.22, 0.14), Color(1, 0.75, 0.4) * (1.0 if rng.randf() < 0.6 else 0.03))
	bin.box(Mats.facade, xf * Transform3D(Basis.IDENTITY, Vector3(2.2, 1.35, 4.3)), Vector3(3.3, 2.7, 0.9), t, ex)
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(2.2, 2.78, 4.35)), Vector3(3.5, 0.16, 1.1), rc)
	var q := label(str(l.number), xf * Vector3(-3.25, 1.7, 4.08), xf.basis.get_euler().y, 0.42, Color(1, 1, 0.9), 0.9, 45.0)
	q.outline_size = 8
	# Path, drive, hedge, wheelie bins.
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(-2.2, 0.0, 7.7)), Vector3(1.3, 0.05, 7.4), Color(0.3, 0.29, 0.27))
	var hw := w * 0.5
	if rng.randf() < 0.7:
		bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(hw - 2.0, 0.0, 6.0)), Vector3(2.9, 0.045, 10.8), Color(0.16, 0.16, 0.165))
	var hedge := rng.randf() < 0.6
	var hc := Color(0.07, 0.15, 0.06) if hedge else Color(0.35, 0.2, 0.15)
	var hh := 0.95 if hedge else 0.7
	for seg: Array in [[-hw, -3.2], [-1.2, hw - 3.8]]:
		var cx := (float(seg[0]) + float(seg[1])) * 0.5
		var box_xf := xf * Transform3D(Basis.IDENTITY, Vector3(cx, hh * 0.5, 10.7))
		var bs := Vector3(float(seg[1]) - float(seg[0]), hh, 0.6 if hedge else 0.25)
		prop.box(Mats.flat, box_xf, bs, hc)
		collide(box_xf, bs)
	# Back garden: side fence and centre fence. Low, so the player can jump it.
	var depth := absf(mid - c.z)
	var fl := depth + 2.0
	var fx := xf * Transform3D(Basis.IDENTITY, Vector3(-hw, 0.5, -depth + fl * 0.5))
	prop.box(Mats.flat, fx, Vector3(0.08, 1.0, fl), Color(0.24, 0.16, 0.1))
	collide(fx, Vector3(0.12, 1.0, fl))
	if dir.z > 0:
		var f2 := xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, -depth))
		prop.box(Mats.flat, f2, Vector3(w, 1.0, 0.08), Color(0.24, 0.16, 0.1))
		collide(f2, Vector3(w, 1.0, 0.12))
	for b in rng.randi_range(0, 2):
		prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(-4.6 + b * 0.75, 0.55, 4.5)), Vector3(0.6, 1.05, 0.65), [Color(0.08, 0.2, 0.1), Color(0.12, 0.12, 0.13)][b % 2])
	if rng.randf() < 0.5:
		_tree(xf * Vector3(rng.randf_range(-3, 3), 0, -rng.randf_range(9, maxf(10, depth - 3))), rng.randf_range(0.7, 1.2))
	if rng.randf() < 0.25:
		_tree(xf * Vector3(-hw + 1.6, 0, 8.6), 0.6)
	if rng.randf() < 0.3:
		prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(3.5, 1.05, -depth + 3)), Vector3(2.6, 2.1, 2.0), Color(0.25, 0.17, 0.11))


func _industrial(r: Rect2) -> void:
	bin.floor_rect(Mats.flat, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.01, Color(0.13, 0.125, 0.12))
	var w := r.size.x * 0.58
	var d := r.size.y * 0.55
	var t: Color = [Color(0.3, 0.36, 0.4), Color(0.42, 0.4, 0.36), Color(0.28, 0.35, 0.3)][rng.randi() % 3]
	building(r.position.x + w * 0.5 + 2, r.position.y + d * 0.5 + 2, w, d, 9.0, t, 3)
	bin.gable(Mats.flat, Mats.flat, Transform3D(Basis.IDENTITY, Vector3(r.position.x + w * 0.5 + 2, 9.0, r.position.y + d * 0.5 + 2)), w, d, 3.0, 0.4, t * 0.55, t * 0.8)
	label(["GRIMSHAW & SONS", "CITY FREIGHT", "DOCKSIDE SCRAP", "BARREL CO."][rng.randi() % 4], Vector3(r.position.x + w * 0.5, 7.0, r.position.y + d + 2.15), 0.0, 1.6, Color(0.9, 0.9, 0.8), 0.7, 200.0)
	for k in 9:
		var c := Vector3(r.end.x - 6.0 - (k % 2) * 9.0, 1.38, r.position.y + 6.0 + (k / 2) * 8.5)
		if rng.randf() < 0.25:
			continue
		var yaw := PI * 0.5
		var col := Color.from_hsv(rng.randf(), 0.6, 0.35)
		for lv in rng.randi_range(1, 2):
			var xf := Transform3D(Basis(Vector3.UP, yaw + rng.randf_range(-0.05, 0.05)), c + Vector3(0, lv * 2.6, 0))
			bin.box(Mats.flat, xf, Vector3(2.44, 2.6, 6.1), col)
			collide(xf, Vector3(2.44, 2.6, 6.1))
			col = Color.from_hsv(rng.randf(), 0.6, 0.35)
	_fence(r, 14.0)
	omni(Vector3(r.end.x - 14, 7, r.end.y - 14), Color(0.8, 0.9, 1.0), 2.5, 24.0, 110.0)
	bin.abox(Mats.metal, Vector3(r.end.x - 14, 3.5, r.end.y - 14), Vector3(0.18, 7, 0.18), Color(0.25, 0.25, 0.25))
	bin.abox(Mats.glow_hot, Vector3(r.end.x - 14, 7, r.end.y - 14), Vector3(0.8, 0.2, 0.5), Color(0.8, 0.9, 1))


## Mesh fence round a cell with a gate in the middle of the north and south side.
func _fence(r: Rect2, gate: float) -> void:
	var col := Color(0.3, 0.32, 0.33)
	var cx := r.get_center().x
	for z: float in [r.position.y + 0.3, r.end.y - 0.3]:
		for seg: Array in [[r.position.x, cx - gate * 0.5], [cx + gate * 0.5, r.end.x]]:
			_fence_run(Vector3(seg[0], 0, z), Vector3(seg[1], 0, z), col)
	for x: float in [r.position.x + 0.3, r.end.x - 0.3]:
		_fence_run(Vector3(x, 0, r.position.y), Vector3(x, 0, r.end.y), col)


func _fence_run(a: Vector3, b: Vector3, col: Color, h := 2.2) -> void:
	var n := maxi(1, int(a.distance_to(b) / 2.5))
	var c := (a + b) * 0.5
	var along_x := absf(b.x - a.x) > absf(b.z - a.z)
	var length := a.distance_to(b)
	for k in n + 1:
		prop.abox(Mats.metal, a.lerp(b, float(k) / n) + Vector3(0, h * 0.5, 0), Vector3(0.07, h, 0.07), col)
	for y: float in [0.35, 0.7, 1.05, 1.4, 1.75, h - 0.05]:
		if y < h:
			prop.abox(Mats.metal, c + Vector3(0, y, 0), Vector3(length, 0.03, 0.03) if along_x else Vector3(0.03, 0.03, length), col, Vector2.ZERO, true)
	abox(c + Vector3(0, h * 0.5, 0), Vector3(length, h, 0.12) if along_x else Vector3(0.12, h, length))


func _estate(r: Rect2) -> void:
	bin.floor_rect(Mats.grass, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.01, Color(0.7, 0.75, 0.7))
	var h: float = [36.0, 30.0, 42.0][rng.randi() % 3]
	var t := Color(0.42, 0.4, 0.37) * rng.randf_range(0.8, 1.1)
	building(r.position.x + r.size.x * 0.5, r.position.y + 18, r.size.x * 0.7, 14, h, t, 1)
	building(r.position.x + 14, r.position.y + r.size.y * 0.66, 13, r.size.y * 0.42, 12.0, t, 1)
	bin.floor_rect(Mats.flat, r.position.x + 32, r.position.y + 40, r.end.x - 6, r.end.y - 8, KERB + 0.02, Color(0.12, 0.12, 0.125))
	for k in 7:
		var c := Vector3(r.end.x - 7.5 - k * 3.1, 1.3, r.position.y + 38)
		bin.abox(Mats.flat, c, Vector3(3.0, 2.5, 5.5), t * 0.7)
		bin.abox(Mats.flat, c + Vector3(0, -0.15, 2.76), Vector3(2.4, 2.0, 0.05), Color.from_hsv(rng.randf(), 0.5, 0.3))
	abox(Vector3(r.end.x - 16.8, 1.3, r.position.y + 38), Vector3(21.6, 2.6, 5.5))
	# Burning barrel: junkie camp.
	var b := Vector3(r.get_center().x + 6, KERB, r.end.y - 20)
	prop.cylinder(Mats.flat, b, 0.4, 0.4, 1.0, Color(0.25, 0.12, 0.06), 10)
	prop.cylinder(Mats.glow_hot, b + Vector3(0, 0.95, 0), 0.34, 0.05, 0.6, Color(1, 0.4, 0.08), 7)
	omni(b + Vector3(0, 1.8, 0), Color(1, 0.45, 0.15), 3.0, 12.0)
	for k in 3:
		var a := TAU * k / 3.0 + 0.4
		var p := b + Vector3(cos(a), 0, sin(a)) * 2.6
		prop.box(Mats.flat, Transform3D(Basis(Vector3.UP, -a + PI * 0.5), p + Vector3(0, 0.3, 0)), Vector3(1.9, 0.5, 0.8), Color(0.25, 0.2, 0.16))
	for k in 5:
		_tree(Vector3(rng.randf_range(r.position.x + 30, r.end.x - 5), KERB, r.end.y - rng.randf_range(2, 6)), rng.randf_range(0.8, 1.3))


func _park(r: Rect2) -> void:
	bin.floor_rect(Mats.grass, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.01)
	var c := r.get_center()
	var pc := Color(0.24, 0.22, 0.19)
	bin.floor_rect(Mats.flat, c.x - 1.6, r.position.y, c.x + 1.6, r.end.y, KERB + 0.02, pc)
	bin.floor_rect(Mats.flat, r.position.x, c.y - 1.6, r.end.x, c.y + 1.6, KERB + 0.025, pc)
	# Fountain.
	bin.cylinder(Mats.flat, Vector3(c.x, KERB, c.y), 4.6, 4.4, 0.7, Color(0.4, 0.39, 0.36), 20)
	bin.cylinder(Mats.water, Vector3(c.x, 0.76, c.y), 4.0, 4.0, 0.04, Color.WHITE, 20)
	bin.cylinder(Mats.flat, Vector3(c.x, KERB, c.y), 0.6, 0.35, 2.6, Color(0.45, 0.44, 0.4), 10)
	abox(Vector3(c.x, 0.4, c.y), Vector3(7.6, 0.75, 7.6))
	omni(Vector3(c.x, 2.8, c.y), Color(0.4, 0.8, 1.0), 2.0, 14.0)
	for k in 34:
		var p := Vector3(rng.randf_range(r.position.x + 3, r.end.x - 3), KERB, rng.randf_range(r.position.y + 3, r.end.y - 3))
		if absf(p.x - c.x) > 4 and absf(p.z - c.y) > 4:
			_tree(p, rng.randf_range(0.9, 1.7))
	for k in 6:
		_bench(Vector3(c.x + 2.4, KERB, r.position.y + (k + 0.7) * r.size.y / 6.4), PI * 0.5)
	for s: float in [0.25, 0.75]:
		lamps.append(Vector3(c.x + 2.0, 0, lerpf(r.position.y, r.end.y, s)))
		lamps.append(Vector3(lerpf(r.position.x, r.end.x, s), 0, c.y + 2.0))


func _bench(p: Vector3, yaw: float) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), p)
	var wood := Color(0.3, 0.19, 0.1)
	prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 0)), Vector3(1.8, 0.07, 0.5), wood, Vector2.ZERO, true)
	prop.box(Mats.flat, xf * Transform3D(Basis(Vector3.RIGHT, -0.15), Vector3(0, 0.8, 0.27)), Vector3(1.8, 0.4, 0.06), wood)
	for x: float in [-0.75, 0.75]:
		prop.box(Mats.metal, xf * Transform3D(Basis.IDENTITY, Vector3(x, 0.22, 0)), Vector3(0.07, 0.44, 0.45), Color(0.1, 0.1, 0.1))


func _parade(r: Rect2) -> void:
	bin.floor_rect(Mats.flat, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.01, Color(0.12, 0.12, 0.125))
	for side in 2:
		var z := r.position.y + 8 if side == 0 else r.end.y - 8
		for k in 4:
			var w := (r.size.x - 16.0) / 4
			var cx := r.position.x + 8 + w * (k + 0.5)
			building(cx, z, w, 13, 6.6, BRICKS[rng.randi() % BRICKS.size()], 11)
			label(SHOP_NAMES[rng.randi() % SHOP_NAMES.size()], Vector3(cx, 3.35, z + (6.62 if side == 1 else -6.62)), 0.0 if side == 1 else PI, 0.6, NEON[rng.randi() % NEON.size()], 1.8)
	omni(Vector3(r.get_center().x, 7, r.get_center().y), Color(1, 0.8, 0.55), 3.0, 30.0, 120.0)


func _civic(r: Rect2, text: String, col: Color) -> void:
	bin.floor_rect(Mats.grass, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.01)
	var c := r.get_center()
	var z1 := r.end.y - 8.0
	building(c.x, z1 - 15, r.size.x * 0.72, 30, 14.0, Color(0.42, 0.42, 0.44), 0)
	building(c.x, r.position.y + 14, r.size.x * 0.5, 24, 21.0, Color(0.36, 0.36, 0.39), 0)
	bin.floor_rect(Mats.flat, c.x - 8, z1, c.x + 8, r.end.y, KERB + 0.02, Color(0.25, 0.25, 0.25))
	bin.abox(Mats.flat, Vector3(c.x, 3.6, z1 + 1.8), Vector3(10, 0.3, 3.6), Color(0.3, 0.3, 0.32), Vector2.ZERO, true)
	for x: float in [-4.6, 4.6]:
		bin.abox(Mats.flat, Vector3(c.x + x, 1.8, z1 + 3.3), Vector3(0.3, 3.5, 0.3), Color(0.5, 0.5, 0.5))
	bin.abox(Mats.glow, Vector3(c.x, 1.45, z1 + 0.05), Vector3(4.0, 2.6, 0.06), Color(0.8, 0.9, 1.0) * 0.8)
	label(text, Vector3(c.x, 4.6, z1 + 1.9), 0.0, 1.3, col, 3.0, 300.0)
	omni(Vector3(c.x, 3.2, z1 + 3.0), col.lerp(Color.WHITE, 0.6), 3.0, 14.0)
	for s: float in [-1.0, 1.0]:
		_tree(Vector3(c.x + s * r.size.x * 0.4, KERB, r.end.y - 5), 1.1)


# ---------------------------------------------------------------- venues

func _venue_cell(r: Rect2, v: int) -> void:
	var s := CityLayout.venue_size(v)
	var c := CityLayout.venue_centre(v)
	bin.floor_rect(Mats.flat, r.position.x, r.position.y, r.end.x, r.end.y, KERB + 0.005, Color(0.14, 0.135, 0.13))
	# Neighbours left and right, and a back row.
	var side_w := (r.size.x - s.x) * 0.5 - 5.0
	if side_w > 7.0:
		for q: float in [-1.0, 1.0]:
			building(c.x + q * (s.x * 0.5 + 5.0 + side_w * 0.5), r.end.y - 14, side_w, 28, 12.6 if v else 22.0, BRICKS[rng.randi() % BRICKS.size()], 11)
	building(c.x, r.position.y + 17, r.size.x * 0.9, 32, 15.6 if v else 48.0, BRICKS[1] if v else TOWERS[0], 11 if v else 0)
	var root := Node3D.new()
	root.name = "Venue%d" % v
	root.position = c + Vector3(0, KERB, 0)
	add_child(root)
	var wall: Color = [Color(0.06, 0.055, 0.075), Color(0.32, 0.12, 0.09), Color(0.55, 0.42, 0.34)][v]
	_shell(c, s, wall, [Color(0.07, 0.065, 0.09), Color(0.3, 0.2, 0.13), Color(0.62, 0.55, 0.45)][v], [Color(0.05, 0.05, 0.06), Color(0.22, 0.13, 0.07), Color(0.33, 0.26, 0.2)][v])
	match v:
		0: _club(root, s)
		1: _pub(root, s)
		2: _party(root, s)


## Four walls with a 3.4 m door in the south wall, floor and roof.
func _shell(c: Vector3, s: Vector3, out_col: Color, in_col: Color, floor_col: Color) -> void:
	var t := 0.3
	var hx := s.x * 0.5
	var hz := s.z * 0.5
	var y := KERB
	var door := 1.7
	var parts := [
		[Vector3(0, s.y * 0.5, -hz + t * 0.5), Vector3(s.x, s.y, t)],
		[Vector3(-hx + t * 0.5, s.y * 0.5, 0), Vector3(t, s.y, s.z)],
		[Vector3(hx - t * 0.5, s.y * 0.5, 0), Vector3(t, s.y, s.z)],
		[Vector3((-hx - door) * 0.5, s.y * 0.5, hz - t * 0.5), Vector3(hx - door, s.y, t)],
		[Vector3((hx + door) * 0.5, s.y * 0.5, hz - t * 0.5), Vector3(hx - door, s.y, t)],
		[Vector3(0, (s.y + 2.7) * 0.5, hz - t * 0.5), Vector3(door * 2, s.y - 2.7, t)],
	]
	for p: Array in parts:
		var pos: Vector3 = c + p[0] + Vector3(0, y, 0)
		bin.abox(Mats.flat, pos, p[1], in_col, Vector2.ZERO, true)
		abox(pos, p[1])
		var out: Vector3 = p[0]
		var n := Vector3(signf(out.x), 0, 0) if absf(out.x) > hx - 1.0 else Vector3(0, 0, signf(out.z))
		var skin: Vector3 = p[1]
		if n.x != 0: skin.x = 0.06
		else: skin.z = 0.06
		bin.abox(Mats.facade, pos + n * (t * 0.5 + 0.03), skin, out_col, Vector2(5, 4))
	bin.floor_rect(Mats.flat, c.x - hx, c.z - hz, c.x + hx, c.z + hz, y + 0.015, floor_col)
	bin.abox(Mats.flat, c + Vector3(0, y + s.y + 0.15, 0), Vector3(s.x + 0.4, 0.3, s.z + 0.4), in_col * 0.7, Vector2.ZERO, true)
	abox(c + Vector3(0, y + s.y + 0.15, 0), Vector3(s.x + 0.4, 0.3, s.z + 0.4))


func _solid(root: Node3D, mat: Material, p: Vector3, size: Vector3, col: Color) -> void:
	bin.abox(mat, root.position + p, size, col, Vector2.ZERO, true)
	abox(root.position + p, size)


func _bar_counter(root: Node3D, p: Vector3, length: float, yaw: float, col: Color, glow: Color) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), root.position + p)
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.52, 0)), Vector3(length, 1.05, 0.7), col)
	bin.box(Mats.metal, xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.08, 0)), Vector3(length + 0.15, 0.07, 0.9), col * 1.6, Vector2.ZERO, true)
	bin.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.95, 0.37)), Vector3(length, 0.05, 0.03), glow)
	collide(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.55, 0)), Vector3(length, 1.1, 0.9))
	for lv in 3:
		bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.2 + lv * 0.5, -1.75)), Vector3(length, 0.05, 0.35), col, Vector2.ZERO, true)
		bin.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.18 + lv * 0.5, -1.9)), Vector3(length, 0.03, 0.04), glow)
		var n := int(length / 0.2)
		for k in n:
			if rng.randf() < 0.75:
				var b := xf * Vector3(-length * 0.5 + 0.15 + k * 0.2, 1.23 + lv * 0.5, -1.72)
				bin.cylinder(Mats.metal, b, 0.045, 0.03, rng.randf_range(0.2, 0.32), Color.from_hsv(rng.randf(), 0.7, 0.55), 5)
	var ns := int(length / 1.3)
	for k in ns:
		var st := xf * Vector3(-length * 0.5 + 0.7 + k * 1.3, 0, 0.95)
		bin.cylinder(Mats.metal, st, 0.05, 0.05, 0.72, Color(0.3, 0.3, 0.3), 6)
		bin.cylinder(Mats.flat, st + Vector3(0, 0.72, 0), 0.2, 0.2, 0.08, Color(0.3, 0.05, 0.06), 10)


func _table(root: Node3D, p: Vector3, col: Color) -> void:
	var b := root.position + p
	bin.cylinder(Mats.metal, b, 0.25, 0.04, 0.06, Color(0.1, 0.1, 0.1), 8)
	bin.cylinder(Mats.metal, b, 0.04, 0.04, 0.72, Color(0.15, 0.15, 0.15), 6)
	bin.cylinder(Mats.flat, b + Vector3(0, 0.72, 0), 0.5, 0.5, 0.05, col, 14)
	abox(b + Vector3(0, 0.4, 0), Vector3(0.8, 0.8, 0.8))
	for k in 2:
		bin.cylinder(Mats.glass, b + Vector3(rng.randf_range(-0.3, 0.3), 0.77, rng.randf_range(-0.3, 0.3)), 0.035, 0.045, 0.14, Color(0.9, 0.6, 0.15, 0.7), 6)


func _sofa(root: Node3D, p: Vector3, yaw: float, w: float, col: Color) -> void:
	var xf := Transform3D(Basis(Vector3.UP, yaw), root.position + p)
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.24, 0)), Vector3(w, 0.48, 0.9), col)
	bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.65, -0.38)), Vector3(w, 0.55, 0.22), col * 0.85)
	for s: float in [-1.0, 1.0]:
		bin.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(s * w * 0.5, 0.35, 0)), Vector3(0.22, 0.7, 0.9), col * 0.9)
	collide(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.35, 0)), Vector3(w, 0.7, 0.9))


func _club(root: Node3D, s: Vector3) -> void:
	var f := root.position
	bin.quad(Mats.dance, f + Vector3(-9, 0.05, 1), f + Vector3(-9, 0.05, -11), f + Vector3(9, 0.05, -11), f + Vector3(9, 0.05, 1), Color.WHITE, Vector2.ZERO, Vector2(18, 12))
	_solid(root, Mats.flat, Vector3(0, 0.5, -13), Vector3(11, 1.0, 3.2), Color(0.05, 0.05, 0.06))
	_solid(root, Mats.flat, Vector3(0, 1.5, -12.3), Vector3(4.4, 1.0, 0.9), Color(0.08, 0.08, 0.1))
	for x: float in [-4.6, 4.6]:
		_solid(root, Mats.flat, Vector3(x, 2.4, -13.2), Vector3(1.5, 2.8, 1.2), Color(0.03, 0.03, 0.03))
		for y: float in [1.8, 2.9]:
			bin.cylinder(Mats.metal, f + Vector3(x, y - 0.45, -12.58), 0.5, 0.5, 0.02, Color(0.15, 0.15, 0.15), 10)
	for k in 11:
		var col: Color = NEON[k % NEON.size()]
		bin.abox(Mats.glow_hot, f + Vector3(-9 + k * 1.8, 4.4 + sin(k * 1.3) * 1.2, -14.62), Vector3(0.12, 2.6, 0.06), col)
	label("CLUB REGRET", Vector3(0, 5.4, -14.4), 0, 1.5, NEON[0], 3.0, 80.0, root)
	_bar_counter(root, Vector3(-17.0, 0, -2), 13.0, PI * 0.5, Color(0.1, 0.05, 0.14), NEON[4])
	for k in 4:
		_sofa(root, Vector3(18.6, 0, -9 + k * 4.4), -PI * 0.5, 3.0, Color(0.35, 0.04, 0.1))
		_table(root, Vector3(16.6, 0, -9 + k * 4.4), Color(0.05, 0.05, 0.05))
	for q: float in [-1.0, 1.0]:
		for z: float in [-10.0, 1.0]:
			_solid(root, Mats.flat, Vector3(q * 10.5, s.y * 0.5, z), Vector3(0.6, s.y, 0.6), Color(0.1, 0.1, 0.12))
			bin.abox(Mats.glow_hot, f + Vector3(q * 10.5, 3, z), Vector3(0.64, 0.12, 0.64), NEON[1])
	var rig := ClubLights.new()
	rig.position = Vector3(0, s.y - 0.5, -5)
	root.add_child(rig)
	omni(Vector3(-15, 3, -2), NEON[4], 2.2, 10, 60, root)
	omni(Vector3(16, 3, -3), NEON[0], 2.0, 11, 60, root)
	omni(Vector3(0, 3.5, 11), NEON[1], 1.6, 10, 60, root)
	# Front: sign, canopy, rope, posters.
	var z1 := s.z * 0.5
	label("CLUB REGRET", Vector3(0, 5.2, z1 + 0.35), 0, 2.2, NEON[0], 3.5, 350, root)
	label("OPEN TILL YOU CRY", Vector3(0, 3.7, z1 + 0.35), 0, 0.55, NEON[1], 3.0, 160, root)
	bin.abox(Mats.glow_hot, f + Vector3(0, 4.2, z1 + 0.3), Vector3(17, 0.1, 0.1), NEON[1])
	bin.abox(Mats.glow_hot, f + Vector3(0, 6.6, z1 + 0.3), Vector3(17, 0.1, 0.1), NEON[0])
	omni(Vector3(0, 3.6, z1 + 3), NEON[0], 3.5, 15, 130, root)
	_speaker(root, Vector3(0, 3, -10), "club", 2.0, 55.0)


func _pub(root: Node3D, s: Vector3) -> void:
	var wood := Color(0.24, 0.12, 0.06)
	_bar_counter(root, Vector3(-3, 0, -5.6), 14.0, 0.0, wood, Color(1.0, 0.6, 0.2))
	for p: Vector3 in [Vector3(-9.5, 0, 0), Vector3(-9.5, 0, 4), Vector3(-5, 0, 5.5), Vector3(5, 0, 5.5), Vector3(10, 0, 5.5)]:
		_table(root, p, wood * 1.4)
		for q: float in [-1.0, 1.0]:
			bin.cylinder(Mats.flat, root.position + p + Vector3(q, 0, 0.2), 0.2, 0.22, 0.46, Color(0.35, 0.06, 0.05), 9)
	# Pool table.
	_solid(root, Mats.flat, Vector3(8, 0.45, -2.5), Vector3(1.6, 0.85, 2.9), wood)
	bin.abox(Mats.flat, root.position + Vector3(8, 0.89, -2.5), Vector3(1.4, 0.04, 2.7), Color(0.05, 0.4, 0.15))
	for k in 9:
		var b := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.04; sm.height = 0.08; sm.radial_segments = 8; sm.rings = 4
		b.mesh = sm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color.from_hsv(k / 9.0, 0.8, 0.8)
		b.material_override = m
		b.visibility_range_end = 25
		b.position = Vector3(8 + sin(k * 2.4) * 0.5, 0.95, -2.5 + cos(k * 3.7) * 1.1)
		root.add_child(b)
	bin.abox(Mats.flat, root.position + Vector3(8, 2.6, -2.5), Vector3(0.5, 0.2, 1.8), Color(0.05, 0.25, 0.1))
	bin.abox(Mats.glow, root.position + Vector3(8, 2.48, -2.5), Vector3(0.4, 0.04, 1.7), Color(1, 0.85, 0.55))
	omni(Vector3(8, 2.2, -2.5), Color(1, 0.85, 0.55), 1.8, 6, 50, root)
	for p: Vector3 in [Vector3(-8, 3, -2), Vector3(-2, 3, 2), Vector3(4, 3, 5)]:
		omni(p, Color(1, 0.62, 0.3), 1.9, 9, 60, root)
		bin.cylinder(Mats.glow, root.position + p, 0.28, 0.12, 0.25, Color(1, 0.7, 0.35), 8)
	# Slot machine and dart board.
	_solid(root, Mats.flat, Vector3(12.2, 0.9, 1.5), Vector3(0.8, 1.8, 0.8), Color(0.3, 0.05, 0.3))
	bin.abox(Mats.glow_hot, root.position + Vector3(11.78, 1.2, 1.5), Vector3(0.03, 0.7, 0.6), Color(1, 0.7, 0.1))
	var z1 := s.z * 0.5
	label("THE LEGLESS ARMS", Vector3(0, 3.6, z1 + 0.3), 0, 0.95, Color(1, 0.75, 0.3), 2.4, 250, root)
	bin.abox(Mats.flat, root.position + Vector3(0, 3.1, z1 + 0.7), Vector3(12, 0.12, 1.4), Color(0.1, 0.2, 0.12), Vector2.ZERO, true)
	omni(Vector3(0, 2.8, z1 + 2), Color(1, 0.7, 0.35), 2.2, 11, 120, root)
	_speaker(root, Vector3(0, 2.5, 0), "bar", 0.0, 28.0)


func _party(root: Node3D, s: Vector3) -> void:
	_sofa(root, Vector3(-6.5, 0, -5.8), 0, 3.2, Color(0.2, 0.3, 0.42))
	_sofa(root, Vector3(-8.8, 0, -1.5), PI * 0.5, 2.6, Color(0.45, 0.3, 0.15))
	_solid(root, Mats.flat, Vector3(-6.3, 0.22, -3), Vector3(1.8, 0.44, 0.9), Color(0.3, 0.18, 0.1))
	for k in 6:
		bin.cylinder(Mats.metal, root.position + Vector3(-7 + k * 0.27, 0.45, -3 + sin(k * 3.0) * 0.3), 0.04, 0.04, 0.2, Color(0.1, 0.5, 0.2), 6)
	_solid(root, Mats.flat, Vector3(6, 0.47, -7.1), Vector3(7, 0.94, 0.8), Color(0.75, 0.74, 0.7))
	_solid(root, Mats.metal, Vector3(9.1, 1.0, -5.6), Vector3(0.9, 2.0, 0.9), Color(0.75, 0.76, 0.78))
	_table(root, Vector3(5.5, 0, -2.5), Color(0.6, 0.5, 0.4))
	_solid(root, Mats.flat, Vector3(-9.2, 0.9, 4.5), Vector3(0.7, 1.8, 1.2), Color(0.04, 0.04, 0.04))
	_solid(root, Mats.flat, Vector3(9.2, 0.9, 3.5), Vector3(0.7, 1.8, 1.2), Color(0.04, 0.04, 0.04))
	for k in 44:
		var a := float(k) / 44.0 * 4.0
		var side := int(a)
		var u := (a - side) * 2.0 - 1.0
		var p: Vector3 = [Vector3(u * 9.6, 0, -7.6), Vector3(9.6, 0, u * 7.6), Vector3(-u * 9.6, 0, 7.6), Vector3(-9.6, 0, -u * 7.6)][side]
		bin.abox(Mats.glow_hot, root.position + p + Vector3(0, 2.9 - 0.18 * absf(sin(k * 1.05)), 0), Vector3(0.07, 0.1, 0.07), NEON[k % 5])
	var rig := ClubLights.new()
	rig.count = 3
	rig.position = Vector3(0, s.y - 0.2, 0)
	root.add_child(rig)
	omni(Vector3(6, 2.6, -5), Color(1, 0.85, 0.65), 1.4, 8, 50, root)
	omni(Vector3(-6, 2.4, -2), Color(1, 0.4, 0.7), 1.5, 8, 50, root)
	var z1 := s.z * 0.5
	bin.gable(Mats.flat, Mats.facade, Transform3D(Basis.IDENTITY, root.position + Vector3(0, s.y + 0.3, 0)), s.x, s.z, 4.0, 0.5, Color(0.2, 0.1, 0.08), Color(0.55, 0.42, 0.34), Vector2(3, 4))
	label("DAVE'S 40TH - ALL WELCOME", Vector3(0, 3.05, z1 + 0.35), 0, 0.5, Color(1, 0.9, 0.3), 1.8, 120, root)
	for k in 9:
		var m := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.2; sm.height = 0.46; sm.radial_segments = 12; sm.rings = 6
		m.mesh = sm
		var mt := StandardMaterial3D.new()
		mt.albedo_color = NEON[k % 5]; mt.roughness = 0.15
		m.material_override = mt
		m.visibility_range_end = 60
		m.position = Vector3((2.1 if k % 2 else -2.1) + sin(k * 9.0) * 0.4, 2.3 + (k % 4) * 0.27, z1 + 0.35)
		root.add_child(m)
	omni(Vector3(0, 2.8, z1 + 2), Color(1, 0.8, 0.5), 2.2, 11, 110, root)
	_speaker(root, Vector3(0, 2, 0), "party", 0.0, 40.0)


func _speaker(root: Node3D, p: Vector3, sound: String, db: float, dist: float) -> void:
	var n := Node3D.new()
	n.position = p
	root.add_child(n)
	Sfx.loop_on(n, sound, db, dist)


# ---------------------------------------------------------------- river, rail, street

func _river() -> void:
	bin = MeshBin.new()
	var x0 := CityLayout.RIVER_X0
	var x1 := CityLayout.RIVER_X1
	var zs := CityLayout.ZS
	var xa := CityLayout.XS[CityLayout.RIVER_COL] + RH
	var xb := CityLayout.XS[CityLayout.RIVER_COL + 1] - RH
	# Embankment strips, broken at the bridges.
	var cuts := [zs[0] - 9.0]
	for j in CityLayout.BRIDGE_ROWS:
		cuts.append(zs[j] - RH); cuts.append(zs[j] + RH)
	cuts.append(zs[-1] + 9.0)
	for k in cuts.size() / 2:
		var a: float = cuts[k * 2]
		var b: float = cuts[k * 2 + 1]
		for s: Array in [[xa, x0], [x1, xb]]:
			var c := Vector3((s[0] + s[1]) * 0.5, KERB * 0.5, (a + b) * 0.5)
			var sz := Vector3(s[1] - s[0], KERB, b - a)
			bin.abox(Mats.road, c, sz, Color(0.5, 0, 0))
			abox(c, sz)
		var ra := a if k == 0 else a + 4.0
		var rb := b if k == cuts.size() / 2 - 1 else b - 4.0
		prop = bin
		for x: float in [x0 - 0.2, x1 + 0.2]:
			_fence_run(Vector3(x, 0, ra), Vector3(x, 0, rb), Color(0.12, 0.13, 0.14), 1.0)
		var n := int((rb - ra) / 24.0)
		for q in n:
			var z := ra + (q + 0.5) * (rb - ra) / n
			_tree(Vector3(x0 - 8, KERB, z), rng.randf_range(0.9, 1.3))
			_tree(Vector3(x1 + 8, KERB, z), rng.randf_range(0.9, 1.3))
			if q % 2 == 0:
				_bench(Vector3(x0 - 2.5, KERB, z + 6), PI * 0.5)
	for j in CityLayout.BRIDGE_ROWS:
		var z := zs[j]
		abox(Vector3((x0 + x1) * 0.5, -0.6, z), Vector3(x1 - x0 + 2, 1.2, 18))
		bin.abox(Mats.flat, Vector3((x0 + x1) * 0.5, -0.65, z), Vector3(x1 - x0, 1.2, 18.6), Color(0.26, 0.25, 0.24), Vector2.ZERO, true)
		for s: float in [-1.0, 1.0]:
			var c := Vector3((x0 + x1) * 0.5, KERB * 0.5, z + s * 7.0)
			bin.abox(Mats.road, c, Vector3(x1 - x0, KERB, 4), Color(0.5, 0, 0))
			abox(c, Vector3(x1 - x0, KERB, 4))
			var pc := Vector3((x0 + x1) * 0.5, 0.6, z + s * 9.1)
			bin.abox(Mats.flat, pc, Vector3(x1 - x0, 1.15, 0.35), Color(0.34, 0.32, 0.29))
			abox(pc, Vector3(x1 - x0, 1.15, 0.35))
			# Suspension towers and cables.
			for tx: float in [x0 + 14, x1 - 14]:
				if j != CityLayout.RAIL_ROW:
					bin.abox(Mats.flat, Vector3(tx, 7, z + s * 9.4), Vector3(1.6, 18, 1.2), Color(0.3, 0.34, 0.33))
					bin.abox(Mats.glow_hot, Vector3(tx, 16.2, z + s * 9.4), Vector3(0.6, 0.4, 0.6), Color(1, 0.1, 0.05))
					for q in 6:
						for d: float in [-1.0, 1.0]:
							var p0 := Vector3(tx, 15.5, z + s * 9.4)
							var p1 := Vector3(tx + d * (4.0 + q * 4.6), 1.2, z + s * 9.2)
							if p1.x < x0 - 6 or p1.x > x1 + 6: continue
							var v := p1 - p0
							var bas := Basis(Quaternion(Vector3.UP, v.normalized()))
							bin.box(Mats.metal, Transform3D(bas, (p0 + p1) * 0.5), Vector3(0.08, v.length(), 0.08), Color(0.35, 0.37, 0.37))
				else:
					pass
				bin.abox(Mats.flat, Vector3(tx, -3, z + s * 6), Vector3(3, 5, 3), Color(0.22, 0.21, 0.2))
	bin.instance(self)


func _railway() -> void:
	bin = MeshBin.new()
	prop = bin
	var z := CityLayout.ZS[CityLayout.RAIL_ROW]
	var x0 := CityLayout.XS[0] - 14.0
	var x1: float = CityLayout.XS[-1] + 14.0
	var y := CityLayout.DECK_Y
	var conc := Color(0.27, 0.27, 0.26)
	var mid := (x0 + x1) * 0.5
	bin.abox(Mats.flat, Vector3(mid, y - 0.4, z), Vector3(x1 - x0, 0.8, 8.6), conc, Vector2.ZERO, true)
	abox(Vector3(mid, y - 0.4, z), Vector3(x1 - x0, 0.8, 8.6))
	for t: float in [-1.0, 1.0]:
		for g: float in [-0.72, 0.72]:
			bin.abox(Mats.metal, Vector3(mid, y + 0.1, z + t * CityLayout.TRACK + g), Vector3(x1 - x0, 0.16, 0.08), Color(0.45, 0.42, 0.4))
	var n := int((x1 - x0) / 24.0)
	for k in n + 1:
		var x := x0 + (x1 - x0) * k / n
		var near := false
		for xx in CityLayout.XS:
			near = near or absf(xx - x) < 8.0
		bin.abox(Mats.flat, Vector3(x, y - 1.1, z), Vector3(1.2, 0.7, 13.0), conc * 0.9, Vector2.ZERO, true)
		if near:
			continue
		for s: float in [-1.0, 1.0]:
			bin.abox(Mats.flat, Vector3(x, (y - 1.4) * 0.5, z + s * 5.7), Vector3(0.9, y - 1.4, 0.9), conc * 0.85)
			abox(Vector3(x, (y - 1.4) * 0.5, z + s * 5.7), Vector3(0.9, y - 1.4, 0.9))
		bin.abox(Mats.glow_hot, Vector3(x + 12, y - 0.86, z), Vector3(2.2, 0.08, 0.3), Color(1, 0.78, 0.5))
	# Parapets between stations.
	var marks: Array[float] = [x0]
	for st: Array in CityLayout.STATIONS:
		marks.append(float(st[1]) - CityLayout.PLATFORM_HALF)
		marks.append(float(st[1]) + CityLayout.PLATFORM_HALF)
	marks.append(x1)
	for k in marks.size() / 2:
		var a := marks[k * 2]
		var b := marks[k * 2 + 1]
		for s: float in [-1.0, 1.0]:
			var c := Vector3((a + b) * 0.5, y + 0.4, z + s * 4.2)
			bin.abox(Mats.flat, c, Vector3(b - a, 0.8, 0.2), conc * 1.1, Vector2.ZERO, true)
			abox(c, Vector3(b - a, 0.8, 0.2))
	for st: Array in CityLayout.STATIONS:
		_station(String(st[0]), float(st[1]), z)
	bin.instance(self)


func _station(title: String, x: float, z: float) -> void:
	var h := CityLayout.PLATFORM_HALF
	var y := CityLayout.PLATFORM_Y
	var conc := Color(0.34, 0.33, 0.32)
	for s: float in [-1.0, 1.0]:
		var c := Vector3(x, y - 0.5, z + s * 6.0)
		bin.abox(Mats.flat, c, Vector3(h * 2, 1.0, 5.2), conc, Vector2.ZERO, true)
		abox(c, Vector3(h * 2, 1.0, 5.2))
		bin.abox(Mats.glow, Vector3(x, y + 0.012, z + s * 3.75), Vector3(h * 2, 0.02, 0.18), Color(0.75, 0.6, 0.1) * 0.6)
		_fence_run(Vector3(x - h, y, z + s * 8.5), Vector3(x + h, y, z + s * 8.5), Color(0.1, 0.2, 0.35), 1.6)
		_fence_run(Vector3(x - h, y, z + s * 3.5), Vector3(x - h, y, z + s * 8.5), Color(0.1, 0.2, 0.35), 1.6)
		_fence_run(Vector3(x + h, y, z + s * 3.5), Vector3(x + h, y, z + s * 6.1), Color(0.1, 0.2, 0.35), 1.6)
		# Canopy.
		bin.abox(Mats.flat, Vector3(x, y + 3.6, z + s * 6.6), Vector3(h * 1.4, 0.15, 4.4), Color(0.12, 0.2, 0.32), Vector2.ZERO, true)
		for k in 5:
			var px := x - h * 0.6 + k * h * 0.3
			bin.abox(Mats.metal, Vector3(px, y + 1.8, z + s * 8.1), Vector3(0.16, 3.6, 0.16), Color(0.15, 0.25, 0.4))
			bin.abox(Mats.glow_hot, Vector3(px, y + 3.5, z + s * 6.2), Vector3(2.4, 0.06, 0.2), Color(0.95, 0.97, 1.0))
			if k % 2 == 1:
				_bench(Vector3(px + 3, y, z + s * 7.8), PI if s < 0 else 0.0)
		for k: float in [-0.42, 0.42]:
			omni(Vector3(x + h * k, y + 3.0, z + s * 6.0), Color(0.9, 0.95, 1.0), 2.0, 14, 120)
			label(title.to_upper(), Vector3(x + h * k, y + 2.6, z + s * 8.0), PI if s > 0 else 0.0, 0.6, Color.WHITE, 1.6, 110)
		# Stairs with a ramp for collision.
		var run := 17.0
		var z_s := z + s * 7.35
		var steps := 34
		for k in steps:
			var hh := y * (1.0 - float(k + 1) / (steps + 1))
			bin.abox(Mats.flat, Vector3(x + h + (k + 0.5) * run / steps, hh - 0.2, z_s), Vector3(run / steps, 0.45, 2.3), conc * (1.1 if k % 2 else 0.9), Vector2.ZERO, true)
		var ang := atan2(y - KERB, run)
		var bas := Basis(Vector3(0, 0, 1), -ang)
		var slope := Vector2(run, y - KERB).length()
		var up := bas * Vector3.UP
		collide(Transform3D(bas, Vector3(x + h + run * 0.5, (y + KERB) * 0.5, z_s) - up * 0.15), Vector3(slope + 0.3, 0.3, 2.3))
		for q: float in [-1.15, 1.15]:
			var rx := Transform3D(bas, Vector3(x + h + run * 0.5, (y + KERB) * 0.5, z_s + q) + up * 0.55)
			bin.box(Mats.metal, rx * Transform3D(Basis.IDENTITY, Vector3(0, 0.45, 0)), Vector3(slope, 0.07, 0.07), Color(0.1, 0.2, 0.35), Vector2.ZERO, true)
			bin.box(Mats.metal, rx, Vector3(slope, 0.05, 0.05), Color(0.1, 0.2, 0.35), Vector2.ZERO, true)
			collide(rx, Vector3(slope, 1.1, 0.06))
		bin.abox(Mats.glow_hot, Vector3(x + h + run + 0.4, 3.2, z_s), Vector3(0.12, 0.9, 1.8), Color(0.1, 0.3, 0.9))
		bin.abox(Mats.metal, Vector3(x + h + run + 0.4, 1.4, z_s + 1.1), Vector3(0.12, 2.8, 0.12), Color(0.2, 0.2, 0.2))
		label("TRAINS", Vector3(x + h + run + 0.5, 3.2, z_s), PI * 0.5, 0.5, Color.WHITE, 2.5, 140)


func _signals() -> void:
	var m := MeshBin.new()
	for i in range(2, 9):
		for j in range(2, 10):
			var n := Vector2i(i, j)
			var p := CityLayout.node_pos(n)
			for d: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
				if not CityLayout.has_edge(n, n + d):
					continue
				# Pole stands at the near left corner of the approach from n + d.
				var travel := Vector3(-d.x, 0, -d.y)
				var pos := p - travel * 6.2 + CityLayout.left_of(travel) * 5.6
				var axis := 0 if d.y == 0 else 1
				m.abox(Mats.metal, pos + Vector3(0, 1.6, 0), Vector3(0.12, 3.2, 0.12), Color(0.1, 0.1, 0.1))
				m.abox(Mats.flat, pos + Vector3(0, 3.1, 0), Vector3(0.34, 1.0, 0.34), Color(0.02, 0.02, 0.02), Vector2.ZERO, true)
				for c in 3:
					m.abox(Mats.signals[axis][(i + j) % 2][c], pos + Vector3(0, 2.8 + c * 0.3, 0) - travel * 0.16, Vector3(0.22, 0.22, 0.06) if axis == 1 else Vector3(0.06, 0.22, 0.22))
	m.instance(self, 0.0, false)


func _street_furniture() -> void:
	prop = MeshBin.new()
	for s in layout.bus_stops:
		var p: Vector3 = s.side
		var dir: Vector3 = s.dir
		var out := CityLayout.left_of(dir)
		var bas := Basis(dir, Vector3.UP, dir.cross(Vector3.UP))
		var xf := Transform3D(bas, p + out * 0.7 + Vector3(0, KERB, 0))
		# Local +Z = away from the road when dir x up = -left. Use explicit sign.
		var o := signf(bas.z.dot(out))
		prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 2.45, 0)), Vector3(4.2, 0.12, 1.5), Color(0.5, 0.05, 0.05), Vector2.ZERO, true)
		prop.box(Mats.glass, xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.25, o * 0.7)), Vector3(4.0, 2.2, 0.05), Color(0.5, 0.7, 0.8, 0.25))
		for x: float in [-2.0, 2.0]:
			prop.box(Mats.metal, xf * Transform3D(Basis.IDENTITY, Vector3(x, 1.2, o * 0.7)), Vector3(0.1, 2.4, 0.1), Color(0.2, 0.2, 0.2))
		prop.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(1.96, 1.3, 0)), Vector3(0.06, 1.8, 1.1), Color(0.8, 0.9, 1.0))
		prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(-0.3, 0.5, o * 0.45)), Vector3(3.0, 0.08, 0.4), Color(0.5, 0.05, 0.05), Vector2.ZERO, true)
		prop.box(Mats.metal, xf * Transform3D(Basis.IDENTITY, Vector3(3.6, 1.5, -o * 0.9)), Vector3(0.09, 3.0, 0.09), Color(0.3, 0.3, 0.3))
		prop.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(3.6, 3.0, -o * 0.9)), Vector3(0.08, 0.7, 0.7), Color(1, 0.1, 0.08))
		collide(xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.2, o * 0.7)), Vector3(4.0, 2.4, 0.1))
		omni(p + Vector3(0, 2.3, 0), Color(0.85, 0.92, 1.0), 1.6, 8, 80)
		var lb := label("N7  %s" % String(s.name).to_upper(), xf * Vector3(0, 2.75, 0), atan2(-out.x, -out.z), 0.36, Color(1, 1, 1), 1.6, 70)
		lb.double_sided = true
	for i in CityLayout.XS.size():
		for j in CityLayout.ZS.size():
			var p := CityLayout.node_pos(Vector2i(i, j))
			if i <= 8 and rng.randf() < 0.55 and j != CityLayout.RAIL_ROW:
				var q := p + Vector3(8.0, KERB, -8.0)
				if rng.randf() < 0.5:
					# Red phone box.
					var red := Color(0.6, 0.03, 0.03)
					prop.abox(Mats.flat, q + Vector3(0, 1.2, 0), Vector3(0.95, 2.4, 0.95), red)
					prop.abox(Mats.glow, q + Vector3(0, 1.3, 0), Vector3(0.7, 1.6, 0.98), Color(1, 0.85, 0.6) * 0.5)
					prop.abox(Mats.glow, q + Vector3(0, 1.3, 0), Vector3(0.98, 1.6, 0.7), Color(1, 0.85, 0.6) * 0.5)
					prop.abox(Mats.flat, q + Vector3(0, 2.45, 0), Vector3(1.05, 0.2, 1.05), red)
					abox(q + Vector3(0, 1.2, 0), Vector3(0.95, 2.4, 0.95))
				else:
					prop.cylinder(Mats.flat, q, 0.3, 0.33, 0.95, Color(0.05, 0.07, 0.06), 10)
					prop.cylinder(Mats.flat, q + Vector3(0, 0.95, 0), 0.36, 0.2, 0.15, Color(0.03, 0.03, 0.03), 10)
			if i < CityLayout.RIVER_COL and j < CityLayout.ZS.size() and j not in CityLayout.BRIDGE_ROWS and rng.randf() < 0.5:
				for k in 3:
					_tree(p + Vector3(28 + k * 22, KERB, 7.6), 0.75)
	prop.instance(self, 300.0, false)


func _shops() -> void:
	prop = MeshBin.new()
	for s in layout.shops:
		var xf := Transform3D(Basis(Vector3.UP, atan2(s.dir.x, s.dir.z)), s.pos + Vector3(0, KERB, 0))
		match s.type:
			"kebab":
				_kiosk(xf, Vector3(3.6, 2.5, 2.0), Color(0.75, 0.72, 0.65), Color(0.8, 0.1, 0.05), "BIG DAVE'S KEBABS", Color(1, 0.8, 0.3))
			"offy":
				_kiosk(xf, Vector3(3.2, 2.5, 2.0), Color(0.12, 0.25, 0.15), Color(0.1, 0.5, 0.2), "24H OFFY", Color(0.3, 1, 0.4))
			"taxi":
				prop.box(Mats.metal, xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.5, 0)), Vector3(0.12, 3.0, 0.12), Color(0.1, 0.1, 0.1))
				prop.box(Mats.glow_hot, xf * Transform3D(Basis.IDENTITY, Vector3(0, 3.1, 0)), Vector3(1.5, 0.5, 0.25), Color(1, 0.6, 0.08))
				label("TAXI", xf * Vector3(0, 3.1, 0.15), xf.basis.get_euler().y, 0.42, Color(0.05, 0.05, 0.05), 1.0, 100)
				omni(xf * Vector3(0, 3, 1), Color(1, 0.65, 0.2), 2.0, 9)
			"atm", "ticket":
				var c := Color(0.1, 0.2, 0.55) if s.type == "atm" else Color(0.75, 0.45, 0.05)
				prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.95, 0)), Vector3(0.9, 1.9, 0.6), c)
				prop.box(Mats.glow_hot, xf * Transform3D(Basis.IDENTITY, Vector3(0, 1.35, 0.31)), Vector3(0.5, 0.35, 0.02), Color(0.3, 0.8, 1))
				prop.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(0, 2.05, 0)), Vector3(1.0, 0.3, 0.65), c * 2.0)
				label("CASH" if s.type == "atm" else "TICKETS", xf * Vector3(0, 2.05, 0.34), xf.basis.get_euler().y, 0.22, Color.WHITE, 2.0, 60)
				collide(xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.95, 0)), Vector3(0.9, 1.9, 0.6))
	prop.instance(self, 260.0, false)


func _kiosk(xf: Transform3D, s: Vector3, wall: Color, trim: Color, text: String, neon: Color) -> void:
	prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, 0.5, 0)), Vector3(s.x, 1.0, s.z), wall)
	prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, s.y * 0.5, -s.z * 0.45)), Vector3(s.x, s.y, 0.1), wall)
	for q: float in [-1.0, 1.0]:
		prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(q * s.x * 0.48, s.y * 0.5, 0)), Vector3(0.12, s.y, s.z), wall)
	prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(0, s.y, 0.15)), Vector3(s.x + 0.2, 0.15, s.z + 0.8), trim, Vector2.ZERO, true)
	prop.box(Mats.glow, xf * Transform3D(Basis.IDENTITY, Vector3(0, s.y - 0.12, -0.2)), Vector3(s.x * 0.8, 0.05, 0.2), Color(1, 0.95, 0.8))
	for k in 8:
		prop.box(Mats.flat, xf * Transform3D(Basis.IDENTITY, Vector3(-s.x * 0.4 + k * s.x * 0.115, 1.6, -s.z * 0.36)), Vector3(0.25, 0.4, 0.15), Color.from_hsv(rng.randf(), 0.7, 0.6))
	label(text, xf * Vector3(0, s.y + 0.35, s.z * 0.5 + 0.4), xf.basis.get_euler().y, 0.42, neon, 2.6, 130)
	omni(xf * Vector3(0, 2.0, s.z * 0.7), Color(1, 0.85, 0.6), 2.4, 9)
	collide(xf * Transform3D(Basis.IDENTITY, Vector3(0, s.y * 0.5, 0)), Vector3(s.x, s.y, s.z))


func _outskirts() -> void:
	# Invisible walls and a tree belt round the map.
	var xs := CityLayout.XS
	var zs := CityLayout.ZS
	var m := 26.0
	var X0 := xs[0] - m; var X1: float = xs[-1] + m; var Z0 := zs[0] - m; var Z1: float = zs[-1] + m
	abox(Vector3(X0, 10, (Z0 + Z1) * 0.5), Vector3(2, 40, Z1 - Z0))
	abox(Vector3(X1, 10, (Z0 + Z1) * 0.5), Vector3(2, 40, Z1 - Z0))
	abox(Vector3((X0 + X1) * 0.5, 10, Z0), Vector3(X1 - X0, 40, 2))
	abox(Vector3((X0 + X1) * 0.5, 10, Z1), Vector3(X1 - X0, 40, 2))
	for k in 700:
		var side := rng.randi_range(0, 3)
		var f := rng.randf()
		var out := rng.randf_range(4, 90)
		var p: Vector3
		match side:
			0: p = Vector3(X0 - out, 0, lerpf(Z0 - 60, Z1 + 60, f))
			1: p = Vector3(X1 + out, 0, lerpf(Z0 - 60, Z1 + 60, f))
			2: p = Vector3(lerpf(X0, X1, f), 0, Z0 - out)
			_: p = Vector3(lerpf(X0, X1, f), 0, Z1 + out)
		if p.x > 275 and p.x < 385:
			continue
		_tree(p, rng.randf_range(1.3, 2.4))


# ---------------------------------------------------------------- multimeshes

func _tree(p: Vector3, s: float) -> void:
	trees.append(Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(s, s * rng.randf_range(0.85, 1.25), s)), p))


func _multimesh(mesh: Mesh, xfs: Array, range_end: float, shadow: bool, colors: Array = []) -> void:
	# Split in tiles, so that culling works.
	var tiles := {}
	for k in xfs.size():
		var o: Vector3 = (xfs[k] as Transform3D).origin
		var key := Vector2i(floori(o.x / 240.0), floori(o.z / 240.0))
		if not tiles.has(key):
			tiles[key] = []
		tiles[key].append(k)
	for key: Vector2i in tiles:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = not colors.is_empty()
		mm.mesh = mesh
		var origin := Vector3((key.x + 0.5) * 240.0, 0, (key.y + 0.5) * 240.0)
		mm.instance_count = tiles[key].size()
		for q in mm.instance_count:
			var t: Transform3D = xfs[tiles[key][q]]
			t.origin -= origin
			mm.set_instance_transform(q, t)
			if mm.use_colors:
				mm.set_instance_color(q, colors[tiles[key][q]])
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.position = origin
		if range_end > 0.0:
			mi.visibility_range_end = range_end
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)


func _tree_meshes() -> void:
	var r := RandomNumberGenerator.new()
	r.seed = 5
	var m := MeshBin.new()
	m.cylinder(Mats.flat, Vector3.ZERO, 0.17, 0.09, 2.6, Color(0.16, 0.11, 0.08), 7, false)
	for k in 7:
		var a := TAU * k / 6.0
		var c := Vector3(cos(a) * 0.85, 3.0 + 0.35 * sin(k * 2.6), sin(a) * 0.85) if k < 6 else Vector3(0, 4.0, 0)
		_blob(m, c, 1.05 if k < 6 else 1.2, Color(0.09, 0.17, 0.06).lerp(Color(0.16, 0.2, 0.07), r.randf()), r)
	_multimesh(m.commit(), trees, 420.0, true)


func _blob(m: MeshBin, c: Vector3, rad: float, col: Color, r: RandomNumberGenerator) -> void:
	var rings := 4
	var seg := 7
	var pts := []
	for a in rings + 1:
		var row := []
		for b in seg:
			var th := PI * a / rings
			var ph := TAU * (b + 0.5 * (a % 2)) / seg
			row.append(c + Vector3(sin(th) * cos(ph), cos(th) * 0.85, sin(th) * sin(ph)) * rad * r.randf_range(0.86, 1.1))
		pts.append(row)
	for a in rings:
		for b in seg:
			var n := (b + 1) % seg
			var shade := col * lerpf(1.35, 0.55, float(a) / rings)
			m.tri(Mats.flat, pts[a][b], pts[a][n], pts[a + 1][b], shade)
			m.tri(Mats.flat, pts[a][n], pts[a + 1][n], pts[a + 1][b], shade)


func _lamp_meshes() -> void:
	var m := MeshBin.new()
	var c := Color(0.13, 0.14, 0.15)
	m.cylinder(Mats.metal, Vector3.ZERO, 0.09, 0.06, 6.0, c, 6, false)
	m.abox(Mats.metal, Vector3(0, 6.0, -0.75), Vector3(0.08, 0.08, 1.6), c, Vector2.ZERO, true)
	m.abox(Mats.metal, Vector3(0, 6.0, -1.5), Vector3(0.3, 0.13, 0.75), c)
	var warm := Color(1.0, 0.62, 0.28)
	m.abox(Mats.glow_hot, Vector3(0, 5.91, -1.5), Vector3(0.24, 0.05, 0.62), warm, Vector2.ZERO, true)
	var xfs := []
	var pools := []
	var cols := []
	var q := MeshBin.new()
	q.quad(Mats.pool, Vector3(-9, 0, 9), Vector3(-9, 0, -9), Vector3(9, 0, -9), Vector3(9, 0, 9))
	for p in lamps:
		var n := CityLayout.nearest_node(p)
		var np := CityLayout.node_pos(n)
		var d := Vector3(np.x - p.x, 0, 0) if absf(absf(np.x - p.x) - 5.7) < 0.1 else Vector3(0, 0, np.z - p.z)
		if absf(d.length() - 5.7) > 0.2:
			d = Vector3(-1, 0, 0)
		var yaw := atan2(-d.x, -d.z)
		xfs.append(Transform3D(Basis(Vector3.UP, yaw), p))
		pools.append(Transform3D(Basis.IDENTITY, p + d.normalized() * 1.5 + Vector3(0, KERB + 0.05, 0)))
		cols.append(warm if p.x < 330 else Color(1.0, 0.75, 0.48))
	_multimesh(m.commit(), xfs, 520.0, false)
	_multimesh(q.commit(), pools, 700.0, false, cols)
