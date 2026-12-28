extends SceneTree
## godot --headless -s tests/test_sfx.gd

const ONE_SHOTS: PackedStringArray = [
	"footstep", "punch", "hit", "hurt", "coin", "pickup", "door", "door_locked", "glass",
	"horn", "horn_bus", "crash", "vomit", "drink", "eat", "ui_click", "ui_hover", "success",
	"fail", "busted", "whistle", "bark", "shout", "bus_doors", "train_chime", "engine_start",
	"car_door", "ticket",
]
const LOOPS: PackedStringArray = [
	"engine", "siren", "alarm", "city", "rain", "club", "bar", "party",
	"bus_engine", "train_run", "skid",
]

var _fails: int = 0


func _init() -> void:
	_run()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_fails += 1
		printerr("FAIL: ", what)


func _run() -> void:
	await process_frame
	var sfx: Node = root.get_node_or_null("Sfx")
	if sfx == null:
		sfx = load("res://scripts/audio/sfx.gd").new()
		sfx.name = "Sfx"
		root.add_child(sfx)
		await process_frame
	_check(AudioServer.get_bus_index("SFX") >= 0, "SFX bus")

	for n in ONE_SHOTS + LOOPS:
		var s: AudioStreamWAV = sfx._stream(n)
		_check(s != null, "load " + n)
		if s == null:
			continue
		_check(s.get_length() > 0.02, "length " + n)
		if LOOPS.has(n):
			var f := FileAccess.open("res://audio/%s.wav" % n, FileAccess.READ)
			_check(s.loop_mode == AudioStreamWAV.LOOP_FORWARD and s.loop_begin == 0, "loop mode " + n)
			if f != null:  # source wav is absent in exported builds
				_check(s.loop_end == (f.get_length() - 44) / 2, "loop end " + n)
		else:
			_check(s.loop_mode == AudioStreamWAV.LOOP_DISABLED, "not looping " + n)

	for n in ONE_SHOTS:  # more than both pools, to exercise stealing
		sfx.play(n, -6.0)
		sfx.play_at(n, Vector3(3, 1, -4))
		sfx.play_at(n, Vector3(30, 0, 0), 0.0, 1.2, 90.0)
	_check(sfx.get_child_count() == 12 + 32 + 2, "pool size is fixed")
	_check(sfx._age_2d.min() > 0 and sfx._age_3d.min() > 0, "ages tracked")
	var oldest: int = sfx._age_2d.find(sfx._age_2d.min())
	var stolen: int = sfx._pick(sfx._pool_2d, sfx._age_2d)
	_check(not sfx._pool_2d[stolen].playing or stolen == oldest, "steals oldest")
	var jit: float = sfx._pitch("footstep", 1.0)
	_check(jit >= 0.95 and jit <= 1.05, "jitter range")
	_check(sfx._pitch("footstep", 1.3) == 1.3 and sfx._pitch("coin", 1.0) == 1.0, "no jitter")

	var node := Node3D.new()
	root.add_child(node)
	var p: AudioStreamPlayer3D = sfx.loop_on(node, "engine", -3.0, 80.0)
	_check(p.get_parent() == node and p.playing and p.max_distance == 80.0, "loop_on")
	var detached := Node3D.new()
	var q: AudioStreamPlayer3D = sfx.loop_on(detached, "siren")
	root.add_child(detached)
	await process_frame
	_check(q.playing, "loop_on before entering tree")

	sfx.play("nope")
	sfx.play("nope")
	sfx.play_at("nope", Vector3.ZERO)
	var silent: AudioStreamPlayer3D = sfx.loop_on(node, "nope")
	_check(silent != null and not silent.playing, "unknown loop_on")
	sfx.ambience("nope")

	sfx.ambience("club", -10.0)
	await create_timer(0.3).timeout
	sfx.ambience("bar")
	sfx.ambience("bar", -18.0)
	await create_timer(1.8).timeout
	var playing: Array = sfx._beds.filter(func(b: AudioStreamPlayer) -> bool: return b.playing)
	_check(playing.size() == 1, "one bed after cross-fade")
	if playing.size() == 1:
		_check(absf(playing[0].volume_db + 18.0) < 0.5, "bed volume")
	sfx.ambience("")
	await create_timer(1.8).timeout
	_check(not sfx._beds[0].playing and not sfx._beds[1].playing, "ambience stop")

	node.queue_free()
	detached.queue_free()
	print("test_sfx: ", "OK" if _fails == 0 else "%d FAILED" % _fails)
	quit(mini(_fails, 1))
