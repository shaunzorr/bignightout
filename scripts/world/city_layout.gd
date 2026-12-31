class_name CityLayout
extends RefCounted
## The map. Static data comes from world/ (baked by tools/world/bake.py). It is the same in every match.
## An instance holds the choices of one match: venue, homes, parked cars, loot, modifiers. Same seed = same choices.

const WATER_Y := 0.0
const KERB := 0.1

class RoadEdge:
	var id := 0
	var a := 0                      # node at s = 0
	var b := 0
	var cls := "street"             # main, street, lane
	var name := ""
	var bridge := false
	var dead := false               # cul-de-sac: traffic does not enter
	var half := 4.6                 # half width of the carriageway
	var pave := 3.0                 # width of the pavement on each side, 0 = none
	var lane := 2.3                 # centre of a traffic lane, from the road centre
	var trim_a := 6.0               # the junction area ends here
	var trim_b := 6.0
	var pts := PackedVector3Array() # centre line on the road surface, a -> b
	var cum := PackedFloat32Array()
	var length := 0.0

	func _seg(s: float) -> int:
		return clampi(cum.bsearch(s) - 1, 0, pts.size() - 2)

	func at(s: float) -> Vector3:
		s = clampf(s, 0.0, length)
		var k := _seg(s)
		return pts[k].lerp(pts[k + 1], (s - cum[k]) / maxf(cum[k + 1] - cum[k], 0.001))

	func dir(s: float) -> Vector3:
		## Horizontal unit direction a -> b, smoothed.
		var d := at(s + 1.5) - at(s - 1.5)
		d.y = 0.0
		return d.normalized()

	## off > 0 = left of the direction a -> b (metres from the centre).
	func point(s: float, off: float) -> Vector3:
		return at(s) + CityLayout.left_of(dir(s)) * off

	func other(n: int) -> int:
		return b if n == a else a

	func drivable() -> bool:
		return not dead


static var loaded := false
static var nodes := PackedVector3Array()
static var edges: Array[RoadEdge] = []
static var adj: Array[PackedInt32Array] = []
static var lights: Dictionary = {}        # node -> {edges: Array, axis: Array, parity: int}
static var rail_pts := PackedVector3Array()
static var rail_cum := PackedFloat32Array()
static var rail_y := 14.5                 # top of the deck
static var platform_y := 15.5             # platform and train floor
static var platform_half := 32.0
static var stations: Array[Dictionary] = []   # {name, s, pos, dir, ends:[±1 for side -1, ±1 for side +1], stairs:[foot side -1, foot side +1]}
static var bus_route: Array = []          # [edge id, forward 0/1]
static var bus_stops: Array[Dictionary] = []  # {seg, s (along the segment in travel direction), pos (pavement edge), yaw (travel), name}
static var bus_length := 0.0
static var places: Array[Dictionary] = [] # 0..2 venues, police, hospital, church: {name, pos, yaw, w, d}. Local +Z = front.
static var all_homes: Array[Dictionary] = []  # {pos (house centre, ground), yaw, number, street, address, door, dir}
static var all_parking: Array[Transform3D] = []
static var shops: Array[Dictionary] = []  # {type, pos, yaw, dir, street}. The customer stands at pos + dir.
static var all_loot := PackedVector3Array()
static var all_alleys := PackedVector3Array()
static var raw: Dictionary = {}
static var _x0 := 0.0
static var _z0 := 0.0
static var _res := 2.0
static var _nx := 0
static var _nz := 0
static var _h := PackedByteArray()
static var _dist := PackedByteArray()
static var _dres := 8.0
static var _dnx := 0
static var _dnz := 0
static var _dnames: Array = []
static var _hash: Dictionary = {}         # Vector2i cell 40 m -> PackedInt32Array edge ids

const DISTRICTS := {"sea": "The Beach", "downtown": "Downtown", "midtown": "Midtown", "docks": "The Docks", "seafront": "Seafront", "oldtown": "Old Town", "estate": "Gasworks Estate",
	"hill": "Beacon Hill", "eastbank": "Eastbank", "suburb": "Suburbia", "river": "The River", "park": "The Park", "wood": "Beacon Woods"}

var seed_value: int
var venue: int
var homes: Array[Dictionary] = []
var parking: Array[Transform3D] = []
var loot: Array[Vector3] = []
var modifiers: Array[String] = []


