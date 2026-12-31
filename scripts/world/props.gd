class_name Props
extends RefCounted
## Procedural prop library. Meshes are cached and made for MultiMesh use (1 to 4 surfaces).
## Origin = on the ground at the centre, +Z = front. offy_front and atm have their back at z = -depth / 2.
## satellite_dish has its origin at the wall mount (wall plane z = 0, no ground).
## 2 m pieces (railings, walls, fences) run from x = -1 to x = +1 and tile.

const BLACK := Color(0.045, 0.047, 0.055)
const INK := Color(0.004, 0.004, 0.004)      # black print on a lit panel (glow material)
const DARK := Color(0.13, 0.135, 0.15)
const STEEL := Color(0.5, 0.52, 0.55)
const GALV := Color(0.62, 0.64, 0.66)
const WHITE := Color(0.88, 0.88, 0.85)
const RED := Color(0.66, 0.05, 0.045)
const GREEN := Color(0.06, 0.2, 0.13)
const WOOD := Color(0.42, 0.27, 0.16)

static var F: Material     # flat
static var MT: Material    # metal
static var GS: Material    # glass
static var GL: Material    # glow (colours from _g)
static var _meshes: Dictionary = {}
static var _meta: Dictionary = {}
static var _shapes: Dictionary = {}


# ------------------------------------------------------------------ API

static func mesh(name: String) -> Mesh:
	if _meshes.has(name):
		return _meshes[name]
	if not _table().has(name):
		push_error("Props: unknown prop " + name)
		return null
	_init_mats()
	var b := PB.new()
	var me: GDScript = Props
	me.call("_p_" + name, b)
	var m := b.commit()
	m.resource_name = name
	_meshes[name] = m
	return m


static func shapes(name: String) -> Array:
	if _shapes.has(name):
		return _shapes[name]
	var out := []
	for s: Array in _table().get(name, [0, false, [], {}])[2]:
		var xf := Transform3D(Basis.IDENTITY, Vector3(s[1], s[2], s[3]))
		if s[0] == "b":      # centre x, y, z, size x, y, z
			var q := BoxShape3D.new()
			q.size = Vector3(s[4], s[5], s[6])
			out.append([q, xf])
		else:                # "c": centre x, y, z, radius, height
			var q := CylinderShape3D.new()
			q.radius = s[4]
			q.height = s[5]
			out.append([q, xf])
	_shapes[name] = out
	return out


static func view_range(name: String) -> float:
	return float(_table().get(name, [100.0])[0])


static func casts_shadow(name: String) -> bool:
	return _table().get(name, [0, false])[1]


static func names() -> PackedStringArray:
	return PackedStringArray(_table().keys())


static func light(name: String) -> Dictionary:
	return _table().get(name, [0, false, [], {}])[3]


static func _l(x: float, y: float, z: float, col: Color, energy: float, rng: float) -> Dictionary:
	return {offset = Vector3(x, y, z), color = col, energy = energy, range = rng}


## name -> [view range, shadow, shapes, light]
static func _table() -> Dictionary:
	if not _meta.is_empty():
		return _meta
	var sodium := Color(1.0, 0.68, 0.36)
	var warm := Color(1.0, 0.8, 0.55)
	var cool := Color(0.85, 0.93, 1.0)
	var no := {}
	_meta = {
		"lamp_main": [320, true, [["c", 0, 3.7, 0, 0.12, 7.4]], _l(0, 7.1, 1.9, sodium, 5.0, 14.0)],
		"lamp_street": [260, true, [["c", 0, 2.9, 0, 0.1, 5.8]], _l(0, 5.65, 1.15, sodium, 4.2, 11.0)],
		"lamp_old": [220, true, [["c", 0, 2, 0, 0.14, 4]], _l(0, 3.65, 0, Color(1.0, 0.76, 0.45), 3.2, 9.0)],
		"lamp_prom": [240, true, [["c", 0, 2.3, 0, 0.14, 4.6]], _l(0, 4.1, 0, Color(1.0, 0.9, 0.72), 3.8, 11.0)],
		"belisha": [180, true, [["c", 0, 1.4, 0, 0.08, 2.8]], _l(0, 2.75, 0, Color(1.0, 0.55, 0.08), 1.6, 6.0)],

		"tree_plane": [420, true, [["c", 0, 2, 0, 0.32, 4]], no],
		"tree_birch": [340, true, [["c", 0, 1.5, 0, 0.16, 3]], no],
		"tree_oak": [450, true, [["c", 0, 1.5, 0, 0.55, 3]], no],
		"tree_pine": [420, true, [["c", 0, 1.5, 0, 0.25, 3]], no],
		"tree_palm": [380, true, [["c", 0.05, 1.5, 0, 0.22, 3]], no],
		"tree_small": [220, true, [["c", 0, 0.8, 0, 0.12, 1.6]], no],
		"bush": [130, true, [], no],
		"hedge_1m": [180, true, [["b", 0, 0.45, 0, 1, 0.9, 0.5]], no],
		"flowers": [60, false, [], no],
		"reeds": [90, false, [], no],
		"grass_tuft": [50, false, [], no],

		"bench": [90, true, [["b", 0, 0.4, 0, 1.8, 0.8, 0.55]], no],
		"bench_park": [90, true, [["b", 0, 0.42, 0, 1.7, 0.84, 0.6]], no],
		"bin": [90, true, [["c", 0, 0.5, 0, 0.28, 1.0]], no],
		"bin_wheelie": [80, true, [["b", 0, 0.53, 0, 0.56, 1.06, 0.66]], no],
		"bin_dumpster": [120, true, [["b", 0, 0.66, 0, 1.4, 1.32, 1.05]], no],
		"bins_bags": [80, true, [["b", 0, 0.25, 0, 1.3, 0.5, 0.8]], no],
		"skip": [140, true, [["b", 0, 0.62, 0, 3.4, 1.24, 1.7]], no],
		"post_box": [120, true, [["c", 0, 0.8, 0, 0.25, 1.6]], no],
		"phone_box": [180, true, [["b", 0, 1.25, 0, 0.94, 2.5, 0.94]], _l(0, 1.9, 0.9, warm, 1.2, 4.0)],
		"bollard": [80, true, [["c", 0, 0.5, 0, 0.09, 1.0]], no],
		"bollard_stone": [80, true, [["c", 0, 0.42, 0, 0.17, 0.84]], no],
		"parking_meter": [80, true, [["c", 0, 0.7, 0, 0.09, 1.4]], no],
		"bus_shelter": [200, true, [["b", 0, 1.25, -0.68, 4.2, 2.5, 0.08], ["b", 2.06, 1.25, -0.05, 0.12, 2.5, 1.3], ["b", 0, 2.45, 0, 4.2, 0.12, 1.5], ["b", -0.6, 0.5, -0.4, 2.2, 0.1, 0.32]], _l(0, 2.2, 0.1, cool, 2.2, 6.0)],
		"bus_pole": [130, true, [["c", 0, 1.4, 0, 0.06, 2.8]], no],
		"taxi_sign": [160, true, [["c", 0, 1.4, 0, 0.08, 2.8]], _l(0, 2.6, 0.5, Color(1.0, 0.72, 0.2), 1.0, 4.0)],
		"atm": [110, false, [["b", 0, 1.1, 0, 0.9, 2.2, 0.3]], _l(0, 1.6, 0.7, Color(0.5, 0.75, 1.0), 1.0, 3.5)],
		"ticket_machine": [110, true, [["b", 0, 0.9, 0, 0.8, 1.8, 0.55]], _l(0, 1.4, 0.7, Color(0.6, 0.8, 1.0), 0.7, 3.0)],
		"kebab_van": [260, true, [["b", 0.1, 1.45, 0, 4.4, 2.3, 2.1]], _l(0.55, 2.1, 1.7, Color(1.0, 0.72, 0.4), 3.6, 8.0)],
		"offy_front": [240, true, [["b", -1.05, 1.5, 0, 1.1, 3.0, 0.8], ["b", 1.05, 1.5, 0, 1.1, 3.0, 0.8], ["b", 0, 1.5, -0.3, 1.0, 3.0, 0.2]], _l(0, 2.3, 1.3, Color(1.0, 0.82, 0.62), 3.0, 7.0)],
		"newspaper_stand": [90, true, [["b", 0, 0.6, 0, 1.0, 1.2, 0.55]], no],
		"a_board": [60, false, [["b", 0, 0.5, 0, 0.6, 1.0, 0.5]], no],
		"cafe_table": [90, true, [["c", 0, 0.37, 0, 0.36, 0.74]], no],
		"planter": [100, true, [["b", 0, 0.28, 0, 1.4, 0.56, 0.55]], no],
		"bike_rack": [80, true, [["b", 0, 0.4, 0, 1.7, 0.8, 0.5]], no],
		"cable_box": [90, true, [["b", 0, 0.62, 0, 0.8, 1.24, 0.38]], no],
		"manhole": [45, false, [], no],
		"drain": [45, false, [], no],
		"road_cone": [90, true, [["c", 0, 0.36, 0, 0.16, 0.72]], no],
		"barrier": [110, true, [["b", 0, 0.5, 0, 2.0, 1.0, 0.4]], no],
		"scaffold": [260, true, [["b", 0, 2.0, 0, 6.0, 0.1, 1.2], ["b", 0, 4.0, 0, 6.0, 0.1, 1.2], ["c", -3, 3, 0.6, 0.06, 6], ["c", 0, 3, 0.6, 0.06, 6], ["c", 3, 3, 0.6, 0.06, 6]], no],
		"road_sign_give": [130, true, [["c", 0, 1.3, 0, 0.05, 2.6]], no],
		"road_sign_30": [130, true, [["c", 0, 1.3, 0, 0.05, 2.6]], no],
		"street_sign": [90, true, [["b", 0, 0.5, 0, 1.1, 1.0, 0.1]], no],
		"signpost_tourist": [120, true, [["c", 0, 1.6, 0, 0.08, 3.2]], no],
		"traffic_mirror": [100, true, [["c", 0, 1.3, 0, 0.05, 2.6]], no],
		"cctv_pole": [150, true, [["c", 0, 2.5, 0, 0.1, 5.0]], no],

		"railing_iron": [120, true, [["b", 0, 0.6, 0, 2, 1.2, 0.08]], no],
		"railing_sea": [150, true, [["b", 0, 0.58, 0, 2, 1.16, 0.12]], no],
		"guard_rail": [170, true, [["b", 0, 0.4, 0, 2, 0.8, 0.25]], no],
		"fence_wood": [160, true, [["b", 0, 0.8, 0, 2, 1.6, 0.1]], no],
		"fence_low": [100, true, [["b", 0, 0.45, 0, 2, 0.9, 0.08]], no],
		"wall_brick": [170, true, [["b", 0, 0.45, 0, 2, 0.9, 0.24]], no],
		"wall_garden": [140, true, [["b", 0, 0.3, 0, 2, 0.6, 0.24]], no],
		"fence_chain": [130, false, [["b", 0, 1.1, 0, 2, 2.2, 0.06]], no],
		"river_wall_top": [200, true, [["b", 0, 0.45, 0, 2, 0.9, 0.4]], no],

		"shed": [180, true, [["b", 0, 1.05, 0, 2.4, 2.1, 1.8]], no],
		"greenhouse": [160, true, [["b", 0, 1.0, 0, 1.9, 2.0, 2.5]], no],
		"trampoline": [130, true, [["c", 0, 0.4, 0, 1.5, 0.8]], no],
		"washing_line": [90, true, [["c", 0, 1.0, 0, 0.05, 2.0]], no],
		"bbq": [70, true, [["b", 0, 0.5, 0, 0.6, 1.0, 0.5]], no],
		"garden_gnome": [45, false, [], no],
		"swing_set": [140, true, [["c", -1.55, 1.1, 0, 0.12, 2.2], ["c", 1.55, 1.1, 0, 0.12, 2.2]], no],
		"slide": [140, true, [["b", 0, 0.85, -0.9, 0.7, 1.7, 0.9], ["b", 0, 0.4, 0.5, 0.6, 0.8, 1.9]], no],
		"seesaw": [100, true, [["b", 0, 0.35, 0, 2.6, 0.3, 0.3]], no],
		"bird_bath": [70, true, [["c", 0, 0.45, 0, 0.3, 0.9]], no],
		"satellite_dish": [120, false, [], no],
		"gate_garden": [90, true, [["b", 0, 0.5, 0, 1.2, 1.0, 0.08]], no],
		"basketball_hoop": [140, true, [["c", 0, 1.6, -0.6, 0.09, 3.2]], no],

		"ac_unit": [220, true, [["b", 0, 0.5, 0, 1.3, 1.0, 0.9]], no],
		"vent": [160, true, [["c", 0, 0.5, 0, 0.25, 1.0]], no],
		"water_tank": [320, true, [["c", 0, 1.9, 0, 1.15, 3.8]], no],
		"antenna": [260, true, [["c", 0, 2, 0, 0.06, 4]], no],
		"skylight": [180, true, [["b", 0, 0.35, 0, 1.6, 0.7, 1.2]], no],
		"chimney": [320, true, [["b", 0, 0.75, 0, 1.2, 1.5, 0.6]], no],
		"roof_door": [260, true, [["b", 0, 1.25, 0, 2.2, 2.5, 2.4]], _l(0, 2.2, 1.6, warm, 1.4, 4.5)],

		"container_red": [380, true, [["b", 0, 1.3, 0, 6.1, 2.6, 2.44]], no],
		"container_blue": [380, true, [["b", 0, 1.3, 0, 6.1, 2.6, 2.44]], no],
		"container_green": [380, true, [["b", 0, 1.3, 0, 6.1, 2.6, 2.44]], no],
		"container_grey": [380, true, [["b", 0, 1.3, 0, 6.1, 2.6, 2.44]], no],
		"pallet": [80, true, [["b", 0, 0.07, 0, 1.2, 0.14, 1.0]], no],
		"barrel": [100, true, [["c", 0, 0.44, 0, 0.3, 0.88]], no],
		"crate": [110, true, [["b", 0, 0.5, 0, 1.0, 1.0, 1.0]], no],
		"tyre_stack": [100, true, [["c", 0, 0.44, 0, 0.34, 0.88]], no],
		"fork_lift": [180, true, [["b", 0, 0.65, -0.35, 1.1, 1.3, 1.9], ["b", 0, 1.05, 0.72, 0.9, 2.1, 0.25]], no],
		"cable_drum": [130, true, [["b", 0, 0.7, 0, 1.0, 1.4, 1.2]], no],
		"bollard_ship": [130, true, [["c", 0, 0.32, 0, 0.26, 0.64]], no],

		"beach_hut": [280, true, [["b", 0, 1.3, 0, 2.0, 2.6, 2.2]], no],
		"beach_hut_b": [280, true, [["b", 0, 1.3, 0, 2.0, 2.6, 2.2]], no],
		"beach_hut_c": [280, true, [["b", 0, 1.3, 0, 2.0, 2.6, 2.2]], no],
		"deck_chair": [70, true, [["b", 0, 0.3, 0, 0.6, 0.6, 0.9]], no],
		"parasol": [130, true, [["c", 0, 1.1, 0, 0.05, 2.2]], no],
		"rowing_boat": [170, true, [["b", 0, 0.28, 0, 1.3, 0.56, 3.6]], no],
		"buoy": [260, true, [["c", 0, 0.5, 0, 0.75, 1.6]], _l(0, 2.75, 0, Color(1.0, 0.12, 0.08), 1.0, 6.0)],
		"sailing_boat": [450, true, [["b", 0, 0.3, 0, 2.0, 1.2, 6.4]], _l(0, 1.5, 0.3, warm, 0.7, 4.0)],
		"rock": [140, true, [["b", 0, 0.28, 0, 1.0, 0.56, 0.8]], no],
		"rock_big": [300, true, [["b", 0, 0.85, 0, 2.6, 1.7, 2.0]], no],
		"lifeguard_tower": [260, true, [["b", 0, 1.3, -0.1, 1.9, 2.6, 1.7]], no],

		"picnic_table": [110, true, [["b", 0, 0.38, 0, 1.8, 0.76, 1.5]], no],
		"bandstand": [350, true, [["c", 0, 0.3, 0, 3.3, 0.6], ["c", 2.77, 1.9, 1.15, 0.09, 2.7], ["c", 1.15, 1.9, 2.77, 0.09, 2.7], ["c", -1.15, 1.9, 2.77, 0.09, 2.7], ["c", -2.77, 1.9, 1.15, 0.09, 2.7], ["c", -2.77, 1.9, -1.15, 0.09, 2.7], ["c", -1.15, 1.9, -2.77, 0.09, 2.7], ["c", 1.15, 1.9, -2.77, 0.09, 2.7], ["c", 2.77, 1.9, -1.15, 0.09, 2.7]], _l(0, 3.1, 0, warm, 3.0, 8.0)],
		"tombstone": [90, true, [["b", 0, 0.5, 0, 0.7, 1.0, 0.2]], no],
		"tombstone_cross": [100, true, [["b", 0, 0.7, 0, 0.6, 1.4, 0.3]], no],
		"statue": [260, true, [["b", 0, 0.9, 0, 1.5, 1.8, 1.5], ["c", 0, 2.8, 0, 0.4, 2.0]], no],
		"log": [100, true, [["b", 0, 0.24, 0, 2.4, 0.48, 0.48]], no],
	}
	return _meta


static func _init_mats() -> void:
	if F != null:
		return
	Mats.setup()
	F = Mats.flat
	MT = Mats.metal
	GS = Mats.glass
	GL = Mats.glow_hot


## Glow colour for GL: linear colour * e, e up to 3.2. Below 2 = panels and screens, which must stay readable.
static func _g(r: float, g: float, bl: float, e: float) -> Color:
	var k := (e if e >= 2.0 else e * 0.42) / 3.2
	return Color(minf(r * k, 1.0), minf(g * k, 1.0), minf(bl * k, 1.0))


static func _v(x: float, y: float, z: float) -> Vector3:
	return Vector3(x, y, z)


# ------------------------------------------------------------------ builder

class PB extends MeshBin:

	## As in MeshBin, but the UV follows the main plane of the triangle.
	func tri(mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, col := Color.WHITE, extra := Vector2.ZERO) -> void:
		super.tri(mat, p0, p1, p2, col, extra)
		var bu := _bucket(mat)
		var k := bu.v.size() - 3
		var n := bu.n[k].abs()
		for q in range(k, k + 3):
			var v := bu.v[q]
			bu.uv[q] = Vector2(v.x, v.z) if n.y > maxf(n.x, n.z) else (Vector2(v.z, v.y) if n.x > n.z else Vector2(v.x, v.y))

	## Box: centre x, bottom y, centre z, size.
	func bx(m: Material, x: float, y: float, z: float, w: float, h: float, d: float, col: Color) -> void:
		abox(m, Vector3(x, y + h * 0.5, z), Vector3(w, h, d), col, Vector2.ZERO, y > 0.75)

	## Bevelled box: vertical edges and the top edge are cut.
	func bv(m: Material, x: float, y: float, z: float, w: float, h: float, d: float, c: float, col: Color, xf := Transform3D.IDENTITY, bottom := false) -> void:
		var hw := w * 0.5
		var hd := d * 0.5
		var low: Array[Vector2] = [Vector2(-hw + c, hd), Vector2(hw - c, hd), Vector2(hw, hd - c), Vector2(hw, -hd + c), Vector2(hw - c, -hd), Vector2(-hw + c, -hd), Vector2(-hw, -hd + c), Vector2(-hw, hd - c)]
		var o := Vector3(x, y, z)
		var ty := h - c
		var top: Array[Vector3] = []
		var bot: Array[Vector3] = []
		for k in 8:
			var a := low[k]
			var e := low[(k + 1) % 8]
			var i0 := a - a.sign() * c * 0.9
			var i1 := e - e.sign() * c * 0.9
			var v0 := xf * (o + Vector3(a.x, 0, a.y))
			var v1 := xf * (o + Vector3(a.x, ty, a.y))
			var v2 := xf * (o + Vector3(e.x, ty, e.y))
			var v3 := xf * (o + Vector3(e.x, 0, e.y))
			var t0 := xf * (o + Vector3(i0.x, h, i0.y))
			var t1 := xf * (o + Vector3(i1.x, h, i1.y))
			quad(m, v0, v1, v2, v3, col, Vector2.ZERO, Vector2(a.distance_to(e), ty))
			quad(m, v1, t0, t1, v2, col, Vector2.ZERO, Vector2(a.distance_to(e), c))
			top.append(t0); bot.append(v0)
		for k in range(1, 7):
			tri(m, top[0], top[k + 1], top[k], col)
			if bottom:
				tri(m, bot[0], bot[k], bot[k + 1], col)

	## Quad with a colour at the bottom and one at the top.
	func gq(m: Material, bl: Vector3, tl: Vector3, tr: Vector3, br: Vector3, c0: Color, c1: Color, uv1 := Vector2.ONE) -> void:
		quad(m, bl, tl, tr, br, c0, Vector2.ZERO, uv1)
		var c := _bucket(m).c
		var k := c.size() - 4
		c[k + 1] = c1; c[k + 2] = c1

	## Both sides.
	func quad2(m: Material, bl: Vector3, tl: Vector3, tr: Vector3, br: Vector3, col: Color) -> void:
		quad(m, bl, tl, tr, br, col)
		quad(m, br, tr, tl, bl, col)

	func tri2(m: Material, a: Vector3, bb: Vector3, c: Vector3, col: Color) -> void:
		tri(m, a, bb, c, col)
		tri(m, a, c, bb, col)

	## Oriented box from p to q.
	func bar(m: Material, p: Vector3, q: Vector3, w: float, h: float, col: Color) -> void:
		if maxf(w, h) < 0.0135:      # wire
			rod(m, p, q, w * 0.6, col, 3)
			return
		var z := (q - p).normalized()
		var up := Vector3.UP if absf(z.y) < 0.95 else Vector3.BACK
		var x := up.cross(z).normalized()
		box(m, Transform3D(Basis(x, z.cross(x), z), (p + q) * 0.5), Vector3(w, h, p.distance_to(q)), col, Vector2.ZERO, true)
		_grain(m, 6)

	## Plank: box with the texture grain (V) along its longest side. y = bottom.
	func pl(m: Material, x: float, y: float, z: float, w: float, h: float, d: float, col: Color) -> void:
		abox(m, Vector3(x, y + h * 0.5, z), Vector3(w, h, d), col, Vector2.ZERO, true)
		_grain(m, 6)

	func _grain(m: Material, quads: int) -> void:
		var bu := _bucket(m)
		var n := bu.uv.size()
		var o := Vector2(fmod(n * 0.0173, 1.0), fmod(n * 0.0337, 1.0))
		for q in quads:
			var k := n - 4 * (q + 1)
			var e := (bu.uv[k + 2] - bu.uv[k]).abs()
			for i in 4:
				var u := bu.uv[k + i]
				bu.uv[k + i] = (Vector2(u.y, u.x) if e.x > e.y else u) + o

	## Smooth tube through points. UV in metres.
	func tube(m: Material, pts: Array, radii: Array, sides: int, col: Color, cap := false, cols := []) -> void:
		var bu := _bucket(m)
		var n := pts.size()
		var t0: Vector3 = (pts[1] - pts[0]).normalized()
		var x := (Vector3.RIGHT if absf(t0.x) < 0.9 else Vector3.BACK)
		x = (x - t0 * x.dot(t0)).normalized()
		var base := bu.v.size()
		var len := 0.0
		var urep := maxf(0.25, TAU * float(radii[0]))
		for j in n:
			var t: Vector3
			if j == 0: t = t0
			elif j == n - 1: t = (pts[j] - pts[j - 1]).normalized()
			else: t = ((pts[j] - pts[j - 1]).normalized() + (pts[j + 1] - pts[j]).normalized()).normalized()
			x = (x - t * x.dot(t)).normalized()
			var y := t.cross(x)
			if j > 0:
				len += pts[j].distance_to(pts[j - 1])
			for k in sides + 1:
				var a := TAU * k / sides
				var d := x * cos(a) + y * sin(a)
				bu.v.append(pts[j] + d * float(radii[j]))
				bu.n.append(d)
				bu.uv.append(Vector2(urep * k / sides, len))
				bu.uv2.append(Vector2.ZERO)
				bu.c.append(cols[j] if cols.size() > j else col)
		for j in n - 1:
			for k in sides:
				var p := base + j * (sides + 1) + k
				var q := p + sides + 1
				for i: int in [p, q, q + 1, p, q + 1, p + 1]:
					bu.i.append(i)
		if cap:
			var e: Vector3 = pts[n - 1]
			var o := base + (n - 1) * (sides + 1)
			for k in sides:
				tri(m, e, bu.v[o + k + 1], bu.v[o + k], col)
			o = base
			for k in sides:
				tri(m, pts[0], bu.v[o + k], bu.v[o + k + 1], col)

	func rod(m: Material, p: Vector3, q: Vector3, r: float, col: Color, sides := 6, cap := false) -> void:
		tube(m, [p, q], [r, r], sides, col, cap)

	## Surface of revolution. prof = [r, y, r, y, ...] from the bottom up.
	func lathe(m: Material, xf: Transform3D, prof: Array, sides: int, col: Color, cols := []) -> void:
		var bu := _bucket(m)
		var n := prof.size() / 2
		for j in n - 1:
			var r0 := float(prof[j * 2]); var y0 := float(prof[j * 2 + 1])
			var r1 := float(prof[j * 2 + 2]); var y1 := float(prof[j * 2 + 3])
			var nr := Vector2(y1 - y0, r0 - r1).normalized()
			var c: Color = cols[j] if cols.size() > j else col
			var k0 := bu.v.size()
			for k in sides + 1:
				var a := TAU * k / sides
				var d := Vector3(cos(a), 0, -sin(a))
				var nor := (xf.basis * (d * nr.x + Vector3.UP * nr.y)).normalized()
				for e in 2:
					var r := r0 if e == 0 else r1
					bu.v.append(xf * (d * r + Vector3.UP * (y0 if e == 0 else y1)))
					bu.n.append(nor); bu.c.append(c); bu.uv2.append(Vector2.ZERO)
					bu.uv.append(Vector2(a * maxf(r0, r1), y0 if e == 0 else y1))
			for k in sides:
				var p := k0 + k * 2
				if r0 > 0.0001:
					bu.i.append(p); bu.i.append(p + 3); bu.i.append(p + 2)
				if r1 > 0.0001:
					bu.i.append(p); bu.i.append(p + 1); bu.i.append(p + 3)

	func lat(m: Material, x: float, y: float, z: float, prof: Array, sides: int, col: Color, cols := []) -> void:
		lathe(m, Transform3D(Basis.IDENTITY, Vector3(x, y, z)), prof, sides, col, cols)

	func ball(m: Material, c: Vector3, r: float, sides: int, rings: int, col: Color, sq := 1.0) -> void:
		var p := []
		for j in rings + 1:
			var a := PI * j / rings
			p.append(maxf(0.0, r * sin(a)) if j > 0 and j < rings else 0.0)
			p.append(-r * cos(a) * sq)
		lat(m, c.x, c.y, c.z, p, sides, col)

	## Polygon in local XY (counter-clockwise seen from +Z), thickness along Z.
	func ext(m: Material, xf: Transform3D, poly: PackedVector2Array, depth: float, col: Color, side_col := Color(-1, 0, 0), back := true) -> void:
		var sc := col if side_col.r < 0.0 else side_col
		var z := depth * 0.5
		var idx := Geometry2D.triangulate_polygon(poly)
		var flip := Geometry2D.is_polygon_clockwise(poly)
		for t in range(0, idx.size(), 3):
			var a := poly[idx[t]]; var e := poly[idx[t + 1]]; var c := poly[idx[t + 2]]
			if (e - a).cross(c - a) < 0.0:
				var s := e; e = c; c = s
			tri(m, xf * Vector3(a.x, a.y, z), xf * Vector3(c.x, c.y, z), xf * Vector3(e.x, e.y, z), col)
			if back:
				tri(m, xf * Vector3(a.x, a.y, -z), xf * Vector3(e.x, e.y, -z), xf * Vector3(c.x, c.y, -z), sc)
		if depth <= 0.0:
			return
		var n := poly.size()
		for k in n:
			var a := poly[k]; var e := poly[(k + 1) % n]
			if flip:
				var s := a; a = e; e = s
			quad(m, xf * Vector3(e.x, e.y, z), xf * Vector3(e.x, e.y, -z), xf * Vector3(a.x, a.y, -z), xf * Vector3(a.x, a.y, z), sc,
				Vector2.ZERO, Vector2(a.distance_to(e), depth))

	## Quads between sections of points.
	func loft(m: Material, secs: Array, col: Color, both := false, flip := false) -> void:
		for j in secs.size() - 1:
			var a: Array = secs[j]; var e: Array = secs[j + 1]
			for k in a.size() - 1:
				if both or not flip:
					_lq(m, a[k], a[k + 1], e[k + 1], e[k], col)
				if both or flip:
					_lq(m, e[k], e[k + 1], a[k + 1], a[k], col)

	func _lq(m: Material, p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, col: Color) -> void:
		tri(m, p0, p1, p2, col)
		if not p3.is_equal_approx(p0):
			tri(m, p0, p2, p3, col)

	## Flat text, centred on xf, faces local +Z. h = capital height in metres (about).
	func text(m: Material, xf: Transform3D, s: String, h: float, col: Color) -> void:
		var t := TextMesh.new()
		t.text = s
		t.font = ThemeDB.fallback_font
		t.font_size = 32
		t.pixel_size = h / 23.0
		t.depth = 0.0
		t.curve_step = 6.0
		var a := t.get_mesh_arrays()
		if a.is_empty() or a[Mesh.ARRAY_VERTEX] == null:
			return
		var bu := _bucket(m)
		var k := bu.v.size()
		var nor := xf.basis.z.normalized()
		for v: Vector3 in a[Mesh.ARRAY_VERTEX]:
			bu.v.append(xf * Vector3(v.x, v.y, 0.0))
			bu.n.append(nor); bu.c.append(col); bu.uv.append(Vector2.ZERO); bu.uv2.append(Vector2.ZERO)
		for i: int in a[Mesh.ARRAY_INDEX]:
			bu.i.append(k + i)

	func txt(m: Material, x: float, y: float, z: float, s: String, h: float, col: Color) -> void:
		text(m, Transform3D(Basis.IDENTITY, Vector3(x, y, z)), s, h, col)

	## Neon strokes: letters on a 2 x 4 grid, as thin tubes that glow.
	func neon(m: Material, x: float, y: float, z: float, s: String, h: float, r: float, col: Color) -> void:
		var glyph := {
			"2": [[0, 3, 0.4, 4, 1.6, 4, 2, 3, 2, 2.5, 0, 0, 2, 0]], "4": [[1.5, 0, 1.5, 4, 0, 1.2, 2, 1.2]],
			"H": [[0, 0, 0, 4], [2, 0, 2, 4], [0, 2, 2, 2]], "O": [[0, 1, 0, 3, 0.6, 4, 1.4, 4, 2, 3, 2, 1, 1.4, 0, 0.6, 0, 0, 1]],
			"F": [[0, 0, 0, 4, 2, 4], [0, 2.1, 1.6, 2.1]], "Y": [[0, 4, 1, 2, 2, 4], [1, 2, 1, 0]],
			"P": [[0, 0, 0, 4, 1.4, 4, 2, 3.4, 2, 2.6, 1.4, 2, 0, 2]], "E": [[2, 0, 0, 0, 0, 4, 2, 4], [0, 2.1, 1.6, 2.1]],
			"N": [[0, 0, 0, 4, 2, 0, 2, 4]], "T": [[0, 4, 2, 4], [1, 4, 1, 0]], "A": [[0, 0, 1, 4, 2, 0], [0.4, 1.4, 1.6, 1.4]],
			"R": [[0, 0, 0, 4, 1.4, 4, 2, 3.4, 2, 2.6, 1.4, 2, 0, 2], [1, 2, 2, 0]], "X": [[0, 0, 2, 4], [0, 4, 2, 0]], "I": [[1, 0, 1, 4]], "K": [[0, 0, 0, 4], [2, 4, 0, 1.8, 2, 0]], "B": [[0, 0, 0, 4, 1.4, 4, 2, 3.2, 1.4, 2.1, 0, 2.1], [1.4, 2.1, 2, 1.1, 1.4, 0, 0, 0]],
		}
		var u := h / 4.0
		var w := (s.length() * 2.9 - 0.9) * u
		for i in s.length():
			for st: Array in glyph.get(s[i], []):
				var p := []
				var rr := []
				for k in range(0, st.size(), 2):
					p.append(Vector3(x - w * 0.5 + (i * 2.9 + float(st[k])) * u, y + float(st[k + 1]) * u, z))
					rr.append(r)
				tube(m, p, rr, 4, col)

	## Copies `sub` (flat colours) as glow with baked light. lights = [[pos, Color, energy], ...]
	func add_baked(sub: PB, lights: Array, amb: float) -> void:
		var o := _bucket(Props.GL)
		for m: Material in sub.buckets:
			var s: Bucket = sub.buckets[m]
			var k := o.v.size()
			for q in s.v.size():
				var base := s.c[q].srgb_to_linear()
				var l := Color(amb, amb, amb) * 0.5
				for li: Array in lights:
					var d: Vector3 = li[0] - s.v[q]
					var f := maxf(0.12, d.normalized().dot(s.n[q])) * float(li[2]) * 0.42 / (0.4 + d.length_squared())
					l += (li[1] as Color) * f
				o.v.append(s.v[q]); o.n.append(s.n[q]); o.uv.append(s.uv[q]); o.uv2.append(s.uv2[q])
				o.c.append(Color(minf(1.0, base.r * l.r / 3.2), minf(1.0, base.g * l.g / 3.2), minf(1.0, base.b * l.b / 3.2)))
			for q in s.i:
				o.i.append(k + q)

	## Lumpy flat-shaded stone with box-projected UV.
	func boulder(m: Material, c: Vector3, rad: Vector3, sd: int, rough: float, sides: int, rings: int, col: Color) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = sd
		var g := []
		for j in rings + 1:
			var row := []
			for k in sides:
				var a := TAU * (k + 0.5 * (j % 2)) / sides
				var p := PI * j / rings
				var r := 1.0 + rng.randf_range(-rough, rough)
				row.append(c + Vector3(cos(a) * sin(p), -cos(p), -sin(a) * sin(p)) * rad * r)
			if j == 0 or j == rings:
				for k in sides: row[k] = row[0]
			g.append(row)
		for j in rings:
			for k in sides:
				var n := (k + 1) % sides
				var sh := col * rng.randf_range(0.82, 1.0); sh.a = 1.0
				if j < rings - 1:
					tri(m, g[j][k], g[j + 1][k], g[j + 1][n], sh)
				else:
					tri(m, g[j][k], g[j + 1][k], g[j][n], sh)
				if j > 0 and j < rings - 1:
					tri(m, g[j][k], g[j + 1][n], g[j][n], sh)

	## One leaf card. Vertex normals bend away from `heart`.
	func card(m: Material, c: Vector3, nor: Vector3, up: Vector3, w: float, h: float, heart: Vector3, col: Color, sway: float, soft := 0.85) -> void:
		var x := up.cross(nor).normalized()
		var y := nor.cross(x).normalized()
		var p := [c - x * w * 0.5 - y * h * 0.5, c - x * w * 0.5 + y * h * 0.5, c + x * w * 0.5 + y * h * 0.5, c + x * w * 0.5 - y * h * 0.5]
		quad(m, p[0], p[1], p[2], p[3], col, Vector2(0, 1), Vector2(1, 0), Vector2(sway, 0))
		var bn := _bucket(m).n
		var k := bn.size() - 4
		for q in 4:
			bn[k + q] = nor.lerp((p[q] - heart).normalized(), soft).normalized()

	## Leaf cards on clumps. blobs = [[centre, radii], ...]. Two of five cards stand on edge and break the outline.
	func crown(m: Material, blobs: Array, per: int, size: float, heart: Vector3, lo: Color, hi: Color, y0: float, y1: float, sd: int, droop := 0.0) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = sd
		for bi in blobs.size():
			var c: Vector3 = blobs[bi][0]
			var rad: Vector3 = blobs[bi][1]
			var hue := rng.randf_range(0.8, 1.05)
			var off := rng.randf() * TAU
			for k in per:
				var yy := 1.0 - 2.0 * (k + 0.5) / per
				var a := off + k * 2.39996
				var rr := sqrt(1.0 - yy * yy)
				var d := Vector3(cos(a) * rr, yy, sin(a) * rr)
				var edge := k % 5 < 2
				var p := c + d * rad * (rng.randf_range(0.8, 1.12) if edge else rng.randf_range(0.5, 0.95))
				for o in blobs.size():      # hidden in another clump: move it to the outside of that clump
					if o != bi:
						var q: Vector3 = (p - blobs[o][0]) / blobs[o][1]
						if q.length() < 0.6:
							p = blobs[o][0] + ((p - heart) / blobs[o][1]).normalized() * blobs[o][1] * rng.randf_range(0.75, 1.05)
				var out := (p - heart).normalized()
				var jit := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1))
				var nor: Vector3
				var up: Vector3
				if edge:
					up = (out + jit * 0.5 + Vector3(0, 0.25 - droop, 0)).normalized()
					nor = up.cross(jit + Vector3(0.01, 0, 0)).normalized()
				else:
					nor = (d + out * 0.6 + jit * Vector3(0.8, 0.5, 0.8)).normalized()
					up = (Vector3.UP * (1.0 - droop * 2.0) + Vector3(jit.z, 0, jit.x) * 0.8 + out * 0.3).normalized()
					if absf(up.dot(nor)) > 0.95:
						up = Vector3(up.y, up.z, up.x)
				var t := clampf((p.y - y0) / (y1 - y0) * 0.7 + d.y * 0.3, 0.0, 1.0)
				var col := lo.lerp(hi, t) * (hue * rng.randf_range(0.72, 1.12))
				col.a = 1.0
				var s := size * (rng.randf_range(0.65, 1.0) if edge else rng.randf_range(0.85, 1.25))
				card(m, p, nor, up, s, s, heart, col, clampf(0.25 + t * 0.75, 0.0, 1.0))


