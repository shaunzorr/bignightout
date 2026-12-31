class_name Venues
extends RefCounted
## The three places where a night starts: Club Regret, The Legless Arms, Dave's House Party.
## Local space: floor y = 0, door in the +z wall (3.4 m wide), size = CityLayout.venue_size().

const T := 0.3               # wall thickness
const DOOR := 1.7            # half width of the door
const DOOR_H := 2.7
const NEON := ClubLights.NEON
const POSTERS := ["DJ HANGOVER\nALL NIGHT", "2-4-1\nREGRETS", "FOAM PARTY\nBRING TOWEL", "LADIES FREE\nLADS £15", "TRIBUTE ACT\nFAUX-ASIS", "KARAOKE\nPLEASE DON'T", "QUIZ NIGHT\nNO PHONES", "LOST: DIGNITY\nREWARD £5"]


static var paper: ShaderMaterial      # wallpaper: COLOR = tint, UV in metres


static func build(parent: Node3D, body: StaticBody3D) -> void:
	Landmarks.setup()
	paper = ShaderMaterial.new()
	paper.shader = Shader.new()
	paper.shader.code = """shader_type spatial;
void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	vec2 fw = fwidth(UV);
	float far = smoothstep(0.02, 0.10, max(fw.x, fw.y));
	float stripe = step(0.5, fract(UV.x / 0.44));
	vec2 g = vec2(UV.x / 0.22, UV.y / 0.3);
	g.y += 0.5 * mod(floor(g.x), 2.0);
	vec2 f = abs(fract(g) - 0.5);
	float leaf = smoothstep(0.34, 0.28, f.x * 1.5 + f.y) - smoothstep(0.2, 0.14, f.x * 1.5 + f.y) * 0.6;
	c *= mix(mix(0.86, 1.0, stripe), 0.93, far) * mix(1.0 + 0.35 * leaf, 1.12, far);
	c *= 0.82 + 0.18 * smoothstep(0.0, 1.6, UV.y);
	ALBEDO = c;
	ROUGHNESS = 0.8;
}"""
	for v in 3:
		var k := Landmarks.Kit.new(parent, body, "Venue%d" % v, CityLayout.place_xf(v))
		var s := CityLayout.venue_size(v)
		match v:
			0: _club(k, s)
			1: _pub(k, s)
			2: _party(k, s)
		k.done([75.0, 75.0, 75.0][v])


# ---------------------------------------------------------------- parts

## Outer walls with the door, foundation, floor, ceiling, inner skins.
static func _shell(k: Landmarks.Kit, s: Vector3, out: Material, out_col: Color, inner: Material, in_col: Color, floor_mat: Material, floor_col: Color, ceil_col: Color) -> void:
	var hx := s.x * 0.5
	var hz := s.z * 0.5
	var h := s.y
	k.box(out, Vector3(0, h * 0.5, -hz + T * 0.5), Vector3(s.x, h, T), out_col)
	for q: float in [-1.0, 1.0]:
		k.box(out, Vector3(q * (hx - T * 0.5), h * 0.5, 0), Vector3(T, h, s.z), out_col)
		k.box(out, Vector3(q * (hx + DOOR) * 0.5, h * 0.5, hz - T * 0.5), Vector3(hx - DOOR, h, T), out_col)
	k.box(out, Vector3(0, (h + DOOR_H) * 0.5, hz - T * 0.5), Vector3(DOOR * 2, h - DOOR_H, T), out_col)
	# Slab: the foundation goes 3 m down.
	k.vis(Mats.m("concrete_wall"), Vector3(0, -1.52, 0), Vector3(s.x + 0.1, 3.0, s.z + 0.1), Color(0.7, 0.7, 0.7))
	k.shape(Vector3(0, -1.5, 0), Vector3(s.x + 0.1, 3.0, s.z + 0.1))
	var i := T + 0.01
	k.raw(floor_mat, [Vector3(-hx, 0.012, hz), Vector3(-hx, 0.012, -hz), Vector3(hx, 0.012, -hz), Vector3(hx, 0.012, hz)], [Vector2(0, s.z), Vector2(0, 0), Vector2(s.x, 0), Vector2(s.x, s.z)], floor_col)
	k.quad(Mats.flat, Vector3(-hx, h - 0.01, -hz), Vector3(-hx, h - 0.01, hz), Vector3(hx, h - 0.01, hz), Vector3(hx, h - 0.01, -hz), ceil_col)
	k.shape(Vector3(0, h + 0.15, 0), Vector3(s.x, 0.3, s.z))
	_skin(k, Vector3(-hx + i, 0, -hz + i), Vector3(hx - i, 0, -hz + i), 0, h, inner, in_col)
	_skin(k, Vector3(-hx + i, 0, hz - i), Vector3(-hx + i, 0, -hz + i), 0, h, inner, in_col)
	_skin(k, Vector3(hx - i, 0, -hz + i), Vector3(hx - i, 0, hz - i), 0, h, inner, in_col)
	_skin(k, Vector3(hx - i, 0, hz - i), Vector3(DOOR, 0, hz - i), 0, h, inner, in_col)
	_skin(k, Vector3(-DOOR, 0, hz - i), Vector3(-hx + i, 0, hz - i), 0, h, inner, in_col)
	_skin(k, Vector3(DOOR, 0, hz - i), Vector3(-DOOR, 0, hz - i), DOOR_H, h, inner, in_col)


## Vertical surface a -> b seen from the room (a = left).
static func _skin(k: Landmarks.Kit, a: Vector3, b: Vector3, y0: float, y1: float, mat: Material, col: Color, off := 0.0) -> void:
	var n := (b - a).cross(Vector3.UP).normalized() * off
	var up0 := Vector3(0, y0, 0) + n
	var up1 := Vector3(0, y1, 0) + n
	var w := a.distance_to(b)
	k.raw(mat, [a + up0, a + up1, b + up1, b + up0], [Vector2(0, y0), Vector2(0, y1), Vector2(w, y1), Vector2(w, y0)], col)


static func _speaker(k: Landmarks.Kit, p: Vector3, sound: String, db: float, dist: float) -> void:
	var n := Node3D.new()
	n.position = p
	k.root.add_child(n)
	var tree := Engine.get_main_loop() as SceneTree
	var sfx := tree.root.get_node_or_null("Sfx") if tree else null
	if sfx:
		sfx.loop_on(n, sound, db, dist)


static func _bottles(k: Landmarks.Kit, a: Vector3, b: Vector3, step := 0.17) -> void:
	var n := int(a.distance_to(b) / step)
	for i in n:
		if k.rng.randf() < 0.12:
			continue
		var p := a.lerp(b, (i + 0.5) / n)
		var h := k.rng.randf_range(0.2, 0.3)
		var c: Color = [Color(0.05, 0.25, 0.08), Color(0.4, 0.18, 0.03), Color(0.6, 0.62, 0.6), Color(0.08, 0.2, 0.45), Color(0.55, 0.1, 0.08), Color(0.7, 0.55, 0.15)][k.rng.randi() % 6]
		k.lathe(Mats.metal, p, [Vector2(0.042, 0), Vector2(0.042, h * 0.62), Vector2(0.014, h * 0.8), Vector2(0.014, h), Vector2(0, h)], c, 5, k.d)


static func _glass(k: Landmarks.Kit, p: Vector3, full := 0.7) -> void:
	k.lathe(Mats.glass, p, [Vector2(0.032, 0), Vector2(0.044, 0.15)], Color(0.85, 0.9, 0.95, 0.35), 6, k.d)
	if full > 0.05:
		k.lathe(Mats.flat, p, [Vector2(0.03, 0.005), Vector2(0.03 + 0.01 * full, 0.14 * full), Vector2(0, 0.14 * full)], Color(0.75, 0.42, 0.05), 6, k.d)
		k.deco(Mats.flat, p + Vector3(0, 0.14 * full + 0.008, 0), Vector3(0.055, 0.016, 0.055), Color(0.95, 0.9, 0.8))


## Bar counter along local x, front to +z. Back shelves 1.45 m behind it.
static func _bar(k: Landmarks.Kit, p: Vector3, length: float, yaw: float, wood: Material, col: Color, glow: Color, pumps := 0) -> void:
	k.at(p, yaw)
	k.vis(wood, Vector3(0, 0.52, 0), Vector3(length, 1.04, 0.62), col)
	k.vis(Mats.metal, Vector3(0, 1.08, 0.04), Vector3(length + 0.15, 0.07, 0.85), col * 0.8)
	k.shape(Vector3(0, 0.55, 0), Vector3(length, 1.1, 0.8))
	k.deco(Mats.glow, Vector3(0, 0.98, 0.33), Vector3(length, 0.04, 0.03), glow)
	k.beam(Mats.metal, Vector3(-length * 0.5, 0.2, 0.5), Vector3(length * 0.5, 0.2, 0.5), 0.05, 0.05, Color(0.8, 0.6, 0.25), false, k.d)   # foot rail
	for i in int(length / 1.1):
		k.deco(wood, Vector3(-length * 0.5 + 0.55 + i * 1.1, 0.5, 0.33), Vector3(0.9, 0.72, 0.05), col * 0.8)
	# Back bar.
	k.vis(wood, Vector3(0, 0.45, -1.6), Vector3(length, 0.9, 0.45), col)
	k.shape(Vector3(0, 1.2, -1.65), Vector3(length, 2.4, 0.4))
	k.quad(Mats.metal, Vector3(-length * 0.5, 0.9, -1.8), Vector3(-length * 0.5, 2.6, -1.8), Vector3(length * 0.5, 2.6, -1.8), Vector3(length * 0.5, 0.9, -1.8), Color(0.5, 0.5, 0.55))
	for lv in 3:
		var y := 1.2 + lv * 0.46
		k.deco(wood, Vector3(0, y, -1.65), Vector3(length, 0.04, 0.3), col)
		k.deco(Mats.glow, Vector3(0, y - 0.03, -1.5), Vector3(length, 0.02, 0.02), glow)
		_bottles(k, Vector3(-length * 0.5 + 0.1, y + 0.02, -1.64), Vector3(length * 0.5 - 0.1, y + 0.02, -1.64))
	# Stools, glasses, towels, till, pumps.
	for i in int(length / 1.3):
		var x := -length * 0.5 + 0.7 + i * 1.3
		k.lathe(Mats.metal, Vector3(x, 0, 0.92), [Vector2(0.2, 0), Vector2(0.04, 0.06), Vector2(0.04, 0.7)], Color(0.5, 0.5, 0.5), 8, k.d)
		k.lathe(Mats.flat, Vector3(x, 0.7, 0.92), [Vector2(0.17, 0), Vector2(0.2, 0.04), Vector2(0.19, 0.1), Vector2(0, 0.11)], Color(0.38, 0.05, 0.06), 10, k.d)
		if k.rng.randf() < 0.6:
			_glass(k, Vector3(x + 0.2, 1.115, 0.2), k.rng.randf())
	k.deco(Mats.flat, Vector3(length * 0.28, 1.24, -0.1), Vector3(0.4, 0.26, 0.34), Color(0.08, 0.08, 0.09))
	k.deco(Mats.glow, Vector3(length * 0.28, 1.42, -0.18), Vector3(0.34, 0.22, 0.03), Color(0.2, 0.5, 0.8))
	for i in pumps:
		var x := -length * 0.22 + i * 0.32
		k.lathe(Mats.metal, Vector3(x, 1.115, 0.02), [Vector2(0.05, 0), Vector2(0.035, 0.25), Vector2(0.03, 0.3), Vector2(0.045, 0.55), Vector2(0, 0.6)], Color(0.85, 0.65, 0.25) if i % 2 else Color(0.9, 0.88, 0.8), 7, k.d)
		k.deco(Mats.flat, Vector3(x, 1.36, 0.1), Vector3(0.14, 0.18, 0.02), NEON[i % 5] * 0.7)
	k.at()


static func _table(k: Landmarks.Kit, p: Vector3, col: Color, r := 0.45, wood := true) -> void:
	k.lathe(Mats.metal, p, [Vector2(0.27, 0), Vector2(0.05, 0.07), Vector2(0.045, 0.7)], Color(0.1, 0.1, 0.1), 8, k.d)
	k.lathe(Mats.m("wood") if wood else Mats.metal, p + Vector3(0, 0.7, 0), [Vector2(0, 0), Vector2(r, 0), Vector2(r, 0.05), Vector2(0, 0.05)], col, 14)
	k.pillar(p, r * 0.9, 0.75)
	for i in 1 + k.rng.randi() % 3:
		var a := k.rng.randf() * TAU
		_glass(k, p + Vector3(cos(a), 0, sin(a)) * r * 0.6 + Vector3(0, 0.755, 0), k.rng.randf())


static func _stool(k: Landmarks.Kit, p: Vector3, col := Color(0.35, 0.06, 0.05)) -> void:
	for i in 3:
		var a := i * TAU / 3
		k.beam(Mats.m("wood"), p + Vector3(cos(a) * 0.17, 0, sin(a) * 0.17), p + Vector3(cos(a) * 0.1, 0.42, sin(a) * 0.1), 0.04, 0.04, Color(0.35, 0.2, 0.1), false, k.d)
	k.lathe(Mats.flat, p + Vector3(0, 0.42, 0), [Vector2(0.17, 0), Vector2(0.18, 0.06), Vector2(0, 0.08)], col, 9, k.d)


static func _sofa(k: Landmarks.Kit, p: Vector3, yaw: float, w: float, col: Color, back := 0.85) -> void:
	k.at(p, yaw)
	k.vis(Mats.flat, Vector3(0, 0.16, 0), Vector3(w, 0.24, 0.85), col * 0.6)
	var n := maxi(1, roundi(w / 0.8))
	for i in n:
		var x := -w * 0.5 + (i + 0.5) * w / n
		k.vis(Mats.flat, Vector3(x, 0.37, 0.06), Vector3(w / n - 0.03, 0.2, 0.78), col)
		k.vis(Mats.flat, Vector3(x, back * 0.5 + 0.22, -0.34), Vector3(w / n - 0.03, back - 0.42, 0.2), col * 0.92)
	for s: float in [-1.0, 1.0]:
		k.vis(Mats.flat, Vector3(s * (w * 0.5 + 0.08), 0.32, 0), Vector3(0.18, 0.62, 0.88), col * 0.85)
	k.shape(Vector3(0, 0.4, 0), Vector3(w + 0.3, 0.8, 0.9))
	k.at()


