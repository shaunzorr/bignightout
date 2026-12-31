class_name Landmarks
extends RefCounted
## Bridges, seafront pier, lighthouse, hill top, docks, castle, clock tower, church, police, hospital, marina.
## Footprints are in tools/world/landmarks.json. Kit (geometry helper) is used by Venues and Railway as well.

const WARM := Color(1.0, 0.68, 0.36)
const COOL := Color(0.85, 0.93, 1.0)
const PINK := Color(1.0, 0.1, 0.42)
const CYAN := Color(0.08, 0.75, 1.0)
const NEON: Array[Color] = [Color(1, 0.12, 0.45), Color(0.1, 0.8, 1), Color(1, 0.55, 0.1), Color(0.35, 1, 0.35), Color(0.7, 0.25, 1)]

const UP_ := Vector2(-1, 0)          # pen up
const STROKES := {
	"B": [Vector2(0, 0), Vector2(0, 1), Vector2(0.75, 1), Vector2(1, 0.88), Vector2(1, 0.65), Vector2(0.75, 0.53), Vector2(0, 0.53), UP_, Vector2(0.75, 0.53), Vector2(1, 0.4), Vector2(1, 0.13), Vector2(0.75, 0), Vector2(0, 0)],
	"E": [Vector2(1, 1), Vector2(0, 1), Vector2(0, 0), Vector2(1, 0), UP_, Vector2(0, 0.52), Vector2(0.8, 0.52)],
	"A": [Vector2(0, 0), Vector2(0.5, 1), Vector2(1, 0), UP_, Vector2(0.2, 0.32), Vector2(0.8, 0.32)],
	"C": [Vector2(1, 0.8), Vector2(0.8, 1), Vector2(0.2, 1), Vector2(0, 0.8), Vector2(0, 0.2), Vector2(0.2, 0), Vector2(0.8, 0), Vector2(1, 0.2)],
	"O": [Vector2(0.2, 1), Vector2(0.8, 1), Vector2(1, 0.8), Vector2(1, 0.2), Vector2(0.8, 0), Vector2(0.2, 0), Vector2(0, 0.2), Vector2(0, 0.8), Vector2(0.2, 1)],
	"N": [Vector2(0, 0), Vector2(0, 1), Vector2(1, 0), Vector2(1, 1)],
	"H": [Vector2(0, 0), Vector2(0, 1), UP_, Vector2(1, 0), Vector2(1, 1), UP_, Vector2(0, 0.52), Vector2(1, 0.52)],
	"I": [Vector2(0.5, 0), Vector2(0.5, 1)],
	"L": [Vector2(0, 1), Vector2(0, 0), Vector2(1, 0)],
}

static var led: ShaderMaterial       # COLOR, UV2.x = phase, UV2.y = speed: running light. UV2.y < 0: slow colour cycle.
static var beam_mat: ShaderMaterial  # soft light shaft, UV.y = 0 at the lamp


static func setup() -> void:
	Mats.setup()
	if led != null:
		return
	led = ShaderMaterial.new()
	led.shader = Shader.new()
	led.shader.code = """shader_type spatial;
render_mode unshaded, cull_disabled;
void fragment() {
	vec3 c = COLOR.rgb;
	float k;
	if (UV2.y < 0.0) {
		c = 0.5 + 0.5 * cos(6.283 * (UV2.x - TIME * 0.05 + vec3(0.0, 0.62, 0.33)));
		c = pow(c, vec3(2.2));
		k = 1.9 + 0.5 * sin(TIME * 0.8 - UV2.x * 12.0);
	} else {
		float f = fract(UV2.x - TIME * UV2.y);
		k = 0.25 + 2.6 * smoothstep(0.55, 0.45, f) * smoothstep(0.0, 0.08, f);
	}
	ALBEDO = c * k;
}"""
	beam_mat = ShaderMaterial.new()
	beam_mat.shader = Shader.new()
	beam_mat.shader.code = """shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
void fragment() {
	float rim = abs(dot(NORMAL, VIEW));
	ALBEDO = COLOR.rgb;
	ALPHA = pow(1.0 - UV.y, 1.6) * rim * rim * COLOR.a;
}"""


## Turns slowly around a local axis. Stops when the camera is far away.
class Spin extends Node3D:
	var axis := Vector3.UP
	var speed := 0.5
	var reach := 1400.0
	var level: Array[Node3D] = []     # children that stay upright
	var _wait := 0.0
	var _on := true

	func _process(delta: float) -> void:
		_wait -= delta
		if _wait <= 0.0:
			_wait = 0.5
			var cam := get_viewport().get_camera_3d()
			_on = cam != null and cam.global_position.distance_squared_to(global_position) < reach * reach
		if not _on:
			return
		rotate_object_local(axis, speed * delta)
		if not level.is_empty():
			var inv := basis.inverse()
			for n in level:
				n.basis = inv


## Frames along a curve for sweeps: position, left direction, metres.
class Path extends RefCounted:
	var p := PackedVector3Array()
	var l := PackedVector3Array()
	var s := PackedFloat32Array()

	func add(pos: Vector3, left: Vector3, m: float) -> void:
		p.append(pos); l.append(left); s.append(m)

	func at(k: int, o: Vector2) -> Vector3:
		return p[k] + l[k] * o.x + Vector3(0, o.y, 0)


## Geometry helper. Local space of `root`; `m` is the current sub-frame. b = big shapes, d = details (hidden far away).
class Kit extends RefCounted:
	var root: Node3D
	var body: StaticBody3D
	var xf := Transform3D.IDENTITY
	var m := Transform3D.IDENTITY
	var b := MeshBin.new()
	var d := MeshBin.new()
	var tris := PackedVector3Array()
	var rng := RandomNumberGenerator.new()

	func _init(parent: Node3D, body_: StaticBody3D, title: String, at_xf := Transform3D.IDENTITY) -> void:
		root = Node3D.new()
		root.name = title.validate_node_name()
		root.transform = at_xf
		parent.add_child(root)
		body = body_
		xf = at_xf
		rng.seed = hash(title)

	func at(pos := Vector3.ZERO, yaw := 0.0) -> Kit:
		m = Transform3D(Basis(Vector3.UP, yaw), pos)
		return self

	# Collision.
	func shape(c: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
		var s := BoxShape3D.new()
		s.size = size
		add_shape(s, m * Transform3D(basis, c))

	func add_shape(s: Shape3D, local: Transform3D) -> void:
		var c := CollisionShape3D.new()
		c.shape = s
		c.transform = xf * local
		body.add_child(c)

	## Collision for a walkable slope: its top goes through a and e.
	func ramp(a: Vector3, e: Vector3, w: float, t := 0.3) -> void:
		var bas := Basis.looking_at((e - a).normalized())
		shape((a + e) * 0.5 - bas.y * t * 0.5, Vector3(w, t, a.distance_to(e)), bas)

	func pillar(base: Vector3, r: float, h: float) -> void:
		var s := CylinderShape3D.new()
		s.radius = r
		s.height = h
		add_shape(s, m * Transform3D(Basis.IDENTITY, base + Vector3(0, h * 0.5, 0)))

	# Boxes.
	func box(mat: Material, c: Vector3, size: Vector3, col := Color.WHITE, extra := Vector2.ZERO) -> void:
		b.box(mat, m * Transform3D(Basis.IDENTITY, c), size, col, extra, true)
		shape(c, size)

	func vis(mat: Material, c: Vector3, size: Vector3, col := Color.WHITE, extra := Vector2.ZERO) -> void:
		b.box(mat, m * Transform3D(Basis.IDENTITY, c), size, col, extra, true)

	func deco(mat: Material, c: Vector3, size: Vector3, col := Color.WHITE, extra := Vector2.ZERO, yaw := 0.0) -> void:
		d.box(mat, m * Transform3D(Basis(Vector3.UP, yaw), c), size, col, extra, true)

	func beam(mat: Material, a: Vector3, e: Vector3, w: float, h: float, col := Color.WHITE, solid := false, bin: MeshBin = null, extra := Vector2.ZERO) -> void:
		var v := e - a
		var len := v.length()
		if len < 0.001:
			return
		var bas := Basis.looking_at(v / len, Vector3.UP if absf(v.y) < len * 0.99 else Vector3.RIGHT)
		var t := Transform3D(bas, (a + e) * 0.5)
		(bin if bin else b).box(mat, m * t, Vector3(w, h, len), col, extra, true)
		if solid:
			shape(t.origin, Vector3(w, h, len), bas)

	# Free quads. Corners: bottom-left, top-left, top-right, bottom-right seen from the front.
	func raw(mat: Material, p: Array, uv: Array, col := Color.WHITE, solid := false, bin: MeshBin = null, extra := Vector2.ZERO, nor := []) -> void:
		var k := (bin if bin else b)._bucket(mat)
		var o := k.v.size()
		var w := []
		for q: Vector3 in p:
			w.append(m * q)
		var n: Vector3 = (w[2] - w[0]).cross(w[1] - w[3]).normalized()
		for i in 4:
			k.v.append(w[i]); k.uv.append(uv[i]); k.c.append(col); k.uv2.append(extra)
			k.n.append(n if nor.is_empty() else (m.basis * (nor[i] as Vector3)).normalized())
		for i: int in [0, 1, 2, 0, 2, 3]:
			k.i.append(o + i)
			if solid:
				tris.append(w[i])

	func quad(mat: Material, bl: Vector3, tl: Vector3, tr: Vector3, br: Vector3, col := Color.WHITE, solid := false, bin: MeshBin = null, extra := Vector2.ZERO) -> void:
		var u := (br - bl).length()
		var v := (tl - bl).length()
		raw(mat, [bl, tl, tr, br], [Vector2.ZERO, Vector2(0, v), Vector2((tr - tl).length(), v), Vector2(u, 0)], col, solid, bin, extra)

	func floor(mat: Material, x0: float, z0: float, x1: float, z1: float, y: float, col := Color.WHITE, solid := false, extra := Vector2.ZERO) -> void:
		raw(mat, [Vector3(x0, y, z1), Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1)], [Vector2(x0, z1), Vector2(x0, z0), Vector2(x1, z0), Vector2(x1, z1)], col, solid, b, extra)

	func tri(mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, col := Color.WHITE, solid := false) -> void:
		b.tri(mat, m * p0, m * p1, m * p2, col)
		if solid:
			tris.append_array([m * p0, m * p2, m * p1])

	## Surface of revolution. prof: Vector2(radius, y) from bottom to top.
	func lathe(mat: Material, base: Vector3, prof: Array, col := Color.WHITE, sides := 12, bin: MeshBin = null, extra := Vector2.ZERO, smooth := true, turn := 0.0) -> void:
		var tgt := bin if bin else b
		var run := 0.0
		for k in prof.size() - 1:
			var p: Vector2 = prof[k]
			var q: Vector2 = prof[k + 1]
			var sl := q - p
			var ln := sl.length()
			if ln < 0.0001:
				continue
			for i in sides:
				var a0 := TAU * i / sides + turn
				var a1 := TAU * (i + 1) / sides + turn
				var d0 := Vector3(cos(a0), 0, -sin(a0))
				var d1 := Vector3(cos(a1), 0, -sin(a1))
				var rm := maxf(p.x, q.x)
				var u0 := rm * a0
				var u1 := rm * a1
				var up := Vector3(0, -sl.x / ln, 0)
				var n0 := d0 * (sl.y / ln) + up
				var n1 := d1 * (sl.y / ln) + up
				if not smooth:
					n0 = (n0 + n1).normalized(); n1 = n0
				raw(mat, [base + d0 * p.x + Vector3(0, p.y, 0), base + d0 * q.x + Vector3(0, q.y, 0), base + d1 * q.x + Vector3(0, q.y, 0), base + d1 * p.x + Vector3(0, p.y, 0)],
					[Vector2(u0, run), Vector2(u0, run + ln), Vector2(u1, run + ln), Vector2(u1, run)], col, false, tgt, extra, [n0, n0, n1, n1])
			run += ln

	func cyl(mat: Material, base: Vector3, r0: float, r1: float, h: float, col := Color.WHITE, sides := 10, bin: MeshBin = null, extra := Vector2.ZERO) -> void:
		lathe(mat, base, [Vector2(r0, 0), Vector2(r1, h), Vector2(0, h)], col, sides, bin, extra)

	func ball(mat: Material, c: Vector3, r: float, col := Color.WHITE, sides := 8, bin: MeshBin = null, extra := Vector2.ZERO) -> void:
		var prof := []
		var rings := maxi(3, sides / 2)
		for k in rings + 1:
			var a := PI * k / rings - PI * 0.5
			prof.append(Vector2(cos(a) * r, sin(a) * r))
		lathe(mat, c, prof, col, sides, bin, extra)

	## Extrudes a profile (x = to the left, y = up) along a path, from frame i0 to i1.
	func sweep(mat: Material, path: Path, prof: Array, col := Color.WHITE, solid := false, bin: MeshBin = null, i0 := 0, i1 := -1) -> void:
		if i1 < 0:
			i1 = path.p.size() - 1
		for i in range(i0, i1):
			var v := 0.0
			for k in prof.size() - 1:
				var a: Vector2 = prof[k]
				var c: Vector2 = prof[k + 1]
				var w := a.distance_to(c)
				raw(mat, [path.at(i, a), path.at(i, c), path.at(i + 1, c), path.at(i + 1, a)],
					[Vector2(path.s[i], v), Vector2(path.s[i], v + w), Vector2(path.s[i + 1], v + w), Vector2(path.s[i + 1], v)], col, solid, bin)
				v += w

	## Collision boxes that follow a path: offset x, height range y0..y1, thickness t.
	func rail_shapes(path: Path, off: float, y0: float, y1: float, t: float, step := 2, i0 := 0, i1 := -1) -> void:
		if i1 < 0:
			i1 = path.p.size() - 1
		var i := i0
		while i < i1:
			var j := mini(i + step, i1)
			var a := path.at(i, Vector2(off, (y0 + y1) * 0.5))
			var e := path.at(j, Vector2(off, (y0 + y1) * 0.5))
			shape((a + e) * 0.5, Vector3(t, y1 - y0, a.distance_to(e) + t * 0.5), Basis.looking_at(e - a))
			i = j

	## Wall along x (x0..x1), thickness z0..z1, from y0 to top, with an arched opening ox0..ox1.
	func arch(mat: Material, x0: float, x1: float, ox0: float, ox1: float, y0: float, spring: float, rise: float, top: float, z0: float, z1: float, col := Color.WHITE, gothic := false, solid := true, inner: Material = null) -> void:
		var n := 10
		var oc := (ox0 + ox1) * 0.5
		var hw := (ox1 - ox0) * 0.5
		var cur: Array[Vector2] = []
		for k in n + 1:
			var u := -cos(PI * k / n)
			var f := sqrt(maxf(4.0 - pow(1.0 + absf(u), 2.0), 0.0)) / sqrt(3.0) if gothic else sqrt(maxf(1.0 - u * u, 0.0))
			cur.append(Vector2(oc + u * hw, spring + rise * f))
		if inner == null:
			inner = mat
		for side in 2:
			var z := z1 if side == 0 else z0
			var pieces := [[Vector2(x0, y0), Vector2(ox0, y0), Vector2(ox0, top), Vector2(x0, top)], [Vector2(ox1, y0), Vector2(x1, y0), Vector2(x1, top), Vector2(ox1, top)]]
			for k in n:
				pieces.append([cur[k], cur[k + 1], Vector2(cur[k + 1].x, top), Vector2(cur[k].x, top)])
			for q: Array in pieces:   # bl, br, tr, tl
				var o: Array = [q[0], q[3], q[2], q[1]] if side == 0 else [q[1], q[2], q[3], q[0]]
				var ps := []
				var us := []
				for v: Vector2 in o:
					ps.append(Vector3(v.x, v.y, z)); us.append(v)
				raw(mat, ps, us, col)
		quad(inner, Vector3(ox0, y0, z1), Vector3(ox0, spring, z1), Vector3(ox0, spring, z0), Vector3(ox0, y0, z0), col)
		quad(inner, Vector3(ox1, y0, z0), Vector3(ox1, spring, z0), Vector3(ox1, spring, z1), Vector3(ox1, y0, z1), col)
		for k in n:
			quad(inner, Vector3(cur[k].x, cur[k].y, z1), Vector3(cur[k + 1].x, cur[k + 1].y, z1), Vector3(cur[k + 1].x, cur[k + 1].y, z0), Vector3(cur[k].x, cur[k].y, z0), col)
		quad(mat, Vector3(x0, y0, z0), Vector3(x0, top, z0), Vector3(x0, top, z1), Vector3(x0, y0, z1), col)
		quad(mat, Vector3(x1, y0, z1), Vector3(x1, top, z1), Vector3(x1, top, z0), Vector3(x1, y0, z0), col)
		quad(mat, Vector3(x0, top, z1), Vector3(x0, top, z0), Vector3(x1, top, z0), Vector3(x1, top, z1), col)
		if solid:
			var zc := (z0 + z1) * 0.5
			var t := z1 - z0
			for q: Vector2 in [Vector2(x0, ox0), Vector2(ox1, x1)]:
				if q.y - q.x > 0.05:
					shape(Vector3((q.x + q.y) * 0.5, (y0 + top) * 0.5, zc), Vector3(q.y - q.x, top - y0, t))
			var lo := spring + rise * 0.8
			if top - lo > 0.05:
				shape(Vector3(oc, (lo + top) * 0.5, zc), Vector3(hw * 2.0, top - lo, t))

	## Pyramid or hip roof on a rectangle. ridge = length of the ridge along x.
	func hip(mat: Material, c: Vector3, w: float, dd: float, h: float, ridge := 0.0, col := Color.WHITE) -> void:
		var x := w * 0.5
		var z := dd * 0.5
		var r := ridge * 0.5
		var a := c + Vector3(-x, 0, z); var e := c + Vector3(x, 0, z); var f := c + Vector3(x, 0, -z); var g := c + Vector3(-x, 0, -z)
		var t0 := c + Vector3(-r, h, 0); var t1 := c + Vector3(r, h, 0)
		quad(mat, a, t0, t1, e, col)
		quad(mat, f, t1, t0, g, col)
		quad(mat, e, t1, t1, f, col)
		quad(mat, g, t0, t0, a, col)

	func gable(mat: Material, wall: Material, c: Vector3, yaw: float, w: float, dd: float, h: float, over: float, col := Color.WHITE, wall_col := Color.WHITE) -> void:
		b.gable(mat, wall, m * Transform3D(Basis(Vector3.UP, yaw), c), w, dd, h, over, col, wall_col, Vector2(0, 4))

	## Window on a wall that faces +z of the frame. lit.a = 0: dark glass.
	func window(c: Vector3, w: float, h: float, lit: Color, frame := Color(0.75, 0.73, 0.68), bars := 1, cross := 1, sill := true) -> void:
		var z := c.z + 0.03
		var on := lit.a > 0.0
		quad(Mats.glow if on else Mats.metal, Vector3(c.x - w * 0.5, c.y - h * 0.5, z), Vector3(c.x - w * 0.5, c.y + h * 0.5, z), Vector3(c.x + w * 0.5, c.y + h * 0.5, z), Vector3(c.x + w * 0.5, c.y - h * 0.5, z), lit if on else Color(0.05, 0.06, 0.08))
		for s: float in [-1.0, 1.0]:
			deco(Mats.flat, c + Vector3(s * w * 0.5, 0, 0.04), Vector3(0.09, h + 0.09, 0.12), frame)
			deco(Mats.flat, c + Vector3(0, s * h * 0.5, 0.04), Vector3(w, 0.09, 0.12), frame)
		for k in bars:
			deco(Mats.flat, c + Vector3(-w * 0.5 + w * (k + 1) / (bars + 1), 0, 0.05), Vector3(0.05, h, 0.05), frame)
		for k in cross:
			deco(Mats.flat, c + Vector3(0, -h * 0.5 + h * (k + 1) / (cross + 1), 0.05), Vector3(w, 0.05, 0.05), frame)
		if sill:
			deco(Mats.flat, c + Vector3(0, -h * 0.5 - 0.1, 0.12), Vector3(w + 0.3, 0.12, 0.3), frame * 0.85)

	# Lights and text. Positions are in the current frame.
	func text(t: String, pos: Vector3, size: float, col: Color, energy := 2.0, dist := 200.0, yaw := 0.0, outline := 0) -> Label3D:
		var l := Label3D.new()
		l.text = t
		l.font_size = 96
		l.pixel_size = size / 96.0
		l.outline_size = outline
		l.outline_modulate = Color(0.02, 0.02, 0.03)
		l.modulate = Color(col.r * energy, col.g * energy, col.b * energy)
		l.transform = m * Transform3D(Basis(Vector3.UP, yaw), pos)
		l.double_sided = false
		l.visibility_range_end = dist
		root.add_child(l)
		return l

	## Block letter made of flat boards, w x h, origin at the middle of the bottom.
	func board_letter(ch: String, w: float, h: float, t: float, mat: Material, col := Color.WHITE) -> void:
		var prev := Vector2.INF
		for v: Vector2 in STROKES.get(ch, []):
			if v.x < 0.0:
				prev = Vector2.INF
				continue
			if prev != Vector2.INF:
				var a := Vector3((prev.x - 0.5) * (w - t), t * 0.5 + prev.y * (h - t), 0)
				var e := Vector3((v.x - 0.5) * (w - t), t * 0.5 + v.y * (h - t), 0)
				var d2 := (e - a).normalized() * t * 0.42
				beam(mat, a - d2, e + d2, t if absf(d2.y) < 0.01 else 0.45, 0.45 if absf(d2.y) < 0.01 else t, col)
			prev = v

	func omni(pos: Vector3, col: Color, energy: float, reach: float, dist := 110.0) -> OmniLight3D:
		var o := OmniLight3D.new()
		o.omni_range = reach
		_light(o, pos, col, energy, dist)
		return o

	func spot(pos: Vector3, target: Vector3, col: Color, energy: float, reach: float, angle := 30.0, dist := 260.0) -> SpotLight3D:
		var o := SpotLight3D.new()
		o.spot_range = reach
		o.spot_angle = angle
		o.spot_attenuation = 0.6
		_light(o, pos, col, energy, dist)
		var v := (m.basis * (target - pos)).normalized()
		o.basis = Basis.looking_at(v, Vector3.UP if absf(v.y) < 0.98 else Vector3.RIGHT)
		return o

	func _light(o: Light3D, pos: Vector3, col: Color, energy: float, dist: float) -> void:
		o.position = m * pos
		o.light_color = col
		o.light_energy = energy
		o.distance_fade_enabled = true
		o.distance_fade_begin = dist
		o.distance_fade_length = dist * 0.25
		root.add_child(o)

	## Lamp post with a globe or a lantern on top. light: also a real light.
	func lamp(p: Vector3, h := 4.0, col := WARM, light := true, post := Color(0.05, 0.07, 0.07)) -> void:
		lathe(Mats.metal, p, [Vector2(0.16, 0), Vector2(0.16, 0.35), Vector2(0.09, 0.5), Vector2(0.055, 1.2), Vector2(0.045, h - 0.1), Vector2(0.14, h)], post, 7, d)
		ball(Mats.glow_hot, p + Vector3(0, h + 0.2, 0), 0.22, col * 0.8, 8)
		pillar(p, 0.12, h)
		if light:
			omni(p + Vector3(0, h + 0.1, 0.0), col, 2.4, 13.0, 90.0)

	func bench(p: Vector3, yaw := 0.0, w := 1.8, col := Color(0.6, 0.42, 0.28)) -> void:
		var keep := m
		m = m * Transform3D(Basis(Vector3.UP, yaw), p)
		for k in 3:
			deco(Mats.m("wood"), Vector3(0, 0.45, -0.16 + k * 0.17), Vector3(w, 0.05, 0.14), col)
			if k < 2:
				deco(Mats.m("wood"), Vector3(0, 0.68 + k * 0.18, -0.27), Vector3(w, 0.14, 0.05), col)
		for s: float in [-1.0, 1.0]:
			deco(Mats.metal, Vector3(s * w * 0.4, 0.22, 0), Vector3(0.06, 0.44, 0.45), Color(0.06, 0.06, 0.07))
			deco(Mats.metal, Vector3(s * w * 0.4, 0.68, -0.31), Vector3(0.06, 0.5, 0.05), Color(0.06, 0.06, 0.07))
		shape(Vector3(0, 0.42, -0.05), Vector3(w, 0.84, 0.5))
		m = keep

	## Railing between two points: posts, 2 or 3 rails, one collision box.
	func fence(a: Vector3, e: Vector3, h := 1.1, col := Color(0.08, 0.09, 0.1), step := 2.0, rails := 3, solid := true) -> void:
		var v := e - a
		var n := maxi(1, roundi(v.length() / step))
		for k in n + 1:
			d.box(Mats.metal, m * Transform3D(Basis.IDENTITY, a + v * k / n + Vector3(0, h * 0.5, 0)), Vector3(0.07, h, 0.07), col)
		for k in rails:
			var up := Vector3(0, h * (1.0 - k * 0.36), 0)
			beam(Mats.metal, a + up, e + up, 0.06, 0.06, col, false, b if k == 0 else d)
		if solid:
			var bas := Basis.looking_at(v.normalized())
			shape((a + e) * 0.5 + Vector3(0, h * 0.5, 0), Vector3(0.08, h, v.length()), bas)

	func done(detail_range := 170.0, big_range := 0.0) -> Node3D:
		b.instance(root, big_range)
		if not d.buckets.is_empty():
			d.instance(root, detail_range, false)
		if not tris.is_empty():
			var s := ConcavePolygonShape3D.new()
			s.set_faces(tris)
			add_shape(s, Transform3D.IDENTITY)
		return root


