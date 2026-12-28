class_name ClubLights
extends Node3D
## Moving coloured spots.

var count := 6
var _spots: Array[SpotLight3D] = []
var _t := 0.0


func _ready() -> void:
	for k in count:
		var s := SpotLight3D.new()
		s.position = Vector3((k - (count - 1) * 0.5) * 2.6, 0, sin(k * 2.0) * 2.0)
		s.spot_range = 14.0
		s.spot_angle = 24.0
		s.light_energy = 9.0
		s.light_color = CityBuilder.NEON[k % 5]
		s.light_volumetric_fog_energy = 4.0
		s.distance_fade_enabled = true
		s.distance_fade_begin = 60.0
		add_child(s)
		_spots.append(s)


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_squared_to(global_position) > 6400.0:
		return
	_t += delta
	for k in _spots.size():
		_spots[k].rotation = Vector3(-PI * 0.5 + sin(_t * 1.3 + k * 1.7) * 0.6, cos(_t * 0.9 + k) * 1.2, 0)
		_spots[k].light_energy = 9.0 * (0.4 + 0.6 * exp(-2.5 * fmod(_t * 2.1 + k * 0.5, 1.0)))