## Inside door in a wall. Front +z.
static func _door(k: Landmarks.Kit, p: Vector3, yaw: float, col: Color, title := "", tcol := Color(1, 0.9, 0.7)) -> void:
	k.at(p, yaw)
	k.vis(Mats.m("wood"), Vector3(0, 1.05, 0.02), Vector3(0.95, 2.1, 0.06), col)
	for s: float in [-1.0, 1.0]:
		k.deco(Mats.m("wood"), Vector3(s * 0.53, 1.07, 0.03), Vector3(0.12, 2.2, 0.1), col * 0.7)
	k.deco(Mats.m("wood"), Vector3(0, 2.18, 0.03), Vector3(1.18, 0.12, 0.1), col * 0.7)
	for y: float in [0.6, 1.5]:
		k.deco(Mats.m("wood"), Vector3(0, y, 0.055), Vector3(0.65, 0.65, 0.03), col * 0.85)
	k.deco(Mats.metal, Vector3(0.38, 1.02, 0.09), Vector3(0.12, 0.05, 0.08), Color(0.8, 0.65, 0.3))
	if title != "":
		k.deco(Mats.flat, Vector3(0, 2.42, 0.03), Vector3(1.1, 0.26, 0.04), Color(0.05, 0.05, 0.06))
		k.text(title, Vector3(0, 2.42, 0.06), 0.2, tcol, 1.8, 40)
	k.at()


static func _poster(k: Landmarks.Kit, p: Vector3, yaw: float, w: float, h: float, i: int, lit := false) -> void:
	k.at(p, yaw)
	var c := Color.from_hsv(fmod(i * 0.37 + 0.05, 1.0), 0.7, 0.5)
	k.deco(Mats.metal, Vector3(0, 0, 0), Vector3(w + 0.1, h + 0.1, 0.04), Color(0.06, 0.06, 0.07))
	var m: Material = Mats.glow if lit else Mats.flat
	k.deco(m, Vector3(0, 0, 0.015), Vector3(w, h, 0.03), c)
	k.deco(m, Vector3(0, h * 0.16, 0.025), Vector3(w * 0.7, h * 0.42, 0.02), c.lightened(0.35))
	k.deco(m, Vector3(w * 0.05, h * 0.2, 0.03), Vector3(w * 0.3, h * 0.34, 0.02), Color.from_hsv(fmod(c.h + 0.45, 1.0), 0.7, 0.35))
	var t := k.text(POSTERS[i % POSTERS.size()], Vector3(0, -h * 0.28, 0.045), h * 0.1, Color(1, 0.97, 0.9), 1.6 if lit else 0.9, 45)
	t.width = 1000
	k.at()


## Picture frame with a small landscape or a portrait.
static func _picture(k: Landmarks.Kit, p: Vector3, yaw: float, w: float, h: float) -> void:
	k.at(p, yaw)
	k.deco(Mats.metal, Vector3(0, 0, 0), Vector3(w, h, 0.05), Color(0.6, 0.45, 0.18))
	var sky := Color.from_hsv(k.rng.randf(), 0.25, 0.5)
	k.deco(Mats.flat, Vector3(0, h * 0.12, 0.02), Vector3(w - 0.12, h * 0.6, 0.03), sky)
	k.deco(Mats.flat, Vector3(0, -h * 0.25, 0.02), Vector3(w - 0.12, h * 0.35, 0.03), Color(0.12, 0.18, 0.08))
	if k.rng.randf() < 0.5:
		k.deco(Mats.flat, Vector3(0, -h * 0.05, 0.03), Vector3(w * 0.25, h * 0.45, 0.03), Color(0.2, 0.1, 0.07))
		k.deco(Mats.flat, Vector3(0, h * 0.22, 0.03), Vector3(w * 0.16, h * 0.17, 0.03), Color(0.7, 0.5, 0.4))
	else:
		k.deco(Mats.flat, Vector3(w * 0.15, -h * 0.02, 0.03), Vector3(w * 0.3, h * 0.2, 0.03), Color(0.25, 0.22, 0.2))
	k.at()


static func _fruit_machine(k: Landmarks.Kit, p: Vector3, yaw: float, i: int) -> void:
	k.at(p, yaw)
	k.box(Mats.metal, Vector3(0, 0.95, 0), Vector3(0.75, 1.9, 0.65), [Color(0.45, 0.03, 0.06), Color(0.05, 0.1, 0.4), Color(0.35, 0.05, 0.4)][i % 3])
	k.deco(Mats.glow, Vector3(0, 1.62, 0.33), Vector3(0.66, 0.42, 0.03), NEON[i % 5] * 0.7)
	k.deco(Mats.glow, Vector3(0, 1.18, 0.33), Vector3(0.6, 0.3, 0.03), Color(0.95, 0.9, 0.75))
	for x in 3:
		k.deco(Mats.flat, Vector3(-0.19 + x * 0.19, 1.18, 0.35), Vector3(0.12, 0.16, 0.02), [Color(0.8, 0.05, 0.05), Color(0.85, 0.65, 0.05), Color(0.1, 0.5, 0.15)][(x * i + x) % 3])
	k.deco(Mats.metal, Vector3(0, 0.9, 0.4), Vector3(0.7, 0.08, 0.25), Color(0.6, 0.6, 0.62))
	for x in 5:
		k.deco(Landmarks.led, Vector3(-0.26 + x * 0.13, 0.95, 0.46), Vector3(0.07, 0.03, 0.06), NEON[x], Vector2(x * 0.2, 1.5))
	for y in 6:
		for s: float in [-1.0, 1.0]:
			k.deco(Landmarks.led, Vector3(s * 0.35, 0.95 + y * 0.17, 0.34), Vector3(0.04, 0.06, 0.03), Color(1, 0.75, 0.2), Vector2(y / 6.0, 1.2))
	k.text(["LUCKY SEVENS", "CASH COW", "NOPE CITY"][i % 3], Vector3(0, 1.62, 0.36), 0.12, Color.WHITE, 2.0, 25)
	k.at()


static func _plant(k: Landmarks.Kit, p: Vector3, h := 1.2) -> void:
	k.lathe(Mats.flat, p, [Vector2(0.15, 0), Vector2(0.22, 0.35), Vector2(0, 0.33)], Color(0.45, 0.2, 0.12), 9, k.d)
	for i in 9:
		var a := i * 2.4
		var t := p + Vector3(cos(a) * 0.4, h * (0.65 + 0.35 * sin(i * 1.7)), sin(a) * 0.4)
		var c := p + Vector3(0, 0.33, 0)
		var w := Vector3(-sin(a), 0, cos(a)) * 0.09
		var mid := c.lerp(t, 0.55) + Vector3(0, 0.12, 0)
		for g: float in [-1.0, 1.0]:
			k.quad(Mats.flat, c, mid - w * g, t, mid + w * g, Color(0.06, 0.2, 0.06), false, k.d)


static func _balloon(k: Landmarks.Kit, p: Vector3, col: Color, string := 1.0) -> void:
	k.lathe(Mats.metal, p, [Vector2(0, -0.2), Vector2(0.1, -0.14), Vector2(0.17, 0.0), Vector2(0.15, 0.12), Vector2(0.08, 0.19), Vector2(0, 0.21)], col, 9, k.d)
	k.beam(Mats.flat, p - Vector3(0, 0.2, 0), p - Vector3(0.05, 0.2 + string, 0), 0.01, 0.01, Color(0.8, 0.8, 0.8), false, k.d)


## Mirror ball that turns, with light spots that go round the room.
static func _disco_ball(k: Landmarks.Kit, p: Vector3, r: float) -> void:
	k.beam(Mats.metal, p, p + Vector3(0, r + 0.9, 0), 0.04, 0.04, Color(0.2, 0.2, 0.2))
	var s := Landmarks.Spin.new()
	s.position = p
	s.speed = 0.7
	s.reach = 70.0
	k.root.add_child(s)
	var b := Landmarks.Kit.new(s, k.body, "Ball")
	var rings := 11
	for j in rings:
		var a0 := PI * j / rings - PI * 0.5
		var a1 := PI * (j + 1) / rings - PI * 0.5
		for i in 20:
			var c := Color(0.6, 0.65, 0.75) * b.rng.randf_range(0.4, 1.3)
			var hot := b.rng.randf() < 0.1
			var q := []
			for e: Vector2 in [Vector2(i, a0), Vector2(i, a1), Vector2(i + 1, a1), Vector2(i + 1, a0)]:
				var t := e.x * TAU / 20.0
				q.append(Vector3(cos(e.y) * cos(t), sin(e.y), -cos(e.y) * sin(t)) * r)
			b.quad(Mats.glow if hot else Mats.metal, q[0], q[1], q[2], q[3], Color(0.9, 0.95, 1.0) if hot else c)
	for i in 5:
		var a := i * TAU / 5
		var o := b.spot(Vector3.ZERO, Vector3(cos(a), -0.45 - 0.2 * (i % 2), sin(a)), NEON[i].lerp(Color.WHITE, 0.5), 5.0, 17.0, 5.0, 50.0)
		o.spot_attenuation = 0.4
	b.done(0)


# ---------------------------------------------------------------- club

static func _club(k: Landmarks.Kit, s: Vector3) -> void:
	var render := Mats.m("render")
	var dark := Color(0.16, 0.13, 0.2)
	_shell(k, s, Mats.m("brick_dark"), Color(0.8, 0.75, 0.8), Mats.m("brick_dark"), Color(0.3, 0.26, 0.36), Mats.m("concrete"), Color(0.32, 0.3, 0.36), Color(0.02, 0.02, 0.025))
	var led := Landmarks.led
	# Dance floor.
	k.raw(Mats.dance, [Vector3(-9, 0.03, 1), Vector3(-9, 0.03, -11), Vector3(9, 0.03, -11), Vector3(9, 0.03, 1)], [Vector2(0, 0), Vector2(0, 12), Vector2(18, 12), Vector2(18, 0)])
	for q: Array in [[Vector3(-9.05, 0.03, -5), Vector3(0.1, 0.05, 12.1)], [Vector3(9.05, 0.03, -5), Vector3(0.1, 0.05, 12.1)], [Vector3(0, 0.03, 1.05), Vector3(18.2, 0.05, 0.1)]]:
		k.vis(Mats.metal, q[0], q[1], Color(0.6, 0.6, 0.65))
	# Stage, booth, decks, DJ, LED wall.
	k.box(Mats.m("wood"), Vector3(0, 0.5, -13), Vector3(12, 1.0, 3.2), Color(0.12, 0.1, 0.12))
	k.vis(led, Vector3(0, 0.95, -11.38), Vector3(12, 0.08, 0.06), Color.WHITE, Vector2(0.2, -1))
	k.box(Mats.metal, Vector3(0, 1.55, -12.4), Vector3(4.6, 1.1, 0.9), Color(0.05, 0.05, 0.07))
	for i in 9:
		k.vis(led, Vector3(-2.05 + i * 0.51, 1.55, -11.94), Vector3(0.4, 0.9 - 0.5 * absf(i - 4) / 4.0, 0.03), NEON[i % 5], Vector2(i * 0.13, 1.6))
	for x: float in [-1.1, 1.1]:
		k.deco(Mats.metal, Vector3(x, 2.14, -12.4), Vector3(0.75, 0.08, 0.6), Color(0.1, 0.1, 0.1))
		k.lathe(Mats.metal, Vector3(x, 2.18, -12.4), [Vector2(0.24, 0), Vector2(0.24, 0.03), Vector2(0, 0.03)], Color(0.25, 0.25, 0.28), 16, k.d)
		k.deco(Mats.glow, Vector3(x + 0.33, 2.2, -12.3), Vector3(0.05, 0.03, 0.2), NEON[1])
	k.deco(Mats.metal, Vector3(0, 2.16, -12.4), Vector3(0.6, 0.12, 0.6), Color(0.08, 0.08, 0.09))
	for i in 8:
		k.deco(led, Vector3(-0.22 + (i % 4) * 0.15, 2.23, -12.5 + (i / 4) * 0.2), Vector3(0.06, 0.02, 0.06), NEON[i % 5], Vector2(i * 0.17, 1.0))
	k.deco(Mats.metal, Vector3(0.75, 2.3, -12.7), Vector3(0.5, 0.35, 0.03), Color(0.5, 0.5, 0.52))
	k.deco(Mats.glow, Vector3(0.75, 2.3, -12.72), Vector3(0.46, 0.3, 0.02), Color(0.3, 0.5, 0.9))
	var fig := k.at(Vector3(0, 1.0, -13.2))     # DJ, always there, never looks up
	fig.vis(Mats.flat, Vector3(0, 1.15, 0), Vector3(0.46, 0.62, 0.26), Color(0.7, 0.65, 0.1))
	fig.vis(Mats.flat, Vector3(-0.12, 0.42, 0), Vector3(0.17, 0.84, 0.2), Color(0.05, 0.06, 0.12))
	fig.vis(Mats.flat, Vector3(0.12, 0.42, 0), Vector3(0.17, 0.84, 0.2), Color(0.05, 0.06, 0.12))
	fig.ball(Mats.flat, Vector3(0, 1.62, 0.03), 0.13, Color(0.55, 0.38, 0.3), 10)
	fig.vis(Mats.flat, Vector3(0, 1.72, 0.02), Vector3(0.26, 0.09, 0.3), Color(0.05, 0.05, 0.05))
	for q: float in [-1.0, 1.0]:
		fig.beam(Mats.flat, Vector3(q * 0.28, 1.4, 0), Vector3(q * 0.34, 1.1, 0.35), 0.1, 0.1, Color(0.7, 0.65, 0.1))
		fig.beam(Mats.flat, Vector3(q * 0.34, 1.1, 0.35), Vector3(q * 0.3, 1.24, 0.65), 0.08, 0.08, Color(0.55, 0.38, 0.3))
		fig.vis(Mats.flat, Vector3(q * 0.14, 1.62, 0.02), Vector3(0.05, 0.13, 0.13), Color(0.8, 0.05, 0.1))
	k.at()
	for i in 22:
		for j in 7:
			k.vis(led, Vector3(-6.6 + i * 0.63, 2.0 + j * 0.62, -14.62), Vector3(0.52, 0.5, 0.04), Color.WHITE, Vector2(sin(i * 0.5) * 0.3 + j * 0.09 + i * 0.03, -1))
	k.text("CLUB REGRET", Vector3(0, 6.15, -14.5), 1.0, Color.WHITE, 3.0, 80)
	# Speaker stacks.
	for x: float in [-7.4, 7.4]:
		k.box(Mats.flat, Vector3(x, 1.9, -13.3), Vector3(1.9, 3.8, 1.5), Color(0.03, 0.03, 0.035))
		for y: float in [0.75, 1.95, 3.1]:
			for r: Array in [[0.55, 0.02, Color(0.12, 0.12, 0.13)], [0.42, 0.05, Color(0.05, 0.05, 0.055)], [0.16, 0.09, Color(0.3, 0.3, 0.32)]]:
				Landmarks._disc(k, Mats.metal, Vector3(x, y, -12.55 + r[1]), r[0], r[2], 16)
	# Truss over the floor with lamps, haze shafts and lasers.
	for z: float in [-9.5, -0.5]:
		for o: Vector2 in [Vector2(0, 0), Vector2(0.35, 0), Vector2(0.17, 0.3)]:
			k.beam(Mats.metal, Vector3(-11, 6.0 + o.y, z + o.x), Vector3(11, 6.0 + o.y, z + o.x), 0.06, 0.06, Color(0.5, 0.5, 0.55))
		for i in 22:
			k.beam(Mats.metal, Vector3(-11 + i, 6.0, z), Vector3(-10.5 + i, 6.3, z + 0.17), 0.03, 0.03, Color(0.5, 0.5, 0.55), false, k.d)
			k.beam(Mats.metal, Vector3(-10.5 + i, 6.3, z + 0.17), Vector3(-10 + i, 6.0, z + 0.35), 0.03, 0.03, Color(0.5, 0.5, 0.55), false, k.d)
		for x: float in [-10.8, 10.8]:
			k.beam(Mats.metal, Vector3(x, 6.3, z + 0.17), Vector3(x, 7.0, z + 0.17), 0.05, 0.05, Color(0.3, 0.3, 0.3))
	for i in 10:
		var a := Vector3(-9 + i * 2.0, 5.95, -11.0)
		k.beam(led, a, Vector3((i - 4.5) * 3.4, 3.2 + (i % 3) * 0.8, 14.5), 0.012, 0.012, Color(0.15, 1.0, 0.3) if i % 2 else Color(1, 0.05, 0.3), false, k.d, Vector2(i * 0.31, 0.45))
	var rig := ClubLights.new()
	rig.count = 7
	rig.position = Vector3(0, 6.1, -5)
	k.root.add_child(rig)
	_disco_ball(k, Vector3(0, 5.0, -4.6), 0.75)
	# Bar on the left, with a lit back wall.
	_bar(k, Vector3(-17.2, 0, -2), 14.0, PI * 0.5, Mats.m("wood"), Color(0.35, 0.18, 0.4), NEON[4])
	k.at(Vector3(-19.6, 0, -2), PI * 0.5)
	k.text("NO CREDIT. NO REFUNDS. NO MORE FOR KEVIN.", Vector3(0, 3.1, 0.05), 0.42, NEON[1], 2.6, 50)
	for i in 7:
		k.vis(led, Vector3(-6 + i * 2.0, 4.4, 0.05), Vector3(0.1, 1.6, 0.06), Color.WHITE, Vector2(i * 0.12, -1))
	k.at()
	for i in 5:
		k.lathe(Mats.glow, Vector3(-16.9, 2.7, -7.2 + i * 2.6), [Vector2(0.22, 0), Vector2(0.06, 0.25)], NEON[4] * 0.9, 8)
		k.beam(Mats.flat, Vector3(-16.9, 2.9, -7.2 + i * 2.6), Vector3(-16.9, 7, -7.2 + i * 2.6), 0.02, 0.02, Color(0.02, 0.02, 0.02), false, k.d)
	# VIP booths on the right: a low step, curved sofas, rope.
	k.vis(Mats.m("wood"), Vector3(17.2, 0.05, -4.8), Vector3(5.0, 0.1, 15.4), Color(0.25, 0.08, 0.12))
	k.shape(Vector3(17.2, 0.05, -4.8), Vector3(5.0, 0.1, 15.4))
	for i in 4:
		var z := -10.6 + i * 3.9
		_sofa(k, Vector3(19.1, 0.1, z), -PI * 0.5, 2.6, Color(0.45, 0.03, 0.12), 1.2)
		_sofa(k, Vector3(17.6, 0.1, z - 1.45), 0, 1.6, Color(0.45, 0.03, 0.12), 1.2)
		_table(k, Vector3(17.4, 0.1, z + 0.1), Color(0.1, 0.1, 0.12), 0.5, false)
		k.lathe(Mats.metal, Vector3(17.6, 0.86, z + 0.1), [Vector2(0.13, 0), Vector2(0.16, 0.24)], Color(0.8, 0.8, 0.85), 10, k.d)
		_bottles(k, Vector3(17.55, 0.98, z + 0.1), Vector3(17.72, 0.98, z + 0.1), 0.08)
		k.vis(led, Vector3(19.66, 2.3, z), Vector3(0.05, 0.08, 2.4), Color.WHITE, Vector2(i * 0.2, -1))
		_poster(k, Vector3(19.66, 3.4, z), -PI * 0.5, 1.4, 1.6, i, true)
	for i in 4:
		var p := Vector3(14.6, 0, -11.6 + i * 4.4)
		k.lathe(Mats.metal, p, [Vector2(0.17, 0), Vector2(0.03, 0.05), Vector2(0.03, 0.95), Vector2(0.06, 1.0), Vector2(0, 1.05)], Color(0.85, 0.65, 0.25), 8, k.d)
		if i < 3 and i != 1:
			_rope(k, p + Vector3(0, 0.92, 0), p + Vector3(0, 0.92, 4.4), Color(0.5, 0.02, 0.06))
	k.text("V.I.P.  (VERY INTOXICATED PEOPLE)", Vector3(14.7, 5.0, -4.6), 0.42, NEON[0], 2.6, 50, -PI * 0.5)
	# Columns, podiums with poles.
	for q: float in [-1.0, 1.0]:
		for z: float in [-10.0, 2.0]:
			k.box(render, Vector3(q * 11.3, 3.5, z), Vector3(0.7, 7, 0.7), dark)
			for y: float in [0.4, 2.0, 3.6, 5.2]:
				k.vis(led, Vector3(q * 11.3, y, z), Vector3(0.75, 0.09, 0.75), Color.WHITE, Vector2(y * 0.1, -1))
		k.lathe(Mats.metal, Vector3(q * 11.3, 0, -4), [Vector2(1.0, 0), Vector2(1.0, 0.6), Vector2(0, 0.6)], Color(0.08, 0.08, 0.1), 16)
		k.lathe(led, Vector3(q * 11.3, 0.5, -4), [Vector2(1.03, 0), Vector2(1.03, 0.08)], Color.WHITE, 16, null, Vector2(0.4, -1))
		k.pillar(Vector3(q * 11.3, 0, -4), 1.0, 0.6)
		k.beam(Mats.metal, Vector3(q * 11.3, 0.6, -4), Vector3(q * 11.3, 7, -4), 0.05, 0.05, Color(0.9, 0.9, 0.95))
	# Entrance zone: cloakroom, toilets, benches, posters.
	k.box(Mats.m("wood"), Vector3(12.8, 0.55, 11.4), Vector3(0.7, 1.1, 5.0), Color(0.3, 0.16, 0.2))
	k.vis(Mats.metal, Vector3(12.8, 1.13, 11.4), Vector3(0.95, 0.06, 5.2), Color(0.5, 0.5, 0.55))
	k.text("CLOAKROOM £8", Vector3(12.4, 3.0, 11.4), 0.5, NEON[2], 2.6, 45, -PI * 0.5)
	k.beam(Mats.metal, Vector3(16.5, 1.75, 9.2), Vector3(16.5, 1.75, 13.8), 0.05, 0.05, Color(0.6, 0.6, 0.6), false, k.d)
	for i in 20:
		k.deco(Mats.flat, Vector3(16.5, 1.2, 9.4 + i * 0.22), Vector3(0.45, 1.0, 0.12), Color.from_hsv(k.rng.randf(), 0.4, k.rng.randf_range(0.05, 0.35)))
	_door(k, Vector3(-19.68, 0, 8.0), PI * 0.5, Color(0.2, 0.35, 0.6), "GENTS", NEON[1])
	_door(k, Vector3(-19.68, 0, 10.4), PI * 0.5, Color(0.6, 0.2, 0.4), "LADIES", NEON[0])
	_door(k, Vector3(-19.68, 0, 12.8), PI * 0.5, Color(0.3, 0.3, 0.3), "DO NOT", Color.WHITE)
	_door(k, Vector3(-13.5, 0, -14.68), 0, Color(0.2, 0.2, 0.2), "FIRE EXIT (ALARMED)", Color(0.2, 1, 0.4))
	_sofa(k, Vector3(-14.0, 0, 14.1), PI, 3.2, Color(0.2, 0.05, 0.3))
	_sofa(k, Vector3(-8.4, 0, 14.1), PI, 3.2, Color(0.2, 0.05, 0.3))
	for i in 3:
		_poster(k, Vector3(-15.5 + i * 3.6, 2.6, 14.66), PI, 1.3, 1.8, i + 3, true)
		_poster(k, Vector3(5.0 + i * 2.6, 2.6, 14.66), PI, 1.3, 1.8, i + 6, true)
	k.text("WAY OUT", Vector3(0, 3.1, 14.6), 0.4, Color(0.2, 1, 0.4), 2.4, 50, PI)
	_fruit_machine(k, Vector3(7.5, 0, 14.2), PI, 0)
	_fruit_machine(k, Vector3(8.5, 0, 14.2), PI, 1)
	for p: Vector3 in [Vector3(-12.5, 0, 5.0), Vector3(-10.0, 0, 8.0), Vector3(9.8, 0, 6.0), Vector3(-13.4, 0, 9.4)]:
		_high_table(k, p)
	for i in 14:   # ceiling ducts and beams
		k.deco(Mats.metal, Vector3(0, 6.85, -14 + i * 2.1), Vector3(39, 0.3, 0.14), Color(0.05, 0.05, 0.06))
	k.beam(Mats.metal, Vector3(-13.2, 6.2, -14.5), Vector3(-13.2, 6.2, 14.5), 0.7, 0.7, Color(0.3, 0.3, 0.32))
	k.omni(Vector3(-15, 3.2, -4), NEON[4], 2.4, 10, 60)
	k.omni(Vector3(-15, 3.2, 3), NEON[1], 1.8, 9, 60)
	k.omni(Vector3(16.5, 3.2, -7), NEON[0], 2.2, 10, 60)
	k.omni(Vector3(16.5, 3.2, 1), NEON[0], 1.8, 9, 60)
	k.omni(Vector3(0, 3.8, 10.5), Color(0.5, 0.45, 1.0), 2.0, 11, 60)
	k.omni(Vector3(0, 3.2, -10.5), NEON[4], 2.6, 9, 60)
	k.omni(Vector3(12.0, 3.0, 11), NEON[2], 1.4, 8, 50)
	_speaker(k, Vector3(0, 3, -10), "club", 2.0, 55.0)
	_club_front(k, s)


static func _high_table(k: Landmarks.Kit, p: Vector3) -> void:
	k.lathe(Mats.metal, p, [Vector2(0.28, 0), Vector2(0.05, 0.06), Vector2(0.045, 1.05)], Color(0.6, 0.6, 0.65), 8, k.d)
	k.lathe(Mats.metal, p + Vector3(0, 1.05, 0), [Vector2(0, 0), Vector2(0.36, 0), Vector2(0.36, 0.04), Vector2(0, 0.04)], Color(0.1, 0.1, 0.12), 14)
	k.lathe(Landmarks.led, p + Vector3(0, 1.02, 0), [Vector2(0.37, 0), Vector2(0.37, 0.03)], Color.WHITE, 14, k.d, Vector2(p.x * 0.1, -1))
	k.pillar(p, 0.3, 1.1)
	for i in 3:
		_glass(k, p + Vector3(cos(i * 2.1) * 0.2, 1.095, sin(i * 2.1) * 0.2), k.rng.randf())


static func _rope(k: Landmarks.Kit, a: Vector3, e: Vector3, col: Color) -> void:
	var prev := a
	for i in range(1, 7):
		var u := i / 6.0
		var p := a.lerp(e, u) - Vector3(0, 4.0 * u * (1.0 - u) * 0.28, 0)
		k.beam(Mats.flat, prev, p, 0.05, 0.05, col, false, k.d)
		prev = p


