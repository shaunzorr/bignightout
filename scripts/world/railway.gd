class_name Railway
extends RefCounted
## Curved viaduct (brick arches, steel spans over roads and the river), track, five stations with stairs.
## Local frame of a station: x = along the line, +z = side +1, y = 0 at the top of the deck.

const HALF := 4.3               # half width of the deck
const DEPTH := 0.7
const GREEN := Color(0.07, 0.24, 0.2)
const BLUE := Color(0.06, 0.14, 0.32)
const SHOPS := ["MOT WHILE U WAIT", "DAVE'S TYRES", "ARCH ENEMY GYM", "SCRAP & CO", "CASH 4 COPPER", "NO REFUNDS LTD", "HOT TUB HIRE", "UNIT 12 (DON'T ASK)", "SAUSAGE WHOLESALE", "PIRATE DVD REPAIRS"]

static var _piers := PackedFloat32Array()


static func _side(d: Vector3) -> Vector3:          # side +1
	return Vector3(-d.z, 0, d.x)


## True if a footing at this point is clear of all roads and pavements.
static func _clear(p: Vector3, r := 1.0) -> bool:
	var n := CityLayout.nearest_edge(p)
	if n.is_empty():
		return true
	var e := CityLayout.edges[n[0]]
	return n[3] > e.half + e.pave + r


static func _pier_ok(s: float) -> bool:
	var c := CityLayout.rail_at(s)
	var d := CityLayout.rail_dir(s)
	for a: float in [-1.0, 1.0]:
		for o: float in [-4.3, -2.0, 0.0, 2.0, 4.3]:
			if not _clear(c + d * a + _side(d) * o):
				return false
	return true


static func _plan() -> PackedFloat32Array:
	if not _piers.is_empty():
		return _piers
	CityLayout.load_world()
	var len := CityLayout.rail_length()
	var s := 1.2
	_piers.append(s)
	while s < len - 26.0:
		var found := -1.0
		for k in 45:            # 17 m is the best span, then the nearest that is free
			var t := s + 17.0 + (k / 2 + 1) * (1.0 if k % 2 else -1.0) * 0.75
			if t > s + 9.0 and _pier_ok(t):
				found = t
				break
		if found < 0.0:
			found = s + 17.0
			while found < s + 70.0 and not _pier_ok(found):
				found += 0.5
		s = found
		_piers.append(s)
	_piers.append(len - 1.2)
	return _piers


## Footings on the ground (y = ground).
static func rail_piers() -> PackedVector3Array:
	var out := PackedVector3Array()
	for s in _plan():
		var c := CityLayout.rail_at(s)
		out.append(Vector3(c.x, CityLayout.height(c.x, c.z), c.z))
	return out


static func _path(s0: float, s1: float, step := 4.0) -> Landmarks.Path:
	var f := Landmarks.Path.new()
	var n := maxi(1, ceili((s1 - s0) / step))
	for k in n + 1:
		var s := lerpf(s0, s1, float(k) / n)
		f.add(CityLayout.rail_at(s), CityLayout.left_of(CityLayout.rail_dir(s)), s)
	return f


## Station that covers s, or -1.
static func _station_at(s: float, extra := 0.0) -> int:
	for k in CityLayout.stations.size():
		if absf(CityLayout.stations[k].s - s) < CityLayout.platform_half + extra:
			return k
	return -1


static func build(parent: Node3D, body: StaticBody3D) -> void:
	Landmarks.setup()
	var piers := _plan()
	var len := CityLayout.rail_length()
	var sleeper := BoxMesh.new()
	sleeper.size = Vector3(2.5, 0.12, 0.26)
	sleeper.material = Mats.m("concrete_wall")
	var tickets := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var k: Landmarks.Kit = null
	var from := 0.0
	var shop := 0
	for i in piers.size() - 1:
		if k == null:
			k = Landmarks.Kit.new(parent, body, "Viaduct%d" % i)
			from = piers[i] if i > 0 else 0.0
		_pier(k, piers[i], i)
		var kind := _span(k, piers[i], piers[i + 1], i)
		# Units in the brick arches: a ticket hall for each station, some small firms.
		if kind == 0:
			var mid := (piers[i] + piers[i + 1]) * 0.5
			var st := _station_at(mid, 6.0)
			if st >= 0 and not tickets.has(st):
				if _unit(k, piers[i], piers[i + 1], "TICKETS", Color(0.95, 0.95, 1.0), true):
					tickets[st] = true
			elif st < 0 and rng.randf() < 0.55:
				if _unit(k, piers[i], piers[i + 1], SHOPS[shop % SHOPS.size()], Landmarks.NEON[shop % 5], false):
					shop += 1
		var last := i == piers.size() - 2
		var to := len if last else piers[i + 1]
		if to - from > 55.0 or last:
			if last:
				_pier(k, piers[i + 1], i + 1)
			_deck(k, from, to, sleeper)
			k.done(150)
			k = null
	_ends(parent, body)
	for st in CityLayout.stations:
		_station(parent, body, st)


# ---------------------------------------------------------------- viaduct

