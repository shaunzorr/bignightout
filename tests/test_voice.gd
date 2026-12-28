extends SceneTree
## godot --headless -s tests/test_voice.gd

const Voice := preload("res://scripts/net/voice.gd")

var fails: int = 0
var changes: Array = []


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func tone(rate: int, seconds: float, amplitude: float = 0.4) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in int(rate * seconds):
		var s: float = amplitude * (sin(TAU * 220.0 * i / rate) + 0.5 * sin(TAU * 900.0 * i / rate))
		out.append(Vector2(s, s))
	return out


func _run() -> void:
	# Codec, over several packets with one encoder state.
	var state: PackedInt32Array = [0, 0]
	var signal_power: float = 0.0
	var noise_power: float = 0.0
	var start: int = Time.get_ticks_usec()
	for p: int in 25:
		var samples := PackedFloat32Array()
		for i: int in Voice.PACKET_SAMPLES:
			var t: float = float(p * Voice.PACKET_SAMPLES + i) / Voice.RATE
			samples.append(0.4 * sin(TAU * 220.0 * t) + 0.2 * sin(TAU * 900.0 * t))
		var packet: PackedByteArray = Voice.encode_packet(samples, p, state)
		if p == 0:
			check(packet.size() == Voice.PACKET_BYTES, "packet is %d bytes" % packet.size())
		var decoded: PackedVector2Array = Voice.decode_packet(packet)
		if p > 0:
			for i: int in samples.size():
				signal_power += samples[i] * samples[i]
				noise_power += pow(samples[i] - decoded[i].x, 2.0)
	var snr: float = 10.0 * log(signal_power / noise_power) / log(10.0)
	check(state[1] > 0, "encoder state is kept between packets")
	check(snr > 20.0, "codec round trip SNR %.1f dB" % snr)
	print("     1 s of voice, encode + decode: %.1f ms" % ((Time.get_ticks_usec() - start) / 1000.0))

	# Loud and invalid input must stay in range.
	var loud := PackedFloat32Array()
	for i: int in Voice.PACKET_SAMPLES:
		loud.append(4.0 if i % 20 < 10 else -4.0)
	state = [0, 0]
	var peak: float = 0.0
	for v: Vector2 in Voice.decode_packet(Voice.encode_packet(loud, 0, state)):
		peak = maxf(peak, absf(v.x))
	check(peak <= 1.0, "clipping input stays in range")

	# Resampler: length and pitch, at common rates and in uneven blocks.
	for rate: int in [44100, 48000, 96000]:
		var resampler := Voice.Resampler.new()
		var source: PackedVector2Array = tone(rate, 1.0)
		var out := PackedFloat32Array()
		var at: int = 0
		while at < source.size():
			out.append_array(resampler.process(source.slice(at, at + 777), rate))
			at += 777
		var error: float = 0.0
		for i: int in range(100, out.size() - 1):
			var t: float = (i + 0.5) / Voice.RATE
			error = maxf(error, absf(out[i] - 0.4 * (sin(TAU * 220.0 * t) + 0.5 * sin(TAU * 900.0 * t))))
		check(absi(out.size() - 16000) <= 1 and error < 0.03, "resample %d Hz: %d samples, max error %.3f" % [rate, out.size(), error])

	# Two peers over ENet in one process: microphone block -> RPC -> playback.
	var rooms: Array[Node] = []
	var voices: Array[Node] = []
	for i: int in 3:
		var room := Node.new()
		room.name = "Room%d" % i
		root.add_child(room)
		var api := SceneMultiplayer.new()
		set_multiplayer(api, room.get_path())
		var peer := ENetMultiplayerPeer.new()
		var error: Error = peer.create_server(38217) if i == 0 else peer.create_client("127.0.0.1", 38217)
		if error != OK:
			check(false, "ENet peer")
		api.multiplayer_peer = peer
		var voice: Node = Voice.new()
		voice.name = "Voice"
		room.add_child(voice)
		rooms.append(room)
		voices.append(voice)
	check(AudioServer.get_bus_index("Voice") > 0 and AudioServer.is_bus_mute(AudioServer.get_bus_index("Mic")), "buses exist, Mic is muted")
	for i: int in 100:
		await wait(0.02)
		if voices[1].multiplayer.get_peers().size() == 2 and voices[2].multiplayer.get_peers().size() == 2:
			break
	var sender: int = voices[1].multiplayer.get_unique_id()
	var heads: Array[Node3D] = []
	for i: int in [0, 2]:
		var head := Node3D.new()
		rooms[i].add_child(head)
		heads.append(head)
		voices[i].register_speaker(sender, head)
	voices[2].talking_changed.connect(func(id: int, on: bool) -> void: changes.append([id, on]))

	# Without push-to-talk pressed nothing is sent.
	voices[1].process_input(tone(48000, 0.2), 48000, 0.2)
	await wait(0.1)
	check(changes.is_empty(), "silent while push-to-talk is up")
	voices[1].transmit = true
	var fed: int = 0
	var all: PackedVector2Array = tone(48000, 1.0)
	var most: int = 0
	while fed < all.size():
		voices[1].process_input(all.slice(fed, fed + 960), 48000, 0.02)
		fed += 960
		await wait(0.02)
		var speaker: Object = voices[2]._speakers[sender]
		if speaker.playback:
			most = maxi(most, speaker.capacity - speaker.playback.get_frames_available())
	voices[1].transmit = false
	voices[1].process_input(tone(48000, 0.02), 48000, 0.02)
	check(changes == [[sender, true]], "client hears client through the host relay")
	check(voices[0]._speakers[sender].talking, "host hears client")
	check(most > 0 and most <= Voice.MAX_BUFFERED + 4 * Voice.PACKET_SAMPLES, "generator was fed, at most %d samples ahead" % most)
	check(heads[1].get_child_count() == 1 and heads[1].get_child(0) is AudioStreamPlayer3D, "positional player on the head")
	await wait(0.8)
	check(changes == [[sender, true], [sender, false]], "talking ends")

	# Bad packets.
	var good: PackedByteArray = Voice.encode_packet(loud, 0, state)
	var bad_index: PackedByteArray = good.duplicate()
	bad_index[4] = 200
	changes.clear()
	voices[2].receive_packet(sender, PackedByteArray())
	voices[2].receive_packet(sender, good.slice(0, 100))
	voices[2].receive_packet(sender, bad_index)
	voices[2].receive_packet(12345, good)
	check(changes.is_empty(), "invalid packets and unknown peers are ignored")
	for i: int in 100:
		voices[2].receive_packet(sender, Voice.encode_packet(loud, i, state))
	check(voices[2]._speakers[sender].queue.size() <= Voice.MAX_QUEUED, "a flood does not fill memory")

	# Radio, a freed head, clear().
	voices[2].set_radio(sender, true)
	await wait(0.1)
	check(voices[2]._speakers[sender].player is AudioStreamPlayer, "radio is not positional")
	voices[2].set_radio(sender, false)
	heads[1].free()
	for i: int in range(200, 210):
		voices[2].receive_packet(sender, Voice.encode_packet(loud, i, state))
	await wait(0.1)
	voices[2].clear()
	check(voices[2]._speakers.is_empty(), "freed head and clear() are safe")

	# Offline: speaking must not raise an error.
	voices[1].multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	voices[1].push_to_talk = false
	voices[1].process_input(tone(48000, 0.3), 48000, 0.3)
	check(voices[1]._sending and voices[1].input_level > 0.3, "open microphone gate, offline")
	voices[1].process_input(tone(48000, 0.5, 0.0), 48000, 0.5)
	check(not voices[1]._sending, "gate closes on silence")

	for room: Node in rooms:
		room.multiplayer.multiplayer_peer = null
		room.queue_free()
	await wait(0.4)
	print("FAILED: %d" % fails if fails else "PASSED")
	quit(1 if fails else 0)