static func _circle(r: float, n: int, cx := 0.0, cy := 0.0, a0 := 0.0) -> PackedVector2Array:
	var p := PackedVector2Array()
	for k in n:
		p.append(Vector2(cx + cos(a0 + TAU * k / n) * r, cy + sin(a0 + TAU * k / n) * r))
	return p


static func _at(x: float, y: float, z: float, yaw := 0.0, pitch := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, pitch), Vector3(x, y, z))


static func _rng(sd: int) -> RandomNumberGenerator:
	var r := RandomNumberGenerator.new()
	r.seed = sd
	return r


# ------------------------------------------------------------------ lighting

static func _p_lamp_main(b: PB) -> void:
	var c := Color(0.36, 0.38, 0.4)
	b.lat(MT, 0, 0, 0, [0.2, 0, 0.2, 0.05, 0.125, 0.09, 0.115, 1.25, 0.085, 1.32, 0.06, 6.9], 10, c)
	b.bx(MT, 0, 0.45, 0.112, 0.11, 0.5, 0.02, c * 0.7)
	for k in 4:
		var a := TAU * (k + 0.5) / 4
		b.lat(MT, cos(a) * 0.16, 0.05, sin(a) * 0.16, [0.022, 0, 0.022, 0.04, 0, 0.05], 5, STEEL)
	b.tube(MT, [_v(0, 6.8, 0), _v(0, 7.15, 0.1), _v(0, 7.36, 0.4), _v(0, 7.44, 0.85), _v(0, 7.45, 1.4)], [0.06, 0.055, 0.05, 0.045, 0.04], 7, c)
	b.rod(MT, _v(0, 6.75, 0.04), _v(0, 7.42, 0.95), 0.014, c, 4)
	var xf := _at(0, 7.36, 1.75, 0, 0.06)
	b.bv(MT, 0, 0, 0, 0.32, 0.15, 0.85, 0.06, c * 0.8, xf, true)
	b.box(MT, xf * Transform3D(Basis.IDENTITY, _v(0, 0.16, -0.15)), _v(0.14, 0.05, 0.3), c * 0.6)
	b.box(GL, xf * Transform3D(Basis.IDENTITY, _v(0, -0.025, 0.05)), _v(0.25, 0.05, 0.6), _g(1.0, 0.62, 0.26, 3.2), Vector2.ZERO, true)


static func _p_lamp_street(b: PB) -> void:
	var c := Color(0.14, 0.2, 0.18)
	b.lat(MT, 0, 0, 0, [0.16, 0, 0.16, 0.04, 0.1, 0.08, 0.095, 1.05, 0.07, 1.12, 0.045, 5.5], 9, c)
	b.bx(MT, 0, 0.4, 0.092, 0.09, 0.42, 0.02, c * 0.7)
	b.tube(MT, [_v(0, 5.4, 0), _v(0, 5.7, 0.06), _v(0, 5.88, 0.3), _v(0, 5.92, 0.8)], [0.045, 0.042, 0.038, 0.034], 6, c)
	b.tube(MT, [_v(0, 5.2, 0.04), _v(0, 5.32, 0.3), _v(0, 5.62, 0.45), _v(0, 5.88, 0.42)], [0.014, 0.014, 0.014, 0.014], 4, c)
	var xf := _at(0, 5.86, 1.05, 0, 0.05)
	b.bv(MT, 0, 0, 0, 0.27, 0.12, 0.6, 0.05, GALV * 0.75, xf, true)
	b.box(GL, xf * Transform3D(Basis.IDENTITY, _v(0, -0.025, 0.04)), _v(0.2, 0.05, 0.4), _g(1.0, 0.62, 0.26, 3.2), Vector2.ZERO, true)


