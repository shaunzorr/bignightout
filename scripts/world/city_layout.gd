class_name CityLayout
extends RefCounted
## Pure data for the map. Same seed = same map on every peer. No nodes here.

const XS: Array[float] = [-560, -450, -340, -240, -140, -40, 60, 160, 260, 400, 530, 660, 790, 920, 1050, 1180]
const ZS: Array[float] = [-640, -520, -400, -290, -180, -70, 40, 150, 270, 400, 530, 660]
const ROAD_HALF := 5.0
const EDGE := 9.0              # road centre to building line
const LANE := 2.4
const KERB := 0.08
const RIVER_COL := 8
const RIVER_X0 := 290.0
const RIVER_X1 := 370.0
const WATER_Y := -2.6
const BRIDGE_ROWS: Array[int] = [2, 6, 9]
const RAIL_ROW := 6
const DECK_Y := 7.5
const PLATFORM_Y := 8.5
const TRACK := 1.95
const PLATFORM_HALF := 32.0
const STATIONS := [["West End", -520.0], ["Central", -102.0], ["Riverside", 198.0], ["Eastbank", 455.0], ["Suburbia Park", 970.0]]
# Clockwise bus loop, node (column, row).
const BUS_ROUTE: Array[Vector2i] = [Vector2i(2, 9), Vector2i(13, 9), Vector2i(13, 2), Vector2i(5, 2), Vector2i(5, 5), Vector2i(2, 5)]

const CLUB_CELL := Vector2i(4, 4)
const BAR_CELL := Vector2i(6, 3)
const PARTY_CELL := Vector2i(1, 9)
const POLICE_CELL := Vector2i(3, 3)
const HOSPITAL_CELL := Vector2i(6, 8)

const STREETS_H := ["Dockers Row", "Foundry Lane", "Northbridge Road", "Tanner Street", "Market Street", "High Street", "Railway Street", "Mill Road", "Hope Street", "Southbridge Road", "Canal Street", "Ringway South"]
const SUBURB_ROADS := ["Larch Drive", "Acacia Avenue", "Northbridge Road", "Primrose Way", "Bluebell Close", "Laburnum Grove", "Railway Street", "Privet Drive End", "Magnolia Crescent", "Southbridge Road", "Hawthorn Rise", "Ringway South"]

var seed_value: int
var venue: int                 # 0 club, 1 bar, 2 house party
var homes: Array[Dictionary] = []       # {pos, dir, number, street, address}
var parking: Array[Transform3D] = []
var bus_stops: Array[Dictionary] = []   # {pos (kerb lane point), side, dir, name, seg, along}
var shops: Array[Dictionary] = []       # {type, pos, dir}
var loot: Array[Vector3] = []
var alleys: Array[Vector3] = []
var modifiers: Array[String] = []


func _init(s: int) -> void:
	seed_value = s
	var rng := RandomNumberGenerator.new()
	rng.seed = s
	venue = rng.randi_range(0, 2)
	_make_homes(rng)
	_make_parking(rng)
	_make_bus_stops()
	_make_shops()
	_make_loot(rng)
	var mods := ["train_strike", "bus_strike", "checkpoint", "rain", "crackdown", "football"]
	modifiers = [mods[rng.randi_range(0, mods.size() - 1)]]


static func node_pos(n: Vector2i) -> Vector3:
	return Vector3(XS[n.x], 0, ZS[n.y])


static func has_edge(a: Vector2i, b: Vector2i) -> bool:
	if b.x < 0 or b.y < 0 or b.x >= XS.size() or b.y >= ZS.size():
		return false
	if a.x < 0 or a.y < 0 or a.x >= XS.size() or a.y >= ZS.size():
		return false
	if a.y == b.y and mini(a.x, b.x) == RIVER_COL:
		return a.y in BRIDGE_ROWS
	return true


