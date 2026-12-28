class_name VehicleMesh
extends RefCounted
## Procedural vehicle visuals. Origin on the ground at the centre, faces -Z.
## Meshes and materials are cached. One car = 1 body mesh + 4 wheels.
## Seat positions are the hip point (top centre of the cushion), in vehicle space. The driver sits on the right (UK).

const STYLES: Array[String] = ["hatch", "sedan", "taxi", "police", "van", "sport"]

## deck = side profile (z, y) of bonnet, waist and boot. glass = z of cowl, roof front, roof rear, tail.
const SPEC := {
	"hatch": {"size": Vector3(1.74, 1.50, 3.95), "axles": Vector2(-1.22, 1.28), "r": 0.31, "sill": 0.23,
		"deck": [Vector2(-1.975, 0.74), Vector2(-1.75, 0.82), Vector2(-0.95, 0.97), Vector2(0.4, 0.99), Vector2(1.975, 1.04)],
		"glass": [-0.98, -0.30, 1.38, 1.80], "bpil": [0.32], "cp": 0.30, "rake": Vector2(0.13, 0.07), "seat": Vector3(0.37, 0.46, 0.12)},
	"sedan": {"size": Vector3(1.82, 1.45, 4.65), "axles": Vector2(-1.40, 1.36), "r": 0.33, "sill": 0.23,
		"deck": [Vector2(-2.325, 0.72), Vector2(-2.05, 0.80), Vector2(-0.98, 0.95), Vector2(0.5, 0.97), Vector2(1.6, 1.01), Vector2(2.2, 1.02), Vector2(2.325, 0.99)],
		"glass": [-0.98, -0.20, 0.98, 1.66], "bpil": [0.34], "cp": 0.24, "rake": Vector2(0.13, 0.08), "seat": Vector3(0.39, 0.43, 0.15)},
	"taxi": {"size": Vector3(1.84, 1.80, 4.60), "axles": Vector2(-1.42, 1.38), "r": 0.34, "sill": 0.27,
		"deck": [Vector2(-2.30, 0.86), Vector2(-2.12, 0.95), Vector2(-1.05, 1.07), Vector2(0.5, 1.08), Vector2(2.1, 1.07), Vector2(2.30, 1.02)],
		"glass": [-1.05, -0.52, 1.62, 2.05], "bpil": [0.18, 1.12], "cp": 0.16, "rake": Vector2(0.09, 0.08), "seat": Vector3(0.39, 0.62, 0.0)},
	"police": {"size": Vector3(1.84, 1.50, 4.75), "axles": Vector2(-1.45, 1.40), "r": 0.34, "sill": 0.23,
		"deck": [Vector2(-2.375, 0.73), Vector2(-2.10, 0.82), Vector2(-1.0, 0.97), Vector2(0.5, 0.99), Vector2(2.2, 1.03), Vector2(2.375, 1.0)],
		"glass": [-1.0, -0.25, 1.72, 2.14], "bpil": [0.32, 1.18], "cp": 0.16, "rake": Vector2(0.13, 0.08), "seat": Vector3(0.39, 0.45, 0.13)},
	"van": {"size": Vector3(1.98, 2.15, 5.30), "axles": Vector2(-1.72, 1.62), "r": 0.35, "sill": 0.28,
		"deck": [Vector2(-2.65, 0.92), Vector2(-2.48, 1.02), Vector2(-1.85, 1.20), Vector2(-0.6, 1.20), Vector2(2.65, 1.20)],
		"glass": [-1.92, -1.18, 2.52, 2.60], "bpil": [-0.42], "cp": 0.12, "rake": Vector2(0.12, 0.02), "panel": true, "seat": Vector3(0.45, 0.80, -0.82)},
	"sport": {"size": Vector3(1.90, 1.25, 4.42), "axles": Vector2(-1.33, 1.30), "r": 0.34, "sill": 0.18,
		"deck": [Vector2(-2.21, 0.56), Vector2(-1.95, 0.66), Vector2(-1.33, 0.78), Vector2(-0.70, 0.84), Vector2(0.6, 0.86), Vector2(1.35, 0.93), Vector2(1.95, 0.93), Vector2(2.21, 0.90)],
		"glass": [-0.74, 0.10, 0.72, 1.70], "bpil": [], "cp": 0.62, "rake": Vector2(0.20, 0.06), "seat": Vector3(0.40, 0.30, 0.35)},
}

const BUS_FLOOR := 0.35
const BUS_AXLES := Vector2(-2.75, 3.05)
const BUS_R := 0.48
const TRAIN_FLOOR := 1.0
const TRAIN_DOORS: Array[float] = [-3.8, 3.8]   # door centres (z); gaps are 1.6 m wide

const BLACK := Color(0.035, 0.037, 0.042)
const DARK := Color(0.09, 0.09, 0.10)
const CHROME := Color(0.72, 0.74, 0.78)
const AMBER := Color(1.0, 0.45, 0.03)

const FONT := {
	"A": [14, 17, 17, 31, 17, 17, 17], "B": [30, 17, 17, 30, 17, 17, 30], "C": [14, 17, 16, 16, 16, 17, 14],
	"E": [31, 16, 16, 30, 16, 16, 31], "I": [14, 4, 4, 4, 4, 4, 14], "L": [16, 16, 16, 16, 16, 16, 31],
	"N": [17, 25, 21, 19, 17, 17, 17], "O": [14, 17, 17, 17, 17, 17, 14], "P": [30, 17, 17, 30, 16, 16, 16],
	"R": [30, 17, 17, 30, 20, 18, 17], "S": [15, 16, 16, 14, 1, 1, 30], "T": [31, 4, 4, 4, 4, 4, 4],
	"U": [17, 17, 17, 17, 17, 17, 14], "X": [17, 17, 10, 4, 10, 17, 17], "7": [31, 1, 2, 4, 8, 8, 8],
	"2": [14, 17, 1, 2, 4, 8, 31], "6": [14, 16, 16, 30, 17, 17, 14],
}

const LAMP_SHADER := "shader_type spatial;
uniform float energy = 1.0;
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	ALBEDO = c * 0.6;
	ROUGHNESS = 0.2;
	EMISSION = c * energy;
}"
const INNER_SHADER := "shader_type spatial;
uniform float energy = 0.5;
varying float up;
void vertex() { up = NORMAL.y; }
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	ALBEDO = c;
	ROUGHNESS = 0.55;
	EMISSION = c * energy * (0.72 + 0.4 * up) * vec3(1.0, 0.96, 0.86);
}"
const SIREN_SHADER := "shader_type spatial;
uniform float energy = 4.0;
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float t = fract(TIME * 1.8);
	float on = c.b > c.r ? step(t, 0.5) : step(0.5, t);
	on *= step(0.35, fract(TIME * 10.8));
	ALBEDO = c * 0.6;
	ROUGHNESS = 0.15;
	EMISSION = c * (0.15 + on * energy);
}"

static var _meshes: Dictionary = {}
static var _mats: Dictionary = {}


# ------------------------------------------------------------------ public API

static func car(style: String, color: Color) -> Node3D:
	var st: String = style if SPEC.has(style) else "sedan"
	var s: Dictionary = SPEC[st]
	var root := Node3D.new()
	root.name = "Vis"
	var body := _body_node(root, st, func() -> _B: return _build_car(st))
	if st == "police":
		color = Color(0.88, 0.90, 0.93)
	elif st == "taxi":
		color = Color(0.018, 0.018, 0.022)
	body.set_surface_override_material(body.get_meta("surf")["paint"], _paint(color))
	var r: float = s["r"]
	var ax: Vector2 = s["axles"]
	var x: float = (s["size"] as Vector3).x * 0.5 - 0.125
	_add_wheels(root, r, 0.215, x, ax, st)
	root.set_meta("lamp", Vector3(x * 0.72, (s["deck"][0] as Vector2).y - 0.05, -(s["size"] as Vector3).z * 0.5 - 0.05))
	set_lights(root, false, false, false)
	return root


static func bus() -> Node3D:
	var root := Node3D.new()
	root.name = "Vis"
	var body := _body_node(root, "bus", _build_bus)
	body.set_surface_override_material(body.get_meta("surf")["paint"], _paint(Color(0.72, 0.03, 0.035)))
	var doors := _body_node(root, "bus_doors", _build_bus_doors)
	doors.name = "Doors"
	_add_wheels(root, BUS_R, 0.30, 1.275 - 0.17, BUS_AXLES, "bus")
	_interior_light(root, Vector3(0, 2.3, -2.4))
	_interior_light(root, Vector3(0, 2.3, 2.4))
	root.set_meta("lamp", Vector3(0.9, 0.75, -5.6))
	set_lights(root, false, false, false)
	return root