## Four-sided Victorian lantern with its bottom at y.
static func _lantern(b: PB, x: float, y: float, z: float, s: float, c: Color) -> void:
	var r0 := 0.12 * s
	var r1 := 0.21 * s
	var h := 0.44 * s
	b.bx(MT, x, y - 0.03, z, r0 * 2.4, 0.03, r0 * 2.4, c)
	var sg := [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for k in 4:
		var a: Vector2 = sg[k]
		var e: Vector2 = sg[(k + 1) % 4]
		var p0 := _v(x + a.x * r0, y, z + a.y * r0); var p1 := _v(x + a.x * r1, y + h, z + a.y * r1)
		var q0 := _v(x + e.x * r0, y, z + e.y * r0); var q1 := _v(x + e.x * r1, y + h, z + e.y * r1)
		b.quad(GS, p0, p1, q1, q0, Color(1.0, 0.86, 0.6, 0.28))
		b.bar(MT, p0, p1, 0.022 * s, 0.022 * s, c)
		b.bar(MT, p1, q1, 0.028 * s, 0.035 * s, c)
	var o := 0.7071
	var xf := Transform3D(Basis(Vector3.UP, PI / 4), _v(x, y + h, z))
	b.lathe(MT, xf, [r1 / o * 1.12, 0, r1 / o * 1.12, 0.02 * s, 0.1 * s, 0.17 * s, 0.1 * s, 0.24 * s, 0.13 * s, 0.25 * s, 0.03 * s, 0.33 * s, 0.03 * s, 0.38 * s, 0, 0.44 * s], 4, c)
	b.lathe(MT, xf, [0, 0.004, r1 / o * 1.1, 0.0], 4, c)
	b.lat(GL, x, y + 0.03 * s, z, [0, 0, 0.055 * s, 0.05 * s, 0.075 * s, 0.17 * s, 0.05 * s, 0.29 * s, 0, 0.33 * s], 7, _g(1.0, 0.72, 0.36, 3.2))


static func _p_lamp_old(b: PB) -> void:
	var c := Color(0.05, 0.09, 0.075)
	b.lat(MT, 0, 0, 0, [0.23, 0, 0.23, 0.12, 0.17, 0.2, 0.15, 0.62, 0.18, 0.68, 0.18, 0.74, 0.1, 0.82, 0.075, 0.95, 0.055, 2.75, 0.085, 2.8, 0.085, 2.86, 0.045, 2.92, 0.04, 3.2, 0.09, 3.27], 10, c)
	for k in 8:   # flutes
		var a := TAU * k / 8
		b.bar(MT, _v(cos(a) * 0.076, 0.98, sin(a) * 0.076), _v(cos(a) * 0.057, 2.7, sin(a) * 0.057), 0.014, 0.014, c * 1.5)
	b.rod(MT, _v(-0.36, 3.02, 0), _v(0.36, 3.02, 0), 0.016, c, 5)
	b.ball(MT, _v(-0.38, 3.02, 0), 0.035, 6, 4, c)
	b.ball(MT, _v(0.38, 3.02, 0), 0.035, 6, 4, c)
	b.lat(MT, 0, 0.7, 0, [0.183, 0, 0.183, 0.035], 10, Color(0.6, 0.45, 0.16))
	_lantern(b, 0, 3.3, 0, 1.15, c)


static func _p_lamp_prom(b: PB) -> void:
	var c := Color(0.86, 0.88, 0.87)
	var t := Color(0.12, 0.33, 0.42)
	b.lat(MT, 0, 0, 0, [0.27, 0, 0.27, 0.1, 0.2, 0.16, 0.17, 0.7, 0.2, 0.76, 0.2, 0.82, 0.11, 0.92, 0.085, 1.05, 0.06, 3.5, 0.1, 3.55, 0.1, 3.63, 0.05, 3.7, 0.045, 4.5, 0.08, 4.55, 0.03, 4.66, 0, 4.8], 10, c,
		[t, t, c, t, t, t, c, c, c, t, t, c, c, t, t, t])
	for s: float in [-1.0, 1.0]:
		b.tube(MT, [_v(s * 0.04, 3.6, 0), _v(s * 0.28, 3.52, 0), _v(s * 0.52, 3.62, 0), _v(s * 0.6, 3.86, 0)], [0.03, 0.028, 0.026, 0.03], 6, c)
		b.tube(MT, [_v(s * 0.05, 4.05, 0), _v(s * 0.2, 4.02, 0), _v(s * 0.3, 3.86, 0), _v(s * 0.22, 3.72, 0), _v(s * 0.12, 3.74, 0)], [0.014, 0.014, 0.014, 0.014, 0.012], 4, t)
		b.lat(MT, s * 0.6, 3.84, 0, [0.05, 0, 0.1, 0.05, 0.1, 0.08], 8, t)
		b.ball(GL, _v(s * 0.6, 4.1, 0), 0.2, 10, 6, _g(1.0, 0.86, 0.62, 2.9))
		b.lat(MT, s * 0.6, 4.27, 0, [0.09, 0, 0.05, 0.05, 0, 0.12], 7, t)
		b.rod(MT, _v(0, 4.5, 0), _v(s * 0.2, 4.6, 0), 0.012, c, 4)   # string-light hooks
		b.tube(MT, [_v(s * 0.2, 4.6, 0), _v(s * 0.25, 4.57, 0), _v(s * 0.23, 4.52, 0), _v(s * 0.19, 4.54, 0)], [0.01, 0.01, 0.01, 0.01], 4, c)


static func _p_belisha(b: PB) -> void:
	b.lat(F, 0, 0, 0, [0.075, 0, 0.075, 0.03, 0.045, 0.05, 0.045, 0.5, 0.045, 0.95, 0.045, 1.4, 0.045, 1.85, 0.045, 2.3, 0.045, 2.6, 0.08, 2.63], 9, BLACK,
		[BLACK, BLACK, WHITE, BLACK, WHITE, BLACK, WHITE, BLACK, BLACK])
	b.ball(GL, _v(0, 2.79, 0), 0.17, 10, 7, _g(1.0, 0.42, 0.03, 2.8))
	b.lat(F, 0, 2.94, 0, [0.05, 0, 0.03, 0.05, 0, 0.055], 6, BLACK)


# ------------------------------------------------------------------ trees

static func _trunk(b: PB, pts: Array, radii: Array, sides: int, col := Color(0.8, 0.75, 0.7)) -> void:
	b.tube(Mats.m("bark"), pts, radii, sides, col)


static func _limb(b: PB, p: Vector3, q: Vector3, r: float, bend: float, sides := 4, col := Color(0.72, 0.68, 0.64)) -> void:
	var mid := p.lerp(q, 0.5) + Vector3(0, -bend, 0)
	_trunk(b, [p, mid, q], [r, r * 0.62, r * 0.22], sides, col)


static func _p_tree_plane(b: PB) -> void:
	_trunk(b, [_v(0, -0.2, 0), _v(0.02, 0.35, 0), _v(0.06, 1.8, 0.03), _v(-0.02, 3.4, 0.05), _v(0.1, 5.2, -0.05), _v(0.05, 7.4, 0.1)], [0.46, 0.3, 0.25, 0.22, 0.14, 0.05], 8)
	var blobs := [
		[_v(1.9, 5.2, 0.6), _v(1.55, 1.15, 1.5)], [_v(-1.7, 5.0, 1.0), _v(1.6, 1.2, 1.5)], [_v(0.3, 5.5, -2.0), _v(1.6, 1.25, 1.5)],
		[_v(0.4, 5.6, 2.0), _v(1.4, 1.1, 1.35)], [_v(-1.6, 6.9, -0.9), _v(1.5, 1.3, 1.45)], [_v(1.5, 7.3, -0.5), _v(1.5, 1.35, 1.45)],
		[_v(-0.3, 7.6, 1.0), _v(1.4, 1.25, 1.4)], [_v(0.1, 9.0, 0.0), _v(1.35, 1.15, 1.35)]]
	var from := [_v(0.0, 3.3, 0.05), _v(0.0, 3.1, 0.05), _v(0.0, 3.6, 0.05), _v(0.02, 3.9, 0.04), _v(0.06, 4.6, 0), _v(0.08, 5.0, 0), _v(0.08, 5.2, 0)]
	for k in 7:
		_limb(b, from[k], blobs[k][0], 0.13 - k * 0.008, 0.25, 5 if k < 3 else 4)
	b.crown(Mats.m("leaves"), blobs, 32, 1.5, _v(0, 6.2, 0), Color(0.34, 0.42, 0.3), Color(0.82, 0.92, 0.6), 3.8, 10.0, 11)


static func _p_tree_oak(b: PB) -> void:
	_trunk(b, [_v(0, -0.25, 0), _v(0, 0.4, 0), _v(-0.08, 1.5, 0.05), _v(0.05, 2.7, 0), _v(0.2, 4.4, 0.1), _v(0.1, 6.8, 0)], [0.85, 0.55, 0.46, 0.42, 0.25, 0.08], 9, Color(0.62, 0.58, 0.52))
	var blobs := [
		[_v(3.3, 4.4, 0.6), _v(2.0, 1.45, 2.0)], [_v(-3.1, 4.2, 1.3), _v(2.1, 1.45, 1.9)], [_v(0.9, 4.5, -3.1), _v(2.1, 1.5, 1.9)],
		[_v(0.5, 4.3, 3.2), _v(2.0, 1.4, 1.8)], [_v(-2.2, 6.4, -1.7), _v(2.1, 1.6, 1.9)], [_v(2.1, 6.9, -1.0), _v(2.1, 1.6, 2.0)],
		[_v(-0.9, 7.0, 1.7), _v(2.1, 1.6, 1.9)], [_v(0.1, 8.5, -0.1), _v(1.9, 1.25, 1.9)]]
	var from := [_v(0.03, 2.3, 0), _v(0, 2.0, 0), _v(0.05, 2.7, 0), _v(0.05, 2.9, 0), _v(0.1, 3.3, 0.02), _v(0.15, 3.8, 0.05), _v(0.18, 4.1, 0.08)]
	for k in 7:
		_limb(b, from[k], blobs[k][0], 0.25 - k * 0.015, 0.35, 5, Color(0.55, 0.52, 0.47))
	b.crown(Mats.m("leaves"), blobs, 34, 2.05, _v(0, 5.0, 0), Color(0.28, 0.36, 0.24), Color(0.68, 0.78, 0.46), 2.8, 9.6, 5)


static func _p_tree_birch(b: PB) -> void:
	var r := _rng(4)
	for s: Array in [[0.0, 0.0, 8.6, 0.13, 0.25], [0.24, 0.1, 6.8, 0.085, 0.75]]:
		var pts := []; var rad := []; var cols := []
		for k in 9:
			var t := k / 8.0
			pts.append(_v(s[0] + sin(t * 2.4) * float(s[4]), t * float(s[2]) - 0.1, s[1] + sin(t * 3.5) * 0.12))
			rad.append(maxf(0.018, float(s[3]) * (1.0 - t * 0.85)) * (1.3 if k == 0 else 1.0))
			cols.append(Color(0.24, 0.21, 0.19) if k == 0 else Color(0.8, 0.79, 0.75) * lerpf(1.0, 0.55, t))
		b.tube(F, pts, rad, 7, WHITE, false, cols)
		for k in 9:   # dark bark marks
			var t := r.randf_range(0.06, 0.6)
			var a := r.randf() * TAU
			var p := _v(s[0] + sin(t * 2.4) * float(s[4]), t * float(s[2]) - 0.1, s[1] + sin(t * 3.5) * 0.12)
			var rr := float(s[3]) * (1.0 - t * 0.85) + 0.004
			var h := r.randf_range(0.03, 0.09)
			var d0 := _v(cos(a), 0, -sin(a)) * rr; var d1 := _v(cos(a + 0.9), 0, -sin(a + 0.9)) * rr
			b.quad(F, p + d0, p + d0 + _v(0, h * 0.4, 0), p + d1 + _v(0, h, 0), p + d1, Color(0.1, 0.09, 0.085))
	var blobs := []
	for k in 11:
		var t := k / 10.0
		var a := k * 2.4 + 0.5
		var rad := lerpf(0.95, 0.42, pow(t, 1.4)) * (0.8 if k == 0 else 1.0)
		var o := lerpf(0.72, 0.05, t * t)
		blobs.append([_v(0.12 + cos(a) * o, 3.5 + t * 5.0, sin(a) * o), _v(rad, rad * 0.95, rad)])
		if k % 2 == 0 and k < 9:
			var q: Vector3 = blobs[k][0]
			var y := q.y - 0.8
			b.tube(F, [_v(sin(y / 8.6 * 2.4) * 0.25, y, 0), q], [0.035, 0.01], 3, Color(0.3, 0.27, 0.25))
	b.crown(Mats.m("leaves"), blobs, 19, 0.98, _v(0.1, 5.6, 0), Color(0.5, 0.56, 0.32), Color(0.95, 0.95, 0.55), 2.6, 9.0, 21, 0.9)


static func _p_tree_pine(b: PB) -> void:
	var H := 11.5
	_trunk(b, [_v(0, -0.2, 0), _v(0, 0.4, 0), _v(0.04, 4, 0), _v(0, 8, 0.03), _v(0, H - 0.2, 0)], [0.36, 0.23, 0.18, 0.09, 0.02], 7, Color(0.7, 0.55, 0.45))
	var r := _rng(9)
	var m := Mats.m("pine")
	var tiers := 19
	for t in tiers:
		var f := t / float(tiers - 1)
		var y := lerpf(1.55, H - 0.7, pow(f, 0.95))
		var L := lerpf(2.7, 0.55, pow(f, 0.95))
		var n := int(lerpf(20.0, 8.0, f))
		var off := r.randf() * TAU
		for k in n:   # branch cards with a random roll, so that the crown has depth from all sides
			var a := off + TAU * k / n + r.randf_range(-0.2, 0.2)
			var d := _v(cos(a), 0, sin(a))
			var l := L * r.randf_range(0.7, 1.15)
			var up := (d + _v(0, lerpf(-0.42, 0.75, f) + r.randf_range(-0.2, 0.2), 0)).normalized()
			var roll := r.randf_range(-1.1, 1.1)
			var side := d.cross(Vector3.UP)
			var nor := (up.cross(side) * -cos(roll) + side * sin(roll)).normalized()
			if nor.y < 0.0:
				nor = -nor
			var o := _v(0, y + r.randf_range(-0.22, 0.22), 0)
			var g := lerpf(0.55, 0.95, f) * r.randf_range(0.7, 1.15)
			b.card(m, o + up * l * 0.52, nor, up, l * 0.62, l * 1.04, o - _v(0, L * 0.45, 0), Color(g * 0.95, g, g * 0.85), 0.2 + f * 0.6, 0.8)
	for k in 3:
		var a := TAU * k / 3
		var nor := _v(cos(a), 0.1, sin(a)).normalized()
		b.card(m, _v(0, H - 0.35, 0) + nor * 0.03, nor, Vector3.UP, 0.7, 1.1, _v(0, H - 1.5, 0), Color(0.9, 1, 0.85), 0.9)


static func _p_tree_palm(b: PB) -> void:
	var pts := []; var rad := []; var cols := []
	for k in 15:
		var t := k / 14.0
		pts.append(_v(0.75 * t * t, 6.6 * t - 0.1, 0.12 * sin(t * 3)))
		rad.append(lerpf(0.2, 0.125, t) * (1.45 if k == 0 else (1.07 if k % 2 == 0 else 0.95)))
		cols.append(Color(0.85, 0.75, 0.62) * (0.65 if k % 2 == 0 else 1.0))
	b.tube(Mats.m("bark"), pts, rad, 8, WHITE, false, cols)
	var top: Vector3 = pts[14]
	b.lat(Mats.m("bark"), top.x, top.y - 0.55, top.z, [0.13, 0, 0.26, 0.25, 0.2, 0.6, 0.05, 0.85], 7, Color(0.6, 0.5, 0.38))
	var r := _rng(3)
	for k in 9:
		_frond(b, top + _v(0, 0.15, 0), TAU * k / 9 + r.randf_range(-0.2, 0.2), 2.9 * r.randf_range(0.85, 1.1), -0.1 + r.randf_range(-0.15, 0.2), 1.3, Color(0.72, 0.8, 0.6))
	for k in 10:
		_frond(b, top + _v(0, 0.22, 0), TAU * (k + 0.5) / 10 + r.randf_range(-0.2, 0.2), 3.0 * r.randf_range(0.85, 1.1), 0.5 + r.randf_range(-0.2, 0.2), 1.45, Color(0.92, 1.0, 0.74))
	for k in 7:
		_frond(b, top + _v(0, 0.28, 0), TAU * k / 7 + 0.3, 2.5 * r.randf_range(0.8, 1.1), 1.0 + r.randf_range(-0.1, 0.25), 1.5, Color(1.0, 1.0, 0.8))
	for k in 6:   # dead skirt
		_frond(b, top + _v(0, -0.12, 0), TAU * k / 6 + 0.5, 1.5, -1.1, 0.5, Color(0.55, 0.42, 0.25))


static func _frond(b: PB, o: Vector3, a: float, L: float, rise: float, curve: float, col: Color) -> void:
	var d := _v(cos(a), 0, sin(a))
	var side := _v(-sin(a), 0, cos(a))
	var bu := b._bucket(Mats.m("palm"))
	var N := 4
	var p := o
	var ang := rise
	var row := []
	for j in N + 1:
		var t := j / float(N)
		var fwd := d * cos(ang) + Vector3.UP * sin(ang)
		var nu := (Vector3.UP * cos(ang) - d * sin(ang)).normalized()
		var w: float = [0.22, 0.42, 0.5, 0.42, 0.16][j] * L * 0.36
		row.append([p, side * w - nu * w * 0.45, nu, t])
		p += fwd * L / N
		ang -= curve / N * (0.7 + t)
	for s: float in [-1.0, 1.0]:
		var k := bu.v.size()
		for e: Array in row:
			var c: Vector3 = e[0]; var off: Vector3 = e[1]; var nu: Vector3 = e[2]; var t: float = e[3]
			var drop := off - side * off.dot(side)
			var edge := c + side * off.dot(side) * s + drop
			for q in 2:
				bu.v.append(c if q == 0 else edge)
				bu.n.append((nu * 0.8 + d * 0.3 + side * s * 0.35 * q).normalized())
				bu.uv.append(Vector2(0.5 if q == 0 else 0.5 + 0.5 * s, 1.0 - t))
				bu.uv2.append(Vector2(0.1 + t * 0.9, 0))
				var cc := col * lerpf(0.6, 1.0, minf(1.0, t * 1.8))
				cc.a = 1.0
				bu.c.append(cc)
		for j in N:
			var i := k + j * 2
			for q: int in ([i, i + 2, i + 3, i, i + 3, i + 1] if s > 0.0 else [i, i + 3, i + 2, i, i + 1, i + 3]):
				bu.i.append(q)


static func _p_tree_small(b: PB) -> void:
	_trunk(b, [_v(0, -0.1, 0), _v(0.03, 0.9, 0), _v(-0.03, 1.6, 0.04), _v(0.02, 2.8, 0)], [0.12, 0.08, 0.065, 0.02], 6)
	var blobs := [[_v(0.6, 2.2, 0.25), _v(0.75, 0.65, 0.7)], [_v(-0.6, 2.3, 0.2), _v(0.72, 0.65, 0.7)], [_v(0.0, 2.4, -0.6), _v(0.75, 0.7, 0.7)], [_v(0.05, 3.2, 0.1), _v(0.75, 0.7, 0.75)]]
	for k in 3:
		_limb(b, _v(-0.01, 1.35 + k * 0.1, 0.02), blobs[k][0], 0.045, 0.08, 4)
	b.crown(Mats.m("leaves"), blobs, 26, 0.72, _v(0, 2.5, 0), Color(0.48, 0.56, 0.36), Color(1.0, 0.98, 0.68), 1.6, 4.0, 8)


static func _p_bush(b: PB) -> void:
	var blobs := [[_v(0.38, 0.42, 0.08), _v(0.5, 0.42, 0.45)], [_v(-0.36, 0.38, -0.08), _v(0.5, 0.4, 0.46)], [_v(0.0, 0.62, 0.0), _v(0.48, 0.42, 0.44)]]
	b.boulder(Mats.m("hedge"), _v(0, 0.36, 0), _v(0.62, 0.42, 0.42), 2, 0.12, 8, 5, Color(0.45, 0.5, 0.42))
	b.crown(Mats.m("leaves"), blobs, 24, 0.5, _v(0, 0.15, 0), Color(0.45, 0.55, 0.38), Color(0.95, 1.0, 0.7), 0.0, 1.05, 31)


static func _p_hedge_1m(b: PB) -> void:
	var m := Mats.m("hedge")
	# rounded box, tiles along X
	var prof := [Vector2(0.21, 0.0), Vector2(0.25, 0.25), Vector2(0.245, 0.7), Vector2(0.17, 0.88), Vector2(-0.17, 0.88), Vector2(-0.245, 0.7), Vector2(-0.25, 0.25), Vector2(-0.21, 0.0)]
	var v := 0.0
	for k in 7:
		var p: Vector2 = prof[k]; var q: Vector2 = prof[k + 1]
		var L := p.distance_to(q)
		b.quad(m, _v(-0.5, p.y, p.x), _v(-0.5, q.y, q.x), _v(0.5, q.y, q.x), _v(0.5, p.y, p.x), Color(1, 1, 1) * [0.6, 0.85, 1.0, 1.0, 1.0, 0.85, 0.6][k], Vector2(0, v), Vector2(1, v + L))
		v += L
	for s: float in [-1.0, 1.0]:
		for k in 3:
			var p: Vector2 = prof[k]; var q: Vector2 = prof[k + 1]
			if s > 0.0:
				b.quad(m, _v(0.5, p.y, p.x), _v(0.5, q.y, q.x), _v(0.5, q.y, -q.x), _v(0.5, p.y, -p.x), Color(0.85, 0.85, 0.85), Vector2(-p.x, p.y), Vector2(p.x, q.y))
			else:
				b.quad(m, _v(-0.5, p.y, -p.x), _v(-0.5, q.y, -q.x), _v(-0.5, q.y, q.x), _v(-0.5, p.y, p.x), Color(0.85, 0.85, 0.85), Vector2(-p.x, p.y), Vector2(p.x, q.y))
	var r := _rng(6)
	for k in 14:   # loose twigs break the outline
		var x := -0.45 + 0.9 * k / 13.0
		var side := 1.0 if k % 2 == 0 else -1.0
		var y := r.randf_range(0.55, 0.88)
		var z := side * (0.2 if y > 0.8 else 0.24)
		var nor := _v(r.randf_range(-0.4, 0.4), 0.5, side).normalized()
		b.card(Mats.m("leaves"), _v(x, y, z), nor, _v(r.randf_range(-0.6, 0.6), 1, 0), 0.26, 0.26, _v(x, 0.3, 0), Color(0.6, 0.72, 0.5) * r.randf_range(0.8, 1.1), 0.15)


static func _p_flowers(b: PB) -> void:
	var r := _rng(12)
	var cols := [Color(0.85, 0.12, 0.16), Color(0.95, 0.72, 0.1), Color(0.9, 0.88, 0.85), Color(0.6, 0.25, 0.75), Color(0.95, 0.42, 0.6)]
	for k in 11:
		var p := _v(r.randf_range(-0.42, 0.42), r.randf_range(0.1, 0.16), r.randf_range(-0.28, 0.28))
		var nor := _v(r.randf_range(-0.7, 0.7), 0.6, r.randf_range(-0.7, 0.7)).normalized()
		b.card(Mats.m("leaves"), p, nor, _v(nor.y, -nor.x, 0.2), 0.34, 0.34, _v(0, -0.3, 0), Color(0.6, 0.75, 0.45), 0.1)
	for k in 20:
		var p := _v(r.randf_range(-0.42, 0.42), r.randf_range(0.2, 0.36), r.randf_range(-0.28, 0.28))
		var c: Color = cols[r.randi() % 5]
		b.tri2(F, _v(p.x - 0.006, 0, p.z), p, _v(p.x + 0.006, 0, p.z), Color(0.16, 0.34, 0.1))
		var tilt := Basis(Vector3.UP, r.randf() * TAU) * Basis(Vector3.RIGHT, r.randf_range(0.1, 0.7))
		var R := r.randf_range(0.035, 0.055)
		for q in 5:   # petals
			var a := TAU * q / 5
			b.tri(F, p, p + tilt * _v(cos(a + 0.55) * R, 0.012, sin(a + 0.55) * R), p + tilt * _v(cos(a - 0.55) * R, 0.012, sin(a - 0.55) * R), c * (0.85 + 0.15 * (q % 2)))
			b.tri(F, p, p + tilt * _v(cos(a - 0.55) * R, 0.012, sin(a - 0.55) * R), p + tilt * _v(cos(a + 0.55) * R, 0.012, sin(a + 0.55) * R), c * 0.6)
		b.lathe(F, Transform3D(tilt, p), [0.012, 0.004, 0, 0.018], 4, Color(0.95, 0.75, 0.15))


static func _blade(b: PB, p: Vector3, a: float, h: float, lean: float, w: float, c0: Color, c1: Color) -> void:
	var d := _v(cos(a), 0, sin(a))
	var s := _v(-sin(a), 0, cos(a)) * w * 0.5
	var m := p + d * lean * 0.3 + _v(0, h * 0.55, 0)
	var t := p + d * lean + _v(0, h, 0)
	b.gq(F, p - s, m - s * 0.8, m + s * 0.8, p + s, c0, c1)
	b.gq(F, p + s, m + s * 0.8, m - s * 0.8, p - s, c0, c1)
	b.tri2(F, m - s * 0.8, t, m + s * 0.8, c1)


static func _p_reeds(b: PB) -> void:
	var r := _rng(7)
	for k in 26:
		var p := _v(r.randf_range(-0.45, 0.45), 0, r.randf_range(-0.3, 0.3))
		_blade(b, p, r.randf() * TAU, r.randf_range(0.9, 1.7), r.randf_range(0.1, 0.45), 0.035, Color(0.13, 0.17, 0.07), Color(0.42, 0.44, 0.2))
	for k in 6:
		var p := _v(r.randf_range(-0.35, 0.35), 0, r.randf_range(-0.22, 0.22))
		var h := r.randf_range(1.3, 1.8)
		b.rod(F, p, p + _v(0.05, h, 0), 0.007, Color(0.4, 0.4, 0.2), 3)
		b.lat(F, p.x + 0.05, h - 0.02, p.z, [0, 0, 0.024, 0.02, 0.024, 0.17, 0, 0.2], 5, Color(0.25, 0.14, 0.07))


static func _p_grass_tuft(b: PB) -> void:
	var r := _rng(8)
	for k in 18:
		var a := r.randf() * TAU
		var p := _v(cos(a), 0, sin(a)) * r.randf_range(0.0, 0.14)
		_blade(b, p, a + r.randf_range(-0.6, 0.6), r.randf_range(0.18, 0.42), r.randf_range(0.05, 0.2), 0.022, Color(0.08, 0.14, 0.05), Color(0.3, 0.42, 0.15))


# ------------------------------------------------------------------ street

static func _p_bench(b: PB) -> void:   # modern: steel frame, timber slats
	var w := Mats.m("wood")
	for s: float in [-0.72, 0.72]:
		b.bar(MT, _v(s, 0, 0.2), _v(s, 0.42, 0.22), 0.05, 0.05, DARK)
		b.bar(MT, _v(s, 0, -0.24), _v(s, 0.42, -0.18), 0.05, 0.05, DARK)
		b.bar(MT, _v(s, 0.4, 0.25), _v(s, 0.4, -0.2), 0.05, 0.05, DARK)
		b.bar(MT, _v(s, 0.38, -0.18), _v(s, 0.84, -0.3), 0.05, 0.04, DARK)
		b.bar(MT, _v(s, 0.42, 0.22), _v(s, 0.62, 0.22), 0.05, 0.035, DARK)
		b.bar(MT, _v(s, 0.63, 0.26), _v(s, 0.63, -0.24), 0.06, 0.03, DARK)
		b.bx(MT, s, 0, 0.2, 0.1, 0.015, 0.1, DARK)
		b.bx(MT, s, 0, -0.24, 0.1, 0.015, 0.1, DARK)
	for k in 5:
		b.pl(w, 0, 0.425, 0.21 - k * 0.095, 1.8, 0.035, 0.08, Color(0.95, 0.85, 0.75))
	for k in 3:
		b.bar(w, _v(-0.9, 0.55 + k * 0.12, -0.2 - k * 0.031), _v(0.9, 0.55 + k * 0.12, -0.2 - k * 0.031), 0.03, 0.09, Color(0.95, 0.85, 0.75))


static func _p_bench_park(b: PB) -> void:   # cast iron scroll ends
	var c := Color(0.05, 0.12, 0.08)
	var w := Mats.m("wood")
	for s: float in [-0.78, 0.78]:
		b.tube(MT, [_v(s, 0, 0.3), _v(s, 0.12, 0.24), _v(s, 0.36, 0.26), _v(s, 0.42, 0.18)], [0.028, 0.022, 0.022, 0.022], 5, c)
		b.tube(MT, [_v(s, 0, -0.3), _v(s, 0.15, -0.2), _v(s, 0.4, -0.18), _v(s, 0.65, -0.24), _v(s, 0.88, -0.32)], [0.028, 0.022, 0.024, 0.02, 0.016], 5, c)
		b.tube(MT, [_v(s, 0.4, 0.24), _v(s, 0.36, 0), _v(s, 0.4, -0.19)], [0.022, 0.022, 0.022], 5, c)
		b.tube(MT, [_v(s, 0.62, -0.23), _v(s, 0.66, -0.05), _v(s, 0.66, 0.16), _v(s, 0.62, 0.27), _v(s, 0.54, 0.26), _v(s, 0.54, 0.19), _v(s, 0.4, 0.22)], [0.02, 0.022, 0.024, 0.024, 0.02, 0.016, 0.018], 5, c)
		b.tube(MT, [_v(s, 0.14, 0.24), _v(s, 0.24, 0.05), _v(s, 0.16, -0.2)], [0.014, 0.014, 0.014], 4, c)
	for k in 6:
		var z := 0.23 - k * 0.08
		b.pl(w, 0, 0.4 + 0.02 * absf(k - 2.5) * 0.5, z, 1.7, 0.03, 0.065, Color(0.9, 0.75, 0.6))
	for k in 5:
		var y := 0.5 + k * 0.085
		b.bar(w, _v(-0.85, y, -0.19 - k * 0.026), _v(0.85, y, -0.19 - k * 0.026), 0.025, 0.065, Color(0.9, 0.75, 0.6))
	b.bx(MT, 0, 0.68, -0.222, 0.22, 0.05, 0.012, Color(0.65, 0.5, 0.2))


static func _p_bin(b: PB) -> void:
	var c := Color(0.06, 0.09, 0.08)
	b.lat(MT, 0, 0, 0, [0.2, 0, 0.2, 0.05, 0.25, 0.07, 0.27, 0.74, 0.29, 0.76, 0.29, 0.8, 0.25, 0.81], 14, c)
	for k in 14:
		var a := TAU * k / 14
		b.bar(MT, _v(cos(a) * 0.257, 0.08, sin(a) * 0.257), _v(cos(a) * 0.277, 0.74, sin(a) * 0.277), 0.022, 0.012, c * 1.8)
	b.lat(F, 0, 0.8, 0, [0.25, 0, 0, 0.001], 12, Color(0.015, 0.015, 0.015))
	for k in 4:
		var a := TAU * (k + 0.5) / 4
		b.rod(MT, _v(cos(a) * 0.24, 0.8, sin(a) * 0.24), _v(cos(a) * 0.24, 1.0, sin(a) * 0.24), 0.015, c, 5)
	b.lat(MT, 0, 0.99, 0, [0.0, 0.0, 0.29, 0.005, 0.3, 0.03, 0.24, 0.1, 0.1, 0.145, 0, 0.15], 14, c)
	b.lat(MT, 0, 0.55, 0, [0.276, 0, 0.279, 0.05], 14, Color(0.6, 0.46, 0.16))
	b.txt(F, 0, 0.3, 0.29, "LITTER", 0.045, Color(0.75, 0.62, 0.25))
	b.tri(F, _v(-0.1, 0.79, 0.12), _v(0.02, 0.92, 0.1), _v(0.1, 0.8, 0.16), Color(0.75, 0.2, 0.1))
	b.tri(F, _v(-0.18, 0.8, 0.02), _v(-0.08, 0.88, 0.12), _v(0.0, 0.8, 0.05), WHITE)


static func _wheel(b: PB, p: Vector3, r: float, w: float, axis_x := true) -> void:
	var xf := Transform3D(Basis(Vector3.BACK, PI / 2) if axis_x else Basis(Vector3.RIGHT, PI / 2), p)
	b.lathe(F, xf, [r * 0.55, -w * 0.5, r * 0.94, -w * 0.5, r, -w * 0.35, r, w * 0.35, r * 0.94, w * 0.5, r * 0.55, w * 0.5], 12, BLACK)
	b.lathe(MT, xf, [r * 0.56, w * 0.4, 0, w * 0.42], 8, STEEL * 0.8)
	b.lathe(MT, xf * Transform3D(Basis(Vector3.RIGHT, PI), Vector3.ZERO), [r * 0.56, w * 0.4, 0, w * 0.42], 8, STEEL * 0.8)


static func _wheelie(b: PB, x: float, z: float, yaw: float, c: Color, lid: Color, n: String) -> void:
	var xf := _at(x, 0, z, yaw)
	var sec := []
	for e: Array in [[0.08, 0.2, 0.21], [0.86, 0.265, 0.28], [0.9, 0.285, 0.31], [0.95, 0.285, 0.31]]:
		var row := []
		for q: Vector2 in [Vector2(-1, -1), Vector2(-0.8, -1), Vector2(0.8, -1), Vector2(1, -0.8), Vector2(1, 0.8), Vector2(0.8, 1), Vector2(-0.8, 1), Vector2(-1, 0.8), Vector2(-1, -1)]:
			row.append(xf * _v(q.x * e[1], e[0], q.y * e[2]))
		sec.append(row)
	b.loft(F, sec, c)
	var lidxf := xf * Transform3D(Basis(Vector3.RIGHT, 0.07), _v(0, 0.95, 0.0))
	b.bv(F, 0, 0, 0.01, 0.6, 0.07, 0.68, 0.035, lid, lidxf)
	b.box(F, xf * _at(0, 0.975, -0.06), _v(0.55, 0.06, 0.5), c * 0.7)
	b.bar(F, xf * _v(-0.24, 0.93, -0.36), xf * _v(0.24, 0.93, -0.36), 0.035, 0.035, c * 0.7)
	for s: float in [-0.27, 0.27]:
		b.lathe(F, xf * Transform3D(Basis(Vector3.BACK, PI / 2), _v(s, 0.1, -0.24)), [0, -0.03, 0.1, -0.03, 0.1, 0.03, 0, 0.03], 9, BLACK)
		b.bar(F, xf * _v(s * 0.7, 0.3, 0.235), xf * _v(s * 0.7, 0.8, 0.28), 0.03, 0.02, c * 0.8)
	b.text(F, xf * Transform3D(Basis(Vector3.RIGHT, -0.09), _v(0, 0.62, 0.277)), n, 0.13, Color(0.85, 0.85, 0.8))


static func _p_bin_wheelie(b: PB) -> void:
	_wheelie(b, 0, 0, 0, Color(0.07, 0.075, 0.08), Color(0.09, 0.32, 0.12), "42")


static func _p_bin_dumpster(b: PB) -> void:
	var c := Color(0.08, 0.27, 0.16)
	b.ext(MT, Transform3D(Basis(Vector3.UP, PI / 2), _v(0, 0.16, 0)), PackedVector2Array([Vector2(-0.4, 0), Vector2(0.4, 0), Vector2(0.5, 0.95), Vector2(-0.5, 0.95)]), 1.3, c)
	for k in 5:   # pressed ribs
		var x := -0.52 + k * 0.26
		b.bar(MT, _v(x, 0.2, 0.425), _v(x, 1.0, 0.505), 0.06, 0.03, c * 1.15)
		b.bar(MT, _v(x, 0.2, -0.425), _v(x, 1.0, -0.505), 0.06, 0.03, c * 1.15)
	b.bx(MT, 0, 1.06, 0, 1.4, 0.06, 1.08, c * 0.8)
	b.bx(F, 0, 1.1, -0.2, 1.3, 0.12, 0.62, BLACK)
	b.box(F, _at(0, 1.2, 0.0, 0, 0.12), _v(1.36, 0.05, 1.1), Color(0.05, 0.055, 0.06))
	b.box(F, _at(0, 1.235, 0.0, 0, 0.12), _v(1.1, 0.03, 0.8), Color(0.07, 0.075, 0.08))
	b.quad(F, _v(-0.68, 1.1, 0.5), _v(-0.68, 1.12, 0.52), _v(0.68, 1.12, 0.52), _v(0.68, 1.1, 0.5), BLACK)
	for s: float in [-1.0, 1.0]:
		b.rod(MT, _v(s * 0.65, 0.92, 0), _v(s * 0.78, 0.92, 0), 0.03, STEEL, 6, true)
		for z: float in [-0.36, 0.36]:
			_wheel(b, _v(s * 0.52, 0.09, z), 0.09, 0.05)
			b.bx(MT, s * 0.52, 0.12, z, 0.09, 0.07, 0.09, STEEL * 0.7)
	b.bx(F, 0.0, 0.55, 0.5, 0.5, 0.2, 0.02, Color(0.85, 0.82, 0.7))
	b.txt(F, 0.0, 0.65, 0.512, "TRADE WASTE", 0.045, BLACK)


static func _bag(b: PB, x: float, z: float, r: float, sd: int, c: Color, y := 0.0) -> void:
	b.boulder(F, _v(x, y + r * 0.72, z), _v(r, r * 0.78, r * 0.95), sd, 0.13, 8, 6, c)
	b.lat(F, x, y + r * 1.38, z, [0.05, 0, 0.025, 0.05, 0.06, 0.12, 0, 0.09], 5, c * 1.2)


static func _p_bins_bags(b: PB) -> void:
	var k := Color(0.05, 0.05, 0.06)
	_bag(b, -0.42, 0.05, 0.3, 1, k)
	_bag(b, 0.12, -0.12, 0.34, 2, k * 1.2)
	_bag(b, 0.52, 0.12, 0.25, 3, Color(0.09, 0.09, 0.1))
	_bag(b, -0.12, 0.28, 0.23, 4, Color(0.1, 0.2, 0.32))
	_bag(b, -0.18, -0.08, 0.25, 5, k, 0.4)
	b.box(F, _at(0.62, 0.13, -0.24, 0.4), _v(0.42, 0.26, 0.3), Color(0.5, 0.36, 0.22))
	b.box(F, _at(0.62, 0.262, -0.24, 0.4), _v(0.06, 0.005, 0.3), Color(0.68, 0.55, 0.36))
	b.lathe(F, Transform3D(Basis(Vector3.BACK, 1.45), _v(0.2, 0.035, 0.42)), [0, 0, 0.034, 0.005, 0.034, 0.15, 0.013, 0.2, 0.013, 0.26, 0, 0.26], 7, Color(0.1, 0.25, 0.1))
	b.box(F, _at(-0.55, 0.03, 0.42, 0.5), _v(0.2, 0.05, 0.2), Color(0.85, 0.8, 0.7))


static func _p_skip(b: PB) -> void:
	var c := Color(0.75, 0.5, 0.05)
	var o := 0.035
	# side profile: trapezium, open top
	var lo := PackedVector2Array([Vector2(-1.0, 0.06), Vector2(1.0, 0.06), Vector2(1.72, 1.18), Vector2(-1.72, 1.18)])
	for s: float in [-1.0, 1.0]:
		b.ext(MT, _at(0, 0, s * 0.82), lo, 0.05, c)
		for k in 5:
			var t := -0.9 + k * 0.45
			b.bar(MT, _v(t, 0.08, s * 0.865), _v(t * 1.45, 1.16, s * 0.865), 0.07, 0.05, c * 0.88)
		b.bx(MT, 0, 1.16, s * 0.84, 3.52, 0.08, 0.1, c * 0.88)
		b.bar(MT, _v(s * 1.02, 0.08, -0.82), _v(s * 1.02, 0.08, 0.82), 0.1, 0.1, c * 0.8)
		var p := _v(s * 1.0, 0.06, 0); var q := _v(s * 1.72, 1.18, 0)
		var d := _v(0, 0, 0.82 * s)
		b.quad2(MT, p + d, q + d, q - d, p - d, c)
		b.bx(MT, s * 1.73, 1.16, 0, 0.1, 0.08, 1.74, c * 0.88)
		for z: float in [-0.93, 0.93]:
			b.rod(MT, _v(s * 0.95, 0.72, z - signf(z) * 0.06), _v(s * 0.95, 0.72, z + signf(z) * 0.06), 0.045, STEEL, 7, true)
	# rubble inside
	b.boulder(Mats.m("concrete_wall"), _v(-0.4, 0.62, 0), _v(1.2, 0.55, 0.76), 5, 0.12, 9, 5, Color(0.7, 0.62, 0.55))
	b.boulder(Mats.m("concrete_wall"), _v(0.85, 0.65, 0.05), _v(0.7, 0.42, 0.7), 8, 0.18, 8, 5, Color(0.55, 0.5, 0.46))
	b.bar(F, _v(-0.9, 0.9, -0.3), _v(0.6, 1.5, 0.35), 0.2, 0.04, WOOD)
	b.bar(F, _v(0.2, 0.9, 0.45), _v(1.45, 1.32, -0.3), 0.12, 0.05, WOOD * 0.8)
	b.box(F, Transform3D(Basis(Vector3.BACK, 0.35) * Basis(Vector3.UP, 0.3), _v(-1.0, 1.16, 0.2)), _v(0.7, 0.24, 0.9), Color(0.5, 0.45, 0.4))
	b.txt(F, 0, 0.72, 0.905 + o * 0.2, "SKIP IT", 0.2, BLACK)


static func _p_post_box(b: PB) -> void:
	b.lat(F, 0, 0, 0, [0.25, 0, 0.25, 0.16, 0.225, 0.19, 0.225, 1.3, 0.25, 1.33, 0.25, 1.38, 0.27, 1.41, 0.27, 1.46, 0.23, 1.5, 0.12, 1.56, 0, 1.58], 18, RED, [BLACK, BLACK])
	b.bx(F, 0, 1.18, 0.222, 0.26, 0.05, 0.03, RED * 1.15)
	b.bx(F, 0, 1.145, 0.228, 0.22, 0.034, 0.02, Color(0.01, 0.01, 0.01))
	b.bx(F, 0, 0.82, 0.222, 0.15, 0.2, 0.02, WHITE)
	b.txt(F, 0, 0.96, 0.2335, "POST", 0.025, BLACK)
	for k in 5:
		b.bx(F, 0, 0.85 + k * 0.018, 0.2335, 0.11, 0.004, 0.001, Color(0.3, 0.3, 0.3))
	for e: Array in [[-0.16, 0.62, 0.02, 0.44], [0.16, 0.62, 0.02, 0.44]]:
		b.bx(F, e[0], 0.35, 0.155, 0.012, 0.95, 0.03, RED * 0.6)
	b.txt(F, 0, 0.62, 0.232, "E II R", 0.06, Color(0.75, 0.6, 0.25))
	b.lat(MT, 0.12, 0.5, 0.2, [0.018, 0, 0.018, 0.03, 0, 0.03], 6, Color(0.6, 0.5, 0.2))


static func _p_phone_box(b: PB) -> void:
	var w := 0.45
	b.bx(F, 0, 0, 0, 0.94, 0.12, 0.94, BLACK)
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bv(F, sx * (w - 0.05), 0.12, sz * (w - 0.05), 0.11, 2.0, 0.11, 0.015, RED)
	for k in 4:
		var xf := Transform3D(Basis(Vector3.UP, PI * 0.5 * k))
		b.box(F, xf * _at(0, 0.24, w - 0.05), _v(0.8, 0.24, 0.06), RED)
		b.box(F, xf * _at(0, 0.24, w - 0.015), _v(0.6, 0.14, 0.015), RED * 0.8)
		b.box(F, xf * _at(0, 2.08, w - 0.05), _v(0.8, 0.1, 0.06), RED)
		if k == 2:   # back wall is solid
			b.box(F, xf * _at(0, 1.2, w - 0.05), _v(0.8, 1.7, 0.04), RED)
		else:
			b.quad(GS, xf * _v(-0.36, 0.36, w - 0.05), xf * _v(-0.36, 2.03, w - 0.05), xf * _v(0.36, 2.03, w - 0.05), xf * _v(0.36, 0.36, w - 0.05), Color(1.0, 0.93, 0.8, 0.14))
			for q in 7:
				b.box(F, xf * _at(0, 0.36 + (q + 1) * 0.209, w - 0.045), _v(0.72, 0.018, 0.03), RED)
			for x: float in [-0.24, 0.24]:
				b.box(F, xf * _at(x, 1.2, w - 0.045), _v(0.022, 1.68, 0.03), RED)
		# lit TELEPHONE sign
		b.box(F, xf * _at(0, 2.215, w + 0.0), _v(0.8, 0.17, 0.05), RED)
		b.box(GL, xf * _at(0, 2.215, w + 0.024), _v(0.66, 0.1, 0.01), _g(1.0, 0.85, 0.55, 0.9))
		b.text(GL, xf * _at(0, 2.215, w + 0.031), "TELEPHONE", 0.062, INK)
		b.box(F, xf * _at(0, 2.32, w - 0.01), _v(0.92, 0.035, 0.07), RED)
		b.tri(F, xf * _v(-0.42, 2.34, w - 0.02), xf * _v(0, 2.45, w - 0.03), xf * _v(0.42, 2.34, w - 0.02), RED)
	b.bx(F, 0, 2.13, 0, 0.88, 0.17, 0.88, RED * 0.7)
	b.lathe(F, Transform3D(Basis(Vector3.UP, PI / 4), _v(0, 2.33, 0)), [0.62, 0, 0.56, 0.07, 0.38, 0.14, 0.16, 0.18, 0, 0.19], 4, RED)
	b.bx(MT, 0.37, 1.1, w - 0.01, 0.03, 0.14, 0.03, Color(0.7, 0.6, 0.3))
	# inside, with baked light
	var i := PB.new()
	i.quad(F, _v(-0.38, 0.13, -0.36), _v(-0.38, 2.1, -0.36), _v(0.38, 2.1, -0.36), _v(0.38, 0.13, -0.36), Color(0.75, 0.72, 0.62))
	i.quad(F, _v(-0.38, 0.13, 0.4), _v(-0.38, 0.13, -0.4), _v(0.38, 0.13, -0.4), _v(0.38, 0.13, 0.4), Color(0.35, 0.33, 0.3))
	i.bx(F, 0, 0.95, -0.27, 0.36, 0.75, 0.16, Color(0.12, 0.13, 0.14))
	i.bx(F, 0.06, 1.3, -0.18, 0.18, 0.24, 0.03, Color(0.6, 0.62, 0.64))
	i.bx(F, -0.12, 1.22, -0.16, 0.06, 0.24, 0.06, BLACK)
	i.bx(F, 0, 0.9, -0.24, 0.6, 0.03, 0.24, Color(0.3, 0.3, 0.32))
	i.bx(F, 0.27, 1.35, -0.35, 0.16, 0.4, 0.01, Color(0.9, 0.5, 0.6))
	b.add_baked(i, [[_v(0, 2.0, 0.1), Color(1, 0.88, 0.66), 1.7]], 0.16)
	b.quad(GL, _v(-0.18, 2.12, -0.18), _v(-0.18, 2.12, 0.18), _v(0.18, 2.12, 0.18), _v(0.18, 2.12, -0.18), _g(1, 0.9, 0.7, 2.6))


static func _p_bollard(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.11, 0, 0.11, 0.06, 0.08, 0.1, 0.07, 0.72, 0.088, 0.74, 0.088, 0.78, 0.06, 0.82, 0.085, 0.89, 0.07, 0.96, 0, 1.0], 10, Color(0.06, 0.065, 0.075), [BLACK, BLACK, BLACK, BLACK, WHITE, BLACK])
	b.lat(F, 0, 0.6, 0, [0.0735, 0, 0.073, 0.06], 10, WHITE)


static func _p_bollard_stone(b: PB) -> void:
	b.lat(Mats.m("render"), 0, 0, 0, [0.2, 0, 0.2, 0.08, 0.17, 0.11, 0.145, 0.62, 0.17, 0.66, 0.17, 0.72, 0.12, 0.81, 0, 0.85], 8, Color(0.55, 0.54, 0.5))


static func _p_parking_meter(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.09, 0, 0.09, 0.02, 0.035, 0.04, 0.035, 1.05], 8, DARK)
	b.bv(MT, 0, 1.03, 0, 0.2, 0.3, 0.15, 0.03, Color(0.12, 0.17, 0.27))
	b.lathe(MT, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(0, 1.33, -0.07)), [0, 0, 0.1, 0.0, 0.1, 0.14, 0, 0.14], 12, Color(0.12, 0.17, 0.27))
	b.lathe(GL, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(0, 1.33, 0.0705)), [0.07, 0, 0, 0.002], 12, _g(0.35, 0.6, 0.3, 0.5))
	b.bx(F, 0, 1.18, 0.076, 0.03, 0.05, 0.004, BLACK)
	b.bx(F, 0, 1.07, 0.076, 0.12, 0.06, 0.004, Color(0.8, 0.75, 0.3))
	b.txt(F, 0, 1.1, 0.0785, "P", 0.045, BLACK)