# ---------------------------------------------------------------- all

static func build(parent: Node3D, body: StaticBody3D) -> void:
	setup()
	for e in CityLayout.edges:
		if e.bridge:
			match e.name:
				"Regret Bridge": _regret_bridge(parent, body, e)
				"Old Bridge": _old_bridge(parent, body, e)
				_: _south_crossing(parent, body, e)
	_pier(parent, body)
	_wheel(parent, body)
	_kiosks(parent, body)
	_lighthouse(parent, body)
	_viewpoint(parent, body)
	_mast(parent, body)
	_hill_sign(parent, body)
	_castle(parent, body)
	_clock_tower(parent, body)
	_church(parent, body)
	_docks(parent, body)
	_power_station(parent, body)
	_gasholder(parent, body)
	_marina(parent, body)
	_police(parent, body)
	_hospital(parent, body)


static func ground(x: float, z: float) -> float:
	return CityLayout.height(x, z)


static func site(x: float, z: float, yaw: float, up := 0.0) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(x, ground(x, z) + up, z))


# ---------------------------------------------------------------- bridges

const W := 9.75                       # half width of a deck: carriageway 5.6, pavement 3.8, parapet 0.35

static func _frames(e: CityLayout.RoadEdge, s0: float, s1: float, step := 3.0) -> Path:
	var f := Path.new()
	var n := ceili((s1 - s0) / step)
	for k in n + 1:
		var s := lerpf(s0, s1, float(k) / n)
		f.add(e.at(s), CityLayout.left_of(e.dir(s)), s)
	return f


## Deck, pavements, skirts, abutments. r0, r1 = metres where the river begins and ends.
static func _deck(k: Kit, e: CityLayout.RoadEdge, r0: float, r1: float, girder: Material, gcol: Color, depth: float) -> Path:
	var h := e.half
	var o := h + e.pave
	var f := _frames(e, e.trim_a, e.length - e.trim_b)
	# The junctions are flat, the road begins to climb inside them. Take the small step out over the first metres.
	var n := f.p.size()
	var da := f.p[0].y - ground(f.p[0].x, f.p[0].z)
	var db := f.p[n - 1].y - ground(f.p[n - 1].x, f.p[n - 1].z)
	for i in n:
		f.p[i].y -= da * (1.0 - smoothstep(0.0, 9.0, f.s[i] - f.s[0])) + db * (1.0 - smoothstep(0.0, 9.0, f.s[n - 1] - f.s[i])) - 0.006
	var road := Mats.m("road")
	for i in f.p.size() - 1:
		k.raw(road, [f.at(i, Vector2(h, 0)), f.at(i + 1, Vector2(h, 0)), f.at(i + 1, Vector2(-h, 0)), f.at(i, Vector2(-h, 0))],
			[Vector2(h, f.s[i]), Vector2(h, f.s[i + 1]), Vector2(-h, f.s[i + 1]), Vector2(-h, f.s[i])], Color.WHITE, true, null, Vector2(h, 3))
	var pv := Mats.m("paving")
	k.sweep(pv, f, [Vector2(h + 0.2, 0.1), Vector2(o, 0.1)], Color.WHITE, true)
	k.sweep(pv, f, [Vector2(-o, 0.1), Vector2(-h - 0.2, 0.1)], Color.WHITE, true)
	var kerb := Mats.m("concrete_wall")
	k.sweep(kerb, f, [Vector2(h, 0), Vector2(h, 0.1), Vector2(h + 0.2, 0.1)], Color(0.9, 0.9, 0.88), true)
	k.sweep(kerb, f, [Vector2(-h - 0.2, 0.1), Vector2(-h, 0.1), Vector2(-h, 0)], Color(0.9, 0.9, 0.88), true)
	# Girders and the underside over the water, walls down to the ground on the banks.
	k.sweep(girder, f, [Vector2(W, 0.15), Vector2(W, -depth)], gcol, true)
	k.sweep(girder, f, [Vector2(-W, -depth), Vector2(-W, 0.15)], gcol, true)
	k.sweep(girder, f, [Vector2(W, -depth), Vector2(-W, -depth)], gcol * 0.7, true)
	var st := Mats.m("stone")
	for i in f.p.size() - 1:
		if f.s[i] > r0 + 2.0 and f.s[i + 1] < r1 - 2.0:
			continue
		for q: float in [-1.0, 1.0]:
			var a := f.at(i, Vector2(q * (W + 0.02), 0.12))
			var c := f.at(i + 1, Vector2(q * (W + 0.02), 0.12))
			var a0 := Vector3(a.x, minf(ground(a.x, a.z), a.y) - 2.5, a.z)
			var c0 := Vector3(c.x, minf(ground(c.x, c.z), c.y) - 2.5, c.z)
			if f.s[i] > r0 - 2.0 and f.s[i + 1] < r1 + 2.0:
				a0.y = -6.0; c0.y = -6.0
			var uv := [Vector2(f.s[i], a0.y), Vector2(f.s[i], a.y), Vector2(f.s[i + 1], c.y), Vector2(f.s[i + 1], c0.y)]
			if q < 0.0:
				k.raw(st, [a0, a, c, c0], uv, Color.WHITE, true)
			else:
				k.raw(st, [c0, c, a, a0], [uv[3], uv[2], uv[1], uv[0]], Color.WHITE, true)
	for s: float in [r0 + 1.0, r1 - 1.0]:
		var p := e.at(s)
		var d := e.dir(s)
		k.at(Vector3(p.x, 0, p.z), atan2(d.x, d.z))
		k.box(st, Vector3(0, (p.y - depth - 6.0) * 0.5, 0), Vector3(W * 2 + 1.6, p.y - depth + 6.0, 3.6))
		k.vis(st, Vector3(0, p.y - depth - 0.2, 0), Vector3(W * 2 + 2.2, 0.5, 4.2), Color(0.85, 0.85, 0.85))
	k.at()
	# Navigation lights at the middle of the span: green on the channel side, red above the piers.
	var mid := (r0 + r1) * 0.5
	for q: float in [-1.0, 1.0]:
		k.vis(Mats.glow_hot, e.point(mid, q * (W + 0.1)) - Vector3(0, depth * 0.6, 0), Vector3(0.45, 0.45, 0.45), Color(0.05, 1, 0.3))
		for g: float in [-1.0, 1.0]:
			k.vis(Mats.glow_hot, e.point(mid + g * (r1 - r0) * 0.24, q * (W + 0.1)) - Vector3(0, depth * 0.6, 0), Vector3(0.4, 0.4, 0.4), Color(1, 0.05, 0.03))
	return f


## Yaw of a frame with +z along the edge and +x to the left.
static func _on_edge(k: Kit, e: CityLayout.RoadEdge, s: float) -> Vector3:
	var p := e.at(s)
	var d := e.dir(s)
	k.at(p, atan2(d.x, d.z))
	return p


static func _regret_bridge(parent: Node3D, body: StaticBody3D, e: CityLayout.RoadEdge) -> void:
	var k := Kit.new(parent, body, e.name)
	var steel := Color(0.2, 0.25, 0.31)
	var red := Color(0.62, 0.07, 0.045)
	var f := _deck(k, e, 23.0, 107.3, Mats.metal, steel, 1.5)
	# Girder ribs and railings.
	for i in f.p.size():
		for q: float in [-1.0, 1.0]:
			k.beam(Mats.metal, f.at(i, Vector2(q * (W + 0.1), 0.15)), f.at(i, Vector2(q * (W + 0.1), -1.5)), 0.16, 0.2, steel * 1.2, false, k.d)
			k.beam(Mats.metal, f.at(i, Vector2(q * 9.55, 0.1)), f.at(i, Vector2(q * 9.55, 1.25)), 0.12, 0.12, red)
			if i < f.p.size() - 1:
				for y: float in [0.45, 0.8]:
					k.beam(Mats.metal, f.at(i, Vector2(q * 9.55, y)), f.at(i + 1, Vector2(q * 9.55, y)), 0.05, 0.07, red, false, k.d)
				k.beam(Mats.metal, f.at(i, Vector2(q * 9.55, 1.25)), f.at(i + 1, Vector2(q * 9.55, 1.25)), 0.16, 0.12, red)
				k.beam(Mats.m("concrete_wall"), f.at(i, Vector2(q * 9.6, 0.15)), f.at(i + 1, Vector2(q * 9.6, 0.15)), 0.3, 0.2)
	for q: float in [-1.0, 1.0]:
		k.rail_shapes(f, q * 9.6, 0.0, 1.35, 0.3)
	# Towers.
	var ts := [31.0, 99.0]
	var top := 34.0
	for s: float in ts:
		var p := _on_edge(k, e, s)
		for q: float in [-1.0, 1.0]:
			# Concrete base in the water.
			k.box(Mats.m("concrete_wall"), Vector3(q * 11.0, (-p.y - 6.0 - 1.8) * 0.5, 0), Vector3(4.6, p.y + 6.0 - 1.8, 6.4))
			k.vis(Mats.m("concrete_wall"), Vector3(q * 11.0, -1.6, 0), Vector3(5.2, 0.5, 7.0), Color(0.8, 0.8, 0.8))
			k.pillar(Vector3(q * 11.0, -2, 0), 1.0, top)
			# Tapered leg made of three steps.
			var y := -1.4
			for t: Array in [[13.0, 2.0, 3.2], [11.0, 1.75, 2.7], [11.4, 1.5, 2.2]]:
				k.vis(Mats.metal, Vector3(q * 11.0, y + t[0] * 0.5, 0), Vector3(t[1], t[0], t[2]), red)
				k.vis(Mats.metal, Vector3(q * 11.0, y + t[0] - 0.2, 0), Vector3(t[1] + 0.3, 0.4, t[2] + 0.3), red * 0.8)
				for g: float in [-1.0, 1.0]:
					k.vis(Mats.metal, Vector3(q * 11.0, y + t[0] * 0.5, g * t[2] * 0.5), Vector3(t[1] * 0.45, t[0] - 1.2, 0.12), red * 0.65)
				y += t[0]
			k.vis(Mats.metal, Vector3(q * 11.0, y + 0.5, 0), Vector3(1.9, 1.0, 2.8), red)
			k.vis(led, Vector3(q * 11.0, y + 1.5, 0), Vector3(0.7, 0.7, 0.7), Color(1, 0.05, 0.03), Vector2(0.0, 0.5))
			k.spot(Vector3(q * 9.7, 0.6, 5.0), Vector3(q * 11.0, 26, 0), Color(1.0, 0.45, 0.3), 9.0, 42.0, 20.0, 500.0)
			k.spot(Vector3(q * 9.7, 0.6, -5.0), Vector3(q * 11.0, 26, 0), Color(1.0, 0.45, 0.3), 9.0, 42.0, 20.0, 500.0)
		# Portals and cross braces above the road.
		for y: float in [8.6, 17.8, 26.6, 33.0]:
			k.vis(Mats.metal, Vector3(0, y, 0), Vector3(20.4, 1.5, 1.5), red)
			k.vis(Mats.metal, Vector3(0, y, 0), Vector3(20.4, 0.5, 1.7), red * 0.7)
		for y: float in [9.3, 18.5]:
			for g: float in [-1.0, 1.0]:
				k.beam(Mats.metal, Vector3(-10.2 * g, y + 0.3, 0), Vector3(10.2 * g, y + 7.4, 0), 0.7, 0.7, red)
		k.vis(Mats.metal, Vector3(0, -2.4, 0), Vector3(22, 1.6, 2.4), steel)
		for g: float in [-1.0, 1.0]:
			k.deco(Mats.metal, Vector3(0, 7.2, g * 0.9), Vector3(10.4, 1.3, 0.1), Color(0.02, 0.05, 0.16))
			k.text("REGRET BRIDGE", Vector3(0, 7.2, g * 0.98), 0.95, Color.WHITE, 1.2, 160, 0.0 if g > 0 else PI)
	k.at()
	# Main cables and hangers with a lamp on each hanger.
	var ya: float = e.at(ts[0]).y + top
	var yb: float = e.at(ts[1]).y + top
	var mid: float = (ts[0] + ts[1]) * 0.5
	var low := e.at(mid).y + 2.6
	var ends := [f.s[0] + 1.5, f.s[-1] - 1.5]
	var marks: Array[float] = []
	var s := float(ends[0])
	while s < ends[1] - 0.5:
		marks.append(s)
		s += 3.0
	marks.append(ends[1]); marks.append(ts[0]); marks.append(ts[1])
	marks.sort()
	for q: float in [-1.0, 1.0]:
		var prev := Vector3.INF
		for t in marks:
			var y := 0.0
			if t < ts[0]:
				var u := inverse_lerp(ends[0], ts[0], t)
				y = lerpf(e.at(ends[0]).y + 1.3, ya, u) - 4.0 * u * (1.0 - u) * 2.2
			elif t > ts[1]:
				var u := inverse_lerp(ends[1], ts[1], t)
				y = lerpf(e.at(ends[1]).y + 1.3, yb, u) - 4.0 * u * (1.0 - u) * 2.2
			else:
				y = low + (lerpf(ya, yb, inverse_lerp(ts[0], ts[1], t)) - low) * pow((t - mid) / (mid - ts[0]), 2.0)
			var c := e.point(t, q * 10.6)
			var p := Vector3(c.x, y, c.z)
			if prev != Vector3.INF:
				k.beam(Mats.metal, prev, p, 0.34, 0.34, steel * 1.5)
			prev = p
			k.vis(Mats.glow_hot, p + Vector3(0, 0.34, 0), Vector3(0.3, 0.3, 0.3), Color(1, 0.8, 0.5))
			if y - c.y > 2.0 and absf(t - ts[0]) > 1.0 and absf(t - ts[1]) > 1.0:
				var foot := e.point(t, q * 9.9)
				k.beam(Mats.metal, foot, p, 0.09, 0.09, steel * 1.8)
	for q: float in [-1.0, 1.0]:   # anchor blocks
		for t: float in ends:
			var c := e.point(t, q * 10.7)
			k.box(Mats.m("concrete_wall"), c + Vector3(0, -0.6, 0), Vector3(2.4, 4.4, 2.4))
	_deck_lamps(k, e, f, 18.0, COOL, 2.0)
	k.done(260)


static func _deck_lamps(k: Kit, e: CityLayout.RoadEdge, f: Path, step: float, col: Color, energy: float, tall := 7.5) -> void:
	var s := f.s[0] + 7.0
	var q := 1.0
	while s < f.s[-1] - 4.0:
		var a := e.point(s, q * 9.35)
		var t := e.point(s, q * 6.6)
		k.beam(Mats.metal, a, a + Vector3(0, tall, 0), 0.14, 0.14, Color(0.12, 0.13, 0.15), true)
		k.beam(Mats.metal, a + Vector3(0, tall, 0), t + Vector3(0, tall + 0.3, 0), 0.1, 0.1, Color(0.12, 0.13, 0.15))
		k.vis(Mats.glow_hot, t + Vector3(0, tall + 0.2, 0), Vector3(0.5, 0.1, 0.5), col)
		k.omni(t + Vector3(0, tall - 0.3, 0), col, energy, 15.0, 120.0)
		s += step
		q = -q


static func _old_bridge(parent: Node3D, body: StaticBody3D, e: CityLayout.RoadEdge) -> void:
	var k := Kit.new(parent, body, e.name)
	var st := Mats.m("stone")
	var pale := Color(1.0, 0.95, 0.86)
	var blue := Color(0.13, 0.33, 0.45)
	var f := _deck(k, e, 34.2, 93.3, Mats.metal, Color(0.12, 0.27, 0.36), 1.5)
	var sa := 45.5
	var sb := 82.5
	# Stone parapet on the banks, cast iron with white panels over the water.
	for i in f.p.size() - 1:
		var over := f.s[i] > 34.0 and f.s[i + 1] < 94.0
		if (f.s[i + 1] > sa - 5.0 and f.s[i] < sa + 5.0) or (f.s[i + 1] > sb - 5.0 and f.s[i] < sb + 5.0):
			continue
		for q: float in [-1.0, 1.0]:
			var a := f.at(i, Vector2(q * 9.58, 0.6))
			var c := f.at(i + 1, Vector2(q * 9.58, 0.6))
			if over:
				k.beam(Mats.metal, a - Vector3(0, 0.05, 0), c - Vector3(0, 0.05, 0), 0.12, 0.8, blue)
				k.beam(Mats.metal, a + Vector3(0, 0.62, 0), c + Vector3(0, 0.62, 0), 0.24, 0.14, Color(0.8, 0.82, 0.8))
				k.beam(Mats.metal, a - Vector3(0, 0.6, 0), a + Vector3(0, 0.8, 0), 0.26, 0.26, Color(0.8, 0.82, 0.8))
				var mid := (a + c) * 0.5
				k.beam(Mats.metal, a.lerp(mid, 0.3), c.lerp(mid, 0.3), 0.16, 0.4, Color(0.55, 0.08, 0.07), false, k.d)
			else:
				k.beam(st, a - Vector3(0, 0.1, 0), c - Vector3(0, 0.1, 0), 0.34, 1.2, pale)
				k.beam(st, a + Vector3(0, 0.55, 0), c + Vector3(0, 0.55, 0), 0.5, 0.16, pale * 0.9)
	for q: float in [-1.0, 1.0]:
		k.rail_shapes(f, q * 9.6, 0.0, 1.3, 0.3)
	for s: float in [sa, sb]:
		_gothic_tower(k, e, s, 1.0 if s == sa else -1.0)
	# High walkways between the towers.
	k.at()
	for q: float in [-1.0, 1.0]:
		var a := e.point(sa + 4.0, q * 6.2)
		var c := e.point(sb - 4.0, q * 6.2)
		var y := maxf(e.at(sa).y, e.at(sb).y) + 20.5
		a.y = y; c.y = y
		k.beam(Mats.metal, a, c, 3.0, 0.5, blue)
		k.beam(Mats.metal, a + Vector3(0, 3.2, 0), c + Vector3(0, 3.2, 0), 3.3, 0.35, Color(0.78, 0.8, 0.78))
		var n := 12
		var side := CityLayout.left_of(e.dir(64.0)) * 1.45
		for g: float in [-1.0, 1.0]:
			k.beam(Mats.glow, a + side * g + Vector3(0, 1.75, 0), c + side * g + Vector3(0, 1.75, 0), 0.05, 1.6, Color(0.6, 0.38, 0.16) * 0.55)
			for i in n:
				var p := a.lerp(c, float(i) / n) + side * g * 1.05
				var r := a.lerp(c, float(i + 1) / n) + side * g * 1.05
				k.beam(Mats.metal, p, p + Vector3(0, 3.2, 0), 0.16, 0.16, blue)
				k.beam(Mats.metal, p, r + Vector3(0, 3.1, 0), 0.1, 0.1, blue)
				k.beam(Mats.metal, r, p + Vector3(0, 3.1, 0), 0.1, 0.1, blue)
			k.beam(Mats.glow_hot, a + side * g * 1.1 + Vector3(0, -0.3, 0), c + side * g * 1.1 + Vector3(0, -0.3, 0), 0.06, 0.08, Color(1, 0.7, 0.35))
	# Side spans: curved chains to small stone towers on the banks.
	for w: Array in [[sa - 4.0, f.s[0] + 8.0], [sb + 4.0, f.s[-1] - 8.0]]:
		for q: float in [-1.0, 1.0]:
			var hi := e.point(w[0], q * 10.3) + Vector3(0, 17.5, 0)
			var lo := e.point(w[1], q * 10.3) + Vector3(0, 5.0, 0)
			var pa := hi
			var pb := hi + Vector3(0, -1.6, 0)
			for i in range(1, 11):
				var u := i / 10.0
				var c := hi.lerp(lo, u) - Vector3(0, 4.0 * u * (1.0 - u) * 3.2, 0)
				var c2 := c - Vector3(0, 1.6 - u * 0.9, 0)
				k.beam(Mats.metal, pa, c, 0.4, 0.4, blue * 1.3)
				k.beam(Mats.metal, pb, c2, 0.4, 0.4, blue * 1.3)
				k.beam(Mats.metal, pa, c2, 0.16, 0.16, Color(0.75, 0.78, 0.76))
				k.beam(Mats.metal, pb, c, 0.16, 0.16, Color(0.75, 0.78, 0.76))
				k.vis(Mats.glow_hot, c + Vector3(0, 0.3, 0), Vector3(0.22, 0.22, 0.22), WARM)
				if i < 10:
					var foot := e.point(lerpf(w[0], w[1], u), q * 9.8)
					k.beam(Mats.metal, foot, c2, 0.1, 0.1, Color(0.6, 0.63, 0.62))
				pa = c; pb = c2
			var t := e.point(w[1], q * 11.0)
			_on_edge(k, e, w[1])
			var v := Vector3(q * 11.1, 0, 0)
			var low := ground(t.x, t.z) - e.at(w[1]).y - 2.5
			k.box(st, v + Vector3(0, (6.2 + low) * 0.5, 0), Vector3(2.6, 6.2 - low, 3.2), pale)
			k.vis(st, v + Vector3(0, 6.3, 0), Vector3(3.1, 0.4, 3.7), pale * 0.9)
			k.at(k.m * v, 0)
			k.hip(Mats.m("roof_slate"), Vector3(0, 6.5, 0), 2.8, 3.2, 3.4)
			k.at()
	for s: float in [18.0, 58.0, 70.0, 108.0]:
		for q: float in [-1.0, 1.0]:
			k.lamp(e.point(s, q * 9.2) + Vector3(0, 0.1, 0), 4.2, WARM, true)
	k.done(260)


