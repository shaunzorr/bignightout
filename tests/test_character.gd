extends SceneTree
## godot --headless --path . -s tests/test_character.gd
## Builds every kind and pose, checks the attachment points and joints, and times 100 characters.

const CM := preload("res://scripts/actors/character_model.gd")

var _fails := 0


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: ", what)


func _initialize() -> void:
	_run()


func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	await process_frame
	for kind in CM.KINDS:
		for sd in 24:
			var c := CM.new()
			world.add_child(c)
			c.setup(sd, kind)
			var tag := "%s/%d" % [kind, sd]
			var box := AABB()
			var tris := 0
			var meshes := c.find_children("*", "MeshInstance3D", true, false)
			_check(meshes.size() > 0 and meshes.size() <= 16, tag + " mesh count")
			for m: MeshInstance3D in meshes:
				box = box.merge(m.mesh.get_aabb())
				tris += (m.mesh as ArrayMesh).surface_get_array_index_len(0) / 3
			_check(box.is_finite() and box.position.y > -0.02 and box.end.y > 1.68 and box.end.y < 2.4, tag + " size " + str(box))
			_check(tris < 16000, tag + " triangles %d" % tris)
			await process_frame
			_check(c.head != null and absf(c.head.global_position.y - 1.66) < 0.28, tag + " head " + str(c.head.global_position))
			_check(c.hand_r != null and c.hand_r.global_position.x > 0.08, tag + " hand " + str(c.hand_r.global_position))
			if sd == 0:
				await _poses(c, tag)
			c.free()

	# Same seed, same look; setup can be called again.
	var a := CM.new()
	world.add_child(a)
	a.setup(5, "player")
	var ma: Mesh = a._mi_torso.mesh
	a.setup(6, "player")
	a.setup(5, "player")
	_check(a._mi_torso.mesh == ma, "same seed gives the same cached mesh")
	a.set_first_person(true)
	_check(not a._mi_face.visible and a._mi_limbs.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON, "first person")
	a.free()

	# Timing.
	var kinds := CM.KINDS
	var list: Array[CharacterModel] = []
	var t0 := Time.get_ticks_usec()
	for i in 100:
		var c := CM.new()
		world.add_child(c)
		c.setup(1000 + i, kinds[i % kinds.size()])
		c.speed = [0.0, 1.4, 5.0][i % 3]
		if kinds[i % kinds.size()] == "dancer":
			c.pose = "dance"
		c.set_process(false)
		list.append(c)
	var t1 := Time.get_ticks_usec()
	for f in 60:
		for c in list:
			c._animate(1.0 / 60.0)
	var t2 := Time.get_ticks_usec()
	print("setup of 100 characters: %.1f ms, animation of 100: %.2f ms per frame" % [(t1 - t0) / 1000.0, (t2 - t1) / 60000.0])
	for c in list:
		c.free()
	print("test_character: ", "OK" if _fails == 0 else "%d FAILED" % _fails)
	quit(mini(_fails, 1))


func _poses(c: CharacterModel, tag: String) -> void:
	for p in CM.POSES + (["air"] as Array[String]):
		c.on_ground = p != "air"
		c.pose = p if p != "air" else "normal"
		for sp: float in [0.0, 1.4, 5.5]:
			c.speed = sp
			c.drunk = 0.0 if sp < 5.0 else 1.0
			for f in 40:
				if f == 5: c.punch()
				if f == 10: c.wave()
				if f == 15: c.vomit()
				c._animate(1.0 / 30.0)
				for s in [CM.SHIN_L, CM.SHIN_R]:
					_check(c._cur[s].x < 0.02, "%s %s knee bends back" % [tag, p])
				for i in CM.P_COUNT:
					_check(c._cur[i].is_finite(), "%s %s finite" % [tag, p])
				if p in ["normal", "dance", "cuffed", "sit", "drive"] and sp < 5.0 and f > 20:
					var low := minf(_foot(c, CM.FOOT_L), _foot(c, CM.FOOT_R))
					_check(low > 0.04 and low < 0.17, "%s %s foot height %.3f" % [tag, p, low])
			await process_frame
			_check(c.head.global_position.is_finite() and c.hand_r.global_position.is_finite(), tag + " attachments")
			if p == "downed":
				_check(c.head.global_position.y < 0.45, tag + " lies on the ground")
			if p == "drive" or p == "sit":
				_check(c.hand_r.global_position.z < -0.15 or sp > 0.0, tag + " hands in front")
	c.speed = 0.0
	c.drunk = 0.0


func _foot(c: CharacterModel, bone: int) -> float:
	return (c._skel.transform * c._skel.get_bone_global_pose(bone).origin).y
