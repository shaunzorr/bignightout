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
var edge := -1                 # on this edge, or on the turn from it to `next`
var fwd := true
var next := -1
var nfwd := true
var node_id := -1              # the junction at the end of the edge
var lane: Roads.Path
var turn: Roads.Path
var on_turn := false
var s := 0.0
var k := 0
var v := 0.0
var hold := 0.0                # until this time the car waits for a signal (or behind one that does)
var clear := 99.0
var block := 0.0
var brake := false
# Replication.
var to_pos := Vector3.ZERO
var to_yaw := 0.0
var yaw := 0.0
var pitch := 0.0
var to_pitch := 0.0
var last: Array = []
# Police.
var target := 0
var pilot := Roads.Pilot.new()
var sees := false
var fails := 0
var moved := false             # it left its parking space: traffic must look out for it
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