static func _frame(k: Landmarks.Kit, s: float) -> Vector3:
	## +z along the line, +x to the left, origin on the deck.
	var c := CityLayout.rail_at(s)
	var d := CityLayout.rail_dir(s)
	k.at(c, atan2(d.x, d.z))
	return c


static func _low(s: float, r := HALF) -> float:
	var c := CityLayout.rail_at(s)
	var n := _side(CityLayout.rail_dir(s))
	var g := 1e9
	for o: float in [-r, 0.0, r]:
		var p := c + n * o
		g = minf(g, CityLayout.height(p.x, p.z))
	return g


static func _wet(s: float) -> bool:
	return CityLayout.district(CityLayout.rail_at(s)) == "river"


static func _brick(s: float) -> Material:
	return Mats.m("brick_yellow" if s < 640.0 else "brick_red")


static func _pier(k: Landmarks.Kit, s: float, i: int) -> void:
	var c := _frame(k, s)
	if _wet(s):
		var low := -c.y - 6.0
		k.box(Mats.m("stone"), Vector3(0, (low - 2.2) * 0.5, 0), Vector3(9.4, -2.2 - low, 2.6))
		k.vis(Mats.m("stone"), Vector3(0, -2.3, 0), Vector3(10.2, 0.5, 3.4), Color(0.85, 0.85, 0.85))
		k.box(Mats.m("stone"), Vector3(0, low + 4.0, 0), Vector3(12.5, 8.0, 4.4), Color(0.85, 0.85, 0.85))
		for q: float in [-1.0, 1.0]:
			k.vis(Mats.glow_hot, Vector3(q * 6.3, low + 8.6, 0), Vector3(0.35, 0.35, 0.35), Color(1, 0.05, 0.03))
	else:
		var g := _low(s) - c.y - 2.0
		k.box(_brick(s), Vector3(0, (g - DEPTH) * 0.5, 0), Vector3(HALF * 2, -DEPTH - g, 1.8))
		k.vis(Mats.m("stone"), Vector3(0, g + 1.4, 0), Vector3(HALF * 2 + 0.3, 2.4, 2.1), Color(0.8, 0.8, 0.78))
		for q: float in [-1.0, 1.0]:   # pilaster and cap on each face
			k.vis(_brick(s), Vector3(q * (HALF + 0.12), (g + 0.6) * 0.5, 0), Vector3(0.25, 0.6 - g, 1.5))
	k.at()


## 0 = brick arch, 1 = steel span.
static func _span(k: Landmarks.Kit, s0: float, s1: float, i: int) -> int:
	var steel := s1 - s0 > 22.5
	var s := s0
	while s <= s1 and not steel:
		for o: float in [-HALF, 0.0, HALF]:
			steel = steel or not _clear(CityLayout.rail_at(s) + _side(CityLayout.rail_dir(s)) * o, 0.0)
		steel = steel or _wet(s)
		s += 2.0
	if steel:
		_steel(k, s0, s1)
		return 1
	var a := s0 + 0.9
	var e := s1 - 0.9
	var hw := (e - a) * 0.5
	var crown := -1.35
	var g := maxf(_low(s0), maxf(_low((s0 + s1) * 0.5), _low(s1))) - CityLayout.rail_y
	var rise := minf(hw * 0.95, crown - (g + 1.6))
	var spring := crown - rise
	var n := 12
	var f := Landmarks.Path.new()
	var ys := PackedFloat32Array()
	for j in n + 1:
		var u := -cos(PI * j / n)
		var t := (a + e) * 0.5 + u * hw
		f.add(CityLayout.rail_at(t), CityLayout.left_of(CityLayout.rail_dir(t)), t)
		ys.append(spring + rise * sqrt(maxf(1.0 - u * u, 0.0)))
	var mat := _brick(s0)
	for j in n:
		for q: float in [-1.0, 1.0]:
			var x := q * HALF
			var p := [f.at(j, Vector2(x, ys[j])), f.at(j, Vector2(x, -DEPTH)), f.at(j + 1, Vector2(x, -DEPTH)), f.at(j + 1, Vector2(x, ys[j + 1]))]
			var uv := [Vector2(f.s[j], ys[j]), Vector2(f.s[j], -DEPTH), Vector2(f.s[j + 1], -DEPTH), Vector2(f.s[j + 1], ys[j + 1])]
			if q > 0:
				k.raw(mat, [p[3], p[2], p[1], p[0]], [uv[3], uv[2], uv[1], uv[0]])
			else:
				k.raw(mat, p, uv)
			# Ring of dark bricks around the arch.
			var o := q * 0.06
			var r0 := f.at(j, Vector2(x + o, ys[j]))
			var r1 := f.at(j + 1, Vector2(x + o, ys[j + 1]))
			var u0 := _ring(f, ys, j)
			var u1 := _ring(f, ys, j + 1)
			if q > 0:
				k.quad(Mats.m("brick_dark"), r1, r1 + u1, r0 + u0, r0)
			else:
				k.quad(Mats.m("brick_dark"), r0, r0 + u0, r1 + u1, r1)
		k.quad(Mats.m("brick_dark"), f.at(j, Vector2(HALF, ys[j])), f.at(j + 1, Vector2(HALF, ys[j + 1])), f.at(j + 1, Vector2(-HALF, ys[j + 1])), f.at(j, Vector2(-HALF, ys[j])), Color(0.8, 0.8, 0.8), true)
	# Lamp under the crown.
	var mid := (a + e) * 0.5
	_frame(k, mid)
	k.vis(Mats.metal, Vector3(0, crown - 0.15, 0), Vector3(0.5, 0.3, 0.5), Color(0.1, 0.1, 0.1))
	k.vis(Mats.glow_hot, Vector3(0, crown - 0.33, 0), Vector3(0.4, 0.08, 0.4), Landmarks.WARM)
	if i % 2 == 0:
		k.omni(Vector3(0, crown - 0.9, 0), Landmarks.WARM, 2.6, 12.0, 75.0)
	k.at()
	return 0