static func _p_bus_shelter(b: PB) -> void:
	var c := Color(0.1, 0.12, 0.14)
	for x: float in [-2.02, -0.62, 0.78, 2.02]:
		b.bx(MT, x, 0, -0.68, 0.08, 2.42, 0.08, c)
		b.bx(MT, x, 0, -0.68, 0.16, 0.02, 0.16, c)
		b.bar(MT, _v(x, 2.4, -0.68), _v(x, 2.52, 0.66), 0.06, 0.07, c)
	b.bx(MT, 2.02, 0, 0.56, 0.08, 2.5, 0.08, c)
	# curved roof
	for k in 4:
		var z0 := -0.78 + k * 0.4; var z1 := z0 + 0.4
		var y0 := 2.44 + 0.16 * sin((k) / 4.0 * PI * 0.75); var y1 := 2.44 + 0.16 * sin((k + 1) / 4.0 * PI * 0.75)
		b.quad(MT, _v(-2.14, y0, z0), _v(2.14, y0, z0), _v(2.14, y1, z1), _v(-2.14, y1, z1), c * 0.0 + Color(0, 0, 0))
		var bu := b._bucket(MT)
		var n0 := bu.v.size() - 4
		for q in 4: bu.c[n0 + q] = Color(0.2, 0.22, 0.25)
		b.quad(MT, _v(-2.14, y0 + 0.05, z0), _v(-2.14, y1 + 0.05, z1), _v(2.14, y1 + 0.05, z1), _v(2.14, y0 + 0.05, z0), Color(0.2, 0.22, 0.25))
	# fascia
	b.bx(MT, 0, 2.5, 0.84, 4.32, 0.17, 0.06, Color(0.62, 0.07, 0.07))
	b.txt(GL, -1.3, 2.585, 0.873, "BUS STOP", 0.09, _g(1, 1, 1, 1.4))
	b.txt(GL, 1.1, 2.585, 0.873, "City Buses  1  N1", 0.07, _g(1, 1, 1, 1.0))
	for s: float in [-2.13, 2.13]:
		b.ext(MT, Transform3D(Basis(Vector3.UP, PI / 2), _v(s, 0, 0)), PackedVector2Array([Vector2(0.78, 2.42), Vector2(-0.8, 2.52), Vector2(-0.8, 2.66), Vector2(0.1, 2.68), Vector2(0.78, 2.52)]), 0.05, c)
	# glass back and rails
	for e: Array in [[-1.32, 1.32], [0.08, 1.32], [1.4, 1.16]]:
		b.quad2(GS, _v(e[0] - e[1] * 0.5, 0.25, -0.68), _v(e[0] - e[1] * 0.5, 2.3, -0.68), _v(e[0] + e[1] * 0.5, 2.3, -0.68), _v(e[0] + e[1] * 0.5, 0.25, -0.68), Color(0.65, 0.8, 0.85, 0.13))
		b.bx(F, e[0], 1.35, -0.68, float(e[1]), 0.05, 0.005, Color(0.8, 0.82, 0.82))
	b.bx(MT, 0, 0.2, -0.68, 4.0, 0.05, 0.05, c)
	b.bx(MT, 0, 2.3, -0.68, 4.0, 0.05, 0.05, c)
	# bench
	b.bx(MT, -0.6, 0.48, -0.4, 2.3, 0.05, 0.3, Color(0.62, 0.07, 0.07))
	for x: float in [-1.5, 0.3]:
		b.bar(MT, _v(x, 0.5, -0.4), _v(x, 0.35, -0.66), 0.05, 0.05, c)
	# timetable
	b.bx(MT, 0.45, 1.05, -0.62, 0.5, 0.75, 0.04, c)
	b.bx(GL, 0.45, 1.08, -0.597, 0.44, 0.69, 0.006, _g(0.9, 0.95, 1.0, 0.75))
	for k in 9:
		b.bx(F, 0.45 - 0.03 * (k % 3), 1.14 + k * 0.062, -0.593, 0.34 - 0.06 * (k % 3), 0.02, 0.001, Color(0.15, 0.2, 0.3) if k < 8 else RED)
	# lit ad panel at the +X end, both faces
	b.bx(MT, 2.02, 0.2, -0.05, 0.14, 2.0, 1.2, c)
	for s: float in [-1.0, 1.0]:
		var xf := Transform3D(Basis(Vector3.UP, s * PI / 2), _v(2.02 + s * 0.076, 1.25, -0.05))
		b.gq(GL, xf * _v(-0.52, -0.85, 0), xf * _v(-0.52, 0.85, 0), xf * _v(0.52, 0.85, 0), xf * _v(0.52, -0.85, 0), _g(0.9, 0.04, 0.2, 0.9), _g(0.06, 0.03, 0.6, 0.9))
		b.ext(GL, xf * _at(0, 0.02, 0.002), _circle(0.36, 16), 0.0, _g(1.0, 0.45, 0.02, 1.0), Color(-1, 0, 0), false)
		b.ext(GL, xf * _at(0, 0.02, 0.004), PackedVector2Array([Vector2(-0.2, 0.22), Vector2(-0.03, -0.02), Vector2(-0.03, -0.24), Vector2(-0.13, -0.27), Vector2(0.13, -0.27), Vector2(0.03, -0.24), Vector2(0.03, -0.02), Vector2(0.2, 0.22)]), 0.0, _g(1, 1, 1, 1.7), Color(-1, 0, 0), false)
		b.text(GL, xf * _at(0, 0.62, 0.004), "BIG NIGHT", 0.13, _g(1, 1, 1, 1.9))
		b.text(GL, xf * _at(0, -0.55, 0.004), "2 for 1", 0.17, _g(1, 1, 0.6, 1.9))
	# roof light
	b.bx(GL, -0.4, 2.5, 0.0, 1.8, 0.03, 0.09, _g(0.85, 0.95, 1.0, 2.6))


static func _p_bus_pole(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.09, 0, 0.09, 0.02, 0.04, 0.03, 0.038, 2.85, 0, 2.88], 8, Color(0.2, 0.21, 0.23))
	b.bx(F, 0.27, 2.28, 0, 0.46, 0.5, 0.04, RED)
	for s: float in [-1.0, 1.0]:
		var xf := Transform3D(Basis(Vector3.UP, 0.0 if s > 0 else PI), _v(0.27, 2.53, s * 0.022))
		b.ext(F, xf * _at(0, 0.09, 0), _circle(0.12, 14), 0.0, WHITE, Color(-1, 0, 0), false)
		b.text(F, xf * _at(0, 0.09, 0.002), "BUS", 0.07, RED)
		b.text(F, xf * _at(0, -0.12, 0.002), "1  N1", 0.08, WHITE)
	b.bx(MT, 0, 1.15, 0.05, 0.34, 0.5, 0.04, Color(0.2, 0.21, 0.23))
	b.bx(F, 0, 1.18, 0.071, 0.29, 0.44, 0.003, WHITE)
	for k in 8:
		b.bx(F, -0.01 * (k % 3), 1.22 + k * 0.045, 0.0735, 0.23 - 0.03 * (k % 3), 0.016, 0.001, Color(0.2, 0.2, 0.25) if k < 7 else RED)


static func _p_taxi_sign(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.12, 0, 0.12, 0.05, 0.055, 0.09, 0.05, 2.25], 9, DARK)
	b.bv(MT, 0, 2.2, 0, 1.0, 0.5, 0.2, 0.05, DARK, Transform3D.IDENTITY, true)
	for s: float in [-1.0, 1.0]:
		var xf := Transform3D(Basis(Vector3.UP, 0.0 if s > 0 else PI), _v(0, 2.45, s * 0.102))
		b.box(GL, xf, _v(0.9, 0.4, 0.012), _g(1.0, 0.45, 0.02, 1.2))
		b.text(GL, xf * _at(0, 0.03, 0.008), "TAXI", 0.25, INK)
		b.text(GL, xf * _at(0, -0.155, 0.008), "queue here", 0.05, INK)
	b.bx(F, 0, 1.2, 0.055, 0.34, 0.45, 0.015, WHITE)
	b.txt(F, 0, 1.55, 0.064, "RANK", 0.06, BLACK)
	b.txt(F, 0, 1.42, 0.064, "24 hr", 0.05, RED)
	for k in 3:
		b.bx(F, 0, 1.25 + k * 0.04, 0.064, 0.24, 0.012, 0.001, Color(0.3, 0.3, 0.3))


static func _p_atm(b: PB) -> void:
	var c := Color(0.09, 0.22, 0.42)
	b.bv(MT, 0, 0, -0.03, 0.9, 2.2, 0.24, 0.02, STEEL * 0.8)
	b.bx(F, 0, 1.98, 0.08, 0.84, 0.17, 0.05, c)
	b.txt(GL, 0, 2.065, 0.107, "CASH", 0.1, _g(0.7, 0.9, 1.0, 2.2))
	b.bx(F, 0, 0.75, 0.085, 0.72, 1.17, 0.02, c)
	b.bx(F, 0, 1.3, 0.096, 0.5, 0.42, 0.015, BLACK)
	b.bx(GL, 0, 1.33, 0.105, 0.42, 0.35, 0.006, _g(0.1, 0.35, 0.85, 1.4))
	b.txt(GL, 0, 1.58, 0.11, "Insert card", 0.034, _g(1, 1, 1, 1.8))
	b.txt(GL, 0, 1.45, 0.11, "Free cash", 0.045, _g(1, 0.9, 0.3, 1.8))
	for k in 4:
		for s: float in [-0.29, 0.29]:
			b.bx(MT, s, 1.36 + k * 0.08, 0.1, 0.05, 0.035, 0.02, GALV)
	# shelf with keypad
	b.ext(MT, Transform3D(Basis(Vector3.UP, PI / 2), _v(0, 1.0, 0.09)), PackedVector2Array([Vector2(0, 0), Vector2(0, 0.24), Vector2(-0.18, 0.08), Vector2(-0.18, 0)]), 0.7, GALV * 0.9)
	var kx := Transform3D(Basis(Vector3.RIGHT, -0.84), _v(-0.02, 1.165, 0.185))
	for i in 12:
		b.box(MT, kx * _at((i % 3 - 1) * 0.045, (i / 3 - 1.5) * 0.042, 0), _v(0.034, 0.03, 0.02), DARK)
	b.bx(F, 0.25, 1.2, 0.17, 0.12, 0.03, 0.05, BLACK)
	b.bx(GL, 0.25, 1.232, 0.165, 0.12, 0.012, 0.06, _g(0.1, 1.0, 0.3, 2.4))
	b.bx(F, 0, 0.88, 0.1, 0.36, 0.06, 0.02, BLACK)
	b.bx(MT, 0, 0.86, 0.12, 0.4, 0.02, 0.05, STEEL)
	b.bx(GL, 0, 1.955, 0.1, 0.7, 0.02, 0.05, _g(0.8, 0.9, 1.0, 2.4))
	b.bx(F, -0.32, 0.5, 0.096, 0.14, 0.18, 0.004, Color(0.85, 0.7, 0.1))


static func _p_ticket_machine(b: PB) -> void:
	var c := Color(0.1, 0.13, 0.3)
	b.bv(F, 0, 0, 0, 0.8, 1.8, 0.5, 0.035, c)
	b.bx(F, 0, 1.55, 0.25, 0.74, 0.2, 0.02, Color(0.9, 0.45, 0.05))
	b.txt(F, 0, 1.65, 0.262, "TICKETS", 0.09, WHITE)
	b.bx(MT, 0, 0.62, 0.25, 0.7, 0.9, 0.02, STEEL)
	b.bx(GL, -0.08, 1.08, 0.263, 0.44, 0.36, 0.008, _g(0.12, 0.35, 0.8, 1.3))
	for k in 6:
		b.bx(GL, -0.19 + (k % 2) * 0.21, 1.11 + (k / 2) * 0.09, 0.27, 0.18, 0.06, 0.002, _g(0.95, 0.95, 1, 1.4) if k != 3 else _g(1, 0.6, 0.1, 1.6))
	b.txt(GL, -0.08, 1.405, 0.27, "Where to?", 0.03, _g(1, 1, 1, 1.8))
	b.bx(F, 0.25, 1.25, 0.265, 0.1, 0.14, 0.025, BLACK)
	b.bx(GL, 0.25, 1.35, 0.28, 0.07, 0.03, 0.002, _g(0.2, 1, 0.4, 1.6))
	b.bx(F, 0.25, 1.1, 0.262, 0.1, 0.02, 0.01, BLACK)
	b.bx(F, 0, 0.68, 0.262, 0.42, 0.16, 0.01, Color(0.01, 0.01, 0.01))
	b.bx(MT, 0, 0.66, 0.28, 0.46, 0.02, 0.06, GALV)
	b.bx(F, 0, 0, 0, 0.82, 0.08, 0.52, BLACK)


## Simple standing person, for the van and the statue.
static func _figure(b: PB, m: Material, o: Vector3, top: Color, skin: Color, legs: Color, hat: Color) -> void:
	b.lat(m, o.x, o.y, o.z, [0.12, 0, 0.15, 0.4, 0.17, 0.8, 0.16, 0.92], 7, legs)
	b.lat(m, o.x, o.y + 0.9, o.z, [0.17, 0, 0.18, 0.15, 0.22, 0.42, 0.17, 0.52, 0.06, 0.57, 0.06, 0.64], 9, top)
	b.ball(m, o + _v(0, 1.64, 0.02), 0.115, 8, 6, skin, 1.2)
	b.lat(m, o.x, o.y + 1.7, o.z, [0.125, 0, 0.12, 0.05, 0.14, 0.12, 0, 0.16], 8, hat)


static func _p_kebab_van(b: PB) -> void:
	var c := Color(0.82, 0.8, 0.74)
	var r := Color(0.7, 0.07, 0.05)
	var zf := 1.0
	# body shell with a hatch from x -0.95 to 1.85, y 1.25 to 2.25
	var wall := [[-1.45, 0.45, 0.5, 2.1], [2.1, 0.45, 0.4, 2.1]]
	b.bx(MT, -1.2, 0.45, zf - 0.03, 0.5, 2.05, 0.06, c)
	b.bx(MT, 2.075, 0.45, zf - 0.03, 0.45, 2.05, 0.06, c)
	b.bx(MT, 0.45, 0.45, zf - 0.03, 2.8, 0.8, 0.06, c)
	b.bx(MT, 0.45, 2.25, zf - 0.03, 2.8, 0.25, 0.06, c)
	b.quad(MT, _v(2.3, 0.45, zf), _v(2.3, 2.5, zf), _v(2.3, 2.5, -zf), _v(2.3, 0.45, -zf), c)
	b.quad(MT, _v(2.3, 0.45, -zf), _v(2.3, 2.5, -zf), _v(-1.45, 2.5, -zf), _v(-1.45, 0.45, -zf), c)
	b.quad(MT, _v(-1.45, 2.5, zf), _v(-1.45, 2.5, -zf), _v(2.3, 2.5, -zf), _v(2.3, 2.5, zf), c * 0.8)
	for e: Array in [[_v(-1.45, 2.5, zf), _v(2.3, 2.5, zf)], [_v(-1.45, 2.5, -zf), _v(2.3, 2.5, -zf)], [_v(2.3, 2.5, -zf), _v(2.3, 2.5, zf)], [_v(2.3, 0.45, zf), _v(2.3, 2.5, zf)], [_v(2.3, 0.45, -zf), _v(2.3, 2.5, -zf)]]:
		b.bar(MT, e[0], e[1], 0.07, 0.07, r)
	# cab at the -X end
	var cab := PackedVector2Array([Vector2(-2.3, 0.4), Vector2(-1.45, 0.4), Vector2(-1.45, 2.3), Vector2(-1.6, 2.3), Vector2(-2.12, 1.35), Vector2(-2.3, 1.2)])
	b.ext(MT, _at(0, 0, 0), cab, 1.9, r)
	b.quad(MT, _v(-1.45, 2.3, -0.95), _v(-1.45, 2.5, -0.95), _v(-1.45, 2.5, 0.95), _v(-1.45, 2.3, 0.95), c)
	b.quad(GL, _v(-2.10, 1.42, -0.8), _v(-1.68, 2.19, -0.8), _v(-1.68, 2.19, 0.8), _v(-2.10, 1.42, 0.8), _g(0.05, 0.07, 0.1, 0.2))
	for s: float in [-1.0, 1.0]:
		var gz := s * 0.956
		var p := [_v(-1.98, 1.35, gz), _v(-1.62, 2.02, gz), _v(-1.52, 2.02, gz), _v(-1.52, 1.35, gz)]
		if s > 0.0: b.quad(GL, p[0], p[1], p[2], p[3], _g(0.05, 0.07, 0.1, 0.2))
		else: b.quad(GL, p[3], p[2], p[1], p[0], _g(0.05, 0.07, 0.1, 0.2))
		b.box(GL, _at(-2.305, 0.85, s * 0.68), _v(0.03, 0.17, 0.26), _g(1.0, 0.95, 0.8, 0.8))
		b.box(GL, _at(2.31, 0.85, s * 0.85), _v(0.03, 0.26, 0.12), _g(1.0, 0.08, 0.04, 0.6))
		b.box(F, _at(-2.32, 0.5, 0), _v(0.12, 0.2, 1.9), DARK)
		b.box(MT, _at(-1.85, 1.35, s * 1.08), _v(0.1, 0.22, 0.14), BLACK)
		for x: float in [-1.75, 1.35]:
			_wheel(b, _v(x, 0.34, s * 0.86), 0.34, 0.22, false)
			b.ext(F, _at(x, 0.36, s * 1.0), PackedVector2Array([Vector2(-0.44, 0.1), Vector2(0.44, 0.1), Vector2(0.3, 0.42), Vector2(-0.3, 0.42)]), 0.05, BLACK)
		b.bx(MT, 0.4, 0.62, s * 1.005, 3.8, 0.1, 0.01, r)
	b.bx(F, 0, 0.3, 0, 4.4, 0.16, 1.7, BLACK)
	b.bx(MT, -2.33, 0.95, 0, 0.03, 0.18, 0.9, DARK)
	# counter, awning
	b.bx(MT, 0.45, 1.2, zf + 0.14, 2.9, 0.05, 0.34, GALV)
	for k in 10:
		var x0 := -0.98 + k * 0.286
		var cc := r if k % 2 == 0 else WHITE
		b.quad2(F, _v(x0, 2.12, zf + 1.0), _v(x0, 2.44, zf + 0.02), _v(x0 + 0.286, 2.44, zf + 0.02), _v(x0 + 0.286, 2.12, zf + 1.0), cc)
		b.quad2(F, _v(x0, 1.98, zf + 1.0), _v(x0, 2.12, zf + 1.0), _v(x0 + 0.286, 2.12, zf + 1.0), _v(x0 + 0.286, 1.98, zf + 1.0), cc)
	for x: float in [-0.95, 1.85]:
		b.bar(MT, _v(x, 1.7, zf), _v(x, 2.13, zf + 0.97), 0.025, 0.025, STEEL)
	# roof sign
	b.bx(MT, 0.45, 2.5, zf - 0.12, 2.6, 0.5, 0.1, DARK)
	b.bx(GL, 0.45, 2.53, zf - 0.065, 2.5, 0.44, 0.01, _g(1.0, 0.16, 0.05, 0.85))
	b.txt(GL, 0.45, 2.77, zf - 0.055, "KEBAB KING", 0.24, _g(1.0, 0.8, 0.2, 2.4))
	b.txt(F, 0.45, 0.93, zf + 0.004, "KEBABS  BURGERS  CHIPS", 0.12, r)
	# bulbs under the awning
	for k in 8:
		b.ball(GL, _v(-0.85 + k * 0.37, 2.07, zf + 0.94), 0.035, 5, 4, _g(1.0, 0.75, 0.35, 3.2))
	# menu
	b.bx(F, -1.2, 1.35, zf + 0.012, 0.42, 0.8, 0.03, BLACK)
	b.bx(GL, -1.2, 1.38, zf + 0.029, 0.37, 0.74, 0.004, _g(1.0, 0.9, 0.7, 0.9))
	b.txt(F, -1.2, 2.05, zf + 0.033, "MENU", 0.06, r)
	for k in 8:
		b.bx(F, -1.25, 1.43 + k * 0.07, zf + 0.033, 0.2, 0.022, 0.001, BLACK)
		b.bx(F, -1.07, 1.43 + k * 0.07, zf + 0.033, 0.06, 0.022, 0.001, r)
	# inside
	var i := PB.new()
	var st := Color(0.66, 0.67, 0.68)
	i.quad(F, _v(-0.98, 1.1, -0.9), _v(-0.98, 2.42, -0.9), _v(1.88, 2.42, -0.9), _v(1.88, 1.1, -0.9), st)
	i.quad(F, _v(-0.98, 1.1, 0.94), _v(-0.98, 2.42, 0.94), _v(-0.98, 2.42, -0.9), _v(-0.98, 1.1, -0.9), st)
	i.quad(F, _v(1.88, 1.1, -0.9), _v(1.88, 2.42, -0.9), _v(1.88, 2.42, 0.94), _v(1.88, 1.1, 0.94), st)
	i.quad(F, _v(-0.98, 2.42, -0.9), _v(-0.98, 2.42, 0.94), _v(1.88, 2.42, 0.94), _v(1.88, 2.42, -0.9), WHITE)
	i.quad(F, _v(-0.98, 1.1, 0.94), _v(-0.98, 1.1, -0.9), _v(1.88, 1.1, -0.9), _v(1.88, 1.1, 0.94), DARK)
	i.bx(F, 0.45, 1.0, -0.68, 2.8, 0.25, 0.42, st)
	i.bx(F, 0.9, 1.85, -0.78, 1.7, 0.04, 0.22, st)
	for k in 9:   # bottles
		i.lat(F, 0.2 + k * 0.17, 1.89, -0.78, [0.035, 0, 0.035, 0.12, 0.012, 0.16, 0.012, 0.2], 5, [Color(0.8, 0.1, 0.05), Color(0.9, 0.7, 0.1), WHITE][k % 3])
	i.lat(F, -0.55, 1.25, -0.45, [0.2, 0, 0.2, 0.04, 0.09, 0.05, 0.15, 0.2, 0.19, 0.5, 0.2, 0.75, 0.12, 0.82, 0.02, 0.84, 0.02, 1.0], 10, Color(0.42, 0.2, 0.09))   # doner
	i.bx(F, -0.55, 1.25, -0.72, 0.4, 0.95, 0.08, DARK)
	_figure(i, F, _v(0.4, 0.4, -0.1), Color(0.5, 0.55, 0.62), Color(0.62, 0.38, 0.26), DARK, Color(0.7, 0.7, 0.7))
	i.bx(F, 0.4, 0.9, 0.11, 0.28, 0.72, 0.02, r)
	for s: float in [-1.0, 1.0]:
		i.bar(F, _v(0.4 + s * 0.21, 1.78, -0.1), _v(0.4 + s * 0.27, 1.5, 0.12), 0.09, 0.09, Color(0.5, 0.55, 0.62))
		i.bar(F, _v(0.4 + s * 0.27, 1.5, 0.12), _v(0.4 + s * 0.1, 1.44, 0.42), 0.07, 0.07, Color(0.62, 0.38, 0.26))
	i.bx(F, 0.4, 1.41, 0.4, 0.3, 0.03, 0.2, Color(0.8, 0.62, 0.35))
	i.bx(F, 1.45, 1.25, 0.72, 0.7, 0.3, 0.3, st)
	i.bx(F, 1.45, 1.55, 0.72, 0.6, 0.03, 0.24, Color(0.75, 0.5, 0.15))
	i.bx(F, 0.45, 1.23, 0.82, 2.8, 0.03, 0.26, GALV)
	b.add_baked(i, [[_v(0.1, 2.35, 0.3), Color(1, 0.78, 0.48), 2.6], [_v(1.4, 2.35, 0.2), Color(1, 0.8, 0.5), 1.6], [_v(-0.55, 1.75, -0.1), Color(1, 0.35, 0.1), 0.5]], 0.14)
	b.bx(GL, 0.5, 2.38, 0.3, 1.8, 0.03, 0.08, _g(1.0, 0.86, 0.6, 3.0))
	b.bar(GL, _v(-0.55, 1.35, -0.66), _v(-0.55, 2.1, -0.66), 0.3, 0.02, _g(1.0, 0.25, 0.04, 2.4))


static func _p_offy_front(b: PB) -> void:
	var c := Color(0.07, 0.24, 0.17)
	var z0 := -0.4
	# pilasters, fascia, stall risers
	for s: float in [-1.0, 1.0]:
		b.bv(F, s * 1.5, 0, -0.03, 0.2, 2.62, 0.72, 0.02, c)
		b.bx(F, s * 1.5, 0, -0.01, 0.24, 0.25, 0.76, c * 0.8)
		b.bx(F, s * 0.96, 0, 0.18, 0.9, 0.55, 0.12, c)
		b.bx(F, s * 0.96, 0.12, 0.245, 0.74, 0.32, 0.015, c * 1.5)
		b.bx(F, s * 0.96, 0.55, 0.19, 0.92, 0.05, 0.18, WHITE * 0.8)
		b.bx(F, s * 0.52, 0.55, 0.2, 0.05, 1.85, 0.07, WHITE * 0.8)
		b.bx(F, s * 0.96, 1.92, 0.2, 0.9, 0.04, 0.06, WHITE * 0.8)
		b.quad(GS, _v(s * 0.96 - 0.44, 0.6, 0.2), _v(s * 0.96 - 0.44, 2.4, 0.2), _v(s * 0.96 + 0.44, 2.4, 0.2), _v(s * 0.96 + 0.44, 0.6, 0.2), Color(0.8, 0.95, 0.95, 0.1))
	b.bx(F, 0, 2.42, -0.03, 3.2, 0.62, 0.74, c * 0.7)
	b.bx(F, 0, 3.02, 0.0, 3.2, 0.06, 0.8, c)
	b.bx(GL, 0, 2.47, 0.342, 3.0, 0.5, 0.01, _g(0.05, 0.2, 0.12, 0.5))
	b.neon(GL, 0, 2.55, 0.375, "24H OFFY", 0.32, 0.016, _g(1.0, 0.015, 0.12, 3.0))
	for q: Array in [[_v(-1.44, 2.49, 0.36), _v(1.44, 2.49, 0.36)], [_v(-1.44, 2.95, 0.36), _v(1.44, 2.95, 0.36)], [_v(-1.44, 2.49, 0.36), _v(-1.44, 2.95, 0.36)], [_v(1.44, 2.49, 0.36), _v(1.44, 2.95, 0.36)]]:
		b.rod(GL, q[0], q[1], 0.01, _g(0.02, 0.4, 1.0, 2.4), 4)
	# awning
	for k in 12:
		var x0 := -1.5 + k * 0.25
		var cc := Color(0.08, 0.35, 0.22) if k % 2 == 0 else WHITE
		b.quad2(F, _v(x0, 2.16, 0.95), _v(x0, 2.44, 0.35), _v(x0 + 0.25, 2.44, 0.35), _v(x0 + 0.25, 2.16, 0.95), cc)
		b.tri2(F, _v(x0, 2.16, 0.95), _v(x0 + 0.25, 2.16, 0.95), _v(x0 + 0.125, 2.02, 0.95), cc)
	# door in the recess
	b.bx(F, 0, 0.0, 0.05, 1.0, 0.05, 0.55, Color(0.4, 0.4, 0.4))
	for s: float in [-1.0, 1.0]:
		b.bx(MT, s * 0.46, 0.06, -0.12, 0.06, 2.2, 0.06, STEEL)
	b.bx(MT, 0, 2.2, -0.12, 0.98, 0.06, 0.06, STEEL)
	b.bx(MT, 0, 0.9, -0.12, 0.9, 0.05, 0.05, STEEL)
	b.quad(GS, _v(-0.44, 0.1, -0.12), _v(-0.44, 2.2, -0.12), _v(0.44, 2.2, -0.12), _v(0.44, 0.1, -0.12), Color(0.8, 0.95, 0.95, 0.12))
	b.bar(MT, _v(0.34, 0.8, -0.07), _v(0.34, 1.4, -0.07), 0.03, 0.03, GALV)
	b.neon(GL, -0.96, 1.6, 0.225, "OPEN", 0.17, 0.01, _g(0.03, 1.0, 0.15, 2.0))
	b.neon(GL, 0.96, 1.6, 0.225, "BEER", 0.17, 0.01, _g(1.0, 0.35, 0.02, 2.4))
	# inside with shelves of bottles, baked light
	var i := PB.new()
	var w := Color(0.72, 0.7, 0.64)
	i.quad(F, _v(-1.42, 0.05, -0.37), _v(-1.42, 2.42, -0.37), _v(1.42, 2.42, -0.37), _v(1.42, 0.05, -0.37), w)
	i.quad(F, _v(-1.42, 0.06, 0.15), _v(-1.42, 0.06, -0.37), _v(1.42, 0.06, -0.37), _v(1.42, 0.06, 0.15), Color(0.4, 0.38, 0.35))
	var r := _rng(5)
	var cols := [Color(0.1, 0.35, 0.12), Color(0.5, 0.25, 0.08), Color(0.85, 0.8, 0.7), Color(0.65, 0.08, 0.08), Color(0.12, 0.25, 0.6), Color(0.85, 0.6, 0.1)]
	for s: float in [-1.0, 1.0]:
		for row in 4:
			var y := 0.62 + row * 0.38
			i.bx(F, s * 0.98, y, -0.12, 0.86, 0.03, 0.42, WOOD)
			for k in 8:
				var x := s * 0.98 - 0.38 + k * 0.108
				var cc: Color = cols[(r.randi() % 3 + row * 2) % 6]
				var h := r.randf_range(0.2, 0.28)
				i.lat(F, x, y + 0.03, 0.03, [0.038, 0, 0.038, h * 0.6, 0.014, h * 0.8, 0.014, h], 5, cc, [cc, cc, WHITE])
	i.bx(F, 0, 0.06, -0.32, 0.9, 1.0, 0.08, Color(0.45, 0.3, 0.18))   # counter
	for k in 6:
		i.bx(F, -0.35 + k * 0.14, 1.2 + (k % 2) * 0.3, -0.35, 0.11, 0.26, 0.03, cols[k])
	for k in 5:
		i.bx(F, -0.34 + k * 0.17, 1.85, -0.35, 0.14, 0.2, 0.03, cols[5 - k])
	b.add_baked(i, [[_v(-0.9, 2.35, 0.1), Color(1, 0.9, 0.72), 1.6], [_v(0.9, 2.35, 0.1), Color(1, 0.9, 0.72), 1.6], [_v(0, 2.2, 0.0), Color(1, 0.92, 0.8), 1.2]], 0.16)
	b.bx(GL, 0, 2.38, 0.0, 2.6, 0.03, 0.06, _g(1, 0.95, 0.85, 2.8))
	b.quad(F, _v(-1.6, 0, z0), _v(-1.6, 3.0, z0), _v(-1.6, 3.0, 0.3), _v(-1.6, 0, 0.3), c * 0.8)


static func _p_newspaper_stand(b: PB) -> void:
	var c := Color(0.12, 0.2, 0.42)
	b.ext(MT, Transform3D(Basis(Vector3.UP, PI / 2), Vector3.ZERO), PackedVector2Array([Vector2(-0.26, 0.12), Vector2(0.24, 0.12), Vector2(0.24, 1.2), Vector2(0.12, 1.2), Vector2(-0.26, 0.6)]), 0.94, c)
	for s: float in [-0.44, 0.44]:
		b.bx(MT, s, 0, 0, 0.06, 0.13, 0.46, DARK)
		b.bar(MT, _v(s * 1.09, 0.6, 0.27), _v(s * 1.09, 1.2, -0.11), 0.03, 0.06, DARK)
	var xf := Transform3D(Basis(Vector3.RIGHT, -0.565), _v(0, 0.92, 0.075))
	for row in 2:
		for k in 4:
			var x := -0.33 + k * 0.22
			var y := -0.17 + row * 0.33
			b.box(F, xf * _at(x, y, 0.02), _v(0.19, 0.27, 0.03), WHITE * (0.95 if (k + row) % 2 == 0 else 0.82))
			b.box(F, xf * _at(x, y + 0.095, 0.036), _v(0.17, 0.05, 0.002), RED if (k + row) % 2 == 0 else BLACK)
			b.box(F, xf * _at(x - 0.03, y - 0.02, 0.036), _v(0.1, 0.1, 0.002), [Color(0.5, 0.45, 0.4), Color(0.3, 0.4, 0.5), Color(0.6, 0.35, 0.3)][(k + row) % 3])
			for l in 3:
				b.box(F, xf * _at(x, y - 0.09 - l * 0.016, 0.036), _v(0.16, 0.006, 0.002), DARK)
		b.box(MT, xf * _at(0, -0.32 + row * 0.33, 0.04), _v(0.92, 0.03, 0.06), DARK)
	b.bx(F, 0, 0.2, 0.262, 0.84, 0.32, 0.008, Color(0.9, 0.82, 0.2))
	b.txt(F, 0, 0.42, 0.268, "EVENING NEWS", 0.07, BLACK)
	b.txt(F, 0, 0.29, 0.268, "PM IN PIGEON ROW", 0.055, BLACK)


static func _p_a_board(b: PB) -> void:
	for s: float in [-1.0, 1.0]:
		var xf := Transform3D(Basis(Vector3.UP, 0.0 if s > 0 else PI) * Basis(Vector3.RIGHT, -0.21), _v(0, 0, s * 0.21))
		b.box(F, xf * _at(0, 0.5, 0), _v(0.5, 0.84, 0.02), Color(0.05, 0.055, 0.05))
		for x: float in [-0.275, 0.275]:
			b.box(F, xf * _at(x, 0.5, 0), _v(0.05, 1.0, 0.035), WOOD)
		for y: float in [0.1, 0.94]:
			b.box(F, xf * _at(0, y, 0), _v(0.5, 0.05, 0.035), WOOD)
		b.text(F, xf * _at(0, 0.78, 0.012), "HAPPY", 0.085, Color(0.95, 0.9, 0.5))
		b.text(F, xf * _at(0, 0.64, 0.012), "HOUR", 0.1, WHITE)
		b.text(F, xf * _at(0, 0.44, 0.012), "till late", 0.06, Color(0.95, 0.55, 0.65))
		b.text(F, xf * _at(0, 0.26, 0.012), "£3", 0.12, Color(0.6, 0.9, 0.95))