static func neighbours(n: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for d: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
		if has_edge(n, n + d):
			out.append(n + d)
	return out


static func nearest_node(p: Vector3) -> Vector2i:
	var bi := 0
	var bj := 0
	for i in XS.size():
		if absf(XS[i] - p.x) < absf(XS[bi] - p.x):
			bi = i
	for j in ZS.size():
		if absf(ZS[j] - p.z) < absf(ZS[bj] - p.z):
			bj = j
	return Vector2i(bi, bj)


## Breadth-first route between two nodes, start excluded.
static func route(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var prev := {a: a}
	var q: Array[Vector2i] = [a]
	var k := 0
	while k < q.size():
		var n := q[k]
		k += 1
		if n == b:
			break
		var ns := neighbours(n)
		if (n.x + n.y) % 2 == 0:
			ns.reverse()
		for m in ns:
			if not prev.has(m):
				prev[m] = n
				q.append(m)
	var out: Array[Vector2i] = []
	if not prev.has(b):
		return out
	var c := b
	while c != a:
		out.push_front(c)
		c = prev[c]
	return out


## Drive on the left. The lane centre is to the left of the direction of travel.
static func left_of(dir: Vector3) -> Vector3:
	return Vector3(dir.z, 0, -dir.x)


static func cell_type(i: int, j: int) -> String:
	var c := Vector2i(i, j)
	if i == RIVER_COL:
		return "river"
	if c == CLUB_CELL: return "club"
	if c == BAR_CELL: return "bar"
	if c == PARTY_CELL: return "party"
	if c == POLICE_CELL: return "police"
	if c == HOSPITAL_CELL: return "hospital"
	if c in [Vector2i(2, 6), Vector2i(11, 4), Vector2i(13, 7), Vector2i(7, 1), Vector2i(4, 9)]: return "park"
	if c in [Vector2i(9, 6), Vector2i(12, 5), Vector2i(10, 8)]: return "parade"
	if i >= 9: return "suburb"
	if i <= 1 and j <= 3: return "industrial"
	if i <= 2 and j >= 8: return "estate"
	var x := (XS[i] + XS[i + 1]) * 0.5
	var z := (ZS[j] + ZS[j + 1]) * 0.5
	if absf(x + 40) < 215 and absf(z + 15) < 235: return "downtown"
	return "midtown"


static func cell_rect(i: int, j: int) -> Rect2:
	return Rect2(XS[i] + EDGE, ZS[j] + EDGE, XS[i + 1] - XS[i] - EDGE * 2, ZS[j + 1] - ZS[j] - EDGE * 2)


static func district_name(p: Vector3) -> String:
	if p.x > RIVER_X0 and p.x < RIVER_X1: return "The River"
	var i := clampi(XS.bsearch(p.x) - 1, 0, XS.size() - 2)
	var j := clampi(ZS.bsearch(p.z) - 1, 0, ZS.size() - 2)
	return {"downtown": "Downtown", "midtown": "Midtown", "suburb": "Suburbia", "industrial": "The Docks", "estate": "Gasworks Estate",
		"park": "The Park", "parade": "Shopping Parade", "river": "Riverside", "club": "Downtown", "bar": "Midtown", "party": "Gasworks Estate",
		"police": "Police Station", "hospital": "Hospital"}[cell_type(i, j)]


## House lots of one suburb cell. Used by the builder and by the home list.
static func house_lots(i: int, j: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var r := cell_rect(i, j)
	var n := int(r.size.x / 15.5)
	var w := r.size.x / n
	for side in 2:
		for k in n:
			var x := r.position.x + w * (k + 0.5)
			var z := r.position.y + 11.0 if side == 0 else r.end.y - 11.0
			var dir := Vector3(0, 0, -1) if side == 0 else Vector3(0, 0, 1)
			var row := j if side == 0 else j + 1
			out.append({"centre": Vector3(x, 0, z), "dir": dir, "w": w, "row": row,
				"number": (i - 9) * 20 + k * 2 + 1 + side, "door": Vector3(x - 2.2 * dir.z, 0, z + dir.z * 4.4)})
	return out


func _make_homes(rng: RandomNumberGenerator) -> void:
	var pool: Array[Dictionary] = []
	for i in range(11, 15):
		for j in ZS.size() - 1:
			if cell_type(i, j) == "suburb":
				for l in house_lots(i, j):
					var street: String = SUBURB_ROADS[l.row]
					pool.append({"pos": l.door, "dir": l.dir, "number": l.number, "street": street, "address": "%d %s" % [l.number, street]})
	for k in 8:
		homes.append(pool.pop_at(rng.randi_range(0, pool.size() - 1)))


func _make_parking(rng: RandomNumberGenerator) -> void:
	# First: spots close to the venue, for the players' own cars.
	var near := venue_door()
	var all: Array[Transform3D] = []
	for j in ZS.size():
		if j == RAIL_ROW:
			continue
		for i in XS.size() - 1:
			if i == RIVER_COL:
				continue
			var n := int((XS[i + 1] - XS[i] - 50) / 7.0)
			for k in n:
				for s: float in [-1.0, 1.0]:
					if rng.randf() < 0.075:
						var on_bus: bool = j in [2, 5, 9]
						if on_bus:
							continue
						var pos := Vector3(XS[i] + 25 + k * 7.0, 0.1, ZS[j] + s * 5.6)
						all.append(Transform3D(Basis(Vector3.UP, -PI * 0.5 if s < 0 else PI * 0.5), pos))
	all.sort_custom(func(a: Transform3D, b: Transform3D) -> bool: return a.origin.distance_squared_to(near) < b.origin.distance_squared_to(near))
	for k in mini(10, all.size()):
		parking.append(all[k])
	var rest := all.slice(10)
	while parking.size() < 62 and not rest.is_empty():
		parking.append(rest.pop_at(rng.randi_range(0, rest.size() - 1)))


func _make_bus_stops() -> void:
	for s in BUS_ROUTE.size():
		var a := node_pos(BUS_ROUTE[s])
		var b := node_pos(BUS_ROUTE[(s + 1) % BUS_ROUTE.size()])
		var dir := (b - a).normalized()
		var length := a.distance_to(b)
		var count := maxi(1, int(length / 330.0))
		for k in count:
			var along := length * (k + 0.5) / count
			var p := a + dir * along
			# Keep clear of junctions and of the river.
			var nn := node_pos(nearest_node(p))
			if absf((p - nn).dot(dir)) < 30.0:
				along += 34.0
				p = a + dir * along
			if p.x > 262 and p.x < 398:
				along += dir.x * -90.0
				p = a + dir * along
			bus_stops.append({"seg": s, "along": along, "dir": dir, "pos": p + left_of(dir) * LANE,
				"side": p + left_of(dir) * 7.2, "name": street_name(p)})


static func street_name(p: Vector3) -> String:
	var j := nearest_node(p).y
	return SUBURB_ROADS[j] if p.x > 380 else STREETS_H[j]


func _make_shops() -> void:
	# On the pavement, beside a road. dir = direction the counter faces.
	var list := [
		["kebab", 5, 4, 30.0, 1.0], ["kebab", 2, 9, 40.0, -1.0], ["kebab", 9, 8, 60.0, 1.0],
		["offy", 3, 5, 45.0, -1.0], ["offy", 6, 4, 60.0, 1.0], ["offy", 12, 5, 50.0, 1.0], ["offy", 1, 9, 72.0, 1.0],
		["atm", 4, 5, 30.0, 1.0], ["atm", 7, 4, 45.0, 1.0], ["atm", 10, 9, 60.0, -1.0], ["atm", 2, 8, 70.0, 1.0],
		["taxi", 5, 5, 60.0, -1.0], ["taxi", 7, 2, 40.0, 1.0], ["taxi", 3, 9, 50.0, -1.0],
	]
	for e: Array in list:
		var p := Vector3(XS[e[1]] + float(e[3]), 0, ZS[e[2]] + float(e[4]) * 7.6)
		shops.append({"type": e[0], "pos": p, "dir": Vector3(0, 0, -float(e[4]))})
	for st: Array in STATIONS:
		for s: float in [-1.0, 1.0]:
			shops.append({"type": "ticket", "pos": Vector3(float(st[1]) + 10.0, 0, ZS[RAIL_ROW] + s * 8.3), "dir": Vector3(0, 0, -s)})


func _make_loot(rng: RandomNumberGenerator) -> void:
	for i in XS.size() - 1:
		for j in ZS.size() - 1:
			var t := cell_type(i, j)
			if t == "river":
				continue
			var r := cell_rect(i, j)
			if t in ["downtown", "midtown", "industrial", "estate"]:
				alleys.append(Vector3(r.get_center().x, 0, r.get_center().y))
			for k in (1 if t == "suburb" else 2):
				var side := rng.randi_range(0, 3)
				var f := rng.randf()
				var p := Vector3(lerpf(r.position.x, r.end.x, f), 0.1, r.position.y - 1.0)
				if side == 1: p.z = r.end.y + 1.0
				if side == 2: p = Vector3(r.position.x - 1.0, 0.1, lerpf(r.position.y, r.end.y, f))
				if side == 3: p = Vector3(r.end.x + 1.0, 0.1, lerpf(r.position.y, r.end.y, f))
				loot.append(p)


static func venue_centre(v: int) -> Vector3:
	var c: Vector2i = [CLUB_CELL, BAR_CELL, PARTY_CELL][v]
	var s := venue_size(v)
	var r := cell_rect(c.x, c.y)
	return Vector3(r.get_center().x, 0, r.end.y - s.z * 0.5)


static func venue_size(v: int) -> Vector3:
	return [Vector3(40, 7, 30), Vector3(26, 4.2, 18), Vector3(20, 3.4, 16)][v]


func venue_door() -> Vector3:
	return venue_centre(venue) + Vector3(0, 0, venue_size(venue).z * 0.5 + 2.0)


func venue_name() -> String:
	return ["Club Regret", "The Legless Arms", "Dave's House Party"][venue]


func spawn_point(k: int) -> Vector3:
	var c := venue_centre(venue)
	var s := venue_size(venue)
	return c + Vector3(-3.5 + (k % 4) * 2.3, 0.15, s.z * 0.18 + (k / 4) * 1.8)


static func police_spawn() -> Vector3:
	var r := cell_rect(POLICE_CELL.x, POLICE_CELL.y)
	return Vector3(r.get_center().x, 0.15, r.end.y + 2.0)


static func hospital_spawn() -> Vector3:
	var r := cell_rect(HOSPITAL_CELL.x, HOSPITAL_CELL.y)
	return Vector3(r.get_center().x, 0.15, r.end.y + 2.0)
