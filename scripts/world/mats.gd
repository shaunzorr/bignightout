class_name Mats
extends RefCounted
## Shared materials for the world. Built once.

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


static func setup() -> void:
	if facade != null:
		return
	facade = _sh("facade"); road = _sh("road"); grass = _sh("grass"); water = _sh("water"); pool = _sh("pool"); dance = _sh("dancefloor")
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


static func _sh(n: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load("res://shaders/%s.gdshader" % n)
	return m


static func _std(rough: float, metallic: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = rough
	m.metallic = metallic
	return m


static func glow_mat(energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(energy, energy, energy)
	return m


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