static func _p_cafe_table(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.24, 0, 0.24, 0.02, 0.04, 0.05, 0.03, 0.71], 10, DARK)
	b.lat(MT, 0, 0.71, 0, [0.0, 0, 0.35, 0.0, 0.36, 0.015, 0.35, 0.03, 0, 0.03], 16, GALV)
	b.rod(F, _v(0, 0.7, 0), _v(0, 2.4, 0), 0.02, WHITE, 6)
	var c0 := Color(0.6, 0.08, 0.08)
	for k in 8:
		var a := TAU * k / 8; var e := TAU * (k + 1) / 8
		var p := _v(cos(a) * 1.15, 2.0, -sin(a) * 1.15); var q := _v(cos(e) * 1.15, 2.0, -sin(e) * 1.15)
		var cc := c0 if k % 2 == 0 else Color(0.86, 0.82, 0.72)
		b.tri2(F, p, _v(0, 2.42, 0), q, cc)
		b.quad2(F, p - _v(0, 0.14, 0), p, q, q - _v(0, 0.14, 0), cc)
	b.ball(F, _v(0, 2.45, 0), 0.03, 5, 4, WHITE)
	for s: float in [-1.0, 1.0]:
		var xf := _at(s * 0.68, 0, 0.05 * s, -s * PI / 2)
		for x: float in [-0.18, 0.18]:
			b.tube(MT, [xf * _v(x, 0, 0.2), xf * _v(x, 0.44, 0.17)], [0.012, 0.012], 4, DARK)
			b.tube(MT, [xf * _v(x, 0, -0.22), xf * _v(x, 0.44, -0.18), xf * _v(x, 0.84, -0.25)], [0.012, 0.012, 0.012], 4, DARK)
		b.box(F, xf * _at(0, 0.45, 0), _v(0.4, 0.025, 0.38), WOOD)
		for k in 3:
			b.box(F, xf * _at(0, 0.62 + k * 0.09, -0.21 - k * 0.016), _v(0.4, 0.06, 0.018), WOOD)
	b.lat(F, 0.14, 0.74, 0.12, [0.03, 0, 0.038, 0.14, 0.034, 0.14, 0.028, 0.02], 7, Color(0.8, 0.55, 0.12))
	b.lat(F, -0.13, 0.74, -0.08, [0.05, 0, 0.055, 0.02, 0.03, 0.02], 7, WHITE)


static func _p_planter(b: PB) -> void:
	var m := Mats.m("render")
	b.bv(m, 0, 0, 0, 1.3, 0.42, 0.46, 0.03, Color(0.85, 0.84, 0.82))
	b.bv(m, 0, 0.4, 0, 1.42, 0.14, 0.58, 0.035, Color(0.95, 0.94, 0.92))
	b.bx(F, 0, 0.53, 0, 1.24, 0.02, 0.42, Color(0.07, 0.05, 0.035))
	var r := _rng(3)
	for k in 14:
		var p := _v(-0.54 + 0.083 * k, 0.68, r.randf_range(-0.12, 0.12))
		var nor := _v(r.randf_range(-0.5, 0.5), 0.35, 1.0 if k % 2 == 0 else -1.0).normalized()
		b.card(Mats.m("leaves"), p, nor, _v(r.randf_range(-0.4, 0.4), 1, 0), 0.38, 0.34, _v(p.x, 0.4, 0), Color(0.75, 0.85, 0.55) * r.randf_range(0.8, 1.1), 0.1)
	for k in 26:
		var p := _v(r.randf_range(-0.6, 0.6), r.randf_range(0.7, 0.86), r.randf_range(-0.24, 0.24))
		var c: Color = [Color(0.85, 0.1, 0.18), Color(0.95, 0.7, 0.1), Color(0.75, 0.3, 0.8), Color(0.95, 0.9, 0.88)][k % 4]
		b.lat(F, p.x, p.y, p.z, [0, -0.01, 0.045, 0.012, 0.01, 0.022, 0, 0.03], 5, c, [c * 0.6, c, Color(0.95, 0.8, 0.2)])


static func _p_bike_rack(b: PB) -> void:
	for x: float in [-0.7, 0.0, 0.7]:
		b.tube(MT, [_v(x, 0, -0.35), _v(x, 0.62, -0.35), _v(x, 0.76, -0.31), _v(x, 0.8, -0.2), _v(x, 0.8, 0.2), _v(x, 0.76, 0.31), _v(x, 0.62, 0.35), _v(x, 0, 0.35)], [0.025, 0.025, 0.025, 0.025, 0.025, 0.025, 0.025, 0.025], 7, GALV)
		for z: float in [-0.35, 0.35]:
			b.lat(MT, x, 0, z, [0.06, 0, 0.06, 0.012, 0.025, 0.014], 8, STEEL)
	# an old bike, no front wheel
	var c := Color(0.1, 0.35, 0.4)
	var o := 0.07
	var hub := _v(o, 0.33, -0.5); var bb := _v(o, 0.3, -0.06); var seat := _v(o, 0.82, -0.2); var head := _v(o, 0.8, 0.34); var fork := _v(o, 0.12, 0.5)
	for e: Array in [[hub, bb], [bb, seat], [hub, seat.lerp(bb, 0.15)], [seat.lerp(bb, 0.1), head], [bb, head + _v(0, -0.12, 0)], [head + _v(0, 0.12, -0.03), fork]]:
		b.rod(MT, e[0], e[1], 0.014, c, 5)
	b.bx(F, o, 0.84, -0.22, 0.12, 0.05, 0.24, BLACK)
	b.bar(F, _v(o - 0.26, 0.94, 0.3), _v(o + 0.26, 0.94, 0.3), 0.025, 0.025, BLACK)
	var N := 14
	var ring := []; var rr := []
	for k in N + 1:
		ring.append(hub + _v(0, sin(TAU * k / N), cos(TAU * k / N)) * 0.31); rr.append(0.018)
	b.tube(F, ring, rr, 4, BLACK)
	for k in 5:
		var a := PI * k / 5
		b.bar(MT, hub + _v(0, sin(a), cos(a)) * 0.3, hub - _v(0, sin(a), cos(a)) * 0.3, 0.004, 0.004, STEEL)


static func _p_cable_box(b: PB) -> void:
	var c := Color(0.08, 0.2, 0.15)
	b.bx(Mats.m("concrete_wall"), 0, 0, 0, 0.86, 0.1, 0.44, WHITE)
	b.bv(F, 0, 0.1, 0, 0.8, 1.1, 0.36, 0.02, c)
	b.bv(F, 0, 1.17, 0, 0.86, 0.07, 0.42, 0.03, c * 0.8)
	b.bx(F, 0, 0.14, 0.182, 0.006, 1.0, 0.006, Color(0.01, 0.02, 0.015))
	for s: float in [-0.2, 0.2]:
		for k in 5:
			b.bx(F, s, 0.95 + k * 0.035, 0.183, 0.26, 0.015, 0.01, c * 0.5)
		b.bx(MT, s * 0.25, 0.65, 0.186, 0.02, 0.1, 0.02, STEEL)
	b.bx(F, 0.2, 0.7, 0.183, 0.12, 0.12, 0.004, Color(0.9, 0.75, 0.05))
	b.ext(F, _at(0.2, 0.755, 0.187), PackedVector2Array([Vector2(0.01, 0.045), Vector2(-0.025, -0.005), Vector2(-0.003, -0.003), Vector2(-0.01, -0.045), Vector2(0.025, 0.008), Vector2(0.004, 0.006)]), 0.0, BLACK, Color(-1, 0, 0), false)
	b.box(F, _at(-0.22, 0.5, 0.183, 0, 0) * Transform3D(Basis(Vector3.BACK, 0.12), Vector3.ZERO), _v(0.2, 0.28, 0.004), Color(0.85, 0.3, 0.55))
	b.text(F, _at(-0.22, 0.53, 0.187) * Transform3D(Basis(Vector3.BACK, 0.12), Vector3.ZERO), "RAVE", 0.06, WHITE)


static func _p_manhole(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.36, 0, 0.35, 0.012, 0.31, 0.012, 0.305, 0.006, 0, 0.007], 20, Color(0.22, 0.21, 0.2))
	for i in 7:
		for j in 7:
			var x := (i - 3) * 0.08; var z := (j - 3) * 0.08
			if x * x + z * z < 0.075:
				b.floor_rect(MT, x - 0.026, z - 0.026, x + 0.026, z + 0.026, 0.011, Color(0.36, 0.34, 0.32))


static func _p_drain(b: PB) -> void:
	b.floor_rect(F, -0.24, -0.2, 0.24, 0.2, 0.004, Color(0.01, 0.01, 0.01))
	for s: float in [-1.0, 1.0]:
		b.bx(MT, s * 0.23, 0, 0, 0.04, 0.014, 0.44, Color(0.28, 0.27, 0.26))
		b.bx(MT, 0, 0, s * 0.2, 0.5, 0.014, 0.04, Color(0.28, 0.27, 0.26))
	for k in 7:
		b.bx(MT, -0.18 + k * 0.06, 0, 0, 0.022, 0.012, 0.38, Color(0.34, 0.32, 0.3))
	b.bx(MT, 0, 0, 0, 0.44, 0.013, 0.025, Color(0.34, 0.32, 0.3))


static func _p_road_cone(b: PB) -> void:
	var o := Color(0.95, 0.24, 0.04)
	b.bv(F, 0, 0, 0, 0.42, 0.045, 0.42, 0.03, BLACK)
	b.lat(F, 0, 0.04, 0, [0.16, 0, 0.145, 0.04, 0.115, 0.22, 0.072, 0.42, 0.055, 0.5, 0.034, 0.64, 0.028, 0.7, 0, 0.7], 12, o, [o, o, Color(0.95, 0.95, 0.92), o, Color(0.95, 0.95, 0.92), o])


static func _p_barrier(b: PB) -> void:   # red and white plastic barrier
	for s: float in [-1.0, 1.0]:
		var x := s * 0.5
		var c := RED * 1.25 if s < 0.0 else Color(0.88, 0.88, 0.86)
		b.ext(F, Transform3D(Basis(Vector3.UP, PI / 2), _v(x, 0, 0)), PackedVector2Array([Vector2(-0.2, 0), Vector2(0.2, 0), Vector2(0.2, 0.14), Vector2(0.08, 0.3), Vector2(0.06, 0.95), Vector2(0.03, 1.0), Vector2(-0.03, 1.0), Vector2(-0.06, 0.95), Vector2(-0.08, 0.3), Vector2(-0.2, 0.14)]), 0.985, c)
		for k in 3:
			for z: float in [-1.0, 1.0]:
				b.bx(F, x - 0.3 + k * 0.3, 0.36, z * 0.071, 0.2, 0.5, 0.016, c * 0.82)
	b.bx(F, 0, 0.62, 0.085, 1.9, 0.13, 0.01, Color(0.92, 0.9, 0.85))
	for k in 6:
		b.ext(F, _at(-0.82 + k * 0.32, 0.685, 0.093), PackedVector2Array([Vector2(-0.12, -0.065), Vector2(-0.02, -0.065), Vector2(0.1, 0.065), Vector2(0.0, 0.065)]), 0.0, RED, Color(-1, 0, 0), false)
	b.ball(GL, _v(-0.9, 1.06, 0), 0.065, 8, 6, _g(1.0, 0.45, 0.03, 2.2))
	b.bx(F, -0.9, 0.97, 0, 0.1, 0.05, 0.1, BLACK)


static func _p_scaffold(b: PB) -> void:
	var g := GALV
	for x: float in [-3.0, 0.0, 3.0]:
		for z: float in [-0.6, 0.6]:
			b.rod(MT, _v(x, 0, z), _v(x, 6.2, z), 0.028, g, 6)
			b.bx(MT, x, 0, z, 0.16, 0.015, 0.16, g)
			for y: float in [2.0, 4.0]:
				b.bx(MT, x, y - 0.1, z, 0.09, 0.09, 0.09, STEEL * 0.7)
		for y: float in [2.0, 4.0]:
			b.rod(MT, _v(x, y - 0.06, -0.75), _v(x, y - 0.06, 0.75), 0.025, g, 5)
	for y: float in [2.0, 4.0]:
		for z: float in [-0.6, 0.6]:
			b.rod(MT, _v(-3.1, y - 0.1, z), _v(3.1, y - 0.1, z), 0.025, g, 5)
		for h: float in [0.55, 1.05]:
			b.rod(MT, _v(-3.1, y + h, 0.63), _v(3.1, y + h, 0.63), 0.024, g, 5)
		for k in 5:
			b.pl(Mats.m("wood"), 0, y - 0.03, -0.5 + k * 0.25, 6.2, 0.04, 0.23, Color(0.95, 0.9, 0.85) * (0.85 + 0.05 * (k % 3)))
		b.pl(Mats.m("wood"), 0, y + 0.02, 0.6, 6.2, 0.18, 0.03, Color(0.9, 0.85, 0.8))
	b.rod(MT, _v(-3.0, 0.1, 0.66), _v(0.0, 3.9, 0.66), 0.024, g, 5)
	b.rod(MT, _v(3.0, 0.1, 0.66), _v(0.0, 3.9, 0.66), 0.024, g, 5)
	for s: float in [-0.2, 0.2]:   # ladder
		b.rod(MT, _v(1.6 + s, 0, 0.35), _v(1.6 + s, 4.9, -0.35), 0.022, g, 5)
	for k in 15:
		var t := (k + 0.7) / 16.0
		b.rod(MT, _v(1.4, 4.9 * t, 0.35 - 0.7 * t), _v(1.8, 4.9 * t, 0.35 - 0.7 * t), 0.014, g, 4)
	b.bx(F, -1.5, 4.5, 0.67, 2.2, 0.55, 0.01, Color(0.12, 0.3, 0.6))
	b.txt(F, -1.5, 4.78, 0.678, "BODGE & SON", 0.2, WHITE)


static func _sign_post(b: PB, h: float) -> void:
	b.lat(MT, 0, 0, 0, [0.06, 0, 0.05, 0.03, 0.032, 0.04, 0.03, h, 0, h + 0.015], 7, GALV * 0.85)


static func _p_road_sign_give(b: PB) -> void:
	_sign_post(b, 2.65)
	var t := func(s: float) -> PackedVector2Array:
		return PackedVector2Array([Vector2(-0.38, 0.33) * s, Vector2(-0.34, 0.37) * s, Vector2(0.34, 0.37) * s, Vector2(0.38, 0.33) * s, Vector2(0.04, -0.3) * s, Vector2(-0.04, -0.3) * s])
	b.ext(F, _at(0, 2.3, 0.045), t.call(1.0), 0.012, RED * 1.2, GALV * 0.6)
	b.ext(F, _at(0, 2.325, 0.0525), t.call(0.66), 0.0, Color(0.95, 0.95, 0.93), Color(-1, 0, 0), false)
	b.txt(F, 0, 2.49, 0.0535, "GIVE", 0.08, BLACK)
	b.txt(F, 0, 2.385, 0.0535, "WAY", 0.07, BLACK)
	for y: float in [2.2, 2.55]:
		b.bx(MT, 0, y, 0.03, 0.12, 0.03, 0.02, GALV)


static func _p_road_sign_30(b: PB) -> void:
	_sign_post(b, 2.65)
	b.ext(F, _at(0, 2.35, 0.045), _circle(0.3, 24), 0.012, RED * 1.2, GALV * 0.6)
	b.ext(F, _at(0, 2.35, 0.0525), _circle(0.235, 24), 0.0, Color(0.95, 0.95, 0.93), Color(-1, 0, 0), false)
	b.txt(F, 0, 2.35, 0.0535, "30", 0.23, BLACK)
	for y: float in [2.2, 2.48]:
		b.bx(MT, 0, y, 0.03, 0.12, 0.03, 0.02, GALV)
	b.bx(F, 0, 1.75, 0.04, 0.44, 0.22, 0.012, Color(0.95, 0.95, 0.93))
	b.txt(F, 0, 1.9, 0.0475, "Zone", 0.06, BLACK)
	b.bx(F, 0, 1.79, 0.0465, 0.34, 0.025, 0.001, BLACK)


static func _p_street_sign(b: PB) -> void:   # low UK name plate on two posts
	for s: float in [-0.42, 0.42]:
		b.bv(F, s, 0, 0, 0.08, 0.92, 0.08, 0.012, BLACK)
	b.bx(F, 0, 0.6, 0.052, 1.1, 0.26, 0.022, BLACK)
	b.bx(F, 0, 0.612, 0.064, 1.076, 0.236, 0.002, Color(0.92, 0.92, 0.9))
	for x: float in [-0.51, 0.51]:
		b.lathe(MT, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(x, 0.73, 0.065)), [0.01, 0, 0, 0.004], 6, STEEL)


static func _p_signpost_tourist(b: PB) -> void:
	var c := Color(0.04, 0.05, 0.05)
	b.lat(MT, 0, 0, 0, [0.14, 0, 0.14, 0.1, 0.08, 0.16, 0.055, 0.9, 0.07, 0.93, 0.045, 0.98, 0.045, 3.0, 0.07, 3.03, 0.02, 3.1, 0.06, 3.17, 0.05, 3.23, 0, 3.26], 9, c)
	var names := [["Old Town", 0.35], ["Station", 1.9], ["Seafront", -1.0], ["Night Bus", 3.0]]
	for k in 4:
		var y := 2.82 - k * 0.2
		var xf := Transform3D(Basis(Vector3.UP, names[k][1]), _v(0, y, 0))
		b.ext(MT, xf, PackedVector2Array([Vector2(0.04, -0.075), Vector2(0.78, -0.075), Vector2(0.88, 0), Vector2(0.78, 0.075), Vector2(0.04, 0.075)]), 0.025, c)
		b.text(F, xf * _at(0.42, 0, 0.0135), names[k][0], 0.075, Color(0.9, 0.86, 0.7))
		b.text(F, xf * _at(0.42, 0, -0.0135, PI), names[k][0], 0.075, Color(0.9, 0.86, 0.7))


static func _p_traffic_mirror(b: PB) -> void:
	_sign_post(b, 2.7)
	var xf := _at(0, 2.45, 0.08, 0, 0.12)
	var fx := xf * Transform3D(Basis(Vector3.RIGHT, PI / 2), Vector3.ZERO)
	b.lathe(F, fx, [0, -0.05, 0.3, -0.03, 0.36, 0.0, 0.36, 0.05, 0.32, 0.055], 20, Color(0.95, 0.3, 0.04))
	b.lathe(GL, fx, [0.32, 0.03, 0.17, 0.06, 0, 0.07], 20, _g(0.12, 0.15, 0.2, 1.0))
	b.ext(F, xf * _at(0, 0.36, 0.06), PackedVector2Array([Vector2(-0.3, -0.08), Vector2(-0.22, -0.12), Vector2(0, -0.04), Vector2(0.22, -0.12), Vector2(0.3, -0.08), Vector2(0, 0.06)]), 0.1, BLACK)
	b.bar(MT, _v(0, 2.45, 0), _v(0, 2.45, 0.05), 0.08, 0.08, GALV)


static func _p_cctv_pole(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.18, 0, 0.18, 0.03, 0.11, 0.05, 0.1, 1.1, 0.075, 1.15, 0.06, 5.0, 0, 5.03], 9, GALV * 0.8)
	b.bx(MT, 0, 0.35, 0.1, 0.11, 0.5, 0.02, GALV * 0.6)
	b.bv(F, 0, 2.9, 0.12, 0.26, 0.36, 0.16, 0.015, GALV)
	b.lat(F, 0, 4.72, 0.42, [0.0, 0.0, 0.08, 0.03, 0.1, 0.09, 0.1, 0.12, 0.05, 0.2], 10, Color(0.85, 0.86, 0.86), [Color(0.02, 0.02, 0.03), Color(0.02, 0.02, 0.03)])
	b.tube(MT, [_v(0, 4.95, 0), _v(0, 5.0, 0.2), _v(0, 4.9, 0.42)], [0.025, 0.025, 0.025], 6, GALV)
	for s: float in [-1.0, 1.0]:
		var xf := Transform3D(Basis(Vector3.UP, s * 1.2) * Basis(Vector3.RIGHT, 0.3), _v(s * 0.18, 4.45, 0))
		b.bv(F, 0, -0.05, 0.1, 0.12, 0.1, 0.34, 0.02, Color(0.85, 0.86, 0.86), xf, true)
		b.box(F, xf * _at(0, 0.06, 0.13), _v(0.15, 0.012, 0.42), Color(0.8, 0.8, 0.8))
		b.box(F, xf * _at(0, 0, 0.272), _v(0.08, 0.07, 0.012), Color(0.01, 0.01, 0.02))
		b.box(GL, xf * _at(0.02, -0.02, 0.28), _v(0.012, 0.012, 0.004), _g(1, 0.05, 0.03, 3.0))
		b.bar(MT, _v(0, 4.4, 0), _v(s * 0.18, 4.42, 0), 0.04, 0.04, GALV)
	b.bx(F, 0, 2.2, 0.075, 0.3, 0.4, 0.01, Color(0.95, 0.8, 0.05))
	b.txt(F, 0, 2.5, 0.0815, "CCTV", 0.07, BLACK)
	b.txt(F, 0, 2.36, 0.0815, "smile", 0.055, BLACK)


# ------------------------------------------------------------------ railings and walls (2 m, x -1 to +1)

static func _p_railing_iron(b: PB) -> void:
	var c := Color(0.035, 0.04, 0.05)
	b.bx(MT, 0, 0.12, 0, 2, 0.03, 0.04, c)
	b.bx(MT, 0, 0.98, 0, 2, 0.03, 0.04, c)
	b.bx(MT, 0, 0.86, 0, 2, 0.02, 0.025, c)
	for k in 14:
		var x := -0.93 + k * 0.1431
		b.rod(MT, _v(x, 0.12, 0), _v(x, 1.12, 0), 0.01, c, 4)
		b.lat(MT, x, 1.08, 0, [0.008, 0, 0.022, 0.035, 0, 0.12], 4, c * 1.6)
	for x: float in [-1.0, 1.0]:
		b.lat(MT, x, 0, 0, [0.035, 0, 0.035, 0.05, 0.024, 0.07, 0.024, 1.1, 0.04, 1.12, 0.04, 1.15, 0.02, 1.18, 0.038, 1.23, 0, 1.28], 6, c)


static func _p_railing_sea(b: PB) -> void:
	var c := Color(0.86, 0.88, 0.87)
	var t := Color(0.16, 0.42, 0.5)
	for x: float in [-1.0, 1.0]:
		b.lat(MT, x, 0, 0, [0.09, 0, 0.085, 0.07, 0.05, 0.11, 0.045, 0.98, 0.07, 1.02, 0.07, 1.07, 0.03, 1.1, 0.06, 1.17, 0, 1.24], 7, c, [t, t, c, t, t, t, t, t])
	b.rod(MT, _v(-1, 1.03, 0), _v(1, 1.03, 0), 0.03, c, 8)
	b.rod(MT, _v(-1, 0.62, 0), _v(1, 0.62, 0), 0.018, c, 6)
	b.rod(MT, _v(-1, 0.16, 0), _v(1, 0.16, 0), 0.018, c, 6)
	for k in 5:   # rings between the top rails
		var x := -0.8 + k * 0.4
		var ring := []; var rr := []
		for q in 13:
			ring.append(_v(x + cos(TAU * q / 12) * 0.17, 0.825 + sin(TAU * q / 12) * 0.17, 0)); rr.append(0.012)
		b.tube(MT, ring, rr, 3, c)
		# scrolls below
		for s: float in [-1.0, 1.0]:
			b.tube(MT, [_v(x, 0.17, 0), _v(x + s * 0.13, 0.27, 0), _v(x + s * 0.15, 0.42, 0), _v(x + s * 0.07, 0.5, 0), _v(x, 0.6, 0)], [0.012, 0.012, 0.012, 0.012, 0.012], 3, c)
	for x: float in [-0.6, -0.2, 0.2, 0.6]:
		b.rod(MT, _v(x, 0.16, 0), _v(x, 0.62, 0), 0.011, c, 4)


static func _p_guard_rail(b: PB) -> void:
	var c := GALV
	var p := [Vector2(0.03, 0.42), Vector2(0.03, 0.46), Vector2(0.1, 0.5), Vector2(0.1, 0.55), Vector2(0.03, 0.6), Vector2(0.1, 0.65), Vector2(0.1, 0.7), Vector2(0.03, 0.74), Vector2(0.03, 0.78)]
	for k in 8:
		var a: Vector2 = p[k]; var e: Vector2 = p[k + 1]
		b.quad2(MT, _v(-1, a.y, a.x), _v(-1, e.y, e.x), _v(1, e.y, e.x), _v(1, a.y, a.x), c * (0.9 if k % 2 == 0 else 1.0))
	for x: float in [-0.5, 0.5]:
		b.bx(MT, x, 0, -0.07, 0.06, 0.78, 0.1, c * 0.75)
		b.bx(MT, x, 0.52, 0.005, 0.08, 0.16, 0.06, c * 0.7)
		b.lathe(MT, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(x, 0.6, 0.035)), [0.022, 0, 0.018, 0.012, 0, 0.014], 6, STEEL)
	b.bx(GL, 0, 0.58, 0.04, 0.09, 0.045, 0.012, _g(0.9, 0.25, 0.05, 0.5))
	for x: float in [-0.94, -0.86]:
		for y: float in [0.5, 0.7]:
			b.bx(MT, x, y + 0.01, 0.102, 0.02, 0.02, 0.01, STEEL * 0.8)


static func _p_fence_wood(b: PB) -> void:
	var m := Mats.m("wood")
	var r := _rng(14)
	for k in 14:
		var x := -0.93 + k * 0.143
		var c := Color(1, 0.95, 0.9) * r.randf_range(0.68, 1.0)
		var h := 1.55 + r.randf_range(-0.015, 0.02)
		b.pl(m, x, 0.04, 0.02 if k % 2 == 0 else 0.032, 0.15, h, 0.016, c)
	for y: float in [0.3, 0.85, 1.38]:
		b.pl(m, 0, y, -0.02, 2, 0.08, 0.04, Color(0.7, 0.62, 0.55))
	for x: float in [-1.0, 1.0]:
		b.pl(m, x, 0, -0.01, 0.1, 1.64, 0.1, Color(0.75, 0.68, 0.6))
		b.lat(m, x, 1.64, -0.01, [0.09, 0, 0.09, 0.02, 0, 0.07], 4, Color(0.7, 0.62, 0.55))
	b.pl(m, 0, 1.58, 0.015, 2, 0.03, 0.07, Color(0.8, 0.72, 0.62))
	b.bx(Mats.m("concrete_wall"), 0, 0, 0.02, 2, 0.1, 0.05, Color(0.8, 0.8, 0.8))


static func _p_fence_low(b: PB) -> void:   # white pickets
	var c := Color(0.86, 0.86, 0.82)
	for k in 12:
		var x := -0.917 + k * 0.1667
		b.ext(F, _at(x, 0, 0.022), PackedVector2Array([Vector2(-0.038, 0.06), Vector2(0.038, 0.06), Vector2(0.038, 0.78), Vector2(0, 0.86), Vector2(-0.038, 0.78)]), 0.018, c * (0.92 + 0.08 * (k % 2)))
	for y: float in [0.2, 0.6]:
		b.bx(F, 0, y, 0, 2, 0.06, 0.028, c * 0.85)
	for x: float in [-1.0, 1.0]:
		b.bx(F, x, 0, 0, 0.08, 0.86, 0.08, c)
		b.lat(F, x, 0.86, 0, [0.065, 0, 0.065, 0.02, 0, 0.06], 4, c)


static func _wall(b: PB, m: Material, h: float, d: float, col: Color) -> void:
	for s: float in [-1.0, 1.0]:
		b.quad(m, _v(-s, 0, s * d * 0.5), _v(-s, h, s * d * 0.5), _v(s, h, s * d * 0.5), _v(s, 0, s * d * 0.5), col, Vector2.ZERO, Vector2(2, h))
		b.quad(m, _v(s, 0, s * d * 0.5), _v(s, h, s * d * 0.5), _v(s, h, -s * d * 0.5), _v(s, 0, -s * d * 0.5), col, Vector2.ZERO, Vector2(d, h))


static func _p_wall_brick(b: PB) -> void:
	var m := Mats.m("brick_red")
	_wall(b, m, 0.82, 0.215, WHITE * 1.1)
	# header course on edge
	for k in 18:
		b.bx(m, -0.945 + k * 0.1112, 0.82, 0, 0.1, 0.085 + 0.004 * (k % 3), 0.235, Color(0.85, 0.8, 0.78) * (0.85 + 0.08 * (k * 7 % 3)))
	b.bx(m, 0, 0.8, 0, 2, 0.08, 0.222, Color(0.55, 0.55, 0.55))


static func _p_wall_garden(b: PB) -> void:
	_wall(b, Mats.m("brick_yellow"), 0.5, 0.2, WHITE * 1.1)
	var m := Mats.m("render")
	for k in 4:   # sloped coping stones with a thin joint
		var x := -0.75 + k * 0.5
		b.ext(m, Transform3D(Basis(Vector3.UP, PI / 2), _v(x, 0, 0)), PackedVector2Array([Vector2(-0.15, 0.5), Vector2(0.15, 0.5), Vector2(0.15, 0.56), Vector2(0, 0.61), Vector2(-0.15, 0.56)]), 0.492, Color(0.95, 0.93, 0.88))


static func _p_river_wall_top(b: PB) -> void:
	var m := Mats.m("stone")
	_wall(b, m, 0.74, 0.34, Color(0.92, 0.9, 0.86))
	b.bx(m, 0, 0, 0, 2, 0.14, 0.44, Color(0.8, 0.78, 0.75))
	for k in 2:
		b.ext(Mats.m("render"), Transform3D(Basis(Vector3.UP, PI / 2), _v(-0.5 + k, 0, 0)), PackedVector2Array([Vector2(-0.23, 0.74), Vector2(0.23, 0.74), Vector2(0.23, 0.83), Vector2(0.17, 0.9), Vector2(-0.17, 0.9), Vector2(-0.23, 0.83)]), 0.99, Color(1, 0.98, 0.94))