## An old art deco cinema: stepped front, ribs, neon tubes, a fin with the name.
static func _club_front(k: Landmarks.Kit, s: Vector3) -> void:
	var led := Landmarks.led
	var render := Mats.m("render")
	var cream := Color(0.62, 0.5, 0.62)
	var z := s.z * 0.5
	k.box(render, Vector3(0, 8.2, 13.6), Vector3(16, 2.4, 2.8), cream)
	k.box(render, Vector3(0, 11.2, 13.2), Vector3(11.5, 4.0, 2.4), cream)
	k.vis(render, Vector3(0, 13.4, 13.2), Vector3(12.0, 0.4, 2.8), cream * 0.8)
	k.vis(Mats.m("roof_flat"), Vector3(0, 7.32, -1.6), Vector3(s.x + 0.3, 0.25, s.z - 3.0))
	for q: float in [-1.0, 1.0]:
		k.vis(render, Vector3(q * 14.0, 7.7, 14.8), Vector3(12.3, 1.4, 0.6), cream)
		k.vis(render, Vector3(q * 20.05, 3.6, 14.7), Vector3(0.5, 9.8, 0.9), cream)
		k.vis(render, Vector3(q * 19.9, 7.7, -0.3), Vector3(0.4, 1.0, 29.5), cream * 0.8)
	k.vis(render, Vector3(0, 7.7, -14.9), Vector3(40, 1.0, 0.4), cream * 0.8)
	# Front skin, dark tiles at street level, ribs.
	for q: float in [-1.0, 1.0]:
		k.vis(render, Vector3(q * 11.1, 4.95, z + 0.08), Vector3(17.6, 4.1, 0.2), cream)
		k.vis(Mats.metal, Vector3(q * 11.1, 1.4, z + 0.09), Vector3(17.6, 2.8, 0.22), Color(0.03, 0.025, 0.05))
		k.shape(Vector3(q * 11.1, 1.4, z + 0.09), Vector3(17.6, 2.8, 0.22))
		for i in 5:
			k.vis(render, Vector3(q * (3.2 + i * 1.05), 7.6 + (3.0 if i < 3 else 0.0), z + 0.25), Vector3(0.38, 5.4 + (2.0 if i < 3 else 0.0), 0.5), cream * 1.1)
			k.vis(led, Vector3(q * (3.73 + i * 1.05), 7.6 + (3.0 if i < 2 else 0.0), z + 0.22), Vector3(0.1, 5.0 + (2.0 if i < 2 else 0.0), 0.1), Color.WHITE, Vector2(i * 0.09, -1))
		# Neon bands that run around the wings.
		for j in 3:
			var y := 5.0 + j * 0.62
			k.vis(Mats.glow_hot, Vector3(q * 14.0, y, z + 0.26), Vector3(11.7, 0.09, 0.1), [NEON[0], NEON[4], NEON[1]][j])
		k.vis(Mats.glow_hot, Vector3(q * 14.0, 8.45, z + 0.1), Vector3(12.0, 0.1, 0.1), NEON[0])
		# Lit poster cases.
		for i in 3:
			_poster(k, Vector3(q * (6.6 + i * 4.2), 1.75, z + 0.24), 0, 1.6, 2.0, i + (0 if q < 0 else 3), true)
			k.omni(Vector3(q * (6.6 + i * 4.2), 2.6, z + 1.4), NEON[(i + (1 if q > 0 else 0)) % 5], 0.8, 4.5, 60)
		k.vis(led, Vector3(q * 11.1, 2.85, z + 0.26), Vector3(17.4, 0.08, 0.08), Color.WHITE, Vector2(0.5, -1))
	# Canopy with chasing bulbs, letter board.
	k.box(Mats.metal, Vector3(0, 3.55, z + 1.7), Vector3(9.0, 0.9, 3.4), Color(0.05, 0.03, 0.07))
	k.vis(Mats.glow, Vector3(0, 3.55, z + 3.42), Vector3(8.6, 0.72, 0.03), Color(0.95, 0.9, 0.8) * 0.8)
	k.text("TONIGHT: DJ HANGOVER + SUPPORT", Vector3(0, 3.55, z + 3.45), 0.42, Color(0.02, 0.02, 0.03), 1.0, 160)
	for q: float in [-1.0, 1.0]:
		k.vis(Mats.glow, Vector3(q * 4.52, 3.55, z + 1.7), Vector3(0.03, 0.72, 3.1), Color(0.95, 0.9, 0.8) * 0.8)
		k.text("CLUB REGRET", Vector3(q * 4.55, 3.55, z + 1.7), 0.42, Color(0.6, 0.0, 0.2), 1.0, 160, q * PI * 0.5)
	for i in 30:
		k.vis(led, Vector3(-4.4 + i * 0.304, 3.05, z + 3.44), Vector3(0.12, 0.12, 0.1), Color(1, 0.75, 0.35), Vector2(i / 5.0, 1.0))
		k.vis(led, Vector3(-4.4 + i * 0.304, 4.05, z + 3.44), Vector3(0.12, 0.12, 0.1), Color(1, 0.75, 0.35), Vector2(i / 5.0, 1.0))
	for i in 6:
		for j in 3:
			k.vis(Mats.glow_hot, Vector3(-3.75 + i * 1.5, 3.08, z + 0.6 + j * 1.05), Vector3(0.16, 0.05, 0.16), Color(1, 0.8, 0.5))
	# The name, on the stepped centre, and the fin.
	k.vis(Mats.flat, Vector3(0, 5.35, z + 3.05), Vector3(6.4, 2.5, 0.3), Color(0.03, 0.02, 0.05))
	for q: float in [-1.0, 1.0]:
		k.beam(Mats.metal, Vector3(q * 2.8, 6.2, z + 2.95), Vector3(q * 2.8, 5.8, z), 0.1, 0.1, Color(0.1, 0.1, 0.12))
		k.vis(Mats.glow_hot, Vector3(q * 3.2, 5.35, z + 3.2), Vector3(0.08, 2.5, 0.08), NEON[1])
	k.vis(Mats.glow_hot, Vector3(0, 6.6, z + 3.2), Vector3(6.4, 0.08, 0.08), NEON[1])
	k.text("CLUB", Vector3(0, 5.98, z + 3.23), 1.05, NEON[1], 3.0, 500)
	k.text("REGRET", Vector3(0, 4.92, z + 3.23), 1.5, NEON[0], 3.4, 500)
	k.box(Mats.metal, Vector3(0, 12.2, z + 0.9), Vector3(0.5, 10.0, 2.6), Color(0.06, 0.03, 0.09))
	for q: float in [-1.0, 1.0]:
		for i in 6:
			k.text("REGRET"[i], Vector3(q * 0.28, 16.0 - i * 1.5, z + 0.95), 1.5, NEON[0], 3.4, 700, q * PI * 0.5)
		for e: float in [-0.35, 2.15]:
			for i in 22:
				k.vis(led, Vector3(q * 0.27, 7.5 + i * 0.44, z + e), Vector3(0.08, 0.16, 0.16), Color(1, 0.75, 0.3), Vector2(i / 8.0, 0.9))
	k.vis(led, Vector3(0, 12.2, z + 2.25), Vector3(0.36, 9.8, 0.1), Color.WHITE, Vector2(0.1, -1))
	k.vis(Mats.glow_hot, Vector3(0, 17.3, z + 0.9), Vector3(0.6, 0.12, 2.8), NEON[1])
	# Door leaves, carpet, ropes, bouncer's stand.
	for q: float in [-1.0, 1.0]:
		k.box(Mats.metal, Vector3(q * 1.78, 1.3, z + 0.75), Vector3(0.08, 2.5, 1.1), Color(0.25, 0.04, 0.12))
		k.vis(Mats.glow, Vector3(q * 1.78, 1.6, z + 0.75), Vector3(0.1, 0.9, 0.5), NEON[0] * 0.5)
		for i in 3:
			var p := Vector3(q * 2.6, 0, z + 1.0 + i * 1.1)
			k.lathe(Mats.metal, p, [Vector2(0.17, 0), Vector2(0.03, 0.05), Vector2(0.03, 0.95), Vector2(0.06, 1.0), Vector2(0, 1.05)], Color(0.85, 0.65, 0.25), 8, k.d)
			if i < 2:
				_rope(k, p + Vector3(0, 0.92, 0), p + Vector3(0, 0.92, 1.1), Color(0.5, 0.02, 0.06))
	k.vis(Mats.flat, Vector3(0, 0.0, z + 1.9), Vector3(3.0, 0.035, 4.2), Color(0.4, 0.02, 0.05))
	k.omni(Vector3(0, 2.7, z + 1.8), Color(1, 0.75, 0.5), 2.4, 8, 110)
	k.omni(Vector3(0, 6.5, z + 4.0), NEON[0], 4.0, 16, 200)
	for q: float in [-1.0, 1.0]:
		k.omni(Vector3(q * 13.0, 5.6, z + 2.5), NEON[4], 2.6, 12, 160)


# ---------------------------------------------------------------- pub