## Outward direction of the arch at joint j, 0.5 m long.
static func _ring(f: Landmarks.Path, ys: PackedFloat32Array, j: int) -> Vector3:
	var a := maxi(j - 1, 0)
	var e := mini(j + 1, ys.size() - 1)
	var up := (f.at(e, Vector2(0, ys[e])) - f.at(a, Vector2(0, ys[a]))).normalized().cross(f.l[j]) * 0.5
	return up if up.y > 0.0 else -up


static func _steel(k: Landmarks.Kit, s0: float, s1: float) -> void:
	var f := _path(s0, s1, 3.0)
	for q: float in [-1.0, 1.0]:
		var x := q * (HALF + 0.12)
		var i0 := x - 0.1
		var i1 := x + 0.1
		k.sweep(Mats.metal, f, [Vector2(i1, 1.05), Vector2(i1, -1.9)], GREEN)
		k.sweep(Mats.metal, f, [Vector2(i0, -1.9), Vector2(i0, 1.05)], GREEN)
		for y: float in [1.05, -1.9]:
			k.sweep(Mats.metal, f, [Vector2(x - 0.3, y - 0.1), Vector2(x - 0.3, y + 0.1), ], GREEN * 1.3)
			k.sweep(Mats.metal, f, [Vector2(x + 0.3, y + 0.1), Vector2(x + 0.3, y - 0.1), Vector2(x - 0.3, y - 0.1)], GREEN * 1.3)
			k.sweep(Mats.metal, f, [Vector2(x - 0.3, y + 0.1), Vector2(x + 0.3, y + 0.1)], GREEN * 1.3)
		for i in f.p.size():
			k.beam(Mats.metal, f.at(i, Vector2(x + q * 0.16, -1.8)), f.at(i, Vector2(x + q * 0.16, 0.95)), 0.12, 0.16, GREEN * 1.2)
	for i in f.p.size():
		k.beam(Mats.metal, f.at(i, Vector2(-HALF, -1.25)), f.at(i, Vector2(HALF, -1.25)), 0.3, 1.0, GREEN * 0.8)
	var n := maxi(1, roundi((s1 - s0) / 14.0))
	for j in n:   # lamps below, one or two for each road
		var s := lerpf(s0, s1, (j + 0.5) / n)
		_frame(k, s)
		k.vis(Mats.glow_hot, Vector3(0, -1.82, 0), Vector3(1.6, 0.08, 0.3), Landmarks.WARM)
		k.omni(Vector3(0, -2.3, 0), Landmarks.WARM, 2.4, 13.0, 80.0)
	k.at()


static func _deck(k: Landmarks.Kit, s0: float, s1: float, sleeper: Mesh) -> void:
	var f := _path(s0, s1)
	var con := Mats.m("concrete_wall")
	k.sweep(Mats.m("gravel"), f, [Vector2(-HALF, 0), Vector2(HALF, 0)], Color(0.62, 0.58, 0.55), true)
	k.sweep(con, f, [Vector2(HALF, 0), Vector2(HALF, -DEPTH), Vector2(-HALF, -DEPTH), Vector2(-HALF, 0)], Color.WHITE, true)
	for t: float in [-1.95, 1.95]:
		for g: float in [-0.75, 0.75]:
			var c := t + g
			k.sweep(Mats.metal, f, [Vector2(c - 0.045, 0.08), Vector2(c - 0.035, 0.24), Vector2(c + 0.035, 0.24), Vector2(c + 0.045, 0.08)], Color(0.5, 0.47, 0.44), false, k.d)
	# Sleepers.
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sleeper
	var n := int((s1 - s0) / 0.72)
	mm.instance_count = n * 2
	for j in n:
		var s := s0 + (j + 0.5) * (s1 - s0) / n
		var c := CityLayout.rail_at(s)
		var d := CityLayout.rail_dir(s)
		var l := CityLayout.left_of(d)
		for q in 2:
			mm.set_instance_transform(j * 2 + q, Transform3D(Basis(l, Vector3.UP, -d), c + l * (1.95 if q else -1.95) + Vector3(0, 0.04, 0)))
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	mi.visibility_range_end = 190.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	k.root.add_child(mi)
	# Parapets: brick with a stone cap. Not at the platforms.
	for i in f.p.size() - 1:
		var mid := (f.s[i] + f.s[i + 1]) * 0.5
		if _station_at(mid) >= 0 and _station_at(f.s[i], 0.5) >= 0 and _station_at(f.s[i + 1], 0.5) >= 0:
			continue
		var over := _steel_at(mid)
		for q: float in [-1.0, 1.0]:
			var a := f.at(i, Vector2(q * 4.12, 0.5))
			var e := f.at(i + 1, Vector2(q * 4.12, 0.5))
			var st := _station_at(mid)
			if st >= 0:       # cut the segment at the platform end
				var s := CityLayout.stations[st]
				var edge := float(s.s) + CityLayout.platform_half * signf(mid - float(s.s))
				var u := clampf((edge - f.s[i]) / (f.s[i + 1] - f.s[i]), 0.0, 1.0)
				if mid > s.s: a = a.lerp(e, u)
				else: e = a.lerp(e, u)
			if a.distance_to(e) < 0.2:
				continue
			if not over:
				k.beam(_brick(mid), a, e, 0.36, 1.0)
				k.beam(Mats.m("concrete_wall"), a + Vector3(0, 0.56, 0), e + Vector3(0, 0.56, 0), 0.52, 0.14, Color(0.85, 0.85, 0.82))
			k.shape((a + e) * 0.5 + Vector3(0, 0.1, 0), Vector3(0.36, 1.3, a.distance_to(e) + 0.1), Basis.looking_at((e - a).normalized()))


