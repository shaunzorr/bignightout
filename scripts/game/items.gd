class_name Items
extends RefCounted
## Item table. An item is [type, data].

const INFO := {
	"house_key": {"name": "House key", "icon": "KEY", "col": Color(1, 0.85, 0.3)},
	"car_key": {"name": "Car key", "icon": "CAR", "col": Color(0.5, 0.85, 1)},
	"kebab": {"name": "Kebab", "icon": "KEB", "col": Color(1, 0.6, 0.3), "use": true},
	"water": {"name": "Water", "icon": "H2O", "col": Color(0.4, 0.7, 1), "use": true},
	"beer": {"name": "Beer", "icon": "BEER", "col": Color(1, 0.75, 0.2), "use": true},
	"bottle": {"name": "Empty bottle", "icon": "BTL", "col": Color(0.4, 0.9, 0.5)},
	"phone": {"name": "Phone", "icon": "PHN", "col": Color(0.85, 0.85, 0.95)},
	"ticket": {"name": "Day ticket", "icon": "TKT", "col": Color(1, 0.6, 0.1)},
	"coffee": {"name": "Coffee", "icon": "COF", "col": Color(0.75, 0.5, 0.35), "use": true},
	"cash": {"name": "Cash", "icon": "GBP", "col": Color(0.4, 1, 0.5)},
}
const MAX := 6


static func title(it: Array) -> String:
	var n: String = INFO[it[0]].name
	if it[0] == "cash":
		return "£%.2f" % float(it[1])
	return n


static func mesh(t: String) -> Node3D:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var col: Color = INFO[t].col
	var m: Mesh
	match t:
		"bottle", "beer", "water", "coffee":
			var c := CylinderMesh.new()
			c.top_radius = 0.03; c.bottom_radius = 0.045; c.height = 0.28; c.radial_segments = 10
			m = c
		"kebab":
			var c := CapsuleMesh.new()
			c.radius = 0.06; c.height = 0.3
			m = c
		_:
			var b := BoxMesh.new()
			b.size = Vector3(0.2, 0.05, 0.12)
			m = b
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.emission_enabled = true
	mat.emission = col
	mat.emission_energy_multiplier = 0.9
	mi.mesh = m
	mi.material_override = mat
	mi.position.y = 0.2
	mi.scale = Vector3.ONE * 1.3
	mi.visibility_range_end = 70.0
	root.add_child(mi)
	return root