static func _p_fence_chain(b: PB) -> void:
	for x: float in [-1.0, 1.0]:
		b.rod(MT, _v(x, 0, 0), _v(x, 2.12, 0), 0.03, GALV, 7)
		b.lat(MT, x, 2.1, 0, [0.036, 0, 0.036, 0.03, 0, 0.05], 7, GALV)
		b.bar(MT, _v(x, 2.08, 0), _v(x, 2.36, 0.16), 0.025, 0.025, GALV)
	b.rod(MT, _v(-1, 2.06, 0), _v(1, 2.06, 0), 0.02, GALV, 6)
	b.rod(MT, _v(-1, 0.08, 0), _v(1, 0.08, 0), 0.016, GALV, 5)
	for k in 3:
		b.bar(MT, _v(-1, 2.15 + k * 0.09, 0.04 + k * 0.05), _v(1, 2.15 + k * 0.09, 0.04 + k * 0.05), 0.007, 0.007, GALV)
	# diamond wires, thin double-sided strips
	var c := GALV * 0.85
	var y0 := 0.08; var y1 := 2.06
	var h := y1 - y0
	var n := 17
	for k in range(-n, n + 1):
		var x0 := k * 0.1176
		for s: float in [1.0, -1.0]:
			var a := Vector2(x0 * s, y0); var e := Vector2((x0 + h) * s, y1)
			# cut at x = -1 and x = 1
			var lo := maxf(-1.0, minf(a.x, e.x)); var hi := minf(1.0, maxf(a.x, e.x))
			if hi - lo < 0.02:
				continue
			var fy := func(x: float) -> float: return y0 + (x - a.x) / (e.x - a.x) * h
			var p := _v(lo, fy.call(lo), 0.004 * s); var q := _v(hi, fy.call(hi), 0.004 * s)
			var w := _v(0, 0.0045, 0)
			b.quad2(MT, p - w, p + w, q + w, q - w, c)


# ------------------------------------------------------------------ garden and suburb

static func _p_shed(b: PB) -> void:
	var m := Mats.m("wood")
	var c := Color(0.85, 0.8, 0.74)
	for s: float in [-1.0, 1.0]:
		for k in 14:   # overlapped boards, front and back
			b.box(m, _at(0, 0.17 + k * 0.128, s * 0.86, 0, s * -0.07), _v(2.3, 0.135, 0.018), c * (0.86 + 0.07 * (k * 5 % 3)))
			b._grain(m, 5)
		for k in 14:
			b.box(m, Transform3D(Basis(Vector3.UP, PI / 2) * Basis(Vector3.RIGHT, s * -0.07), _v(s * 1.15, 0.17 + k * 0.128, 0)), _v(1.72, 0.135, 0.018), c * (0.86 + 0.07 * (k * 5 % 3)))
			b._grain(m, 5)
		for z: float in [-0.87, 0.87]:
			b.pl(m, s * 1.155, 0.05, z, 0.07, 1.88, 0.07, c * 0.75)
	b.gable(F, m, _at(0, 1.92, 0), 2.32, 1.74, 0.45, 0.12, Color(0.11, 0.12, 0.12), c * 0.85)
	for s: float in [-1.0, 1.0]:   # barge boards
		b.bar(m, _v(s * 1.29, 1.86, 1.0), _v(s * 1.29, 2.38, 0), 0.025, 0.1, c * 0.75)
		b.bar(m, _v(s * 1.29, 1.86, -1.0), _v(s * 1.29, 2.38, 0), 0.025, 0.1, c * 0.75)
	b.bx(F, -0.45, 0.1, 0.885, 0.82, 1.75, 0.03, WOOD * 0.85)
	for y: float in [0.3, 1.6]:
		b.bx(F, -0.45, y, 0.905, 0.76, 0.09, 0.02, WOOD * 0.65)
		b.bx(MT, -0.72, y + 0.03, 0.918, 0.3, 0.03, 0.008, BLACK)
	b.bar(F, _v(-0.78, 0.38, 0.905), _v(-0.12, 1.6, 0.905), 0.09, 0.02, WOOD * 0.65)
	b.bx(MT, -0.1, 0.95, 0.915, 0.05, 0.12, 0.03, STEEL)
	b.bx(F, 0.62, 1.05, 0.885, 0.6, 0.55, 0.04, WHITE * 0.8)
	b.bx(GL, 0.62, 1.1, 0.9, 0.5, 0.45, 0.02, _g(0.04, 0.05, 0.08, 0.3))
	b.bx(F, 0.62, 1.3, 0.905, 0.5, 0.025, 0.02, WHITE * 0.8)
	b.bx(F, 0.62, 1.1, 0.905, 0.025, 0.45, 0.02, WHITE * 0.8)
	b.bx(F, 0, 0, 0, 2.2, 0.1, 1.65, DARK)


static func _p_greenhouse(b: PB) -> void:
	var c := Color(0.75, 0.78, 0.76)
	var W := 0.95; var D := 1.25; var H := 1.45; var R := 2.05
	b.bx(Mats.m("brick_red"), 0, 0, 0, 1.92, 0.16, 2.52, WHITE)
	var g := Color(0.7, 0.9, 0.85, 0.14)
	for s: float in [-1.0, 1.0]:
		for k in 5:
			var z := -D + k * D * 0.5
			b.bar(MT, _v(s * W, 0.15, z), _v(s * W, H, z), 0.03, 0.03, c)
			b.bar(MT, _v(s * W, H, z), _v(0, R, z), 0.03, 0.03, c)
		for y: float in [0.17, 0.8, H]:
			b.bar(MT, _v(s * W, y, -D), _v(s * W, y, D), 0.03, 0.035, c)
		b.bar(MT, _v(-W, 0.17, s * D), _v(W, 0.17, s * D), 0.03, 0.035, c)
		b.bar(MT, _v(-W, H, s * D), _v(W, H, s * D), 0.03, 0.035, c)
		for x: float in [-0.35, 0.35]:
			b.bar(MT, _v(x, 0.17, s * D), _v(x, 1.83, s * D), 0.03, 0.03, c)
		b.quad2(GS, _v(s * W, 0.17, D), _v(s * W, H, D), _v(s * W, H, -D), _v(s * W, 0.17, -D), g)
		b.quad2(GS, _v(s * W, H, D), _v(0, R, D), _v(0, R, -D), _v(s * W, H, -D), g)
		b.quad2(GS, _v(-W, 0.17, s * D), _v(-W, H, s * D), _v(W, H, s * D), _v(W, 0.17, s * D), g)
		b.tri2(GS, _v(-W, H, s * D), _v(0, R, s * D), _v(W, H, s * D), g)
		# staging with plants
		b.bx(F, s * 0.65, 0.68, 0, 0.45, 0.04, 2.2, WOOD)
		for k in 5:
			var z := -0.9 + k * 0.45
			b.lat(F, s * 0.65, 0.72, z, [0.06, 0, 0.09, 0.14, 0.08, 0.14, 0, 0.12], 7, Color(0.62, 0.28, 0.16))
			for q in 6:
				_blade(b, _v(s * 0.65, 0.84, z), q * 1.05 + k, 0.32 + 0.05 * (k % 3), 0.16, 0.06, Color(0.07, 0.18, 0.05), Color(0.25, 0.45, 0.14))
			if s > 0.0:
				b.ball(F, _v(0.58, 1.02, z + 0.05), 0.035, 5, 4, Color(0.75, 0.1, 0.05))
	b.bar(MT, _v(0, R, -D), _v(0, R, D), 0.05, 0.04, c)
	b.bx(MT, 0.28, 0.95, D + 0.03, 0.03, 0.12, 0.03, DARK)


static func _p_trampoline(b: PB) -> void:
	var N := 16
	var R := 1.45
	b.lat(F, 0, 0.72, 0, [R * 0.84, 0, 0, 0.0], N, Color(0.03, 0.03, 0.035))
	b.lat(F, 0, 0.72, 0, [0, -0.01, R * 0.84, -0.01], N, Color(0.02, 0.02, 0.025))
	b.lat(F, 0, 0.7, 0, [R * 1.02, 0.0, R * 1.03, 0.045, R * 0.84, 0.05], N, Color(0.08, 0.25, 0.6))
	b.lat(F, 0, 0.7, 0, [R * 0.84, 0.0, R * 1.02, 0.0], N, Color(0.05, 0.15, 0.4))
	for k in 4:
		var a := TAU * (k + 0.5) / 4
		var a1 := a - 0.28; var a2 := a + 0.28
		b.tube(MT, [_v(cos(a1) * R, 0.7, sin(a1) * R), _v(cos(a1) * R * 1.02, 0.05, sin(a1) * R * 1.02), _v(cos(a2) * R * 1.02, 0.05, sin(a2) * R * 1.02), _v(cos(a2) * R, 0.7, sin(a2) * R)], [0.022, 0.022, 0.022, 0.022], 5, GALV)
	for k in 8:   # net poles with foam
		var a := TAU * k / 8
		var p := _v(cos(a) * R * 1.05, 0.3, sin(a) * R * 1.05)
		b.rod(F, p + _v(0, 0.4, 0), p + _v(0, 2.2, 0), 0.032, Color(0.1, 0.35, 0.7), 6)
		b.ball(F, p + _v(0, 2.22, 0), 0.045, 6, 4, Color(0.95, 0.75, 0.1))
	for j in 5:   # net, thin wires
		var y := 0.85 + j * 0.33
		for k in 8:
			var a := TAU * k / 8; var e := TAU * (k + 1) / 8
			b.bar(F, _v(cos(a) * R * 1.03, y, sin(a) * R * 1.03), _v(cos(e) * R * 1.03, y, sin(e) * R * 1.03), 0.006, 0.006, Color(0.05, 0.05, 0.06))
	for k in 24:
		var t := k / 24.0 * 8.0
		var i := floorf(t)
		var p := _v(cos(TAU * i / 8), 0, sin(TAU * i / 8)).lerp(_v(cos(TAU * (i + 1) / 8), 0, sin(TAU * (i + 1) / 8)), t - i) * R * 1.03
		b.bar(F, p + _v(0, 0.75, 0), p + _v(0, 2.17, 0), 0.006, 0.006, Color(0.05, 0.05, 0.06))


static func _p_washing_line(b: PB) -> void:   # rotary dryer
	b.rod(MT, Vector3.ZERO, _v(0, 1.95, 0), 0.025, GALV, 7)
	b.lat(F, 0, 0, 0, [0.06, 0, 0.06, 0.12, 0.03, 0.14], 7, DARK)
	var tip := []
	for k in 4:
		var a := TAU * k / 4 + 0.3
		tip.append(_v(cos(a) * 1.35, 2.05, sin(a) * 1.35))
		b.rod(MT, _v(0, 1.35, 0), tip[k], 0.014, GALV, 5)
		b.rod(MT, _v(0, 1.9, 0), (tip[k] as Vector3).lerp(_v(0, 1.35, 0), 0.45), 0.008, GALV, 4)
	for f: float in [0.5, 0.75, 1.0]:
		for k in 4:
			var p: Vector3 = _v(0, 1.35, 0).lerp(tip[k], f); var q: Vector3 = _v(0, 1.35, 0).lerp(tip[(k + 1) % 4], f)
			b.bar(F, p, q, 0.006, 0.006, Color(0.3, 0.6, 0.35))
	# clothes on the outer line
	var cloth := func(k: int, t0: float, t1: float, h: float, c: Color) -> void:
		var p: Vector3 = tip[k]; var q: Vector3 = tip[(k + 1) % 4]
		var a := p.lerp(q, t0); var e := p.lerp(q, t1)
		var sw := (a + e) * _v(1, 0, 1); sw = sw.normalized() * 0.07
		b.quad2(F, a + _v(0, -h, 0) + sw, a, e, e + _v(0, -h * 0.96, 0) + sw * 0.4, c)
	cloth.call(0, 0.08, 0.62, 1.15, Color(0.75, 0.78, 0.85))
	cloth.call(0, 0.68, 0.9, 0.5, Color(0.7, 0.12, 0.12))
	cloth.call(1, 0.15, 0.32, 0.75, Color(0.12, 0.2, 0.42))
	cloth.call(1, 0.34, 0.5, 0.75, Color(0.12, 0.2, 0.42))
	cloth.call(1, 0.6, 0.85, 0.55, Color(0.85, 0.8, 0.5))
	cloth.call(2, 0.2, 0.26, 0.24, WHITE)
	cloth.call(2, 0.32, 0.38, 0.24, Color(0.9, 0.5, 0.7))
	cloth.call(2, 0.5, 0.85, 0.7, Color(0.35, 0.55, 0.4))


static func _p_bbq(b: PB) -> void:
	for k in 3:
		var a := TAU * k / 3 + PI / 6
		b.rod(MT, _v(cos(a) * 0.14, 0.62, sin(a) * 0.14), _v(cos(a) * 0.34, 0.0, sin(a) * 0.34), 0.014, GALV, 5)
	b.lat(MT, 0, 0.55, 0, [0, 0, 0.13, 0.03, 0.25, 0.13, 0.29, 0.25, 0.3, 0.26], 14, BLACK)
	b.lat(MT, 0, 0.82, 0, [0.305, 0, 0.29, 0.07, 0.2, 0.17, 0.08, 0.215, 0, 0.22], 14, Color(0.5, 0.05, 0.04))
	b.tube(F, [_v(-0.08, 1.03, 0), _v(-0.07, 1.09, 0), _v(0.07, 1.09, 0), _v(0.08, 1.03, 0)], [0.014, 0.014, 0.014, 0.014], 5, WOOD)
	b.bx(F, 0.42, 0.78, 0, 0.26, 0.025, 0.4, WOOD)
	b.bar(MT, _v(0.28, 0.76, 0.1), _v(0.5, 0.77, 0.1), 0.015, 0.015, GALV)
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(0.31, 0.07, 0.17)), [0, -0.02, 0.07, -0.02, 0.07, 0.02, 0, 0.02], 9, BLACK)
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(-0.31, 0.07, 0.17)), [0, -0.02, 0.07, -0.02, 0.07, 0.02, 0, 0.02], 9, BLACK)
	b.bar(MT, _v(0.42, 0.815, 0.12), _v(0.42, 0.815, -0.18), 0.03, 0.01, GALV)
	b.lat(GL, 0, 0.812, 0, [0.306, 0, 0.306, 0.008], 14, _g(1.0, 0.25, 0.03, 1.3))


static func _p_garden_gnome(b: PB) -> void:
	b.lat(F, 0, 0, 0, [0.09, 0, 0.09, 0.03, 0.05, 0.035], 9, Color(0.2, 0.3, 0.14))
	for s: float in [-1.0, 1.0]:
		b.ball(F, _v(s * 0.035, 0.05, 0.025), 0.034, 6, 4, BLACK, 0.8)
		b.tube(F, [_v(s * 0.08, 0.2, 0), _v(s * 0.105, 0.15, 0.03), _v(s * 0.06, 0.13, 0.075)], [0.024, 0.024, 0.018], 5, Color(0.1, 0.25, 0.55))
	b.lat(F, 0, 0.06, 0, [0.055, 0, 0.082, 0.03, 0.085, 0.08, 0.07, 0.14, 0.04, 0.17], 9, Color(0.1, 0.25, 0.55), [Color(0.25, 0.2, 0.15)])
	b.lat(F, 0, 0.125, 0, [0.087, 0, 0.087, 0.018], 9, BLACK)
	b.ball(F, _v(0, 0.255, 0.0), 0.055, 8, 6, Color(0.85, 0.58, 0.45))
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, 0.2), _v(0, 0.14, 0.05)), [0, 0, 0.035, 0.05, 0.05, 0.1, 0.045, 0.13], 7, WHITE)
	b.ball(F, _v(0, 0.257, 0.063), 0.014, 5, 4, Color(0.9, 0.45, 0.38))
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, -0.12), _v(0, 0.28, 0)), [0.064, 0, 0.06, 0.02, 0.035, 0.1, 0.012, 0.17, 0, 0.19], 8, RED * 1.2)
	b.rod(F, _v(0.09, 0.03, 0.08), _v(0.09, 0.3, 0.08), 0.006, WOOD, 4)
	b.ball(F, _v(0.09, 0.32, 0.08), 0.02, 5, 4, Color(0.9, 0.7, 0.1))


static func _p_swing_set(b: PB) -> void:
	var c := Color(0.12, 0.35, 0.6)
	b.rod(MT, _v(-1.6, 2.2, 0), _v(1.6, 2.2, 0), 0.04, c, 8, true)
	for s: float in [-1.0, 1.0]:
		for z: float in [-0.85, 0.85]:
			b.rod(MT, _v(s * 1.55, 2.2, 0), _v(s * 1.7, 0, z), 0.032, Color(0.85, 0.65, 0.1), 7)
		b.rod(MT, _v(s * 1.63, 1.0, -0.46), _v(s * 1.63, 1.0, 0.46), 0.02, c, 5)
	for e: Array in [[-0.7, 0.0], [0.7, 0.35]]:
		var x: float = e[0]; var z: float = e[1]
		var y := 2.18 - sqrt(1.7 * 1.7 - z * z)
		for s: float in [-0.2, 0.2]:
			b.bar(MT, _v(x + s, 2.18, 0), _v(x + s, y, z), 0.012, 0.012, STEEL)
			b.bx(MT, x + s, 2.12, 0, 0.03, 0.1, 0.03, DARK)
		b.box(F, _at(x, y, z, 0, -z * 0.55), _v(0.48, 0.03, 0.18), BLACK)
	b.floor_rect(F, -1.1, -0.5, 1.1, 0.5, 0.006, Color(0.12, 0.09, 0.06))


static func _p_slide(b: PB) -> void:
	var c := Color(0.12, 0.42, 0.2)
	var y := Color(0.9, 0.65, 0.08)
	var pts := [Vector2(-0.45, 1.5), Vector2(-0.15, 1.42), Vector2(0.75, 0.52), Vector2(1.05, 0.32), Vector2(1.45, 0.27)]
	for k in 4:
		var p: Vector2 = pts[k]; var q: Vector2 = pts[k + 1]
		b.quad2(MT, _v(-0.24, q.y, q.x), _v(-0.24, p.y, p.x), _v(0.24, p.y, p.x), _v(0.24, q.y, q.x), STEEL * 1.2)
		for s: float in [-1.0, 1.0]:
			b.bar(F, _v(s * 0.26, p.y + 0.07, p.x), _v(s * 0.26, q.y + 0.07, q.x), 0.04, 0.2, RED * 1.2)
	b.bx(F, 0, 1.44, -0.8, 0.6, 0.05, 0.7, y)
	for s: float in [-1.0, 1.0]:
		for z: float in [-1.12, -0.48]:
			b.rod(MT, _v(s * 0.3, 0, z), _v(s * 0.3, 2.2, z), 0.025, c, 6)
		b.rod(MT, _v(s * 0.3, 1.85, -1.12), _v(s * 0.3, 1.85, -0.48), 0.018, c, 5)
		b.rod(MT, _v(s * 0.3, 2.2, -1.12), _v(s * 0.3, 2.2, -0.48), 0.018, c, 5)
		b.rod(MT, _v(s * 0.24, 1.46, -1.13), _v(s * 0.24, 0, -1.6), 0.022, c, 6)
		b.rod(MT, _v(s * 0.2, 0.0, 1.0), _v(s * 0.2, 0.32, 1.0), 0.02, c, 5)
	for k in 6:
		var t := (k + 0.5) / 6.0
		b.bx(MT, 0, 1.46 * t, lerpf(-1.6, -1.13, t), 0.46, 0.025, 0.08, STEEL)
	b.gable(F, F, Transform3D(Basis(Vector3.UP, PI / 2), _v(0, 2.2, -0.8)), 0.7, 0.66, 0.3, 0.06, RED * 1.1, y)


static func _p_seesaw(b: PB) -> void:
	for z: float in [-0.14, 0.14]:
		b.bar(MT, _v(-0.2, 0, z), _v(0, 0.55, z), 0.05, 0.04, Color(0.1, 0.3, 0.6))
		b.bar(MT, _v(0.2, 0, z), _v(0, 0.55, z), 0.05, 0.04, Color(0.1, 0.3, 0.6))
	b.rod(MT, _v(0, 0.54, -0.2), _v(0, 0.54, 0.2), 0.03, STEEL, 7, true)
	var xf := Transform3D(Basis(Vector3.BACK, 0.3), _v(0, 0.58, 0))
	b.box(F, xf, _v(2.7, 0.06, 0.2), RED * 1.2, Vector2.ZERO, true)
	for s: float in [-1.0, 1.0]:
		b.box(F, xf * _at(s * 1.18, 0.05, 0), _v(0.3, 0.05, 0.26), Color(0.9, 0.7, 0.1))
		b.tube(MT, [xf * _v(s * 0.92, 0.03, -0.13), xf * _v(s * 0.9, 0.28, -0.14), xf * _v(s * 0.9, 0.28, 0.14), xf * _v(s * 0.92, 0.03, 0.13)], [0.014, 0.014, 0.014, 0.014], 5, Color(0.1, 0.3, 0.6))
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(-1.15, 0.0, 0)), [0.2, -0.08, 0.2, 0.08], 10, BLACK)


static func _p_bird_bath(b: PB) -> void:
	var m := Mats.m("render")
	b.lat(m, 0, 0, 0, [0.22, 0, 0.22, 0.06, 0.15, 0.09, 0.09, 0.16, 0.075, 0.35, 0.1, 0.42, 0.075, 0.48, 0.08, 0.65, 0.14, 0.7, 0.32, 0.8, 0.36, 0.86, 0.36, 0.9, 0.32, 0.9, 0.29, 0.85], 14, Color(0.6, 0.6, 0.56))
	b.lat(MT, 0, 0.865, 0, [0.31, 0, 0, 0.0], 12, Color(0.12, 0.16, 0.2))


static func _p_satellite_dish(b: PB) -> void:
	b.bx(MT, 0, -0.08, 0.015, 0.1, 0.16, 0.03, GALV)
	b.tube(MT, [_v(0, 0, 0.03), _v(0, 0.0, 0.18), _v(0, 0.12, 0.24)], [0.02, 0.02, 0.02], 6, GALV)
	var xf := Transform3D(Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, PI / 2 - 0.35), _v(0, 0.14, 0.27)) * Transform3D(Basis.from_scale(_v(0.92, 1, 1.08)), Vector3.ZERO)
	var c := Color(0.42, 0.43, 0.45)
	b.lathe(MT, xf, [0, -0.0, 0.18, 0.025, 0.31, 0.085], 16, c * 0.7)      # back
	b.lathe(MT, xf, [0.31, 0.085, 0.17, 0.035, 0, 0.012], 16, c)           # front
	var f := xf * _v(0, 0.33, 0.06)
	b.bar(MT, xf * _v(0, 0.06, 0.29), f, 0.02, 0.02, DARK)
	b.box(F, Transform3D(xf.basis.orthonormalized(), f), _v(0.06, 0.09, 0.06), Color(0.8, 0.8, 0.8), Vector2.ZERO, true)
	b.tube(F, [_v(0.02, 0.05, 0.1), _v(0.06, -0.15, 0.03), _v(0.05, -0.5, 0.012)], [0.006, 0.006, 0.006], 3, BLACK)


static func _p_gate_garden(b: PB) -> void:
	var c := Color(0.08, 0.16, 0.13)
	for s: float in [-1.0, 1.0]:
		b.bx(Mats.m("brick_red"), s * 0.62, 0, 0, 0.24, 1.0, 0.24, WHITE * 1.1)
		b.bv(Mats.m("render"), s * 0.62, 1.0, 0, 0.32, 0.09, 0.32, 0.03, Color(0.95, 0.93, 0.88))
		b.bx(MT, s * 0.46, 0.08, 0, 0.035, 0.86, 0.035, c)
	b.bx(MT, 0, 0.1, 0, 0.92, 0.035, 0.035, c)
	b.bx(MT, 0, 0.55, 0, 0.92, 0.03, 0.03, c)
	var top := []; var rr := []
	for k in 9:
		var t := k / 8.0
		top.append(_v(lerpf(-0.46, 0.46, t), 0.9 + 0.16 * sin(t * PI), 0)); rr.append(0.016)
	b.tube(MT, top, rr, 5, c)
	for k in 7:
		var t := (k + 1) / 8.0
		var x := lerpf(-0.46, 0.46, t)
		b.rod(MT, _v(x, 0.11, 0), _v(x, 0.9 + 0.16 * sin(t * PI), 0), 0.009, c, 4)
	b.bx(MT, 0.36, 0.72, 0.03, 0.1, 0.03, 0.03, STEEL)
	b.bx(MT, 0, 0.62, 0.02, 0.16, 0.12, 0.01, Color(0.6, 0.48, 0.2))
	b.txt(F, 0, 0.68, 0.026, "17", 0.07, BLACK)


static func _p_basketball_hoop(b: PB) -> void:
	b.lat(MT, 0, 0, -0.6, [0.14, 0, 0.14, 0.03, 0.06, 0.05, 0.055, 3.2, 0, 3.23], 8, DARK)
	b.bar(MT, _v(0, 3.1, -0.6), _v(0, 3.3, -0.03), 0.07, 0.07, DARK)
	b.bar(MT, _v(0, 2.8, -0.6), _v(0, 3.0, -0.03), 0.05, 0.05, DARK)
	b.bx(F, 0, 2.9, 0, 1.4, 0.95, 0.04, Color(0.88, 0.88, 0.85))
	for e: Array in [[0, 3.8, 1.4, 0.05], [0, 2.9, 1.4, 0.05], [0, 3.42, 0.5, 0.04], [0, 3.08, 0.5, 0.04]]:
		b.bx(F, e[0], e[1], 0.022, e[2], e[3], 0.004, RED)
	for s: float in [-1.0, 1.0]:
		b.bx(F, s * 0.675, 2.9, 0.022, 0.05, 0.95, 0.004, RED)
		b.bx(F, s * 0.23, 3.08, 0.022, 0.04, 0.38, 0.004, RED)
	var N := 12
	var ring := []; var rr := []
	for k in N + 1:
		ring.append(_v(cos(TAU * k / N) * 0.23, 3.05, 0.3 + sin(TAU * k / N) * 0.23)); rr.append(0.012)
	b.tube(MT, ring, rr, 5, Color(0.95, 0.3, 0.04))
	b.bx(MT, 0, 3.0, 0.05, 0.14, 0.07, 0.08, Color(0.95, 0.3, 0.04))
	for k in N:
		var p: Vector3 = ring[k]
		for d: int in [1, N - 1]:
			var q: Vector3 = ring[(k + d) % N]
			b.bar(F, p, _v(q.x * 0.72, 2.82, 0.3 + (q.z - 0.3) * 0.72), 0.008, 0.008, WHITE)
			b.bar(F, _v(p.x * 0.72, 2.82, 0.3 + (p.z - 0.3) * 0.72), _v(q.x * 0.55, 2.62, 0.3 + (q.z - 0.3) * 0.55), 0.008, 0.008, WHITE)


# ------------------------------------------------------------------ roof

static func _p_ac_unit(b: PB) -> void:
	var c := Color(0.62, 0.63, 0.62)
	for x: float in [-0.5, 0.5]:
		b.bx(MT, x, 0, 0, 0.08, 0.12, 0.95, DARK)
	b.bv(MT, 0, 0.12, 0, 1.3, 0.85, 0.85, 0.025, c)
	b.bx(MT, 0, 0.97, 0, 1.24, 0.02, 0.8, c * 0.8)
	for k in 9:   # louvres
		b.box(MT, _at(-0.22, 0.24 + k * 0.075, 0.43, 0, 0.5), _v(0.76, 0.012, 0.06), c * 0.75)
	b.bx(F, -0.22, 0.2, 0.42, 0.78, 0.7, 0.012, BLACK)
	b.bx(MT, 0.42, 0.2, 0.428, 0.3, 0.65, 0.01, c * 0.9)
	b.bx(F, 0.42, 0.65, 0.435, 0.12, 0.08, 0.005, Color(0.9, 0.75, 0.1))
	for x: float in [-0.32, 0.32]:
		b.lat(F, x, 0.985, 0, [0.27, 0, 0, 0.004], 14, BLACK)
		b.lat(MT, x, 0.98, 0, [0.31, 0, 0.3, 0.07, 0.275, 0.07, 0.27, 0.0], 14, c * 0.85)
		for k in 5:
			var xf := Transform3D(Basis(Vector3.UP, TAU * k / 5), _v(x, 1.01, 0))
			b.tri(MT, xf * _v(0.02, 0, -0.03), xf * _v(0.25, 0.02, -0.08), xf * _v(0.25, 0.0, 0.08), STEEL * 0.7)
		b.bar(MT, _v(x - 0.29, 1.05, 0), _v(x + 0.29, 1.05, 0), 0.015, 0.01, DARK)
		b.bar(MT, _v(x, 1.05, -0.29), _v(x, 1.05, 0.29), 0.015, 0.01, DARK)
	b.tube(MT, [_v(0.65, 0.35, -0.2), _v(0.76, 0.35, -0.2), _v(0.78, 0.05, -0.2), _v(0.78, 0.04, -0.7)], [0.035, 0.035, 0.035, 0.035], 6, Color(0.7, 0.62, 0.45))


static func _p_vent(b: PB) -> void:
	b.bx(MT, 0, 0, 0, 0.6, 0.06, 0.6, GALV * 0.7)
	b.lat(MT, 0, 0.05, 0, [0.2, 0, 0.17, 0.05, 0.17, 0.55, 0.2, 0.57], 12, GALV * 0.9)
	b.lat(MT, 0, 0.6, 0, [0.17, 0, 0.27, 0.1, 0.27, 0.28, 0.16, 0.38, 0, 0.42], 14, GALV)
	for k in 14:
		var a := TAU * k / 14
		b.bar(MT, _v(cos(a) * 0.275, 0.7, sin(a) * 0.275), _v(cos(a + 0.25) * 0.275, 0.88, sin(a + 0.25) * 0.275), 0.03, 0.02, GALV * 0.55)


static func _p_water_tank(b: PB) -> void:
	var c := DARK
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			b.bx(MT, sx * 0.75, 0, sz * 0.75, 0.1, 1.5, 0.1, c)
			b.bx(MT, sx * 0.75, 0, sz * 0.75, 0.24, 0.03, 0.24, c)
		b.bar(MT, _v(sx * 0.75, 0.1, -0.75), _v(sx * 0.75, 1.4, 0.75), 0.04, 0.04, c)
		b.bar(MT, _v(-0.75, 0.1, sx * 0.75), _v(0.75, 1.4, sx * 0.75), 0.04, 0.04, c)
		b.bar(MT, _v(-0.95, 1.5, sx * 0.75), _v(0.95, 1.5, sx * 0.75), 0.1, 0.14, c)
		b.bar(MT, _v(sx * 0.4, 1.56, -1.0), _v(sx * 0.4, 1.56, 1.0), 0.1, 0.1, c)
	b.lat(Mats.m("wood"), 0, 1.6, 0, [0, 0, 1.12, 0.0, 1.08, 1.75], 18, Color(0.75, 0.66, 0.58))
	for k in 5:
		b.lat(MT, 0, 1.68 + k * 0.38, 0, [1.13 - k * 0.008, 0, 1.13 - k * 0.008, 0.045], 18, Color(0.25, 0.22, 0.2))
	b.lat(MT, 0, 3.35, 0, [1.18, -0.02, 1.2, 0, 0.12, 0.55, 0.1, 0.62, 0, 0.66], 18, Color(0.3, 0.32, 0.33))
	b.rod(MT, _v(0, 0, 0), _v(0, 1.6, 0), 0.06, GALV * 0.7, 7)
	for s: float in [-0.18, 0.18]:
		b.rod(MT, _v(s, 0, 1.22), _v(s, 3.5, 1.16), 0.016, GALV, 4)
	for k in 11:
		b.rod(MT, _v(-0.18, 0.25 + k * 0.3, 1.21), _v(0.18, 0.25 + k * 0.3, 1.21), 0.011, GALV, 4)


