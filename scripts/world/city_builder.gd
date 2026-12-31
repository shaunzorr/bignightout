class_name CityBuilder
extends Node3D
## Puts the baked city (world/geo.bin, world/world.json) in the scene: meshes, collision, props, signals, signs, landmarks.

const NEON: Array[Color] = [Color(1, 0.12, 0.45), Color(0.1, 0.8, 1), Color(1, 0.55, 0.1), Color(0.35, 1, 0.35), Color(0.7, 0.25, 1)]
const TILE := 120.0
const NEAR_RANGE := 110.0

var layout: CityLayout
var lamps: Array[Vector3] = []          # light source positions
var lamp_colors: Array[Color] = []
var body: StaticBody3D                  # landmarks, venues, railway
var _bodies: Dictionary = {}            # tile -> RID
var _shapes: Array = []                 # keeps the shape resources alive


func build(l: CityLayout) -> void:
	layout = l
	Mats.setup()
	body = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	_load_geometry()
	_props()
	_signals()
	_signs()
	_sea()
	for n: String in ["railway", "venues", "landmarks"]:
		var path := "res://scripts/world/%s.gd" % n
		if ResourceLoader.exists(path):
			load(path).call("build", self, body)
	add_child(body)
	var space := get_world_3d().space
	for t: Vector2i in _bodies:
		PhysicsServer3D.body_set_space(_bodies[t], space)


func _exit_tree() -> void:
	for t: Vector2i in _bodies:
		PhysicsServer3D.free_rid(_bodies[t])
	_bodies.clear()


## Static body of a tile. It joins the space at the end, because each new shape rebuilds a live body.
func _tile_body(t: Vector2i) -> RID:
	if not _bodies.has(t):
		var b := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(b, 1)
		PhysicsServer3D.body_set_collision_mask(b, 0)
		PhysicsServer3D.body_attach_object_instance_id(b, get_instance_id())
		_bodies[t] = b
	return _bodies[t]


func _load_geometry() -> void:
	var f := FileAccess.open("res://world/geo.bin", FileAccess.READ)
	var n := f.get_32()
	var head: Dictionary = JSON.parse_string(f.get_buffer(n).get_string_from_utf8())
	var raw := f.get_buffer(f.get_length() - f.get_position()).decompress(int(head.raw), FileAccess.COMPRESSION_DEFLATE)
	var o := 0
	var meshes := {}
	var faces := {}
	for s: Array in head.surfaces:
		var nv := int(s[3])
		var ni := int(s[4])
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		var v := raw.slice(o, o + nv * 12).to_vector3_array(); o += nv * 12
		a[Mesh.ARRAY_VERTEX] = v
		a[Mesh.ARRAY_NORMAL] = raw.slice(o, o + nv * 12).to_vector3_array(); o += nv * 12
		a[Mesh.ARRAY_TEX_UV] = raw.slice(o, o + nv * 8).to_vector2_array(); o += nv * 8
		a[Mesh.ARRAY_TEX_UV2] = raw.slice(o, o + nv * 8).to_vector2_array(); o += nv * 8
		a[Mesh.ARRAY_COLOR] = raw.slice(o, o + nv * 16).to_color_array(); o += nv * 16
		var idx := raw.slice(o, o + ni * 4).to_int32_array(); o += ni * 4
		a[Mesh.ARRAY_INDEX] = idx
		var mat: String = s[2]
		if mat == "occluder":
			var oc := ArrayOccluder3D.new()
			oc.set_arrays(v, idx)
			var oi := OccluderInstance3D.new()
			oi.occluder = oc
			add_child(oi)
			continue
		var kind := 2 if mat == "pool" else int(s[6])
		var key := Vector3i(int(s[0]), int(s[1]), kind)
		if not meshes.has(key):
			meshes[key] = ArrayMesh.new()
		var m: ArrayMesh = meshes[key]
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		m.surface_set_material(m.get_surface_count() - 1, _mat(mat))
		if int(s[5]) == 1:
			var t := Vector2i(key.x, key.y)
			if not faces.has(t):
				faces[t] = PackedVector3Array()
			var fa := PackedVector3Array()
			fa.resize(ni)
			for k in ni:
				fa[k] = v[idx[k]]
			faces[t].append_array(fa)
	for key: Vector3i in meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = meshes[key]
		if key.z == 1:
			mi.visibility_range_end = NEAR_RANGE + 60.0
		if key.z == 2:
			mi.visibility_range_end = 650.0
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if key.z == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	for t: Vector2i in faces:
		var sh := ConcavePolygonShape3D.new()
		sh.set_faces(faces[t])
		_shapes.append(sh)
		PhysicsServer3D.body_add_shape(_tile_body(t), sh.get_rid())


static func _mat(n: String) -> Material:
	match n:
		"flat": return Mats.flat
		"glow": return Mats.glow
		"glow_hot": return Mats.glow_hot
		"pool": return Mats.pool
		"metal": return Mats.metal
		"glass": return Mats.glass
	return Mats.m(n)


