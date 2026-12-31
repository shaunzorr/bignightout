class_name ClubLights
extends Node3D
## Moving coloured spots with visible shafts. They stop when the camera is far away.

const NEON: Array[Color] = [Color(1, 0.12, 0.45), Color(0.1, 0.8, 1), Color(1, 0.55, 0.1), Color(0.35, 1, 0.35), Color(0.7, 0.25, 1)]

var count := 6
var spread := 2.6
var reach := 14.0
var shaft := 0.30          # strength of the visible cone, 0 = none
var _spots: Array[SpotLight3D] = []
var _t := 0.0


func _ready() -> void:
	for k in count:
		var s := SpotLight3D.new()
		s.position = Vector3((k - (count - 1) * 0.5) * spread, 0, sin(k * 2.0) * 2.0)
		s.spot_range = reach
		s.spot_angle = 22.0
		s.light_energy = 9.0
		s.light_color = NEON[k % 5]
		s.light_volumetric_fog_energy = 3.0
		s.distance_fade_enabled = true
		s.distance_fade_begin = 60.0
		add_child(s)
		_spots.append(s)
		if shaft > 0.0:
			var c := Landmarks.Kit.new(s, null, "Shaft")
			var col := NEON[k % 5]
			col.a = shaft
			Landmarks._shaft(c, Vector3.ZERO, Vector3.FORWARD, reach * 0.62, 0.07, reach * 0.13, col)
			c.done(0)
			(c.root.get_child(0) as MeshInstance3D).visibility_range_end = 70.0


func _process(delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or cam.global_position.distance_squared_to(global_position) > 4900.0:
		return
	_t += delta
	for k in _spots.size():
		_spots[k].rotation = Vector3(-PI * 0.5 + sin(_t * 1.3 + k * 1.7) * 0.6, cos(_t * 0.9 + k) * 1.2, 0)
		_spots[k].light_energy = 9.0 * (0.4 + 0.6 * exp(-2.5 * fmod(_t * 2.1 + k * 0.5, 1.0)))
