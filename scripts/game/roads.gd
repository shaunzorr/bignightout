class_name Roads
extends RefCounted
## Paths on the road graph for traffic, buses, police and walkers. No nodes here. Built on demand from CityLayout and kept.
## Travel direction: fwd = true is a -> b. "side" of a walker: +1 = left of the travel direction.

const STEP := 3.0
const BUS_DOOR_Z := -3.8        # the bus door, in bus space


class Path:
	var pts := PackedVector3Array()
	var cum := PackedFloat32Array()
	var vlim := PackedFloat32Array()    # speed limit from the curve, with the brake distance included
	var length := 0.0

	func add(p: Vector3) -> void:
		if not pts.is_empty():
			var l := pts[-1].distance_to(p)
			if l < 0.05:
				return
			length += l
		pts.append(p)
		cum.append(length)

	func finish(vmax: float, a_side: float, a_brake: float) -> Path:
		var n := pts.size()
		vlim.resize(n)
		for k in n:
			var i := maxi(k - 1, 0)
			var j := mini(k + 1, n - 1)
			var v := vmax
			if i < k and j > k:
				var d0 := pts[k] - pts[i]
				var d1 := pts[j] - pts[k]
				var turn := absf(Vector2(d0.x, d0.z).angle_to(Vector2(d1.x, d1.z)))
				v = minf(v, sqrt(a_side * 0.5 * (cum[j] - cum[i]) / maxf(turn, 0.0001)))
			vlim[k] = maxf(v, 3.5)
		for k in range(n - 2, -1, -1):
			vlim[k] = minf(vlim[k], sqrt(vlim[k + 1] * vlim[k + 1] + 2.0 * a_brake * (cum[k + 1] - cum[k])))
		return self

	## Index of the piece that holds s. k = the last known index (fast when s moves a little).
	func find(s: float, k: int) -> int:
		var n := pts.size() - 2
		k = clampi(k, 0, n)
		if absf(cum[k] - s) > 40.0:
			return clampi(cum.bsearch(s) - 1, 0, n)
		while k < n and cum[k + 1] < s:
			k += 1
		while k > 0 and cum[k] > s:
			k -= 1
		return k

	func at(s: float, k: int) -> Vector3:
		return pts[k].lerp(pts[k + 1], clampf((s - cum[k]) / (cum[k + 1] - cum[k]), 0.0, 1.0))


## A car that drives itself along a path (pure pursuit).
class Pilot:
	var path := Path.new()
	var i := 0

	func done() -> bool:
		return i >= path.pts.size() - 1

	func set_path(p: Path) -> void:
		path = p
		i = 0

	## Sets throttle and steering. Returns the wanted speed.
	func drive(c: Car, vmax: float) -> float:
		var p := c.global_position
		var v := c.linear_velocity.length()
		var look := 5.0 + v * 0.42
		var n := path.pts.size()
		while i < n - 1:
			var d := _flat(p, path.pts[i])
			if d > look and _flat(p, path.pts[i + 1]) > d:
				break
			i += 1
		return Pilot.steer(c, path.pts[i], minf(vmax, path.vlim[i]))

	static func steer(c: Car, goal: Vector3, vmax: float) -> float:
		var to := c.global_transform.affine_inverse() * goal
		var ang := atan2(-to.x, -to.z)
		var v := c.linear_velocity.length()
		c.in_steer = clampf(ang * 1.9, -1.0, 1.0)
		vmax = minf(vmax, 30.0 - minf(24.0, absf(ang) * 22.0))
		c.in_throttle = clampf((vmax - v) * 0.5, -1.0, 1.0) if vmax > 1.0 or v > 1.0 else 0.0
		return vmax

	static func _flat(p: Vector3, q: Vector3) -> float:
		return Vector2(p.x - q.x, p.z - q.z).length()


static var _lanes: Dictionary = {}
static var _turns: Dictionary = {}
static var _bridges: Array[CityLayout.RoadEdge] = []
static var _bus: Path
static var bus_marks: Array = []         # [distance along the bus path, stop name]


# ---------------------------------------------------------------- lanes

static func vmax(e: CityLayout.RoadEdge) -> float:
	return 14.0 if e.cls == "main" else (11.5 if e.cls == "street" else 8.0)


## s along the edge for t metres of travel.
static func s_of(e: CityLayout.RoadEdge, fwd: bool, t: float) -> float:
	return t if fwd else e.length - t


static func trim_at(e: CityLayout.RoadEdge, n: int) -> float:
	return e.trim_a if e.a == n else e.trim_b


## Horizontal direction of travel.
static func heading(e: CityLayout.RoadEdge, fwd: bool, t: float) -> Vector3:
	var d := e.dir(s_of(e, fwd, t))
	return d if fwd else -d