static func _pub(k: Landmarks.Kit, s: Vector3) -> void:
	var wood := Mats.m("wood")
	var oak := Color(0.42, 0.24, 0.13)
	var hx := s.x * 0.5
	var hz := s.z * 0.5
	var h := s.y
	var i := T + 0.01
	_shell(k, s, Mats.m("stone"), Color(0.95, 0.9, 0.82), paper, Color(0.68, 0.5, 0.28), wood, Color(0.5, 0.32, 0.2), Color(0.5, 0.42, 0.3))
	# Panelling, dado rail, carpet, ceiling beams.
	for q: Array in [[Vector3(-hx + i, 0, -hz + i), Vector3(hx - i, 0, -hz + i)], [Vector3(-hx + i, 0, hz - i), Vector3(-hx + i, 0, -hz + i)], [Vector3(hx - i, 0, -hz + i), Vector3(hx - i, 0, hz - i)],
			[Vector3(hx - i, 0, hz - i), Vector3(DOOR + 0.1, 0, hz - i)], [Vector3(-DOOR - 0.1, 0, hz - i), Vector3(-hx + i, 0, hz - i)]]:
		_skin(k, q[0], q[1], 0, 1.25, wood, oak, 0.03)
		var up := Vector3(0, 1.27, 0)
		k.beam(wood, q[0] + up, q[1] + up, 0.12, 0.08, oak * 0.8)
		var len: float = (q[0] as Vector3).distance_to(q[1])
		for j in int(len / 0.9):
			var p: Vector3 = (q[0] as Vector3).lerp(q[1], (j + 0.5) / int(len / 0.9))
			k.beam(wood, p + Vector3(0, 0.1, 0), p + Vector3(0, 1.2, 0), 0.09, 0.09, oak * 0.75, false, k.d)
	k.raw(Mats.flat, [Vector3(-7, 0.02, 7.6), Vector3(-7, 0.02, -5.4), Vector3(7, 0.02, -5.4), Vector3(7, 0.02, 7.6)], [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO], Color(0.2, 0.04, 0.05))
	for a in 28:
		for b in 26:
			if (a + b) % 2 == 0:
				var c := Vector3(-6.75 + a * 0.5, 0.024, -5.15 + b * 0.5)
				var r := 0.13 if a % 4 == 0 else 0.07
				k.quad(Mats.flat, c + Vector3(-r, 0, 0), c + Vector3(0, 0, -r), c + Vector3(r, 0, 0), c + Vector3(0, 0, r), Color(0.36, 0.22, 0.08) if a % 4 == 0 else Color(0.1, 0.12, 0.16), false, k.d)
	for j in 9:
		k.vis(wood, Vector3(-hx + 1.6 + j * 2.85, h - 0.14, 0), Vector3(0.26, 0.28, s.z - 0.6), oak * 0.55)
	k.vis(wood, Vector3(0, h - 0.3, 1.2), Vector3(s.x - 0.6, 0.3, 0.32), oak * 0.55)
	for x: float in [-6.8, 6.8]:
		k.box(wood, Vector3(x, h * 0.5, 1.2), Vector3(0.28, h, 0.28), oak * 0.6)
		for q: float in [-1.0, 1.0]:
			k.beam(wood, Vector3(x, h - 1.0, 1.2), Vector3(x + q * 0.9, h - 0.3, 1.2), 0.14, 0.14, oak * 0.6)
	# Bar at the back with pumps, a canopy with hanging glasses, crisps, chalk board.
	_bar(k, Vector3(-2.6, 0, -7.05), 14.6, 0.0, wood, oak, Color(1.0, 0.6, 0.2), 6)
	k.vis(wood, Vector3(-2.6, 2.95, -7.0), Vector3(14.8, 0.35, 0.9), oak * 0.8)
	k.vis(Mats.glow, Vector3(-2.6, 2.76, -7.0), Vector3(14.0, 0.03, 0.1), Color(1, 0.7, 0.35))
	for j in 30:
		k.lathe(Mats.glass, Vector3(-9.5 + j * 0.47, 2.55, -7.0), [Vector2(0.045, 0), Vector2(0.035, 0.13), Vector2(0.01, 0.2)], Color(0.9, 0.95, 1, 0.4), 5, k.d)
	for x: float in [-9.8, 4.6]:
		k.box(wood, Vector3(x, 1.95, -6.85), Vector3(0.2, 1.75, 0.2), oak * 0.8)
	k.text("THE LEGLESS ARMS   EST. 1703   BARRED: 1704", Vector3(-2.6, 2.95, -6.53), 0.24, Color(1, 0.8, 0.4), 1.4, 40)
	k.at(Vector3(6.6, 0, -8.66))
	k.deco(wood, Vector3(0, 2.3, 0), Vector3(1.9, 1.7, 0.06), oak * 0.7)
	k.deco(Mats.flat, Vector3(0, 2.3, 0.02), Vector3(1.75, 1.55, 0.05), Color(0.03, 0.04, 0.035))
	k.text("TODAY'S SPECIALS\npie\nother pie\nwarm beer\ncold stare", Vector3(0, 2.3, 0.06), 0.2, Color(0.9, 0.9, 0.85), 1.0, 30)
	k.at()
	_door(k, Vector3(8.7, 0, -8.67), 0, Color(0.55, 0.3, 0.2), "GENTS")
	_door(k, Vector3(10.3, 0, -8.67), 0, Color(0.55, 0.3, 0.2), "LADIES")
	# Stairs that go nowhere useful.
	for j in 9:
		k.box(wood, Vector3(12.0, 0.12 + j * 0.22, -4.6 - j * 0.3), Vector3(1.3, 0.24 + j * 0.0, 0.34), oak)
	k.box(wood, Vector3(12.0, 0.9, -6.9), Vector3(1.4, 1.8, 0.1), oak * 0.8)
	k.fence(Vector3(11.3, 0.0, -4.4), Vector3(11.3, 2.0, -7.2), 0.95, Color(0.3, 0.17, 0.1), 0.3, 1)
	k.text("PRIVATE", Vector3(12.0, 1.4, -4.2), 0.14, Color(1, 0.8, 0.4), 1.2, 20)
	# Fireplace on the right wall.
	k.at(Vector3(hx - T, 0, 1.4), -PI * 0.5)
	k.box(Mats.m("brick_red"), Vector3(-1.0, 0.65, 0.35), Vector3(0.5, 1.3, 0.7))
	k.box(Mats.m("brick_red"), Vector3(1.0, 0.65, 0.35), Vector3(0.5, 1.3, 0.7))
	k.box(Mats.m("brick_red"), Vector3(0, 2.75, 0.3), Vector3(2.5, 2.9, 0.6))
	k.vis(wood, Vector3(0, 1.4, 0.45), Vector3(2.9, 0.18, 0.95), oak * 0.6)
	k.shape(Vector3(0, 0.65, 0.2), Vector3(1.6, 1.3, 0.4))
	k.vis(Mats.flat, Vector3(0, 0.65, 0.05), Vector3(1.5, 1.3, 0.06), Color(0.02, 0.015, 0.01))
	k.vis(Mats.m("stone"), Vector3(0, 0.04, 0.75), Vector3(2.7, 0.08, 0.9))
	for j in 5:
		k.beam(Mats.flat, Vector3(-0.45 + j * 0.1, 0.18, 0.2 + (j % 2) * 0.2), Vector3(0.5 - j * 0.12, 0.26 + (j % 3) * 0.06, 0.45), 0.12, 0.12, Color(0.12, 0.05, 0.02))
		var fx := -0.4 + j * 0.2
		var fh := 0.35 + 0.25 * sin(j * 2.2) * 0.8
		k.tri(Landmarks.led, Vector3(fx - 0.14, 0.25, 0.4), Vector3(fx, 0.35 + fh, 0.36), Vector3(fx + 0.14, 0.25, 0.4), Color(1, 0.35, 0.05))
	k.vis(Mats.glow, Vector3(0, 0.2, 0.3), Vector3(0.9, 0.1, 0.3), Color(1, 0.3, 0.05))
	k.omni(Vector3(0, 0.8, 1.2), Color(1, 0.45, 0.12), 2.2, 6, 50)
	_picture(k, Vector3(hx - T - 0.66, 2.5, 1.4), -PI * 0.5, 1.5, 1.0)
	k.at(Vector3(hx - T, 0, 1.4), -PI * 0.5)
	for x: float in [-1.0, -0.6, 0.7, 1.1]:
		k.lathe(Mats.metal, Vector3(x, 1.5, 0.5), [Vector2(0.06, 0), Vector2(0.09, 0.15), Vector2(0.07, 0.2)], Color(0.85, 0.65, 0.25), 8, k.d)
	k.at()
	_sofa(k, Vector3(10.4, 0, 4.0), PI * 1.15, 1.5, Color(0.25, 0.1, 0.05), 1.05)
	_sofa(k, Vector3(9.6, 0, -0.5), 0.35, 1.0, Color(0.25, 0.1, 0.05), 1.05)
	# Booths along the left wall with high backs.
	for j in 4:
		var z := -4.4 + j * 3.1
		k.box(wood, Vector3(-11.6, 0.75, z - 1.42), Vector3(2.2, 1.5, 0.1), oak * 0.8)
		_bench(k, Vector3(-11.6, 0, z - 1.1), 0, 2.0, oak)
		_bench(k, Vector3(-11.6, 0, z + 1.1), PI, 2.0, oak)
		k.vis(wood, Vector3(-11.6, 0.73, z), Vector3(1.9, 0.06, 0.85), oak * 1.2)
		k.shape(Vector3(-11.6, 0.4, z), Vector3(1.9, 0.76, 0.8))
		k.deco(Mats.metal, Vector3(-11.6, 0.36, z), Vector3(0.1, 0.72, 0.5), Color(0.08, 0.08, 0.08))
		for g in 3:
			_glass(k, Vector3(-12.2 + g * 0.5, 0.765, z + 0.2 * sin(g * 3.0 + j)), k.rng.randf())
		k.lathe(Mats.glow, Vector3(-12.55, 2.0, z), [Vector2(0.14, 0), Vector2(0.09, 0.2)], Color(1, 0.7, 0.35), 8)
		_picture(k, Vector3(-hx + T + 0.03, 2.7, z), PI * 0.5, 1.1, 0.8)
	# Loose tables near the front windows.
	for p: Vector3 in [Vector3(-8.0, 0, 6.6), Vector3(-5.2, 0, 7.2), Vector3(5.2, 0, 7.2), Vector3(8.0, 0, 6.8), Vector3(-7.9, 0, 3.0)]:
		_table(k, p, oak * 1.3)
		for g in 3:
			_stool(k, p + Vector3(cos(g * 2.1 + p.x), 0, sin(g * 2.1 + p.x)) * 0.8)
	# Pool table and its lamp.
	k.at(Vector3(8.4, 0, -4.2), PI * 0.5)
	k.vis(wood, Vector3(0, 0.62, 0), Vector3(1.55, 0.36, 2.75), oak * 0.8)
	for x: float in [-0.6, 0.6]:
		for z: float in [-1.15, 1.15]:
			k.vis(wood, Vector3(x, 0.24, z), Vector3(0.18, 0.48, 0.18), oak * 0.7)
	k.vis(Mats.flat, Vector3(0, 0.805, 0), Vector3(1.32, 0.03, 2.52), Color(0.03, 0.3, 0.12))
	k.shape(Vector3(0, 0.45, 0), Vector3(1.55, 0.9, 2.75))
	for x: float in [-0.7, 0.7]:
		k.vis(wood, Vector3(x, 0.84, 0), Vector3(0.12, 0.08, 2.75), oak)
	for z: float in [-1.31, 1.31]:
		k.vis(wood, Vector3(0, 0.84, z), Vector3(1.5, 0.08, 0.12), oak)
	for g in 11:
		k.ball(Mats.metal, Vector3(sin(g * 2.4) * 0.5, 0.85, cos(g * 3.7) * 1.0), 0.032, Color.from_hsv(g / 11.0, 0.85, 0.8) if g else Color(0.95, 0.95, 0.9), 7, k.d)
	k.beam(wood, Vector3(-0.4, 0.88, -1.4), Vector3(0.3, 0.86, 0.1), 0.025, 0.025, Color(0.8, 0.6, 0.35), false, k.d)
	k.vis(Mats.flat, Vector3(0, 2.45, 0), Vector3(0.5, 0.2, 1.9), Color(0.03, 0.2, 0.08))
	k.vis(Mats.glow, Vector3(0, 2.34, 0), Vector3(0.42, 0.03, 1.8), Color(1, 0.85, 0.55))
	k.omni(Vector3(0, 2.1, 0), Color(1, 0.85, 0.55), 1.6, 5, 45)
	k.at()
	# Fruit machines, darts, juke box, telly, coat hooks, dog.
	_fruit_machine(k, Vector3(12.3, 0, 7.2), -PI * 0.5, 0)
	_fruit_machine(k, Vector3(12.3, 0, 6.2), -PI * 0.5, 1)
	k.at(Vector3(hx - T - 0.02, 1.75, -1.8), -PI * 0.5)
	for r: Array in [[0.42, 0.0, Color(0.03, 0.03, 0.03)], [0.3, 0.02, Color(0.75, 0.68, 0.5)], [0.27, 0.025, Color(0.45, 0.05, 0.05)], [0.24, 0.03, Color(0.72, 0.65, 0.48)], [0.15, 0.035, Color(0.05, 0.3, 0.1)], [0.12, 0.04, Color(0.72, 0.65, 0.48)], [0.03, 0.045, Color(0.7, 0.05, 0.05)]]:
		Landmarks._disc(k, Mats.flat, Vector3(0, 0, 0.02 + r[1]), r[0], r[2], 18)
	k.at(Vector3(4.6, 0, hz - T - 0.35), PI)
	k.box(Mats.metal, Vector3(0, 0.7, 0), Vector3(1.0, 1.4, 0.6), Color(0.35, 0.08, 0.05))
	k.lathe(Mats.glow, Vector3(0, 1.35, 0.0), [Vector2(0.5, 0), Vector2(0.35, 0.35), Vector2(0, 0.42)], NEON[2] * 0.6, 14)
	k.vis(Landmarks.led, Vector3(0, 0.75, 0.31), Vector3(0.8, 0.9, 0.03), Color.WHITE, Vector2(0.2, -1))
	k.at()
	k.deco(Mats.flat, Vector3(-11.5, 3.0, 8.4), Vector3(1.9, 1.1, 0.12), Color(0.02, 0.02, 0.02))
	k.deco(Mats.glow, Vector3(-11.5, 3.0, 8.33), Vector3(1.78, 0.98, 0.02), Color(0.1, 0.45, 0.15))
	k.text("0 - 0   FT", Vector3(-11.5, 3.3, 8.31), 0.2, Color.WHITE, 1.6, 30, PI)
	for p: Vector3 in [Vector3(-8, 3.2, 0), Vector3(-2.5, 3.2, 3.2), Vector3(3.5, 3.2, -1.5), Vector3(8.0, 3.2, 5.4)]:
		k.omni(p, Color(1, 0.68, 0.38), 3.4, 10, 55)
		k.beam(Mats.metal, p + Vector3(0, 0.2, 0), p + Vector3(0, 1.0, 0), 0.03, 0.03, Color(0.1, 0.08, 0.05), false, k.d)
		for g in 5:
			var a := g * TAU / 5
			k.beam(Mats.metal, p + Vector3(0, 0.15, 0), p + Vector3(cos(a) * 0.4, 0.05, sin(a) * 0.4), 0.03, 0.03, Color(0.75, 0.55, 0.2), false, k.d)
			k.lathe(Mats.glow, p + Vector3(cos(a) * 0.4, 0.07, sin(a) * 0.4), [Vector2(0.05, 0), Vector2(0.08, 0.1), Vector2(0.05, 0.16)], Color(1, 0.72, 0.4), 6, k.d)
	k.at()
	_speaker(k, Vector3(0, 2.5, 0), "bar", 0.0, 28.0)
	_pub_outside(k, s, oak)


static func _bench(k: Landmarks.Kit, p: Vector3, yaw: float, w: float, oak: Color) -> void:
	k.at(p, yaw)
	k.vis(Mats.m("wood"), Vector3(0, 0.22, 0), Vector3(w, 0.44, 0.5), oak)
	k.vis(Mats.flat, Vector3(0, 0.47, 0), Vector3(w - 0.05, 0.08, 0.5), Color(0.36, 0.05, 0.06))
	k.vis(Mats.flat, Vector3(0, 0.95, -0.24), Vector3(w - 0.05, 0.75, 0.08), Color(0.36, 0.05, 0.06))
	k.shape(Vector3(0, 0.35, -0.05), Vector3(w, 0.7, 0.55))
	k.at()


