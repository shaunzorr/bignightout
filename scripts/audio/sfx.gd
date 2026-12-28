extends Node
## Autoload "Sfx": pooled one-shots, attached loops and a cross-faded ambience bed.

const BUS := &"SFX"
const POOL_2D := 12
const POOL_3D := 32
const FADE_TIME := 1.5
const PITCH_JITTER := 0.05
const UNIT_SIZE := 6.0
const LOOPS: PackedStringArray = [
	"engine", "siren", "alarm", "city", "rain", "club", "bar", "party",
	"bus_engine", "train_run", "skid",
]
const JITTERED: PackedStringArray = ["footstep", "punch", "hit"]

var _cache: Dictionary = {}  # name -> AudioStreamWAV, or null if unknown
var _pool_2d: Array[AudioStreamPlayer] = []
var _pool_3d: Array[AudioStreamPlayer3D] = []
var _age_2d: Array[int] = []
var _age_3d: Array[int] = []
var _counter: int = 0
var _beds: Array[AudioStreamPlayer] = []
var _bed: int = 0
var _bed_sound: String = ""
var _bed_tween: Tween


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var index: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(index, BUS)
		AudioServer.set_bus_send(index, &"Master")
	for i in POOL_2D:
		_pool_2d.append(_new_2d())
		_age_2d.append(0)
	for i in POOL_3D:
		var p := _new_3d()
		add_child(p)
		_pool_3d.append(p)
		_age_3d.append(0)
	for i in 2:
		_beds.append(_new_2d())


func play(sound: String, volume_db := 0.0, pitch := 1.0) -> void:
	var stream := _stream(sound)
	if stream == null:
		return
	var i := _pick(_pool_2d, _age_2d)
	var p := _pool_2d[i]
	p.stop()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = _pitch(sound, pitch)
	p.play()


func play_at(sound: String, pos: Vector3, volume_db := 0.0, pitch := 1.0, max_distance := 60.0) -> void:
	var stream := _stream(sound)
	if stream == null:
		return
	var i := _pick(_pool_3d, _age_3d)
	var p := _pool_3d[i]
	p.stop()
	p.stream = stream
	p.volume_db = volume_db
	p.pitch_scale = _pitch(sound, pitch)
	p.max_distance = max_distance
	p.global_position = pos
	p.play()


## Returns a player parented to node. For an unknown sound the player is silent,
## so callers never have to null-check.
func loop_on(node: Node3D, sound: String, volume_db := 0.0, max_distance := 60.0) -> AudioStreamPlayer3D:
	var p := _new_3d()
	p.stream = _stream(sound)
	p.volume_db = volume_db
	p.max_distance = max_distance
	p.autoplay = p.stream != null  # starts when node enters the tree
	node.add_child(p)
	if p.stream != null and p.is_inside_tree() and not p.playing:
		p.play()
	return p


func ambience(sound: String, volume_db := -12.0) -> void:
	var stream: AudioStreamWAV = null
	if sound != "":
		stream = _stream(sound)
		if stream == null:
			return
	var same := sound == _bed_sound
	_bed_sound = sound
	if _bed_tween != null:
		_bed_tween.kill()
		_bed_tween = null
	if not same:
		_bed = 1 - _bed
	var incoming := _beds[_bed]
	var outgoing := _beds[1 - _bed]
	if not same:
		incoming.stop()
		if stream != null:
			incoming.stream = stream
			incoming.volume_linear = 0.0
			incoming.play()
	var fade_in := stream != null
	var fade_out := outgoing.playing
	if not fade_in and not fade_out:
		return
	_bed_tween = create_tween().set_parallel(true)
	if fade_in:
		_bed_tween.tween_property(incoming, "volume_linear", db_to_linear(volume_db), FADE_TIME)
	if fade_out:
		_bed_tween.tween_property(outgoing, "volume_linear", 0.0, FADE_TIME)
		_bed_tween.chain().tween_callback(outgoing.stop)


func _stream(sound: String) -> AudioStreamWAV:
	if _cache.has(sound):
		return _cache[sound]
	var stream: AudioStreamWAV = null
	var path := "res://audio/%s.wav" % sound
	if ResourceLoader.exists(path):
		stream = load(path) as AudioStreamWAV
	if stream == null:
		push_warning("Sfx: unknown sound '%s'" % sound)
	elif LOOPS.has(sound):
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		# Frame count; data.size() is not usable when the import compresses.
		stream.loop_end = roundi(stream.get_length() * stream.mix_rate)
	_cache[sound] = stream
	return stream


func _pitch(sound: String, pitch: float) -> float:
	if is_equal_approx(pitch, 1.0) and JITTERED.has(sound):
		return randf_range(1.0 - PITCH_JITTER, 1.0 + PITCH_JITTER)
	return maxf(pitch, 0.01)


## First idle player, else the one that started longest ago.
func _pick(pool: Array, ages: Array[int]) -> int:
	var best := 0
	for i in pool.size():
		if not pool[i].playing:
			best = i
			break
		if ages[i] < ages[best]:
			best = i
	_counter += 1
	ages[best] = _counter
	return best


func _new_2d() -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = BUS
	add_child(p)
	return p


func _new_3d() -> AudioStreamPlayer3D:
	var p := AudioStreamPlayer3D.new()
	p.bus = BUS
	p.unit_size = UNIT_SIZE
	p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	return p