static func load_world() -> void:
	if loaded:
		return
	loaded = true
	raw = JSON.parse_string(FileAccess.get_file_as_string("res://world/world.json"))
	_x0 = raw.x0; _z0 = raw.z0; _res = raw.res; _nx = int(raw.nx); _nz = int(raw.nz)
	var b := FileAccess.get_file_as_bytes("res://world/height.bin")
	_h = b.slice(0, _nx * _nz * 2)
	_dist = b.slice(_nx * _nz * 2)
	_dres = raw.district_res; _dnx = int(raw.district_nx); _dnz = int(raw.district_nz); _dnames = raw.district_names
	for n: Array in raw.nodes:
		nodes.append(Vector3(n[0], n[1], n[2]))
		adj.append(PackedInt32Array())
	for d: Dictionary in raw.edges:
		var e := RoadEdge.new()
		e.id = edges.size()
		e.a = int(d.a); e.b = int(d.b); e.cls = d.cls; e.name = d.name; e.bridge = d.bridge; e.dead = d.dead
		e.half = d.half; e.pave = d.pave; e.lane = e.half * 0.47
		e.trim_a = d.trim[0]; e.trim_b = d.trim[1]
		var p: Array = d.pts
		for k in p.size() / 3:
			var v := Vector3(p[k * 3], p[k * 3 + 1], p[k * 3 + 2])
			if k > 0:
				e.length += Vector2(v.x - e.pts[-1].x, v.z - e.pts[-1].z).length()
			e.pts.append(v)
			e.cum.append(e.length)
		edges.append(e)
		adj[e.a].append(e.id)
		adj[e.b].append(e.id)
		var seen := {}
		for v in e.pts:
			var key := Vector2i(floori(v.x / 40.0), floori(v.z / 40.0))
			if not seen.has(key):
				seen[key] = true
				if not _hash.has(key):
					_hash[key] = PackedInt32Array()
				_hash[key].append(e.id)
	for l: Dictionary in raw.lights:
		var ax := {}
		for k in l.edges.size():
			ax[int(l.edges[k])] = int(l.axis[k])
		lights[int(l.node)] = {"axis": ax, "parity": int(l.parity)}
	var r: Dictionary = raw.rail
	rail_y = r.y; platform_y = rail_y + 1.0; platform_half = r.platform_half
	var c := 0.0
	for k in r.pts.size() / 2:
		var v := Vector3(r.pts[k * 2], rail_y, r.pts[k * 2 + 1])
		if k > 0:
			c += v.distance_to(rail_pts[-1])
		rail_pts.append(v)
		rail_cum.append(c)
	for t: Dictionary in r.stations:
		stations.append({"name": t.name, "s": float(t.s), "pos": Vector3(t.x, rail_y, t.z), "dir": Vector3(t.dx, 0, t.dz), "ends": [int(t.ends[0]), int(t.ends[1])],
			"stairs": [Vector3(t.stairs[0][0], t.stairs[0][2], t.stairs[0][1]), Vector3(t.stairs[1][0], t.stairs[1][2], t.stairs[1][1])]})
	for q: Array in raw.bus.route:
		bus_route.append([int(q[0]), int(q[1])])
	bus_length = raw.bus.length
	for s: Dictionary in raw.bus.stops:
		bus_stops.append({"seg": int(s.seg), "s": float(s.s), "pos": Vector3(s.x, s.y, s.z), "yaw": float(s.yaw), "name": s.name})
	for q: Dictionary in raw.places:
		places.append({"name": q.name, "pos": Vector3(q.x, q.y, q.z), "yaw": float(q.yaw), "w": float(q.w), "d": float(q.d), "street": q.street})
	for h: Array in raw.homes:
		var yaw := float(h[3])
		var pos := Vector3(h[0], h[1], h[2])
		var f := Vector3(sin(yaw), 0, cos(yaw))
		all_homes.append({"pos": pos, "yaw": yaw, "number": int(h[4]), "street": h[5], "address": "%d %s" % [int(h[4]), h[5]],
			"door": pos + Basis(Vector3.UP, yaw) * Vector3(-2.2, 0.1, 4.5), "dir": f})
	for q: Array in raw.parking:
		all_parking.append(Transform3D(Basis(Vector3.UP, q[3]), Vector3(q[0], q[1], q[2])))
	for s: Dictionary in raw.shops:
		var off := 1.2 if s.type == "kebab" else 0.0      # the counter of the food van
		shops.append({"type": s.type, "pos": Vector3(s.x + sin(s.yaw) * off, s.y, s.z + cos(s.yaw) * off), "yaw": float(s.yaw), "dir": Vector3(sin(s.yaw), 0, cos(s.yaw)), "street": s.street})
	for q: Array in raw.loot:
		all_loot.append(Vector3(q[0], q[1], q[2]))
	for q: Array in raw.alleys:
		all_alleys.append(Vector3(q[0], q[1], q[2]))