static func train_car(cab: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "Vis"
	var body := _body_node(root, "train_cab" if cab else "train", func() -> _B: return _build_train(cab))
	body.set_surface_override_material(body.get_meta("surf")["paint"], _paint(Color(0.80, 0.82, 0.86)))
	_interior_light(root, Vector3(0, 2.9, -4.5))
	_interior_light(root, Vector3(0, 2.9, 4.5))
	if cab:
		root.set_meta("lamp", Vector3(0.95, 1.25, -9.05))
	set_lights(root, cab, false, false)
	return root


static func wheel_radius(style: String) -> float:
	return BUS_R if style == "bus" else SPEC.get(style, SPEC["sedan"])["r"]


## Width, height, length.
static func size(style: String) -> Vector3:
	if style == "bus":
		return Vector3(2.55, 3.05, 11.0)
	if style == "train":
		return Vector3(2.8, 3.4, 18.0)
	return SPEC.get(style, SPEC["sedan"])["size"]


## z of the front and rear axle.
static func axles(style: String) -> Vector2:
	return BUS_AXLES if style == "bus" else SPEC.get(style, SPEC["sedan"])["axles"]


## Side profile data that Car uses to build its collision hulls.
static func spec(style: String) -> Dictionary:
	return SPEC.get(style, SPEC["sedan"])


static func set_lights(vis: Node3D, head: bool, brake: bool, siren: bool) -> void:
	var body := vis.get_node_or_null("Body") as MeshInstance3D
	if body == null:
		return
	var key: int = int(head) | int(brake) << 1 | int(siren) << 2
	if vis.get_meta("lights", -1) != key:
		vis.set_meta("lights", key)
		var surf: Dictionary = body.get_meta("surf")
		if surf.has("head"):
			body.set_surface_override_material(surf["head"], _lamp(7.0 if head else 0.12))
		if surf.has("tail"):
			body.set_surface_override_material(surf["tail"], _lamp(1.2 if brake else (0.35 if head else 0.12)))
		if surf.has("siren"):
			body.set_surface_override_material(surf["siren"], _shader_mat("siren", SIREN_SHADER, 4.0) if siren else _lamp(0.12))
		var spot := vis.get_node_or_null("Headlight") as SpotLight3D
		if head and spot == null and vis.has_meta("lamp"):
			var p: Vector3 = vis.get_meta("lamp")
			spot = SpotLight3D.new()
			spot.name = "Headlight"
			spot.position = Vector3(0, p.y, p.z)
			spot.rotation_degrees = Vector3(-5, 0, 0)
			spot.spot_range = 32.0
			spot.spot_angle = 38.0
			spot.spot_angle_attenuation = 0.8
			spot.spot_attenuation = 0.9
			spot.light_energy = 5.0
			spot.light_color = Color(1.0, 0.95, 0.84)
			spot.shadow_enabled = false
			spot.distance_fade_enabled = true
			spot.distance_fade_begin = 60.0
			spot.distance_fade_length = 20.0
			vis.add_child(spot)
		if spot:
			spot.visible = head
		var sl := vis.get_node_or_null("SirenLight") as OmniLight3D
		if siren and sl == null and surf.has("siren"):
			sl = OmniLight3D.new()
			sl.name = "SirenLight"
			sl.position = Vector3(0, size("police").y + 0.6, 0)
			sl.omni_range = 16.0
			sl.light_energy = 4.0
			sl.distance_fade_enabled = true
			sl.distance_fade_begin = 60.0
			sl.distance_fade_length = 20.0
			vis.add_child(sl)
		if sl:
			sl.visible = siren
	if siren:
		var omni := vis.get_node_or_null("SirenLight") as OmniLight3D
		if omni:
			omni.light_color = Color(0.1, 0.25, 1.0) if fmod(Time.get_ticks_msec() * 0.0018, 1.0) < 0.5 else Color(1.0, 0.06, 0.05)


## Bus only: open = true hides the door leaves.
static func set_doors(vis: Node3D, open: bool) -> void:
	var d := vis.get_node_or_null("Doors") as Node3D
	if d:
		d.visible = not open


static func car_seats(style: String) -> Array[Vector3]:
	var s: Dictionary = spec(style)
	var p: Vector3 = s["seat"]
	var out: Array[Vector3] = [p, Vector3(-p.x, p.y, p.z)]
	if style != "van" and style != "sport":
		out.append(Vector3(-p.x, p.y + 0.02, p.z + 0.86))
		out.append(Vector3(p.x, p.y + 0.02, p.z + 0.86))
	return out


## Passenger seats only (see bus_driver_seat).
static func bus_seats() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i in 9:
		var z: float = -2.75 + i * 0.86
		for x: float in [-0.99, -0.54, 0.54, 0.99]:
			# Higher on the wheel boxes
			var over := minf(absf(z - BUS_AXLES.x), absf(z - BUS_AXLES.y)) < 0.8
			out.append(Vector3(x, 1.20 if over else BUS_FLOOR + 0.62, z))
	return out


static func bus_driver_seat() -> Vector3:
	return Vector3(0.72, BUS_FLOOR + 0.72, -4.35)


static func train_seats() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for x: float in [-1.02, 1.02]:
		for i in 10:
			out.append(Vector3(x, TRAIN_FLOOR + 0.45, -2.565 + i * 0.57))
		for i in 4:
			out.append(Vector3(x, TRAIN_FLOOR + 0.45, 5.35 + i * 0.57))
			out.append(Vector3(x, TRAIN_FLOOR + 0.45, -5.35 - i * 0.57))
	return out


# ------------------------------------------------------------------ materials

static func _paint(c: Color) -> StandardMaterial3D:
	var key := "paint" + c.to_html()
	if not _mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = 0.35
		m.metallic_specular = 0.6
		m.roughness = 0.34
		m.clearcoat_enabled = true
		m.clearcoat = 0.9
		m.clearcoat_roughness = 0.08
		_mats[key] = m
	return _mats[key]


static func _shader_mat(key: String, code: String, energy: float) -> ShaderMaterial:
	var k := "%s%.2f" % [key, energy]
	if not _mats.has(k):
		if not _mats.has("sh_" + key):
			var sh := Shader.new()
			sh.code = code
			_mats["sh_" + key] = sh
		var m := ShaderMaterial.new()
		m.shader = _mats["sh_" + key]
		m.set_shader_parameter("energy", energy)
		_mats[k] = m
	return _mats[k]


static func _lamp(energy: float) -> ShaderMaterial:
	return _shader_mat("lamp", LAMP_SHADER, energy)


static func _mat(surf: String) -> Material:
	match surf:
		"paint": return _paint(Color.WHITE)
		"glow": return _lamp(2.6)
		"head", "tail", "siren": return _lamp(0.12)
		"inner": return _shader_mat("inner", INNER_SHADER, 0.75)
	if not _mats.has(surf):
		var m := StandardMaterial3D.new()
		if surf == "glass" or surf == "glass_clear":
			m.albedo_color = Color(0.015, 0.022, 0.03, 0.55 if surf == "glass" else 0.22)
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.metallic = 0.2
			m.metallic_specular = 0.9
			m.roughness = 0.04
			m.cull_mode = BaseMaterial3D.CULL_DISABLED
		else:
			m.vertex_color_use_as_albedo = true
			m.vertex_color_is_srgb = true
			m.metallic = 0.1
			m.roughness = 0.5
		_mats[surf] = m
	return _mats[surf]


static func _body_node(root: Node3D, key: String, build: Callable) -> MeshInstance3D:
	if not _meshes.has(key):
		var b: _B = build.call()
		_meshes[key] = b.commit()
	var mi := MeshInstance3D.new()
	mi.name = "Body"
	mi.mesh = _meshes[key][0]
	mi.set_meta("surf", _meshes[key][1])
	root.add_child(mi)
	return mi


static func _interior_light(root: Node3D, p: Vector3) -> void:
	var l := OmniLight3D.new()
	l.position = p
	l.omni_range = 5.0
	l.light_energy = 0.9
	l.light_color = Color(1.0, 0.95, 0.82)
	l.distance_fade_enabled = true
	l.distance_fade_begin = 35.0
	l.distance_fade_length = 15.0
	root.add_child(l)


static func _add_wheels(root: Node3D, r: float, w: float, x: float, ax: Vector2, style: String) -> void:
	var key := "wheel_%s" % style
	if not _meshes.has(key):
		_meshes[key] = _build_wheel(r, w, style).commit()
	for n: Array in [["W_FL", -x, ax.x], ["W_FR", x, ax.x], ["W_RL", -x, ax.y], ["W_RR", x, ax.y]]:
		var mi := MeshInstance3D.new()
		mi.name = n[0]
		mi.mesh = _meshes[key][0]
		mi.position = Vector3(n[1], r, n[2])
		root.add_child(mi)


# ------------------------------------------------------------------ mesh builder

class _B:
	var v: Dictionary = {}   # surface -> PackedVector3Array
	var c: Dictionary = {}
	var flat: Dictionary = {"trim": true, "inner": true, "glow": true}

	## Triangle whose front looks towards `out`.
	func tri(s: String, a: Vector3, b: Vector3, d: Vector3, out: Vector3, col := Color.WHITE) -> void:
		var n := (d - a).cross(b - a)
		if n.length_squared() < 1e-12:
			return
		if not v.has(s):
			v[s] = PackedVector3Array()
			c[s] = PackedColorArray()
		if n.dot(out) < 0.0:
			v[s].append_array(PackedVector3Array([a, d, b]))
		else:
			v[s].append_array(PackedVector3Array([a, b, d]))
		c[s].append_array(PackedColorArray([col, col, col]))

	func quad(s: String, a: Vector3, b: Vector3, d: Vector3, e: Vector3, out: Vector3, col := Color.WHITE) -> void:
		tri(s, a, b, d, out, col)
		tri(s, a, d, e, out, col)

	func box(s: String, lo: Vector3, hi: Vector3, col := Color.WHITE) -> void:
		obox(s, (lo + hi) * 0.5, Vector3((hi.x - lo.x) * 0.5, 0, 0), Vector3(0, (hi.y - lo.y) * 0.5, 0), Vector3(0, 0, (hi.z - lo.z) * 0.5), col)

	## Box from a centre and three half axes.
	func obox(s: String, p: Vector3, x: Vector3, y: Vector3, z: Vector3, col := Color.WHITE) -> void:
		for t: Array in [[x, y, z], [y, z, x], [z, x, y]]:
			for sg: float in [-1.0, 1.0]:
				var n: Vector3 = t[2] * sg
				quad(s, p + n - t[0] - t[1], p + n + t[0] - t[1], p + n + t[0] + t[1], p + n - t[0] + t[1], n, col)

	func tube(s: String, a: Vector3, b: Vector3, r: float, col := Color.WHITE, seg := 6) -> void:
		var d := (b - a).normalized()
		var u := d.cross(Vector3.RIGHT if absf(d.x) < 0.9 else Vector3.UP).normalized()
		var w := d.cross(u)
		for i in seg:
			var n0 := u * cos(TAU * i / seg) + w * sin(TAU * i / seg)
			var n1 := u * cos(TAU * (i + 1) / seg) + w * sin(TAU * (i + 1) / seg)
			quad(s, a + n0 * r, b + n0 * r, b + n1 * r, a + n1 * r, n0 + n1, col)
			tri(s, a, a + n0 * r, a + n1 * r, -d, col)
			tri(s, b, b + n0 * r, b + n1 * r, d, col)

	func disc(s: String, p: Vector3, x: Vector3, y: Vector3, r: float, out: Vector3, col := Color.WHITE, r0 := 0.0, seg := 14) -> void:
		for i in seg:
			var d0 := x * cos(TAU * i / seg) + y * sin(TAU * i / seg)
			var d1 := x * cos(TAU * (i + 1) / seg) + y * sin(TAU * (i + 1) / seg)
			quad(s, p + d0 * r0, p + d0 * r, p + d1 * r, p + d1 * r0, out, col)

	## 5x7 dot text centred on p. `right` and `up` are unit vectors, h = text height.
	func text(s: String, str_: String, p: Vector3, right: Vector3, up: Vector3, h: float, col: Color, dots := false, proj := Callable()) -> void:
		var px := h / 7.0
		var x0 := -(str_.length() * 6.0 - 1.0) * 0.5
		var n := right.cross(up)
		var g: float = 0.12 if dots else 0.0
		for i in str_.length():
			var rows: Array = FONT.get(str_[i], [])
			for r in rows.size():
				var k := 0
				while k < 5:
					if not (int(rows[r]) >> (4 - k)) & 1:
						k += 1
						continue
					var e := k + 1
					while not dots and e < 5 and (int(rows[r]) >> (4 - e)) & 1:
						e += 1
					var a := p + right * (x0 + i * 6 + k + g) * px + up * (3.5 - r - 1.0 + g) * px
					var dx := right * (e - k - 2.0 * g) * px
					var dy := up * (1.0 - 2.0 * g) * px
					var q: Array[Vector3] = [a, a + dx, a + dx + dy, a + dy]
					if proj.is_valid():
						for m in 4:
							q[m] = proj.call(q[m])
					quad(s, q[0], q[1], q[2], q[3], n, col)
					k = e

	## Returns [ArrayMesh, {surface name: index}]. Normals are smoothed below a 38 degree crease.
	func commit() -> Array:
		var mesh := ArrayMesh.new()
		var idx: Dictionary = {}
		for s: String in v:
			var vs: PackedVector3Array = v[s]
			var ns := PackedVector3Array()
			ns.resize(vs.size())
			var at: Dictionary = {}
			for i in range(0, vs.size(), 3):
				var n := (vs[i + 2] - vs[i]).cross(vs[i + 1] - vs[i])
				for k in 3:
					ns[i + k] = n
					if not flat.has(s):
						var key := Vector3i((vs[i + k] * 2000.0).round())
						if not at.has(key):
							at[key] = PackedVector3Array()
						# Weight by corner angle, so panel sizes do not show in the shading
						var e0 := (vs[i + (k + 1) % 3] - vs[i + k]).normalized()
						var e1 := (vs[i + (k + 2) % 3] - vs[i + k]).normalized()
						at[key].append(n.normalized() * e0.angle_to(e1))
			for i in vs.size():
				var n := ns[i].normalized()
				if not flat.has(s):
					var sum := Vector3.ZERO
					for m: Vector3 in at[Vector3i((vs[i] * 2000.0).round())]:
						if m.normalized().dot(n) > 0.79:
							sum += m
					n = sum.normalized()
				ns[i] = n
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = vs
			arr[Mesh.ARRAY_NORMAL] = ns
			arr[Mesh.ARRAY_COLOR] = c[s]
			idx[s] = mesh.get_surface_count()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
			mesh.surface_set_material(idx[s], VehicleMesh._mat(s))
		return [mesh, idx]


static func _build_wheel(r: float, w: float, style: String) -> _B:
	var b := _B.new()
	b.flat = {}
	var seg := 20
	var rim := r * (0.74 if style == "sport" else 0.66)
	var h := w * 0.5
	var tyre := Color(0.055, 0.055, 0.06)
	var metal := Color(0.62, 0.64, 0.68)
	if style == "sport":
		metal = Color(0.20, 0.21, 0.23)
	elif style == "bus" or style == "van":
		metal = Color(0.50, 0.51, 0.53)
	# Half section: (radius, x)
	var prof: Array[Vector2] = [Vector2(r, 0), Vector2(r, h * 0.72), Vector2(r * 0.95, h * 0.98), Vector2(rim * 1.04, h), Vector2(rim, h * 0.92)]
	for sg: float in [-1.0, 1.0]:
		var ox := Vector3(sg, 0, 0)
		for i in seg:
			var d0 := Vector3(0, cos(TAU * i / seg), sin(TAU * i / seg))
			var d1 := Vector3(0, cos(TAU * (i + 1) / seg), sin(TAU * (i + 1) / seg))
			for k in prof.size() - 1:
				var p := prof[k]
				var q := prof[k + 1]
				var out := (d0 + d1) * (q.y - p.y) + ox * (p.x - q.x) * 2.0
				if k == 3:
					out = ox
				b.quad("trim", d0 * p.x + ox * p.y, d0 * q.x + ox * q.y, d1 * q.x + ox * q.y, d1 * p.x + ox * p.y, out, tyre)
			b.quad("trim", d0 * rim + ox * h * 0.92, d0 * rim * 0.9 + ox * h * 0.86, d1 * rim * 0.9 + ox * h * 0.86, d1 * rim + ox * h * 0.92, ox, metal)
			b.quad("trim", d0 * rim * 0.9 + ox * h * 0.86, d0 * rim * 0.86 + ox * h * 0.4, d1 * rim * 0.86 + ox * h * 0.4, d1 * rim * 0.9 + ox * h * 0.86, -d0 - d1, metal * 0.6)
			b.tri("trim", ox * h * 0.4, d0 * rim * 0.87 + ox * h * 0.4, d1 * rim * 0.87 + ox * h * 0.4, ox, Color(0.05, 0.05, 0.055))
		var spokes := 5 if style != "sport" else 7
		for i in spokes:
			var a := TAU * i / spokes
			var d := Vector3(0, cos(a), sin(a))
			var t := Vector3(0, -sin(a), cos(a))
			var w0 := rim * (0.22 if spokes == 5 else 0.12)
			var w1 := rim * (0.15 if spokes == 5 else 0.09)
			var p0 := d * rim * 0.1 + ox * h * 0.78
			var p1 := d * rim * 0.92 + ox * h * 0.84
			b.quad("trim", p0 - t * w0, p1 - t * w1, p1 + t * w1, p0 + t * w0, ox, metal)
			for e: float in [-1.0, 1.0]:
				b.quad("trim", p0 + t * w0 * e, p1 + t * w1 * e, p1 + t * w1 * e - ox * h * 0.4, p0 + t * w0 * e - ox * h * 0.4, t * e, metal * 0.6)
		b.disc("trim", ox * h * 0.86, Vector3.UP, Vector3.BACK, rim * 0.24, ox, metal * 0.8, 0.0, 10)
	return b


# ------------------------------------------------------------------ car body

## Shape functions for one car style. Every panel and decal samples the same surface.
class _Shape:
	var s: Dictionary
	var hw: float
	var zf: float
	var zr: float
	var ht: float
	var sill: float
	var ax: Vector2
	var r: float
	var ar: float                 # arch radius
	var gl: Array                 # cowl, roof front, roof rear, tail
	var rake: Vector2
	var tum: float
	var ins: float                # shoulder width
	const DEEP := 0.50            # length over which the corners round off
	const CROWN := 0.035

	func _init(d: Dictionary) -> void:
		s = d
		var sz: Vector3 = d["size"]
		hw = sz.x * 0.5
		zf = -sz.z * 0.5
		zr = sz.z * 0.5
		ht = sz.y
		sill = d["sill"]
		ax = d["axles"]
		r = d["r"]
		ar = r + 0.065
		gl = d["glass"]
		rake = d["rake"]
		ins = 0.045 if d.has("panel") else 0.11
		tum = 0.07 if d.has("panel") else (0.10 if ht > 1.7 else 0.17)

	func uf(z: float) -> float:
		return clampf((zf + DEEP - z) / DEEP, 0.0, 1.0)

	func ur(z: float) -> float:
		return clampf((z - zr + DEEP) / DEEP, 0.0, 1.0)

	func half(z: float) -> float:
		return hw - 0.20 * pow(uf(z), 2.4) - (0.06 if s.has("panel") else 0.15) * pow(ur(z), 2.4)

	func deck_y(z: float) -> float:
		var d: Array = s["deck"]
		for i in range(1, d.size()):
			if z <= d[i].x:
				return lerpf(d[i - 1].y, d[i].y, clampf((z - d[i - 1].x) / (d[i].x - d[i - 1].x), 0, 1))
		return d[-1].y

	func arch_y(z: float) -> float:
		for a: float in [ax.x, ax.y]:
			var q := ar * ar - (z - a) * (z - a)
			if q > 0.0:
				return maxf(sill, r + sqrt(q))
		return sill + 0.05 * (uf(z) + ur(z))

	func warp(z: float, x: float, y: float) -> Vector3:
		var top := deck_y(z)
		var k := clampf((y - 0.5) / maxf(top - 0.5, 0.05), 0.0, 1.0)
		var low := clampf((0.36 - y) / 0.2, 0.0, 1.0) * 0.05
		var bow := 1.0 - minf(1.0, pow(x / half(z), 2.0))
		var f := uf(z)
		var b := ur(z)
		return Vector3(x, y, z + f * (rake.x * pow(k, 1.6) + low - 0.07 * bow) - b * (rake.y * pow(k, 1.6) + low - 0.05 * bow))

	func side_x(z: float, y: float) -> float:
		var ye := deck_y(z) - 0.06
		var ym := lerpf(sill, ye, 0.5)
		var h := half(z)
		if y < ym:
			return h - 0.07 * pow((ym - y) / (ym - sill), 2.0)
		return h - 0.05 * pow((y - ym) / (ye - ym), 2.0)

	func side(z: float, y: float, sg: float, off := 0.0) -> Vector3:
		var p := warp(z, side_x(z, y), y)
		var f := uf(z)
		var b := ur(z)
		return Vector3(sg * (p.x + off), p.y, p.z - off * f * 0.8 + off * b * 0.8)

	## Point on the nose (front = true) or tail face. u = -1..1 across.
	func face(front: bool, u: float, y: float, off := 0.0) -> Vector3:
		var z := zf if front else zr
		var p := warp(z, side_x(z, y) * u, y)
		return p + Vector3(0, 0, -off if front else off)

	func deck(z: float, u: float, off := 0.0) -> Vector3:
		var y := deck_y(z) + CROWN * (1.0 - u * u)
		var p := warp(z, u * (half(z) - ins), deck_y(z))
		return Vector3(p.x, y + off, p.z)

	func rail_y(z: float) -> float:
		var m: float = (gl[1] + gl[2]) * 0.5
		var h: float = (gl[2] - gl[1]) * 0.5
		return ht - 0.075 - 0.035 * pow((z - m) / h, 2.0)

	## Cabin side: t = 0 waist, 1 roof rail.
	func cabin(z: float, t: float, sg: float, off := 0.0) -> Vector3:
		return Vector3(sg * (half(z) - ins - tum * (t * 0.8 + t * t * 0.2) + off), lerpf(deck_y(z) - 0.04, rail_y(z), t), z)

	func edge_f(t: float) -> float:
		return lerpf(gl[0], gl[1], t)

	func edge_r(t: float) -> float:
		return lerpf(gl[3], gl[2], t)

	func roof(k: float, u: float) -> Vector3:
		var z := lerpf(gl[1], gl[2], k)
		var x := (half(z) - ins - tum) * u
		return Vector3(x, rail_y(z) + 0.07 * (1.0 - pow(absf(u), 2.8)), z + lerpf(-0.06, 0.04, k) * (1.0 - u * u))

	func screen(front: bool, t: float, u: float) -> Vector3:
		var a: Vector3 = deck(gl[0] if front else gl[3], u, -0.04)
		var m := 1.0 - u * u
		a.z += -0.10 * m if front else 0.05 * m
		var b := roof(0.0 if front else 1.0, u)
		# The outer edge must meet the cabin side exactly
		var edge := cabin(edge_f(t) if front else edge_r(t), t, 1.0)
		var e0 := deck(gl[0] if front else gl[3], 1.0, -0.04).lerp(roof(0.0 if front else 1.0, 1.0), t)
		var fix := (edge - e0) * pow(absf(u), 3.0)
		fix.x *= signf(u)
		return a.lerp(b, t) + fix + Vector3(0, 0.015, -0.02 if front else 0.02) * sin(t * PI) * m


static func _build_car(style: String) -> _B:
	var b := _B.new()
	var sh := _Shape.new(SPEC[style])
	_car_shell(b, sh)
	_car_cabin(b, sh, style)
	_car_details(b, sh, style)
	return b


static func _car_shell(b: _B, sh: _Shape) -> void:
	# Stations along z
	var zs: Array[float] = []
	for i in 7:
		zs.append(sh.zf + _Shape.DEEP * i / 6.0)
		zs.append(sh.zr - _Shape.DEEP * i / 6.0)
	for a: float in [sh.ax.x, sh.ax.y]:
		for i in 13:
			zs.append(a - cos(PI * i / 12.0) * (sh.ar - 0.0004))
		zs.append(a - sh.ar - 0.0004)
		zs.append(a + sh.ar + 0.0004)
	for d: Vector2 in sh.s["deck"]:
		zs.append(d.x)
	zs.append(sh.gl[0])
	zs.append(sh.gl[3])
	for i in 6:
		zs.append(lerpf(sh.gl[0], sh.gl[3], (i + 0.5) / 6.0))
	zs.sort()
	var lv := 7
	var side_pt := func(z: float, j: int, sg: float) -> Vector3:
		var ye := sh.deck_y(z) - 0.06
		return sh.side(z, maxf(lerpf(sh.sill, ye, float(j) / lv), minf(sh.arch_y(z), ye)), sg)
	for i in zs.size() - 1:
		var z0 := zs[i]
		var z1 := zs[i + 1]
		if z1 - z0 < 1e-5:
			continue
		var open: bool = z0 >= sh.gl[0] - 1e-4 and z1 <= sh.gl[3] + 1e-4
		for sg: float in [-1.0, 1.0]:
			var o := Vector3(sg, 0.05, 0)
			for j in lv:
				b.quad("paint", side_pt.call(z0, j, sg), side_pt.call(z1, j, sg), side_pt.call(z1, j + 1, sg), side_pt.call(z0, j + 1, sg), o)
			# Rounded shoulder up to the deck edge
			var a0: Vector3 = side_pt.call(z0, lv, sg)
			var a1: Vector3 = side_pt.call(z1, lv, sg)
			var d0 := sh.deck(z0, sg)
			var d1 := sh.deck(z1, sg)
			var m0 := a0.lerp(d0, 0.35) + Vector3(0, 0.018, 0)
			var m1 := a1.lerp(d1, 0.35) + Vector3(0, 0.018, 0)
			b.quad("paint", a0, a1, m1, m0, Vector3(sg, 1, 0))
			b.quad("paint", m0, m1, d1, d0, Vector3(sg * 0.3, 1, 0))
			# Arch liner and underside
			var p0: Vector3 = side_pt.call(z0, 0, sg)
			var p1: Vector3 = side_pt.call(z1, 0, sg)
			var q0 := Vector3(sg * 0.42, p0.y, p0.z)
			var q1 := Vector3(sg * 0.42, p1.y, p1.z)
			b.quad("trim", p0, p1, q1, q0, Vector3(0, -1, 0) + Vector3(0, 0, (p1.y - p0.y) * 100.0), BLACK)
			b.quad("trim", q0, q1, Vector3(sg * 0.42, sh.sill, p1.z), Vector3(sg * 0.42, sh.sill, p0.z), Vector3(sg, 0, 0), BLACK)
		if not open:
			for k in 8:
				var u0 := -1.0 + k * 0.25
				b.quad("paint", sh.deck(z0, u0), sh.deck(z0, u0 + 0.25), sh.deck(z1, u0 + 0.25), sh.deck(z1, u0), Vector3.UP)
	b.quad("trim", Vector3(-0.43, sh.sill, sh.zf + 0.1), Vector3(0.43, sh.sill, sh.zf + 0.1), Vector3(0.43, sh.sill, sh.zr - 0.1), Vector3(-0.43, sh.sill, sh.zr - 0.1), Vector3.DOWN, BLACK)
	# Nose and tail
	for front: bool in [true, false]:
		var z := sh.zf if front else sh.zr
		var o := Vector3(0, 0.05, -1 if front else 1)
		var ye := sh.deck_y(z) - 0.06
		var yb := sh.arch_y(z)
		for k in 10:
			var u0 := -1.0 + k * 0.2
			var u1 := u0 + 0.2
			for j in lv:
				var y0 := maxf(yb, lerpf(sh.sill, ye, float(j) / lv))
				var y1 := maxf(yb, lerpf(sh.sill, ye, float(j + 1) / lv))
				b.quad("paint", sh.face(front, u0, y0), sh.face(front, u1, y0), sh.face(front, u1, y1), sh.face(front, u0, y1), o)
			var e0 := sh.face(front, u0, ye)
			var e1 := sh.face(front, u1, ye)
			var f0 := sh.deck(z, u0)
			var f1 := sh.deck(z, u1)
			var lift := Vector3(0, 0.018, 0)
			var m0 := e0.lerp(f0, 0.35) + lift
			var m1 := e1.lerp(f1, 0.35) + lift
			b.quad("paint", e0, e1, m1, m0, o + Vector3(0, 0.5, 0))
			b.quad("paint", m0, m1, f1, f0, o + Vector3(0, 2, 0))


static func _car_cabin(b: _B, sh: _Shape, style: String) -> void:
	var t0 := 0.14
	var t1 := 0.88
	var ap := 0.075
	var cp: float = sh.s["cp"]
	var strip := func(surf: String, a: Callable, e: Callable, ta: float, tb: float, col: Color, off: float, n: int) -> void:
		for sg: float in [-1.0, 1.0]:
			for m in 2:
				var tm0 := lerpf(ta, tb, m * 0.5)
				var tm1 := lerpf(ta, tb, m * 0.5 + 0.5)
				for i in n:
					var k0 := float(i) / n
					var k1 := float(i + 1) / n
					b.quad(surf, sh.cabin(lerpf(a.call(tm0), e.call(tm0), k0), tm0, sg, off), sh.cabin(lerpf(a.call(tm0), e.call(tm0), k1), tm0, sg, off),
						sh.cabin(lerpf(a.call(tm1), e.call(tm1), k1), tm1, sg, off), sh.cabin(lerpf(a.call(tm1), e.call(tm1), k0), tm1, sg, off), Vector3(sg, 0.1, 0), col)
	var ef := func(t: float) -> float: return sh.edge_f(t)
	var er := func(t: float) -> float: return sh.edge_r(t)
	var win_f := func(t: float) -> float: return sh.edge_f(t) + ap
	var win_r := func(t: float) -> float: return sh.edge_r(t) - cp
	strip.call("paint", ef, er, 0.0, t0, Color.WHITE, 0.0, 8)
	strip.call("paint", ef, er, t1, 1.0, Color.WHITE, 0.0, 8)
	strip.call("paint", ef, win_f, t0, t1, Color.WHITE, 0.0, 1)
	strip.call("paint", win_r, er, t0, t1, Color.WHITE, 0.0, 2)
	var pil: Array = sh.s["bpil"]
	var from: Callable = win_f
	for i in pil.size() + 1:
		var last: bool = i == pil.size()
		var zb: float = 0.0 if last else pil[i]
		var to: Callable = win_r if last else func(_t: float) -> float: return zb - 0.035
		var solid: bool = sh.s.has("panel") and i > 0
		strip.call("paint" if solid else "glass", from, to, t0, t1, Color.WHITE, 0.0, 6 if solid else 3)
		if not last:
			var pa := func(_t: float) -> float: return zb - 0.035
			var pb := func(_t: float) -> float: return zb + 0.035
			strip.call("trim", pa, pb, t0, t1, BLACK if not sh.s.has("panel") else DARK, 0.012, 1)
			from = pb
	# Dark window line under the glass
	strip.call("trim", win_f, win_r if not sh.s.has("panel") else (func(_t: float) -> float: return pil[0]), t0 - 0.03, t0 + 0.02, BLACK if style != "taxi" else CHROME, 0.006, 6)
	# Roof
	for i in 6:
		for k in 10:
			var u0 := -1.0 + k * 0.2
			b.quad("paint", sh.roof(i / 6.0, u0), sh.roof(i / 6.0, u0 + 0.2), sh.roof((i + 1) / 6.0, u0 + 0.2), sh.roof((i + 1) / 6.0, u0), Vector3.UP)
			# Headlining
			var dn := Vector3(0, -0.03, 0)
			b.quad("trim", sh.roof(i / 6.0, u0) + dn, sh.roof(i / 6.0, u0 + 0.2) + dn, sh.roof((i + 1) / 6.0, u0 + 0.2) + dn, sh.roof((i + 1) / 6.0, u0) + dn, Vector3.DOWN, Color(0.25, 0.25, 0.26))
	# Screens
	for front: bool in [true, false]:
		var us: Array[float] = [-1.0, -0.93, -0.7, -0.45, -0.2, 0.0, 0.2, 0.45, 0.7, 0.93, 1.0]
		var ts: Array[float] = [0.0, 0.14, 0.51, 0.88, 1.0]
		var van_back: bool = sh.s.has("panel") and not front
		if van_back:
			us = [-1.0, -0.82, -0.45, -0.1, -0.012, 0.012, 0.1, 0.45, 0.82, 1.0]
		for i in us.size() - 1:
			for j in ts.size() - 1:
				var um := (us[i] + us[i + 1]) * 0.5
				var inside: bool = absf(um) < us[-2] and j > 0 and j < ts.size() - 2
				if van_back:
					inside = inside and absf(um) > 0.1 and j > 1
				var surf := "glass" if inside else "paint"
				if van_back and absf(um) < 0.01 and j < 3:
					surf = "trim"
				b.quad(surf, sh.screen(front, ts[j], us[i]), sh.screen(front, ts[j], us[i + 1]), sh.screen(front, ts[j + 1], us[i + 1]), sh.screen(front, ts[j + 1], us[i]), Vector3(0, 0.3, -1 if front else 1), BLACK)
	# Interior tub, dash, seats, wheel
	var z0: float = sh.gl[0] + 0.05
	var z1: float = sh.gl[3] - 0.08
	var w := sh.hw - 0.13
	var fl := sh.sill + 0.06
	var lining := Color(0.10, 0.10, 0.11)
	b.quad("trim", Vector3(-w, fl, z0), Vector3(w, fl, z0), Vector3(w, fl, z1), Vector3(-w, fl, z1), Vector3.UP, DARK)
	for sg: float in [-1.0, 1.0]:
		b.quad("trim", Vector3(sg * w, fl, z0), Vector3(sg * w, fl, z1), Vector3(sg * w, sh.deck_y(z1), z1), Vector3(sg * w, sh.deck_y(z0), z0), Vector3(-sg, 0, 0), lining)
	var seat: Vector3 = sh.s["seat"]
	var dy := sh.deck_y(z0)
	b.box("trim", Vector3(-w, dy - 0.32, z0 - 0.02), Vector3(w, dy - 0.03, minf(z0 + 0.42, seat.z - 0.55)), Color(0.07, 0.07, 0.08))
	b.box("glow", Vector3(seat.x - 0.13, dy - 0.10, minf(z0 + 0.42, seat.z - 0.55)), Vector3(seat.x + 0.13, dy - 0.05, minf(z0 + 0.425, seat.z - 0.545)), Color(0.05, 0.16, 0.22))
	var sw := Vector3(seat.x, seat.y + 0.33, seat.z - 0.42)
	var sx := Vector3(1, 0, 0)
	var sy := Vector3(0, 0.9, -0.43)
	b.disc("trim", sw, sx, sy, 0.18, Vector3(0, 0.4, 1), Color(0.02, 0.02, 0.02), 0.145, 14)
	b.disc("trim", sw, sx, sy, 0.18, Vector3(0, -0.4, -1), Color(0.02, 0.02, 0.02), 0.145, 14)
	b.obox("trim", sw, sx * 0.15, sy * 0.02, sx.cross(sy) * 0.01, Color(0.03, 0.03, 0.03))
	var cloth := Color(0.17, 0.17, 0.20) if style != "sport" else Color(0.45, 0.05, 0.05)
	for p: Vector3 in car_seats(style):
		b.box("trim", Vector3(p.x - 0.25, fl, p.z - 0.28), Vector3(p.x + 0.25, p.y, p.z + 0.24), cloth)
		b.obox("trim", Vector3(p.x, p.y + 0.28, p.z + 0.30), Vector3(0.24, 0, 0), Vector3(0, 0.30, 0.07), Vector3(0, -0.012, 0.055), cloth)
		b.box("trim", Vector3(p.x - 0.12, p.y + 0.60, p.z + 0.33), Vector3(p.x + 0.12, p.y + 0.74, p.z + 0.42), cloth)
	if sh.s.has("panel"):
		b.box("trim", Vector3(-w, fl, seat.z + 0.46), Vector3(w, sh.ht - 0.2, seat.z + 0.50), lining)


## Rectangle on the body side. It follows the surface and stays clear of the wheel arches.
static func _side_decal(b: _B, sh: _Shape, surf: String, z0: float, z1: float, y0: float, y1: float, col: Color, off := 0.005, sides := [-1.0, 1.0]) -> void:
	var nz := maxi(1, int(ceilf((z1 - z0) / 0.07)))
	var ny := maxi(1, int(ceilf((y1 - y0) / 0.09)))
	for sg: float in sides:
		for i in nz:
			var a := lerpf(z0, z1, float(i) / nz)
			var e := lerpf(z0, z1, float(i + 1) / nz)
			var la := maxf(y0, sh.arch_y(a) + 0.025) if y0 < sh.r * 2.4 else y0
			var le := maxf(y0, sh.arch_y(e) + 0.025) if y0 < sh.r * 2.4 else y0
			for j in ny:
				var k0 := float(j) / ny
				var k1 := float(j + 1) / ny
				if la >= y1 and le >= y1:
					continue
				b.quad(surf, sh.side(a, lerpf(minf(la, y1), y1, k0), sg, off), sh.side(e, lerpf(minf(le, y1), y1, k0), sg, off),
					sh.side(e, lerpf(minf(le, y1), y1, k1), sg, off), sh.side(a, lerpf(minf(la, y1), y1, k1), sg, off), Vector3(sg, 0, 0), col)


static func _face_decal(b: _B, sh: _Shape, surf: String, front: bool, u0: float, u1: float, y0: float, y1: float, col: Color, off := 0.006) -> void:
	var nu := maxi(1, int(ceilf((u1 - u0) / 0.2)))
	var ny := maxi(1, int(ceilf((y1 - y0) / 0.07)))
	for i in nu:
		for j in ny:
			var a := lerpf(u0, u1, float(i) / nu)
			var e := lerpf(u0, u1, float(i + 1) / nu)
			var p := lerpf(y0, y1, float(j) / ny)
			var q := lerpf(y0, y1, float(j + 1) / ny)
			b.quad(surf, sh.face(front, a, p, off), sh.face(front, e, p, off), sh.face(front, e, q, off), sh.face(front, a, q, off), Vector3(0, 0, -1 if front else 1), col)


## Lamp that starts on the nose or tail at |u| = u0 and wraps `wrap` metres round the corner.
static func _corner_lamp(b: _B, sh: _Shape, surf: String, front: bool, u0: float, wrap: float, y0: float, y1: float, col: Color, off: float) -> void:
	for sg: float in [-1.0, 1.0]:
		_face_decal(b, sh, surf, front, minf(sg * u0, sg), maxf(sg * u0, sg), y0, y1, col, off)
		var n := 4
		for i in n:
			var k0 := float(i) / n
			var k1 := float(i + 1) / n
			var za := (sh.zf + wrap * k0) if front else (sh.zr - wrap * k0)
			var ze := (sh.zf + wrap * k1) if front else (sh.zr - wrap * k1)
			var rise := (y1 - y0) * 0.45
			for j in 2:
				var j0 := j * 0.5
				var j1 := j0 + 0.5
				b.quad(surf, sh.side(za, lerpf(y0 + rise * k0, y1, j0), sg, off), sh.side(ze, lerpf(y0 + rise * k1, y1, j0), sg, off),
					sh.side(ze, lerpf(y0 + rise * k1, y1, j1), sg, off), sh.side(za, lerpf(y0 + rise * k0, y1, j1), sg, off), Vector3(sg, 0, 0), col)


static func _car_details(b: _B, sh: _Shape, style: String) -> void:
	var nose := sh.deck_y(sh.zf)
	var tail := sh.deck_y(sh.zr)
	var white := Color(1.0, 0.97, 0.90)
	var red := Color(1.0, 0.0, 0.12)
	# --- front
	var hl0 := nose - 0.21
	var hl1 := nose - 0.075
	var intake := sh.sill + 0.09
	if style == "taxi":
		_face_decal(b, sh, "trim", true, -0.36, 0.36, 0.50, 0.80, CHROME, 0.012)
		_face_decal(b, sh, "trim", true, -0.32, 0.32, 0.53, 0.77, BLACK, 0.018)
		for i in 9:
			var u := -0.28 + i * 0.07
			_face_decal(b, sh, "trim", true, u - 0.008, u + 0.008, 0.53, 0.77, CHROME, 0.026)
		for sg: float in [-1.0, 1.0]:
			var p := sh.face(true, sg * 0.70, 0.68, 0.03)
			b.disc("trim", p, Vector3.RIGHT, Vector3.UP, 0.135, Vector3.FORWARD, CHROME, 0.0, 18)
			b.disc("head", p + Vector3(0, 0, -0.012), Vector3.RIGHT, Vector3.UP, 0.112, Vector3.FORWARD, white, 0.0, 18)
			b.disc("trim", sh.face(true, sg * 0.93, 0.53, 0.035), Vector3.RIGHT, Vector3.UP, 0.04, Vector3.FORWARD, AMBER, 0.0, 10)
		_face_decal(b, sh, "trim", true, -1.0, 1.0, 0.36, 0.47, DARK, 0.03)
	else:
		var wrap: float = {"hatch": 0.34, "sedan": 0.32, "police": 0.34, "van": 0.30, "sport": 0.42}[style]
		var u0: float = {"hatch": 0.62, "sedan": 0.60, "police": 0.58, "van": 0.62, "sport": 0.60}[style]
		if style == "van":
			hl0 -= 0.08
		elif style == "sport":
			hl0 += 0.05
		_corner_lamp(b, sh, "trim", true, u0 - 0.02, wrap + 0.02, hl0 - 0.012, hl1 + 0.012, BLACK, 0.006)
		_corner_lamp(b, sh, "head", true, u0 + 0.02, wrap - 0.05, hl0 + 0.012, hl1 - 0.008, white, 0.012)
		var gu := u0 - 0.03
		_face_decal(b, sh, "trim", true, -gu, gu, hl0 + 0.02, hl1, BLACK, 0.008)
		if style != "sport":
			for i in 3:
				var y := lerpf(hl0 + 0.035, hl1 - 0.015, i / 2.0)
				_face_decal(b, sh, "trim", true, -gu + 0.03, gu - 0.03, y - 0.006, y + 0.006, CHROME * (1.0 if i == 2 else 0.6), 0.014)
			b.disc("trim", sh.face(true, 0, (hl0 + hl1) * 0.5 + 0.01, 0.022), Vector3.RIGHT, Vector3.UP, 0.05, Vector3.FORWARD, CHROME, 0.0, 14)
		# Lower intake, fogs, splitter
		var iu := 0.80 if style == "sport" else 0.62
		_face_decal(b, sh, "trim", true, -iu, iu, intake, minf(intake + 0.15, hl0 - 0.05), BLACK, 0.007)
		_face_decal(b, sh, "trim", true, -1.0, 1.0, sh.sill + 0.05, sh.sill + 0.075, DARK, 0.02)
		for sg: float in [-1.0, 1.0]:
			_face_decal(b, sh, "trim", true, minf(sg * 0.72, sg * 0.90), maxf(sg * 0.72, sg * 0.90), intake + 0.03, minf(intake + 0.12, hl0 - 0.06), BLACK if style != "sport" else Color(0.02, 0.02, 0.02), 0.008)
	_side_decal(b, sh, "trim", sh.zf + 0.42, sh.zf + 0.50, hl0 - 0.07, hl0 - 0.045, AMBER, 0.006)
	# --- rear
	var tl0 := tail - 0.27
	var tl1 := tail - 0.09
	var tu := 0.62
	if style == "van" or style == "taxi":
		tl0 = tail - 0.40
		tu = 0.84
	elif style == "sport":
		tl0 = tail - 0.17
		tl1 = tail - 0.08
		tu = 0.45
	elif style == "hatch":
		tu = 0.70
		tl0 = tail - 0.32
	_corner_lamp(b, sh, "trim", false, tu - 0.015, 0.27, tl0 - 0.012, tl1 + 0.012, BLACK, 0.006)
	_corner_lamp(b, sh, "tail", false, tu, 0.24, tl0, tl1, red, 0.012)
	for sg: float in [-1.0, 1.0]:
		if style != "sport":
			_face_decal(b, sh, "trim", false, minf(sg * tu, sg * 0.99) + 0.01, maxf(sg * tu, sg * 0.99) - 0.01, tl0 + 0.02, tl0 + 0.055, AMBER if sg > 0 else Color(0.9, 0.9, 0.9), 0.018)
		if style != "van" and style != "taxi":
			b.tube("trim", Vector3(sg * 0.52, sh.sill + 0.06, sh.zr - 0.25), Vector3(sg * 0.52, sh.sill + 0.06, sh.zr + 0.03), 0.035, CHROME, 10)
	if style == "sedan" or style == "sport":
		_face_decal(b, sh, "trim", false, -tu + 0.03, tu - 0.03, tl0 + 0.05, tl0 + 0.075, CHROME, 0.01)
	_face_decal(b, sh, "trim", false, -0.80, 0.80, sh.sill + 0.05, sh.sill + 0.17, DARK, 0.008)
	# Boot shut line
	_face_decal(b, sh, "trim", false, -0.80, 0.80, 0.475, 0.483, BLACK, 0.005)
	# --- plates (UK: white front, yellow rear)
	var fp := sh.face(true, 0, intake + 0.10, 0.03)
	b.box("trim", fp + Vector3(-0.26, -0.056, 0), fp + Vector3(0.26, 0.056, 0.03), Color(0.92, 0.92, 0.90))
	b.text("trim", "BN26 OUT", fp + Vector3(0, 0, -0.003), Vector3.LEFT, Vector3.UP, 0.075, Color(0.01, 0.01, 0.01))
	var rp := sh.face(false, 0, 0.57 if style != "sport" else 0.50, 0.02)
	b.box("trim", rp + Vector3(-0.26, -0.056, -0.03), rp + Vector3(0.26, 0.056, 0), Color(0.95, 0.74, 0.05))
	b.text("trim", "BN26 OUT", rp + Vector3(0, 0, 0.003), Vector3.RIGHT, Vector3.UP, 0.075, Color(0.01, 0.01, 0.01))
	# --- side: sill, shut lines, handles, mirrors
	var line := Color(0.015, 0.015, 0.018)
	_side_decal(b, sh, "trim", sh.ax.x + sh.ar + 0.02, sh.ax.y - sh.ar - 0.02, sh.sill, sh.sill + 0.075, DARK, 0.012)
	var doors: Array[float] = [maxf(sh.gl[0] + 0.12, sh.ax.x + sh.ar + 0.05)]
	for p: float in sh.s["bpil"]:
		doors.append(p)
	if style == "sport":
		doors.append(0.72)
	elif style == "hatch" or style == "sedan":
		doors.append(sh.ax.y - 0.12)
	for i in doors.size():
		var z := doors[i]
		_side_decal(b, sh, "trim", z - 0.005, z + 0.005, sh.sill + 0.08, sh.deck_y(z) - 0.06, line, 0.004)
		if i > 0:
			var hy := sh.deck_y(z) - 0.14
			for sg: float in [-1.0, 1.0]:
				var hp := sh.side(z - 0.16, hy, sg, 0.014)
				b.box("trim", hp - Vector3(0.012, 0.014, 0.075), hp + Vector3(0.012, 0.014, 0.075), CHROME if style == "taxi" else DARK)
	if style == "van":
		_side_decal(b, sh, "trim", -0.3, 2.3, 0.72, 0.80, DARK, 0.01)
	for sg: float in [-1.0, 1.0]:
		var mp := sh.cabin(sh.edge_f(0.1) + 0.22, 0.14, sg, 0.13)
		var tall := 0.13 if style == "van" else 0.07
		b.obox("paint", mp + Vector3(0, tall - 0.05, 0), Vector3(0.095, 0, sg * 0.02), Vector3(0, tall, 0.01), Vector3(0, 0, 0.05))
		b.obox("trim", mp + Vector3(0, tall - 0.05, 0.052), Vector3(0.082, 0, sg * 0.017), Vector3(0, tall - 0.013, 0.01), Vector3(0, 0, 0.004), Color(0.35, 0.40, 0.46))
		b.obox("trim", mp + Vector3(-sg * 0.10, -0.04, 0), Vector3(0.06, 0, 0), Vector3(0, 0.016, 0), Vector3(0, 0, 0.03), BLACK)
		# Bonnet shut lines
		var n := 8
		for i in n:
			var za := lerpf(sh.zf + 0.02, sh.gl[0] - 0.02, float(i) / n)
			var ze := lerpf(sh.zf + 0.02, sh.gl[0] - 0.02, float(i + 1) / n)
			b.quad("trim", sh.deck(za, sg * 0.90, 0.004), sh.deck(za, sg * 0.915, 0.004), sh.deck(ze, sg * 0.915, 0.004), sh.deck(ze, sg * 0.90, 0.004), Vector3.UP, line)
		# Wiper
		b.tube("trim", sh.screen(true, 0.14, sg * 0.35 + 0.15) + Vector3(0, 0.015, -0.02), sh.screen(true, 0.18, sg * 0.35 - 0.3) + Vector3(0, 0.015, -0.02), 0.008, BLACK, 4)
	# --- style extras
	match style:
		"sport":
			for sg: float in [-1.0, 1.0]:
				b.box("trim", Vector3(sg * 0.55 - 0.03, 0.90, 1.92), Vector3(sg * 0.55 + 0.03, 1.10, 2.02), BLACK)
			b.obox("paint", Vector3(0, 1.12, 2.0), Vector3(0.80, 0, 0), Vector3(0, 0.014, 0), Vector3(0, 0.03, 0.14))
			for i in 2:
				var sx := -0.18 + i * 0.36
				for k in 6:
					var za := lerpf(-2.0, -0.85, k / 6.0)
					var ze := lerpf(-2.0, -0.85, (k + 1) / 6.0)
					b.quad("trim", sh.deck(za, sx - 0.10, 0.005), sh.deck(za, sx + 0.10, 0.005), sh.deck(ze, sx + 0.10, 0.005), sh.deck(ze, sx - 0.10, 0.005), Vector3.UP, Color(0.9, 0.9, 0.92))
			_side_decal(b, sh, "trim", 0.80, 0.90, 0.42, 0.66, BLACK, 0.008)
		"hatch":
			b.obox("paint", sh.roof(1.0, 0.0) + Vector3(0, -0.02, 0.02), Vector3(0.48, 0, 0), Vector3(0, 0.012, 0), Vector3(0, -0.02, 0.11))
		"taxi":
			var p := sh.roof(0.0, 0.0) + Vector3(0, 0, 0.22)
			b.box("trim", p + Vector3(-0.30, -0.02, -0.08), p + Vector3(0.30, 0.03, 0.08), BLACK)
			b.box("glow", p + Vector3(-0.28, 0.03, -0.07), p + Vector3(0.28, 0.17, 0.07), Color(1.0, 0.42, 0.04))
			b.text("trim", "TAXI", p + Vector3(0, 0.10, -0.073), Vector3.LEFT, Vector3.UP, 0.10, Color(0.01, 0.01, 0.01))
			b.text("trim", "TAXI", p + Vector3(0, 0.10, 0.073), Vector3.RIGHT, Vector3.UP, 0.10, Color(0.01, 0.01, 0.01))
		"police":
			_police_livery(b, sh)


static func _police_livery(b: _B, sh: _Shape) -> void:
	var blue := Color(0.02, 0.10, 0.62)
	var yellow := Color(0.80, 0.98, 0.05)
	var z0 := sh.zf + 0.48
	var z1 := sh.zr - 0.38
	var n := 11
	for i in n:
		var a := lerpf(z0, z1, float(i) / n)
		var e := lerpf(z0, z1, float(i + 1) / n)
		for row in 2:
			_side_decal(b, sh, "trim", a, e, 0.45 + row * 0.215, 0.45 + (row + 1) * 0.215, blue if (i + row) % 2 == 0 else yellow, 0.003)
	# Rear chevron stripes
	for i in 12:
		var u := -0.60 + i * 0.1
		_face_decal(b, sh, "trim", false, u, u + 0.1, 0.66, 0.90, Color(0.85, 0.04, 0.03) if i % 2 == 0 else yellow, 0.007)
	# POLICE on the bonnet (reads from the front)
	var p := sh.deck(-1.62, 0.0, 0.012)
	var up := (sh.deck(-1.3, 0) - sh.deck(-1.9, 0)).normalized()
	b.text("trim", "POLICE", p, Vector3.LEFT, up, 0.24, blue, false,
		func(q: Vector3) -> Vector3: return Vector3(q.x, sh.deck(q.z, q.x / (sh.half(q.z) - sh.ins)).y + 0.007, q.z))
	# Light bar: blue left, red right
	var q := sh.roof(0.30, 0.0)
	b.box("trim", q + Vector3(-0.56, -0.02, -0.13), q + Vector3(0.56, 0.035, 0.13), BLACK)
	b.box("trim", q + Vector3(-0.13, 0.035, -0.11), q + Vector3(0.13, 0.11, 0.11), Color(0.75, 0.77, 0.8))
	b.box("siren", q + Vector3(-0.58, 0.035, -0.13), q + Vector3(-0.13, 0.12, 0.13), Color(0.04, 0.16, 1.0))
	b.box("siren", q + Vector3(0.13, 0.035, -0.13), q + Vector3(0.58, 0.12, 0.13), Color(1.0, 0.03, 0.04))


# ------------------------------------------------------------------ bus and train

## Hollow shell from a plan outline. segs[i] is the kind of wall between pts[i] and pts[i + 1]:
## w = window, p = pillar, d = open doorway, f = front screen (deep window).
static func _shell(b: _B, pts: PackedVector2Array, segs: Array[String], o: Dictionary) -> void:
	var inner_col: Color = o["inner"]
	var fl: float = o["floor"]
	var top: float = o["top"]
	var roof: float = o["roof"]
	var n := pts.size()
	var nrm: Array[Vector2] = []
	for i in n:
		var a := pts[(i + n - 1) % n]
		var e := pts[(i + 1) % n]
		var d := (e - a).normalized()
		var m := Vector2(d.y, -d.x)
		nrm.append(m if m.dot(pts[i]) > 0 else -m)
	var th := 0.06
	var P := func(i: int, y: float, ins: float) -> Vector3:
		var q: Vector2 = pts[i % n] - nrm[i % n] * ins
		return Vector3(q.x, y, q.y)
	for i in n:
		var j := i + 1
		var nn := nrm[i] + nrm[j % n]
		var out := Vector3(nn.x, 0, nn.y)
		var kind := segs[i]
		var y0: float = o["win0"]
		var y1: float = o["win1"]
		if kind == "f":
			y0 = o.get("front0", y0)
		elif kind == "d":
			y0 = fl
			y1 = o["door1"]
		var outer := func(ya: float, yb: float, surf: String, col: Color) -> void:
			b.quad(surf, P.call(i, ya, 0.0), P.call(j, ya, 0.0), P.call(j, yb, 0.0), P.call(i, yb, 0.0), out, col)
		var inside := func(ya: float, yb: float) -> void:
			if yb > ya:
				b.quad("inner", P.call(i, ya, th), P.call(j, ya, th), P.call(j, yb, th), P.call(i, yb, th), -out, inner_col)
		# Skirt, cut by the wheel arches
		var a2 := pts[i]
		var e2 := pts[j % n]
		var skirt0: float = o["skirt"]
		var low := y0 if kind != "p" else top
		if absf(a2.x - e2.x) < 0.01:
			var zs: Array[float] = [a2.y, e2.y]
			for ax: float in o.get("axles", []):
				for k in 13:
					var z: float = ax - cos(PI * k / 12.0) * (o["ar"] - 0.0005)
					zs.append(z)
				zs.append(ax - o["ar"] - 0.0005)
				zs.append(ax + o["ar"] + 0.0005)
			zs.sort()
			var lo := minf(a2.y, e2.y)
			var hi := maxf(a2.y, e2.y)
			var ya := func(z: float) -> float:
				for ax: float in o.get("axles", []):
					var q: float = o["ar"] * o["ar"] - (z - ax) * (z - ax)
					if q > 0:
						return maxf(skirt0, o["wr"] + sqrt(q))
				return skirt0
			for k in zs.size() - 1:
				var za := zs[k]
				var ze := zs[k + 1]
				if za < lo - 1e-5 or ze > hi + 1e-5 or ze - za < 1e-5:
					continue
				var h0: float = ya.call(za)
				var h1: float = ya.call(ze)
				b.quad("paint", Vector3(a2.x, h0, za), Vector3(a2.x, h1, ze), Vector3(a2.x, low, ze), Vector3(a2.x, low, za), out)
				if h0 > skirt0 + 0.01 or h1 > skirt0 + 0.01:
					var xi := a2.x - signf(a2.x) * 0.42
					b.quad("trim", Vector3(a2.x, h0, za), Vector3(a2.x, h1, ze), Vector3(xi, h1, ze), Vector3(xi, h0, za), Vector3(0, -1, (h1 - h0) * 100.0), BLACK)
					b.quad("trim", Vector3(xi, h0, za), Vector3(xi, h1, ze), Vector3(xi, skirt0, ze), Vector3(xi, skirt0, za), Vector3(a2.x, 0, 0), BLACK)
		else:
			outer.call(skirt0, low, "paint", Color.WHITE)
		if kind == "p":
			inside.call(fl, top)
		else:
			inside.call(fl, y0)
			outer.call(y1, top, "paint", Color.WHITE)
			inside.call(y1, top)
			if kind != "d":
				outer.call(y0, y1, "glass_clear", Color.WHITE)
				b.quad("trim", P.call(i, y0, 0.0), P.call(j, y0, 0.0), P.call(j, y0, th), P.call(i, y0, th), Vector3.UP, BLACK)
			b.quad("trim", P.call(i, y1, 0.0), P.call(j, y1, 0.0), P.call(j, y1, th), P.call(i, y1, th), Vector3.DOWN, BLACK)
			# Reveals only next to a pillar
			for q: Array in [[i, (i + n - 1) % n, j], [j, j % n, i]]:
				if segs[q[1]] == "p":
					var dir: Vector3 = P.call(q[2], 0.0, 0.0) - P.call(q[0], 0.0, 0.0)
					b.quad("trim", P.call(q[0], y0, 0.0), P.call(q[0], y0, th), P.call(q[0], y1, th), P.call(q[0], y1, 0.0), dir, BLACK)
		# Livery stripe
		if o.has("stripe") and kind != "d" and kind != "f":
			for st: Array in o["stripe"]:
				b.quad("trim", P.call(i, st[0], -0.004), P.call(j, st[0], -0.004), P.call(j, st[1], -0.004), P.call(i, st[1], -0.004), out, st[2])
		# Roof cove and roof
		var c := Vector3(0, roof, 0)
		var steps: Array[Vector2] = [Vector2(0, top), Vector2(0.05, lerpf(top, roof, 0.55)), Vector2(0.16, lerpf(top, roof, 0.88)), Vector2(0.36, roof)]
		for k in 3:
			b.quad("paint", P.call(i, steps[k].y, steps[k].x), P.call(j, steps[k].y, steps[k].x), P.call(j, steps[k + 1].y, steps[k + 1].x), P.call(i, steps[k + 1].y, steps[k + 1].x), out + Vector3(0, 0.6, 0))
		# Fan per half so that long roofs stay well shaped
		c.z = clampf((pts[i].y + pts[j % n].y) * 0.5, -absf(pts[0].y) + 1.2, absf(pts[0].y) - 1.2)
		b.quad("paint", P.call(i, roof, 0.36), P.call(j, roof, 0.36), Vector3(0, roof, clampf(pts[j % n].y, -o["rl"], o["rl"])), Vector3(0, roof, clampf(pts[i].y, -o["rl"], o["rl"])), Vector3.UP)
		b.quad("inner", P.call(i, top, th), P.call(j, top, th), Vector3(0, top + 0.02, clampf(pts[j % n].y, -o["rl"], o["rl"])), Vector3(0, top + 0.02, clampf(pts[i].y, -o["rl"], o["rl"])), Vector3.DOWN, inner_col)
		b.quad("inner", P.call(i, fl, th), P.call(j, fl, th), Vector3(0, fl, clampf(pts[j % n].y, -o["rl"], o["rl"])), Vector3(0, fl, clampf(pts[i].y, -o["rl"], o["rl"])), Vector3.UP, o["floor_col"])
		b.quad("trim", P.call(i, skirt0, 0.0), P.call(j, skirt0, 0.0), Vector3(0, skirt0, clampf(pts[j % n].y, -o["rl"], o["rl"])), Vector3(0, skirt0, clampf(pts[i].y, -o["rl"], o["rl"])), Vector3.DOWN, BLACK)


## Outline of a rounded rectangle. left/right = [[z, kind], ...]: wall kind that starts at z (z ascending, first = front corner end).
static func _outline(hw: float, hl: float, rad: float, bow: float, left: Array, right: Array, front: String, back: String) -> Array:
	var pts := PackedVector2Array()
	var segs: Array[String] = []
	# Front, from left to right
	var nf := 6
	for i in nf + 1:
		var x := lerpf(-hw + rad, hw - rad, float(i) / nf)
		pts.append(Vector2(x, -hl - bow * (1.0 - pow(x / (hw - rad), 2.0))))
		segs.append(front if i < nf else "p")
	for i in range(1, 3):
		var a := PI * 0.5 * i / 3.0
		pts.append(Vector2(hw - rad + sin(a) * rad, -hl + rad - cos(a) * rad))
		segs.append("p")
	for r: Array in right:
		pts.append(Vector2(hw, r[0]))
		segs.append(r[1])
	for i in range(0, 3):
		var a := PI * 0.5 * i / 3.0
		pts.append(Vector2(hw - rad + cos(a) * rad, hl - rad + sin(a) * rad))
		segs.append("p")
	for i in range(0, 4):
		var x := lerpf(hw - rad, -hw + rad, i / 3.0)
		pts.append(Vector2(x, hl))
		segs.append(back if i < 3 else "p")
	for i in range(1, 3):
		var a := PI * 0.5 * i / 3.0
		pts.append(Vector2(-hw + rad - sin(a) * rad, hl - rad + cos(a) * rad))
		segs.append("p")
	pts.append(Vector2(-hw, hl - rad))
	segs.append(left[-1][1])
	for i in range(left.size() - 1, 0, -1):
		pts.append(Vector2(-hw, left[i][0]))
		segs.append(left[i - 1][1])
	pts.append(Vector2(-hw, left[0][0]))
	segs.append("p")
	for i in range(1, 3):
		var a := PI * 0.5 * i / 3.0
		pts.append(Vector2(-hw + rad - cos(a) * rad, -hl + rad - sin(a) * rad))
		segs.append("p")
	return [pts, segs]


static func _seat(b: _B, p: Vector3, col: Color, fl: float) -> void:
	b.box("inner", Vector3(p.x - 0.205, p.y - 0.10, p.z - 0.22), Vector3(p.x + 0.205, p.y, p.z + 0.20), col)
	b.obox("inner", Vector3(p.x, p.y + 0.30, p.z + 0.25), Vector3(0.205, 0, 0), Vector3(0, 0.34, 0.05), Vector3(0, -0.006, 0.04), col)
	b.box("inner", Vector3(p.x - 0.205, p.y + 0.62, p.z + 0.25), Vector3(p.x + 0.205, p.y + 0.67, p.z + 0.35), Color(0.95, 0.72, 0.08))
	b.box("inner", Vector3(p.x - 0.03, fl, p.z - 0.05), Vector3(p.x + 0.03, p.y - 0.10, p.z + 0.05), Color(0.25, 0.25, 0.27))


static func _build_bus() -> _B:
	var b := _B.new()
	var hw := 1.275
	var hl := 5.5
	var rad := 0.22
	var pw := 0.09
	var left: Array = [[-hl + rad, "p"], [-5.05, "d"], [-3.85, "p"]]
	var right: Array = [[-hl + rad, "p"], [-5.12, "w"], [-3.85, "p"]]
	for arr: Array in [left, right]:
		for i in 6:
			var z := -3.85 + pw + i * 1.49
			arr.append([z, "w"])
			arr.append([z + 1.49 - pw, "p"])
	var ol := _outline(hw, hl, rad, 0.10, left, right, "f", "w")
	var o := {"skirt": 0.27, "floor": BUS_FLOOR, "win0": 1.22, "win1": 2.42, "front0": 0.98, "door1": 2.42, "top": 2.72, "roof": 3.0, "rl": 5.0,
		"inner": Color(0.80, 0.80, 0.76), "floor_col": Color(0.42, 0.44, 0.50), "axles": [BUS_AXLES.x, BUS_AXLES.y], "ar": 0.55, "wr": BUS_R,
		"stripe": [[1.10, 1.16, Color(0.95, 0.82, 0.55)]]}
	_shell(b, ol[0], ol[1], o)
	# Wheel boxes
	for z: float in [BUS_AXLES.x, BUS_AXLES.y]:
		for sg: float in [-1.0, 1.0]:
			# No outward face: it would hide the wheel
			var grey := Color(0.45, 0.46, 0.50)
			var xa := sg * 0.80
			var xb := sg * 1.21
			b.quad("inner", Vector3(xa, 1.08, z - 0.6), Vector3(xb, 1.08, z - 0.6), Vector3(xb, 1.08, z + 0.6), Vector3(xa, 1.08, z + 0.6), Vector3.UP, grey)
			b.quad("inner", Vector3(xa, BUS_FLOOR, z - 0.6), Vector3(xa, BUS_FLOOR, z + 0.6), Vector3(xa, 1.08, z + 0.6), Vector3(xa, 1.08, z - 0.6), Vector3(-sg, 0, 0), grey)
			for e: float in [-0.6, 0.6]:
				b.quad("inner", Vector3(xa, BUS_FLOOR, z + e), Vector3(xb, BUS_FLOOR, z + e), Vector3(xb, 1.08, z + e), Vector3(xa, 1.08, z + e), Vector3(0, 0, e), grey)
	for p: Vector3 in bus_seats():
		_seat(b, p, Color(0.28, 0.38, 0.75), 1.08 if p.y > 1.1 else BUS_FLOOR)
	# Grab poles and rails
	var yel := Color(0.98, 0.75, 0.05)
	for i in 5:
		var z := -3.2 + i * 1.72
		for sg: float in [-1.0, 1.0]:
			b.tube("inner", Vector3(sg * 0.34, BUS_FLOOR, z + 0.02), Vector3(sg * 0.34, 2.70, z + 0.02), 0.018, yel)
	for sg: float in [-1.0, 1.0]:
		b.tube("inner", Vector3(sg * 0.34, 2.45, -3.2), Vector3(sg * 0.34, 2.45, 4.9), 0.016, yel)
		b.box("glow", Vector3(sg * 0.62 - 0.09, 2.70, -4.6), Vector3(sg * 0.62 + 0.09, 2.715, 4.9), Color(1.0, 0.95, 0.82))
	# Driver cab
	var d := bus_driver_seat()
	_seat(b, d, Color(0.12, 0.12, 0.14), BUS_FLOOR)
	b.box("inner", Vector3(0.02, BUS_FLOOR, -5.36), Vector3(1.20, 1.10, -5.0), Color(0.12, 0.12, 0.13))
	b.box("inner", Vector3(0.20, BUS_FLOOR, -3.90), Vector3(1.21, 1.75, -3.86), Color(0.30, 0.31, 0.34))
	b.box("inner", Vector3(0.18, BUS_FLOOR, -4.75), Vector3(0.22, 1.25, -3.86), Color(0.30, 0.31, 0.34))
	b.box("inner", Vector3(0.08, 1.25, -4.75), Vector3(0.26, 1.50, -4.55), yel)
	b.disc("trim", Vector3(d.x, 1.24, -4.86), Vector3.RIGHT, Vector3(0, 0.5, -0.87), 0.24, Vector3(0, 0.87, 0.5), BLACK, 0.20, 16)
	b.disc("trim", Vector3(d.x, 1.24, -4.86), Vector3.RIGHT, Vector3(0, 0.5, -0.87), 0.24, Vector3(0, -0.87, -0.5), BLACK, 0.20, 16)
	# Destination signs: LED dots on black
	b.box("trim", Vector3(-0.92, 2.44, -5.62), Vector3(0.92, 2.78, -5.40), BLACK)
	b.text("glow", "N7 SUBURBS", Vector3(0, 2.61, -5.624), Vector3.LEFT, Vector3.UP, 0.21, Color(1.0, 0.55, 0.05), true)
	b.box("trim", Vector3(-1.285, 2.44, -3.62), Vector3(-1.23, 2.70, -2.42), BLACK)
	b.text("glow", "N7 SUBURBS", Vector3(-1.289, 2.57, -3.02), Vector3(0, 0, 1), Vector3.UP, 0.13, Color(1.0, 0.55, 0.05), true)
	b.box("trim", Vector3(-0.32, 2.44, 5.46), Vector3(0.32, 2.72, 5.52), BLACK)
	b.text("glow", "N7", Vector3(0, 2.58, 5.524), Vector3.RIGHT, Vector3.UP, 0.19, Color(1.0, 0.55, 0.05), true)
	# Front: bumper, lamps, plate, mirrors
	b.box("trim", Vector3(-1.16, 0.24, -5.66), Vector3(1.16, 0.46, -5.30), DARK)
	b.box("trim", Vector3(-0.27, 0.30, -5.685), Vector3(0.27, 0.42, -5.65), Color(0.92, 0.92, 0.90))
	b.text("trim", "BN26 BUS", Vector3(0, 0.36, -5.688), Vector3.LEFT, Vector3.UP, 0.075, Color(0.01, 0.01, 0.01))
	b.box("trim", Vector3(-0.5, 0.60, -5.62), Vector3(0.5, 0.78, -5.40), BLACK)
	for sg: float in [-1.0, 1.0]:
		b.box("trim", Vector3(sg * 0.86 - 0.22, 0.56, -5.60), Vector3(sg * 0.86 + 0.22, 0.80, -5.38), BLACK)
		b.disc("head", Vector3(sg * 0.95, 0.68, -5.605), Vector3.RIGHT, Vector3.UP, 0.09, Vector3.FORWARD, Color(1, 0.97, 0.9))
		b.disc("head", Vector3(sg * 0.74, 0.68, -5.605), Vector3.RIGHT, Vector3.UP, 0.07, Vector3.FORWARD, Color(1, 0.97, 0.9))
		b.box("trim", Vector3(sg * 1.40 - 0.10, 1.75, -5.62), Vector3(sg * 1.40 + 0.10, 2.15, -5.54), BLACK)
		b.tube("trim", Vector3(sg * 1.38, 2.12, -5.58), Vector3(sg * 1.16, 2.52, -5.40), 0.02, BLACK)
		b.box("tail", Vector3(sg * 1.08 - 0.09, 0.62, 5.45), Vector3(sg * 1.08 + 0.09, 0.98, 5.515), Color(1, 0.02, 0.02))
		b.box("trim", Vector3(sg * 1.08 - 0.09, 1.00, 5.45), Vector3(sg * 1.08 + 0.09, 1.10, 5.515), AMBER)
	b.box("trim", Vector3(-1.10, 0.26, 5.40), Vector3(1.10, 0.48, 5.56), DARK)
	for i in 5:
		b.box("trim", Vector3(-0.7, 0.60 + i * 0.09, 5.49), Vector3(0.7, 0.64 + i * 0.09, 5.51), BLACK)
	b.box("trim", Vector3(-0.27, 0.31, 5.55), Vector3(0.27, 0.43, 5.575), Color(0.95, 0.74, 0.05))
	b.text("trim", "BN26 BUS", Vector3(0, 0.37, 5.579), Vector3.RIGHT, Vector3.UP, 0.075, Color(0.01, 0.01, 0.01))
	return b


static func _build_bus_doors() -> _B:
	var b := _B.new()
	for i in 2:
		var z0 := -5.03 + i * 0.595
		var z1 := z0 + 0.575
		var x0 := -1.27
		var x1 := -1.23
		b.box("trim", Vector3(x0, BUS_FLOOR, z0), Vector3(x1, 0.50, z1), BLACK)
		b.box("trim", Vector3(x0, 2.32, z0), Vector3(x1, 2.41, z1), BLACK)
		b.box("trim", Vector3(x0, 0.50, z0), Vector3(x1, 2.32, z0 + 0.05), BLACK)
		b.box("trim", Vector3(x0, 0.50, z1 - 0.05), Vector3(x1, 2.32, z1), BLACK)
		b.quad("glass_clear", Vector3(-1.25, 0.5, z0 + 0.05), Vector3(-1.25, 0.5, z1 - 0.05), Vector3(-1.25, 2.32, z1 - 0.05), Vector3(-1.25, 2.32, z0 + 0.05), Vector3.LEFT)
	return b


static func _build_train(cab: bool) -> _B:
	var b := _B.new()
	var hw := 1.4
	var hl := 9.0
	var rad := 0.30 if cab else 0.12
	var d0 := TRAIN_DOORS[0]
	var d1 := TRAIN_DOORS[1]
	var side: Array = [[-hl + rad, "p"]]
	if cab:
		side.append_array([[-8.45, "w"], [-7.75, "p"], [-7.05, "w"], [-5.0, "p"]])
	else:
		side.append_array([[-7.9, "w"], [-5.0, "p"]])
	side.append_array([[d0 - 0.8, "d"], [d0 + 0.8, "p"], [-2.6, "w"], [-0.05, "p"], [0.05, "w"], [2.6, "p"], [d1 - 0.8, "d"], [d1 + 0.8, "p"], [5.0, "w"], [7.9, "p"]])
	var ol := _outline(hw, hl, rad, 0.18 if cab else 0.0, side, side, "f" if cab else "p", "p")
	var blue := Color(0.03, 0.12, 0.45)
	var red := Color(0.75, 0.04, 0.05)
	_shell(b, ol[0], ol[1], {"skirt": 0.82, "floor": TRAIN_FLOOR, "win0": 1.80, "win1": 2.82, "front0": 1.95, "door1": 3.02, "top": 3.12, "roof": 3.4, "rl": 8.5,
		"inner": Color(0.84, 0.84, 0.80), "floor_col": Color(0.46, 0.47, 0.52), "stripe": [[0.83, 1.05, blue], [1.62, 1.68, red]]})
	# Door leaves slid open against the outside wall, next to the gaps
	for dz: float in TRAIN_DOORS:
		for sg: float in [-1.0, 1.0]:
			for e: float in [-1.0, 1.0]:
				var c := Vector3(sg * 1.425, 0, dz + e * 1.18)
				b.box("trim", Vector3(c.x - 0.015, 1.02, c.z - 0.37), Vector3(c.x + 0.015, 1.80, c.z + 0.37), red)
				b.box("trim", Vector3(c.x - 0.015, 2.80, c.z - 0.37), Vector3(c.x + 0.015, 3.02, c.z + 0.37), red)
				b.box("trim", Vector3(c.x - 0.015, 1.80, c.z - 0.37), Vector3(c.x + 0.015, 2.80, c.z + 0.37), BLACK)
			b.box("inner", Vector3(minf(sg * 1.02, sg * 1.40), 1.0, dz - 0.8), Vector3(maxf(sg * 1.02, sg * 1.40), 1.006, dz + 0.8), Color(0.95, 0.78, 0.05))
			b.box("trim", Vector3(sg * 1.40 - 0.03, 3.03, dz - 0.95), Vector3(sg * 1.40 + 0.03, 3.09, dz + 0.95), DARK)
	# Seats along the walls
	var cloth := Color(0.24, 0.40, 0.78)
	var runs: Array[Vector2] = [Vector2(-2.85, 2.85), Vector2(5.06, 7.36), Vector2(-7.36, -5.06)]
	for sg: float in [-1.0, 1.0]:
		for r: Vector2 in runs:
			b.box("inner", Vector3(minf(sg * 0.80, sg * 1.33), 1.34, r.x), Vector3(maxf(sg * 0.80, sg * 1.33), 1.45, r.y), cloth)
			b.box("inner", Vector3(minf(sg * 1.24, sg * 1.34), 1.45, r.x), Vector3(maxf(sg * 1.24, sg * 1.34), 1.84, r.y), cloth)
			b.box("inner", Vector3(minf(sg * 0.95, sg * 1.33), TRAIN_FLOOR, r.x), Vector3(maxf(sg * 0.95, sg * 1.33), 1.34, r.y), Color(0.35, 0.36, 0.40))
			var k := int(roundf((r.y - r.x) / 0.57))
			for i in range(1, k):
				var z := lerpf(r.x, r.y, float(i) / k)
				b.box("inner", Vector3(minf(sg * 0.80, sg * 1.30), 1.45, z - 0.015), Vector3(maxf(sg * 0.80, sg * 1.30), 1.60, z + 0.015), Color(0.90, 0.35, 0.25))
			for z: float in [r.x, r.y]:
				b.box("inner", Vector3(minf(sg * 0.82, sg * 1.34), 1.0, z - 0.015), Vector3(maxf(sg * 0.82, sg * 1.34), 2.1, z + 0.015), Color(0.65, 0.70, 0.75))
				b.tube("inner", Vector3(sg * 0.80, 1.0, z), Vector3(sg * 0.80, 3.12, z), 0.02, Color(0.98, 0.75, 0.05))
	for z: float in [-6.2, -3.8, -1.4, 1.4, 3.8, 6.2]:
		b.tube("inner", Vector3(0, 1.0, z), Vector3(0, 3.13, z), 0.02, Color(0.98, 0.75, 0.05))
	for sg: float in [-1.0, 1.0]:
		b.tube("inner", Vector3(sg * 0.72, 2.92, -7.4), Vector3(sg * 0.72, 2.92, 8.6), 0.017, Color(0.98, 0.75, 0.05))
		b.box("glow", Vector3(sg * 0.40 - 0.10, 3.10, -7.4), Vector3(sg * 0.40 + 0.10, 3.118, 8.5), Color(1.0, 0.97, 0.88))
		# Adverts above the windows
		for i in 7:
			var z := -2.2 + i * 0.72
			b.box("inner", Vector3(minf(sg * 1.32, sg * 1.338), 2.86, z - 0.31), Vector3(maxf(sg * 1.32, sg * 1.338), 3.08, z + 0.31), Color.from_hsv(fmod(i * 0.37, 1.0), 0.6, 0.9))
	# End doors
	for e: float in ([1.0] if cab else [-1.0, 1.0]):
		b.box("inner", Vector3(-0.42, 1.0, e * 8.92 - 0.01), Vector3(0.42, 3.0, e * 8.92 + 0.01), Color(0.55, 0.57, 0.62))
		b.box("inner", Vector3(-0.27, 1.95, e * 8.905 - 0.01), Vector3(0.27, 2.75, e * 8.905 + 0.01), Color(0.05, 0.06, 0.08))
		b.box("trim", Vector3(-0.42, 0.95, e * 9.0 - 0.03), Vector3(0.42, 3.0, e * 9.0 + 0.03), DARK)
		b.box("trim", Vector3(-0.15, 0.62, e * 9.15 - 0.22), Vector3(0.15, 0.80, e * 9.15 + 0.12), DARK)
	# Bogies
	for z: float in [-6.2, 6.2]:
		b.box("trim", Vector3(-1.05, 0.42, z - 1.35), Vector3(1.05, 0.70, z + 1.35), DARK)
		for wz: float in [z - 0.95, z + 0.95]:
			b.tube("trim", Vector3(-0.80, 0.42, wz), Vector3(-0.66, 0.42, wz), 0.42, Color(0.32, 0.30, 0.29), 18)
			b.tube("trim", Vector3(0.66, 0.42, wz), Vector3(0.80, 0.42, wz), 0.42, Color(0.32, 0.30, 0.29), 18)
			b.tube("trim", Vector3(-1.12, 0.42, wz), Vector3(1.12, 0.42, wz), 0.09, Color(0.2, 0.2, 0.2), 8)
	b.box("trim", Vector3(-1.1, 0.38, -3.6), Vector3(1.1, 0.83, -0.6), DARK)
	b.box("trim", Vector3(-1.1, 0.45, 0.4), Vector3(1.1, 0.83, 3.4), DARK)
	if cab:
		# Bulkhead, desk, seat
		b.box("inner", Vector3(-1.34, 1.0, -7.62), Vector3(1.34, 3.12, -7.56), Color(0.70, 0.72, 0.74))
		b.box("inner", Vector3(-0.40, 1.0, -7.55), Vector3(0.40, 2.95, -7.54), Color(0.45, 0.48, 0.55))
		b.box("inner", Vector3(-1.25, 1.0, -8.75), Vector3(1.25, 1.85, -8.35), Color(0.14, 0.15, 0.17))
		_seat(b, Vector3(0, 1.55, -7.95), Color(0.12, 0.12, 0.14), 1.0)
		# Yellow front, black screen surround, lamps, sign
		for i in 6:
			var x0 := lerpf(-1.1, 1.1, i / 6.0)
			var x1 := lerpf(-1.1, 1.1, (i + 1) / 6.0)
			var f := func(x: float, y: float) -> Vector3: return Vector3(x, y, -9.012 - 0.18 * (1.0 - pow(x / 1.1, 2.0)))
			b.quad("trim", f.call(x0, 1.05), f.call(x1, 1.05), f.call(x1, 1.90), f.call(x0, 1.90), Vector3.FORWARD, Color(0.95, 0.74, 0.04))
			b.quad("trim", f.call(x0, 2.82), f.call(x1, 2.82), f.call(x1, 3.12), f.call(x0, 3.12), Vector3.FORWARD, BLACK)
		b.text("glow", "N7 SUBURBS", Vector3(0, 2.97, -9.21), Vector3.LEFT, Vector3.UP, 0.17, Color(1.0, 0.55, 0.05), true)
		for sg: float in [-1.0, 1.0]:
			b.box("trim", Vector3(sg * 0.80 - 0.24, 1.14, -9.17), Vector3(sg * 0.80 + 0.24, 1.38, -8.95), BLACK)
			b.disc("head", Vector3(sg * 0.70, 1.26, -9.175), Vector3.RIGHT, Vector3.UP, 0.09, Vector3.FORWARD, Color(1, 0.97, 0.9))
			b.disc("tail", Vector3(sg * 0.92, 1.26, -9.175), Vector3.RIGHT, Vector3.UP, 0.06, Vector3.FORWARD, Color(1, 0.02, 0.02))
		b.box("trim", Vector3(-0.15, 0.62, -9.35), Vector3(0.15, 0.80, -8.9), DARK)
	return b