## Point t metres along the travel direction, off metres to its left.
static func along(e: CityLayout.RoadEdge, fwd: bool, t: float, off: float) -> Vector3:
	return e.point(s_of(e, fwd, t), off if fwd else -off)


## The driving lane of an edge, without the junction areas.
static func lane(id: int, fwd: bool) -> Path:
	var key := id * 2 + int(fwd)
	var p: Path = _lanes.get(key)
	if p == null:
		var e := CityLayout.edges[id]
		p = Path.new()
		var t0 := e.trim_a if fwd else e.trim_b
		var t1 := e.length - (e.trim_b if fwd else e.trim_a)
		var n := maxi(2, ceili((t1 - t0) / STEP))
		for k in n + 1:
			p.add(along(e, fwd, lerpf(t0, t1, float(k) / n), e.lane))
		p.finish(vmax(e), 2.6, 2.5)
		_lanes[key] = p
	return p


static func turn(id: int, fwd: bool, id2: int, fwd2: bool) -> Path:
	var key := (id * 2 + int(fwd)) * 4096 + id2 * 2 + int(fwd2)
	var p: Path = _turns.get(key)
	if p == null:
		p = Path.new()
		var a := lane(id, fwd)
		var b := lane(id2, fwd2)
		curve(p, a.pts[-2], a.pts[-1], b.pts[0], b.pts[1], not (CityLayout.edges[id].bridge or CityLayout.edges[id2].bridge))
		p.finish(9.0, 2.6, 2.5)
		_turns[key] = p
	return p


## Smooth curve p0 -> p1. It arrives from `before` and leaves to `after`.
static func curve(out: Path, before: Vector3, p0: Vector3, p1: Vector3, after: Vector3, ground: bool) -> void:
	var d0 := Vector3(p0.x - before.x, 0, p0.z - before.z).normalized()
	var d1 := Vector3(after.x - p1.x, 0, after.z - p1.z).normalized()
	var l := p0.distance_to(p1)
	var ang := clampf(d0.angle_to(d1), 0.05, 2.6)
	var h := l * 0.6667 * tan(ang * 0.25) / sin(ang * 0.5)
	var n := maxi(4, ceili(l / 1.6))
	for k in n + 1:
		var t := float(k) / n
		var q := p0.bezier_interpolate(p0 + d0 * h, p1 - d1 * h, p1, t)
		q.y = lerpf(p0.y, p1.y, t)
		if ground:
			q.y = lerpf(q.y, CityLayout.height(q.x, q.z), minf(1.0, 4.0 * minf(t, 1.0 - t)))
		out.add(q)


## Random next edge for traffic. No U-turn, no dead ends, no very sharp turns if there is a choice.
static func next_edge(id: int, fwd: bool) -> int:
	var e := CityLayout.edges[id]
	var n := e.b if fwd else e.a
	var d := heading(e, fwd, e.length - 1.0)
	var good: Array[int] = []
	var any: Array[int] = []
	for m in CityLayout.adj[n]:
		var f := CityLayout.edges[m]
		if m == id or not f.drivable():
			continue
		any.append(m)
		if heading(f, f.a == n, 6.0).dot(d) > -0.55:
			good.append(m)
	if good.is_empty():
		good = any
	return good[randi() % good.size()] if not good.is_empty() else -1


# ---------------------------------------------------------------- surface

## Height of the bridge under p, or -1000. A bridge counts only if p is not below it.
static func bridge_y(p: Vector3) -> float:
	if _bridges.is_empty():
		for e in CityLayout.edges:
			if e.bridge:
				_bridges.append(e)
	for e in _bridges:
		var a := e.pts[0]
		var d := e.pts[-1] - a
		var l := Vector2(d.x, d.z).length()
		var u := Vector2(d.x, d.z) / l
		var q := Vector2(p.x - a.x, p.z - a.z)
		var s := q.dot(u)
		if s < 0.0 or s > l or absf(q.cross(u)) > e.half + e.pave:
			continue
		var y := e.at(s).y + (CityLayout.KERB if absf(q.cross(u)) > e.half else 0.0)
		if p.y > y - 2.5:
			return y
	return -1000.0


## Height of the ground or bridge under p. Not valid in the river: CityLayout.height() does not know the river bed.
static func surface(p: Vector3) -> float:
	var y := bridge_y(p)
	return y if y > -999.0 else CityLayout.height(p.x, p.z)


