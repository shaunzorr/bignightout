extends Node3D
## Collision-only city for game tests (user arg --stub-city). Terrain, bridge decks, rail deck, platforms, stairs.

var lamps: Array[Vector3] = []
var lamp_colors: Array[Color] = []


func build(_layout: CityLayout) -> void:
	Mats.setup()
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	add_child(body)
	# Terrain: 2 m samples. HeightMapShape3D has 1 m cells, so the shape is scaled by 2.
	var nx := 1201
	var nz := 921
	var h := PackedFloat32Array()
	h.resize(nx * nz)
	for j in nz:
		for i in nx:
			var p := Vector3(-1200.0 + i * 2.0, 0, -920.0 + j * 2.0)
			h[j * nx + i] = CityLayout.height(p.x, p.z) * 0.5
			if CityLayout.district(p) == "river" and CityLayout.district(p + Vector3(9, 0, 0)) == "river" and CityLayout.district(p - Vector3(9, 0, 0)) == "river":
				h[j * nx + i] = -4.5      # height() does not have the river bed
	var hs := HeightMapShape3D.new()
	hs.map_width = nx
	hs.map_depth = nz
	hs.map_data = h
	var c := CollisionShape3D.new()
	c.shape = hs
	c.scale = Vector3(2, 2, 2)
	body.add_child(c)
	var tri := PackedVector3Array()
	for e in CityLayout.edges:
		if e.bridge:
			for k in e.pts.size() - 1:
				var w := e.half + e.pave
				_strip(tri, e.point(e.cum[k], w), e.point(e.cum[k], -w), e.point(e.cum[k + 1], w), e.point(e.cum[k + 1], -w))
	# Rail deck.
	var s := 0.0
	while s < CityLayout.rail_length() - 1.0:
		_across(tri, s, s + 5.0, -3.5, 3.5, CityLayout.rail_y, CityLayout.rail_y)
		s += 5.0
	for t in CityLayout.stations:
		for q in 2:
			var sd := -1.0 if q == 0 else 1.0
			var a := -CityLayout.platform_half
			while a < CityLayout.platform_half - 0.1:
				_across(tri, t.s + a, t.s + a + 4.0, minf(sd * 3.5, sd * 8.5), maxf(sd * 3.5, sd * 8.5), CityLayout.platform_y, CityLayout.platform_y)
				a += 4.0
			# Stairs as a ramp, straight in the station direction.
			var en: float = t.ends[q]
			var out: Vector3 = -CityLayout.left_of(t.dir) * sd
			var foot: Vector3 = t.stairs[q]
			var top: Vector3 = t.pos + t.dir * en * CityLayout.platform_half + out * 7.35
			top.y = CityLayout.platform_y
			var o := out * 1.2
			_strip(tri, top + o, top - o, foot + o, foot - o)
	var ts := ConcavePolygonShape3D.new()
	ts.backface_collision = true
	ts.set_faces(tri)
	c = CollisionShape3D.new()
	c.shape = ts
	body.add_child(c)
	for k in 40:
		lamps.append(CityLayout.nodes[k] + Vector3(0, 6, 0))
		lamp_colors.append(Color(1, 0.68, 0.36))


func _across(tri: PackedVector3Array, s0: float, s1: float, x0: float, x1: float, y0: float, y1: float) -> void:
	var a := CityLayout.rail_at(s0)
	var b := CityLayout.rail_at(s1)
	var ra := -CityLayout.left_of(CityLayout.rail_dir(s0))
	var rb := -CityLayout.left_of(CityLayout.rail_dir(s1))
	a.y = y0; b.y = y1
	_strip(tri, a + ra * x0, a + ra * x1, b + rb * x0, b + rb * x1)


func _strip(tri: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	tri.append_array(PackedVector3Array([a, b, c, b, d, c]))
