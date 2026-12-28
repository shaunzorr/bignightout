class_name MeshBin
extends RefCounted
## Collects quads per material and commits them as one ArrayMesh.

class Bucket:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var c := PackedColorArray()
	var i := PackedInt32Array()

var buckets: Dictionary = {}   # Material -> Bucket


func _bucket(mat: Material) -> Bucket:
	var b: Bucket = buckets.get(mat)
	if b == null:
		b = Bucket.new()
		buckets[mat] = b
	return b


## Corners seen from the front: bottom-left, top-left, top-right, bottom-right.
func quad(mat: Material, bl: Vector3, tl: Vector3, tr: Vector3, br: Vector3, col := Color.WHITE,
		uv0 := Vector2.ZERO, uv1 := Vector2.ONE, extra := Vector2.ZERO) -> void:
	var b := _bucket(mat)
	var k := b.v.size()
	var nor := (br - bl).cross(tl - bl).normalized()
	b.v.append(bl); b.v.append(tl); b.v.append(tr); b.v.append(br)
	b.uv.append(Vector2(uv0.x, uv0.y)); b.uv.append(Vector2(uv0.x, uv1.y))
	b.uv.append(Vector2(uv1.x, uv1.y)); b.uv.append(Vector2(uv1.x, uv0.y))
	for _q in 4:
		b.n.append(nor); b.c.append(col); b.uv2.append(extra)
	b.i.append(k); b.i.append(k + 1); b.i.append(k + 2)
	b.i.append(k); b.i.append(k + 2); b.i.append(k + 3)


func tri(mat: Material, p0: Vector3, p1: Vector3, p2: Vector3, col := Color.WHITE, extra := Vector2.ZERO) -> void:
	var b := _bucket(mat)
	var k := b.v.size()
	var nor := (p2 - p0).cross(p1 - p0).normalized()
	for p: Vector3 in [p0, p1, p2]:
		b.v.append(p); b.n.append(nor); b.c.append(col); b.uv.append(Vector2(p.x + p.z, p.y)); b.uv2.append(extra)
	b.i.append(k); b.i.append(k + 1); b.i.append(k + 2)


## Horizontal rectangle that faces up. UV = metres.
func floor_rect(mat: Material, x0: float, z0: float, x1: float, z1: float, y: float, col := Color.WHITE, extra := Vector2.ZERO) -> void:
	quad(mat, Vector3(x0, y, z1), Vector3(x0, y, z0), Vector3(x1, y, z0), Vector3(x1, y, z1), col,
		Vector2(x0, z1), Vector2(x1, z0), extra)


## Box, origin at the centre. UV = metres on every side.
func box(mat: Material, xf: Transform3D, size: Vector3, col := Color.WHITE, extra := Vector2.ZERO, bottom := false) -> void:
	var h := size * 0.5
	var p: Array[Vector3] = []
	for sy: float in [-1.0, 1.0]:
		for s: Vector2 in [Vector2(-1, 1), Vector2(1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			p.append(xf * Vector3(h.x * s.x, h.y * sy, h.z * s.y))
	for k in 4:
		var m := (k + 1) % 4
		var w := size.x if k % 2 == 0 else size.z
		quad(mat, p[k], p[k + 4], p[m + 4], p[m], col, Vector2.ZERO, Vector2(w, size.y), extra)
	quad(mat, p[4], p[7], p[6], p[5], col, Vector2.ZERO, Vector2(size.x, size.z), extra)
	if bottom:
		quad(mat, p[3], p[0], p[1], p[2], col, Vector2.ZERO, Vector2(size.x, size.z), extra)


func abox(mat: Material, centre: Vector3, size: Vector3, col := Color.WHITE, extra := Vector2.ZERO, bottom := false) -> void:
	box(mat, Transform3D(Basis.IDENTITY, centre), size, col, extra, bottom)


func cylinder(mat: Material, base: Vector3, r0: float, r1: float, h: float, col := Color.WHITE, sides := 8, cap := true) -> void:
	var top := base + Vector3(0, h, 0)
	for k in sides:
		var a0 := TAU * k / sides
		var a1 := TAU * (k + 1) / sides
		var d0 := Vector3(cos(a0), 0, -sin(a0))
		var d1 := Vector3(cos(a1), 0, -sin(a1))
		quad(mat, base + d0 * r0, top + d0 * r1, top + d1 * r1, base + d1 * r0, col)
		if cap:
			tri(mat, top, top + d1 * r1, top + d0 * r1, col)


## Gable roof. Ridge runs along local X.
func gable(mat: Material, wall_mat: Material, xf: Transform3D, w: float, d: float, h: float, over: float, col: Color, wall_col: Color, extra := Vector2.ZERO) -> void:
	var hw := w * 0.5 + over
	var hd := d * 0.5 + over
	var drop := h * over / (d * 0.5)
	var a := xf * Vector3(-hw, -drop, hd)
	var b := xf * Vector3(hw, -drop, hd)
	var c := xf * Vector3(hw, -drop, -hd)
	var e := xf * Vector3(-hw, -drop, -hd)
	var r0 := xf * Vector3(-hw, h, 0)
	var r1 := xf * Vector3(hw, h, 0)
	var sl := Vector2(hd, h).length()
	quad(mat, a, r0, r1, b, col, Vector2.ZERO, Vector2(hw * 2, sl))
	quad(mat, c, r1, r0, e, col, Vector2.ZERO, Vector2(hw * 2, sl))
	quad(mat, b, r1, r0, a, col * 0.5)
	quad(mat, e, r0, r1, c, col * 0.5)
	var x := w * 0.5
	var z := d * 0.5
	tri(wall_mat, xf * Vector3(x, 0, z), xf * Vector3(x, h, 0), xf * Vector3(x, 0, -z), wall_col, extra)
	tri(wall_mat, xf * Vector3(-x, 0, -z), xf * Vector3(-x, h, 0), xf * Vector3(-x, 0, z), wall_col, extra)


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for mat: Material in buckets:
		var b: Bucket = buckets[mat]
		if b.v.is_empty():
			continue
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = b.v
		a[Mesh.ARRAY_NORMAL] = b.n
		a[Mesh.ARRAY_TEX_UV] = b.uv
		a[Mesh.ARRAY_TEX_UV2] = b.uv2
		a[Mesh.ARRAY_COLOR] = b.c
		a[Mesh.ARRAY_INDEX] = b.i
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
	return mesh


func instance(parent: Node3D, range_end := 0.0, shadows := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = commit()
	if range_end > 0.0:
		mi.visibility_range_end = range_end
		mi.visibility_range_end_margin = 15.0
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi
