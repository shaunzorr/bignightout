class_name Mats
extends RefCounted
## Shared materials for the world. Built once. Textures come from tools/make_textures.py.
## Mats.m(name) gives every textured material. Vertex colour = tint (linear multiply).

const T := "res://textures/"
## Same order and data as tools/world/facades.json, plus what the shader needs:
## win = glass area in the bay (metres), kind 0 home, 1 office, 2 mirror office, 3 no windows; door = texture layer of the bay with a front door.
const FACADES: Array[Dictionary] = [
	{"name": "georgian", "bay": 2.8, "floor": 3.3, "roof": "slate", "tags": ["oldtown", "midtown", "downtown"], "win": [0.86, 0.76, 1.94, 2.66], "kind": 0, "door": 16},
	{"name": "victorian_red", "bay": 2.7, "floor": 3.1, "roof": "slate", "tags": ["midtown", "oldtown", "eastbank"], "win": [0.78, 0.72, 1.92, 2.34], "kind": 0, "door": 17},
	{"name": "victorian_yellow", "bay": 2.7, "floor": 3.1, "roof": "slate", "tags": ["midtown", "oldtown"], "win": [0.78, 0.72, 1.92, 2.34], "kind": 0, "door": 18},
	{"name": "council", "bay": 3.2, "floor": 2.9, "roof": "flat", "tags": ["estate"], "win": [0.47, 1.05, 2.73, 2.31], "kind": 0, "door": 19},
	{"name": "deco_hotel", "bay": 3.4, "floor": 3.3, "roof": "flat", "tags": ["seafront"], "win": [0.5, 0.92, 2.9, 2.42], "kind": 0, "door": -1},
	{"name": "stucco_terrace", "bay": 2.8, "floor": 3.3, "roof": "slate", "tags": ["seafront", "midtown"], "win": [0.85, 0.37, 1.95, 2.43], "kind": 0, "door": 20},
	{"name": "glass_curtain", "bay": 3.0, "floor": 3.6, "roof": "flat", "tags": ["downtown"], "win": [0.03, 0.78, 2.97, 3.57], "kind": 1, "door": -1},
	{"name": "brutalist", "bay": 3.4, "floor": 3.4, "roof": "flat", "tags": ["downtown", "estate"], "win": [0.55, 1.05, 2.85, 2.55], "kind": 0, "door": -1},
	{"name": "mirror_office", "bay": 3.0, "floor": 3.6, "roof": "flat", "tags": ["downtown"], "win": [0.02, 0.97, 2.98, 3.58], "kind": 2, "door": -1},
	{"name": "warehouse_loft", "bay": 3.6, "floor": 3.8, "roof": "flat", "tags": ["eastbank", "docks"], "win": [0.68, 0.77, 2.92, 3.1], "kind": 0, "door": -1},
	{"name": "stone_bank", "bay": 3.2, "floor": 3.8, "roof": "flat", "tags": ["downtown", "oldtown"], "win": [1.01, 0.91, 2.19, 2.89], "kind": 1, "door": -1},
	{"name": "tiled_office", "bay": 3.0, "floor": 3.4, "roof": "flat", "tags": ["downtown", "eastbank"], "win": [0.03, 1.12, 2.97, 2.66], "kind": 1, "door": -1},
	{"name": "suburb_brick", "bay": 3.3, "floor": 2.8, "roof": "tile", "tags": ["suburb"], "win": [0.61, 0.91, 2.69, 2.09], "kind": 0, "door": 21},
	{"name": "suburb_render", "bay": 3.3, "floor": 2.8, "roof": "tile", "tags": ["suburb"], "win": [0.61, 0.91, 2.69, 2.09], "kind": 0, "door": 22},
	{"name": "blank_brick", "bay": 3.0, "floor": 3.0, "roof": "flat", "tags": ["party walls: no windows"], "win": [0.0, 0.0, 3.0, 3.0], "kind": 3, "door": -1},
	{"name": "tudor", "bay": 2.8, "floor": 2.8, "roof": "tile", "tags": ["oldtown"], "win": [0.69, 1.01, 2.11, 2.4], "kind": 0, "door": 23},
]
## World-XZ mapped: [metres per tile, second layer, bump, puddles]
const GROUND := {
	"asphalt": [3.0, 0.8, 1.0, 1.0], "paving": [3.0, 0.0, 1.0, 0.7], "setts": [2.4, 0.0, 1.0, 0.6], "concrete": [3.0, 0.8, 1.0, 0.8],
	"dirt": [2.5, 0.8, 1.0, 0.7], "sand": [2.5, 0.7, 1.0, 0.0], "gravel": [2.0, 0.6, 1.0, 0.4], "grass": [2.5, 0.7, 0.9, 0.0],
}
## UV in metres: [metres per tile, bump, metal, weather]
const WALLS := {
	"brick_red": [2.7, 1.0, 0.0, 1.0], "brick_yellow": [2.7, 1.0, 0.0, 1.0], "brick_dark": [2.7, 1.0, 0.0, 1.0], "stone": [2.4, 1.0, 0.0, 0.8],
	"render": [3.0, 1.0, 0.0, 1.0], "corrugated": [2.0, 1.0, 0.7, 0.8], "wood": [2.0, 1.0, 0.0, 0.7], "roof_tile": [3.0, 1.0, 0.0, 1.0],
	"roof_slate": [3.0, 1.0, 0.0, 1.0], "roof_flat": [4.0, 1.0, 0.0, 0.8], "concrete_wall": [3.0, 1.0, 0.0, 1.0], "bark": [1.0, 1.0, 0.0, 0.4],
	"hedge": [1.5, 1.0, 0.0, 0.6],
}

static var facade: ShaderMaterial
static var road: ShaderMaterial
static var grass: ShaderMaterial
static var water: ShaderMaterial
static var pool: ShaderMaterial
static var dance: ShaderMaterial
static var flat: StandardMaterial3D
static var metal: StandardMaterial3D
static var glass: StandardMaterial3D
static var glow: StandardMaterial3D
static var glow_hot: StandardMaterial3D
static var signals: Array = []       # [axis][parity][colour]
static var _all: Dictionary = {}     # name -> Material


static func setup() -> void:
	if facade != null:
		return
	var mac := _tex("macro.png")
	for n: String in GROUND:
		var g: Array = GROUND[n]
		_all[n] = _pair("ground", n, mac, {"size": g[0], "blend2": g[1], "bump": g[2], "pools": g[3]})
	(_all["grass"] as ShaderMaterial).set_shader_parameter("lush", 1.0)
	_all["grass_flat"] = _all["grass"]
	_all["zebra"] = _pair("ground", "asphalt", mac, {"size": 3.0, "blend2": 0.8, "zebra": 1.0})
	(_all["zebra"] as ShaderMaterial).render_priority = 1
	for n: String in WALLS:
		var w: Array = WALLS[n]
		_all[n] = _pair("surface", n, mac, {"size": w[0], "bump": w[1], "metal": w[2], "weather": w[3]})
	(_all["hedge"] as ShaderMaterial).set_shader_parameter("back", Vector3(0.05, 0.08, 0.02))
	for n: String in ["leaves", "pine", "palm", "ivy"]:
		var f := _sh("foliage")
		f.set_shader_parameter("tex_a", _tex(n + "_a.webp"))
		f.set_shader_parameter("sway", 0.35 if n == "ivy" else 1.0)
		_all[n] = f
	road = _pair("road", "asphalt", mac, {"worn_a": _tex("asphalt_worn_a.webp"), "worn_n": _tex("asphalt_worn_n.jpg"), "decal_a": _tex("decals_a.webp")})
	var terrain := _sh("terrain")
	for n: String in ["grass", "dirt", "rock", "sand"]:
		terrain.set_shader_parameter(n + "_a", _tex(n + "_a.webp"))
		if n != "dirt":
			terrain.set_shader_parameter(n + "_n", _tex(n + "_n.jpg"))
	terrain.set_shader_parameter("macro", mac)
	grass = _all["grass"]
	water = _sh("water")
	water.set_shader_parameter("wave_n", _tex("water_n.jpg"))
	facade = _sh("facade")
	facade.set_shader_parameter("tex_a", load(T + "facades_a.webp"))
	facade.set_shader_parameter("tex_n", load(T + "facades_n.jpg"))
	facade.set_shader_parameter("rooms", load(T + "rooms.webp"))
	facade.set_shader_parameter("macro", mac)
	var win := PackedVector4Array()
	var info := PackedVector4Array()
	for d in FACADES:
		var w: Array = d.win
		win.append(Vector4(w[0] / d.bay, w[1] / d.floor, w[2] / d.bay, w[3] / d.floor))
		info.append(Vector4(d.bay, d.floor, d.kind, d.door))
	facade.set_shader_parameter("win", win)
	facade.set_shader_parameter("info", info)
	var shop := _sh("shop")
	shop.set_shader_parameter("tex_a", load(T + "shops_a.webp"))
	shop.set_shader_parameter("tex_n", load(T + "shops_n.jpg"))
	pool = _sh("pool"); dance = _sh("dancefloor")
	_all["road"] = road; _all["terrain"] = terrain; _all["water"] = water; _all["facade"] = facade; _all["shop"] = shop
	flat = _std(0.85, 0.0)
	metal = _std(0.35, 0.7)
	glass = _std(0.05, 0.0)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow = glow_mat(1.3)
	glow_hot = glow_mat(3.2)
	for axis in 2:
		var a := []
		for parity in 2:
			var p := []
			for c in 3:
				var m := StandardMaterial3D.new()
				m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				p.append(m)
			a.append(p)
		signals.append(a)