static func _gothic_tower(k: Kit, e: CityLayout.RoadEdge, s: float, shore: float) -> void:
	var p := _on_edge(k, e, s)
	var st := Mats.m("stone")
	var pale := Color(1.0, 0.94, 0.84)
	var dark := pale * 0.82
	var z := 4.2
	var lit := Color(1.0, 0.62, 0.25, 1) * 0.75
	lit.a = 1.0
	# Pier in the water with pointed ends.
	var low := -p.y - 6.0
	k.box(st, Vector3(0, (low - 1.5) * 0.5, 0), Vector3(25, -1.5 - low, 11.0), dark)
	for q: float in [-1.0, 1.0]:
		k.at(p, k.m.basis.get_euler().y)
		var yb := low
		var a := Vector3(q * 12.5, 0, q * 5.5)
		var c := Vector3(q * 18.0, 0, 0)
		var g := Vector3(q * 12.5, 0, -q * 5.5)
		var up := Vector3(0, -2.5, 0)
		var dn := Vector3(0, yb, 0)
		k.quad(st, a + dn, a + up, c + up, c + dn, dark, true)
		k.quad(st, c + dn, c + up, g + up, g + dn, dark, true)
		k.tri(st, a + up, g + up, c + up, dark, true)
	k.vis(st, Vector3(0, -1.6, 0), Vector3(26, 0.5, 12), pale)
	# Body: road arch in the middle, a small arch for each pavement.
	var y1 := 12.0
	k.arch(st, -6.4, 6.4, -5.75, 5.75, -1.5, 5.2, 4.2, y1, -z, z, pale, true)
	k.arch(st, 6.4, 11.8, 6.75, 9.42, -1.5, 2.6, 1.6, y1, -z, z, pale, true)
	k.arch(st, -11.8, -6.4, -9.42, -6.75, -1.5, 2.6, 1.6, y1, -z, z, pale, true)
	k.box(st, Vector3(0, 21.0, 0), Vector3(20.4, 18.0, z * 2 - 0.6), pale)
	for y: float in [11.8, 17.6, 23.4, 29.6]:
		k.vis(st, Vector3(0, y, 0), Vector3(23.4 if y < 13 else 21.4, 0.55, z * 2 + 0.6), dark)
	k.omni(Vector3(0, 6.5, 0), WARM, 3.0, 13.0, 150.0)
	# Pointed windows, three floors.
	for g: float in [-1.0, 1.0]:
		k.at(p, k.m.basis.get_euler().y)
		var keep := k.m
		k.m = keep * Transform3D(Basis(Vector3.UP, 0.0 if g > 0 else PI), Vector3.ZERO)
		for fl in 3:
			for x: float in [-6.6, -3.3, 0.0, 3.3, 6.6]:
				if fl == 2 and absf(x) < 1.0:
					continue
				_lancet(k, Vector3(x, 14.6 + fl * 5.9, z - 0.3), 1.5, 3.4, lit if k.rng.randf() < 0.8 else Color(0, 0, 0, 0), dark)
		# Clock on the shore side, crest on the river side.
		var c := Vector3(0, 27.0, z - 0.25)
		k.beam(Mats.flat, c, c + Vector3(0, 0, 0.3), 3.6, 3.6, Color(0.1, 0.09, 0.08))
		k.beam(Mats.glow, c, c + Vector3(0, 0, 0.36), 2.9, 2.9, Color(0.95, 0.85, 0.6) * 0.8)
		k.deco(Mats.flat, c + Vector3(0, 0.45, 0.4), Vector3(0.12, 1.1, 0.05), Color(0.02, 0.02, 0.02))
		k.deco(Mats.flat, c + Vector3(0.35, 0, 0.4), Vector3(0.8, 0.14, 0.05), Color(0.02, 0.02, 0.02))
		k.m = keep
	for q: float in [-1.0, 1.0]:
		k.at(p, k.m.basis.get_euler().y)
		var keep := k.m
		k.m = keep * Transform3D(Basis(Vector3.UP, q * PI * 0.5), Vector3.ZERO)
		for fl in 3:
			for x: float in [-1.7, 1.7]:
				_lancet(k, Vector3(x, 14.6 + fl * 5.9, 10.2), 1.4, 3.4, lit, dark)
		k.m = keep
	# Steep roof with lit dormers, four corner turrets with spires.
	k.hip(Mats.m("roof_slate"), Vector3(0, 30.0, 0), 19.6, 7.6, 11.0, 7.0)
	k.vis(Mats.metal, Vector3(0, 41.0, 0), Vector3(7.2, 0.3, 0.3), Color(0.6, 0.45, 0.15))
	for x: float in [-3.4, 3.4]:
		k.cyl(Mats.metal, Vector3(x, 41, 0), 0.16, 0.03, 3.4, Color(0.6, 0.45, 0.15), 6)
	for q: float in [-1.0, 1.0]:
		for g: float in [-1.0, 1.0]:
			var c := Vector3(q * 10.6, 0, g * (z - 0.4))
			k.lathe(st, c, [Vector2(1.7, -1.5), Vector2(1.7, 12.0), Vector2(1.95, 12.1), Vector2(1.95, 12.8), Vector2(1.55, 13.0), Vector2(1.55, 32.0), Vector2(2.0, 32.6), Vector2(2.0, 34.0), Vector2(1.6, 34.0)], pale, 8, null, Vector2.ZERO, false, PI / 8)
			k.lathe(Mats.m("roof_slate"), c, [Vector2(1.85, 34.0), Vector2(0.75, 39.0), Vector2(0.0, 43.5)], Color.WHITE, 8, null, Vector2.ZERO, false, PI / 8)
			k.cyl(Mats.metal, c + Vector3(0, 43.2, 0), 0.08, 0.02, 2.0, Color(0.75, 0.55, 0.2), 5)
			for y: float in [16.0, 22.0, 28.5]:
				var o := Vector3(q * 1.56, y, 0)
				k.vis(Mats.glow, c + o, Vector3(0.1, 2.2, 0.5), lit)
			# Floodlights on the pier and above the deck.
			k.spot(Vector3(q * 13.5, -1.0, g * 9.0), Vector3(q * 7.0, 20, 0), Color(1.0, 0.66, 0.32), 14.0, 46.0, 34.0, 600.0)
	k.vis(led, Vector3(0, 42.2, 0), Vector3(0.6, 0.6, 0.6), Color(1, 0.05, 0.03), Vector2(0.3, 0.5))
	k.at()


## Pointed window. Faces +z of the frame.
static func _lancet(k: Kit, c: Vector3, w: float, h: float, lit: Color, stone: Color, mat: Material = null) -> void:
	var on := lit.a > 0.0
	var g: Material = mat if mat else (Mats.glow if on else Mats.metal)
	var col := lit if on else Color(0.05, 0.06, 0.08)
	var z := c.z + 0.05
	var x := w * 0.5
	var y0 := c.y - h * 0.5
	var y1 := c.y + h * 0.5 - w * 0.8
	var tip := Vector3(c.x, c.y + h * 0.5, z)
	k.quad(g, Vector3(c.x - x, y0, z), Vector3(c.x - x, y1, z), Vector3(c.x + x, y1, z), Vector3(c.x + x, y0, z), col)
	var l1 := Vector3(c.x - x * 0.72, y1 + w * 0.48, z)
	var r1 := Vector3(c.x + x * 0.72, y1 + w * 0.48, z)
	k.quad(g, Vector3(c.x - x, y1, z), l1, r1, Vector3(c.x + x, y1, z), col)
	k.tri(g, l1, tip, r1, col)
	var st := Mats.m("stone")
	var t := 0.2
	for s: float in [-1.0, 1.0]:
		k.beam(st, Vector3(c.x + s * x, y0, z), Vector3(c.x + s * x, y1, z), t, t, stone)
		k.beam(st, Vector3(c.x + s * x, y1, z), Vector3(c.x + s * x * 0.72, l1.y, z), t, t, stone)
		k.beam(st, Vector3(c.x + s * x * 0.72, l1.y, z), tip, t, t, stone)
	k.beam(st, Vector3(c.x - x - 0.15, y0, z), Vector3(c.x + x + 0.15, y0, z), 0.36, t, stone)
	k.beam(st, Vector3(c.x, y0, z), Vector3(c.x, tip.y - 0.2, z), 0.1, 0.1, stone, false, k.d)
	k.beam(st, Vector3(c.x - x, c.y, z), Vector3(c.x + x, c.y, z), 0.1, 0.1, stone, false, k.d)


static func _south_crossing(parent: Node3D, body: StaticBody3D, e: CityLayout.RoadEdge) -> void:
	var k := Kit.new(parent, body, e.name)
	var white := Color(0.86, 0.88, 0.9)
	var f := _deck(k, e, 32.3, 100.7, Mats.m("concrete_wall"), Color(0.95, 0.97, 1.0), 1.7)
	for i in f.p.size() - 1:
		for q: float in [-1.0, 1.0]:
			var a := f.at(i, Vector2(q * 9.58, 0.0))
			var c := f.at(i + 1, Vector2(q * 9.58, 0.0))
			k.beam(Mats.m("concrete_wall"), a + Vector3(0, 0.25, 0), c + Vector3(0, 0.25, 0), 0.34, 0.4, white)
			k.beam(Mats.metal, a + Vector3(0, 1.25, 0), c + Vector3(0, 1.25, 0), 0.12, 0.08, white)
			k.beam(Mats.metal, a + Vector3(0, 0.4, 0), a + Vector3(0, 1.25, 0), 0.06, 0.14, white)
			k.beam(Mats.glass, a + Vector3(0, 0.82, 0), c + Vector3(0, 0.82, 0), 0.03, 0.75, Color(0.5, 0.75, 0.85, 0.2), false, k.d)
			# LED line under the edge of the deck.
			k.beam(led, a + Vector3(q * 0.0, -0.12, 0) + f.l[i] * q * 0.22, c + Vector3(0, -0.12, 0) + f.l[i + 1] * q * 0.22, 0.08, 0.14, Color.WHITE, false, null, Vector2(f.s[i] / 90.0, -1))
	for q: float in [-1.0, 1.0]:
		k.rail_shapes(f, q * 9.6, 0.0, 1.35, 0.3)
	# Pylon: two legs beside the deck meet at 26 m, one inclined needle above. It leans back over the bank.
	var s0 := 40.0
	var p := e.at(s0)
	var d := e.dir(s0)
	var l := CityLayout.left_of(d)
	var up := (Vector3.UP - d * 0.36).normalized()
	var knee := p + up * 27.0
	var tip := p + up * 62.0
	for q: float in [-1.0, 1.0]:
		var foot := p + l * q * 11.8 - Vector3(0, 2.0, 0)
		_taper(k, foot, knee + l * q * 0.9, 2.6, 1.7, white)
		k.shape((foot + knee) * 0.5, Vector3(2.0, 2.0, foot.distance_to(knee)), Basis.looking_at((knee + l * q * 0.9 - foot).normalized()))
		k.beam(led, foot + d * 1.45 + up * 3.0, knee + l * q * 0.9 + d * 0.95, 0.16, 0.12, Color.WHITE, false, null, Vector2(0.1, -1))
		var b0 := Vector3(foot.x, 0, foot.z)
		k.at(b0, atan2(d.x, d.z))
		k.box(Mats.m("concrete_wall"), Vector3(0, (p.y - 1.8 - 6.0) * 0.5, 0), Vector3(4.6, p.y - 1.8 + 6.0, 7.0))
		k.at()
		k.spot(foot + d * 7.0 + Vector3(0, 1.5, 0), knee + up * 12.0, Color(0.75, 0.85, 1.0), 26.0, 80.0, 26.0, 900.0)
	_taper(k, knee - up * 1.5, tip, 3.0, 0.8, white)
	k.beam(Mats.metal, p + l * 11.0 - up * 2.6, p - l * 11.0 - up * 2.6, 3.0, 1.6, white)
	k.vis(led, tip + up * 0.7, Vector3(0.8, 0.8, 0.8), Color(1, 0.05, 0.03), Vector2(0.6, 0.5))
	# Stays in two planes, LED tubes in the front stays.
	for i in 12:
		var u := i / 11.0
		var top := knee + up * (2.0 + 31.0 * u)
		var s := lerpf(s0 + 11.0, 119.0, u)
		var back := lerpf(s0 - 6.0, f.s[0] + 2.0, u)
		for q: float in [-1.0, 1.0]:
			var a := e.point(s, q * 9.9) + Vector3(0, 0.3, 0)
			k.beam(Mats.metal, a, top + d * 0.7, 0.13, 0.13, white)
			k.beam(led, a.lerp(top, 0.02) + Vector3(0, 0.12, 0), a.lerp(top, 0.55) + Vector3(0, 0.12, 0), 0.05, 0.07, Color.WHITE, false, null, Vector2(u * 0.7, -1))
			k.vis(Mats.m("concrete_wall"), a - Vector3(0, 0.2, 0), Vector3(0.6, 0.7, 0.9), white)
			k.beam(Mats.metal, e.point(back, q * 9.9) + Vector3(0, 0.3, 0), top - d * 0.7, 0.16, 0.16, white)
	# One more pier near the east bank.
	var pe := _on_edge(k, e, 92.0)
	k.box(Mats.m("concrete_wall"), Vector3(0, (-pe.y - 6.0 - 1.7) * 0.5, 0), Vector3(13, pe.y + 6.0 - 1.7, 2.6))
	k.at()
	k.omni(p + Vector3(0, 6, 0) + d * 5.0, CYAN, 2.5, 18.0, 220.0)
	k.omni(e.at(75.0) - Vector3(0, 4, 0), Color(0.8, 0.2, 1.0), 4.0, 26.0, 400.0)
	k.omni(e.at(52.0) - Vector3(0, 4, 0), CYAN, 4.0, 26.0, 400.0)
	_deck_lamps(k, e, f, 20.0, COOL, 2.2, 8.5)
	k.done(240)


static func _taper(k: Kit, a: Vector3, e: Vector3, w0: float, w1: float, col: Color) -> void:
	var v := e - a
	var bas := Basis.looking_at(v.normalized(), Vector3.UP)
	var c0: Array[Vector3] = []
	var c1: Array[Vector3] = []
	for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		c0.append(a + (bas.x * q.x + bas.y * q.y) * w0 * 0.5)
		c1.append(e + (bas.x * q.x + bas.y * q.y) * w1 * 0.5)
	for i in 4:
		var j := (i + 1) % 4
		k.quad(Mats.flat, c0[i], c1[i], c1[j], c0[j], col)
	k.quad(Mats.flat, c1[0], c1[3], c1[2], c1[1], col)


# ---------------------------------------------------------------- seafront

const PIER := Vector3(-225.1, 0.0, 622.4)    # where the deck leaves the pavement (at a gap in the sea railing)
const PIER_LEN := 197.0
const HEAD := 60.0

static func pier_y() -> float:
	return ground(PIER.x, PIER.z) + 0.12


static func _pier(parent: Node3D, body: StaticBody3D) -> void:
	var y := pier_y()
	var k := Kit.new(parent, body, "Pier", Transform3D(Basis.IDENTITY, Vector3(PIER.x, y, PIER.z)))
	var wood := Mats.m("wood")
	var iron := Color(0.78, 0.8, 0.76)
	var green := Color(0.05, 0.2, 0.17)
	var L := PIER_LEN
	var hw := 7.0
	# Deck. Planks run across.
	for i in 20:
		var z0 := -1.2 + (L + 1.2) * i / 20.0
		var z1 := -1.2 + (L + 1.2) * (i + 1) / 20.0
		k.raw(wood, [Vector3(-hw, 0, z1), Vector3(-hw, 0, z0), Vector3(hw, 0, z0), Vector3(hw, 0, z1)], [Vector2(z1, 0), Vector2(z0, 0), Vector2(z0, 14), Vector2(z1, 14)], Color(1.0, 0.94, 0.86) * (0.92 + 0.12 * k.rng.randf()))
	k.shape(Vector3(0, -0.25, L * 0.5 - 0.6), Vector3(hw * 2, 0.5, L + 1.2))
	k.vis(wood, Vector3(0, -0.32, L * 0.5), Vector3(hw * 2 + 0.3, 0.5, L - 0.2), Color(0.45, 0.4, 0.36))
	var c := L + HEAD * 0.5
	k.raw(wood, [Vector3(-30, 0, L + HEAD), Vector3(-30, 0, L), Vector3(30, 0, L), Vector3(30, 0, L + HEAD)], [Vector2(HEAD, 0), Vector2(0, 0), Vector2(0, 60), Vector2(HEAD, 60)], Color(0.95, 0.9, 0.82))
	k.shape(Vector3(0, -0.25, c), Vector3(60, 0.5, HEAD))
	k.vis(wood, Vector3(0, -0.32, c), Vector3(60.4, 0.5, HEAD + 0.4), Color(0.45, 0.4, 0.36))
	# Iron legs with cross braces.
	for i in range(1, 25):
		var z := i * 8.0
		var g := ground(PIER.x, PIER.z + z) - y - 1.0
		if g > -1.5:
			continue
		for x: float in [-6.0, 0.0, 6.0]:
			k.cyl(Mats.metal, Vector3(x, g, z), 0.2, 0.2, -g - 0.4, green * 1.4, 6)
			k.pillar(Vector3(x, g, z), 0.22, -g - 0.4)
		k.beam(Mats.metal, Vector3(-6, g + 1, z), Vector3(6, -0.9, z), 0.08, 0.08, green * 1.4, false, k.d)
		k.beam(Mats.metal, Vector3(6, g + 1, z), Vector3(-6, -0.9, z), 0.08, 0.08, green * 1.4, false, k.d)
		k.beam(Mats.metal, Vector3(-6.4, -0.75, z), Vector3(6.4, -0.75, z), 0.2, 0.4, green * 1.4)
		for x: float in [-6.0, 6.0]:
			k.beam(Mats.metal, Vector3(x, -4.5, z), Vector3(x, -0.9, z + 4), 0.1, 0.1, green * 1.4)
			k.beam(Mats.metal, Vector3(x, -4.5, z), Vector3(x, -0.9, z - 4), 0.1, 0.1, green * 1.4)
	for x in range(-28, 29, 8):
		for zz in range(0, 8):
			var z := L + 2.0 + zz * 8.0
			k.cyl(Mats.metal, Vector3(x, -14, z), 0.24, 0.24, 13.6, green * 1.4, 6)
	# Railings: white iron with a lamp every 16 m, coloured festoons between them.
	var runs := [[Vector3(-hw, 0, 5), Vector3(-hw, 0, L)], [Vector3(hw, 0, 5), Vector3(hw, 0, L)], [Vector3(-hw, 0, L), Vector3(-30, 0, L)], [Vector3(hw, 0, L), Vector3(30, 0, L)],
		[Vector3(-30, 0, L), Vector3(-30, 0, L + HEAD)], [Vector3(30, 0, L), Vector3(30, 0, L + HEAD)], [Vector3(-30, 0, L + HEAD), Vector3(30, 0, L + HEAD)]]
	for r: Array in runs:
		k.fence(r[0], r[1], 1.15, iron, 2.0, 3)
	for sx: float in [-1.0, 1.0]:
		for i in range(1, 13):
			var p := Vector3(sx * 6.5, 0, i * 16.0 - 5.0)
			_pier_lamp(k, p, iron, i % 2 == (0 if sx > 0 else 1))
			if i < 12:
				_festoon(k, p + Vector3(0, 4.1, 0), p + Vector3(0, 4.1, 16), 1.1, 12, i)
			if i % 3 == 1:
				k.bench(Vector3(sx * 6.2, 0, p.z + 5), -sx * PI * 0.5)
	for q: Array in [[-29.0, L + 1.0], [29.0, L + 1.0], [-29.0, L + 22.0], [29.0, L + 22.0], [-29.0, L + 44.0], [29.0, L + 44.0], [-29.0, L + 59.0], [29.0, L + 59.0], [-12.0, L + 59.0], [12.0, L + 59.0]]:
		_pier_lamp(k, Vector3(q[0], 0, q[1]), iron, true)
	# Entrance: two kiosk towers with onion domes and a lit arch.
	for sx: float in [-1.0, 1.0]:
		var p := Vector3(sx * 5.6, 0, 3.4)
		k.lathe(wood, p, [Vector2(1.5, 0), Vector2(1.5, 1.1)], green * 3.0, 8, null, Vector2.ZERO, false, PI / 8)
		k.lathe(Mats.glow, p, [Vector2(1.42, 1.1), Vector2(1.42, 2.5)], Color(1.0, 0.72, 0.4) * 0.6, 8, null, Vector2.ZERO, false, PI / 8)
		k.lathe(Mats.flat, p, [Vector2(1.5, 2.5), Vector2(1.75, 3.0), Vector2(1.75, 3.3)], Color(0.85, 0.82, 0.74), 8, null, Vector2.ZERO, false, PI / 8)
		k.lathe(Mats.metal, p, [Vector2(1.8, 3.3), Vector2(1.95, 4.0), Vector2(1.5, 5.0), Vector2(0.5, 6.0), Vector2(0.12, 6.7), Vector2(0.04, 8.2), Vector2(0, 8.2)], Color(0.1, 0.42, 0.36), 12)
		for a in 8:
			var v := Vector3(cos(a * TAU / 8), 0, sin(a * TAU / 8)) * 1.45
			k.deco(Mats.flat, p + v + Vector3(0, 1.8, 0), Vector3(0.12, 1.5, 0.12), Color(0.85, 0.82, 0.74))
			k.vis(led, p + v * 1.25 + Vector3(0, 3.35, 0), Vector3(0.14, 0.14, 0.14), Color(1, 0.75, 0.3), Vector2(a / 8.0, 0.4))
		k.pillar(p, 1.5, 6.0)
	var arc := 14
	for i in arc:
		var u0 := PI * i / arc
		var u1 := PI * (i + 1) / arc
		for o: float in [0.0, 1.7]:
			k.beam(Mats.metal, Vector3(-cos(u0) * 4.9, 4.2 + sin(u0) * 2.0 + o, 3.4), Vector3(-cos(u1) * 4.9, 4.2 + sin(u1) * 2.0 + o, 3.4), 0.2, 0.16, green * 2.0)
		k.vis(led, Vector3(-cos(u0) * 4.9, 6.1 + sin(u0) * 2.0, 3.2), Vector3(0.2, 0.2, 0.2), Color(1, 0.75, 0.3), Vector2(float(i) / arc * 2.0, 0.6))
		k.quad(Mats.flat, Vector3(-cos(u1) * 4.9, 4.2 + sin(u1) * 2.0, 3.4), Vector3(-cos(u1) * 4.9, 5.9 + sin(u1) * 2.0, 3.4), Vector3(-cos(u0) * 4.9, 5.9 + sin(u0) * 2.0, 3.4), Vector3(-cos(u0) * 4.9, 4.2 + sin(u0) * 2.0, 3.4), Color(0.07, 0.03, 0.08))
		k.quad(Mats.flat, Vector3(-cos(u0) * 4.9, 4.2 + sin(u0) * 2.0, 3.4), Vector3(-cos(u0) * 4.9, 5.9 + sin(u0) * 2.0, 3.4), Vector3(-cos(u1) * 4.9, 5.9 + sin(u1) * 2.0, 3.4), Vector3(-cos(u1) * 4.9, 4.2 + sin(u1) * 2.0, 3.4), Color(0.07, 0.03, 0.08))
	var word := "REGRET PIER"
	for i in word.length():
		var u := PI * (0.12 + 0.76 * (i + 0.5) / word.length())
		var t := k.text(word[i], Vector3(-cos(u) * 4.9, 5.02 + sin(u) * 2.0, 3.3), 1.35, PINK, 3.0, 400, PI)
		t.position.x = cos(u) * 4.9
		t.rotate_object_local(Vector3.BACK, atan2(2.0 * cos(u), 4.9 * sin(u)))
	k.omni(Vector3(0, 4.4, 1.0), PINK, 2.5, 12, 150)
	k.done(210)
	var a := Kit.new(parent, body, "PierHead", Transform3D(Basis.IDENTITY, Vector3(PIER.x, y, PIER.z + L)))
	_arcade(a, Vector3(-15, 0, 19))
	_helter(a, Vector3(16, 0, 17))
	_carousel(a, Vector3(17.5, 0, 38))
	for q: Array in [[Vector3(4.5, 0, 7.5), PI - 0.4, "CANDY FLOSS", Color(0.95, 0.35, 0.6)], [Vector3(26, 0, 27.5), -PI * 0.5, "HOT DONUTS", Color(0.9, 0.6, 0.15)], [Vector3(-26.0, 0, 44), PI * 0.5, "WHELKS & CHIPS", Color(0.15, 0.55, 0.8)]]:
		a.at(q[0], q[1])
		_stall(a, q[2], q[3])
		a.at()
	a.done(260)


static func _pier_lamp(k: Kit, p: Vector3, iron: Color, light: bool) -> void:
	k.lathe(Mats.metal, p, [Vector2(0.18, 0), Vector2(0.18, 0.5), Vector2(0.08, 0.8), Vector2(0.06, 4.0), Vector2(0.16, 4.1)], iron, 7, k.d)
	for s: float in [-1.0, 1.0]:
		k.beam(Mats.metal, p + Vector3(0, 3.7, 0), p + Vector3(0, 3.9, s * 0.55), 0.05, 0.05, iron, false, k.d)
		k.ball(Mats.glow_hot, p + Vector3(0, 4.1, s * 0.55), 0.17, Color(1, 0.8, 0.55) * 0.8, 6)
	k.ball(Mats.glow_hot, p + Vector3(0, 4.35, 0), 0.22, Color(1, 0.8, 0.55) * 0.8, 8)
	k.pillar(p, 0.15, 4.0)
	if light:
		k.omni(p + Vector3(0, 4.0, 0), WARM, 3.0, 15, 130)


static func _festoon(k: Kit, a: Vector3, e: Vector3, sag: float, n: int, phase := 0) -> void:
	var prev := a
	for i in range(1, n + 1):
		var u := float(i) / n
		var p := a.lerp(e, u) - Vector3(0, 4.0 * u * (1.0 - u) * sag, 0)
		k.beam(Mats.flat, prev, p, 0.025, 0.025, Color(0.02, 0.02, 0.02), false, k.d)
		if i < n:
			k.vis(Mats.glow_hot, p - Vector3(0, 0.1, 0), Vector3(0.13, 0.17, 0.13), NEON[(i + phase) % 5].lerp(Color(1, 0.9, 0.7), 0.25))
		prev = p