static func _pub_outside(k: Landmarks.Kit, s: Vector3, oak: Color) -> void:
	var wood := Mats.m("wood")
	var stone := Mats.m("stone")
	var tile := Mats.m("roof_tile")
	var plaster := Color(0.98, 0.92, 0.78)
	var hx := s.x * 0.5
	var hz := s.z * 0.5
	var y0 := s.y
	var up := 3.0
	var beam := Color(0.13, 0.08, 0.06)
	# Upper floor hangs over the street by 0.5 m: plaster with black timber.
	k.box(Mats.m("render"), Vector3(0, y0 + up * 0.5 + 0.1, 0.25), Vector3(s.x + 0.3, up, s.z + 0.5), plaster)
	k.vis(wood, Vector3(0, y0 + 0.05, 0.25), Vector3(s.x + 0.5, 0.35, s.z + 0.7), beam)
	k.gable(tile, Mats.m("render"), Vector3(0, y0 + up + 0.1, 0.25), 0, s.x + 0.3, s.z + 0.5, 6.0, 0.6, Color(0.9, 0.75, 0.68), plaster)
	# Two front gables.
	for x: float in [-7.6, 7.6]:
		k.gable(tile, Mats.m("render"), Vector3(x, y0 + up + 0.1, 6.4), PI * 0.5, 7.2, 6.0, 3.6, 0.35, Color(0.9, 0.75, 0.68), plaster)
		k.vis(Mats.m("render"), Vector3(x, y0 + up * 0.5 + 0.1, 6.45), Vector3(6.0, up, 7.0), plaster)
		var z := 10.0
		k.at(Vector3(x, 0, z))
		for q: float in [-1.0, 1.0]:
			k.beam(wood, Vector3(q * 3.2, y0 + up - 0.1, 0.08), Vector3(0, y0 + up + 3.7, 0.08), 0.12, 0.3, beam)
			k.beam(wood, Vector3(q * 1.5, y0 + up + 0.2, 0.04), Vector3(q * 0.2, y0 + up + 1.9, 0.04), 0.1, 0.2, beam)
		k.vis(wood, Vector3(0, y0 + up + 0.1, 0.02), Vector3(6.2, 0.26, 0.14), beam)
		k.vis(wood, Vector3(0, y0 + up + 1.8, 0.0), Vector3(3.0, 0.2, 0.12), beam)
		k.window(Vector3(0, y0 + 1.65, -0.02), 1.9, 1.4, Color(1, 0.7, 0.35) * 0.7, beam, 3, 2)
		for q: float in [-1.0, 1.0]:
			k.vis(wood, Vector3(q * 2.95, y0 + up * 0.5 + 0.1, 0), Vector3(0.26, up, 0.12), beam)
			k.vis(wood, Vector3(q * 1.35, y0 + up * 0.5 + 0.1, 0), Vector3(0.2, up, 0.1), beam)
			k.beam(wood, Vector3(q * 1.45, y0 + 0.2, 0), Vector3(q * 2.85, y0 + up, 0), 0.1, 0.2, beam)
		k.at()
	k.at(Vector3(0, 0, hz + 0.5))
	for x: float in [-4.4, -3.0, -1.5, 1.5, 3.0, 4.4]:
		k.vis(wood, Vector3(x, y0 + up * 0.5 + 0.1, 0), Vector3(0.2, up, 0.1), beam)
	for q: float in [-1.0, 1.0]:
		k.beam(wood, Vector3(q * 1.6, y0 + 0.3, 0), Vector3(q * 2.9, y0 + up, 0), 0.08, 0.18, beam)
		k.window(Vector3(q * 3.7, y0 + 1.65, -0.02), 1.0, 1.3, Color(1, 0.7, 0.35) * 0.55, beam, 1, 2)
	k.window(Vector3(0, y0 + 1.65, -0.02), 1.6, 1.3, Color(0, 0, 0, 0), beam, 2, 2)
	k.at()
	for q: float in [-1.0, 1.0]:        # sides and back
		k.at(Vector3.ZERO, q * PI * 0.5)
		for j in 5:
			k.vis(wood, Vector3(-8.0 + j * 4.0, y0 + up * 0.5 + 0.1, hx + 0.16), Vector3(0.22, up, 0.1), beam)
			if j < 4:
				k.window(Vector3(-6.0 + j * 4.0, y0 + 1.7, hx + 0.13), 1.2, 1.3, Color(1, 0.7, 0.35) * 0.6 if (j + int(q)) % 2 else Color(0, 0, 0, 0), beam, 1, 2)
				k.window(Vector3(-6.0 + j * 4.0, 2.2, hx), 1.1, 1.5, Color(1, 0.62, 0.28) * 0.6, Color(0.1, 0.22, 0.12), 1, 2)
		k.at()
	# Ground floor front: frosted windows with lettering, green woodwork, lanterns, baskets.
	var green := Color(0.04, 0.17, 0.09)
	k.at(Vector3(0, 0, hz))
	for q: float in [-1.0, 1.0]:
		for x: float in [4.4, 9.4]:
			k.vis(wood, Vector3(q * x, 1.95, 0.1), Vector3(3.9, 2.9, 0.2), green * 2.2)
			k.window(Vector3(q * x, 2.25, 0.2), 3.3, 1.9, Color(1.0, 0.66, 0.32) * 0.75, green * 1.6, 3, 1)
			k.quad(Mats.glow, Vector3(q * x - 1.6, 1.35, 0.25), Vector3(q * x - 1.6, 2.2, 0.25), Vector3(q * x + 1.6, 2.2, 0.25), Vector3(q * x + 1.6, 1.35, 0.25), Color(0.95, 0.85, 0.7) * 0.6)
			k.text(["FINE ALES", "WARM WINES", "BAR SNACKS", "NO DANCING"][int(x > 5) + (2 if q > 0 else 0)], Vector3(q * x, 1.78, 0.28), 0.34, Color(0.35, 0.16, 0.05), 1.0, 60)
			k.vis(Mats.flat, Vector3(q * x, 0.95, 0.42), Vector3(3.2, 0.28, 0.32), Color(0.2, 0.1, 0.06))
			for j in 12:
				k.ball(Mats.flat, Vector3(q * x - 1.45 + j * 0.26, 1.16, 0.42), 0.13, [Color(0.6, 0.06, 0.12), Color(0.08, 0.25, 0.06), Color(0.75, 0.5, 0.65), Color(0.06, 0.2, 0.05)][j % 4], 6, k.d)
		k.vis(wood, Vector3(q * 2.0, 1.5, 0.12), Vector3(0.45, 3.0, 0.35), green * 2.2)
		k.box(wood, Vector3(q * 1.74, 1.3, 0.72), Vector3(0.08, 2.5, 1.05), oak)     # open leaf
		k.vis(Mats.metal, Vector3(q * 2.35, 2.7, 0.4), Vector3(0.06, 0.06, 0.5), Color(0.05, 0.05, 0.05))
		k.lathe(Mats.glow_hot, Vector3(q * 2.35, 2.25, 0.62), [Vector2(0.1, 0), Vector2(0.17, 0.35)], Color(1, 0.66, 0.3) * 0.8, 6)
		k.lathe(Mats.metal, Vector3(q * 2.35, 2.6, 0.62), [Vector2(0.21, 0), Vector2(0, 0.2)], Color(0.05, 0.05, 0.05), 6)
		k.omni(Vector3(q * 2.35, 2.3, 1.2), Color(1, 0.66, 0.32), 1.8, 7.5, 110)
		for x: float in [6.9, 12.2]:
			k.ball(Mats.m("hedge"), Vector3(q * x, 2.95, 0.6), 0.3, Color.WHITE, 8, k.d)
			for j in 7:
				k.ball(Mats.flat, Vector3(q * x + cos(j * 0.9) * 0.27, 2.95 + sin(j * 2.0) * 0.12, 0.6 + sin(j * 0.9) * 0.27), 0.07, [Color(0.8, 0.1, 0.3), Color(0.85, 0.7, 0.2), Color(0.7, 0.3, 0.7)][j % 3], 5, k.d)
			k.beam(Mats.metal, Vector3(q * x, 3.8, 0), Vector3(q * x, 3.3, 0.6), 0.03, 0.03, Color(0.05, 0.05, 0.05), false, k.d)
		# Barrels.
		k.lathe(wood, Vector3(q * 6.9, 0, 0.65), [Vector2(0.3, 0), Vector2(0.38, 0.45), Vector2(0.3, 0.9), Vector2(0, 0.88)], oak, 12)
		k.pillar(Vector3(q * 6.9, 0, 0.65), 0.36, 0.9)
	k.vis(wood, Vector3(0, 3.55, 0.2), Vector3(23.0, 0.75, 0.3), green * 2.0)
	k.vis(Mats.metal, Vector3(0, 3.97, 0.22), Vector3(23.2, 0.08, 0.4), Color(0.7, 0.5, 0.15))
	k.text("THE LEGLESS ARMS", Vector3(0, 3.55, 0.38), 0.66, Color(1, 0.78, 0.32), 2.2, 260)
	for x: float in [-9.0, -4.5, 0.0, 4.5, 9.0]:   # picture lamps above the name
		k.beam(Mats.metal, Vector3(x, 4.05, 0.3), Vector3(x, 4.15, 0.95), 0.04, 0.04, Color(0.7, 0.5, 0.15), false, k.d)
		k.vis(Mats.glow_hot, Vector3(x, 4.08, 0.95), Vector3(0.6, 0.08, 0.14), Color(1, 0.75, 0.4))
	k.omni(Vector3(-7.0, 3.6, 2.2), Color(1, 0.7, 0.36), 1.8, 9, 120)
	k.omni(Vector3(7.0, 3.6, 2.2), Color(1, 0.7, 0.36), 1.8, 9, 120)
	# Hanging sign: a pair of trousers with nobody in them.
	k.beam(Mats.metal, Vector3(12.6, 6.6, 0.4), Vector3(12.6, 6.6, 2.6), 0.08, 0.08, Color(0.05, 0.05, 0.05))
	k.beam(Mats.metal, Vector3(12.6, 5.8, 0.4), Vector3(12.6, 6.6, 1.8), 0.05, 0.05, Color(0.05, 0.05, 0.05))
	k.vis(wood, Vector3(12.6, 5.55, 1.75), Vector3(0.12, 1.75, 1.4), beam)
	for q: float in [-1.0, 1.0]:
		k.at(Vector3(12.6 + q * 0.07, 5.55, hz + 1.75), q * PI * 0.5)
		k.vis(Mats.flat, Vector3(0, 0, 0), Vector3(1.24, 1.58, 0.03), Color(0.1, 0.22, 0.35))
		k.vis(Mats.flat, Vector3(0, 0.1, 0.02), Vector3(0.5, 0.2, 0.03), Color(0.75, 0.6, 0.15))
		for g: float in [-1.0, 1.0]:
			k.vis(Mats.flat, Vector3(g * 0.15, -0.2, 0.02), Vector3(0.2, 0.5, 0.03), Color(0.75, 0.6, 0.15))
		k.text("THE LEGLESS ARMS", Vector3(0, 0.6, 0.03), 0.14, Color(1, 0.85, 0.5), 1.4, 60)
		k.at()
	k.spot(Vector3(11.4, 6.9, hz + 1.75), Vector3(12.6, 5.5, hz + 1.75), Color(1, 0.8, 0.5), 3.0, 4, 45, 100)
	k.at()
	for q: Array in [[-10.5, -2.0], [10.8, 3.0]]:   # chimneys
		k.box(Mats.m("brick_red"), Vector3(q[0], y0 + up + 4.6, q[1]), Vector3(1.4, 7.6, 1.0))
		for g: float in [-0.35, 0.35]:
			k.cyl(Mats.flat, Vector3(q[0] + g, y0 + up + 8.4, q[1]), 0.17, 0.14, 0.6, Color(0.5, 0.25, 0.15), 8)
	# Beer garden on the +x side: tables with parasols, bulbs, a heater, a fence. It has its own ground level.
	var c := k.xf * Vector3(19.5, 0, 0)
	var gy := CityLayout.height(c.x, c.z) - k.xf.origin.y + 0.03
	k.at(Vector3(19.5, gy, 0))
	k.vis(Mats.m("concrete_wall"), Vector3(0, -0.52, 0), Vector3(12, 1.0, 17))
	k.floor(Mats.m("setts"), -6, -8.5, 6, 8.5, 0)
	k.shape(Vector3(0, -0.5, 0), Vector3(12, 1.0, 17))
	for j in 5:
		var p := Vector3(-3.2 + (j % 2) * 5.8, 0, -6.0 + j * 3.0)
		k.vis(wood, p + Vector3(0, 0.74, 0), Vector3(1.9, 0.07, 0.8), Color(0.65, 0.48, 0.32))
		k.shape(p + Vector3(0, 0.4, 0), Vector3(1.9, 0.8, 1.7))
		for q: float in [-1.0, 1.0]:
			k.vis(wood, p + Vector3(0, 0.44, q * 0.75), Vector3(1.9, 0.06, 0.3), Color(0.65, 0.48, 0.32))
			k.beam(wood, p + Vector3(q * 0.7, 0, -0.75), p + Vector3(q * 0.7, 0.72, -0.2), 0.08, 0.1, Color(0.5, 0.36, 0.24))
			k.beam(wood, p + Vector3(q * 0.7, 0, 0.75), p + Vector3(q * 0.7, 0.72, 0.2), 0.08, 0.1, Color(0.5, 0.36, 0.24))
			_glass(k, p + Vector3(q * 0.4, 0.78, q * 0.15), k.rng.randf())
		k.cyl(Mats.metal, p, 0.03, 0.03, 2.5, Color(0.8, 0.8, 0.8), 6)
		k.lathe(Mats.flat, p + Vector3(0, 2.1, 0), [Vector2(1.35, 0), Vector2(0, 0.55)], [Color(0.5, 0.05, 0.08), green * 2.0][j % 2], 8, null, Vector2.ZERO, false)
	for q: Array in [[Vector3(-5.9, 0, -8.4), Vector3(5.9, 0, -8.4)], [Vector3(5.9, 0, -8.4), Vector3(5.9, 0, 8.4)], [Vector3(-3.0, 0, 8.4), Vector3(5.9, 0, 8.4)]]:
		k.fence(q[0], q[1], 1.2, oak, 1.2, 3)
	for p: Array in [[Vector3(-5.8, 0, -8), Vector3(5.8, 0, -8)], [Vector3(5.8, 0, -8), Vector3(5.8, 0, 8)], [Vector3(-5.8, 0, -2), Vector3(5.8, 0, 0)], [Vector3(-5.8, 0, 6), Vector3(5.8, 0, 8)]]:
		for e: Vector3 in p:
			if e.x > 0.0:
				k.beam(wood, e, e + Vector3(0, 3.3, 0), 0.12, 0.12, oak)
		Landmarks._festoon(k, p[0] + Vector3(0, 3.6, 0), p[1] + Vector3(0, 3.2, 0), 0.7, 16)
	k.omni(Vector3(0, 3.0, -3), Color(1, 0.7, 0.4), 2.2, 10, 90)
	k.omni(Vector3(0, 3.0, 4), Color(1, 0.7, 0.4), 2.2, 10, 90)
	k.at()


# ---------------------------------------------------------------- house party

