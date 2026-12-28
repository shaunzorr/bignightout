extends Node
## Proximity voice: microphone -> 16 kHz mono -> IMA ADPCM -> unreliable RPC -> jitter buffer -> 3D playback on the head.

signal talking_changed(peer_id: int, on: bool)

const RATE := 16000
const PACKET_SAMPLES := 640  # 40 ms
const HEADER := 5            # sequence u16, predictor s16, step index u8
const PACKET_BYTES := HEADER + PACKET_SAMPLES / 2
const MAX_DISTANCE := 35.0
const PREFILL := 3           # packets to collect before playback starts (120 ms)
const MAX_QUEUED := 5        # more than this = late: throw the oldest away
const MAX_BUFFERED := 3200    # samples given to the audio thread in advance (200 ms)
const MAX_CONCEAL := 3       # lost packets to fill with silence
const TALK_TIMEOUT := 0.3
const GATE_OPEN := 0.02      # peak level
const GATE_HOLD := 0.35

const STEPS: Array[int] = [
	7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118,
	130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060,
	1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132,
	7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]
const INDEX_CHANGE: Array[int] = [-1, -1, -1, -1, 2, 4, 6, 8]

var enabled: bool = true
var push_to_talk: bool = true
var transmit: bool = false
var input_level: float = 0.0  # 0..1, for the microphone meter
var volume_db: float = 0.0:
	set(value):
		volume_db = value
		var bus: int = AudioServer.get_bus_index("Voice")
		if bus >= 0:
			AudioServer.set_bus_volume_db(bus, value)

class Speaker:
	var head: Node3D
	var player: Node  # AudioStreamPlayer3D, or AudioStreamPlayer for radio
	var playback: AudioStreamGeneratorPlayback
	var capacity: int = 0
	var queue: Array[PackedByteArray] = []
	var last_seq: int = -1  # last packet put in the queue
	var play_seq: int = -1  # last packet decoded
	var silence: float = 0.0
	var playing: bool = false
	var talking: bool = false

var _speakers: Dictionary = {}  # peer id -> Speaker
var _radio: Dictionary = {}     # peer id -> true
var _mic: AudioStreamPlayer
var _capture: AudioEffectCapture
var _mic_allowed: bool = true
var _resampler := Resampler.new()
var _samples := PackedFloat32Array()
var _encoder: PackedInt32Array = [0, 0]  # predictor, step index
var _seq: int = 0
var _gate: float = 0.0
var _sending: bool = false
var _sent_as: int = 0


## Area-average resampler to 16 kHz. It keeps its state between blocks.
class Resampler:
	var _phase: int = 0
	var _sum: float = 0.0

	func process(frames: PackedVector2Array, from_rate: int) -> PackedFloat32Array:
		var out := PackedFloat32Array()
		var gain: float = 0.5 * RATE / from_rate
		var phase: int = _phase
		var sum: float = _sum
		for frame: Vector2 in frames:
			var s: float = (frame.x + frame.y) * gain
			phase += RATE
			if phase >= from_rate:
				phase -= from_rate
				var rest: float = s * phase / RATE
				out.append(sum + s - rest)
				sum = rest
			else:
				sum += s
		_phase = phase
		_sum = sum
		return out

	func reset() -> void:
		_phase = 0
		_sum = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_mic_allowed = DisplayServer.get_name() != "headless"
	_make_bus("Voice")
	volume_db = volume_db
	var mic_bus: int = _make_bus("Mic")
	AudioServer.set_bus_mute(mic_bus, true)
	_capture = AudioEffectCapture.new()
	_capture.buffer_length = 0.5
	AudioServer.add_bus_effect(mic_bus, _capture)


func _make_bus(bus: String) -> int:
	var index: int = AudioServer.get_bus_index(bus)
	if index < 0:
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, "Master")
	return index


func _process(delta: float) -> void:
	_update_mic(delta)
	for id: int in _speakers.keys():
		if _speakers.has(id):  # a signal handler can remove speakers
			_update_speaker(id, _speakers[id], delta)


# --- speakers ---

func register_speaker(peer_id: int, head: Node3D) -> void:
	unregister_speaker(peer_id)
	var speaker := Speaker.new()
	speaker.head = head
	_speakers[peer_id] = speaker


func unregister_speaker(peer_id: int) -> void:
	if not _speakers.has(peer_id):
		return
	var speaker: Speaker = _speakers[peer_id]
	_free_player(speaker)
	_speakers.erase(peer_id)
	if speaker.talking:
		talking_changed.emit(peer_id, false)