static func _steel_at(s: float) -> bool:
	var p := _plan()
	var i := clampi(p.bsearch(s) - 1, 0, p.size() - 2)
	if not _kinds.has(i):
		var steel := p[i + 1] - p[i] > 22.5
		var t := p[i]
		while t <= p[i + 1] and not steel:
			for o: float in [-HALF, 0.0, HALF]:
				steel = steel or not _clear(CityLayout.rail_at(t) + _side(CityLayout.rail_dir(t)) * o, 0.0)
			steel = steel or _wet(t)
			t += 2.0
		_kinds[i] = steel
	return _kinds[i]

static var _kinds := {}


## A unit inside an arch. Front to the side that is closest to a road.
static func _unit(k: Landmarks.Kit, s0: float, s1: float, title: String, col: Color, ticket: bool) -> bool:
	var w := s1 - s0 - 3.0
	if w < 7.0:
		return false
	var mid := (s0 + s1) * 0.5
	var c := CityLayout.rail_at(mid)
	var d := CityLayout.rail_dir(mid)
	var n := _side(d)
	var hi := -1e9
	var lo := 1e9
	for a: float in [-w * 0.5, 0.0, w * 0.5]:
		for o: float in [-4.5, 0.0, 4.5]:
			var p := c + d * a + n * o
			var h := CityLayout.height(p.x, p.z)
			hi = maxf(hi, h); lo = minf(lo, h)
	if hi - lo > 0.7:
		return false
	var q := 1.0 if CityLayout.nearest_edge(c + n * 9.0)[3] < CityLayout.nearest_edge(c - n * 9.0)[3] else -1.0
	var z := n * q
	k.at(Vector3(c.x, hi + 0.06, c.z), atan2(z.x, z.z))
	var h := 3.9
	k.box(Mats.m("render") if ticket else Mats.m("brick_dark"), Vector3(0, h * 0.5 - 0.6, 0), Vector3(w, h + 1.2, 7.4), Color(0.9, 0.88, 0.82) if ticket else Color.WHITE)
	k.vis(Mats.m("roof_flat"), Vector3(0, h + 0.05, 0), Vector3(w + 0.2, 0.2, 7.7))
	k.vis(Mats.flat, Vector3(0, 3.35, 3.78), Vector3(w * 0.94, 0.75, 0.14), BLUE if ticket else Color(0.05, 0.05, 0.06))
	k.text(title, Vector3(0, 3.35, 3.87), minf(0.6, w * 1.3 / title.length()), col, 2.0, 150)
	k.omni(Vector3(0, 3.0, 5.0), col.lerp(Landmarks.WARM, 0.5), 1.8, 8, 70)
	if ticket:
		for x: float in [-1.0, 1.0]:
			k.window(Vector3(x * w * 0.3, 1.55, 3.7), w * 0.26, 2.0, Color(0.9, 0.95, 1.0) * 0.7, BLUE, 2, 1)
		k.quad(Mats.glow, Vector3(-0.95, 0.05, 3.73), Vector3(-0.95, 2.4, 3.73), Vector3(0.95, 2.4, 3.73), Vector3(0.95, 0.05, 3.73), Color(0.9, 0.95, 1.0) * 0.6)
		for x: float in [-0.95, 0.0, 0.95]:
			k.deco(Mats.metal, Vector3(x, 1.2, 3.77), Vector3(0.08, 2.4, 0.08), BLUE)
		k.text("CLOSED. USE THE MACHINE.\\nMACHINE: ALSO CLOSED.".c_unescape(), Vector3(0, 1.5, 3.8), 0.13, Color(0.1, 0.1, 0.1), 1.0, 25)
	else:
		k.vis(Mats.m("corrugated"), Vector3(-w * 0.12, 1.45, 3.74), Vector3(w * 0.55, 2.9, 0.1), col.lerp(Color(0.5, 0.5, 0.5), 0.6))
		k.vis(Mats.m("wood"), Vector3(w * 0.34, 1.05, 3.74), Vector3(1.0, 2.1, 0.08), Color(0.3, 0.3, 0.35))
	k.at()
	return true