## Small wooden stall. Front +z.
static func _stall(k: Kit, title: String, col: Color, w := 4.4, deep := 3.0) -> void:
	var wood := Mats.m("wood")
	var z := deep * 0.5
	k.box(wood, Vector3(0, 0.55, z - 0.15), Vector3(w, 1.1, 0.3), col.lerp(Color.WHITE, 0.3))
	k.box(wood, Vector3(0, 1.35, -z + 0.1), Vector3(w, 2.7, 0.2), col.lerp(Color.WHITE, 0.3))
	for s: float in [-1.0, 1.0]:
		k.box(wood, Vector3(s * (w * 0.5 - 0.1), 1.35, 0), Vector3(0.2, 2.7, deep), col.lerp(Color.WHITE, 0.3))
	k.vis(wood, Vector3(0, 1.13, z - 0.1), Vector3(w + 0.2, 0.08, 0.6), Color(0.9, 0.8, 0.65))
	k.vis(Mats.m("roof_flat"), Vector3(0, 2.78, 0), Vector3(w + 0.3, 0.16, deep + 0.3), Color(0.6, 0.6, 0.6))
	# Inside: warm back wall, shelves with stock.
	k.quad(Mats.glow, Vector3(-w * 0.5 + 0.2, 1.1, -z + 0.22), Vector3(-w * 0.5 + 0.2, 2.65, -z + 0.22), Vector3(w * 0.5 - 0.2, 2.65, -z + 0.22), Vector3(w * 0.5 - 0.2, 1.1, -z + 0.22), Color(1.0, 0.75, 0.45) * 0.5)
	for lv in 2:
		k.deco(wood, Vector3(0, 1.45 + lv * 0.5, -z + 0.4), Vector3(w - 0.5, 0.05, 0.35))
		for i in int(w / 0.28):
			k.deco(Mats.flat, Vector3(-w * 0.5 + 0.4 + i * 0.26, 1.58 + lv * 0.5, -z + 0.4), Vector3(0.15, 0.22, 0.15), Color.from_hsv(k.rng.randf(), 0.65, 0.75))
	# Striped awning.
	var n := int(w / 0.44)
	for i in n:
		var x0 := -w * 0.5 + w * i / n
		var x1 := -w * 0.5 + w * (i + 1) / n
		var cc := col if i % 2 == 0 else Color(0.9, 0.88, 0.82)
		k.quad(Mats.flat, Vector3(x0, 2.25, z + 1.2), Vector3(x0, 2.75, z), Vector3(x1, 2.75, z), Vector3(x1, 2.25, z + 1.2), cc)
		k.quad(Mats.flat, Vector3(x1, 2.24, z + 1.2), Vector3(x1, 2.74, z), Vector3(x0, 2.74, z), Vector3(x0, 2.24, z + 1.2), cc * 0.7)
		k.quad(Mats.flat, Vector3(x0, 2.02, z + 1.2), Vector3(x0, 2.25, z + 1.2), Vector3(x1, 2.25, z + 1.2), Vector3(x1, 2.02, z + 1.2), cc)
	k.box(Mats.flat, Vector3(0, 3.25, z - 0.1), Vector3(w * 0.96, 0.8, 0.14), Color(0.05, 0.04, 0.07))
	k.text(title, Vector3(0, 3.25, z - 0.01), minf(0.55, w * 1.25 / title.length()), col.lerp(Color.WHITE, 0.2), 2.6, 170)
	for i in int(w / 0.3):
		k.vis(led, Vector3(-w * 0.48 + (i + 0.5) * w * 0.96 / int(w / 0.3), 3.68, z - 0.02), Vector3(0.09, 0.09, 0.09), Color(1, 0.75, 0.3), Vector2(i * 0.25, 1.0))
	k.omni(Vector3(0, 2.1, z + 0.5), Color(1, 0.75, 0.45), 1.8, 7, 80)


static func _arcade(k: Kit, at: Vector3) -> void:
	k.at(at)
	var w := 26.0
	var dd := 24.0
	var h := 5.0
	var wood := Mats.m("wood")
	var cream := Color(0.95, 0.88, 0.75)
	k.floor(Mats.m("paving"), -w * 0.5, -dd * 0.5, w * 0.5, dd * 0.5, 0.02, Color(0.5, 0.3, 0.45))
	k.box(wood, Vector3(0, h * 0.5, dd * 0.5 - 0.15), Vector3(w, h, 0.3), cream)
	k.box(wood, Vector3(-w * 0.5 + 0.15, h * 0.5, 0), Vector3(0.3, h, dd), cream)
	k.box(wood, Vector3(w * 0.5 - 0.15, h * 0.5, 0), Vector3(0.3, h, dd), cream)
	# Front to the north (the city), 8 m open.
	for s: float in [-1.0, 1.0]:
		k.box(wood, Vector3(s * 8.5, h * 0.5, -dd * 0.5 + 0.15), Vector3(9.0, h, 0.3), cream)
	k.box(wood, Vector3(0, h - 0.7, -dd * 0.5 + 0.15), Vector3(8.0, 1.4, 0.3), cream)
	k.box(Mats.flat, Vector3(0, h + 0.1, 0), Vector3(w + 0.8, 0.25, dd + 0.8), Color(0.12, 0.05, 0.14))
	# Barrel roof and corner domes.
	var n := 12
	for i in n:
		var a0 := PI * i / n
		var a1 := PI * (i + 1) / n
		var p0 := Vector2(cos(a0) * w * 0.42, sin(a0) * 5.0 + h + 0.2)
		var p1 := Vector2(cos(a1) * w * 0.42, sin(a1) * 5.0 + h + 0.2)
		k.quad(Mats.m("corrugated"), Vector3(p0.x, p0.y, dd * 0.46), Vector3(p1.x, p1.y, dd * 0.46), Vector3(p1.x, p1.y, -dd * 0.46), Vector3(p0.x, p0.y, -dd * 0.46), Color(0.45, 0.8, 0.75))
		for z: float in [-1.0, 1.0]:
			var c := Vector3(0, h + 0.2, z * dd * 0.46)
			if z < 0:
				k.tri(Mats.glow, c, Vector3(p1.x, p1.y, c.z), Vector3(p0.x, p0.y, c.z), NEON[(i / 2) % 5] * 0.35)
			else:
				k.tri(wood, c, Vector3(p0.x, p0.y, c.z), Vector3(p1.x, p1.y, c.z), cream)
		k.beam(led, Vector3(p0.x, p0.y, -dd * 0.46 - 0.1), Vector3(p1.x, p1.y, -dd * 0.46 - 0.1), 0.16, 0.16, NEON[i % 5], false, null, Vector2(float(i) / n * 3.0, 0.5))
	for x: float in [-1.0, 1.0]:
		var p := Vector3(x * (w * 0.5 - 1.2), h + 0.2, -dd * 0.5 + 1.2)
		k.lathe(Mats.flat, p, [Vector2(1.6, 0), Vector2(1.6, 1.6)], cream, 10)
		k.lathe(Mats.metal, p, [Vector2(1.8, 1.6), Vector2(2.0, 2.4), Vector2(1.4, 3.6), Vector2(0.3, 4.6), Vector2(0.05, 6.4), Vector2(0, 6.4)], Color(0.55, 0.12, 0.2), 12)
		k.vis(Mats.glow_hot, p + Vector3(0, 6.5, 0), Vector3(0.3, 0.3, 0.3), Color(1, 0.8, 0.4))
	# Name in lights.
	var z := -dd * 0.5 - 0.1
	k.vis(Mats.flat, Vector3(0, h + 2.2, z), Vector3(16.6, 2.6, 0.3), Color(0.06, 0.02, 0.07))
	k.text("PENNY ARCADE", Vector3(0, h + 2.2, z - 0.18), 2.2, Color(1, 0.8, 0.2), 3.0, 900, PI)
	for i in 60:
		var u := i / 60.0 * 38.4
		var q := Vector2(-8.3 + u, 1.3)
		if u > 16.6: q = Vector2(8.3, 1.3 - (u - 16.6))
		if u > 19.2: q = Vector2(8.3 - (u - 19.2), -1.3)
		if u > 35.8: q = Vector2(-8.3, -1.3 + (u - 35.8))
		k.vis(led, Vector3(q.x, h + 2.2 + q.y, z - 0.2), Vector3(0.2, 0.2, 0.14), Color(1, 0.35, 0.15), Vector2(i / 5.0, 1.2))
	for s: float in [-1.0, 1.0]:
		k.text("2p PUSHERS • BINGO • CHANGE" if s < 0 else "PRIZES EVERY TIME*", Vector3(s * 8.5, 3.6, -dd * 0.5 - 0.02), 0.55 if s < 0 else 0.72, CYAN if s < 0 else PINK, 2.4, 160, PI)
	k.omni(Vector3(0, 3.6, -dd * 0.5 - 2.5), Color(1, 0.55, 0.3), 3.5, 14, 220)
	k.omni(Vector3(0, h + 4.0, -dd * 0.5 - 4.0), Color(1, 0.4, 0.5), 3.0, 14, 400)
	# Rows of machines.
	for r in 3:
		for i in 9:
			if i == 4:
				continue
			var p := Vector3(-10.4 + i * 2.6, 0, -4.5 + r * 5.4)
			for s: float in [-1.0, 1.0]:
				var hue := Color.from_hsv(k.rng.randf(), 0.8, 0.5)
				k.deco(Mats.flat, p + Vector3(0, 0.95, s * 0.42), Vector3(1.1, 1.9, 0.8), hue)
				k.deco(Mats.glow, p + Vector3(0, 1.35, s * 0.83), Vector3(0.85, 0.6, 0.04), Color.from_hsv(k.rng.randf(), 0.55, 0.9))
				k.deco(led, p + Vector3(0, 1.8, s * 0.84), Vector3(0.9, 0.16, 0.04), NEON[k.rng.randi() % 5], Vector2(k.rng.randf(), 0.8))
				k.deco(Mats.metal, p + Vector3(0, 0.88, s * 0.95), Vector3(1.0, 0.08, 0.3), Color(0.2, 0.2, 0.2))
			k.shape(p + Vector3(0, 0.95, 0), Vector3(1.1, 1.9, 1.7))
	k.box(wood, Vector3(0, 0.55, 9.4), Vector3(7, 1.1, 0.9), Color(0.7, 0.3, 0.3))
	k.text("CHANGE  -  NO REFUNDS", Vector3(0, 3.2, 11.65), 0.8, Color(1, 0.85, 0.3), 2.2, 80, PI)
	for x: float in [-7.0, 0.0, 7.0]:
		k.omni(Vector3(x, 4.0, 0), [PINK, Color(1, 0.8, 0.5), CYAN][int(x / 7.0) + 1], 2.4, 12, 110)
	k.at()


static func _helter(k: Kit, at: Vector3) -> void:
	k.at(at)
	var h := 16.0
	var n := 16
	for i in 10:
		var y0 := h * i / 10.0
		var y1 := h * (i + 1) / 10.0
		k.lathe(Mats.m("wood"), Vector3.ZERO, [Vector2(3.6 - y0 * 0.085, y0), Vector2(3.6 - y1 * 0.085, y1)], Color(0.8, 0.08, 0.07) if i % 2 == 0 else Color(0.95, 0.9, 0.8), n)
	k.pillar(Vector3.ZERO, 3.3, h)
	k.lathe(Mats.flat, Vector3(0, h, 0), [Vector2(2.9, 0), Vector2(2.9, 0.3), Vector2(0, 0.3)], Color(0.9, 0.7, 0.15), n)
	for i in 8:
		var v := Vector3(cos(i * TAU / 8), 0, sin(i * TAU / 8)) * 2.5
		k.beam(Mats.flat, Vector3(0, h, 0) + v, Vector3(0, h + 2.4, 0) + v, 0.14, 0.14, Color(0.95, 0.9, 0.8))
	k.lathe(Mats.flat, Vector3(0, h + 2.4, 0), [Vector2(3.1, 0), Vector2(1.2, 2.0), Vector2(0.1, 4.2), Vector2(0, 4.2)], Color(0.1, 0.3, 0.75), n)
	for i in 16:
		k.vis(led, Vector3(cos(i * TAU / 16) * 3.1, h + 2.35, sin(i * TAU / 16) * 3.1), Vector3(0.2, 0.2, 0.2), Color(1, 0.8, 0.3), Vector2(i / 8.0, 0.6))
	k.omni(Vector3(0, h + 1.2, 0), Color(1, 0.8, 0.5), 2.0, 7, 300)
	# Spiral slide with bulbs.
	var turns := 3.5
	var seg := 84
	for i in seg:
		var q := []
		for j in 2:
			var u := float(i + j) / seg
			var a := u * turns * TAU
			var y := h * (1.0 - u) + 0.4 * u
			var r := 3.6 - y * 0.085
			q.append([Vector3(cos(a) * r, y, sin(a) * r), Vector3(cos(a) * (r + 1.0), y, sin(a) * (r + 1.0))])
		k.quad(Mats.flat, q[0][1], q[0][0], q[1][0], q[1][1], Color(0.95, 0.75, 0.15))
		k.quad(Mats.flat, q[1][1] - Vector3(0, 0.1, 0), q[1][0] - Vector3(0, 0.1, 0), q[0][0] - Vector3(0, 0.1, 0), q[0][1] - Vector3(0, 0.1, 0), Color(0.6, 0.4, 0.1))
		for g: float in [1.0, -1.0]:
			var a: Vector3 = q[0][1] if g > 0 else q[1][1]
			var c: Vector3 = q[1][1] if g > 0 else q[0][1]
			k.quad(Mats.flat, c - Vector3(0, 0.1, 0), c + Vector3(0, 0.45, 0), a + Vector3(0, 0.45, 0), a - Vector3(0, 0.1, 0), Color(0.15, 0.4, 0.8))
		if i % 2 == 0:
			k.vis(led, q[0][1] + Vector3(0, 0.5, 0), Vector3(0.14, 0.14, 0.14), NEON[(i / 2) % 5], Vector2(i / 12.0, 0.7))
	k.vis(Mats.flat, Vector3(0, h + 3.5, -2.9), Vector3(6.4, 1.1, 0.14), Color(0.55, 0.03, 0.06))
	k.text("HELTER SKELTER", Vector3(0, h + 3.5, -2.99), 0.95, Color(1, 0.9, 0.4), 2.6, 400, PI)
	k.vis(Mats.flat, Vector3(0, 1.2, -3.62), Vector3(1.4, 2.4, 0.2), Color(0.05, 0.03, 0.03))
	k.spot(Vector3(-5, 0.3, -7), Vector3(0, 10, 0), Color(1, 0.8, 0.6), 7, 26, 35, 400)
	k.at()


static func _carousel(k: Kit, at: Vector3) -> void:
	k.at(at)
	k.lathe(Mats.m("wood"), Vector3.ZERO, [Vector2(5.4, 0), Vector2(5.4, 0.35), Vector2(0, 0.35)], Color(0.7, 0.3, 0.3), 20)
	k.pillar(Vector3.ZERO, 5.4, 0.35)
	k.pillar(Vector3.ZERO, 1.2, 4.0)
	k.at()
	var s := Spin.new()
	s.position = at
	s.speed = 0.55
	s.reach = 260.0
	k.root.add_child(s)
	var b := Kit.new(s, k.body, "Horses")
	b.lathe(Mats.flat, Vector3(0, 0.36, 0), [Vector2(1.2, 0), Vector2(1.2, 3.6)], Color(0.85, 0.7, 0.35), 10)
	for i in 20:
		var a0 := i * TAU / 20
		var a1 := (i + 1) * TAU / 20
		var c := Color(0.75, 0.1, 0.15) if i % 2 else Color(0.92, 0.86, 0.7)
		var e0 := Vector3(cos(a0), 0, -sin(a0))
		var e1 := Vector3(cos(a1), 0, -sin(a1))
		b.quad(Mats.flat, e0 * 5.5 + Vector3(0, 3.9, 0), Vector3(0, 5.9, 0), Vector3(0, 5.9, 0), e1 * 5.5 + Vector3(0, 3.9, 0), c)
		b.quad(Mats.flat, e0 * 5.5 + Vector3(0, 3.3, 0), e0 * 5.5 + Vector3(0, 3.95, 0), e1 * 5.5 + Vector3(0, 3.95, 0), e1 * 5.5 + Vector3(0, 3.3, 0), Color(0.85, 0.65, 0.2) if i % 2 else Color(0.15, 0.35, 0.6))
		b.vis(led, e0 * 5.55 + Vector3(0, 3.3, 0), Vector3(0.14, 0.14, 0.14), Color(1, 0.8, 0.4), Vector2(i / 4.0, 1.0))
	b.vis(Mats.glow, Vector3(0, 3.3, 0), Vector3(5.6, 0.05, 5.6), Color(1, 0.8, 0.5) * 0.7)
	for i in 10:
		var a := i * TAU / 10
		b.at(Vector3(cos(a) * 4.1, 1.05 + 0.25 * sin(i * 2.2), -sin(a) * 4.1), a)
		var c: Color = [Color(0.9, 0.88, 0.82), Color(0.15, 0.12, 0.1), Color(0.6, 0.35, 0.15)][i % 3]
		b.cyl(Mats.metal, Vector3(0, -0.9, 0), 0.04, 0.04, 3.4, Color(0.9, 0.7, 0.25), 5)
		b.vis(Mats.flat, Vector3(0, 0, 0), Vector3(0.4, 0.5, 1.1), c)
		b.beam(Mats.flat, Vector3(0, 0.1, 0.45), Vector3(0, 0.75, 0.75), 0.24, 0.32, c)
		b.beam(Mats.flat, Vector3(0, 0.75, 0.65), Vector3(0, 0.55, 1.05), 0.2, 0.22, c)
		b.vis(Mats.flat, Vector3(0, 0.28, 0), Vector3(0.44, 0.1, 0.45), NEON[i % 5] * 0.6)
		for q: Vector2 in [Vector2(-0.13, 0.42), Vector2(0.13, 0.5), Vector2(-0.13, -0.42), Vector2(0.13, -0.5)]:
			b.beam(Mats.flat, Vector3(q.x, -0.2, q.y), Vector3(q.x, -0.75, q.y * 1.5), 0.1, 0.1, c)
	b.done(0)
	k.omni(at + Vector3(0, 2.8, 0), Color(1, 0.75, 0.45), 3.0, 10, 180)


static func _wheel(parent: Node3D, body: StaticBody3D) -> void:
	var y := pier_y()
	var k := Kit.new(parent, body, "FerrisWheel", Transform3D(Basis.IDENTITY, Vector3(PIER.x - 2.0, y, PIER.z + PIER_LEN + 46.0)))
	var r := 33.0
	var hub := r + 4.8
	var white := Color(0.85, 0.87, 0.9)
	for z: float in [-1.0, 1.0]:
		for x: float in [-1.0, 1.0]:
			k.beam(Mats.metal, Vector3(x * 13.0, 0, z * 6.4), Vector3(0, hub, z * 2.6), 0.9, 0.9, white, true)
			k.vis(Mats.m("concrete_wall"), Vector3(x * 13.0, 0.3, z * 6.4), Vector3(2.2, 0.6, 2.2))
			k.beam(led, Vector3(x * 13.0, 0.5, z * 6.95), Vector3(x * 0.4, hub, z * 3.12), 0.18, 0.1, Color.WHITE, false, null, Vector2(0.5, -1))
		k.beam(Mats.metal, Vector3(-7.4, hub * 0.43, z * 4.75), Vector3(7.4, hub * 0.43, z * 4.75), 0.5, 0.5, white)
	k.beam(Mats.metal, Vector3(0, hub, -3.4), Vector3(0, hub, 3.4), 1.6, 1.6, white)
	# Boarding platform with steps, ticket box, gates.
	k.box(Mats.m("wood"), Vector3(0, 0.45, 0), Vector3(12, 0.9, 5.0), Color(0.7, 0.3, 0.3))
	for i in 5:
		k.vis(Mats.m("wood"), Vector3(0, 0.08 + i * 0.08, -4.3 + i * 0.4), Vector3(5, 0.17 + i * 0.16, 0.42), Color(0.75, 0.6, 0.5))
	k.ramp(Vector3(0, -0.03, -4.7), Vector3(0, 0.9, -2.45), 5.0)
	k.fence(Vector3(-6, 0.9, 2.4), Vector3(6, 0.9, 2.4), 1.1, white)
	k.at(Vector3(-8.5, 0, -6.0), PI)
	_stall(k, "WHEEL £3", Color(0.2, 0.5, 0.9), 3.0, 2.4)
	k.at()
	k.spot(Vector3(-18, 1, -9), Vector3(0, hub, 0), Color(0.6, 0.7, 1.0), 10, 70, 38, 900)
	k.spot(Vector3(18, 1, -9), Vector3(0, hub, 0), Color(1.0, 0.5, 0.8), 10, 70, 38, 900)
	k.done(260)
	var s := Spin.new()
	s.name = "Rotor"
	s.position = Vector3(0, hub, 0)
	s.axis = Vector3.BACK
	s.speed = 0.07
	s.reach = 1700.0
	k.root.add_child(s)
	var w := Kit.new(s, body, "Rim")
	var n := 24
	for i in n:
		var a0 := i * TAU / n
		var a1 := (i + 1) * TAU / n
		var am := (a0 + a1) * 0.5
		var p0 := Vector3(cos(a0), sin(a0), 0)
		var p1 := Vector3(cos(a1), sin(a1), 0)
		var pm := Vector3(cos(am), sin(am), 0)
		for z: float in [-1.0, 1.0]:
			var o := Vector3(0, 0, z * 1.7)
			for q: Array in [[p0, pm], [pm, p1]]:
				w.beam(Mats.metal, q[0] * r + o, q[1] * r + o, 0.3, 0.3, white)
				w.beam(Mats.metal, q[0] * (r - 3.0) + o, q[1] * (r - 3.0) + o, 0.2, 0.2, white)
			w.beam(Mats.metal, p0 * (r - 3.0) + o, pm * r + o, 0.12, 0.12, white)
			w.beam(Mats.metal, pm * r + o, p1 * (r - 3.0) + o, 0.12, 0.12, white)
			w.beam(Mats.metal, p0 * 1.0 + Vector3(0, 0, z * 2.4), p0 * (r - 3.0) + o, 0.12, 0.12, white)
			# LEDs: rim ring, spokes, inner ring.
			for j in 4:
				var a := lerpf(a0, a1, (j + 0.5) / 4.0)
				var v := Vector3(cos(a), sin(a), 0)
				w.vis(led, v * (r + 0.1) + o * 1.15, Vector3(1.0, 1.0, 0.3), Color.WHITE, Vector2((i + j / 4.0) / n, -1))
				w.vis(led, v * (r - 3.0) + o * 1.15, Vector3(0.45, 0.45, 0.2), Color(1, 0.85, 0.6), Vector2(i / 2.0 + j / 8.0, 0.7))
			w.beam(led, p0 * 12.0 + Vector3(0, 0, z * 2.35), p0 * (r - 4.0) + o * 1.12, 0.2, 0.14, Color.WHITE, false, null, Vector2(i / 12.0 + 0.5, -1))
			for j in 5:
				w.vis(led, p0 * (3.0 + j * 1.8) + Vector3(0, 0, z * 2.5), Vector3(0.4, 0.4, 0.2), Color.WHITE, Vector2(j / 8.0 + i / 24.0, -1))
		w.beam(Mats.metal, p0 * r - Vector3(0, 0, 1.7), p0 * r + Vector3(0, 0, 1.7), 0.2, 0.2, white)
		if i % 2 == 0:
			var g := Node3D.new()
			g.position = p0 * r
			s.add_child(g)
			s.level.append(g)
			var c := Kit.new(g, body, "Cabin%d" % i)
			var col := NEON[(i / 2) % 5].lerp(Color(0.5, 0.5, 0.5), 0.15) * 0.7
			c.lathe(Mats.flat, Vector3(0, -2.6, 0), [Vector2(0.7, 0), Vector2(1.25, 0.25), Vector2(1.35, 1.0)], col * 1.4, 10)
			c.lathe(Mats.glow, Vector3(0, -1.6, 0), [Vector2(1.1, 0), Vector2(1.1, 0.6)], Color(1, 0.75, 0.45) * 0.5, 10)
			c.lathe(led, Vector3(0, -1.62, 0), [Vector2(1.37, 0), Vector2(1.37, 0.1)], NEON[(i / 2) % 5], 10, null, Vector2(0.3, 0.0))
			c.lathe(Mats.glow, Vector3(0, -1.0, 0), [Vector2(1.3, 0), Vector2(0.6, 0.5), Vector2(0.05, 0.75)], col * 1.2, 10)
			c.vis(Mats.glow_hot, Vector3(0, -1.05, 0), Vector3(0.6, 0.08, 0.6), Color(1, 0.8, 0.5))
			for q in 4:
				c.beam(Mats.metal, Vector3(cos(q * PI * 0.5) * 1.1, -1.7, sin(q * PI * 0.5) * 1.1), Vector3(cos(q * PI * 0.5) * 1.1, -0.95, sin(q * PI * 0.5) * 1.1), 0.07, 0.07, white)
			c.beam(Mats.metal, Vector3(0, -0.4, 0), Vector3.ZERO, 0.12, 0.12, white)
			c.done(0)
	w.cyl(Mats.metal, Vector3(0, 0, 0), 0.1, 0.1, 0.1, white, 5)
	for z: float in [-1.0, 1.0]:
		for i in 5:
			var ring := 1.6 + i * 0.45
			for j in 12:
				var a := j * TAU / 12
				w.vis(led, Vector3(cos(a) * ring, sin(a) * ring, z * 3.3), Vector3(0.22, 0.22, 0.1), NEON[i], Vector2(i / 5.0, 0.5))
	w.done(0)