static func _party(k: Landmarks.Kit, s: Vector3) -> void:
	var wood := Mats.m("wood")
	var hx := s.x * 0.5
	var hz := s.z * 0.5
	_shell(k, s, Mats.m("brick_red"), Color(1, 0.95, 0.9), paper, Color(0.62, 0.66, 0.5), wood, Color(0.75, 0.55, 0.38), Color(0.6, 0.58, 0.54))
	var i := T + 0.012
	for q: Array in [[Vector3(-hx + i, 0, -hz + i), Vector3(hx - i, 0, -hz + i)], [Vector3(-hx + i, 0, hz - i), Vector3(-hx + i, 0, -hz + i)], [Vector3(hx - i, 0, -hz + i), Vector3(hx - i, 0, hz - i)]]:
		k.beam(Mats.flat, q[0] + Vector3(0, 0.08, 0), q[1] + Vector3(0, 0.08, 0), 0.05, 0.16, Color(0.85, 0.83, 0.78), false, k.d)
		k.beam(Mats.flat, q[0] + Vector3(0, s.y - 0.08, 0), q[1] + Vector3(0, s.y - 0.08, 0), 0.12, 0.12, Color(0.85, 0.83, 0.78), false, k.d)
	# Kitchen wing on the right behind a half wall: tiles, units, cooker, fridge, island with bottles.
	k.floor(Mats.m("paving"), 4.6, -7.68, 9.68, -1.0, 0.02, Color(1.1, 1.1, 1.05))
	k.box(paper, Vector3(4.6, 1.7, -6.9), Vector3(0.18, 3.4, 1.6), Color(0.62, 0.66, 0.55))
	k.vis(paper, Vector3(4.6, 2.95, -3.6), Vector3(0.18, 0.9, 5.2), Color(0.62, 0.66, 0.55))
	k.box(paper, Vector3(7.9, 1.7, -0.9), Vector3(3.6, 3.4, 0.18), Color(0.62, 0.66, 0.55))
	var unit := Color(0.82, 0.84, 0.8)
	k.box(Mats.flat, Vector3(7.0, 0.45, -7.35), Vector3(4.4, 0.9, 0.65), unit)
	k.box(Mats.flat, Vector3(9.35, 0.45, -4.2), Vector3(0.65, 0.9, 4.0), unit)
	k.vis(wood, Vector3(7.0, 0.93, -7.33), Vector3(4.5, 0.06, 0.72), Color(0.5, 0.33, 0.2))
	k.vis(wood, Vector3(9.33, 0.93, -4.2), Vector3(0.72, 0.06, 4.1), Color(0.5, 0.33, 0.2))
	k.vis(Mats.flat, Vector3(7.0, 2.15, -7.5), Vector3(4.4, 0.8, 0.36), unit)
	_skin(k, Vector3(4.8, 0, -7.66), Vector3(9.6, 0, -7.66), 0.95, 1.75, Mats.flat, Color(0.35, 0.6, 0.62))
	for j in 7:
		k.deco(Mats.metal, Vector3(5.0 + j * 0.63, 0.6, -7.0), Vector3(0.03, 0.2, 0.04), Color(0.6, 0.6, 0.6))
		k.deco(Mats.flat, Vector3(5.12 + j * 0.63, 0.45, -7.018), Vector3(0.02, 0.8, 0.01), Color(0.3, 0.3, 0.3))
		k.deco(Mats.flat, Vector3(5.12 + j * 0.63, 2.15, -7.318), Vector3(0.02, 0.75, 0.01), Color(0.3, 0.3, 0.3))
	k.box(Mats.metal, Vector3(5.2, 0.98, -5.75), Vector3(0.8, 1.96, 0.8), Color(0.82, 0.83, 0.85))
	for p: Vector3 in [Vector3(5.62, 1.3, -5.9), Vector3(5.62, 1.45, -5.6), Vector3(5.62, 1.15, -5.65)]:
		k.deco(Mats.flat, p, Vector3(0.02, 0.12, 0.1), Color.from_hsv(k.rng.randf(), 0.7, 0.8))
	k.vis(Mats.metal, Vector3(7.0, 0.97, -7.3), Vector3(0.7, 0.03, 0.55), Color(0.03, 0.03, 0.03))
	k.vis(Mats.glow, Vector3(7.0, 0.5, -7.01), Vector3(0.5, 0.35, 0.02), Color(1, 0.45, 0.1) * 0.5)
	k.vis(Mats.metal, Vector3(7.0, 1.62, -7.45), Vector3(0.7, 0.14, 0.5), Color(0.6, 0.6, 0.62))
	k.vis(Mats.metal, Vector3(9.35, 0.965, -3.6), Vector3(0.45, 0.02, 0.6), Color(0.6, 0.62, 0.65))
	k.box(Mats.flat, Vector3(7.2, 0.45, -3.9), Vector3(2.0, 0.9, 1.0), Color(0.2, 0.3, 0.4))
	k.vis(wood, Vector3(7.2, 0.93, -3.9), Vector3(2.2, 0.06, 1.2), Color(0.5, 0.33, 0.2))
	_bottles(k, Vector3(6.4, 0.96, -4.2), Vector3(8.1, 0.96, -4.2), 0.14)
	_bottles(k, Vector3(9.3, 0.96, -5.9), Vector3(9.3, 0.96, -4.2), 0.15)
	for j in 14:
		k.lathe(Mats.flat, Vector3(6.4 + (j % 7) * 0.26, 0.96, -3.9 + (j / 7) * 0.22), [Vector2(0.035, 0), Vector2(0.048, 0.12)], Color(0.75, 0.05, 0.05), 6, k.d)
	k.deco(Mats.flat, Vector3(5.6, 0.98, -7.3), Vector3(0.45, 0.05, 0.45), Color(0.65, 0.5, 0.3))   # pizza box
	k.text("FRIDGE = DAVE'S.\nTOUCH IT AND DIE.", Vector3(5.62, 1.6, -5.75), 0.09, Color(0.1, 0.1, 0.1), 1.0, 14, PI * 0.5)
	# Living room: sofas, telly, coffee table wreck, bookcase, fireplace, rug, lamp.
	k.floor(Mats.flat, -9.0, -6.6, -4.6, -1.4, 0.03, Color(0.4, 0.12, 0.14))
	k.floor(Mats.flat, -8.7, -6.3, -4.9, -1.7, 0.034, Color(0.6, 0.5, 0.32))
	k.floor(Mats.flat, -8.3, -5.9, -5.3, -2.1, 0.038, Color(0.2, 0.15, 0.3))
	_sofa(k, Vector3(-6.8, 0, -7.1), 0, 3.0, Color(0.16, 0.27, 0.42))
	_sofa(k, Vector3(-9.1, 0, -3.8), PI * 0.5, 2.6, Color(0.5, 0.32, 0.12))
	k.box(wood, Vector3(-6.7, 0.21, -4.4), Vector3(1.6, 0.42, 0.8), Color(0.5, 0.3, 0.18))
	for j in 8:
		k.lathe(Mats.metal, Vector3(-7.3 + j * 0.17, 0.42, -4.4 + sin(j * 3.0) * 0.28), [Vector2(0.033, 0), Vector2(0.033, 0.12), Vector2(0, 0.12)], NEON[j % 5] * 0.5, 7, k.d)
	k.box(wood, Vector3(-6.4, 0.9, 7.4), Vector3(2.2, 1.8, 0.36), Color(0.45, 0.28, 0.17))
	for lv in 4:
		for j in 16:
			k.deco(Mats.flat, Vector3(-7.4 + j * 0.13, 0.3 + lv * 0.44, 7.2), Vector3(0.09, k.rng.randf_range(0.22, 0.34), 0.1), Color.from_hsv(k.rng.randf(), 0.5, 0.45))
	k.box(Mats.flat, Vector3(-9.4, 0.3, 1.0), Vector3(0.5, 0.6, 2.0), Color(0.08, 0.08, 0.09))
	k.vis(Mats.flat, Vector3(-9.5, 1.45, 1.0), Vector3(0.1, 1.1, 1.9), Color(0.02, 0.02, 0.02))
	k.vis(Landmarks.led, Vector3(-9.44, 1.45, 1.0), Vector3(0.02, 1.0, 1.8), Color.WHITE, Vector2(0.6, -1))
	k.lathe(Mats.metal, Vector3(-9.3, 0, -6.9), [Vector2(0.17, 0), Vector2(0.02, 0.05), Vector2(0.02, 1.5)], Color(0.6, 0.5, 0.3), 8, k.d)
	k.lathe(Mats.glow, Vector3(-9.3, 1.45, -6.9), [Vector2(0.24, 0), Vector2(0.15, 0.32)], Color(1, 0.65, 0.35), 10)
	_picture(k, Vector3(-6.8, 2.1, -7.66), 0, 1.6, 0.9)
	_picture(k, Vector3(-9.66, 2.2, -3.8), PI * 0.5, 1.0, 0.8)
	# Dave's DJ corner: decks on an ironing board, speakers, a banner.
	k.box(Mats.metal, Vector3(0, 0.92, -7.0), Vector3(2.2, 0.06, 0.5), Color(0.6, 0.65, 0.75))
	k.beam(Mats.metal, Vector3(-0.7, 0, -7.0), Vector3(0.7, 0.9, -7.0), 0.04, 0.04, Color(0.7, 0.7, 0.7))
	k.beam(Mats.metal, Vector3(0.7, 0, -7.0), Vector3(-0.7, 0.9, -7.0), 0.04, 0.04, Color(0.7, 0.7, 0.7))
	for x: float in [-0.5, 0.5]:
		k.vis(Mats.metal, Vector3(x, 0.99, -7.0), Vector3(0.45, 0.08, 0.42), Color(0.06, 0.06, 0.06))
		k.lathe(Mats.metal, Vector3(x, 1.03, -7.0), [Vector2(0.17, 0), Vector2(0.17, 0.02), Vector2(0, 0.02)], Color(0.3, 0.3, 0.32), 14, k.d)
	for x: float in [-1.9, 1.9]:
		k.box(Mats.flat, Vector3(x, 0.8, -7.2), Vector3(0.7, 1.6, 0.6), Color(0.03, 0.03, 0.03))
		for y: float in [0.45, 1.15]:
			Landmarks._disc(k, Mats.metal, Vector3(x, y, -6.89), 0.26, Color(0.14, 0.14, 0.15), 14)
			Landmarks._disc(k, Mats.metal, Vector3(x, y, -6.87), 0.09, Color(0.35, 0.35, 0.36), 10)
	k.vis(Mats.flat, Vector3(0, 2.4, -7.62), Vector3(4.6, 0.8, 0.04), Color(0.85, 0.82, 0.7))
	k.text("HAPPY 40TH DAVE", Vector3(0, 2.45, -7.58), 0.48, Color(0.8, 0.08, 0.15), 1.1, 50)
	k.text("(41)", Vector3(1.95, 2.18, -7.58), 0.16, Color(0.1, 0.1, 0.1), 1.0, 25)
	# Beer pong, keg, stairs, doors.
	k.box(wood, Vector3(7.9, 0.74, 2.3), Vector3(1.1, 0.06, 2.6), Color(0.15, 0.35, 0.2))
	for x: float in [7.45, 8.35]:
		for z: float in [1.15, 3.45]:
			k.beam(Mats.metal, Vector3(x, 0, z), Vector3(x, 0.72, z), 0.05, 0.05, Color(0.5, 0.5, 0.5), false, k.d)
	k.shape(Vector3(7.9, 0.37, 2.3), Vector3(1.0, 0.74, 2.5))
	for q: float in [-1.0, 1.0]:
		var c := 0
		for r in 4:
			for j in 4 - r:
				k.lathe(Mats.flat, Vector3(7.9 + (j - (3 - r) * 0.5) * 0.1, 0.77, 2.3 + q * (1.15 - r * 0.09)), [Vector2(0.034, 0), Vector2(0.046, 0.12)], Color(0.8, 0.05, 0.05), 6, k.d)
				c += 1
	k.lathe(Mats.metal, Vector3(5.6, 0, 6.8), [Vector2(0.22, 0), Vector2(0.24, 0.1), Vector2(0.24, 0.5), Vector2(0.2, 0.6), Vector2(0, 0.6)], Color(0.7, 0.72, 0.74), 12)
	k.pillar(Vector3(5.6, 0, 6.8), 0.24, 0.6)
	for j in 11:   # stairs along the right wall
		k.box(wood, Vector3(9.05, 0.14 + j * 0.27, 7.2 - j * 0.0 - 0.1 - j * 0.24), Vector3(1.1, 0.28, 0.3), Color(0.7, 0.6, 0.5)) if j < 6 else k.vis(wood, Vector3(9.05, 0.14 + j * 0.27, 7.1 - j * 0.24), Vector3(1.1, 0.28, 0.3), Color(0.7, 0.6, 0.5))
	k.box(wood, Vector3(8.47, 0.75, 6.2), Vector3(0.08, 1.5, 2.2), Color(0.85, 0.83, 0.78))
	k.deco(Mats.flat, Vector3(9.05, 1.5, 5.8), Vector3(1.1, 0.12, 0.03), Color(0.9, 0.8, 0.1))
	k.text("DAVE'S MUM IS ASLEEP", Vector3(9.05, 2.25, 5.5), 0.13, Color(1, 0.9, 0.5), 1.4, 20)
	_door(k, Vector3(3.4, 0, -7.67), 0, Color(0.85, 0.84, 0.8), "BOG")
	_door(k, Vector3(-9.67, 0, 4.4), PI * 0.5, Color(0.85, 0.84, 0.8), "GARAGE")
	_door(k, Vector3(-3.4, 0, -7.67), 0, Color(0.85, 0.84, 0.8), "GARDEN")
	_plant(k, Vector3(-9.2, 0, 6.8), 1.5)
	_plant(k, Vector3(4.0, 0, 7.2), 1.2)
	# Fairy lights, streamers, balloons on the ceiling, a small mirror ball.
	for j in 60:
		var a := float(j) / 60.0 * 4.0
		var side := int(a)
		var u := (a - side) * 2.0 - 1.0
		var p: Vector3 = [Vector3(u * 9.6, 0, -7.6), Vector3(9.6, 0, u * 7.6), Vector3(-u * 9.6, 0, 7.6), Vector3(-9.6, 0, -u * 7.6)][side]
		k.deco(Landmarks.led, p + Vector3(0, 3.05 - 0.2 * absf(sin(j * 1.05)), 0), Vector3(0.07, 0.1, 0.07), NEON[j % 5], Vector2(j * 0.2, 0.7))
	for j in 5:
		_bunting(k, Vector3(-9.5, 3.25, -6 + j * 3.0), Vector3(9.5, 3.25, -5 + j * 2.6))
	for j in 26:
		_balloon(k, Vector3(k.rng.randf_range(-8.5, 8.5), 3.16, k.rng.randf_range(-7, 7)), NEON[j % 5].lerp(Color(0.6, 0.6, 0.6), 0.2), k.rng.randf_range(0.3, 0.9))
	for j in 24:
		k.deco(Mats.flat, Vector3(k.rng.randf_range(-9, 9), 0.03, k.rng.randf_range(-7, 7)), Vector3(0.12, 0.01, 0.03), NEON[j % 5], Vector2.ZERO, k.rng.randf() * TAU)
	_disco_ball(k, Vector3(0, 2.85, -2.4), 0.22)
	var rig := ClubLights.new()
	rig.count = 4
	rig.spread = 1.6
	rig.reach = 9.0
	rig.shaft = 0.12
	rig.position = Vector3(0, s.y - 0.25, -2.4)
	k.root.add_child(rig)
	k.omni(Vector3(7, 2.8, -4.6), Color(1, 0.88, 0.7), 1.8, 6.5, 50)
	k.omni(Vector3(-7, 2.4, -4), Color(1, 0.45, 0.6), 1.7, 8, 50)
	k.omni(Vector3(0, 2.7, 5), Color(1, 0.72, 0.45), 1.7, 8, 50)
	k.omni(Vector3(7.5, 2.5, 3), Color(0.5, 0.6, 1.0), 1.5, 7, 50)
	_speaker(k, Vector3(0, 2, -5), "party", 0.0, 40.0)
	_party_outside(k, s)