static func _ends(parent: Node3D, body: StaticBody3D) -> void:
	var k := Landmarks.Kit.new(parent, body, "RailEnds")
	for e in 2:
		var s := 0.0 if e == 0 else CityLayout.rail_length()
		var c := CityLayout.rail_at(s)
		var d := CityLayout.rail_dir(s) * (1.0 if e == 0 else -1.0)      # towards the line
		k.at(c, atan2(d.x, d.z))
		var g := CityLayout.height(c.x, c.z) - c.y - 2.0
		k.box(_brick(s), Vector3(0, (1.4 + g) * 0.5, 0.2), Vector3(9.2, 1.4 - g, 1.0))
		k.vis(Mats.m("concrete_wall"), Vector3(0, 1.45, 0.2), Vector3(9.6, 0.2, 1.3))
		for t: float in [-1.95, 1.95]:
			k.box(Mats.metal, Vector3(t, 0.95, 2.2), Vector3(2.5, 0.45, 0.4), Color(0.7, 0.06, 0.04))
			for x: float in [-0.85, 0.85]:
				k.beam(Mats.metal, Vector3(t + x, 0.9, 2.1), Vector3(t + x, 0.05, 0.8), 0.18, 0.18, Color(0.15, 0.15, 0.15))
				k.vis(Mats.metal, Vector3(t + x, 0.5, 2.2), Vector3(0.2, 0.9, 0.2), Color(0.15, 0.15, 0.15))
				k.beam(Mats.metal, Vector3(t + x, 0.95, 2.4), Vector3(t + x, 0.95, 2.85), 0.36, 0.36, Color(0.4, 0.4, 0.4))
			k.vis(Mats.glow_hot, Vector3(t, 1.35, 2.2), Vector3(0.28, 0.28, 0.2), Color(1, 0.05, 0.03))
		k.omni(Vector3(0, 1.8, 3.2), Color(1, 0.15, 0.1), 1.5, 7, 90)
	k.at()
	k.done(200)


# ---------------------------------------------------------------- stations