static func _kiosks(parent: Node3D, body: StaticBody3D) -> void:
	var names := ["ICE CREAM", "FISH & CHIPS", "ROCK SHOP", "BUCKET & SPADE", "COCKLES", "DECKCHAIRS", "TEAS & COFFEE", "SEA VIEW SNACKS"]
	var at := [[-430.0, 662.85, 3.266], [-372.0, 651.1, 3.5], [-300.0, 630.35, 3.387], [-276.0, 625.85, 3.266], [-150.0, 633.35, 3.017], [-96.0, 639.6, 3.142], [-20.0, 639.1, 3.266], [40.0, 632.6, 3.266]]
	for k in at.size():
		var c := Kit.new(parent, body, "Kiosk%d" % k, site(at[k][0], at[k][1], at[k][2], 0.1))   # Customers stand on the pavement.
		c.vis(Mats.m("concrete_wall"), Vector3(0, -0.6, 0), Vector3(5.2, 1.16, 3.8))
		_stall(c, names[k % names.size()], NEON[k % 5].lerp(Color(0.7, 0.7, 0.7), 0.15), 4.6, 3.0)
		c.done(120, 320)


# ---------------------------------------------------------------- lighthouse and hill

static func _lighthouse(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "Lighthouse", site(452, 688, 0.0))
	var white := Color(0.95, 0.94, 0.9)
	var red := Color(0.75, 0.07, 0.05)
	var st := Mats.m("stone")
	k.lathe(st, Vector3.ZERO, [Vector2(5.2, -3), Vector2(5.0, 1.2), Vector2(0, 1.2)], Color.WHITE, 20)
	k.pillar(Vector3(0, -3, 0), 5.0, 4.2)
	var h := 27.0
	var r := func(y: float) -> float: return 3.5 - 1.3 * sqrt(y / h)
	for i in 10:
		var y0 := h * i / 10.0
		var y1 := h * (i + 1) / 10.0
		k.lathe(Mats.m("render"), Vector3(0, 1.2, 0), [Vector2(r.call(y0), y0), Vector2(r.call(y1), y1)], red if (i / 2) % 2 == 1 else white, 20)
	k.pillar(Vector3(0, 1.2, 0), 3.2, h)
	k.lathe(Mats.m("concrete_wall"), Vector3(0, h + 1.2, 0), [Vector2(2.2, -0.9), Vector2(3.3, 0), Vector2(3.3, 0.3), Vector2(0, 0.3)], white, 20)
	for i in 16:
		var a := i * TAU / 16
		var c := (i + 1) * TAU / 16
		k.fence(Vector3(cos(a) * 3.2, h + 1.5, sin(a) * 3.2), Vector3(cos(c) * 3.2, h + 1.5, sin(c) * 3.2), 1.1, Color(0.1, 0.1, 0.1), 2.0, 2, false)
	var y := h + 1.5
	k.lathe(Mats.m("render"), Vector3(0, y, 0), [Vector2(1.7, 0), Vector2(1.7, 0.8)], red, 12)
	k.lathe(Mats.glass, Vector3(0, y, 0), [Vector2(1.65, 0.8), Vector2(1.65, 3.2)], Color(1, 0.9, 0.7, 0.15), 12)
	k.lathe(Mats.glow_hot, Vector3(0, y, 0), [Vector2(0.45, 0.9), Vector2(0.7, 1.9), Vector2(0.45, 2.9)], Color(1, 0.85, 0.55), 10)
	k.lathe(Mats.metal, Vector3(0, y, 0), [Vector2(1.95, 3.2), Vector2(1.5, 4.2), Vector2(0.4, 5.0), Vector2(0.3, 5.5), Vector2(0.03, 7.4), Vector2(0, 7.4)], red, 12)
	for i in 12:
		var a := i * TAU / 12
		k.beam(Mats.metal, Vector3(cos(a) * 1.66, y + 0.8, sin(a) * 1.66), Vector3(cos(a) * 1.66, y + 3.2, sin(a) * 1.66), 0.07, 0.07, Color(0.1, 0.1, 0.1))
	for i in 4:
		k.at(Vector3(0, 0, 0), i * 1.9)
		k.window(Vector3(0, 6.0 + i * 5.4, r.call(5.0 + i * 5.4) - 0.05), 0.7, 1.2, Color(1, 0.7, 0.35) * 0.8 if i % 2 == 0 else Color(0, 0, 0, 0))
	k.at(Vector3.ZERO, PI)
	k.box(st, Vector3(0, 2.5, 3.5), Vector3(2.4, 2.8, 0.9))
	k.vis(Mats.m("wood"), Vector3(0, 2.35, 3.97), Vector3(1.1, 2.2, 0.1), Color(0.15, 0.3, 0.5))
	k.omni(Vector3(0, 4.3, 5), WARM, 2.5, 11, 160)
	k.vis(Mats.glow_hot, Vector3(0, 4.05, 4.0), Vector3(0.25, 0.3, 0.2), WARM)
	for i in 5:
		k.box(st, Vector3(0, 1.0 - i * 0.22, 5.1 + i * 0.35), Vector3(2.6, 0.24, 0.6))
	# Keeper's cottage.
	k.at(Vector3(-8.0, 0, 5.5), PI)
	_cottage(k, 7.6, 5.4, Mats.m("render"), white)
	# Low wall with a gate to the road (north), beacon spots.
	k.at()
	for q: Array in [[Vector3(-12, 0.3, -12), Vector3(-2, 0.3, -12)], [Vector3(2, 0.3, -12), Vector3(12, 0.3, -12)], [Vector3(-12, 0.3, -12), Vector3(-12, 0.3, 12)], [Vector3(12, 0.3, -12), Vector3(12, 0.3, 12)], [Vector3(-12, 0.3, 12), Vector3(12, 0.3, 12)]]:
		k.beam(st, q[0], q[1], 0.45, 1.6, Color.WHITE, true)
	k.spot(Vector3(8, 0.5, -9), Vector3(0, 18, 0), Color(1, 0.9, 0.75), 9, 40, 30, 600)
	k.spot(Vector3(-9, 0.5, -9), Vector3(0, 18, 0), Color(1, 0.9, 0.75), 9, 40, 30, 600)
	k.done(200)
	var s := Spin.new()
	s.name = "Beam"
	s.position = Vector3(0, y + 1.9, 0)
	s.speed = 0.55
	s.reach = 2200.0
	k.root.add_child(s)
	var w := Kit.new(s, body, "Shafts")
	for g: float in [-1.0, 1.0]:
		_shaft(w, Vector3(0, 0, g * 0.6), Vector3(0, -0.035, g), 260.0, 0.5, 11.0, Color(1.0, 0.9, 0.68, 0.34))
		var o := w.spot(Vector3.ZERO, Vector3(0, -0.05, g), Color(1, 0.9, 0.7), 40.0, 230.0, 5.0, 1500.0)
		o.spot_attenuation = 0.9
	var mi := w.done(0).get_child(-1) as MeshInstance3D
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Visible light cone.
static func _shaft(k: Kit, a: Vector3, dir: Vector3, len: float, r0: float, r1: float, col: Color) -> void:
	var bas := Basis.looking_at(dir.normalized(), Vector3.UP if absf(dir.normalized().y) < 0.98 else Vector3.RIGHT)
	var e := a + dir.normalized() * len
	var n := 40
	for i in n:
		var d0 := bas.x * cos(i * TAU / n) + bas.y * sin(i * TAU / n)
		var d1 := bas.x * cos((i + 1) * TAU / n) + bas.y * sin((i + 1) * TAU / n)
		k.raw(beam_mat, [a + d0 * r0, e + d0 * r1, e + d1 * r1, a + d1 * r0], [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)], col, false, null, Vector2.ZERO, [d0, d0, d1, d1])


## Small house, front +z.
static func _cottage(k: Kit, w: float, d: float, wall: Material, col: Color) -> void:
	k.box(wall, Vector3(0, 0.9, 0), Vector3(w, 3.8, d), col)
	k.gable(Mats.m("roof_slate"), wall, Vector3(0, 2.8, 0), 0, w, d, 2.0, 0.35, Color.WHITE, col)
	k.box(Mats.m("brick_red"), Vector3(w * 0.35, 4.4, -0.6), Vector3(0.7, 1.9, 0.6))
	k.vis(Mats.m("wood"), Vector3(0, 1.05, d * 0.5 + 0.03), Vector3(0.95, 2.1, 0.08), Color(0.5, 0.12, 0.1))
	for s: float in [-1.0, 1.0]:
		k.window(Vector3(s * w * 0.32, 1.5, d * 0.5), 1.1, 1.2, Color(1, 0.68, 0.34) * 0.7)


static func _viewpoint(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "Viewpoint", site(664.5, -318.4, -1.0492, 0.12))
	var st := Mats.m("stone")
	k.vis(st, Vector3(0, -2.02, 0), Vector3(26, 4.0, 18))
	k.floor(Mats.m("paving"), -13, -9, 13, 9, 0)
	k.shape(Vector3(0, -2, 0), Vector3(26, 4, 18))
	# Kerbless link to the end of the road behind it.
	var back := Vector3(0, 0, -9)
	var rd := k.xf.affine_inverse() * Vector3(691, ground(691, -331) - 0.1, -331)
	k.quad(Mats.m("paving"), Vector3(6, 0, back.z), Vector3(rd.x + 4, rd.y, rd.z), Vector3(rd.x - 4, rd.y, rd.z), Vector3(-6, 0, back.z), Color(0.9, 0.9, 0.9), true)
	for q: Array in [[Vector3(-12.7, 0, 8.7), Vector3(12.7, 0, 8.7)], [Vector3(-12.7, 0, -8.7), Vector3(-12.7, 0, 8.7)], [Vector3(12.7, 0, -8.7), Vector3(12.7, 0, 8.7)]]:
		k.beam(st, q[0] + Vector3(0, -1.6, 0), q[1] + Vector3(0, -1.6, 0), 0.8, 4.0, Color(0.9, 0.88, 0.85), true)
		k.fence(q[0] + Vector3(0, 0.4, 0), q[1] + Vector3(0, 0.4, 0), 0.85, Color(0.07, 0.1, 0.1), 1.6, 3)
	for x: float in [-12.7, 0.0, 12.7]:
		k.box(st, Vector3(x, 0.6, 8.7), Vector3(1.0, 1.4, 1.0))
		k.ball(st, Vector3(x, 1.6, 8.7), 0.42, Color.WHITE, 10)
	# Coin telescopes.
	for x: float in [-9.0, -3.6, 3.6, 9.0]:
		var p := Vector3(x, 0, 7.6)
		k.cyl(Mats.metal, p, 0.2, 0.14, 0.12, Color(0.1, 0.25, 0.4), 8, k.d)
		k.cyl(Mats.metal, p, 0.07, 0.07, 1.25, Color(0.1, 0.25, 0.4), 8, k.d)
		k.beam(Mats.metal, p + Vector3(0, 1.42, -0.35), p + Vector3(0, 1.36, 0.4), 0.3, 0.26, Color(0.1, 0.25, 0.4), false, k.d)
		k.beam(Mats.metal, p + Vector3(0, 1.36, 0.4), p + Vector3(0, 1.35, 0.55), 0.2, 0.18, Color(0.6, 0.6, 0.62), false, k.d)
		k.deco(Mats.metal, p + Vector3(0.19, 1.42, -0.1), Vector3(0.08, 0.16, 0.12), Color(0.8, 0.65, 0.2))
		k.box(Mats.m("concrete_wall"), p + Vector3(0, 0.08, -0.5), Vector3(0.7, 0.16, 0.5))
		k.pillar(p, 0.2, 1.5)
	for x: float in [-6.3, 0.0, 6.3]:
		k.bench(Vector3(x, 0, 2.5))
	for x: float in [-12.0, 12.0]:
		k.lamp(Vector3(x, 0, 0), 4.2)
		k.lamp(Vector3(x, 0, -8.0), 4.2, WARM, false)
	# Orientation table.
	k.box(st, Vector3(0, 0.5, 6.6), Vector3(2.2, 1.0, 0.7))
	k.beam(Mats.metal, Vector3(0, 1.0, 6.25), Vector3(0, 1.12, 6.95), 2.3, 0.06, Color(0.75, 0.6, 0.3))
	k.text("BEACON HILL  47 m\nHOME IS OUT THERE SOMEWHERE", Vector3(0, 0.55, 6.24), 0.16, Color(0.9, 0.85, 0.7), 1.0, 30, PI)
	# Snack van that never opens.
	k.at(Vector3(9.5, 0, -5.2), -PI * 0.5)
	_stall(k, "THE LAST CHIP", Color(0.85, 0.3, 0.15), 4.2, 2.4)
	k.at()
	k.done(160)


static func _lattice(k: Kit, c: Vector3, w0: float, w1: float, h: float, n: int, t: float, bands: Array) -> void:
	var q: Array[Vector2] = [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]
	for i in n:
		var u0 := float(i) / n
		var u1 := float(i + 1) / n
		var a := lerpf(w0, w1, u0) * 0.5
		var e := lerpf(w0, w1, u1) * 0.5
		var col: Color = bands[(i * bands.size() / n) % bands.size()] if bands.size() > 2 else bands[(i / 2) % bands.size()]
		for j in 4:
			var j1 := (j + 1) % 4
			var p0 := c + Vector3(q[j].x * a, h * u0, q[j].y * a)
			var p1 := c + Vector3(q[j].x * e, h * u1, q[j].y * e)
			var r0 := c + Vector3(q[j1].x * a, h * u0, q[j1].y * a)
			var r1 := c + Vector3(q[j1].x * e, h * u1, q[j1].y * e)
			k.beam(Mats.metal, p0, p1, t, t, col)
			k.beam(Mats.metal, p0, r1, t * 0.55, t * 0.55, col)
			k.beam(Mats.metal, r0, p1, t * 0.55, t * 0.55, col)
			k.beam(Mats.metal, p1, r1, t * 0.6, t * 0.6, col)


static func _mast(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "RadioMast", site(710, -496, 0.0))
	var red := Color(0.75, 0.1, 0.06)
	var white := Color(0.85, 0.85, 0.85)
	for x: float in [-3.0, 3.0]:
		for z: float in [-3.0, 3.0]:
			k.box(Mats.m("concrete_wall"), Vector3(x, -0.6, z), Vector3(1.6, 2.4, 1.6))
	k.shape(Vector3(0, 6, 0), Vector3(6, 12, 6))
	_lattice(k, Vector3(0, 0.4, 0), 6.0, 1.6, 48.0, 16, 0.26, [red, white])
	k.cyl(Mats.metal, Vector3(0, 48, 0), 0.35, 0.16, 12.0, white, 8)
	for y: float in [18.0, 33.0, 48.4, 60.2]:
		for s: float in [-1.0, 1.0]:
			var w := lerpf(3.0, 0.9, minf(y / 48.0, 1.0)) if y < 55 else 0.0
			k.vis(led, Vector3(s * w, y, s * w), Vector3(0.6, 0.6, 0.6), Color(1, 0.05, 0.03) * 1.3, Vector2(0.0 if y < 40 else 0.5, 0.4))
	# Dishes and drums.
	for q: Array in [[24.0, 0.4, 1.5], [28.0, 2.6, 1.1], [36.0, 4.0, 1.3], [40.0, 1.4, 0.9], [44.0, 5.2, 0.8]]:
		var r := lerpf(3.0, 0.8, q[0] / 48.0)
		var v := Vector3(sin(q[1]), 0, cos(q[1]))
		k.beam(Mats.metal, v * r + Vector3(0, q[0], 0), v * (r + 0.9) + Vector3(0, q[0], 0), q[2] * 1.5, q[2] * 1.5, white)
	k.at(Vector3(6.5, 0, 3), 0.0)
	k.box(Mats.m("concrete_wall"), Vector3(0, 1.0, 0), Vector3(4.6, 3.6, 3.4))
	k.vis(Mats.m("roof_flat"), Vector3(0, 2.9, 0), Vector3(5.0, 0.2, 3.8))
	k.vis(Mats.metal, Vector3(-0.8, 1.1, 1.72), Vector3(1.0, 2.1, 0.06), Color(0.15, 0.3, 0.2))
	k.vis(Mats.glow_hot, Vector3(-0.8, 2.4, 1.8), Vector3(0.4, 0.15, 0.15), COOL)
	k.omni(Vector3(-0.8, 2.3, 2.6), COOL, 2.0, 9, 120)
	k.at()
	for q: Array in [[Vector3(-9, 0, -9), Vector3(9, 0, -9)], [Vector3(-9, 0, -9), Vector3(-9, 0, 9)], [Vector3(9, 0, -9), Vector3(9, 0, 9)], [Vector3(-9, 0, 9), Vector3(4, 0, 9)]]:
		k.fence(q[0], q[1], 2.2, Color(0.3, 0.32, 0.32), 2.2, 3)
	k.text("DANGER\nRADIO 1 PLAYS HERE", Vector3(-3, 1.4, 9.1), 0.24, Color(1, 0.85, 0.1), 1.0, 40)
	k.done(180)


static func _hill_sign(parent: Node3D, body: StaticBody3D) -> void:
	var o := Vector3(556, 0, -298)
	var yaw := -0.847
	var k := Kit.new(parent, body, "HillSign", Transform3D.IDENTITY)
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(0.95, 0.95, 0.92)
	paint.roughness = 0.6
	paint.emission_enabled = true
	paint.emission = Color(1.0, 0.95, 0.82)
	paint.emission_energy_multiplier = 0.42
	var bas := Basis(Vector3.UP, yaw)
	var word := "BEACON HILL"
	var step := 10.0
	for i in word.length():
		if word[i] == " ":
			continue
		var x := (i - (word.length() - 1) * 0.5) * step
		# Each letter stands at its own height and leans a little, as if put up by volunteers.
		var c := o + bas * Vector3(x, 0, -sin(PI * (x / 110.0 + 0.5)) * 5.0)
		var y := maxf(ground(c.x, c.z), ground(c.x + 2, c.z)) + 4.0
		k.at(Vector3(c.x, y, c.z), yaw)
		var stand := k.m
		k.m = stand * Transform3D(Basis(Vector3.BACK, sin(i * 2.7) * 0.05), Vector3.ZERO)
		k.board_letter(word[i], 7.4, 12.0, 1.9, paint)
		k.m = stand
		for s: float in [-1.0, 1.0]:
			for g: float in [0.0, 1.0]:
				var foot := Vector3(s * 2.6, 0, -0.6 - g * 4.4)
				var w := k.m * foot
				foot.y = ground(w.x, w.z) - y - 0.6
				k.beam(Mats.metal, foot, Vector3(s * 2.6, 10.6 if g == 0.0 else 8.0, -0.6), 0.2, 0.2, Color(0.25, 0.22, 0.2))
			k.beam(Mats.metal, Vector3(s * 2.6, 0.5, -0.6), Vector3(-s * 2.6, 10.4, -0.6), 0.12, 0.12, Color(0.25, 0.22, 0.2))
		k.shape(Vector3(0, 4.0, 0), Vector3(6.5, 16, 0.8))
		var f := Vector3(0, 0, 7.0)
		var fw := k.m * f
		f.y = ground(fw.x, fw.z) - y + 0.5
		k.deco(Mats.metal, f, Vector3(1.2, 0.5, 0.5), Color(0.1, 0.1, 0.1))
		k.vis(Mats.glow_hot, f + Vector3(0, 0.27, 0), Vector3(1.0, 0.04, 0.35), Color(1, 0.93, 0.8))
		k.spot(f + Vector3(0, 0.4, 0), Vector3(0, 6.0, 0), Color(1, 0.93, 0.8), 10.0, 24.0, 48.0, 900.0)
	k.at()
	k.done(350)


# ---------------------------------------------------------------- old town

static func _castle(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "Castle", site(-502, -284, 2.2, 0.0))
	var st := Mats.m("stone")
	var c0 := Color(0.86, 0.82, 0.74)
	k.floor(Mats.m("gravel"), -19, -17, 19, 17, 0.09, Color(0.8, 0.78, 0.7))
	# Curtain walls, broken tops. The south side (front) has the gate.
	var wall := func(a: Vector3, e: Vector3, hs: Array) -> void:
		var n := hs.size()
		for i in n:
			var p := a.lerp(e, float(i) / n)
			var q := a.lerp(e, float(i + 1) / n)
			var h: float = hs[i]
			if h <= 0.0:
				continue
			k.beam(st, p + Vector3(0, h * 0.5 - 1.0, 0), q + Vector3(0, h * 0.5 - 1.0, 0), 1.7, h + 2.0, c0 * (0.92 + 0.1 * k.rng.randf()), true)
			if h > 5.5:   # battlements
				for j in 2:
					var t := p.lerp(q, 0.25 + j * 0.5)
					k.vis(st, t + Vector3(0, h + 0.45, 0), Vector3(1.0, 0.95, 1.0), c0)
	wall.call(Vector3(-18, 0, -16), Vector3(18, 0, -16), [7.0, 7.0, 7.0, 6.0, 4.6, 3.0, 2.0, 3.6, 5.8, 7.0, 7.0])
	wall.call(Vector3(-18, 0, 16), Vector3(-18, 0, -16), [7.0, 6.4, 5.0, 2.2, 0.0, 0.0, 1.4, 4.0, 6.5, 7.0])
	wall.call(Vector3(18, 0, -16), Vector3(18, 0, 16), [7.0, 7.0, 5.7, 6.2, 7.0, 7.0, 4.4, 3.0, 5.0, 7.0])
	wall.call(Vector3(-18, 0, 16), Vector3(-6.4, 0, 16), [7.0, 7.0, 6.0, 7.0])
	wall.call(Vector3(6.4, 0, 16), Vector3(18, 0, 16), [7.0, 5.2, 4.0, 7.0])
	# Gatehouse.
	k.arch(st, -4.6, 4.6, -2.1, 2.1, -1.0, 2.8, 2.2, 9.4, 13.6, 18.4, c0, true)
	for x: float in [-1.0, 1.0]:
		k.lathe(st, Vector3(x * 5.6, 0, 17.2), [Vector2(2.6, -2), Vector2(2.3, 1), Vector2(2.2, 10.6), Vector2(2.5, 11.0), Vector2(2.5, 11.8), Vector2(1.9, 11.8)], c0, 12)
		k.pillar(Vector3(x * 5.6, -1, 17.2), 2.25, 12.5)
		for i in 8:
			k.vis(st, Vector3(x * 5.6 + cos(i * TAU / 8) * 2.15, 12.3, 17.2 + sin(i * TAU / 8) * 2.15), Vector3(0.8, 1.1, 0.8), c0)
		k.vis(Mats.glow, Vector3(x * 5.6, 6.0, 19.45), Vector3(0.18, 1.6, 0.1), WARM)
		k.beam(Mats.metal, Vector3(x * 2.7, 3.0, 18.5), Vector3(x * 2.7, 3.7, 18.8), 0.08, 0.08, Color(0.1, 0.1, 0.1))
		k.vis(Mats.glow_hot, Vector3(x * 2.7, 3.85, 18.85), Vector3(0.25, 0.35, 0.25), Color(1, 0.5, 0.15))
	k.omni(Vector3(0, 4.2, 19.6), Color(1, 0.55, 0.2), 3.0, 13, 160)
	k.beam(st, Vector3(-4.4, 9.6, 18.2), Vector3(4.4, 9.6, 18.2), 0.5, 0.5, c0 * 0.85)
	# Corner towers: two whole, one stump.
	for q: Array in [[-18.0, -16.0, 11.0, 3.4], [18.0, -16.0, 14.0, 3.8], [18.0, 16.0, 5.0, 3.2], [-18.0, 16.0, 9.0, 3.0]]:
		var p := Vector3(q[0], 0, q[1])
		var h: float = q[2]
		var r: float = q[3]
		k.lathe(st, p, [Vector2(r + 0.6, -2), Vector2(r + 0.1, 1.2), Vector2(r, h), Vector2(r + 0.3, h + 0.3), Vector2(r + 0.3, h + 0.8), Vector2(r - 0.7, h + 0.8), Vector2(r - 0.7, h - 1.0), Vector2(0, h - 1.0)], c0, 14)
		k.pillar(p + Vector3(0, -1, 0), r, h + 1)
		for i in 9:
			if h < 6.0 and i % 3 == 0:
				continue
			k.vis(st, p + Vector3(cos(i * TAU / 9), 0, sin(i * TAU / 9)) * (r - 0.1) + Vector3(0, h + 1.3, 0), Vector3(0.95, 1.1, 0.95), c0)
	# The keep: a tall broken square tower.
	k.at(Vector3(-4, 0, -6), 0.12)
	k.arch(st, -5.5, 5.5, -1.3, 1.3, -1, 2.0, 1.4, 12.0, 4.0, 5.5, c0, true)
	k.box(st, Vector3(-4.75, 6.5, -0.75), Vector3(1.5, 17.0, 9.5), c0)
	k.box(st, Vector3(0, 7.5, -4.75), Vector3(8.0, 19.0, 1.5), c0)
	k.box(st, Vector3(4.75, 3.6, -1.9), Vector3(1.5, 11.2, 7.2), c0)
	k.box(st, Vector3(4.75, 1.2, 2.8), Vector3(1.5, 5.0, 2.4), c0 * 0.95)
	for i in 5:
		k.vis(st, Vector3(-3.4 + i * 1.9, 17.3, -4.75), Vector3(1.0, 1.0, 1.5), c0)
		k.vis(st, Vector3(-4.75, 15.4, -4.2 + i * 1.9), Vector3(1.5, 1.0, 1.0), c0)
	for y: float in [5.5, 10.0]:
		_lancet(k, Vector3(-2.6, y + 0.4, 5.5), 1.0, 2.6, Color(1, 0.55, 0.2) * 0.8, c0)
		_lancet(k, Vector3(2.6, y + 0.4, 5.5), 1.0, 2.6, Color(1, 0.55, 0.2) * 0.8, c0)
	k.omni(Vector3(0, 3.0, 0), Color(1, 0.5, 0.18), 4.0, 13, 200)
	k.vis(Mats.glow_hot, Vector3(0, 0.4, -1), Vector3(0.7, 0.35, 0.7), Color(1, 0.35, 0.08))   # somebody's camp fire
	for i in 6:
		k.beam(Mats.m("wood"), Vector3(cos(i) * 0.8, 0.1, -1 + sin(i) * 0.8), Vector3(-cos(i) * 0.2, 0.55, -1 - sin(i) * 0.2), 0.14, 0.14, Color(0.4, 0.3, 0.2))
	k.at()
	# Fallen stones, flood lights, sign.
	for i in 26:
		var a := k.rng.randf() * TAU
		var r := k.rng.randf_range(9, 15)
		var s := k.rng.randf_range(0.35, 1.1)
		var p := Vector3(cos(a) * r, s * 0.3, sin(a) * r * 0.85)
		if absf(p.x) < 3.0 and p.z > 0.0:
			continue
		k.b.box(st, Transform3D(Basis.from_euler(Vector3(k.rng.randf() * 0.5, k.rng.randf() * 3, 0.2)), p), Vector3(s * 1.4, s, s), c0, Vector2.ZERO, true)
		k.shape(p, Vector3(s, s, s))
	for q: Array in [[Vector3(-11, 0.4, 23), Vector3(-6, 7, 16)], [Vector3(11, 0.4, 23), Vector3(6, 7, 16)], [Vector3(-24, 0.4, 0), Vector3(-8, 11, -6)], [Vector3(8, 0.4, 3), Vector3(-3, 12, -6)], [Vector3(25, 0.4, -6), Vector3(18, 9, -14)]]:
		k.spot(q[0], q[1], Color(1.0, 0.72, 0.4), 9.0, 34, 42, 420)
		k.deco(Mats.metal, q[0], Vector3(0.5, 0.4, 0.4), Color(0.05, 0.05, 0.05))
	k.box(Mats.m("wood"), Vector3(8.6, 0.8, 21.5), Vector3(2.2, 1.3, 0.12), Color(0.3, 0.2, 0.15))
	k.text("GRIMSCAR CASTLE\nEst. 1190 - Closed since 1645\nNO STAG PARTIES", Vector3(8.6, 0.95, 21.58), 0.2, Color(0.95, 0.9, 0.75), 1.0, 40)
	k.done(220)