func _props() -> void:
	if not ResourceLoader.exists("res://scripts/world/props.gd"):
		return
	var lib: GDScript = load("res://scripts/world/props.gd")
	var known: PackedStringArray = lib.names()
	for n: String in CityLayout.raw.props:
		if not n in known:
			push_warning("No prop: " + n)
			continue
		var d: Array = CityLayout.raw.props[n]
		var mesh: Mesh = lib.mesh(n)
		var shapes: Array = lib.shapes(n)
		var light: Dictionary = lib.light(n)
		var tiles := {}
		for k in range(0, d.size(), 5):
			var s: float = d[k + 4]
			var xf := Transform3D(Basis(Vector3.UP, d[k + 3]).scaled(Vector3(s, s, s)), Vector3(d[k], d[k + 1], d[k + 2]))
			var t := Vector2i(floori(xf.origin.x / TILE), floori(xf.origin.z / TILE))
			if not tiles.has(t):
				tiles[t] = []
			tiles[t].append(xf)
			if not light.is_empty():
				lamps.append(xf * (light.offset as Vector3))
				lamp_colors.append(light.color)
			var plain := Transform3D(Basis(Vector3.UP, d[k + 3]), xf.origin)
			for sh: Array in shapes:
				var sx: Transform3D = sh[1]
				sx.origin *= s
				PhysicsServer3D.body_add_shape(_tile_body(t), (sh[0] as Shape3D).get_rid(), plain * sx)
		for sh: Array in shapes:
			_shapes.append(sh[0])
		for t: Vector2i in tiles:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = tiles[t].size()
			var c := Vector3.ZERO
			for xf: Transform3D in tiles[t]:
				c += xf.origin
			c /= tiles[t].size()
			for q in mm.instance_count:
				var xf: Transform3D = tiles[t][q]
				xf.origin -= c
				mm.set_instance_transform(q, xf)
			var mi := MultiMeshInstance3D.new()
			mi.multimesh = mm
			mi.position = c
			mi.visibility_range_end = lib.view_range(n) + 60.0
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if lib.casts_shadow(n) else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(mi)


func _signals() -> void:
	var m := MeshBin.new()
	for n: int in CityLayout.lights:
		var l: Dictionary = CityLayout.lights[n]
		for id: int in l.axis:
			var e := CityLayout.edges[id]
			# Pole on the left pavement, at the stop line of traffic that arrives.
			var arrive := e.b == n
			var s := e.length - e.trim_b - 0.5 if arrive else e.trim_a + 0.5
			var travel := e.dir(s) * (1.0 if arrive else -1.0)
			var left := CityLayout.left_of(travel)
			var pos := e.at(s) + left * (e.half + 0.45) + Vector3(0, CityLayout.KERB, 0)
			var bas := Basis(-left, Vector3.UP, -travel)
			m.box(Mats.metal, Transform3D(bas, pos + Vector3(0, 1.6, 0)), Vector3(0.12, 3.2, 0.12), Color(0.1, 0.1, 0.1))
			m.box(Mats.flat, Transform3D(bas, pos + Vector3(0, 3.1, 0)), Vector3(0.34, 1.0, 0.3), Color(0.02, 0.02, 0.02), Vector2.ZERO, true)
			m.box(Mats.flat, Transform3D(bas, pos + Vector3(0, 3.1, 0) - travel * 0.02), Vector3(0.52, 1.2, 0.03), Color(0.03, 0.03, 0.03))
			for c in 3:
				m.box(Mats.signals[l.axis[id]][l.parity][c], Transform3D(bas, pos + Vector3(0, 2.8 + c * 0.3, 0) - travel * 0.16), Vector3(0.2, 0.2, 0.05))
	m.instance(self, 0.0, false)


func _signs() -> void:
	var m := MeshBin.new()
	for s: Array in CityLayout.raw.signs:
		var col := Color(s[6][0], s[6][1], s[6][2])
		var t := Label3D.new()
		var text: String = s[0]
		var size: float = s[5]
		var vertical := int(s[7]) == 1
		t.text = "\n".join(text.replace(" ", "").split("")) if vertical else text
		t.font_size = 96
		t.pixel_size = size / 96.0
		t.line_spacing = -34.0
		t.outline_size = 0
		t.modulate = Color(col.r * 3.0, col.g * 3.0, col.b * 3.0)
		t.position = Vector3(s[1], s[2], s[3])
		t.rotation.y = s[4]
		t.double_sided = vertical
		t.visibility_range_end = 130.0 if vertical else 450.0
		add_child(t)
		var bas := Basis(Vector3.UP, s[4])
		if vertical:
			var h := text.replace(" ", "").length() * size * 0.99 + 0.4
			m.box(Mats.flat, Transform3D(bas, t.position), Vector3(size * 1.15, h, 0.12), Color(0.03, 0.03, 0.04), Vector2.ZERO, true)
			for q: float in [-1.0, 1.0]:
				m.box(Mats.glow_hot, Transform3D(bas, t.position + bas.x * q * size * 0.6), Vector3(0.05, h, 0.16), col * 0.7)
			t.position += bas.z * 0.07
			t.double_sided = false
			var t2: Label3D = t.duplicate()
			t2.position = Vector3(s[1], s[2], s[3]) - bas.z * 0.07
			t2.rotation.y += PI
			add_child(t2)
		else:
			var w := text.length() * size * 0.62
			m.box(Mats.metal, Transform3D(bas, t.position - Vector3(0, size * 0.55, 0) - bas.z * 0.05), Vector3(w, 0.07, 0.07), Color(0.2, 0.2, 0.2))
			m.box(Mats.glow_hot, Transform3D(bas, t.position - Vector3(0, size * 0.62, 0)), Vector3(w, 0.05, 0.05), col * 0.6)
	m.instance(self, 420.0, false)


func _sea() -> void:
	var m := MeshBin.new()
	for i in range(-6, 6):
		for j in range(-6, 6):
			m.floor_rect(Mats.water, i * 600.0, j * 600.0, (i + 1) * 600.0, (j + 1) * 600.0, CityLayout.WATER_Y, Color(0, 0, 0))
	m.instance(self, 0.0, false)
	var s := BoxShape3D.new()
	s.size = Vector3(7000, 4, 7000)
	var c := CollisionShape3D.new()
	c.shape = s
	c.position.y = -11.0
	body.add_child(c)