func _init(s: int) -> void:
	load_world()
	seed_value = s
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	venue = rng.randi_range(0, 2)
	var far: Array[Dictionary] = []
	for h in all_homes:
		if h.pos.x > 420.0 and h.pos.distance_to(places[venue].pos) > 650.0:
			far.append(h)
	for k in 8:
		homes.append(far.pop_at(rng.randi_range(0, far.size() - 1)))
	# Parked cars: 10 close to the venue (0..9 can belong to players), the others anywhere.
	var near := venue_door()
	var all := all_parking.duplicate()
	all.sort_custom(func(p: Transform3D, q: Transform3D) -> bool: return p.origin.distance_squared_to(near) < q.origin.distance_squared_to(near))
	var first := all.slice(0, 40)
	for k in 10:
		parking.append(first.pop_at(rng.randi_range(0, first.size() - 1)))
	var rest := all.slice(40)
	for k in 110:
		parking.append(rest.pop_at(rng.randi_range(0, rest.size() - 1)))
	for p in all_loot:
		if rng.randf() < 0.3:
			loot.append(p)
	var mods := ["train_strike", "bus_strike", "checkpoint", "rain", "crackdown", "football"]
	modifiers = [mods[rng.randi_range(0, mods.size() - 1)]]


# ---------------------------------------------------------------- queries

## Left of a horizontal direction. Traffic drives on the left.
static func left_of(d: Vector3) -> Vector3:
	return Vector3(d.z, 0, -d.x)


## Ground height (terrain, roads). Bridges are not included: use nearest_edge for them.
static func height(x: float, z: float) -> float:
	var fx := clampf((x - _x0) / _res, 0.0, _nx - 1.001)
	var fz := clampf((z - _z0) / _res, 0.0, _nz - 1.001)
	var i := int(fx)
	var j := int(fz)
	var o := (j * _nx + i) * 2
	var p := o + _nx * 2
	return lerpf(lerpf(_h.decode_half(o), _h.decode_half(o + 2), fx - i), lerpf(_h.decode_half(p), _h.decode_half(p + 2), fx - i), fz - j)


## The closest road: [edge id, s along the edge, signed offset (left of a -> b = +), distance]. Empty if none in about 100 m.
static func nearest_edge(p: Vector3) -> Array:
	var c := Vector2i(floori(p.x / 40.0), floori(p.z / 40.0))
	var best := []
	var bd := 1e9
	for ring in 4:
		for i in range(-ring, ring + 1):
			for j in range(-ring, ring + 1):
				if maxi(absi(i), absi(j)) != ring or not _hash.has(c + Vector2i(i, j)):
					continue
				for id: int in _hash[c + Vector2i(i, j)]:
					var e := edges[id]
					for k in e.pts.size() - 1:
						var a := Vector2(e.pts[k].x, e.pts[k].z)
						var b := Vector2(e.pts[k + 1].x, e.pts[k + 1].z)
						var q := Vector2(p.x, p.z)
						var t := clampf((q - a).dot(b - a) / maxf((b - a).length_squared(), 0.0001), 0.0, 1.0)
						var d := q.distance_squared_to(a.lerp(b, t))
						if d < bd:
							bd = d
							var side := signf((b - a).y * (q - a).x - (b - a).x * (q - a).y)
							best = [id, e.cum[k] + t * a.distance_to(b), side * sqrt(d), sqrt(d)]
		if not best.is_empty() and ring >= 1:
			break
	return best