static func _clock_tower(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "ClockTower", site(-150, -42, 0.0, 0.05))
	var st := Mats.m("stone")
	var br := Mats.m("brick_red")
	var pale := Color(1, 0.95, 0.86)
	for i in 4:
		k.box(st, Vector3(0, -0.76 + i * 0.1, 0), Vector3(10.4 - i * 1.0, 1.6, 10.4 - i * 1.0), pale)
	var y0 := 0.34
	for q in 4:
		k.at(Vector3.ZERO, q * PI * 0.5)
		k.arch(st, -2.6, 2.6, -1.1, 1.1, y0, 3.0, 1.6, 6.2, 1.6, 2.6, pale, true, q < 2)
		if q >= 2:
			k.shape(Vector3(-1.85, 3.4, 2.1), Vector3(1.5, 5.6, 1.0)); k.shape(Vector3(1.85, 3.4, 2.1), Vector3(1.5, 5.6, 1.0))
	k.at()
	k.vis(Mats.m("concrete_wall"), Vector3(0, 5.9, 0), Vector3(4.4, 0.3, 4.4), pale)
	k.omni(Vector3(0, 4.6, 0), WARM, 2.4, 9, 160)
	k.box(br, Vector3(0, 13.0, 0), Vector3(4.6, 13.6, 4.6))
	for y: float in [6.4, 11.0, 15.4, 20.0]:
		k.vis(st, Vector3(0, y, 0), Vector3(5.5, 0.5, 5.5), pale)
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			k.vis(st, Vector3(x * 2.25, 13.0, z * 2.25), Vector3(0.7, 13.6, 0.7), pale)
			k.lathe(st, Vector3(x * 2.5, 20.2, z * 2.5), [Vector2(0.45, 0), Vector2(0.45, 1.4), Vector2(0.6, 1.5), Vector2(0, 3.2)], pale, 6)
	k.box(st, Vector3(0, 22.6, 0), Vector3(4.4, 4.8, 4.4), pale)
	for q in 4:
		k.at(Vector3.ZERO, q * PI * 0.5)
		_lancet(k, Vector3(0, 8.7, 2.32), 1.1, 3.2, Color(1, 0.7, 0.35) * 0.7, pale)
		_lancet(k, Vector3(0, 13.2, 2.32), 1.1, 3.2, Color(0, 0, 0, 0), pale)
		# Clock face: lit disc, marks, hands (nearly 3 in the morning).
		var c := Vector3(0, 17.7, 2.35)
		_disc(k, Mats.metal, c + Vector3(0, 0, 0.02), 1.9, Color(0.55, 0.42, 0.14))
		_disc(k, Mats.glow, c + Vector3(0, 0, 0.06), 1.68, Color(1.0, 0.92, 0.72) * 0.9)
		for i in 12:
			var a := i * TAU / 12
			k.beam(Mats.flat, c + Vector3(sin(a) * 1.32, cos(a) * 1.32, 0.09), c + Vector3(sin(a) * 1.58, cos(a) * 1.58, 0.09), 0.12 if i % 3 else 0.2, 0.03, Color(0.02, 0.02, 0.02))
		k.beam(Mats.flat, c + Vector3(0, 0, 0.1), c + Vector3(sin(1.5) * 0.85, cos(1.5) * 0.85, 0.1), 0.17, 0.03, Color(0.02, 0.02, 0.02))
		k.beam(Mats.flat, c + Vector3(0, 0, 0.11), c + Vector3(sin(-0.35) * 1.4, cos(-0.35) * 1.4, 0.11), 0.11, 0.03, Color(0.02, 0.02, 0.02))
		k.arch(st, -1.0, 1.0, -0.6, 0.6, 21.0, 23.0, 0.9, 24.4, 2.2, 2.45, pale, true, false)
		k.quad(Mats.glow, Vector3(-0.6, 21, 2.24), Vector3(-0.6, 23.7, 2.24), Vector3(0.6, 23.7, 2.24), Vector3(0.6, 21, 2.24), Color(1, 0.6, 0.25) * 0.55)
		k.spot(Vector3(3.8, 0.6, 5.6), Vector3(0, 16, 0), Color(1, 0.8, 0.55), 6.0, 30, 26, 500)
		# Flower beds, benches, lamps around the tower.
		k.bench(Vector3(2.9, -0.02, 6.2))
		k.lamp(Vector3(5.6, -0.1, 5.6), 3.6, WARM, q % 2 == 0)
	k.at()
	k.hip(Mats.m("roof_slate"), Vector3(0, 25.0, 0), 5.2, 5.2, 7.5)
	k.vis(st, Vector3(0, 25.0, 0), Vector3(5.2, 0.35, 5.2), pale)
	k.cyl(Mats.metal, Vector3(0, 32.2, 0), 0.12, 0.03, 3.4, Color(0.8, 0.6, 0.2), 6)
	k.vis(Mats.metal, Vector3(0, 34.2, 0), Vector3(1.3, 0.3, 0.05), Color(0.8, 0.6, 0.2))
	k.done(170)


## Flat disc that faces +z.
static func _disc(k: Kit, mat: Material, c: Vector3, r: float, col: Color, n := 24) -> void:
	for i in n:
		var a0 := i * TAU / n
		var a1 := (i + 1) * TAU / n
		k.tri(mat, c, c + Vector3(cos(a1), sin(a1), 0) * r, c + Vector3(cos(a0), sin(a0), 0) * r, col)


static func _church(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "Church", CityLayout.place_xf(5))
	_slab(k, 18, 36, "paving", Color(0.8, 0.8, 0.75))
	var st := Mats.m("stone")
	var c0 := Color(0.92, 0.88, 0.8)
	var sl := Mats.m("roof_slate")
	# Nave 11 wide with low aisles, tower at the street end (front +z), chancel at the back.
	k.box(st, Vector3(0, 3.5, -3.5), Vector3(9.4, 11.0, 23.0), c0)
	k.gable(sl, st, Vector3(0, 9.0, -3.5), PI * 0.5, 23.0, 9.4, 5.4, 0.35, Color.WHITE, c0)
	for s: float in [-1.0, 1.0]:
		k.box(st, Vector3(s * 6.5, 1.4, -3.0), Vector3(3.8, 6.8, 19.0), c0)
		k.quad(sl, Vector3(s * 8.6, 4.7, 6.7) if s > 0 else Vector3(s * 8.6, 4.7, -12.7), Vector3(s * 4.6, 6.9, 6.7) if s > 0 else Vector3(s * 4.6, 6.9, -12.7), Vector3(s * 4.6, 6.9, -12.7) if s > 0 else Vector3(s * 4.6, 6.9, 6.7), Vector3(s * 8.6, 4.7, -12.7) if s > 0 else Vector3(s * 8.6, 4.7, 6.7))
		for z: float in [6.5, -12.5]:
			var a := Vector3(s * 8.4, 4.8, z)
			var e := Vector3(s * 4.7, 6.8, z)
			var g := Vector3(s * 4.7, 4.8, z)
			if (z > 0) == (s > 0): k.tri(st, g, e, a, c0)
			else: k.tri(st, a, e, g, c0)
		k.at(Vector3.ZERO, s * PI * 0.5)
		for i in 5:
			var x := (-10.8 + i * 4.0) * -s
			var hue := Color.from_hsv(fmod(0.02 + i * 0.21, 1.0), 0.75, 0.9)
			_stained(k, Vector3(x, 2.6, 8.4), 1.5, 3.2, hue, c0)
			_lancet(k, Vector3(x, 7.6, 4.7), 1.0, 1.9, Color(1, 0.7, 0.35) * 0.6, c0)
			k.vis(st, Vector3(x + 2.0, 1.2, 8.75), Vector3(0.7, 6.0, 0.9), c0 * 0.95)
		k.at()
	k.box(st, Vector3(0, 2.8, -15.6), Vector3(7.0, 9.0, 3.4), c0)
	k.gable(sl, st, Vector3(0, 7.3, -15.0), PI * 0.5, 4.4, 7.0, 4.0, 0.3, Color.WHITE, c0)
	k.at(Vector3.ZERO, PI)
	_stained(k, Vector3(0, 4.4, 17.3), 3.2, 5.0, Color(0.4, 0.5, 1.0), c0)
	k.at()
	# West tower with the door, belfry and spire (38 m).
	var z := 11.6
	k.arch(st, -3.4, 3.4, -1.3, 1.3, -1.5, 2.2, 1.7, 8.0, 12.6, 15.0, c0, true)
	k.box(st, Vector3(0, 3.0, 10.4), Vector3(6.8, 10.0, 4.4), c0)
	k.box(st, Vector3(0, 13.0, z), Vector3(6.6, 10.2, 6.6), c0)
	k.vis(Mats.m("wood"), Vector3(0, 1.6, 12.68), Vector3(2.6, 3.4, 0.12), Color(0.4, 0.2, 0.12))
	k.omni(Vector3(0, 3.4, 16.4), WARM, 2.2, 9, 120)
	for y: float in [8.1, 13.2, 18.1]:
		k.vis(st, Vector3(0, y, z), Vector3(7.2, 0.4, 7.2), c0 * 0.88)
	for q in 4:
		k.at(Vector3(0, 0, z), q * PI * 0.5)
		for x: float in [-1.3, 1.3]:
			_lancet(k, Vector3(x, 15.8, 3.3), 1.2, 3.4, Color(1, 0.55, 0.2) * 0.4, c0)
		if q != 2:
			_disc(k, Mats.glow, Vector3(0, 11.0, 3.36), 1.0, Color(1, 0.9, 0.7) * 0.8, 16)
			k.beam(Mats.flat, Vector3(0, 11, 3.4), Vector3(0.55, 11.1, 3.4), 0.1, 0.03, Color(0.02, 0.02, 0.02))
			k.beam(Mats.flat, Vector3(0, 11, 3.4), Vector3(-0.3, 11.8, 3.4), 0.07, 0.03, Color(0.02, 0.02, 0.02))
		k.vis(st, Vector3(3.3, 8.4, 3.3), Vector3(1.0, 19.4, 1.0), c0)
		k.lathe(st, Vector3(3.3, 18.1, 3.3), [Vector2(0.65, 0), Vector2(0.6, 1.4), Vector2(0, 4.2)], c0, 6)
	k.at()
	k.lathe(sl, Vector3(0, 18.2, z), [Vector2(3.5, 0), Vector2(2.3, 5.5), Vector2(1.1, 13.0), Vector2(0.0, 19.6)], Color.WHITE, 8, null, Vector2.ZERO, false, PI / 8)
	k.beam(Mats.metal, Vector3(0, 37.6, z), Vector3(0, 39.6, z), 0.12, 0.12, Color(0.8, 0.6, 0.2))
	k.beam(Mats.metal, Vector3(-0.5, 39.0, z), Vector3(0.5, 39.0, z), 0.12, 0.12, Color(0.8, 0.6, 0.2))
	k.spot(Vector3(8, 0.5, 17.5), Vector3(0, 24, z), Color(1, 0.75, 0.45), 9, 46, 26, 500)
	k.spot(Vector3(-8, 0.5, 17.5), Vector3(0, 24, z), Color(1, 0.75, 0.45), 9, 46, 26, 500)
	# Graveyard in front: wall, gate, crooked stones. The wall follows the ground.
	var g := func(x: float, zz: float) -> Vector3:
		var w := k.xf * Vector3(x, 0, zz)
		return Vector3(x, ground(w.x, w.z) - k.xf.origin.y, zz)
	var ring := [Vector2(1.8, 19.6), Vector2(10.2, 19.6), Vector2(10.2, 9.0), Vector2(10.2, -2.0)]
	for s: float in [-1.0, 1.0]:
		for i in 3:
			var a: Vector3 = g.call(ring[i].x * s, ring[i].y)
			var e: Vector3 = g.call(ring[i + 1].x * s, ring[i + 1].y)
			for j in 3:
				var p := a.lerp(e, j / 3.0)
				var r := a.lerp(e, (j + 1) / 3.0)
				p = g.call(p.x, p.z); r = g.call(r.x, r.z)
				k.beam(st, p + Vector3(0, 0.1, 0), r + Vector3(0, 0.1, 0), 0.45, 2.2, c0 * 0.9, true)
				k.beam(st, p + Vector3(0, 1.25, 0), r + Vector3(0, 1.25, 0), 0.62, 0.16, c0)
		var gp: Vector3 = g.call(1.9 * s, 19.6)
		k.box(st, gp + Vector3(0, 0.7, 0), Vector3(0.7, 3.0, 0.7), c0)
		k.lathe(st, gp + Vector3(0, 2.2, 0), [Vector2(0.55, 0), Vector2(0, 0.7)], c0, 4, null, Vector2.ZERO, false, PI / 4)
		for i in 9:
			var q: Vector3 = g.call(s * (4.7 + (i % 3) * 1.9), 11.0 + (i / 3) * 2.6 + k.rng.randf() * 0.5)
			var t := Transform3D(Basis.from_euler(Vector3(k.rng.randf_range(-0.12, 0.12), k.rng.randf_range(-0.2, 0.2), k.rng.randf_range(-0.12, 0.12))), q + Vector3(0, 0.45, 0))
			if i % 4 == 3:
				k.b.box(st, t, Vector3(0.2, 1.5, 0.18), c0 * 0.75)
				k.b.box(st, t * Transform3D(Basis.IDENTITY, Vector3(0, 0.35, 0)), Vector3(0.75, 0.2, 0.18), c0 * 0.75)
			else:
				k.b.box(st, t, Vector3(0.7, 1.1, 0.16), c0 * k.rng.randf_range(0.6, 0.85))
			k.shape(t.origin, Vector3(0.7, 1.1, 0.25))
	k.box(Mats.m("wood"), Vector3(6.4, 1.0, 18.6) + Vector3(0, g.call(6.4, 18.6).y, 0), Vector3(2.4, 1.3, 0.12), Color(0.25, 0.2, 0.3))
	k.text("ST DYMPHNA'S\nGOD FORGIVES\nYOUR MATES WON'T", Vector3(6.4, 1.0, 18.67) + Vector3(0, g.call(6.4, 18.6).y, 0), 0.25, Color(1, 0.95, 0.8), 1.2, 50)
	k.done(170)


static func _stained(k: Kit, c: Vector3, w: float, h: float, hue: Color, stone: Color) -> void:
	_lancet(k, c, w, h, Color(1, 0.75, 0.4) * 0.8, stone)
	# Coloured panes in front of the warm light.
	var z := c.z + 0.07
	var nx := maxi(3, roundi(w / 0.5))
	var ny := int((h - w * 0.8) / 0.5)
	for i in nx:
		for j in ny:
			var x0 := c.x - w * 0.5 + w * i / nx + 0.03
			var x1 := c.x - w * 0.5 + w * (i + 1) / nx - 0.03
			var y0 := c.y - h * 0.5 + j * 0.5 + 0.03
			var col := Color.from_hsv(fmod(hue.h + 0.31 * ((i * 7 + j * 3) % 4), 1.0), 0.85, 0.75 + 0.25 * ((i + j) % 2))
			k.quad(Mats.glow, Vector3(x0, y0, z), Vector3(x0, y0 + 0.44, z), Vector3(x1, y0 + 0.44, z), Vector3(x1, y0, z), col * 0.75)


# ---------------------------------------------------------------- docks and industry

static func _docks(parent: Node3D, body: StaticBody3D) -> void:
	var yaw := -1.9222
	var top := 4.0
	var k := Kit.new(parent, body, "Docks", Transform3D(Basis(Vector3.UP, yaw), Vector3(-899, top, -478)))
	var con := Mats.m("concrete")
	k.floor(con, -70, -20, 70, 20, 0, Color(0.85, 0.85, 0.85))
	k.shape(Vector3(0, -5, 0), Vector3(140, 10, 40))
	k.vis(Mats.m("concrete_wall"), Vector3(0, -5.05, 0), Vector3(140, 10, 40), Color(0.75, 0.75, 0.72))
	# Apron from the land. It follows the ground at the inner edge.
	var n := 14
	for i in n:
		var ps := []
		for j in 2:
			var x := -70.0 + 140.0 * (i + j) / n
			var w := k.xf * Vector3(x, 0, -34)
			ps.append(Vector3(x, minf(ground(w.x, w.z) - top + 0.03, 0.6), -34))
		k.quad(con, Vector3(ps[0].x, 0, -20), ps[0], ps[1], Vector3(ps[1].x, 0, -20), Color(0.8, 0.8, 0.78), true)
	for x: float in [-70.0, 70.0]:
		var w := k.xf * Vector3(x, 0, -34)
		var g := minf(ground(w.x, w.z) - top + 0.03, 0.6)
		var a := Vector3(x, 0, -20)
		var e := Vector3(x, g, -34)
		if x < 0:
			k.quad(Mats.m("concrete_wall"), Vector3(x, -6, -34), e, a, Vector3(x, -6, -20), Color.WHITE, true)
		else:
			k.quad(Mats.m("concrete_wall"), Vector3(x, -6, -20), a, e, Vector3(x, -6, -34), Color.WHITE, true)
	# Quay edge: yellow line, fenders, bollards, ladders.
	k.vis(Mats.flat, Vector3(0, 0.01, 18.7), Vector3(140, 0.02, 0.3), Color(0.75, 0.55, 0.05))
	k.box(Mats.m("concrete_wall"), Vector3(0, 0.12, 19.7), Vector3(140, 0.24, 0.6), Color(0.7, 0.7, 0.68))
	for i in 15:
		var x := -66.0 + i * 9.4
		k.lathe(Mats.flat, Vector3(x, 0, 18.9), [Vector2(0.28, 0), Vector2(0.22, 0.45), Vector2(0.4, 0.6), Vector2(0.4, 0.75), Vector2(0, 0.8)], Color(0.1, 0.1, 0.1), 8, k.d)
		k.pillar(Vector3(x, 0, 18.9), 0.3, 0.8)
		k.cyl(Mats.flat, Vector3(x + 4, -3.8, 20.3), 0.5, 0.5, 3.2, Color(0.03, 0.03, 0.03), 8)
	for z: float in [-2.0, 14.0]:
		for g: float in [-0.12, 0.12]:
			k.vis(Mats.metal, Vector3(0, 0.02, z + g), Vector3(136, 0.05, 0.07), Color(0.35, 0.33, 0.3))
	_crane(k, Vector3(-26, 0, 6), Color(0.85, 0.32, 0.05), -0.15)
	_crane(k, Vector3(30, 0, 6), Color(0.1, 0.32, 0.6), 0.35)
	# Container stacks.
	var hues: Array[Color] = [Color(0.65, 0.12, 0.08), Color(0.08, 0.28, 0.5), Color(0.75, 0.42, 0.06), Color(0.12, 0.38, 0.2), Color(0.6, 0.6, 0.58), Color(0.35, 0.1, 0.3)]
	for q: Array in [[-58.0, -12.0, 3], [-58.0, -8.6, 2], [-58.0, 6.0, 1], [-44.0, -12.0, 2], [-8.0, -12.0, 3], [-8.0, -8.6, 3], [6.0, -12.0, 1], [54.0, -12.0, 3], [54.0, -8.6, 3], [54.0, -5.2, 1], [60.0, 8.0, 2]]:
		for lv: int in q[2]:
			_container(k, Vector3(q[0] + k.rng.randf_range(-0.3, 0.3), 1.3 + lv * 2.6, q[1]), hues[k.rng.randi() % hues.size()])
		k.shape(Vector3(q[0], q[2] * 1.3, q[1]), Vector3(12.2, q[2] * 2.6, 2.44))
	for x: float in [-64.0, -18.0, 18.0, 64.0]:   # flood light masts
		var p := Vector3(x, 0, -17)
		k.beam(Mats.metal, p, p + Vector3(0, 18, 0), 0.35, 0.35, Color(0.3, 0.32, 0.33), true)
		k.vis(Mats.metal, p + Vector3(0, 18, 0.2), Vector3(3.6, 0.5, 0.5), Color(0.2, 0.2, 0.2))
		for j in 4:
			k.vis(Mats.glow_hot, p + Vector3(-1.35 + j * 0.9, 17.9, 0.5), Vector3(0.6, 0.4, 0.1), COOL)
		k.spot(p + Vector3(0, 17.5, 0.6), p + Vector3(0, 0, 13), Color(1, 0.93, 0.78), 26.0, 40, 62, 500)
	k.at(Vector3(24, 0, -15), 0)
	k.box(Mats.m("corrugated"), Vector3(0, 1.6, 0), Vector3(8, 3.2, 4), Color(0.7, 0.72, 0.5))
	k.window(Vector3(-1.8, 1.7, 2.0), 2.4, 1.2, Color(0.9, 0.95, 1.0) * 0.8)
	k.vis(Mats.m("wood"), Vector3(1.8, 1.05, 2.03), Vector3(1.0, 2.1, 0.08), Color(0.2, 0.3, 0.5))
	k.text("HARBOUR OFFICE", Vector3(0, 2.85, 2.06), 0.42, Color(1, 0.95, 0.8), 1.5, 90)
	k.at()
	k.done(260)
	_ship(parent, body, Transform3D(Basis(Vector3.UP, yaw), Vector3(-899, 0, -478)) * Transform3D(Basis.IDENTITY, Vector3(0, 0, 30.6)))


static func _container(k: Kit, c: Vector3, col: Color) -> void:
	k.vis(Mats.m("corrugated"), c, Vector3(12.2, 2.56, 2.44), col)
	for s: float in [-1.0, 1.0]:
		k.deco(Mats.metal, c + Vector3(s * 6.1, 0, 0), Vector3(0.14, 2.6, 2.5), col * 0.7)
		k.deco(Mats.metal, c + Vector3(s * 6.18, 0, 0.35 * s), Vector3(0.06, 2.3, 0.06), Color(0.6, 0.6, 0.6))