static func _bunting(k: Landmarks.Kit, a: Vector3, e: Vector3) -> void:
	var n := int(a.distance_to(e) / 0.42)
	var prev := a
	for i in range(1, n + 1):
		var u := float(i) / n
		var p := a.lerp(e, u) - Vector3(0, 4.0 * u * (1.0 - u) * 0.4, 0)
		k.beam(Mats.flat, prev, p, 0.012, 0.012, Color(0.8, 0.8, 0.8), false, k.d)
		var c := NEON[i % 5].lerp(Color(0.5, 0.5, 0.5), 0.25)
		var tip := (prev + p) * 0.5 - Vector3(0, 0.26, 0)
		for g in 2:
			var q := [prev, p] if g == 0 else [p, prev]
			k.quad(Mats.flat, tip, q[0], q[1], tip, c, false, k.d)
		prev = p


static func _party_outside(k: Landmarks.Kit, s: Vector3) -> void:
	var hx := s.x * 0.5
	var hz := s.z * 0.5
	var y0 := s.y
	var up := 2.8
	var white := Color(0.9, 0.9, 0.86)
	var lit := Color(1, 0.72, 0.4) * 0.7
	# Upper floor in render, main roof, front gable over the living room, chimney.
	k.box(Mats.m("render"), Vector3(0, y0 + up * 0.5 + 0.1, 0), Vector3(s.x, up + 0.2, s.z), Color(0.95, 0.88, 0.74))
	k.vis(Mats.m("brick_red"), Vector3(0, y0 + 0.17, 0), Vector3(s.x + 0.12, 0.3, s.z + 0.12), Color(0.8, 0.75, 0.7))
	k.gable(Mats.m("roof_tile"), Mats.m("render"), Vector3(0, y0 + up + 0.2, 0), 0, s.x, s.z, 4.6, 0.55, Color.WHITE, Color(0.95, 0.88, 0.74))
	k.box(Mats.m("render"), Vector3(-5.6, y0 + up * 0.5 + 0.1, hz + 0.45), Vector3(6.4, up + 0.2, 0.9), Color(0.95, 0.88, 0.74))
	k.gable(Mats.m("roof_tile"), Mats.m("render"), Vector3(-5.6, y0 + up + 0.2, hz - 2.6), PI * 0.5, 7.0, 6.4, 3.0, 0.4, Color.WHITE, Color(0.95, 0.88, 0.74))
	k.box(Mats.m("brick_red"), Vector3(6.5, y0 + up + 4.0, -1.0), Vector3(1.1, 4.4, 0.8))
	for g: float in [-0.25, 0.25]:
		k.cyl(Mats.flat, Vector3(6.5 + g, y0 + up + 6.2, -1.0), 0.14, 0.12, 0.5, Color(0.5, 0.25, 0.15), 8)
	k.beam(Mats.metal, Vector3(7.2, y0 + up + 4.5, -1), Vector3(7.2, y0 + up + 7.4, -1), 0.04, 0.04, Color(0.6, 0.6, 0.6))
	for j in 5:
		k.beam(Mats.metal, Vector3(6.7, y0 + up + 7.2 - j * 0.03, -1.6 + j * 0.28), Vector3(7.7, y0 + up + 7.2 - j * 0.03, -1.6 + j * 0.28), 0.02, 0.02, Color(0.6, 0.6, 0.6), false, k.d)
	# Bay window under the front gable.
	k.at(Vector3(-5.6, 0, hz))
	k.box(Mats.m("brick_red"), Vector3(0, 0.45, 0.5), Vector3(4.2, 0.9, 1.0))
	k.box(Mats.flat, Vector3(0, 2.9, 0.5), Vector3(4.3, 0.9, 1.05), white * 0.9)
	k.box(Mats.flat, Vector3(0, 1.7, 0.45), Vector3(4.0, 1.6, 0.9), Color(0.1, 0.08, 0.07))
	k.window(Vector3(0, 1.68, 0.9), 3.9, 1.5, NEON[4].lerp(Color(1, 0.6, 0.4), 0.5) * 0.7, white, 4, 1)
	k.window(Vector3(0, y0 + 1.6, 0.9), 2.4, 1.3, lit, white, 2, 1)
	for j in 6:   # dancers' shadows in the window
		var x := -1.6 + j * 0.62
		k.deco(Mats.flat, Vector3(x, 1.35 + 0.08 * sin(j * 3.0), 0.94), Vector3(0.26, 0.75, 0.01), Color(0.05, 0.02, 0.05))
		k.lathe(Mats.flat, Vector3(x, 1.85 + 0.08 * sin(j * 3.0), 0.94), [Vector2(0.1, -0.1), Vector2(0.1, 0.1)], Color(0.05, 0.02, 0.05), 6, k.d)
	k.at(Vector3(0, 0, hz))
	k.window(Vector3(6.4, 1.7, 0), 3.0, 1.5, Color(1, 0.8, 0.5) * 0.7, white, 2, 1)
	k.window(Vector3(6.4, y0 + 1.6, 0), 2.2, 1.3, Color(0, 0, 0, 0), white, 1, 1)
	k.window(Vector3(1.0, y0 + 1.6, 0), 1.5, 1.3, Color(0.3, 0.5, 1.0) * 0.5, white, 1, 1)
	# Porch with posts, a welcome banner and balloons.
	k.gable(Mats.m("roof_tile"), Mats.m("render"), Vector3(0, 3.05, 1.0), PI * 0.5, 2.2, 4.4, 1.0, 0.25, Color.WHITE, Color(0.95, 0.88, 0.74))
	k.box(Mats.flat, Vector3(0, 3.0, 1.0), Vector3(4.4, 0.16, 2.2), white)
	for q: float in [-1.0, 1.0]:
		k.box(Mats.m("brick_red"), Vector3(q * 2.05, 0.3, 1.9), Vector3(0.45, 1.2, 0.45))
		k.box(Mats.flat, Vector3(q * 2.05, 1.95, 1.9), Vector3(0.18, 2.1, 0.18), white)
		k.box(Mats.m("wood"), Vector3(q * 1.76, 1.25, 0.6) if q > 0 else Vector3(-1.76, 1.25, 0.6), Vector3(0.07, 2.4, 0.95), Color(0.1, 0.3, 0.55))
		for j in 5:
			_balloon(k, Vector3(q * 2.35 + sin(j * 4.0) * 0.28, 2.3 + (j % 4) * 0.24, 2.05 + cos(j * 3.0) * 0.25), NEON[(j + (1 if q > 0 else 0)) % 5], 0.8)
	k.vis(Mats.flat, Vector3(0, 2.72, 2.1), Vector3(3.8, 0.5, 0.04), Color(0.9, 0.86, 0.7))
	k.text("DAVE'S 40TH - ALL WELCOME", Vector3(0, 2.72, 2.13), 0.3, Color(0.75, 0.05, 0.15), 1.4, 100)
	k.text("(except Kevin)", Vector3(1.2, 2.53, 2.13), 0.1, Color(0.1, 0.1, 0.1), 1.0, 25)
	k.vis(Mats.glow_hot, Vector3(0, 2.88, 1.0), Vector3(0.4, 0.06, 0.4), Color(1, 0.8, 0.5))
	k.omni(Vector3(0, 2.5, 1.4), Color(1, 0.76, 0.46), 2.4, 9, 110)
	k.omni(Vector3(-5.6, 2.2, 2.6), NEON[4], 1.8, 8, 90)
	k.at()
	for q: float in [-1.0, 1.0]:
		k.at(Vector3.ZERO, q * PI * 0.5)
		for x: float in [-4.5, 0.5, 5.0]:
			k.window(Vector3(x, y0 + 1.6, hx), 1.5, 1.3, lit if (x > 2.0) == (q > 0) else Color(0, 0, 0, 0), white, 1, 1)
		k.window(Vector3(3.0 * q, 1.8, hx), 1.5, 1.3, lit, white, 1, 1)
		k.at()
	k.at(Vector3.ZERO, PI)
	for x: float in [-6.5, 0.0, 6.5]:
		k.window(Vector3(x, y0 + 1.6, hz), 1.8, 1.3, lit if x > 1.0 else Color(0, 0, 0, 0), white, 1, 1)
	k.at()
	for j in 40:   # fairy lights on the eaves
		k.vis(Landmarks.led, Vector3(-9.9 + j * 0.51, y0 + up - 0.12 - 0.12 * absf(sin(j * 0.8)), hz + (1.4 if j < 14 else 0.6)), Vector3(0.09, 0.12, 0.09), NEON[j % 5], Vector2(j * 0.2, 0.6))
	# Garden: everything stands on the terrain.
	var g := func(x: float, z: float) -> Vector3:
		var w := k.xf * Vector3(x, 0, z)
		return Vector3(x, CityLayout.height(w.x, w.z) - k.xf.origin.y, z)
	var hedge := Mats.m("hedge")
	for q: Array in [[Vector2(-15.4, -14.4), Vector2(-15.4, 12.0)], [Vector2(15.4, -14.4), Vector2(15.4, 12.0)], [Vector2(-15.4, -14.4), Vector2(15.4, -14.4)], [Vector2(-15.4, 12.0), Vector2(-2.6, 12.0)], [Vector2(6.8, 12.0), Vector2(15.4, 12.0)]]:
		var a: Vector2 = q[0]
		var e: Vector2 = q[1]
		var n := int(a.distance_to(e) / 2.5)
		for j in n:
			var p: Vector3 = g.call(lerpf(a.x, e.x, float(j) / n), lerpf(a.y, e.y, float(j) / n))
			var r: Vector3 = g.call(lerpf(a.x, e.x, float(j + 1) / n), lerpf(a.y, e.y, float(j + 1) / n))
			var lift := Vector3(0, 0.4, 0)
			k.beam(hedge, p + lift, r + lift, 0.8, 1.7 + 0.12 * sin(j * 2.3), Color.WHITE, true)
	for j in 5:   # path to the gate, a drive on the right
		var a: Vector3 = g.call(0, 10.1 + j * 0.62)
		var e: Vector3 = g.call(0, 10.1 + (j + 1) * 0.62)
		var o := Vector3(0, 0.05, 0)
		k.quad(Mats.m("paving"), Vector3(-1.4, e.y, e.z) + o, Vector3(-1.4, a.y, a.z) + o, Vector3(1.4, a.y, a.z) + o, Vector3(1.4, e.y, e.z) + o)
	for p: Array in [[-3.4, 11.0, 0], [-4.3, 11.2, 1]]:
		var b: Vector3 = g.call(p[0], p[1])
		k.box(Mats.flat, b + Vector3(0, 0.52, 0), Vector3(0.58, 1.0, 0.7), [Color(0.05, 0.05, 0.06), Color(0.05, 0.2, 0.08)][p[2]])
		k.vis(Mats.flat, b + Vector3(0, 1.06, 0.03), Vector3(0.64, 0.09, 0.8), [Color(0.07, 0.07, 0.08), Color(0.06, 0.25, 0.1)][p[2]])
	var gn: Vector3 = g.call(-7.8, 10.6)   # the gnome has seen everything
	k.lathe(Mats.flat, gn, [Vector2(0.16, 0), Vector2(0.17, 0.25), Vector2(0.1, 0.4)], Color(0.1, 0.2, 0.55), 9, k.d)
	k.ball(Mats.flat, gn + Vector3(0, 0.46, 0), 0.1, Color(0.75, 0.55, 0.42), 8, k.d)
	k.lathe(Mats.flat, gn + Vector3(0, 0.5, 0), [Vector2(0.12, 0), Vector2(0, 0.36)], Color(0.7, 0.05, 0.05), 9, k.d)
	# Back garden: bouncy castle, a barbecue, a shed.
	var bc: Vector3 = g.call(-5.0, -11.3)
	k.at(bc)
	k.box(Mats.flat, Vector3(0, 0.25, 0), Vector3(5.0, 0.7, 4.6), Color(0.75, 0.6, 0.08))
	for x: float in [-2.2, 2.2]:
		for z: float in [-2.0, 2.0]:
			k.cyl(Mats.flat, Vector3(x, 0.4, z), 0.42, 0.38, 2.4, Color(0.7, 0.08, 0.1), 10)
			k.lathe(Mats.flat, Vector3(x, 2.8, z), [Vector2(0.55, 0), Vector2(0, 0.9)], Color(0.1, 0.25, 0.7), 10)
			k.pillar(Vector3(x, 0.4, z), 0.4, 2.4)
	for q: Array in [[Vector3(-2.3, 1.2, 0), Vector3(0.35, 1.3, 4.0)], [Vector3(2.3, 1.2, 0), Vector3(0.35, 1.3, 4.0)], [Vector3(0, 1.4, -2.1), Vector3(4.4, 1.7, 0.35)]]:
		k.box(Mats.flat, q[0], q[1], Color(0.12, 0.4, 0.75))
	k.omni(Vector3(0, 3.2, 1.0), Color(1, 0.7, 0.5), 1.8, 8, 80)
	k.at()
	var sh: Vector3 = g.call(9.5, -11.8)
	k.at(sh)
	k.box(Mats.m("wood"), Vector3(0, 0.9, 0), Vector3(3.2, 2.6, 2.4), Color(0.45, 0.35, 0.25))
	k.gable(Mats.m("roof_flat"), Mats.m("wood"), Vector3(0, 2.2, 0), 0, 3.2, 2.4, 0.8, 0.2, Color.WHITE, Color(0.45, 0.35, 0.25))
	k.at()
	var bb: Vector3 = g.call(3.0, -10.4)
	k.lathe(Mats.metal, bb, [Vector2(0.3, 0), Vector2(0.05, 0.05), Vector2(0.05, 0.6), Vector2(0.38, 0.8), Vector2(0.4, 0.95), Vector2(0, 0.93)], Color(0.05, 0.05, 0.05), 12)
	k.vis(Mats.glow, bb + Vector3(0, 0.95, 0), Vector3(0.45, 0.02, 0.45), Color(1, 0.3, 0.05))
	k.pillar(bb, 0.35, 0.95)