static func _station(parent: Node3D, body: StaticBody3D, st: Dictionary) -> void:
	var d: Vector3 = st.dir
	var k := Landmarks.Kit.new(parent, body, "Station " + st.name, Transform3D(Basis(Vector3.UP, atan2(-d.z, d.x)), st.pos))
	var h := CityLayout.platform_half
	var y := CityLayout.platform_y - CityLayout.rail_y
	var pv := Mats.m("paving")
	var con := Mats.m("concrete_wall")
	for s: float in [-1.0, 1.0]:
		var en := float(st.ends[0 if s < 0 else 1])
		# Platform: slab, brick face to the track, edge beam that hangs over the viaduct.
		k.vis(con, Vector3(0, y - 0.11, s * 6.0), Vector3(h * 2, 0.2, 5.2))
		k.floor(pv, -h, minf(s * 3.4, s * 8.6), h, maxf(s * 3.4, s * 8.6), y)
		k.vis(Mats.m("concrete_wall"), Vector3(0, y + 0.005, s * 3.72), Vector3(h * 2, 0.03, 0.64), Color(0.95, 0.95, 0.9))
		k.vis(Mats.flat, Vector3(0, y + 0.012, s * 4.35), Vector3(h * 2, 0.03, 0.16), Color(0.8, 0.6, 0.08))
		k.vis(Mats.m("brick_dark"), Vector3(0, y * 0.5 - 0.1, s * 3.75), Vector3(h * 2, y - 0.2, 0.5))
		k.vis(con, Vector3(0, y - 0.45, s * 6.4), Vector3(h * 2 - 0.1, 0.5, 4.3))
		k.vis(Mats.metal, Vector3(0, y - 0.7, s * 8.35), Vector3(h * 2, 1.1, 0.35), GREEN)
		k.shape(Vector3(0, y - 0.5, s * 6.0), Vector3(h * 2, 1.0, 5.2))
		# Brackets from the deck, columns where the ground is free.
		for i in 9:
			var x := -h + 1.0 + i * (h * 2 - 2.0) / 8.0
			k.beam(Mats.metal, Vector3(x, -0.9, s * 4.4), Vector3(x, 0.2, s * 8.2), 0.2, 0.3, GREEN)
			k.vis(Mats.metal, Vector3(x, 0.1, s * 6.3), Vector3(0.2, 0.4, 4.2), GREEN)
			var w := k.xf * Vector3(x, 0, s * 8.0)
			if i % 2 == 0 and _clear(w, 0.8):
				var g := CityLayout.height(w.x, w.z) - k.xf.origin.y - 0.6
				k.lathe(Mats.metal, Vector3(x, g, s * 8.0), [Vector2(0.45, 0), Vector2(0.45, 1.0), Vector2(0.24, 1.3), Vector2(0.2, -g - 0.7), Vector2(0.4, -g)], GREEN, 10)
				k.pillar(Vector3(x, g, s * 8.0), 0.25, -g)
		# Fences.
		k.fence(Vector3(-h, y, s * 8.5), Vector3(h, y, s * 8.5), 1.5, BLUE * 1.6, 1.6, 3)
		for x: float in [-h, h]:
			k.fence(Vector3(x, y, s * 3.55), Vector3(x, y, s * (6.1 if x * en > 0.0 else 8.5)), 1.5, BLUE * 1.6, 1.2, 3)
			k.vis(Mats.flat, Vector3(x, y + 0.9, s * 4.3), Vector3(0.06, 0.6, 1.2), Color(0.85, 0.7, 0.05))
			for q: float in [-1.0, 1.0]:
				k.at(Vector3(x + q * 0.05, y + 0.9, s * 4.3), q * PI * 0.5)
				k.text("DO NOT CROSS\nTHE LINE", Vector3.ZERO, 0.16, Color(0.05, 0.05, 0.05), 1.0, 25)
			k.at()
		_canopy(k, s, h * 0.66, y, st.name)
		# Lamps at both ends, name boards, benches, bins, machine.
		for x: float in [-h + 3.0, h - 3.0, -h + 8.5, h - 8.5]:
			if absf(x) > h * 0.68:
				k.lamp(Vector3(x, y, s * 8.0), 3.8, Color(1, 0.86, 0.66), absf(x) > h - 4.0, BLUE)
		for x: float in [-h * 0.8, h * 0.8]:
			_name_board(k, Vector3(x, y + 1.75, s * 8.42), PI if s > 0 else 0.0, st.name, 3.4)
			for q: float in [-1.5, 1.5]:
				k.vis(Mats.metal, Vector3(x + q, y + 1.1, s * 8.46), Vector3(0.09, 2.2, 0.09), BLUE)
		for x: float in [-13.0, -4.0, 9.0]:
			k.bench(Vector3(x, y, s * 7.6), PI if s > 0 else 0.0, 2.2, Color(0.35, 0.45, 0.7))
		k.lathe(Mats.metal, Vector3(4.5, y, s * 7.8), [Vector2(0.27, 0), Vector2(0.3, 0.9), Vector2(0.22, 1.0), Vector2(0, 1.0)], Color(0.1, 0.12, 0.14), 10, k.d)
		k.pillar(Vector3(4.5, y, s * 7.8), 0.3, 1.0)
		k.box(Mats.flat, Vector3(-8.5, y + 0.95, s * 7.8), Vector3(1.1, 1.9, 0.8), Color(0.65, 0.06, 0.06))
		k.vis(Mats.glow, Vector3(-8.6, y + 1.15, s * 7.38), Vector3(0.75, 1.2, 0.04), Color(0.85, 0.95, 1.0) * 0.7)
		_stairs(k, st, s, en, h, y)
	k.done(170)


static func _name_board(k: Landmarks.Kit, p: Vector3, yaw: float, title: String, w: float) -> void:
	var keep := k.m
	k.at(p, yaw)
	k.vis(Mats.flat, Vector3.ZERO, Vector3(w, 0.8, 0.08), Color(0.9, 0.9, 0.9))
	k.vis(Mats.flat, Vector3(0, 0, 0.02), Vector3(w - 0.1, 0.7, 0.07), BLUE)
	k.text(title, Vector3(0, 0.0, 0.07), minf(0.42, w * 1.35 / title.length()), Color.WHITE, 1.2, 120)
	k.m = keep