## The river is here or some metres away (the district map has 8 m cells).
static func near_river(p: Vector3) -> bool:
	return CityLayout.district(p) == "river" or CityLayout.district(p + Vector3(7, 0, 0)) == "river" or CityLayout.district(p - Vector3(7, 0, 0)) == "river" \
		or CityLayout.district(p + Vector3(0, 0, 7)) == "river" or CityLayout.district(p - Vector3(0, 0, 7)) == "river"


static func on_surface(p: Vector3, up := 0.15) -> Vector3:
	return Vector3(p.x, surface(p) + up, p.z)


## True if p is far below the ground: something fell through the world.
static func lost(p: Vector3) -> bool:
	return p.y < CityLayout.height(p.x, p.z) - 3.0 and not near_river(p)


## The closest place in a driving lane, for a car that is lost.
static func back_on_road(p: Vector3) -> Transform3D:
	var n := CityLayout.nearest_edge(p)
	var e := CityLayout.edges[n[0]] if not n.is_empty() else CityLayout.edges[CityLayout.adj[CityLayout.nearest_node(p)][0]]
	var s := clampf(n[1] if not n.is_empty() else 0.0, e.trim_a, e.length - e.trim_b)
	var xf := car_xf(e, true, s, e.lane)
	xf.origin.y += 0.3
	return xf


## The closest pavement, for a person that is lost.
static func back_on_pavement(p: Vector3) -> Vector3:
	var n := CityLayout.nearest_edge(p)
	if n.is_empty():
		return CityLayout.nodes[CityLayout.nearest_node(p)] + Vector3(0, 0.4, 0)
	var e := CityLayout.edges[n[0]]
	return pave_point(e, true, clampf(n[1], e.trim_a, e.length - e.trim_b), 1.0 if n[2] >= 0.0 else -1.0) + Vector3(0, 0.4, 0)


static func in_water(p: Vector3) -> bool:
	return p.y < CityLayout.WATER_Y - 0.8


## True on a station platform.
static func on_platform(p: Vector3) -> bool:
	if absf(p.y - CityLayout.platform_y) > 1.5:
		return false
	for t in CityLayout.stations:
		var d: Vector3 = p - t.pos
		if Vector2(d.x, d.z).length() < CityLayout.platform_half + 2.0 and absf(d.dot(CityLayout.left_of(t.dir))) < 9.0:
			return true
	return false


## A transform for a car on the road, with the slope.
static func car_xf(e: CityLayout.RoadEdge, fwd: bool, t: float, off: float) -> Transform3D:
	var p := along(e, fwd, t, off)
	var d := along(e, fwd, t + 1.5, off) - along(e, fwd, t - 1.5, off)
	return Transform3D(Basis.looking_at(d.normalized()), p)


# ---------------------------------------------------------------- walkers

static func pave_off(e: CityLayout.RoadEdge) -> float:
	return e.half + (e.pave * 0.62 if e.pave > 0.0 else 1.0)


static func pave_point(e: CityLayout.RoadEdge, fwd: bool, t: float, side: float) -> Vector3:
	return along(e, fwd, t, side * pave_off(e))


## Edges at the end of (id, fwd) in the order that a walker on `side` meets them round the corner. Only edges with a pavement.
static func corners(id: int, fwd: bool, side: float) -> Array[int]:
	var e := CityLayout.edges[id]
	var n := e.b if fwd else e.a
	var back := -heading(e, fwd, e.length - 3.0)
	var l := CityLayout.left_of(back)
	var keys: Array = []
	for m in CityLayout.adj[n]:
		var f := CityLayout.edges[m]
		if m == id or f.pave <= 0.0:
			continue
		var d := heading(f, f.a == n, 6.0)
		var a := atan2(d.dot(l), d.dot(back))
		keys.append([fposmod(-a * side, TAU), m])
	keys.sort()
	var out: Array[int] = []
	for k: Array in keys:
		out.append(k[1])
	return out


# ---------------------------------------------------------------- bus