func clear() -> void:
	for id: int in _speakers.keys():
		unregister_speaker(id)
	_radio.clear()


## Non-positional playback for this peer, at any distance.
func set_radio(peer_id: int, on: bool) -> void:
	if on == _radio.has(peer_id):
		return
	if on:
		_radio[peer_id] = true
	else:
		_radio.erase(peer_id)
	if _speakers.has(peer_id):
		_free_player(_speakers[peer_id])


func _free_player(speaker: Speaker) -> void:
	if is_instance_valid(speaker.player):
		speaker.player.queue_free()
	speaker.player = null
	speaker.playback = null
	speaker.playing = false


func _make_player(peer_id: int, speaker: Speaker) -> bool:
	var generator := AudioStreamGenerator.new()
	generator.mix_rate = RATE
	generator.buffer_length = 0.5
	if _radio.has(peer_id):
		var flat := AudioStreamPlayer.new()
		flat.stream = generator
		flat.bus = &"Voice"
		speaker.player = flat
		add_child(flat)
		flat.play()
		speaker.playback = flat.get_stream_playback()
	else:
		if not is_instance_valid(speaker.head) or not speaker.head.is_inside_tree():
			return false
		var positional := AudioStreamPlayer3D.new()
		positional.stream = generator
		positional.bus = &"Voice"
		positional.max_distance = MAX_DISTANCE
		positional.unit_size = 5.0
		positional.max_db = 3.0
		positional.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		speaker.player = positional
		speaker.head.add_child(positional)
		positional.play()
		speaker.playback = positional.get_stream_playback()
	if speaker.playback == null:
		return false
	speaker.capacity = speaker.playback.get_frames_available()
	return true


@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
func _receive(packet: PackedByteArray) -> void:
	receive_packet(multiplayer.get_remote_sender_id(), packet)


## Checks and queues one packet of a remote peer.
func receive_packet(peer_id: int, packet: PackedByteArray) -> void:
	if packet.size() != PACKET_BYTES or packet[4] >= STEPS.size() or not enabled or not _speakers.has(peer_id):
		return
	var speaker: Speaker = _speakers[peer_id]
	var seq: int = packet.decode_u16(0)
	if speaker.last_seq >= 0:
		var ahead: int = (seq - speaker.last_seq) & 0xFFFF
		if ahead == 0 or ahead >= 0x8000:
			return
	speaker.last_seq = seq
	speaker.silence = 0.0
	speaker.queue.append(packet)
	if speaker.queue.size() > MAX_QUEUED:
		speaker.queue.pop_front()
	if not speaker.talking:
		speaker.talking = true
		talking_changed.emit(peer_id, true)


func _update_speaker(peer_id: int, speaker: Speaker, delta: float) -> void:
	if not speaker.talking:
		return
	speaker.silence += delta
	if speaker.playing or speaker.queue.size() >= PREFILL or (speaker.silence > 0.12 and not speaker.queue.is_empty()):
		_play_queue(peer_id, speaker)
	if speaker.silence > TALK_TIMEOUT and speaker.queue.is_empty():
		speaker.talking = false
		speaker.playing = false
		speaker.last_seq = -1  # the peer can restart its count
		speaker.play_seq = -1
		talking_changed.emit(peer_id, false)


func _play_queue(peer_id: int, speaker: Speaker) -> void:
	if not is_instance_valid(speaker.player) or not speaker.player.is_inside_tree() or not speaker.player.playing:
		_free_player(speaker)
		if not _make_player(peer_id, speaker):
			speaker.queue.clear()
			return
	speaker.playing = true
	var buffered: int = speaker.capacity - speaker.playback.get_frames_available()
	if buffered <= 0 and speaker.queue.is_empty():
		speaker.playing = false  # ran dry: collect some packets again
		return
	while not speaker.queue.is_empty() and buffered < MAX_BUFFERED:
		var packet: PackedByteArray = speaker.queue.pop_front()
		var seq: int = packet.decode_u16(0)
		if speaker.play_seq >= 0:
			var lost: int = ((seq - speaker.play_seq) & 0xFFFF) - 1
			var gap := PackedVector2Array()
			gap.resize(PACKET_SAMPLES)
			for i: int in mini(lost, MAX_CONCEAL):
				speaker.playback.push_buffer(gap)
				buffered += PACKET_SAMPLES
		speaker.play_seq = seq
		speaker.playback.push_buffer(decode_packet(packet))
		buffered += PACKET_SAMPLES