## Material by name, see GROUND and WALLS, and: road, zebra, terrain, grass_flat, facade, shop, leaves, pine, palm, ivy, water.
static func m(name: String) -> Material:
	if facade == null:
		setup()
	var r: Material = _all.get(name)
	if r == null:
		push_error("Mats: no material '%s'" % name)
		return flat
	return r


## name, bay (width in m), floor (height in m), roof ("flat", "slate", "tile"), tags (districts). style = index in FACADES.
static func facade_info(style: int) -> Dictionary:
	return FACADES[clampi(style, 0, FACADES.size() - 1)]


static func _tex(file: String) -> Texture2D:
	return load(T + file)


static func _pair(shader: String, tex: String, mac: Texture2D, params: Dictionary) -> ShaderMaterial:
	var r := _sh(shader)
	r.set_shader_parameter("tex_a", _tex(tex + "_a.webp"))
	r.set_shader_parameter("tex_n", _tex(tex + "_n.jpg"))
	r.set_shader_parameter("macro", mac)
	for k: String in params:
		r.set_shader_parameter(k, params[k])
	return r


static func _sh(n: String) -> ShaderMaterial:
	var r := ShaderMaterial.new()
	r.shader = load("res://shaders/%s.gdshader" % n)
	return r


static func _std(rough: float, metallic: float) -> StandardMaterial3D:
	var r := StandardMaterial3D.new()
	r.vertex_color_use_as_albedo = true
	r.vertex_color_is_srgb = true
	r.roughness = rough
	r.metallic = metallic
	return r


static func glow_mat(energy: float) -> StandardMaterial3D:
	var r := StandardMaterial3D.new()
	r.vertex_color_use_as_albedo = true
	r.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	r.albedo_color = Color(energy, energy, energy)
	return r


## 0 green, 1 amber, 2 red for traffic that moves along the axis (0 = east-west, 1 = north-south).
static func signal_state(axis: int, parity: int, t: float) -> int:
	var c := fmod(t + parity * 12.0 + (12.0 if axis == 1 else 0.0), 24.0)
	return 0 if c < 9.0 else (1 if c < 11.0 else 2)


static func update_signals(t: float) -> void:
	for axis in 2:
		for parity in 2:
			var s := signal_state(axis, parity, t)
			for c in 3:
				var on: bool = c == s
				var col: Color = [Color(0.1, 3.0, 0.6), Color(3.2, 1.6, 0.1), Color(3.5, 0.15, 0.08)][c]
				(signals[axis][parity][c] as StandardMaterial3D).albedo_color = col if on else Color(0.02, 0.02, 0.02)