static func bus() -> Path:
	if _bus:
		return _bus
	_bus = Path.new()
	bus_marks.clear()
	var stops := {}
	for st in CityLayout.bus_stops:
		stops[st.seg] = st
	var legs: Array[Path] = []
	var marks := []
	for i in CityLayout.bus_route.size():
		var e := CityLayout.edges[CityLayout.bus_route[i][0]]
		var fwd: bool = CityLayout.bus_route[i][1] == 1
		var leg := Path.new()
		var t0 := e.trim_a if fwd else e.trim_b
		var t1 := e.length - (e.trim_b if fwd else e.trim_a)
		var stop := -999.0
		if stops.has(i):
			stop = float(stops[i].s) + BUS_DOOR_Z
			marks.append([i, stop - t0, stops[i].name])
		var n := maxi(2, ceili((t1 - t0) / 2.0))
		for k in n + 1:
			var t := lerpf(t0, t1, float(k) / n)
			# Pull in: the door side is close to the kerb.
			var w := 1.0 - smoothstep(6.0, 20.0, absf(t - stop))
			leg.add(along(e, fwd, t, lerpf(e.lane, e.half - 1.42, w)))
		legs.append(leg)
	var base := PackedFloat32Array()
	for i in legs.size():
		var leg := legs[i]
		var nx := legs[(i + 1) % legs.size()]
		base.append(_bus.length)
		for p in leg.pts:
			_bus.add(p)
		var e0 := CityLayout.edges[CityLayout.bus_route[i][0]]
		var e1 := CityLayout.edges[CityLayout.bus_route[(i + 1) % legs.size()][0]]
		curve(_bus, leg.pts[-2], leg.pts[-1], nx.pts[0], nx.pts[1], not (e0.bridge or e1.bridge))
	_bus.finish(13.5, 1.7, 1.6)
	# Distances from the real points: the kerb side of a curve is shorter than the centre line.
	for m: Array in marks:
		var e := CityLayout.edges[CityLayout.bus_route[m[0]][0]]
		var fwd: bool = CityLayout.bus_route[m[0]][1] == 1
		var q := along(e, fwd, m[1] + (e.trim_a if fwd else e.trim_b), e.half - 1.42)
		var s := base[m[0]]
		var best := s
		var bd := 1e9
		while s < base[m[0]] + legs[m[0]].length:
			var d := _bus.at(s, _bus.find(s, 0)).distance_squared_to(q)
			if d < bd:
				bd = d; best = s
			s += 0.25
		bus_marks.append([best, m[2]])
	return _bus


# ---------------------------------------------------------------- rail

## Point on a track at rail height. side +1 = right of the line direction.
static func track(s: float, side: float) -> Vector3:
	return CityLayout.rail_at(s) - CityLayout.left_of(CityLayout.rail_dir(s)) * side * 1.95


# ---------------------------------------------------------------- routes

## Road path from p to q for a car, a little left of the road centre.
static func route(p: Vector3, q: Vector3, top := 27.0) -> Path:
	var out := Path.new()
	var n1 := CityLayout.nearest_edge(p)
	var n2 := CityLayout.nearest_edge(q)
	if n1.is_empty() or n2.is_empty():
		out.add(p)
		out.add(q)
		return out.finish(top, 5.0, 5.0)
	var e1 := CityLayout.edges[n1[0]]
	var e2 := CityLayout.edges[n2[0]]
	var s1: float = n1[1]
	var s2: float = n2[1]
	if e1 == e2:
		_run(out, e1, s1, s2)
	else:
		# The best pair of ends.
		var best: Array[int] = []
		var cost := 1e18
		for a: int in [e1.a, e1.b]:
			for b: int in [e2.a, e2.b]:
				var c: float = (s1 if a == e1.a else e1.length - s1) + (s2 if b == e2.a else e2.length - s2) + CityLayout.nodes[a].distance_to(CityLayout.nodes[b]) * 1.25
				if c < cost:
					cost = c; best = [a, b]
		var nodes := CityLayout.route(best[0], best[1])
		nodes.push_front(best[0])
		if nodes.size() > 1 and CityLayout.edge_between(nodes[0], nodes[1]) == e1:
			nodes.pop_front()
		if nodes.size() > 1 and CityLayout.edge_between(nodes[-2], nodes[-1]) == e2:
			nodes.pop_back()
		_run(out, e1, s1, e1.trim_a * 0.7 if nodes[0] == e1.a else e1.length - e1.trim_b * 0.7)
		for k in nodes.size() - 1:
			var e := CityLayout.edge_between(nodes[k], nodes[k + 1])
			var from := e.trim_a * 0.7
			var to := e.length - e.trim_b * 0.7
			_run(out, e, from if e.a == nodes[k] else to, to if e.a == nodes[k] else from)
		_run(out, e2, e2.trim_a * 0.7 if nodes[-1] == e2.a else e2.length - e2.trim_b * 0.7, s2)
	if out.pts.size() < 2:
		out.add(q)
	if out.pts.size() < 2:
		out.add(q + Vector3(0.2, 0, 0))
	return out.finish(top, 5.0, 5.0)


static func _run(out: Path, e: CityLayout.RoadEdge, s0: float, s1: float) -> void:
	var n := maxi(1, ceili(absf(s1 - s0) / 4.0))
	var off := e.lane * 0.6 * (1.0 if s1 >= s0 else -1.0)
	for k in n + 1:
		out.add(e.point(lerpf(s0, s1, float(k) / n), off))