static func _canopy(k: Landmarks.Kit, s: float, hw: float, y: float, title: String) -> void:
	var top := y + 3.55
	var roof := Mats.m("corrugated")
	var z0 := s * 4.3
	var z1 := s * 8.75
	# Pitched to the back, timber valance with points on the edges.
	var a := Vector3(-hw, top + 0.55, z0)
	var b := Vector3(hw, top + 0.55, z0)
	var c := Vector3(hw, top, z1)
	var e := Vector3(-hw, top, z1)
	for g in 2:
		var o := Vector3(0, -0.1 * g, 0)
		if (s > 0) == (g == 0):
			k.quad(roof if g == 0 else Mats.m("wood"), e + o, a + o, b + o, c + o, Color(0.45, 0.55, 0.55) if g == 0 else Color(0.8, 0.8, 0.72))
		else:
			k.quad(roof if g == 0 else Mats.m("wood"), c + o, b + o, a + o, e + o, Color(0.45, 0.55, 0.55) if g == 0 else Color(0.8, 0.8, 0.72))
	k.shape((a + c) * 0.5, Vector3(hw * 2, 0.3, 4.6))
	var n := int(hw * 2 / 0.42)
	for q: Array in [[z0, top + 0.6], [z1, top + 0.05]]:
		for i in n:
			var x0 := -hw + i * hw * 2 / n
			var x1 := -hw + (i + 1) * hw * 2 / n
			var col := Color(0.88, 0.86, 0.78) if i % 2 else BLUE * 1.5
			var v0 := Vector3(x0, q[1] - 0.55, q[0]); var v1 := Vector3(x1, q[1] - 0.55, q[0])
			var u0 := Vector3(x0, q[1], q[0]); var u1 := Vector3(x1, q[1], q[0])
			var tip := Vector3((x0 + x1) * 0.5, q[1] - 0.75, q[0])
			k.quad(Mats.flat, v0, u0, u1, v1, col, false, k.d)
			k.quad(Mats.flat, v1, u1, u0, v0, col, false, k.d)
			k.tri(Mats.flat, v0, v1, tip, col)
			k.tri(Mats.flat, v1, v0, tip, col)
	for i in 6:
		var x := -hw + 1.2 + i * (hw * 2 - 2.4) / 5.0
		var p := Vector3(x, y, s * 7.0)
		k.lathe(Mats.metal, p, [Vector2(0.24, 0), Vector2(0.24, 0.5), Vector2(0.12, 0.7), Vector2(0.1, 3.0), Vector2(0.2, 3.15)], BLUE * 1.4, 8)
		k.pillar(p, 0.16, 3.5)
		k.beam(Mats.metal, p + Vector3(0, 2.5, 0), Vector3(x, top + 0.35, s * 4.8), 0.1, 0.12, BLUE * 1.4)
		k.beam(Mats.metal, p + Vector3(0, 2.7, 0), Vector3(x, top - 0.1, s * 8.5), 0.1, 0.12, BLUE * 1.4)
		k.vis(Mats.metal, Vector3(x, top + 0.12, s * 6.5), Vector3(0.12, 0.2, 4.3), BLUE * 1.4)
		if i < 5:
			var lx := x + (hw * 2 - 2.4) / 10.0
			k.vis(Mats.glow_hot, Vector3(lx, top - 0.05, s * 5.8), Vector3(2.4, 0.07, 0.22), Color(1, 0.96, 0.88))
			k.vis(Mats.metal, Vector3(lx, top + 0.05, s * 5.8), Vector3(2.6, 0.12, 0.32), Color(0.2, 0.2, 0.2))
			if i % 2 == 0:
				k.omni(Vector3(lx, top - 0.4, s * 5.8), Color(1, 0.94, 0.84), 2.4, 13, 110)
	# Hanging signs across the platform: name, clock, departures.
	for x: float in [-hw * 0.5, hw * 0.5]:
		for q: float in [-1.0, 1.0]:
			_name_board(k, Vector3(x + q * 0.05, top - 0.75, s * 5.9), q * PI * 0.5, title, 2.6)
		for q: float in [-1.0, 1.0]:
			k.deco(Mats.metal, Vector3(x, top - 0.15, s * 5.9 + q), Vector3(0.04, 0.6, 0.04), Color(0.1, 0.1, 0.1))
	for q: float in [-1.0, 1.0]:   # clock with two faces, across the platform
		k.at(Vector3(q * 0.09, top - 0.85, s * 5.6), q * PI * 0.5)
		Landmarks._disc(k, Mats.flat, Vector3.ZERO, 0.47, Color(0.05, 0.05, 0.06), 18)
		Landmarks._disc(k, Mats.glow, Vector3(0, 0, 0.02), 0.41, Color(1, 0.96, 0.86) * 0.8, 18)
		k.beam(Mats.flat, Vector3(0, 0, 0.04), Vector3(0.2, -0.05, 0.04), 0.05, 0.01, Color(0.02, 0.02, 0.02), false, k.d)
		k.beam(Mats.flat, Vector3(0, 0, 0.045), Vector3(-0.1, 0.33, 0.045), 0.035, 0.01, Color(0.02, 0.02, 0.02), false, k.d)
		k.at(Vector3(hw * 0.25 + q * 0.09, top - 0.8, s * 5.8), q * PI * 0.5)
		k.vis(Mats.flat, Vector3(0, 0, -0.05), Vector3(2.2, 0.75, 0.1), Color(0.03, 0.03, 0.03))
		k.text("NEXT TRAIN: PROBABLY\nMIND THE GAP. AND THE SICK.", Vector3(0, 0, 0.02), 0.17, Color(1, 0.6, 0.1), 2.0, 50)
	k.at()
	k.vis(Mats.metal, Vector3(0, top - 0.25, s * 5.6), Vector3(0.05, 0.5, 0.05), Color(0.1, 0.1, 0.1))
	k.vis(Mats.metal, Vector3(hw * 0.25, top - 0.25, s * 5.8), Vector3(0.05, 0.5, 0.05), Color(0.1, 0.1, 0.1))
	# Glass wind screens with posters at the back.
	for x: float in [-hw * 0.72, hw * 0.12, hw * 0.72]:
		k.at(Vector3(x, y, s * 8.3), PI if s > 0 else 0.0)
		k.vis(Mats.metal, Vector3(0, 1.3, 0), Vector3(2.4, 1.7, 0.08), Color(0.1, 0.12, 0.14))
		var hue := k.rng.randf()
		k.vis(Mats.glow, Vector3(0, 1.3, 0.05), Vector3(2.2, 1.5, 0.02), Color.from_hsv(hue, 0.55, 0.55))
		k.text(["CHEAP FLIGHTS TO\nANYWHERE ELSE", "SEE IT. SAY IT.\nREGRET IT.", "GRIMSCAR ON SEA\nIT'S FINE", "LOST PROPERTY?\nIT'S OURS NOW", "BIG DAVE'S KEBABS\nMEAT* *PROBABLY"][k.rng.randi() % 5], Vector3(0, 1.3, 0.07), 0.24, Color(1, 1, 1), 1.6, 45)
	k.at()