static func nearest_node(p: Vector3) -> int:
	var best := 0
	var bd := 1e18
	for k in nodes.size():
		var d := Vector2(nodes[k].x - p.x, nodes[k].z - p.z).length_squared()
		if d < bd:
			bd = d; best = k
	return best


static func edge_between(a: int, b: int) -> RoadEdge:
	for id in adj[a]:
		if edges[id].other(a) == b:
			return edges[id]
	return null


## Shortest route a -> b as node ids, a excluded. A star.
static func route(a: int, b: int) -> Array[int]:
	var g := {a: 0.0}
	var prev := {}
	var open := {a: nodes[a].distance_to(nodes[b])}
	while not open.is_empty():
		var n := -1
		var f := 1e18
		for k: int in open:
			if open[k] < f:
				f = open[k]; n = k
		if n == b:
			break
		open.erase(n)
		for id in adj[n]:
			var e := edges[id]
			var m := e.other(n)
			var c: float = g[n] + e.length
			if c < g.get(m, 1e18):
				g[m] = c
				prev[m] = n
				open[m] = c + nodes[m].distance_to(nodes[b])
	var out: Array[int] = []
	var k := b
	while prev.has(k):
		out.push_front(k)
		k = prev[k]
	return out


static func has_lights(n: int) -> bool:
	return lights.has(n)


## Signal group (0 or 1) for traffic that arrives at node n on this edge.
static func light_axis(n: int, edge: int) -> int:
	return lights[n].axis.get(edge, 0)


static func district(p: Vector3) -> String:
	var i := clampi(int((p.x - _x0) / _dres), 0, _dnx - 1)
	var j := clampi(int((p.z - _z0) / _dres), 0, _dnz - 1)
	return _dnames[_dist[j * _dnx + i]]


static func district_name(p: Vector3) -> String:
	return DISTRICTS[district(p)]


static func street_name(p: Vector3) -> String:
	var n := nearest_edge(p)
	return edges[n[0]].name if not n.is_empty() else ""


# Railway. s = metres along the line.

static func rail_length() -> float:
	return rail_cum[-1]


static func rail_at(s: float) -> Vector3:
	s = clampf(s, 0.0, rail_cum[-1])
	var k := clampi(rail_cum.bsearch(s) - 1, 0, rail_pts.size() - 2)
	return rail_pts[k].lerp(rail_pts[k + 1], (s - rail_cum[k]) / maxf(rail_cum[k + 1] - rail_cum[k], 0.001))


static func rail_dir(s: float) -> Vector3:
	return (rail_at(s + 2.0) - rail_at(s - 2.0)).normalized()


# Places.

static func place_xf(k: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, places[k].yaw), places[k].pos)


static func venue_centre(v: int) -> Vector3:
	return places[v].pos


static func venue_size(v: int) -> Vector3:
	return [Vector3(40, 7, 30), Vector3(26, 4.2, 18), Vector3(20, 3.4, 16)][v]


func venue_door() -> Vector3:
	return place_xf(venue) * Vector3(0, 0, venue_size(venue).z * 0.5 + 2.0)


func venue_name() -> String:
	return places[venue].name


func spawn_point(k: int) -> Vector3:
	return place_xf(venue) * Vector3(-3.5 + (k % 4) * 2.3, 0.15, venue_size(venue).z * 0.18 + (k / 4) * 1.8)


static func police_spawn() -> Vector3:
	return place_xf(3) * Vector3(0, 0.15, places[3].d * 0.5 + 4.0)


static func hospital_spawn() -> Vector3:
	return place_xf(4) * Vector3(0, 0.15, places[4].d * 0.5 + 4.0)


## Closest dry ground on a river bank or beach for a player in the water at p.
static func shore(p: Vector3) -> Vector3:
	for r in range(2, 90, 3):
		for k in 24:
			var q := p + Vector3(cos(TAU * k / 24.0), 0, sin(TAU * k / 24.0)) * r
			if district(q) != "river" and height(q.x, q.z) > 0.7 and height(q.x, q.z) < 14.0:
				q += (q - p).normalized() * 3.0
				if district(q) != "river" and height(q.x, q.z) > 0.7:
					return Vector3(q.x, height(q.x, q.z) + 0.4, q.z)
	return nodes[nearest_node(p)] + Vector3(0, 0.4, 0)