static func _p_antenna(b: PB) -> void:
	b.lat(MT, 0, 0, 0, [0.12, 0, 0.12, 0.03, 0.035, 0.05, 0.025, 3.8, 0, 3.82], 7, GALV)
	for k in 3:
		var a := TAU * k / 3
		b.bar(MT, _v(cos(a) * 0.75, 0, sin(a) * 0.75), _v(0, 2.1, 0), 0.008, 0.008, STEEL)
	for e: Array in [[3.6, 0.0, 1.3, 9], [2.8, 1.2, 0.9, 6]]:   # yagi aerials
		var xf := Transform3D(Basis(Vector3.UP, e[1]), _v(0, e[0], 0))
		b.bar(MT, xf * _v(0, 0, -0.35), xf * _v(0, 0, e[2]), 0.02, 0.02, GALV)
		for k in int(e[3]):
			var z := -0.05 + (float(e[2])) * k / float(e[3])
			var w := 0.3 - k * 0.018
			b.bar(MT, xf * _v(-w, 0.012, z), xf * _v(w, 0.012, z), 0.009, 0.009, GALV)
		for y: float in [-0.12, -0.04, 0.04, 0.12]:
			b.bar(MT, xf * _v(-0.3, y, -0.33), xf * _v(0.3, y, -0.33), 0.009, 0.009, GALV)
	b.lathe(MT, Transform3D(Basis(Vector3.UP, -0.8) * Basis(Vector3.RIGHT, PI / 2), _v(-0.1, 1.9, 0.12)), [0, 0, 0.2, 0.03, 0.22, 0.12, 0.2, 0.12, 0, 0.1], 12, Color(0.8, 0.8, 0.8))
	b.ball(GL, _v(0, 3.9, 0), 0.06, 7, 5, _g(1.0, 0.05, 0.03, 3.0))


static func _p_skylight(b: PB) -> void:
	b.bx(F, 0, 0, 0, 1.6, 0.25, 1.2, Color(0.3, 0.31, 0.32))
	b.bx(MT, 0, 0.25, 0, 1.68, 0.05, 1.28, GALV * 0.7)
	var y0 := 0.3; var y1 := 0.72
	for s: float in [-1.0, 1.0]:
		var g0 := _g(1.0, 0.72, 0.4, 0.5); var g1 := _g(1.0, 0.8, 0.5, 0.95)
		if s > 0.0: b.gq(GL, _v(-0.76, y0, 0.56), _v(-0.76, y1, 0), _v(0.76, y1, 0), _v(0.76, y0, 0.56), g0, g1)
		else: b.gq(GL, _v(0.76, y0, -0.56), _v(0.76, y1, 0), _v(-0.76, y1, 0), _v(-0.76, y0, -0.56), g0, g1)
		for k in 5:
			var x := -0.76 + k * 0.38
			b.bar(MT, _v(x, y0, s * 0.57), _v(x, y1 + 0.01, 0), 0.035, 0.03, DARK)
		b.bar(MT, _v(-0.78, y0 + 0.02, s * 0.57), _v(0.78, y0 + 0.02, s * 0.57), 0.04, 0.05, DARK)
	b.tri(MT, _v(0.77, y0, 0.56), _v(0.77, y1, 0), _v(0.77, y0, -0.56), GALV * 0.6)
	b.tri(MT, _v(-0.77, y0, -0.56), _v(-0.77, y1, 0), _v(-0.77, y0, 0.56), GALV * 0.6)
	b.bar(MT, _v(-0.8, y1 + 0.02, 0), _v(0.8, y1 + 0.02, 0), 0.07, 0.05, DARK)


static func _p_chimney(b: PB) -> void:
	var m := Mats.m("brick_red")
	b.bx(m, 0, -0.6, 0, 1.12, 1.75, 0.5, WHITE)
	b.bx(m, 0, 1.15, 0, 1.18, 0.08, 0.56, Color(0.8, 0.8, 0.8))
	b.bx(m, 0, 1.23, 0, 1.26, 0.14, 0.64, Color(0.95, 0.95, 0.95))
	b.bx(F, 0, 1.37, 0, 1.2, 0.05, 0.58, Color(0.42, 0.41, 0.39))
	for k in 4:
		var x := -0.42 + k * 0.28
		var h := 0.4 if k != 2 else 0.55
		var c := Color(0.55, 0.27, 0.16) if k != 1 else Color(0.62, 0.5, 0.36)
		b.lat(F, x, 1.4, 0, [0.11, 0, 0.095, 0.05, 0.085, h * 0.8, 0.115, h * 0.83, 0.115, h * 0.93, 0.095, h, 0.075, h], 9, c)
		b.lat(F, x, 1.4 + h - 0.02, 0, [0.09, 0, 0, 0], 9, BLACK)
	b.bar(MT, _v(0.45, 0.9, 0.27), _v(0.45, 2.35, 0.27), 0.022, 0.022, GALV)
	b.bar(MT, _v(0.45, 2.3, 0.0), _v(0.45, 2.3, 0.75), 0.015, 0.015, GALV)
	for k in 6:
		b.bar(MT, _v(0.28, 2.31, 0.08 + k * 0.12), _v(0.62, 2.31, 0.08 + k * 0.12), 0.008, 0.008, GALV)


static func _p_roof_door(b: PB) -> void:
	var m := Mats.m("render")
	b.bx(m, 0, 0, 0, 2.2, 2.4, 2.4, Color(0.75, 0.74, 0.72))
	b.bx(MT, 0, 2.4, 0.05, 2.4, 0.1, 2.6, GALV * 0.6)
	b.bx(MT, 0, 0, 1.2, 1.02, 2.12, 0.05, DARK)
	b.bx(MT, 0, 0.02, 1.225, 0.9, 2.03, 0.03, Color(0.2, 0.3, 0.32))
	b.bx(MT, 0, 0.05, 1.243, 0.8, 0.25, 0.01, STEEL)
	b.bx(MT, 0, 1.0, 1.255, 0.7, 0.05, 0.04, STEEL)
	b.bx(GL, 0, 1.45, 1.243, 0.22, 0.4, 0.006, _g(1.0, 0.75, 0.45, 0.7))
	b.bx(F, 0, 0, 1.4, 1.1, 0.08, 0.4, Color(0.4, 0.4, 0.4))
	b.bv(MT, 0, 2.2, 1.24, 0.3, 0.14, 0.12, 0.02, DARK, Transform3D.IDENTITY, true)
	b.bx(GL, 0, 2.17, 1.25, 0.24, 0.035, 0.09, _g(1.0, 0.8, 0.5, 3.0))
	b.bx(F, 0.75, 1.3, 1.202, 0.26, 0.36, 0.01, Color(0.85, 0.7, 0.1))
	b.txt(F, 0.75, 1.52, 1.21, "ROOF", 0.06, BLACK)
	b.txt(F, 0.75, 1.42, 1.21, "keep out", 0.04, BLACK)


# ------------------------------------------------------------------ docks

static func _container(b: PB, c: Color, name: String) -> void:
	var L := 3.05; var W := 1.22; var H := 2.6
	# frame
	for s: float in [-1.0, 1.0]:
		for e: float in [-1.0, 1.0]:
			b.bx(MT, s * (L - 0.06), 0, e * (W - 0.06), 0.12, H, 0.12, c * 0.9)
			for y: float in [0.0, H - 0.12]:
				b.bx(MT, s * (L - 0.08), y, e * (W - 0.08), 0.17, 0.125, 0.17, c * 0.6)
		b.bx(MT, 0, 0.02, s * (W - 0.04), 5.9, 0.15, 0.08, c * 0.85)
		b.bx(MT, 0, H - 0.1, s * (W - 0.04), 5.9, 0.08, 0.08, c * 0.85)
		b.bx(MT, s * (L - 0.05), 0.02, 0, 0.1, 0.14, 2.3, c * 0.85)
		b.bx(MT, s * (L - 0.05), H - 0.12, 0, 0.1, 0.11, 2.3, c * 0.85)
	# corrugated long sides: trapezoid wave
	var n := 21
	var p := 5.86 / n
	for s: float in [-1.0, 1.0]:
		for k in n:
			var x := -2.93 + k * p
			var xs := [x, x + p * 0.3, x + p * 0.5, x + p * 0.8, x + p]
			var zs := [W - 0.03, W - 0.03, W - 0.075, W - 0.075, W - 0.03]
			for q in 4:
				var a := _v(xs[q], 0.16, zs[q] * s); var e := _v(xs[q + 1], 0.16, zs[q + 1] * s)
				var up := _v(0, H - 0.25, 0)
				var cc: Color = c * ([1.0, 0.82, 0.72, 0.9][q] * (0.96 + 0.04 * (k % 3)))
				if s > 0.0: b.gq(MT, a, a + up, e + up, e, cc * 0.8, cc)
				else: b.gq(MT, e, e + up, a + up, a, cc * 0.8, cc)
	# blank end (-X)
	for k in 8:
		var z := -1.1 + k * 0.275
		var d := 0.0 if k % 2 == 0 else 0.045
		b.quad(MT, _v(-L + 0.03 + d, 0.16, z), _v(-L + 0.03 + d, H - 0.1, z), _v(-L + 0.03 + d, H - 0.1, z + 0.275), _v(-L + 0.03 + d, 0.16, z + 0.275), c * (1.0 if k % 2 == 0 else 0.75))
		if k > 0:
			b.quad2(MT, _v(-L + 0.03, 0.16, z), _v(-L + 0.03, H - 0.1, z), _v(-L + 0.075, H - 0.1, z), _v(-L + 0.075, 0.16, z), c * 0.85)
	# doors (+X)
	for s: float in [-1.0, 1.0]:
		b.bx(MT, L - 0.05, 0.16, s * 0.56, 0.05, H - 0.28, 1.08, c)
		for y: float in [0.3, 0.98, 1.66]:
			b.bx(MT, L - 0.022, y, s * 0.56, 0.012, 0.56, 0.94, c * 0.86)
		for z: float in [0.3, 0.82]:
			b.rod(MT, _v(L + 0.02, 0.1, s * z), _v(L + 0.02, H - 0.06, s * z), 0.02, GALV, 5)
			b.bx(MT, L + 0.02, 1.0, s * z, 0.03, 0.04, 0.24, GALV)
			for y: float in [0.14, 2.42]:
				b.bx(MT, L + 0.005, y, s * z, 0.04, 0.06, 0.09, GALV * 0.7)
	b.bx(MT, 0, H - 0.05, 0, 5.95, 0.03, 2.36, c * 0.7)
	for k in 12:
		b.bx(MT, -2.7 + k * 0.49, H - 0.02, 0, 0.2, 0.015, 2.2, c * 0.8)
	var white := Color(0.88, 0.88, 0.85)
	b.txt(F, -0.6, 1.75, W - 0.02, name, 0.62, white)
	b.text(F, _at(0.6, 1.75, -W + 0.02, PI), name, 0.62, white)
	var r := _rng(name.hash())
	b.text(F, _at(L - 0.018, 2.28, -0.55, PI / 2), "BNO %d" % r.randi_range(100, 999), 0.12, white)
	for k in 9:   # rust streaks
		var s := 1.0 if k % 2 == 0 else -1.0
		var x := r.randf_range(-2.7, 2.7); var h := r.randf_range(0.2, 0.9); var w := r.randf_range(0.04, 0.12)
		b.bx(F, x, H - 0.1 - h if k % 3 else 0.17, s * (W - 0.027), w, h, 0.004, Color(0.26, 0.12, 0.06))


static func _p_container_red(b: PB) -> void: _container(b, Color(0.55, 0.09, 0.07), "GROT")
static func _p_container_blue(b: PB) -> void: _container(b, Color(0.07, 0.2, 0.45), "NORDLUX")
static func _p_container_green(b: PB) -> void: _container(b, Color(0.08, 0.32, 0.18), "EVERGLUM")
static func _p_container_grey(b: PB) -> void: _container(b, Color(0.45, 0.46, 0.46), "SEAGULL")


static func _p_pallet(b: PB) -> void:
	var m := Mats.m("wood")
	for k in 7:
		b.pl(m, 0, 0.12, -0.45 + k * 0.15, 1.2, 0.022, 0.11, Color(1, 0.95, 0.85) * (0.8 + 0.08 * (k * 5 % 3)))
	for x: float in [-0.55, 0.0, 0.55]:
		b.pl(m, x, 0.1, 0, 0.1, 0.022, 1.0, Color(0.85, 0.8, 0.72))
		b.pl(m, x, 0, 0, 0.1, 0.022, 1.0, Color(0.7, 0.65, 0.58))
		for z: float in [-0.43, 0.0, 0.43]:
			b.pl(m, x, 0.02, z, 0.1, 0.08, 0.14, Color(0.8, 0.75, 0.66))


static func _p_barrel(b: PB) -> void:
	var c := Color(0.08, 0.24, 0.42)
	b.lat(MT, 0, 0, 0, [0.285, 0, 0.3, 0.015, 0.3, 0.03, 0.285, 0.04, 0.285, 0.28, 0.3, 0.3, 0.285, 0.32, 0.285, 0.56, 0.3, 0.58, 0.285, 0.6, 0.285, 0.84, 0.3, 0.85, 0.3, 0.875, 0.285, 0.88, 0.28, 0.86, 0, 0.86], 16, c, [c, c, c, c, c, c, Color(0.75, 0.55, 0.08), c, c, c, c, c, c, c, c * 0.8])
	b.lat(MT, 0.17, 0.86, 0.05, [0.035, 0, 0.035, 0.02, 0, 0.02], 7, STEEL)
	b.lat(MT, -0.18, 0.86, -0.05, [0.02, 0, 0.02, 0.015, 0, 0.015], 6, STEEL)
	b.box(F, _at(0, 0.72, 0.287), _v(0.16, 0.16, 0.004), Color(0.92, 0.5, 0.05))
	b.txt(F, 0, 0.72, 0.29, "!", 0.11, BLACK)


static func _p_crate(b: PB) -> void:
	var m := Mats.m("wood")
	var c := Color(1, 0.92, 0.8)
	b.bx(m, 0, 0.02, 0, 0.93, 0.94, 0.93, c * 0.62)
	for k in 4:
		var xf := Transform3D(Basis(Vector3.UP, PI * 0.5 * k))
		for q in 5:
			b.box(m, xf * _at(0, 0.1 + q * 0.2, 0.475), _v(0.95, 0.18, 0.02), c * (0.82 + 0.06 * ((q + k) % 3)))
			b._grain(m, 5)
		for x: float in [-0.44, 0.44]:
			b.box(m, xf * _at(x, 0.5, 0.49), _v(0.12, 1.0, 0.03), c)
		b.box(m, xf * _at(0, 0.5, 0.49) * Transform3D(Basis(Vector3.BACK, 0.82), Vector3.ZERO), _v(0.12, 1.12, 0.025), c * 0.95)
		for x: float in [-0.44, 0.44]:
			for y: float in [0.06, 0.94]:
				b.box(F, xf * _at(x, y, 0.506), _v(0.025, 0.025, 0.006), BLACK)
	for k in 5:
		b.pl(m, 0, 0.965, -0.4 + k * 0.2, 1.0, 0.03, 0.18, c * (0.85 + 0.06 * (k % 3)))


static func _p_tyre_stack(b: PB) -> void:
	var r := _rng(2)
	for k in 4:
		var o := _v(r.randf_range(-0.04, 0.04), k * 0.215, r.randf_range(-0.04, 0.04))
		var c := Color(0.055, 0.055, 0.06) * r.randf_range(0.85, 1.3)
		b.lat(F, o.x, o.y, o.z, [0.2, 0.02, 0.3, 0.0, 0.335, 0.04, 0.335, 0.17, 0.3, 0.21, 0.2, 0.19, 0.2, 0.02], 16, c)
		for q in 16:
			var a := TAU * (q + 0.5) / 16
			var d0 := _v(cos(a), 0, -sin(a)) * 0.341; var d1 := _v(cos(a + 0.16), 0, -sin(a + 0.16)) * 0.341; var sk := _v(cos(a + 0.12), 0, -sin(a + 0.12)) * 0.341; var s1 := _v(cos(a + 0.28), 0, -sin(a + 0.28)) * 0.341
			b.quad(F, o + d0 + _v(0, 0.045, 0), o + sk + _v(0, 0.165, 0), o + s1 + _v(0, 0.165, 0), o + d1 + _v(0, 0.045, 0), c * 0.45)


static func _p_fork_lift(b: PB) -> void:
	var y := Color(0.85, 0.5, 0.04)
	b.bv(MT, 0, 0.2, -0.45, 1.05, 0.5, 1.5, 0.06, y)
	b.bv(MT, 0, 0.35, -1.12, 1.05, 0.62, 0.42, 0.1, DARK)
	b.bv(MT, 0, 0.66, -0.75, 0.9, 0.2, 0.6, 0.05, y)
	b.txt(F, 0, 0.0, 0, " ", 0.01, y)
	for s: float in [-1.0, 1.0]:
		_wheel(b, _v(s * 0.48, 0.27, 0.22), 0.27, 0.2)
		_wheel(b, _v(s * 0.46, 0.2, -0.95), 0.2, 0.16)
		# guard
		b.bar(MT, _v(s * 0.45, 0.7, 0.2), _v(s * 0.42, 2.05, -0.05), 0.06, 0.06, DARK)
		b.bar(MT, _v(s * 0.45, 0.85, -1.05), _v(s * 0.42, 2.05, -0.85), 0.06, 0.06, DARK)
		b.bar(MT, _v(s * 0.42, 2.05, 0.0), _v(s * 0.42, 2.05, -0.9), 0.06, 0.06, DARK)
		# mast
		b.bx(MT, s * 0.3, 0.08, 0.5, 0.09, 2.1, 0.12, DARK)
		b.bx(MT, s * 0.21, 0.12, 0.52, 0.07, 2.0, 0.1, STEEL * 0.7)
		b.bx(MT, s * 0.24, 0.12, 0.6, 0.11, 0.5, 0.05, STEEL)
		b.ext(MT, Transform3D(Basis(Vector3.UP, -PI / 2), _v(s * 0.24, 0.12, 0.62)), PackedVector2Array([Vector2(0, 0), Vector2(1.05, 0.0), Vector2(1.05, 0.015), Vector2(0, 0.05)]), 0.11, STEEL)
		b.box(GL, _at(s * 0.42, 1.95, 0.02), _v(0.12, 0.09, 0.04), _g(1, 0.95, 0.8, 0.7))
	for k in 6:
		b.bx(MT, 0, 2.05, -0.05 - k * 0.16, 0.84, 0.03, 0.04, DARK)
	for v: float in [0.2, 0.52, 0.8]:
		b.bx(MT, 0, v, 0.565, 0.8, 0.07, 0.04, DARK)
	b.bx(MT, 0, 2.1, 0.5, 0.68, 0.08, 0.12, DARK)
	b.rod(MT, _v(0, 0.2, 0.46), _v(0, 1.9, 0.46), 0.045, STEEL, 7)
	b.bv(F, 0, 0.86, -0.6, 0.46, 0.1, 0.44, 0.03, BLACK)
	b.box(F, _at(0, 1.15, -0.84, 0, -0.15), _v(0.44, 0.5, 0.08), BLACK)
	b.bar(MT, _v(0, 0.7, 0.05), _v(0, 1.08, -0.12), 0.04, 0.04, DARK)
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, -0.7), _v(0, 1.09, -0.13)), [0.12, 0, 0.15, 0.0, 0.15, 0.025, 0.12, 0.025], 12, BLACK)
	b.ball(GL, _v(0.3, 2.13, -0.75), 0.05, 6, 4, _g(1, 0.45, 0.03, 2.0))
	b.bx(F, 0, 0.45, -1.335, 0.6, 0.1, 0.005, y)


static func _p_cable_drum(b: PB) -> void:
	var m := Mats.m("wood")
	var xf := Transform3D(Basis(Vector3.BACK, PI / 2), _v(0, 0.7, 0))
	for s: float in [-1.0, 1.0]:
		b.ext(m, Transform3D(Basis(Vector3.UP, PI / 2), _v(s * 0.42, 0.7, 0)), _circle(0.7, 18), 0.07, Color(0.95, 0.88, 0.78))
		for k in 4:
			var a := PI * k / 4
			b.bar(F, _v(s * 0.462, 0.7 + sin(a) * 0.6, cos(a) * 0.6), _v(s * 0.462, 0.7 - sin(a) * 0.6, -cos(a) * 0.6), 0.02 if k % 2 else 0.1, 0.012, WOOD * (0.4 if k % 2 else 0.75))
		b.ext(MT, Transform3D(Basis(Vector3.UP, PI / 2), _v(s * 0.47, 0.7, 0)), _circle(0.09, 10), 0.02, DARK)
	var prof := []
	for k in 13:
		prof.append(0.49 + (0.025 if k % 2 else 0.0)); prof.append(-0.385 + k * 0.064)
	b.lathe(F, xf, prof, 16, Color(0.06, 0.06, 0.07))
	b.tube(F, [_v(0.1, 0.7, 0.5), _v(0.12, 0.3, 0.52), _v(0.15, 0.03, 0.62), _v(0.3, 0.03, 0.95)], [0.03, 0.03, 0.03, 0.03], 6, Color(0.08, 0.08, 0.09))
	for s: float in [-0.35, 0.35]:
		b.ext(F, Transform3D(Basis(Vector3.UP, PI / 2), _v(s * 1.2, 0, -0.4)), PackedVector2Array([Vector2(-0.2, 0), Vector2(0.12, 0), Vector2(0.12, 0.12)]), 0.1, WOOD)


static func _p_bollard_ship(b: PB) -> void:
	var c := Color(0.07, 0.07, 0.08)
	b.bx(Mats.m("concrete_wall"), 0, 0, 0, 0.9, 0.08, 0.9, WHITE * 0.9)
	b.lat(MT, 0, 0.08, 0, [0.34, 0, 0.34, 0.04, 0.22, 0.09, 0.18, 0.2, 0.18, 0.38, 0.28, 0.45, 0.3, 0.52, 0.26, 0.6, 0.1, 0.64, 0, 0.64], 14, c, [c, c, c, c, c, Color(0.75, 0.55, 0.08), Color(0.75, 0.55, 0.08), Color(0.7, 0.5, 0.08), Color(0.7, 0.5, 0.08)])
	for k in 6:
		var a := TAU * k / 6
		b.lat(MT, cos(a) * 0.29, 0.12, sin(a) * 0.29, [0.03, 0, 0.03, 0.025, 0, 0.03], 6, STEEL * 0.7)
	for j in 3:   # rope turns
		var ring := []; var rr := []
		for k in 13:
			ring.append(_v(cos(TAU * k / 12) * 0.21, 0.24 + j * 0.055 + 0.004 * k, sin(TAU * k / 12) * 0.21)); rr.append(0.028)
		b.tube(F, ring, rr, 5, Color(0.5, 0.42, 0.28) * (0.9 + 0.1 * (j % 2)))
	b.tube(F, [_v(0.1, 0.28, 0.2), _v(0.35, 0.14, 0.3), _v(0.6, 0.03, 0.35), _v(0.95, 0.025, 0.2)], [0.028, 0.028, 0.028, 0.028], 5, Color(0.5, 0.42, 0.28))


# ------------------------------------------------------------------ beach and sea

static func _hut(b: PB, c: Color, c2: Color, num: String, open: bool) -> void:
	var W := 0.98; var D := 1.05; var H := 1.75; var R := 2.55; var y0 := 0.22
	for x: float in [-0.8, 0.8]:
		b.bx(F, x, 0, 0, 0.14, y0, 2.1, WOOD * 0.6)
	b.bx(F, 0, y0 - 0.05, 0.22, 2.0, 0.07, 2.55, WOOD * 0.8)
	b.bx(F, 0, 0.0, 1.6, 0.9, 0.11, 0.22, WOOD * 0.8)
	# side and back boards
	for k in 11:
		var h := (H - y0 - 0.05) / 11.0
		var y := y0 + h * (k + 0.5)
		var sh := 1.0 - 0.05 * (k % 2)
		for s: float in [-1.0, 1.0]:
			b.box(F, Transform3D(Basis(Vector3.UP, PI / 2) * Basis(Vector3.RIGHT, s * -0.07), _v(s * W, y, 0)), _v(2.1, h * 1.04, 0.02), (c if k % 2 == 0 else c2) * sh)
		b.box(F, _at(0, y, -D, 0, 0.07), _v(1.96, h * 1.04, 0.02), (c if k % 2 == 0 else c2) * sh)
	# front with vertical boards up to the gable
	for k in 14:
		var x0 := -W + k * W / 7.0; var x1 := x0 + W / 7.0
		var t0 := lerpf(R, H, absf(x0) / W); var t1 := lerpf(R, H, absf(x1) / W)
		var inner := x0 > -0.45 and x1 < 0.45
		var lo := 2.02 if inner else y0
		var cc := c if k % 2 == 0 else c2
		b.quad(F, _v(x0, lo, D), _v(x0, t0, D), _v(x1, t1, D), _v(x1, lo, D), cc)
		b.quad(F, _v(-x0, y0, -D), _v(-x0, t0, -D), _v(-x1, t1, -D), _v(-x1, y0, -D), cc)
		b.bx(F, x0, lo, D + 0.004, 0.012, minf(t0, t1) - lo, 0.012, cc * 0.7)
	for s: float in [-1.0, 1.0]:
		b.bx(F, s * W, y0, D + 0.01, 0.07, H - y0 - 0.07, 0.07, WHITE)
		b.bx(F, s * W, y0, -D, 0.07, H - y0 - 0.07, 0.07, WHITE)
		b.bx(F, s * 0.45, y0, D + 0.02, 0.06, 1.82, 0.05, WHITE)
		# roof
		var e := _v(s * (W + 0.16), H - 0.13, 0); var r := _v(0, R + 0.04, 0)
		b.bar(F, _v(e.x, e.y, D + 0.17), _v(0, r.y, D + 0.17), 0.03, 0.13, WHITE)
		b.bar(F, _v(e.x, e.y, -D - 0.12), _v(0, r.y, -D - 0.12), 0.03, 0.13, WHITE)
		var a := _v(e.x, e.y, D + 0.16); var q := _v(e.x, e.y, -D - 0.12)
		var t := _v(0, r.y, D + 0.16); var u := _v(0, r.y, -D - 0.12)
		if s < 0.0: b.quad(F, q, u, t, a, c2.lerp(DARK, 0.6)); b.quad(F, a, t, u, q, WOOD * 0.5)
		else: b.quad(F, a, t, u, q, c2.lerp(DARK, 0.6)); b.quad(F, q, u, t, a, WOOD * 0.5)
	b.bx(F, 0, 2.0, D + 0.02, 0.96, 0.06, 0.05, WHITE)
	b.ball(F, _v(0, R + 0.1, D + 0.17), 0.05, 6, 4, WHITE)
	b.bx(F, 0, 2.13, D + 0.015, 0.34, 0.24, 0.02, WHITE)
	b.txt(F, 0, 2.25, D + 0.027, num, 0.15, c * 0.7)
	# doors
	for s: float in [-1.0, 1.0]:
		var hinge := Transform3D(Basis(Vector3.UP, s * (2.3 if open else 0.0)), _v(s * 0.42, y0, D + 0.03))
		b.box(F, hinge * _at(-s * 0.21, 0.89, 0), _v(0.41, 1.76, 0.03), WHITE)
		for y: float in [0.45, 1.3]:
			b.box(F, hinge * _at(-s * 0.21, y, 0.018), _v(0.3, 0.62, 0.01), c)
			b.box(F, hinge * _at(-s * 0.21, y, -0.018), _v(0.3, 0.62, 0.01), c)
		if not open:
			b.ball(MT, _v(s * 0.05, 1.1, D + 0.07), 0.022, 5, 4, STEEL)
	if open:
		b.quad(F, _v(-0.62, y0 + 0.03, 0.2), _v(-0.62, 2.0, 0.2), _v(0.62, 2.0, 0.2), _v(0.62, y0 + 0.03, 0.2), Color(0.5, 0.44, 0.36))
		b.bx(F, 0.1, 0.25, 0.4, 0.4, 0.45, 0.3, Color(0.3, 0.5, 0.6))
		b.bar(F, _v(-0.25, 0.25, 0.7), _v(-0.32, 1.65, 0.28), 0.3, 0.05, Color(0.95, 0.5, 0.15))


static func _p_beach_hut(b: PB) -> void: _hut(b, Color(0.12, 0.42, 0.62), Color(0.85, 0.87, 0.86), "12", false)
static func _p_beach_hut_b(b: PB) -> void: _hut(b, Color(0.85, 0.38, 0.45), Color(0.9, 0.82, 0.72), "13", true)
static func _p_beach_hut_c(b: PB) -> void: _hut(b, Color(0.88, 0.65, 0.15), Color(0.25, 0.55, 0.45), "14", false)


static func _p_deck_chair(b: PB) -> void:
	for s: float in [-0.28, 0.28]:
		b.bar(F, _v(s, 0.0, 0.5), _v(s, 0.95, -0.42), 0.035, 0.05, WOOD * 1.2)
		b.bar(F, _v(s * 0.88, 0.42, 0.42), _v(s * 0.88, 0.0, -0.42), 0.035, 0.05, WOOD * 1.2)
		b.bar(F, _v(s * 0.95, 0.62, -0.1), _v(s * 0.95, 0.03, -0.5), 0.03, 0.035, WOOD)
	for e: Vector3 in [_v(0, 0.95, -0.42), _v(0, 0.42, 0.42), _v(0, 0.05, 0.45), _v(0, 0.05, -0.38)]:
		b.bar(F, e - _v(0.3, 0, 0), e + _v(0.3, 0, 0), 0.035, 0.035, WOOD)
	var p := [Vector2(0.95, -0.42), Vector2(0.55, -0.2), Vector2(0.27, 0.05), Vector2(0.24, 0.24), Vector2(0.42, 0.42)]
	for k in 4:
		for q in 6:
			var x0 := -0.24 + q * 0.08
			var c := Color(0.1, 0.3, 0.6) if q % 2 == 0 else Color(0.9, 0.88, 0.8)
			b.quad2(F, _v(x0, p[k + 1].x, p[k + 1].y), _v(x0, p[k].x, p[k].y), _v(x0 + 0.08, p[k].x, p[k].y), _v(x0 + 0.08, p[k + 1].x, p[k + 1].y), c)


static func _p_parasol(b: PB) -> void:
	b.lat(F, 0, 0, 0, [0.22, 0, 0.2, 0.08, 0.05, 0.1], 10, Color(0.5, 0.5, 0.5))
	b.rod(F, _v(0, 0.05, 0), _v(0, 2.5, 0), 0.022, WHITE, 6)
	var R := 1.35
	for k in 10:
		var a := TAU * k / 10; var e := TAU * (k + 1) / 10
		var d0 := _v(cos(a), 0, -sin(a)); var d1 := _v(cos(e), 0, -sin(e))
		var cc := Color(0.85, 0.2, 0.12) if k % 2 == 0 else Color(0.92, 0.88, 0.76)
		var t := _v(0, 2.5, 0)
		var m0 := d0 * R * 0.55 + _v(0, 2.36, 0); var m1 := d1 * R * 0.55 + _v(0, 2.36, 0)
		var o0 := d0 * R + _v(0, 2.06, 0); var o1 := d1 * R + _v(0, 2.06, 0)
		b.tri2(F, m0, t, m1, cc)
		b.quad2(F, o0, m0, m1, o1, cc)
		b.quad2(F, o0 - _v(0, 0.12, 0), o0, o1, o1 - _v(0, 0.12, 0), cc * 0.9)
		b.bar(F, _v(0, 1.9, 0), m0 - _v(0, 0.02, 0), 0.008, 0.008, STEEL)
	b.ball(F, _v(0, 2.54, 0), 0.035, 6, 4, WHITE)