static func _stairs(k: Landmarks.Kit, st: Dictionary, s: float, en: float, h: float, y: float) -> void:
	var z := s * 7.35
	var run := 17.0
	var gnd := func(r: float) -> float:
		var w := k.xf * Vector3(en * (h + r), 0, z)
		return CityLayout.height(w.x, w.z) - k.xf.origin.y
	while run < 26.0 and atan2(y - gnd.call(run + 0.6), run) > deg_to_rad(38.0):
		run += 1.0
	var g: float = gnd.call(run + 0.6) + 0.03
	var a := Vector3(en * h, y, z)
	var e := Vector3(en * (h + run), g, z)
	var n := ceili((y - g) / 0.175)
	var w := 2.35
	var tread := Mats.m("concrete_wall")
	for i in n:
		var u := (i + 0.5) / n
		var top := lerpf(y, g, float(i + 1) / n) + (y - g) / n * 0.5
		k.vis(tread, Vector3(en * (h + run * u), top - 0.14, z), Vector3(run / n + 0.04, 0.28, w), Color(0.95, 0.95, 0.92))
		k.deco(Mats.flat, Vector3(en * (h + run * float(i + 1) / n - 0.03), top + 0.004, z), Vector3(0.07, 0.012, w), Color(0.8, 0.65, 0.1))
	# Collision: one ramp, a little longer than the steps, so that both ends are flush.
	var v := (e - a).normalized()
	var bas := Basis.looking_at(v)
	var a1 := a - Vector3(en * 0.1, 0, 0)
	var e1 := e + v * 0.9
	k.shape((a + e1) * 0.5 - bas.y * 0.2, Vector3(w, 0.4, a.distance_to(e1)), bas)
	k.floor(Mats.m("paving"), minf(e.x, e.x + en * 2.0), z - 1.3, maxf(e.x, e.x + en * 2.0), z + 1.3, g + 0.0)
	for q: float in [-1.0, 1.0]:
		var o := Vector3(0, 0, q * (w * 0.5 + 0.08))
		k.beam(Mats.metal, a1 + o - Vector3(0, 0.25, 0), e + o - Vector3(0, 0.25, 0), 0.14, 0.6, GREEN)
		k.fence(a + o, e + o, 1.15, BLUE * 1.6, 1.4, 3, true)
	# Trestles below, only on free ground.
	for u: float in [0.28, 0.6]:
		var p := a.lerp(e, u)
		var ok := true
		for q: float in [-1.0, 1.0]:
			ok = ok and _clear(k.xf * (p + Vector3(0, 0, q * 1.1)), 0.3)
		if not ok:
			continue
		for q: float in [-1.0, 1.0]:
			var f := p + Vector3(0, -0.45, q * 1.1)
			var low: float = gnd.call(run * u) - 0.6
			k.beam(Mats.metal, Vector3(f.x, low, f.z), f, 0.26, 0.26, GREEN, true)
		k.beam(Mats.metal, p + Vector3(0, -0.6, -1.2), p + Vector3(0, -0.6, 1.2), 0.24, 0.3, GREEN)
	# Lamps on the way down, totem at the foot.
	for u: float in [0.3, 0.75]:
		var p := a.lerp(e, u) + Vector3(0, 0, s * 1.35)
		k.beam(Mats.metal, p - Vector3(0, 0.4, 0), p + Vector3(0, 3.1, 0), 0.09, 0.09, BLUE)
		k.vis(Mats.glow_hot, p + Vector3(0, 3.1, -s * 0.25), Vector3(0.24, 0.1, 0.6), Color(1, 0.95, 0.85))
		k.omni(p + Vector3(0, 2.9, -s * 0.4), Color(1, 0.94, 0.84), 2.0, 9, 90)
	var t := e + Vector3(en * 0.7, 0, s * 1.65)
	var tw := k.xf * t
	t.y = CityLayout.height(tw.x, tw.z) - k.xf.origin.y
	k.box(Mats.metal, t + Vector3(0, 1.7, 0), Vector3(0.18, 3.4, 0.18), Color(0.12, 0.13, 0.15))
	for q: float in [-1.0, 1.0]:
		k.at(t + Vector3(q * 0.1, 3.3, 0), q * PI * 0.5)
		k.vis(Mats.glow, Vector3(0, 0, -0.05), Vector3(1.5, 1.1, 0.08), Color(0.01, 0.04, 0.22))
		k.text("⇄ TRAINS", Vector3(0, 0.2, 0.0), 0.28, Color.WHITE, 2.4, 160)
		k.text(st.name, Vector3(0, -0.25, 0.0), 0.2, Color.WHITE, 1.8, 80)
		k.at()