# --- microphone ---

func _in_session() -> bool:
	var peer: MultiplayerPeer = multiplayer.multiplayer_peer
	return peer != null and not peer is OfflineMultiplayerPeer \
			and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


func _update_mic(delta: float) -> void:
	var want: bool = enabled and _mic_allowed and _in_session()
	if want and _mic == null:
		_mic = AudioStreamPlayer.new()
		_mic.stream = AudioStreamMicrophone.new()
		_mic.bus = &"Mic"
		add_child(_mic)
		_mic.play()
		_capture.clear_buffer()
	elif not want and _mic != null:
		_mic.stop()
		_mic.queue_free()
		_mic = null
		input_level = 0.0
		_set_sending(false)
	if _mic == null:
		return
	var count: int = _capture.get_frames_available()
	if count > 0:
		process_input(_capture.get_buffer(count), int(AudioServer.get_mix_rate()), delta)


## Handles one block of microphone audio.
func process_input(frames: PackedVector2Array, from_rate: int, delta: float) -> void:
	var block: PackedFloat32Array = _resampler.process(frames, from_rate)
	var peak: float = 0.0
	for s: float in block:
		peak = maxf(peak, absf(s))
	input_level = maxf(minf(peak, 1.0), input_level - delta * 2.0)
	_gate = GATE_HOLD if peak > GATE_OPEN else _gate - delta
	_set_sending(transmit if push_to_talk else _gate > 0.0)
	if not _sending:
		return
	_samples.append_array(block)
	var used: int = 0
	while _samples.size() - used >= PACKET_SAMPLES:
		_send(encode_packet(_samples.slice(used, used + PACKET_SAMPLES), _seq, _encoder))
		_seq = (_seq + 1) & 0xFFFF
		used += PACKET_SAMPLES
	if used > 0:
		_samples = _samples.slice(used)


func _set_sending(on: bool) -> void:
	if on == _sending:
		return
	_sending = on
	if on:
		_samples.clear()
		_sent_as = multiplayer.get_unique_id() if _in_session() else 0
	talking_changed.emit(_sent_as, on)


func _send(packet: PackedByteArray) -> void:
	if _in_session() and not multiplayer.get_peers().is_empty():
		_receive.rpc(packet)


# --- codec ---

## state = [predictor, step index]. It is changed. Each packet carries the state at its start, so a lost packet does no harm.
static func encode_packet(samples: PackedFloat32Array, seq: int, state: PackedInt32Array) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(HEADER + samples.size() / 2)
	var predictor: int = state[0]
	var index: int = state[1]
	out.encode_u16(0, seq)
	out.encode_s16(2, predictor)
	out[4] = index
	var low: int = 0
	for i: int in samples.size():
		var step: int = STEPS[index]
		var diff: int = clampi(int(samples[i] * 32767.0), -32768, 32767) - predictor
		var code: int = 0
		if diff < 0:
			code = 8
			diff = -diff
		var change: int = step >> 3
		if diff >= step:
			code |= 4
			diff -= step
			change += step
		if diff >= step >> 1:
			code |= 2
			diff -= step >> 1
			change += step >> 1
		if diff >= step >> 2:
			code |= 1
			change += step >> 2
		predictor = clampi(predictor - change if code & 8 else predictor + change, -32768, 32767)
		index = clampi(index + INDEX_CHANGE[code & 7], 0, 88)
		if i & 1:
			out[HEADER + (i >> 1)] = low | (code << 4)
		else:
			low = code
	state[0] = predictor
	state[1] = index
	return out


static func decode_packet(packet: PackedByteArray) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize((packet.size() - HEADER) * 2)
	var predictor: int = packet.decode_s16(2)
	var index: int = mini(packet[4], 88)
	for i: int in out.size():
		var byte: int = packet[HEADER + (i >> 1)]
		var code: int = byte >> 4 if i & 1 else byte & 15
		var step: int = STEPS[index]
		var change: int = step >> 3
		if code & 4:
			change += step
		if code & 2:
			change += step >> 1
		if code & 1:
			change += step >> 2
		predictor = clampi(predictor - change if code & 8 else predictor + change, -32768, 32767)
		index = clampi(index + INDEX_CHANGE[code & 7], 0, 88)
		var s: float = predictor / 32768.0
		out[i] = Vector2(s, s)
	return out