## Ship to shore gantry crane. The boom points to +z (the sea).
static func _crane(k: Kit, at: Vector3, col: Color, trolley: float) -> void:
	k.at(at)
	var h := 27.0
	var x := 7.5
	var z := 8.0
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			k.box(Mats.metal, Vector3(sx * x, 0.7, sz * z), Vector3(3.6, 1.2, 1.1), Color(0.15, 0.15, 0.16))
			k.vis(led, Vector3(sx * x, 1.6, sz * z + 0.5), Vector3(0.3, 0.3, 0.3), Color(1, 0.5, 0.05), Vector2(0, 0.7))
			k.beam(Mats.metal, Vector3(sx * x, 1.2, sz * z), Vector3(sx * x, h + 1, sz * z), 1.1, 1.1, col, true)
		k.beam(Mats.metal, Vector3(sx * x, 10.5, -z), Vector3(sx * x, 10.5, z), 0.9, 1.2, col)
		k.beam(Mats.metal, Vector3(sx * x, 11, -z), Vector3(sx * x, h, z), 0.5, 0.5, col)
		k.beam(Mats.metal, Vector3(sx * x, h, -z), Vector3(sx * x, h, z), 0.9, 1.0, col)
		k.beam(Mats.metal, Vector3(sx * 2.0, h + 0.8, -z - 9), Vector3(sx * 2.0, h + 0.8, z + 33), 0.7, 1.5, col)
		k.beam(Mats.metal, Vector3(sx * x, h, z), Vector3(sx * 1.6, h + 15, z), 0.7, 0.7, col)
		k.beam(Mats.metal, Vector3(sx * 1.6, h + 15, z), Vector3(sx * 2.0, h + 1.6, z + 30), 0.25, 0.25, col)
		k.beam(Mats.metal, Vector3(sx * 1.6, h + 15, z), Vector3(sx * 2.0, h + 1.6, z + 15), 0.25, 0.25, col)
		k.beam(Mats.metal, Vector3(sx * 1.6, h + 15, z), Vector3(sx * x, h, -z), 0.35, 0.35, col)
	for sz: float in [-1.0, 1.0]:
		k.beam(Mats.metal, Vector3(-x, h, sz * z), Vector3(x, h, sz * z), 1.0, 1.4, col)
		k.beam(Mats.metal, Vector3(-x, 10.5, sz * z), Vector3(x, 10.5, sz * z), 0.8, 1.0, col)
	for i in 9:
		k.vis(Mats.metal, Vector3(0, h + 0.8, -z - 8 + i * 6.8), Vector3(4.2, 0.4, 0.4), col)
		k.vis(Mats.glow_hot, Vector3(0, h - 0.05, -z - 6 + i * 6.4), Vector3(0.5, 0.12, 0.5), Color(1, 0.9, 0.7))
	k.beam(Mats.metal, Vector3(-1.6, h + 15, z), Vector3(1.6, h + 15, z), 0.7, 0.7, col)
	k.vis(led, Vector3(0, h + 15.8, z), Vector3(0.6, 0.6, 0.6), Color(1, 0.05, 0.03), Vector2(0.2, 0.5))
	k.vis(led, Vector3(0, h + 2.2, z + 33), Vector3(0.5, 0.5, 0.5), Color(1, 0.05, 0.03), Vector2(0.2, 0.5))
	k.vis(Mats.m("corrugated"), Vector3(0, h + 3.2, -z - 3), Vector3(6, 3.4, 8), Color(0.8, 0.8, 0.78))
	# Trolley, cab, hanging container.
	var tz := z + 10.0 + trolley * 30.0
	k.vis(Mats.metal, Vector3(0, h - 0.4, tz), Vector3(4.6, 0.8, 3), Color(0.2, 0.2, 0.2))
	k.vis(Mats.glass, Vector3(3.2, h - 2.2, tz), Vector3(2, 2.2, 2.4), Color(0.6, 0.9, 1, 0.35))
	k.vis(Mats.glow, Vector3(3.2, h - 1.2, tz), Vector3(1.6, 0.1, 2), Color(1, 0.9, 0.7))
	for q: Vector2 in [Vector2(-3, -0.9), Vector2(3, -0.9), Vector2(3, 0.9), Vector2(-3, 0.9)]:
		k.beam(Mats.metal, Vector3(q.x * 0.5, h - 0.8, tz + q.y), Vector3(q.x, 17.6, tz + q.y), 0.06, 0.06, Color(0.1, 0.1, 0.1))
	k.vis(Mats.metal, Vector3(0, 17.4, tz), Vector3(12, 0.4, 2.4), Color(0.8, 0.6, 0.05))
	_container(k, Vector3(0, 15.8, tz), Color(0.1, 0.35, 0.55))
	k.spot(Vector3(0, h - 0.6, tz - 5), Vector3(0, 0, tz - 5), Color(1, 0.93, 0.8), 18.0, 38, 48, 400)
	k.at()


static func _ship(parent: Node3D, body: StaticBody3D, xf: Transform3D) -> void:
	# x = along the ship (bow at +x), waterline at y = 0.
	var k := Kit.new(parent, body, "CargoShip", xf)
	var hull := Color(0.05, 0.09, 0.16)
	var red := Color(0.45, 0.08, 0.05)
	var half := func(x: float, y: float) -> float:   # half breadth
		var u := clampf((x - 22.0) / (30.0 + y * 0.6), 0.0, 1.0)
		var a := clampf((-x - 40.0) / 12.0, 0.0, 1.0)
		return 8.2 * sqrt(maxf(1.0 - u * u, 0.0)) * (1.0 - 0.35 * a * a)
	var sheer := func(x: float) -> float: return 6.4 + 2.6 * pow(clampf((x - 20.0) / 32.0, 0.0, 1.0), 2.0) + (0.6 if x < -36.0 else 0.0)
	var xs: Array[float] = []
	for i in 27:
		xs.append(-50.0 + i * 4.0)
	xs.append(57.0)
	for i in xs.size() - 1:
		var x0 := xs[i]
		var x1 := xs[i + 1]
		for s: float in [-1.0, 1.0]:
			var lv := [-2.0, 0.9, 4.0, 1e9]
			for j in 3:
				var q := []
				for p: Array in [[x0, j], [x0, j + 1], [x1, j + 1], [x1, j]]:
					var y: float = minf(lv[p[1]], sheer.call(p[0]))
					q.append(Vector3(p[0], y, s * half.call(p[0], y)))
				var col := red if j == 0 else hull
				if s > 0: k.quad(Mats.flat, q[0], q[1], q[2], q[3], col, true)
				else: k.quad(Mats.flat, q[3], q[2], q[1], q[0], col, true)
			var a := Vector3(x0, sheer.call(x0), s * half.call(x0, 7.0))
			var e := Vector3(x1, sheer.call(x1), s * half.call(x1, 7.0))
			k.beam(Mats.flat, a, e, 0.12, 0.3, Color(0.85, 0.85, 0.85))
			if i % 1 == 0 and a.distance_to(e) > 0.1:
				k.fence(a, e, 1.1, Color(0.8, 0.8, 0.78), 2.0, 2, true)
		var y0: float = sheer.call(x0) - 0.05
		var y1: float = sheer.call(x1) - 0.05
		var h0: float = half.call(x0, y0)
		var h1: float = half.call(x1, y1)
		k.quad(Mats.metal, Vector3(x0, y0, h0), Vector3(x0, y0, -h0), Vector3(x1, y1, -h1), Vector3(x1, y1, h1), Color(0.28, 0.12, 0.09), true)
	var st: float = half.call(-50.0, 5.0)
	k.quad(Mats.flat, Vector3(-50, -2, -st), Vector3(-50, 7, -st), Vector3(-50, 7, st), Vector3(-50, -2, st), hull, true)
	k.text("REGRETTA", Vector3(-50.1, 4.6, 0), 1.6, Color(0.95, 0.95, 0.9), 1.0, 300, -PI * 0.5)
	k.text("REGRETTA", Vector3(33, 5.6, -6.55), 1.5, Color(0.95, 0.95, 0.9), 1.0, 300, PI + 0.42)
	k.text("GRIMSCAR LINE", Vector3(-6, 5.3, -8.3), 1.5, Color(0.95, 0.95, 0.9), 0.9, 420, PI)
	k.text("GRIMSCAR LINE", Vector3(-6, 3.4, 8.3), 3.2, Color(0.95, 0.95, 0.9), 0.9, 420, 0)
	# Bridge house at the stern.
	var white := Color(0.88, 0.88, 0.85)
	for i in 4:
		k.box(Mats.flat, Vector3(-40, 8.6 + i * 2.8, 0), Vector3(11.0 - i * 1.2, 2.7, 14.0 - i * 0.8), white)
		k.vis(Mats.flat, Vector3(-40, 9.95 + i * 2.8, 0), Vector3(12.0 - i * 1.2, 0.14, 15.6 - i * 0.8), Color(0.6, 0.6, 0.58))
		for s: float in [-1.0, 1.0]:
			for j in 5:
				if k.rng.randf() < 0.75:
					k.vis(Mats.glow, Vector3(-44 + j * 2.0 + i * 0.2, 8.9 + i * 2.8, s * (7.0 - i * 0.4)), Vector3(0.6, 0.6, 0.06), Color(1, 0.8, 0.5))
	k.vis(Mats.glow, Vector3(-36.2, 18.0, 0), Vector3(0.1, 1.1, 10.0), Color(0.5, 0.8, 0.8) * 0.6)
	k.vis(Mats.flat, Vector3(-39.4, 17.6, 0), Vector3(5.0, 1.4, 17.0), white)
	k.cyl(Mats.flat, Vector3(-44, 19, 0), 1.7, 1.4, 5.0, Color(0.7, 0.12, 0.08), 12)
	k.cyl(Mats.flat, Vector3(-44, 23.6, 0), 1.5, 1.5, 0.9, Color(0.05, 0.05, 0.05), 12)
	k.beam(Mats.metal, Vector3(-38, 19, 0), Vector3(-38, 27, 0), 0.3, 0.3, white)
	k.beam(Mats.metal, Vector3(-38, 25, -2.5), Vector3(-38, 25, 2.5), 0.15, 0.15, white)
	k.vis(Mats.glow_hot, Vector3(-38, 27.2, 0), Vector3(0.4, 0.4, 0.4), Color(1, 0.95, 0.85))
	k.vis(Mats.glow_hot, Vector3(-39.4, 18.0, 8.6), Vector3(0.3, 0.4, 0.2), Color(0.05, 1, 0.3))
	k.vis(Mats.glow_hot, Vector3(-39.4, 18.0, -8.6), Vector3(0.3, 0.4, 0.2), Color(1, 0.05, 0.03))
	k.omni(Vector3(-32, 12.0, 0), Color(1, 0.85, 0.6), 4.0, 18, 260)
	# Containers on deck.
	var hues: Array[Color] = [Color(0.65, 0.12, 0.08), Color(0.08, 0.28, 0.5), Color(0.75, 0.42, 0.06), Color(0.12, 0.38, 0.2), Color(0.6, 0.6, 0.58), Color(0.35, 0.1, 0.3)]
	for i in 4:
		for r in 5:
			var n := k.rng.randi_range(1, 4) if i < 3 else k.rng.randi_range(1, 2)
			for lv in n:
				_container(k, Vector3(-25.5 + i * 13.0, 7.7 + lv * 2.6, (r - 2) * 2.5), hues[k.rng.randi() % hues.size()])
		k.shape(Vector3(-25.5 + i * 13.0, 10, 0), Vector3(12.2, 8, 12.4))
	k.beam(Mats.metal, Vector3(38, 6, 0), Vector3(38, 19, 0), 0.5, 0.5, white)
	k.vis(Mats.glow_hot, Vector3(38, 19.2, 0), Vector3(0.4, 0.4, 0.4), Color(1, 0.95, 0.85))
	k.omni(Vector3(38, 12, 0), Color(1, 0.9, 0.7), 3.0, 16, 260)
	# Gangway from the quay, mooring ropes.
	var a := Vector3(-31, 4.1, -10.8)
	var e := Vector3(-31, 6.45, -7.7)
	k.beam(Mats.metal, a, e, 1.3, 0.14, Color(0.6, 0.6, 0.6), true)
	for p: Array in [[Vector3(48, 8, -3), Vector3(56, 4.7, -11.7)], [Vector3(46, 8, -4), Vector3(37, 4.7, -11.7)], [Vector3(-48, 6.8, -5), Vector3(-57, 4.7, -11.7)], [Vector3(-47, 6.8, -5), Vector3(-38, 4.7, -11.7)]]:
		var prev: Vector3 = p[0]
		for i in range(1, 7):
			var u := i / 6.0
			var c: Vector3 = (p[0] as Vector3).lerp(p[1], u) - Vector3(0, 4.0 * u * (1.0 - u) * 0.8, 0)
			k.beam(Mats.flat, prev, c, 0.1, 0.1, Color(0.6, 0.55, 0.4))
			prev = c
	k.done(260)


static func _power_station(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "PowerStation", site(-694, -628, 0.52))   # front +z = the road
	var br := Mats.m("brick_dark")
	k.box(br, Vector3(-4, 7, 0), Vector3(36, 18, 18))
	k.box(br, Vector3(20, 3.5, 1), Vector3(12, 11, 14))
	k.vis(Mats.m("concrete_wall"), Vector3(-4, 16.2, 0), Vector3(37, 0.6, 19))
	k.vis(Mats.m("concrete_wall"), Vector3(20, 9.2, 1), Vector3(12.8, 0.5, 14.8))
	for s: float in [1.0, -1.0]:
		k.at(Vector3.ZERO, 0.0 if s > 0 else PI)
		for i in 6:
			var x := (-19.0 + i * 6.0) * s
			k.vis(br, Vector3(x - 3.0 * s, 7, 9.2), Vector3(1.0, 18, 0.6), Color(0.85, 0.85, 0.85))
			k.window(Vector3(x, 8.4, 9.0), 2.8, 10.0, Color(1.0, 0.62, 0.28) * (0.55 if k.rng.randf() < 0.7 else 0.25), Color(0.12, 0.12, 0.12), 3, 8, false)
	k.at()
	k.vis(Mats.m("corrugated"), Vector3(20, 2.4, 8.1), Vector3(5, 4.8, 0.2), Color(0.25, 0.4, 0.35))
	k.text("GRIMSCAR POWER", Vector3(-4, 14.6, 9.55), 1.7, Color(1, 0.8, 0.5), 1.6, 420)
	k.omni(Vector3(20, 6, 12), WARM, 3.0, 15, 160)
	# Two chimneys, 62 m, with red lights.
	for x: float in [-13.0, 5.0]:
		var c := Vector3(x, 0, -12.5)
		k.lathe(Mats.m("brick_red"), c, [Vector2(3.4, -2), Vector2(3.2, 4), Vector2(2.1, 60.0), Vector2(2.5, 60.6), Vector2(2.5, 62.0), Vector2(1.7, 62.0)], Color.WHITE, 16)
		k.pillar(c + Vector3(0, -2, 0), 3.2, 64)
		for q: Array in [[46.0, 2.42], [54.0, 2.28]]:
			k.lathe(Mats.flat, c, [Vector2(q[1], q[0]), Vector2(q[1] - 0.06, q[0] + 3.0)], Color(0.9, 0.9, 0.88), 16)
		for i in 4:
			for y: float in [36.0, 60.8]:
				var r := 2.75
				k.vis(led, c + Vector3(cos(i * PI * 0.5) * r, y, sin(i * PI * 0.5) * r), Vector3(0.55, 0.55, 0.55), Color(1, 0.05, 0.03) * 1.3, Vector2(0.0 if x < 0 else 0.5, 0.4))
		k.spot(c + Vector3(6, 17, 3), c + Vector3(0, 45, 0), Color(1, 0.6, 0.35), 9, 60, 20, 700)
		var smoke := _smoke()
		smoke.position = c + Vector3(0, 62.5, 0)
		k.root.add_child(smoke)
	# Coal bunker, pipes, tank, transformers.
	for i in 3:
		k.lathe(Mats.metal, Vector3(18 + i * 5.0 - 4, -1, -9.5), [Vector2(2.0, 0), Vector2(2.0, 8), Vector2(1.2, 9.2), Vector2(0, 9.4)], Color(0.45, 0.47, 0.45), 12)
		k.pillar(Vector3(14 + i * 5.0, -1, -9.5), 2.0, 9)
	k.beam(Mats.metal, Vector3(14, 6, -9.5), Vector3(5, 10, -9), 0.7, 0.7, Color(0.4, 0.3, 0.2))
	for q: Array in [[Vector3(-27, 0, -14), Vector3(-27, 0, 14)], [Vector3(-27, 0, 14), Vector3(12, 0, 14)], [Vector3(27, 0, 14), Vector3(27, 0, -14)]]:
		k.fence(q[0], q[1], 2.3, Color(0.25, 0.27, 0.27), 2.6, 3)
	k.done(200)


static func _smoke() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 26
	p.lifetime = 13.0
	p.preprocess = 13.0
	p.visibility_aabb = AABB(Vector3(-30, -5, -30), Vector3(75, 60, 60))
	p.visibility_range_end = 1500.0
	var m := ParticleProcessMaterial.new()
	m.direction = Vector3(0.35, 1, 0.1)
	m.spread = 6.0
	m.initial_velocity_min = 2.2
	m.initial_velocity_max = 3.2
	m.gravity = Vector3(0.12, 0, 0.03)
	m.scale_min = 4.0
	m.scale_max = 6.0
	var cv := CurveTexture.new()
	var c := Curve.new()
	c.max_value = 3.0
	c.add_point(Vector2(0, 0.5)); c.add_point(Vector2(1, 2.6))
	cv.curve = c
	m.scale_curve = cv
	var g := GradientTexture1D.new()
	var gr := Gradient.new()
	gr.colors = PackedColorArray([Color(0.75, 0.6, 0.55, 0.0), Color(0.85, 0.7, 0.66, 0.5), Color(0.4, 0.38, 0.42, 0.0)])
	gr.offsets = PackedFloat32Array([0.0, 0.08, 1.0])
	g.gradient = gr
	m.color_ramp = g
	p.process_material = m
	var q := QuadMesh.new()
	var mt := StandardMaterial3D.new()
	mt.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mt.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mt.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mt.vertex_color_use_as_albedo = true
	mt.albedo_color = Color(0.32, 0.3, 0.32)
	var t := GradientTexture2D.new()
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5); t.fill_to = Vector2(0.5, 0.0)
	var tg := Gradient.new()
	tg.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0)])
	t.gradient = tg
	mt.albedo_texture = t
	q.material = mt
	p.draw_pass_1 = q
	return p


static func _gasholder(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "Gasholder", site(-874, 404, 1.4))
	var iron := Color(0.16, 0.26, 0.24)
	var r := 16.0
	var n := 16
	k.lathe(Mats.m("brick_dark"), Vector3.ZERO, [Vector2(r - 0.4, -4), Vector2(r - 0.4, 1.6), Vector2(r - 1.2, 1.6)], Color.WHITE, 32)
	k.lathe(Mats.metal, Vector3.ZERO, [Vector2(r - 1.3, 0), Vector2(r - 1.3, 9.0), Vector2(r - 1.6, 9.2), Vector2(r - 1.6, 13.0), Vector2(r * 0.6, 14.6), Vector2(0, 15.2)], Color(0.32, 0.36, 0.34), 32)
	k.pillar(Vector3(0, -3, 0), r - 0.4, 17)
	var h := 26.0
	for i in n:
		var a := i * TAU / n
		var c := (i + 1) * TAU / n
		var p := Vector3(cos(a) * r, 0, sin(a) * r)
		var q := Vector3(cos(c) * r, 0, sin(c) * r)
		k.lathe(Mats.metal, p, [Vector2(0.7, -4), Vector2(0.7, 0.8), Vector2(0.34, 1.2), Vector2(0.26, h - 0.8), Vector2(0.55, h), Vector2(0, h + 1.0)], iron, 8)
		k.pillar(p, 0.4, h)
		for y: float in [9.0, 17.5, 25.8]:
			k.beam(Mats.metal, p + Vector3(0, y, 0), q + Vector3(0, y, 0), 0.24, 0.6, iron)
		for y: float in [1.4, 9.5, 18.0]:
			var t := 9.0 if y < 2 else (17.5 if y < 10 else 25.8)
			k.beam(Mats.metal, p + Vector3(0, y, 0), q + Vector3(0, t, 0), 0.1, 0.1, iron)
			k.beam(Mats.metal, q + Vector3(0, y, 0), p + Vector3(0, t, 0), 0.1, 0.1, iron)
		if i % 4 == 0:
			k.vis(led, p + Vector3(0, h + 1.2, 0), Vector3(0.5, 0.5, 0.5), Color(1, 0.05, 0.03), Vector2(0.1, 0.4))
			k.spot(p * 1.12 + Vector3(0, 0.4, 0), p * 0.7 + Vector3(0, 16, 0), Color(0.55, 0.9, 1.0), 26, 40, 44, 600)
	k.done(180)


# ---------------------------------------------------------------- marina

static func _marina(parent: Node3D, body: StaticBody3D) -> void:
	var o := Kit.new(parent, body, "MarinaOffice", site(314, 630, -PI * 0.5))
	_cottage(o, 11, 6.5, Mats.m("wood"), Color(0.45, 0.6, 0.75))
	o.text("GRIMSCAR MARINA", Vector3(0, 3.05, 3.62), 0.6, Color(1, 0.9, 0.6), 2.0, 160)
	o.vis(Mats.flat, Vector3(0, 3.05, 3.5), Vector3(8, 0.8, 0.1), Color(0.04, 0.08, 0.16))
	o.omni(Vector3(0, 3.0, 5.4), WARM, 2.4, 11, 130)
	o.done(160)
	var y0 := ground(303, 630)          # on the quay, not in the river
	# x axis of this frame = +z of the world, +z = -x of the world (over the river).
	var k := Kit.new(parent, body, "Marina", Transform3D(Basis(Vector3.UP, -PI * 0.5), Vector3(299, 0, 630)))
	var wood := Mats.m("wood")
	var dy := 0.75
	# First a ramp over the river wall (0.9 m), then the gangway down.
	var hi := y0 + 1.0
	k.beam(wood, Vector3(0, y0 - 0.08, -5.0), Vector3(0, hi - 0.06, 1.1), 2.4, 0.12, Color(0.75, 0.7, 0.62), true)
	k.box(wood, Vector3(0, hi - 0.06, 1.85), Vector3(2.4, 0.12, 1.6), Color(0.75, 0.7, 0.62))
	k.beam(wood, Vector3(0, hi - 0.06, 2.6), Vector3(0, dy - 0.07, 17.3), 2.2, 0.12, Color(0.75, 0.7, 0.62), true)
	for s: float in [-1.0, 1.0]:
		k.fence(Vector3(s * 1.2, y0, -4.8), Vector3(s * 1.2, hi, 1.1), 1.1, Color(0.75, 0.77, 0.8), 2.0, 2)
		k.fence(Vector3(s * 1.2, hi, 1.1), Vector3(s * 1.2, hi, 2.6), 1.1, Color(0.75, 0.77, 0.8), 2.0, 2)
	for s: float in [-1.0, 1.0]:
		k.fence(Vector3(s * 1.1, hi, 2.6), Vector3(s * 1.1, dy, 17.2), 1.1, Color(0.75, 0.77, 0.8), 2.0, 2)
		k.lamp(Vector3(s * 1.7, y0, -4.6), 3.6, WARM, s > 0)
	# Pontoon: 90 m, fingers every 11 m.
	k.box(wood, Vector3(0, dy - 0.3, 18.6), Vector3(92, 0.6, 3.0), Color(0.75, 0.7, 0.62))
	var hue: Array[Color] = [Color(0.9, 0.9, 0.88), Color(0.12, 0.2, 0.4), Color(0.85, 0.85, 0.82), Color(0.5, 0.08, 0.08), Color(0.1, 0.3, 0.3)]
	for i in 9:
		var x := -44.0 + i * 11.0
		k.box(wood, Vector3(x, dy - 0.3, 25.0), Vector3(1.4, 0.6, 10.0), Color(0.72, 0.68, 0.6))
		k.cyl(Mats.metal, Vector3(x, -5, 30.3), 0.22, 0.22, 7.6, Color(0.2, 0.2, 0.2), 8)
		k.pillar(Vector3(x, -5, 30.3), 0.22, 7.6)
		k.lathe(Mats.glow_hot, Vector3(x, dy, 19.8), [Vector2(0.1, 0.0), Vector2(0.1, 0.8), Vector2(0, 0.85)], Color(0.6, 0.85, 1.0) * 0.7, 6)
		if i % 3 == 1:
			k.omni(Vector3(x, dy + 1.4, 20), Color(0.6, 0.85, 1.0), 1.6, 9, 120)
		if i < 8:
			for s: float in [-1.0, 1.0]:
				if k.rng.randf() < 0.85:
					k.at(Vector3(x + 5.5 + s * 2.4, 0, 26.0 + k.rng.randf() * 1.0), 0.0 if k.rng.randf() < 0.6 else PI)
					if k.rng.randf() < 0.5: _yacht(k, hue[k.rng.randi() % hue.size()])
					else: _motorboat(k, hue[k.rng.randi() % hue.size()])
					k.at()
	k.done(200)


