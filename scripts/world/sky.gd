class_name NightSky
extends Node3D
## Environment, moon, street light pool, rain, dawn.

var env: Environment
var sky_mat: ShaderMaterial
var moon: DirectionalLight3D
var lamps: Array[Vector3] = []
var colors: Array[Color] = []
var _pool: Array[SpotLight3D] = []
var _rain: GPUParticles3D
var _scan := 0.0


func setup(l: CityLayout, lamp_list: Array[Vector3], color_list: Array[Color] = []) -> void:
	lamps = lamp_list
	colors = color_list
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/night_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.32, 0.36, 0.55)
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.25
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.0
	env.ssao_enabled = true
	env.ssao_intensity = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.1, 0.075, 0.085)
	env.fog_density = 0.0016
	env.fog_sky_affect = 0.15
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	moon = DirectionalLight3D.new()
	moon.rotation = Vector3(-0.75, -2.45, 0)
	moon.light_color = Color(0.55, 0.66, 1.0)
	moon.light_energy = 0.4
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 90.0
	add_child(moon)
	for k in 20:
		var s := SpotLight3D.new()
		s.rotation.x = -PI * 0.5
		s.spot_range = 11.0
		s.spot_angle = 68.0
		s.spot_attenuation = 0.8
		s.light_energy = 5.0
		s.light_color = Color(1.0, 0.68, 0.36)
		s.visible = false
		add_child(s)
		_pool.append(s)
	var rain := "rain" in l.modifiers
	RenderingServer.global_shader_parameter_set("wet", 1.0 if rain else 0.35)
	if rain:
		_make_rain()


func set_quality(q: int) -> void:   # 0 low, 1 medium, 2 high
	env.ssao_enabled = q >= 1
	env.ssr_enabled = q >= 2
	env.ssr_max_steps = 48
	env.volumetric_fog_enabled = q >= 2
	env.volumetric_fog_density = 0.012
	env.volumetric_fog_albedo = Color(0.8, 0.8, 0.9)
	env.volumetric_fog_length = 70.0
	moon.shadow_enabled = q >= 1
	for k in _pool.size():
		_pool[k].shadow_enabled = q >= 2 and k < 3
	var vp := get_viewport()
	vp.scaling_3d_scale = [0.75, 1.0, 1.0][q]
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][q]


## f: 0 = start of the match, 1 = sunrise.
func set_time(f: float) -> void:
	var d := smoothstep(0.72, 1.0, f)
	sky_mat.set_shader_parameter("dawn", d)
	env.ambient_light_color = Color(0.32, 0.36, 0.55).lerp(Color(0.75, 0.65, 0.65), d)
	env.ambient_light_energy = lerpf(1.0, 1.4, d)
	env.fog_light_color = Color(0.1, 0.075, 0.085).lerp(Color(0.5, 0.36, 0.32), d)
	moon.light_energy = lerpf(0.4, 0.7, d)
	moon.light_color = Color(0.55, 0.66, 1.0).lerp(Color(1.0, 0.72, 0.5), d)
	RenderingServer.global_shader_parameter_set("night", lerpf(1.0, 0.35, d))


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	if _rain:
		_rain.global_position = cam.global_position + Vector3(0, 9, 0) - cam.global_basis.z * 5.0
	_scan -= delta
	if _scan > 0.0:
		return
	_scan = 0.3
	var c := cam.global_position - cam.global_basis.z * 9.0
	var near := []
	for i in lamps.size():
		var p := lamps[i]
		var d := (p.x - c.x) * (p.x - c.x) + (p.z - c.z) * (p.z - c.z)
		if d < 5000.0:
			near.append([d, i])
	near.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for k in _pool.size():
		_pool[k].visible = k < near.size()
		if k < near.size():
			_pool[k].position = lamps[near[k][1]] - Vector3(0, 0.1, 0)
			if not colors.is_empty():
				_pool[k].light_color = colors[near[k][1]]
			_pool[k].light_energy = 5.0 * clampf((5000.0 - float(near[k][0])) / 2000.0, 0.0, 1.0)


func _make_rain() -> void:
	_rain = GPUParticles3D.new()
	_rain.amount = 1800
	_rain.lifetime = 0.9
	_rain.local_coords = false
	_rain.visibility_aabb = AABB(Vector3(-20, -20, -20), Vector3(40, 40, 40))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(16, 1, 16)
	pm.direction = Vector3(0.05, -1, 0)
	pm.spread = 1.0
	pm.initial_velocity_min = 16.0
	pm.initial_velocity_max = 19.0
	_rain.process_material = pm
	var q := BoxMesh.new()
	q.size = Vector3(0.012, 0.5, 0.012)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.65, 0.72, 0.9, 0.4)
	q.material = m
	_rain.draw_pass_1 = q
	add_child(_rain)
