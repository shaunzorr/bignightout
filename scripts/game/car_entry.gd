class_name CarEntry
extends RefCounted
## One car in the world. mode: parked, traffic, player, loose, police.

var id := 0
var node: Car
var style := "hatch"
var color := Color.RED
var mode := "parked"
var seats: Array = [0, 0, 0, 0]
var locked := true
var flat := false
var pushers := 0.0
# Traffic.
var a := Vector2i.ZERO
var b := Vector2i.ZERO
var c := Vector2i.ZERO
var pts := PackedVector3Array()
var s := 0.0
var stop_at := 0.0
var total := 0.0
var v := 0.0
var clear := 99.0
var block := 0.0
var brake := false
# Replication.
var to_pos := Vector3.ZERO
var to_yaw := 0.0
var yaw := 0.0
var last: Array = []
# Police.
var target := 0
var path: Array[Vector2i] = []
var stuck := 0.0
var reverse := 0.0
var cops_out := false
var idle := 0.0
var cool := 0.0


func free_seat(driver_ok: bool) -> int:
	for k in range(0 if driver_ok else 1, seats.size()):
		if seats[k] == 0:
			return k
	return -1


func velocity() -> Vector3:
	return node.velocity()