static func _hull(k: Kit, len: float, w: float, h: float, col: Color) -> void:
	# Bow at +z.
	var st := [[-0.5, 0.75], [-0.2, 1.0], [0.1, 0.96], [0.3, 0.68], [0.42, 0.35], [0.5, 0.02]]
	for i in st.size() - 1:
		for s: float in [-1.0, 1.0]:
			var q := []
			for e: Array in [[i, 0.0], [i, 1.0], [i + 1, 1.0], [i + 1, 0.0]]:
				var f: Array = st[e[0]]
				q.append(Vector3(s * w * 0.5 * f[1] * (0.6 + 0.4 * e[1]), lerpf(-0.4, h + maxf(f[0], 0.0) * 0.5, e[1]), f[0] * len))
			if s < 0: k.quad(Mats.metal, q[0], q[1], q[2], q[3], col)
			else: k.quad(Mats.metal, q[3], q[2], q[1], q[0], col)
		var a: Array = st[i]
		var c: Array = st[i + 1]
		var ya := h + maxf(a[0], 0.0) * 0.5 - 0.03
		var yc := h + maxf(c[0], 0.0) * 0.5 - 0.03
		k.quad(Mats.m("wood"), Vector3(-w * 0.5 * a[1], ya, a[0] * len), Vector3(-w * 0.5 * c[1], yc, c[0] * len), Vector3(w * 0.5 * c[1], yc, c[0] * len), Vector3(w * 0.5 * a[1], ya, a[0] * len), Color(1, 0.95, 0.85))
	k.quad(Mats.metal, Vector3(w * 0.22, -0.4, -0.5 * len), Vector3(w * 0.375, h, -0.5 * len), Vector3(-w * 0.375, h, -0.5 * len), Vector3(-w * 0.22, -0.4, -0.5 * len), col)
	k.shape(Vector3(0, h * 0.5 - 0.2, 0), Vector3(w * 0.85, h + 0.4, len * 0.8))


static func _yacht(k: Kit, col: Color) -> void:
	_hull(k, 9.0, 2.9, 1.1, col)
	k.vis(Mats.flat, Vector3(0, 1.35, 0.6), Vector3(1.6, 0.55, 3.2), Color(0.9, 0.9, 0.88))
	k.vis(Mats.glow, Vector3(0, 1.38, 0.6), Vector3(1.63, 0.16, 2.6), Color(1, 0.7, 0.35) * 0.6)
	k.cyl(Mats.metal, Vector3(0, 1.1, 1.4), 0.07, 0.05, 11.5, Color(0.85, 0.87, 0.9), 6)
	k.beam(Mats.flat, Vector3(0, 2.4, 1.3), Vector3(0, 2.3, -3.2), 0.3, 0.34, Color(0.1, 0.2, 0.45))
	k.beam(Mats.metal, Vector3(0, 12.4, 1.4), Vector3(0, 1.5, 4.4), 0.02, 0.02, Color(0.7, 0.7, 0.7), false, k.d)
	k.beam(Mats.metal, Vector3(0, 12.4, 1.4), Vector3(0, 1.2, -4.3), 0.02, 0.02, Color(0.7, 0.7, 0.7), false, k.d)
	k.vis(Mats.glow_hot, Vector3(0, 12.7, 1.4), Vector3(0.16, 0.16, 0.16), Color(1, 0.95, 0.85))


static func _motorboat(k: Kit, col: Color) -> void:
	_hull(k, 7.5, 2.7, 1.0, col)
	k.vis(Mats.flat, Vector3(0, 1.5, 0.6), Vector3(2.0, 1.2, 2.4), Color(0.9, 0.9, 0.88))
	k.vis(Mats.glass, Vector3(0, 1.85, 0.65), Vector3(2.04, 0.5, 2.5), Color(0.15, 0.25, 0.3, 0.7))
	k.vis(Mats.flat, Vector3(0, 2.2, 0.3), Vector3(2.2, 0.1, 3.2), Color(0.85, 0.85, 0.82))
	k.vis(Mats.flat, Vector3(0, 1.2, -2.2), Vector3(1.6, 0.4, 0.6), Color(0.5, 0.1, 0.1))


# ---------------------------------------------------------------- police and hospital

## Ground slab of a place, top at y = 0.
static func _slab(k: Kit, w: float, d: float, mat: String, col := Color.WHITE) -> void:
	k.vis(Mats.m("concrete_wall"), Vector3(0, -1.52, 0), Vector3(w, 3.0, d))
	k.shape(Vector3(0, -1.5, 0), Vector3(w, 3.0, d))
	k.floor(Mats.m(mat), -w * 0.5, -d * 0.5, w * 0.5, d * 0.5, 0, col)


## Window grid on the wall z = zw of the current frame.
static func _windows(k: Kit, x0: float, x1: float, y0: float, floors: int, fh: float, step: float, w: float, h: float, zw: float, lit_p: float, lit: Color, frame: Color, skip := Vector2(0, 0)) -> void:
	var n := int((x1 - x0) / step)
	for f in floors:
		for i in n:
			var x := (x0 + x1) * 0.5 + (i - (n - 1) * 0.5) * step
			if f == 0 and x > skip.x and x < skip.y:
				continue
			var on := k.rng.randf() < lit_p
			var c := lit * k.rng.randf_range(0.55, 1.0)
			c.a = 1.0
			k.window(Vector3(x, y0 + f * fh, zw), w, h, c if on else Color(0, 0, 0, 0), frame, 1, 0)


static func _car(k: Kit, style: String, p: Vector3, yaw: float, col := Color.WHITE) -> void:
	var v := VehicleMesh.car(style, col)
	v.transform = k.m * Transform3D(Basis(Vector3.UP, yaw), p)
	k.root.add_child(v)
	var s := VehicleMesh.size(style)
	k.shape(p + Vector3(0, s.y * 0.5, 0), s, Basis(Vector3.UP, yaw))


static func _police(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "PoliceStation", CityLayout.place_xf(3))
	_slab(k, 46, 30, "paving")
	var br := Mats.m("brick_red")
	var st := Mats.m("stone")
	var pale := Color(1, 0.97, 0.9)
	# Body z -15..8, forecourt z 8..15.
	var h := 11.4
	k.box(br, Vector3(0, h * 0.5 - 1.5, -3.5), Vector3(45, h + 3, 23))
	k.vis(st, Vector3(0, -1.0, -3.5), Vector3(45.4, 3.6, 23.4), pale)
	for y: float in [4.0, 7.7]:
		k.vis(st, Vector3(0, y, -3.5), Vector3(45.3, 0.3, 23.3), pale)
	k.vis(st, Vector3(0, h + 0.1, -3.5), Vector3(46.2, 0.7, 24.2), pale)
	k.vis(Mats.m("roof_flat"), Vector3(0, h + 0.5, -3.5), Vector3(44.6, 0.2, 22.6))
	# Stone centre bay with columns.
	k.box(st, Vector3(0, 6.6, 8.3), Vector3(11, 13.2, 1.4), pale)
	k.b.gable(st, st, k.m * Transform3D(Basis.IDENTITY, Vector3(0, 13.2, 8.3)), 11.6, 1.8, 0.1, 0.1, pale, pale)
	k.tri(st, Vector3(-5.9, 13.2, 9.0), Vector3(0, 15.6, 9.0), Vector3(5.9, 13.2, 9.0), pale)
	k.tri(st, Vector3(5.9, 13.2, 7.6), Vector3(0, 15.6, 7.6), Vector3(-5.9, 13.2, 7.6), pale)
	k.quad(Mats.m("roof_slate"), Vector3(5.9, 13.2, 9.0), Vector3(0, 15.6, 9.0), Vector3(0, 15.6, 7.6), Vector3(5.9, 13.2, 7.6))
	k.quad(Mats.m("roof_slate"), Vector3(-5.9, 13.2, 7.6), Vector3(0, 15.6, 7.6), Vector3(0, 15.6, 9.0), Vector3(-5.9, 13.2, 9.0))
	var warm := Color(1, 0.86, 0.6)
	_windows(k, -22, -6, 2.4, 3, 3.7, 2.9, 1.5, 2.0, 8.0, 0.6, warm, Color(0.9, 0.9, 0.86))
	_windows(k, 6, 22, 2.4, 3, 3.7, 2.9, 1.5, 2.0, 8.0, 0.6, warm, Color(0.9, 0.9, 0.86))
	_windows(k, -5, 5, 6.1, 2, 3.7, 3.2, 1.6, 2.2, 9.0, 1.0, warm, Color(0.9, 0.9, 0.86))
	k.at(Vector3.ZERO, PI * 0.5)
	_windows(k, -7, 14, 2.4, 3, 3.7, 3.4, 1.5, 2.0, 22.5, 0.4, warm, Color(0.9, 0.9, 0.86))
	k.at(Vector3.ZERO, -PI * 0.5)
	_windows(k, -14, 7, 2.4, 3, 3.7, 3.4, 1.5, 2.0, 22.5, 0.4, warm, Color(0.9, 0.9, 0.86))
	k.at(Vector3.ZERO, PI)
	_windows(k, -21, 21, 2.4, 3, 3.7, 3.4, 1.5, 2.0, 15.0, 0.35, warm, Color(0.9, 0.9, 0.86))
	k.at()
	# Entrance: canopy on two columns, glass doors, sign, blue lamps.
	k.quad(Mats.glow, Vector3(-1.8, 0.05, 9.03), Vector3(-1.8, 2.9, 9.03), Vector3(1.8, 2.9, 9.03), Vector3(1.8, 0.05, 9.03), Color(0.85, 0.95, 1.0) * 0.75)
	for x: float in [-1.8, -0.05, 0.05, 1.8]:
		k.vis(Mats.metal, Vector3(x, 1.45, 9.06), Vector3(0.09, 2.9, 0.1), Color(0.08, 0.1, 0.16))
	k.vis(Mats.metal, Vector3(0, 2.2, 9.06), Vector3(3.6, 0.08, 0.1), Color(0.08, 0.1, 0.16))
	k.vis(Mats.flat, Vector3(0, 0.6, 9.05), Vector3(3.5, 0.5, 0.04), Color(0.05, 0.12, 0.3))
	k.box(Mats.flat, Vector3(0, 3.7, 11.2), Vector3(8.6, 0.5, 4.8), Color(0.03, 0.08, 0.24))
	k.vis(Mats.glow_hot, Vector3(0, 3.43, 11.2), Vector3(3.6, 0.05, 1.4), Color(0.9, 0.95, 1.0))
	for x: float in [-3.9, 3.9]:
		k.lathe(st, Vector3(x, 0, 13.1), [Vector2(0.4, -1), Vector2(0.4, 0.3), Vector2(0.27, 0.45), Vector2(0.24, 3.2), Vector2(0.38, 3.45)], pale, 12)
		k.pillar(Vector3(x, -0.5, 13.1), 0.3, 4.0)
		k.vis(Mats.metal, Vector3(x * 1.42, 3.0, 9.3), Vector3(0.1, 0.1, 0.8), Color(0.05, 0.05, 0.05))
		k.vis(Mats.glow_hot, Vector3(x * 1.42, 3.0, 9.8), Vector3(0.55, 0.75, 0.55), Color(0.05, 0.22, 1.0))
		k.vis(Mats.flat, Vector3(x * 1.42, 3.45, 9.8), Vector3(0.7, 0.14, 0.7), Color(0.03, 0.03, 0.05))
		k.omni(Vector3(x * 1.42, 3.0, 10.4), Color(0.15, 0.35, 1.0), 3.0, 10, 180)
	k.omni(Vector3(0, 2.9, 12), COOL, 2.4, 11, 160)
	k.text("POLICE", Vector3(0, 3.7, 13.62), 0.62, Color.WHITE, 2.6, 260)
	k.text("POLICE", Vector3(0, 11.6, 9.05), 1.7, Color(0.5, 0.7, 1.0), 2.4, 500)
	k.text("Drunk? You'll fit right in.", Vector3(0, 12.75, 9.05), 0.34, Color(0.8, 0.85, 1.0), 1.4, 80)
	k.fence(Vector3(-22, 0, 14.4), Vector3(-6.4, 0, 14.4), 1.0, Color(0.05, 0.1, 0.25), 1.8, 2)
	_car(k, "police", Vector3(-10.5, 0, 11.4), PI * 0.5)
	_car(k, "police", Vector3(-17.5, 0, 11.4), PI * 0.5)
	_car(k, "van", Vector3(11.5, 0, 11.6), -PI * 0.5, Color(0.9, 0.9, 0.92))
	# Yard walls on the sides hide the change of ground height. Mast on the roof.
	k.beam(Mats.metal, Vector3(14, h, -8), Vector3(14, h + 11, -8), 0.25, 0.25, Color(0.6, 0.6, 0.6))
	for y: float in [6.0, 8.0, 10.0]:
		k.beam(Mats.metal, Vector3(12.8, h + y, -8), Vector3(15.2, h + y, -8), 0.08, 0.08, Color(0.6, 0.6, 0.6))
	k.vis(led, Vector3(14, h + 11.2, -8), Vector3(0.4, 0.4, 0.4), Color(1, 0.05, 0.03), Vector2(0.4, 0.5))
	for x: float in [-14.0, 0.0, 9.0]:
		k.vis(Mats.metal, Vector3(x, h + 1.2, -9), Vector3(3.0, 1.4, 2.2), Color(0.5, 0.52, 0.52))
	k.done(150)


static func _hospital(parent: Node3D, body: StaticBody3D) -> void:
	var k := Kit.new(parent, body, "Hospital", CityLayout.place_xf(4))
	_slab(k, 60, 36, "asphalt")
	var cw := Mats.m("concrete_wall")
	var white := Color(1.0, 1.0, 0.98)
	var teal := Color(0.1, 0.45, 0.5)
	# Tower block at the back (7 floors) and a two floor wing in front. Forecourt z 6..18.
	k.box(cw, Vector3(-6, 12.6, -10), Vector3(46, 28.2, 15), white)
	k.box(cw, Vector3(0, 3.1, -1), Vector3(59, 9.2, 13), white)
	k.box(Mats.m("render"), Vector3(22, 14.5, -9), Vector3(9, 32, 11), Color(0.55, 0.8, 0.8))
	k.vis(Mats.m("roof_flat"), Vector3(0, 7.8, 0), Vector3(59.4, 0.3, 13.4))
	k.vis(Mats.m("roof_flat"), Vector3(-6, 26.8, -10), Vector3(46.6, 0.4, 15.6))
	k.vis(Mats.m("roof_flat"), Vector3(22, 30.7, -9), Vector3(9.5, 0.4, 11.5))
	var lit := Color(0.5, 0.62, 0.66)
	for f in 7:   # ribbon bands
		k.vis(Mats.flat, Vector3(-6, 1.0 + f * 3.75, -10), Vector3(46.15, 0.5, 15.15), teal)
	_windows(k, -28.4, 16.4, 10.2, 5, 3.75, 2.55, 2.1, 1.7, -2.5, 0.62, lit, Color(0.8, 0.82, 0.82))
	_windows(k, -29, -8.5, 2.2, 2, 3.6, 2.8, 2.2, 1.7, 5.5, 0.85, lit, Color(0.8, 0.82, 0.82))
	_windows(k, 9, 29, 2.2, 2, 3.6, 2.8, 2.2, 1.7, 5.5, 0.85, lit, Color(0.8, 0.82, 0.82))
	k.at(Vector3.ZERO, PI)
	_windows(k, -16.4, 28.4, 2.6, 7, 3.75, 2.55, 2.1, 1.7, 17.5, 0.4, lit, Color(0.8, 0.82, 0.82))
	k.at(Vector3.ZERO, -PI * 0.5)
	_windows(k, -17, -3, 10.2, 5, 3.75, 2.8, 2.1, 1.7, 29.0, 0.5, lit, Color(0.8, 0.82, 0.82))
	k.at(Vector3.ZERO, PI * 0.5)
	_windows(k, -4, 6.5, 2.2, 2, 3.6, 2.8, 2.2, 1.7, 29.5, 0.6, lit, Color(0.8, 0.82, 0.82))
	k.at()
	# Stair tower: tall strip of light and the cross.
	k.quad(Mats.glow, Vector3(20.6, 9, -3.46), Vector3(20.6, 24, -3.46), Vector3(23.4, 24, -3.46), Vector3(23.4, 9, -3.46), Color(0.7, 0.95, 1.0) * 0.55)
	for i in 8:
		k.vis(Mats.metal, Vector3(22, 9.0 + i * 2.15, -3.4), Vector3(2.9, 0.12, 0.1), Color(0.2, 0.25, 0.27))
	for z: Array in [[-3.4, 1.0], [-14.6, -1.0]]:
		k.vis(Mats.glow_hot, Vector3(22, 27.4, z[0]), Vector3(1.3, 4.2, 0.2), Color(1, 0.06, 0.05))
		k.vis(Mats.glow_hot, Vector3(22, 27.4, z[0]), Vector3(4.2, 1.3, 0.2), Color(1, 0.06, 0.05))
	k.text("GRIMSCAR ROYAL HOSPITAL", Vector3(-6, 28.3, -2.4), 2.5, Color(0.6, 0.9, 1.0), 2.0, 700)
	k.vis(Mats.metal, Vector3(-6, 27.2, -2.7), Vector3(38, 0.15, 0.2), Color(0.3, 0.3, 0.3))
	# Entrance hall: glass front and a deep canopy for ambulances.
	k.quad(Mats.glow, Vector3(-8, 0.1, 5.53), Vector3(-8, 6.6, 5.53), Vector3(8, 6.6, 5.53), Vector3(8, 0.1, 5.53), Color(0.55, 0.72, 0.78) * 0.55)
	for i in 9:
		k.vis(Mats.metal, Vector3(-8 + i * 2.0, 3.3, 5.6), Vector3(0.1, 6.6, 0.12), Color(0.75, 0.78, 0.8))
	for y: float in [2.5, 4.4, 6.6]:
		k.vis(Mats.metal, Vector3(0, y, 5.6), Vector3(16, 0.1, 0.12), Color(0.75, 0.78, 0.8))
	k.box(Mats.flat, Vector3(0, 4.35, 10.2), Vector3(20, 0.7, 9.4), Color(0.75, 0.08, 0.07))
	k.vis(Mats.flat, Vector3(0, 3.98, 10.2), Vector3(19.6, 0.06, 9.0), Color(0.9, 0.9, 0.9))
	for x: float in [-6.0, 0.0, 6.0]:
		k.vis(Mats.glow_hot, Vector3(x, 3.93, 10.2), Vector3(3.4, 0.06, 0.4), Color(0.95, 0.98, 1.0))
		k.omni(Vector3(x, 3.4, 10.4), COOL, 2.0, 9, 160)
	for x: float in [-9.3, 9.3]:
		k.cyl(Mats.metal, Vector3(x, -1, 14.2), 0.22, 0.22, 5.1, Color(0.8, 0.82, 0.84), 10)
		k.pillar(Vector3(x, -1, 14.2), 0.25, 5.1)
	k.text("ACCIDENT & EMERGENCY", Vector3(0, 4.35, 14.95), 0.62, Color.WHITE, 2.8, 320)
	k.text("WAITING TIME: 9 HOURS", Vector3(0, 3.3, 5.7), 0.4, Color(1, 0.45, 0.1), 2.6, 70)
	_ambulance(k, Vector3(-14.5, 0, 11.2), PI * 0.5)
	_ambulance(k, Vector3(15.5, 0, 11.2), PI * 0.5)
	for x: float in [-26.0, 26.0]:
		k.box(Mats.m("brick_red"), Vector3(x, 0.3, 13.0), Vector3(5, 1.0, 2.0))
		k.ball(Mats.m("hedge"), Vector3(x - 1.2, 1.1, 13), 0.8, Color.WHITE, 8, k.d)
		k.ball(Mats.m("hedge"), Vector3(x + 1.1, 1.1, 13), 0.9, Color.WHITE, 8, k.d)
	k.lamp(Vector3(-21, 0, 13.4), 5.0, COOL)
	k.lamp(Vector3(21.5, 0, 13.4), 5.0, COOL)
	# Roof: helipad on the tower block.
	k.lathe(Mats.m("concrete"), Vector3(-16, 27.0, -10), [Vector2(6.8, 0), Vector2(7.2, 0.9), Vector2(0, 0.9)], Color(0.6, 0.6, 0.6), 24)
	for q: Array in [[Vector3(-1.4, 0, 0), Vector3(0.5, 0.05, 3.6)], [Vector3(1.4, 0, 0), Vector3(0.5, 0.05, 3.6)], [Vector3.ZERO, Vector3(2.6, 0.05, 0.5)]]:
		k.vis(Mats.flat, Vector3(-16, 27.93, -10) + q[0], q[1], Color(0.9, 0.9, 0.9))
	for i in 12:
		k.vis(Mats.glow_hot, Vector3(-16 + cos(i * TAU / 12) * 6.9, 28.0, -10 + sin(i * TAU / 12) * 6.9), Vector3(0.25, 0.2, 0.25), Color(0.1, 1, 0.3) if i % 2 else Color(1, 0.9, 0.5))
	for x: float in [2.0, 8.0]:
		k.vis(Mats.metal, Vector3(x, 28.0, -11), Vector3(4, 2.0, 3), Color(0.6, 0.62, 0.62))
	k.done(170)


static func _ambulance(k: Kit, p: Vector3, yaw: float) -> void:
	var keep := k.m
	k.m = keep * Transform3D(Basis(Vector3.UP, yaw), p)   # front = -z
	var y := Color(0.85, 0.8, 0.12)
	k.box(Mats.metal, Vector3(0, 1.62, 0.75), Vector3(2.1, 2.2, 4.0), Color(0.92, 0.92, 0.9))
	k.box(Mats.metal, Vector3(0, 1.25, -1.95), Vector3(2.0, 1.45, 1.5), Color(0.92, 0.92, 0.9))
	k.vis(Mats.metal, Vector3(0, 0.85, -2.85), Vector3(1.9, 0.75, 0.6), Color(0.92, 0.92, 0.9))
	k.beam(Mats.metal, Vector3(0, 1.98, -2.0), Vector3(0, 1.3, -2.9), 1.75, 0.08, Color(0.03, 0.04, 0.05))
	for s: float in [-1.0, 1.0]:
		for i in 10:
			k.vis(Mats.flat, Vector3(s * 1.055, 0.95 + (i % 2) * 0.32, -1.1 + i * 0.41), Vector3(0.02, 0.32, 0.41), y)
			k.vis(Mats.flat, Vector3(s * 1.052, 1.11, -1.1 + i * 0.41), Vector3(0.015, 0.64, 0.41), Color(0.08, 0.4, 0.18))
		k.text("AMBULANCE", Vector3(s * 1.07, 2.05, 0.75), 0.42, Color(0.1, 0.4, 0.2), 1.0, 70, s * PI * 0.5)
		k.vis(Mats.metal, Vector3(s * 1.01, 1.65, -1.9), Vector3(0.03, 0.5, 0.9), Color(0.03, 0.04, 0.05))
		for z: float in [-2.2, 1.7]:
			var c := Vector3(s * 0.92, 0.38, z)
			for i in 10:
				var a0 := i * TAU / 10
				var a1 := (i + 1) * TAU / 10
				var r0 := Vector3(0, sin(a0), cos(a0)) * 0.38
				var r1 := Vector3(0, sin(a1), cos(a1)) * 0.38
				k.quad(Mats.flat, c + r0 - Vector3(0.13, 0, 0), c + r1 - Vector3(0.13, 0, 0), c + r1 + Vector3(0.13, 0, 0), c + r0 + Vector3(0.13, 0, 0), Color(0.03, 0.03, 0.03))
				var o := Vector3(s * 0.135, 0, 0)
				if s > 0: k.tri(Mats.flat, c + o, c + r0 + o, c + r1 + o, Color(0.1, 0.1, 0.1))
				else: k.tri(Mats.flat, c + o, c + r1 + o, c + r0 + o, Color(0.1, 0.1, 0.1))
		k.vis(Mats.glow, Vector3(s * 0.7, 0.85, -3.16), Vector3(0.35, 0.22, 0.04), Color(0.5, 0.5, 0.45))
		k.vis(Mats.glow, Vector3(s * 0.9, 1.0, 2.77), Vector3(0.18, 0.4, 0.04), Color(0.6, 0.03, 0.02))
		k.vis(led, Vector3(s * 0.55, 2.82, -1.0), Vector3(0.7, 0.22, 0.35), Color(0.05, 0.25, 1.0), Vector2(0.25 + s * 0.25, 1.6))
	k.m = keep