## Hull sections along Z. ks = [[z, half width, keel y, gunwale y], ...] from the stern to the bow.
static func _hull(b: PB, m: Material, ks: Array, c: Color, stripe: Color, inner: Color) -> void:
	var sec := []; var ins := []; var top := []
	for k: Array in ks:
		var z: float = k[0]; var w: float = k[1]; var y0: float = k[2]; var y1: float = k[3]
		var h := y1 - y0
		sec.append([_v(-w, y1 - h * 0.14, z), _v(-w * 0.94, y0 + h * 0.45, z), _v(-w * 0.62, y0 + h * 0.12, z), _v(0, y0, z), _v(w * 0.62, y0 + h * 0.12, z), _v(w * 0.94, y0 + h * 0.45, z), _v(w, y1 - h * 0.14, z)])
		top.append([[_v(-w * 1.03, y1, z), _v(-w, y1 - h * 0.14, z)], [_v(w, y1 - h * 0.14, z), _v(w * 1.03, y1, z)]])
		var i := maxf(0.0, w - 0.05)
		ins.append([_v(-i, y1, z), _v(-i * 0.9, y0 + h * 0.45, z), _v(-i * 0.55, y0 + h * 0.16 + 0.03, z), _v(i * 0.55, y0 + h * 0.16 + 0.03, z), _v(i * 0.9, y0 + h * 0.45, z), _v(i, y1, z)])
	b.loft(m, sec, c, false, true)
	for s in 2:
		var q := []
		for t: Array in top: q.append(t[s])
		b.loft(m, q, stripe, false, true)
	if inner.a > 0.0:
		b.loft(m, ins, inner, false, false)
	# stern
	var st: Array = sec[0]
	var poly: Array = [top[0][0][0]] + st + [top[0][1][1]]
	for k in range(1, poly.size() - 1):
		b.tri2(m, poly[0], poly[k], poly[k + 1], c * 0.9)
	for j in ks.size() - 1:   # gunwale cap
		for s: float in [-1.0, 1.0]:
			b.bar(m, _v(s * float(ks[j][1]), ks[j][3], ks[j][0]), _v(s * float(ks[j + 1][1]), ks[j + 1][3], ks[j + 1][0]), 0.07, 0.035, stripe)


static func _p_rowing_boat(b: PB) -> void:
	_hull(b, F, [[-1.7, 0.42, 0.08, 0.5], [-1.0, 0.6, 0.02, 0.47], [0.0, 0.67, 0.0, 0.46], [0.9, 0.55, 0.02, 0.5], [1.5, 0.28, 0.1, 0.57], [1.85, 0.02, 0.24, 0.64]], Color(0.12, 0.36, 0.42), Color(0.88, 0.86, 0.78), WOOD * 1.1)
	for e: Array in [[-1.1, 1.1], [-0.1, 1.24], [0.85, 1.05]]:
		b.bx(F, 0, 0.32, e[0], e[1], 0.035, 0.24, WOOD * 1.3)
	for s: float in [-1.0, 1.0]:
		b.bar(F, _v(s * 0.3, 0.42, -1.3), _v(s * 0.45, 0.5, 0.9), 0.04, 0.04, WOOD * 1.5)
		b.bar(F, _v(s * 0.45, 0.5, 0.9), _v(s * 0.42, 0.52, 1.35), 0.14, 0.02, WOOD * 1.5)
		b.lat(MT, s * 0.67, 0.47, 0.15, [0.02, 0, 0.02, 0.08], 5, STEEL)
	b.lat(F, 0.0, 0.1, -0.6, [0.1, 0, 0.13, 0.18, 0.12, 0.18, 0.09, 0.02], 8, RED)
	b.text(F, Transform3D(Basis(Vector3.UP, PI), _v(0, 0.36, -1.712)), "SOBER", 0.11, WHITE)


static func _p_buoy(b: PB) -> void:
	var c := Color(0.75, 0.08, 0.05)
	b.lat(MT, 0, 0, 0, [0.3, -0.5, 0.72, -0.3, 0.78, 0.0, 0.78, 0.18, 0.7, 0.28, 0.3, 0.4, 0, 0.42], 14, c, [Color(0.15, 0.18, 0.1), Color(0.2, 0.22, 0.12), c, WHITE])
	for k in 4:
		var a := TAU * (k + 0.5) / 4
		b.bar(MT, _v(cos(a) * 0.45, 0.33, sin(a) * 0.45), _v(cos(a) * 0.16, 2.3, sin(a) * 0.16), 0.05, 0.05, c)
		var e := TAU * (k + 1.5) / 4
		for f: float in [0.35, 0.7]:
			var r := lerpf(0.45, 0.16, f); var y := lerpf(0.33, 2.3, f)
			b.bar(MT, _v(cos(a) * r, y, sin(a) * r), _v(cos(e) * r, y, sin(e) * r), 0.03, 0.03, c)
		b.quad2(MT, _v(cos(a) * 0.3, 1.35, sin(a) * 0.3), _v(cos(a) * 0.2, 2.0, sin(a) * 0.2), _v(cos(e) * 0.2, 2.0, sin(e) * 0.2), _v(cos(e) * 0.3, 1.35, sin(e) * 0.3), c * (1.0 if k % 2 else 0.8))
	b.lat(MT, 0, 2.28, 0, [0, 0, 0.24, 0.0, 0.24, 0.05, 0.1, 0.07, 0.1, 0.3], 8, DARK)
	b.ball(GL, _v(0, 2.68, 0), 0.13, 8, 6, _g(1.0, 0.07, 0.04, 3.2))
	b.lat(MT, 0, 2.8, 0, [0.1, 0, 0, 0.07], 8, DARK)
	for k in 3:
		var a := TAU * k / 3
		b.lat(MT, cos(a) * 0.62, 0.3, sin(a) * 0.62, [0.03, 0, 0.03, 0.12, 0, 0.13], 5, STEEL)


static func _p_sailing_boat(b: PB) -> void:   # moored yacht, sails furled. Water line at y = 0
	var w := Color(0.88, 0.89, 0.88)
	_hull(b, F, [[-3.2, 0.72, -0.05, 0.86], [-1.8, 0.98, -0.32, 0.82], [0.0, 1.06, -0.42, 0.84], [1.6, 0.78, -0.35, 0.92], [2.7, 0.34, -0.12, 1.02], [3.3, 0.02, 0.35, 1.1]], w, Color(0.08, 0.16, 0.36), Color(0, 0, 0, 0))
	# deck
	var ds := [[-3.2, 0.7, 0.84], [-1.8, 0.96, 0.8], [0.0, 1.04, 0.82], [1.6, 0.76, 0.9], [2.7, 0.32, 1.0], [3.3, 0.02, 1.08]]
	for k in 5:
		var a: Array = ds[k]; var e: Array = ds[k + 1]
		b.quad(F, _v(-float(e[1]), e[2], e[0]), _v(-float(a[1]), a[2], a[0]), _v(a[1], a[2], a[0]), _v(e[1], e[2], e[0]), Color(0.0, 0.0, 0.0))
		var bu := b._bucket(F); var n := bu.v.size() - 4
		for q in 4:
			bu.c[n + q] = Color(0.55, 0.42, 0.28); 
			if bu.n[n + q].y < 0.0: bu.n[n + q] *= -1.0
		var i := bu.i.size() - 6
		var fl := (bu.v[n + 3] - bu.v[n]).cross(bu.v[n + 1] - bu.v[n]).y < 0.0
		if fl:
			for q: int in [i, i + 3]:
				var s := bu.i[q + 1]; bu.i[q + 1] = bu.i[q + 2]; bu.i[q + 2] = s
	# cabin with lit portholes, cockpit
	b.ext(F, Transform3D(Basis(Vector3.UP, -PI / 2), Vector3.ZERO), PackedVector2Array([Vector2(-1.1, 0.78), Vector2(1.7, 0.85), Vector2(1.2, 1.22), Vector2(-1.0, 1.32)]), 1.2, w)
	b.bx(F, 0, 1.3, -0.5, 0.7, 0.03, 0.9, Color(0.08, 0.16, 0.36))
	for s: float in [-1.0, 1.0]:
		for k in 3:
			b.box(GL, _at(s * 0.603, 1.08, -0.7 + k * 0.62), _v(0.01, 0.13, 0.36), _g(1.0, 0.72, 0.36, 1.5))
		b.bx(F, s * 0.62, 0.84, -2.2, 0.1, 0.2, 1.7, w)
	b.bx(F, 0, 0.83, -2.2, 1.16, 0.02, 1.7, DARK)
	b.lathe(MT, Transform3D(Basis(Vector3.RIGHT, PI / 2 - 0.2), _v(0, 1.3, -2.5)), [0.24, 0, 0.27, 0, 0.27, 0.025, 0.24, 0.025], 14, STEEL)
	b.bx(MT, 0, 0.84, -2.55, 0.12, 0.45, 0.1, w)
	# mast, boom with furled sail, rigging
	b.lat(MT, 0, 0.9, 0.6, [0.065, 0, 0.055, 6.4, 0, 6.45], 7, GALV)
	b.rod(MT, _v(0, 1.85, 0.55), _v(0, 1.8, -2.3), 0.04, GALV, 6, true)
	b.tube(F, [_v(0, 1.98, 0.45), _v(0, 2.0, -0.2), _v(0, 1.96, -1.2), _v(0, 1.88, -2.2)], [0.05, 0.13, 0.1, 0.05], 7, Color(0.1, 0.2, 0.42), true)
	b.tube(F, [_v(0, 1.35, 3.1), _v(0, 3.5, 2.27), _v(0, 6.6, 0.95)], [0.05, 0.06, 0.03], 6, Color(0.82, 0.82, 0.78))
	b.bar(MT, _v(-0.55, 4.6, 0.6), _v(0.55, 4.6, 0.6), 0.03, 0.03, GALV)
	for s: float in [-1.0, 1.0]:
		b.bar(MT, _v(s * 0.98, 0.85, 0.5), _v(s * 0.55, 4.6, 0.6), 0.008, 0.008, STEEL)
		b.bar(MT, _v(s * 0.55, 4.6, 0.6), _v(0, 7.2, 0.6), 0.008, 0.008, STEEL)
		for e: Array in [[-3.0, 0.72], [-1.7, 0.94], [0.0, 1.02], [1.6, 0.76], [2.6, 0.36]]:
			b.bar(MT, _v(s * float(e[1]), 0.86, e[0]), _v(s * float(e[1]), 1.45, e[0]), 0.018, 0.018, STEEL)
		b.lat(F, s * 1.1, 0.25, -0.9, [0, 0, 0.09, 0.05, 0.09, 0.35, 0, 0.42], 7, WHITE)
	b.bar(MT, _v(0, 0.86, -3.15), _v(0, 7.3, 0.6), 0.008, 0.008, STEEL)
	b.ball(GL, _v(0, 7.4, 0.6), 0.05, 6, 4, _g(1, 0.95, 0.85, 3.0))
	b.text(F, Transform3D(Basis(Vector3.UP, PI), _v(0, 0.6, -3.215)), "LAST ORDERS", 0.13, Color(0.08, 0.16, 0.36))


static func _p_rock(b: PB) -> void:
	b.boulder(Mats.m("stone"), _v(0, 0.22, 0), _v(0.56, 0.36, 0.44), 11, 0.16, 9, 6, Color(0.72, 0.7, 0.66))
	b.boulder(Mats.m("stone"), _v(0.5, 0.1, 0.22), _v(0.22, 0.16, 0.2), 12, 0.16, 7, 4, Color(0.65, 0.63, 0.6))


static func _p_rock_big(b: PB) -> void:
	b.boulder(Mats.m("stone"), _v(-0.1, 0.6, 0), _v(1.35, 1.15, 1.02), 21, 0.15, 12, 8, Color(0.72, 0.7, 0.66))
	b.boulder(Mats.m("stone"), _v(1.05, 0.3, 0.42), _v(0.62, 0.52, 0.55), 22, 0.16, 9, 6, Color(0.66, 0.64, 0.6))
	b.boulder(Mats.m("stone"), _v(-1.0, 0.2, 0.7), _v(0.42, 0.32, 0.36), 23, 0.16, 8, 5, Color(0.6, 0.58, 0.55))


static func _p_lifeguard_tower(b: PB) -> void:
	var w := WHITE
	var r := RED * 1.2
	for sx: float in [-1.0, 1.0]:
		for z: float in [-0.95, 0.65]:
			b.bar(F, _v(sx * 1.0, 0, z * 1.15), _v(sx * 0.8, 1.3, z), 0.12, 0.12, w)
		b.bar(F, _v(sx * 0.96, 0.3, -1.05), _v(sx * 0.83, 1.15, 0.62), 0.05, 0.08, w * 0.85)
	b.bar(F, _v(-0.96, 0.3, -1.05), _v(0.83, 1.15, -0.95), 0.05, 0.08, w * 0.85)
	b.bx(F, 0, 1.28, 0.05, 2.0, 0.09, 2.5, WOOD)
	# cabin
	b.quad(F, _v(-0.8, 1.37, -0.95), _v(-0.8, 2.7, -0.95), _v(-0.8, 2.85, 0.55), _v(-0.8, 1.37, 0.55), w)
	b.quad(F, _v(0.8, 1.37, 0.55), _v(0.8, 2.85, 0.55), _v(0.8, 2.7, -0.95), _v(0.8, 1.37, -0.95), w)
	b.quad(F, _v(0.8, 1.37, -0.95), _v(0.8, 2.7, -0.95), _v(-0.8, 2.7, -0.95), _v(-0.8, 1.37, -0.95), w)
	b.quad(F, _v(-0.8, 1.37, 0.55), _v(-0.8, 2.85, 0.55), _v(0.8, 2.85, 0.55), _v(0.8, 1.37, 0.55), w)
	for y: float in [1.37, 1.62]:
		b.bx(F, 0, y, -0.2, 1.63, 0.12, 1.53, r)
	b.bx(GL, -0.02, 2.0, 0.555, 1.35, 0.6, 0.02, _g(0.06, 0.09, 0.13, 0.7))
	for s: float in [-1.0, 1.0]:
		b.bx(GL, s * 0.805, 2.0, -0.2, 0.02, 0.6, 1.1, _g(0.06, 0.09, 0.13, 0.7))
		b.bx(F, s * 0.81, 2.0, -0.2, 0.03, 0.6, 0.05, w)
	b.bx(F, 0, 2.0, 0.565, 0.05, 0.6, 0.03, w)
	b.box(F, _at(0, 2.86, -0.1, 0, -0.1), _v(2.1, 0.08, 2.1), r, Vector2.ZERO, true)
	# rail, ladder
	for s: float in [-1.0, 1.0]:
		for z: float in [0.65, 1.25]:
			b.bx(F, s * 0.95, 1.37, z, 0.05, 0.85, 0.05, w)
		b.bx(F, s * 0.95, 2.17, 0.95, 0.06, 0.05, 0.66, w)
		b.bx(F, s * 0.95, 1.8, 0.95, 0.04, 0.04, 0.6, w)
		b.bar(F, _v(s * 0.28, 0, 1.95), _v(s * 0.28, 1.36, 1.3), 0.05, 0.09, w)
	for s: float in [-1.0, 1.0]:
		b.bx(F, s * 0.63, 2.17, 1.26, 0.64, 0.05, 0.05, w)
	for k in 5:
		var t := (k + 0.6) / 5.4
		b.bx(F, 0, 1.36 * t, lerpf(1.95, 1.3, t), 0.52, 0.03, 0.12, WOOD)
	b.txt(F, 0, 1.75, 0.58, "LIFEGUARD", 0.13, w)
	var ring := []; var rr := []
	for k in 13:
		ring.append(_v(-0.95 + 0.0, 1.62 + sin(TAU * k / 12) * 0.2, 0.95 + cos(TAU * k / 12) * 0.2) + _v(-0.06, 0, 0)); rr.append(0.05)
	b.tube(F, ring, rr, 6, r, false, [r, r, w, r, r, w, r, r, w, r, r, w, r])
	b.rod(F, _v(0.75, 2.8, -0.9), _v(0.75, 4.1, -0.9), 0.02, w, 5)
	b.quad2(F, _v(0.75, 3.62, -0.9), _v(0.75, 4.05, -0.9), _v(1.35, 3.98, -0.8), _v(1.35, 3.6, -0.8), r)
	b.quad2(F, _v(0.75, 3.82, -0.898), _v(0.75, 4.055, -0.898), _v(1.352, 3.985, -0.797), _v(1.352, 3.79, -0.797), Color(0.92, 0.75, 0.1))


# ------------------------------------------------------------------ park

static func _p_picnic_table(b: PB) -> void:
	var m := Mats.m("wood")
	var c := Color(0.95, 0.85, 0.75)
	for k in 5:
		b.pl(m, 0, 0.72, -0.3 + k * 0.15, 1.8, 0.04, 0.14, c * (0.86 + 0.06 * (k * 3 % 4)))
	for s: float in [-1.0, 1.0]:
		for k in 2:
			b.pl(m, 0, 0.42, s * (0.62 + k * 0.14), 1.8, 0.04, 0.13, c * (0.88 + 0.08 * k))
	for x: float in [-0.62, 0.62]:
		for s: float in [-1.0, 1.0]:
			b.bar(m, _v(x, 0, s * 0.62), _v(x, 0.72, s * 0.2), 0.045, 0.1, c * 0.75)
		b.pl(m, x + 0.045, 0.36, 0, 0.045, 0.09, 1.5, c * 0.75)
		b.pl(m, x + 0.045, 0.66, 0, 0.045, 0.07, 0.72, c * 0.75)
	b.lat(F, 0.3, 0.76, 0.1, [0.033, 0, 0.033, 0.11, 0.028, 0.115, 0, 0.11], 7, Color(0.7, 0.12, 0.1))
	b.lathe(F, Transform3D(Basis(Vector3.RIGHT, PI / 2), _v(0.1, 0.79, -0.1)), [0.0, 0, 0.033, 0.0, 0.033, 0.11, 0, 0.11], 7, Color(0.2, 0.5, 0.3))


static func _p_bandstand(b: PB) -> void:
	var g := Color(0.07, 0.24, 0.2)
	var cr := Color(0.85, 0.83, 0.75)
	var o := PI / 8
	var st := Mats.m("stone")
	var rx := func(r: float, k: float, y: float) -> Vector3: return Vector3(cos(o + TAU * k / 8) * r, y, sin(o + TAU * k / 8) * r)
	var xf := Transform3D(Basis(Vector3.UP, o), Vector3.ZERO)
	b.lathe(st, xf, [3.4, 0, 3.4, 0.1, 3.25, 0.12, 3.25, 0.5, 3.4, 0.52, 3.4, 0.6], 8, Color(0.9, 0.88, 0.84))
	b.lathe(F, xf, [3.4, 0.6, 0, 0.6], 8, WOOD * 0.75)
	for k in 3:
		b.bx(st, 0, 0, 3.75 - k * 0.28, 1.6, 0.2 * (k + 1) - 0.02, 0.32, Color(0.9, 0.88, 0.84))
	for k in 8:
		var p: Vector3 = rx.call(3.0, k, 0.6)
		var q: Vector3 = rx.call(3.0, k + 1, 0.6)
		b.lat(F, p.x, 0.6, p.z, [0.12, 0, 0.12, 0.12, 0.07, 0.18, 0.06, 0.8, 0.09, 0.85, 0.055, 0.92, 0.05, 2.25, 0.1, 2.32, 0.1, 2.42, 0.07, 2.65], 8, g, [cr, cr, g, cr, cr, g, cr, cr, cr])
		b.bar(F, p + _v(0, 2.62, 0), q + _v(0, 2.62, 0), 0.12, 0.16, cr)
		# arch brackets
		var d := (q - p).normalized()
		for e: Array in [[p, d], [q, -d]]:
			var a: Vector3 = e[0]; var v: Vector3 = e[1]
			b.tube(F, [a + _v(0, 2.0, 0), a + v * 0.22 + _v(0, 2.34, 0), a + v * 0.62 + _v(0, 2.54, 0)], [0.025, 0.025, 0.025], 4, g)
			b.tube(F, [a + v * 0.05 + _v(0, 2.5, 0), a + v * 0.2 + _v(0, 2.5, 0), a + v * 0.2 + _v(0, 2.38, 0), a + v * 0.1 + _v(0, 2.36, 0)], [0.013, 0.013, 0.013, 0.013], 3, g)
		if k != 1:   # railing, open at the steps (+Z)
			b.bar(F, p + _v(0, 0.95, 0), q + _v(0, 0.95, 0), 0.05, 0.05, cr)
			b.bar(F, p + _v(0, 0.12, 0), q + _v(0, 0.12, 0), 0.04, 0.04, g)
			for j in 11:
				var t := p.lerp(q, (j + 1) / 12.0)
				b.rod(F, t + _v(0, 0.12, 0), t + _v(0, 0.95, 0), 0.012, g, 3)
		# frieze
		for j in 9:
			var t := p.lerp(q, (j + 0.5) / 9.0)
			b.tri2(F, t + _v(0, 2.36, 0), t - d * 0.12 + _v(0, 2.54, 0), t + d * 0.12 + _v(0, 2.54, 0), cr)
		# roof: ogee in three steps
		var prof := [[3.55, 3.2], [2.3, 3.85], [1.2, 4.2], [0.5, 4.75]]
		for j in 3:
			var a: Vector3 = rx.call(prof[j][0], k, prof[j][1]); var c1: Vector3 = rx.call(prof[j + 1][0], k, prof[j + 1][1])
			var c2: Vector3 = rx.call(prof[j + 1][0], k + 1, prof[j + 1][1]); var e2: Vector3 = rx.call(prof[j][0], k + 1, prof[j][1])
			b.quad2(F, e2, c2, c1, a, g if k % 2 == 0 else g * 1.35)
			b.bar(F, a, c1, 0.05, 0.05, cr)
		b.quad2(F, rx.call(3.55, k + 1, 3.05), rx.call(3.55, k + 1, 3.22), rx.call(3.55, k, 3.22), rx.call(3.55, k, 3.05), cr)
		b.ball(GL, rx.call(2.85, k + 0.5, 3.0), 0.06, 6, 4, _g(1, 0.75, 0.4, 3.0))
	b.lathe(F, xf, [0.5, 4.75, 0.55, 4.8, 0.42, 4.95, 0.12, 5.2, 0.05, 5.5, 0.1, 5.55, 0, 5.9], 8, cr)
	b.rod(F, _v(0, 3.5, 0), _v(0, 4.6, 0), 0.02, BLACK, 4)
	b.ball(GL, _v(0, 3.4, 0), 0.17, 8, 6, _g(1, 0.8, 0.5, 3.0))
	# the underside glows a little from the lamp
	var i := PB.new()
	for k in 8:
		i.tri(F, rx.call(3.45, k, 3.19), rx.call(3.45, k + 1, 3.19), _v(0, 4.4, 0), Color(0.75, 0.72, 0.62))
	b.add_baked(i, [[_v(0, 3.2, 0), Color(1, 0.75, 0.45), 1.6]], 0.03)


static func _p_tombstone(b: PB) -> void:
	var m := Mats.m("render")
	b.bv(m, 0, 0, 0, 0.76, 0.14, 0.32, 0.03, Color(0.36, 0.38, 0.33))
	var p := PackedVector2Array([Vector2(-0.3, 0.12), Vector2(0.3, 0.12), Vector2(0.3, 0.72), Vector2(0.24, 0.74)])
	for k in 9:
		var a := PI * k / 8
		p.append(Vector2(cos(a) * 0.22, 0.76 + sin(a) * 0.2))
	p.append(Vector2(-0.24, 0.74)); p.append(Vector2(-0.3, 0.72))
	var xf := Transform3D(Basis(Vector3.BACK, 0.035) * Basis(Vector3.RIGHT, -0.05), _v(0, 0, 0))
	b.ext(m, xf, p, 0.12, Color(0.46, 0.48, 0.43))
	b.text(F, xf * _at(0, 0.7, 0.0615), "R I P", 0.09, Color(0.16, 0.17, 0.15))
	b.text(F, xf * _at(0, 0.54, 0.0615), "Here lies Dave", 0.045, Color(0.16, 0.17, 0.15))
	b.text(F, xf * _at(0, 0.45, 0.0615), "One for the road", 0.036, Color(0.16, 0.17, 0.15))
	b.text(F, xf * _at(0, 0.35, 0.0615), "1931 - 1987", 0.04, Color(0.16, 0.17, 0.15))
	b.box(F, xf * _at(-0.12, 0.2, 0.064), _v(0.3, 0.12, 0.008), Color(0.14, 0.2, 0.08))


static func _p_tombstone_cross(b: PB) -> void:
	var m := Mats.m("render")
	var c := Color(0.45, 0.47, 0.42)
	b.bv(m, 0, 0, 0, 0.72, 0.16, 0.5, 0.03, c * 0.85)
	b.bv(m, 0, 0.16, 0, 0.5, 0.18, 0.34, 0.03, c * 0.92)
	b.ext(m, Transform3D(Basis(Vector3.BACK, -0.03), Vector3.ZERO), PackedVector2Array([Vector2(-0.1, 0.34), Vector2(0.1, 0.34), Vector2(0.075, 0.95), Vector2(0.26, 0.93), Vector2(0.26, 1.13), Vector2(0.075, 1.11), Vector2(0.09, 1.42), Vector2(-0.09, 1.42), Vector2(-0.075, 1.11), Vector2(-0.26, 1.13), Vector2(-0.26, 0.93), Vector2(-0.075, 0.95)]), 0.13, c)
	var ring := []; var rr := []   # celtic ring
	for k in 17:
		ring.append(_v(0.03 + cos(TAU * k / 16) * 0.2, 1.03 + sin(TAU * k / 16) * 0.2, 0)); rr.append(0.035)
	b.tube(m, ring, rr, 5, c)
	b.txt(F, 0, 0.25, 0.172, "GONE HOME", 0.05, Color(0.16, 0.17, 0.15))


static func _p_statue(b: PB) -> void:   # a founder with one arm up, bronze
	var m := Mats.m("render")
	var z := Color(0.2, 0.33, 0.27)
	var d := Color(0.16, 0.2, 0.16)
	b.bv(m, 0, 0, 0, 1.6, 0.2, 1.6, 0.04, Color(0.8, 0.78, 0.74))
	b.bv(m, 0, 0.2, 0, 1.3, 0.2, 1.3, 0.04, Color(0.85, 0.83, 0.79))
	b.bv(m, 0, 0.4, 0, 1.0, 1.15, 1.0, 0.03, Color(0.95, 0.93, 0.89))
	b.bv(m, 0, 1.55, 0, 1.2, 0.18, 1.2, 0.05, Color(0.88, 0.86, 0.82))
	b.bx(MT, 0, 0.75, 0.5, 0.7, 0.5, 0.03, d)
	b.txt(F, 0, 1.1, 0.517, "THE FOUNDER", 0.06, Color(0.75, 0.6, 0.3))
	b.txt(F, 0, 0.96, 0.517, "He knew the way home", 0.032, Color(0.75, 0.6, 0.3))
	var y := 1.73
	b.bx(MT, 0, y, 0, 0.8, 0.06, 0.7, d)
	y += 0.05
	for s: float in [-1.0, 1.0]:   # legs, shoes
		b.tube(MT, [_v(s * 0.13, y, 0.06 * s), _v(s * 0.13, y + 0.5, 0.05 * s + 0.03), _v(s * 0.1, y + 1.0, 0)], [0.075, 0.085, 0.12], 8, z)
		b.ball(MT, _v(s * 0.13, y + 0.05, 0.06 * s + 0.07), 0.09, 7, 5, d, 0.7)
	b.lat(MT, 0, y + 0.55, -0.03, [0.32, 0, 0.27, 0.2, 0.2, 0.52, 0.24, 0.85, 0.25, 0.98, 0.14, 1.08, 0.08, 1.12, 0.08, 1.2], 12, z)   # long coat
	b.bx(MT, 0, y + 1.0, 0.2, 0.04, 0.5, 0.03, d)
	b.ball(MT, _v(0, y + 1.86, 0.02), 0.13, 10, 7, z, 1.2)
	b.bx(MT, 0, y + 1.81, 0.14, 0.035, 0.06, 0.05, z)
	b.lat(MT, 0, y + 1.93, 0, [0.2, 0, 0.21, 0.02, 0.14, 0.03, 0.125, 0.25, 0.135, 0.27, 0, 0.275], 12, d)   # top hat
	b.tube(MT, [_v(0.22, y + 1.5, 0), _v(0.42, y + 1.72, 0.12), _v(0.55, y + 2.05, 0.28)], [0.085, 0.07, 0.05], 7, z)
	b.ball(MT, _v(0.57, y + 2.1, 0.3), 0.06, 6, 4, z)
	b.tube(MT, [_v(-0.22, y + 1.5, 0), _v(-0.36, y + 1.2, 0.02), _v(-0.3, y + 0.92, 0.2)], [0.085, 0.07, 0.05], 7, z)
	b.rod(MT, _v(-0.31, y + 0.95, 0.22), _v(-0.36, y, 0.32), 0.018, d, 5)
	b.lat(F, 0.03, y + 2.2, 0.0, [0.13, 0, 0.17, 0.0, 0.17, 0.06, 0.05, 0.3, 0, 0.42], 4, Color(0.95, 0.3, 0.05), [Color(0.95, 0.3, 0.05), Color(0.95, 0.3, 0.05), Color(0.95, 0.95, 0.9), Color(0.95, 0.3, 0.05)])   # somebody put a cone on it


static func _p_log(b: PB) -> void:
	var m := Mats.m("bark")
	b.tube(m, [_v(-1.2, 0.22, 0), _v(-0.4, 0.24, 0.05), _v(0.5, 0.21, 0.02), _v(1.2, 0.2, -0.05)], [0.24, 0.225, 0.21, 0.19], 10, Color(0.85, 0.8, 0.74))
	for e: Array in [[-1.2, 0.22, 0.0, 0.24, -1.0], [1.2, 0.2, -0.05, 0.19, 1.0]]:
		var xf := Transform3D(Basis(Vector3.BACK, -PI / 2 * float(e[4])), _v(e[0], e[1], e[2]))
		b.lathe(F, xf, [float(e[3]), 0, float(e[3]) * 0.82, 0.006, float(e[3]) * 0.45, 0.006, 0, 0.006], 10, WOOD, [Color(0.2, 0.14, 0.09), Color(0.62, 0.46, 0.28), Color(0.5, 0.35, 0.2)])
	b.tube(m, [_v(0.35, 0.35, 0.05), _v(0.45, 0.55, 0.15), _v(0.5, 0.68, 0.2)], [0.08, 0.06, 0.05], 6, Color(0.8, 0.75, 0.7), true)
	for k in 7:
		b.lathe(F, Transform3D(Basis(Vector3.RIGHT, 0.5), _v(-0.9 + k * 0.22, 0.38 + 0.02 * (k % 2), 0.12)), [0, 0, 0.05 + 0.015 * (k % 3), 0.02, 0, 0.045], 6, Color(0.6, 0.42, 0.22))
	b.boulder(Mats.m("bark"), _v(-0.2, 0.43, -0.04), _v(0.4, 0.05, 0.14), 3, 0.2, 8, 4, Color(0.3, 0.42, 0.18))
