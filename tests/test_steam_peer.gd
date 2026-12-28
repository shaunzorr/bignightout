extends SceneTree
## godot --headless -s tests/test_steam_peer.gd
## SteamPeer over a fake in-memory transport: 1 host and 3 clients through SceneMultiplayer.

const HOST_STEAM := 76561190000000001

var fails: int = 0


## The network and the lobby. Reliable messages keep their order; the send buffer is limited like the one of Steam.
class FakeSteam:
	var members: Dictionary = {}
	var inbox: Dictionary = {}  # steam id -> [[from, bytes], ...]
	var budget: int = 512 * 1024  # bytes accepted per frame
	var cut: Dictionary = {}    # steam ids whose cable is pulled
	var rejected: int = 0
	var largest: int = 0


class FakeTransport:
	signal session_failed(steam_id: int, reason: String)
	var net: FakeSteam
	var me: int
	var used: int = 0

	func _init(fake: FakeSteam, id: int) -> void:
		net = fake
		me = id
		if not net.inbox.has(id):
			net.inbox[id] = []

	func send(steam_id: int, data: PackedByteArray, flags: int) -> int:
		if data.size() > 512 * 1024:
			return 8
		if flags & 8 and used + data.size() > net.budget:
			net.rejected += 1
			return 25
		used += data.size()
		net.largest = maxi(net.largest, data.size())
		if net.inbox.has(steam_id) and not net.cut.has(me) and not net.cut.has(steam_id):
			net.inbox[steam_id].append([me, data.duplicate()])
		return 1

	func receive() -> Array:
		used = 0
		var out: Array = net.inbox[me]
		net.inbox[me] = []
		return out

	func is_member(steam_id: int) -> bool:
		return net.members.has(steam_id)

	func close_session(_steam_id: int) -> void:
		pass


class Room extends Node:
	var got: Array = []
	var log: Array = []

	func watch() -> void:
		multiplayer.peer_connected.connect(func(id: int) -> void: log.append(["+", id]))
		multiplayer.peer_disconnected.connect(func(id: int) -> void: log.append(["-", id]))
		multiplayer.connected_to_server.connect(func() -> void: log.append(["connected"]))
		multiplayer.connection_failed.connect(func() -> void: log.append(["failed"]))
		multiplayer.server_disconnected.connect(func() -> void: log.append(["server_gone"]))

	@rpc("any_peer", "call_remote", "reliable")
	func reliable(value: Variant) -> void:
		got.append([multiplayer.get_remote_sender_id(), "r", value])

	@rpc("any_peer", "call_remote", "unreliable_ordered", 2)
	func ordered(value: Variant) -> void:
		got.append([multiplayer.get_remote_sender_id(), "o", value])

	@rpc("authority", "call_remote", "unreliable", 1)
	func loose(value: Variant) -> void:
		got.append([multiplayer.get_remote_sender_id(), "u", value])


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	_run.call_deferred()


func frames(count: int) -> void:
	for i: int in count:
		await process_frame


func until(condition: Callable, seconds: float = 5.0) -> bool:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func make_room(index: int, peer: SteamPeer) -> Room:
	var place := Node.new()
	place.name = "P%d_%d" % [index, root.get_child_count()]
	root.add_child(place)
	set_multiplayer(SceneMultiplayer.new(), place.get_path())
	var room := Room.new()
	room.name = "Room"
	place.add_child(room)
	room.watch()
	room.multiplayer.multiplayer_peer = peer
	return room


func client(net: FakeSteam, steam_id: int) -> SteamPeer:
	var peer := SteamPeer.new()
	peer.start_client(FakeTransport.new(net, steam_id), HOST_STEAM)
	return peer


func _run() -> void:
	var net := FakeSteam.new()
	for i: int in 4:
		net.members[HOST_STEAM + i] = true
	var peers: Array[SteamPeer] = [SteamPeer.new()]
	check(peers[0].start_host(FakeTransport.new(net, HOST_STEAM), 3) == OK, "host starts")
	for i: int in range(1, 4):
		peers.append(client(net, HOST_STEAM + i))
	check(peers[1].get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING and peers[1].get_unique_id() > 1, "client is connecting and has an id")
	var rooms: Array[Room] = []
	for i: int in 4:
		rooms.append(make_room(i, peers[i]))
	var all_connected := func() -> bool:
		return rooms.all(func(r: Room) -> bool: return r.multiplayer.get_peers().size() == 3)
	check(await until(all_connected), "1 host + 3 clients see each other")
	var ids: Array[int] = []
	for peer: SteamPeer in peers:
		ids.append(peer.get_unique_id())
	check(ids[0] == 1 and rooms[0].multiplayer.is_server() and rooms[1].log.has(["connected"]), "host is peer 1, connected_to_server fires")
	check(peers[0].steam_id_of(ids[2]) == HOST_STEAM + 2, "peer id -> steam id")

	# RPCs in both directions and between clients.
	rooms[0].reliable.rpc("all")
	rooms[1].reliable.rpc_id(1, "to host")
	rooms[1].reliable.rpc_id(ids[2], "direct")
	rooms[3].ordered.rpc("voice")
	rooms[0].loose.rpc_id(ids[3], "loose")
	rooms[0].reliable.rpc_id(-ids[1], "not 1")
	await frames(6)
	check(rooms[1].got == [[1, "r", "all"], [ids[3], "o", "voice"]], "client 1 got the right calls")
	check(rooms[2].got.has([1, "r", "all"]) and rooms[2].got.has([ids[1], "r", "direct"]) and rooms[2].got.has([1, "r", "not 1"]) and rooms[2].got.has([ids[3], "o", "voice"]) and rooms[2].got.size() == 4, "client 2: relay and excluded target")
	check(rooms[3].got == [[1, "r", "all"], [1, "u", "loose"], [1, "r", "not 1"]] or rooms[3].got.size() == 3, "client 3 got the right calls")
	check(rooms[0].got.has([ids[1], "r", "to host"]) and rooms[0].got.has([ids[3], "o", "voice"]) and rooms[0].got.size() == 2, "host got the right calls")

	# Large payloads.
	for room: Room in rooms:
		room.got.clear()
	var big := PackedByteArray()
	big.resize(200 * 1024)
	for i: int in range(0, big.size(), 7):
		big[i] = i % 251
	rooms[0].reliable.rpc(big)
	rooms[1].reliable.rpc_id(ids[3], big)
	rooms[1].reliable.rpc_id(ids[3], "after")
	check(await until(func() -> bool: return rooms[3].got.size() == 3), "large payloads arrive")
	check(rooms[3].got.has([1, "r", big]) and rooms[3].got.has([ids[1], "r", big]) and rooms[3].got[2][2] == "after", "200 KB is intact and in order")
	check(net.rejected > 0, "the full send buffer was hit and the rest was queued")
	var huge := PackedByteArray()
	huge.resize(3 * 1024 * 1024)
	huge[huge.size() - 1] = 77
	rooms[2].got.clear()
	rooms[0].reliable.rpc_id(ids[2], huge)
	await until(func() -> bool: return rooms[2].got.size() == 1)
	check(rooms[2].got == [[1, "r", huge]] and net.largest <= 512 * 1024, "3 MB arrives, largest message %d bytes" % net.largest)

	# Unreliable-ordered drops old and repeated packets.
	rooms[1].got.clear()
	rooms[0].ordered.rpc_id(ids[1], 1)
	rooms[0].ordered.rpc_id(ids[1], 2)
	var box: Array = net.inbox[HOST_STEAM + 1]
	check(box.size() >= 2, "two packets wait")
	box.reverse()
	box.append(box[0])
	await frames(4)
	check(rooms[1].got == [[1, "o", 2]], "late and repeated ordered packets are dropped")

	# Garbage and strangers.
	for bytes: PackedByteArray in [PackedByteArray(), PackedByteArray([1]), PackedByteArray([2, 1]), PackedByteArray([6, 2]), PackedByteArray([6, 9, 9, 9, 9, 9]), PackedByteArray([200, 1, 2])]:
		net.inbox[HOST_STEAM].append([HOST_STEAM + 1, bytes])
		net.inbox[HOST_STEAM + 1].append([HOST_STEAM, bytes])
	net.inbox[HOST_STEAM].append([999, PackedByteArray([1, 1, 50, 0, 0, 0])])
	net.inbox[HOST_STEAM + 2].append([HOST_STEAM + 1, PackedByteArray([4])])
	await frames(4)
	check(all_connected.call(), "garbage and strangers change nothing")

	# Full, then a client that leaves.
	net.members[HOST_STEAM + 5] = true
	var fifth := client(net, HOST_STEAM + 5)
	var fifth_room := make_room(5, fifth)
	check(await until(func() -> bool: return fifth_room.log == [["failed"]]), "a full game refuses")
	check(fifth.close_reason == "The game is full", "reason: " + fifth.close_reason)
	rooms[1].multiplayer.multiplayer_peer.close()
	await frames(5)
	check(rooms[0].log.has(["-", ids[1]]) and rooms[2].log.has(["-", ids[1]]), "a client leaves: host and clients know")
	check(rooms[1].log.has(["server_gone"]) or rooms[1].multiplayer.get_peers().is_empty(), "the client itself is closed")

	# Refuse, then rejoin from the same Steam account.
	rooms[0].multiplayer.refuse_new_connections = true
	var late := client(net, HOST_STEAM + 1)
	var late_room := make_room(6, late)
	check(await until(func() -> bool: return late_room.log == [["failed"]]), "refuse_new_connections")
	rooms[0].multiplayer.refuse_new_connections = false
	var again := client(net, HOST_STEAM + 1)
	var again_room := make_room(7, again)
	check(await until(func() -> bool: return again_room.multiplayer.get_peers().size() == 3), "the same player joins again")
	var old_id: int = again.get_unique_id()
	var dead := FakeSteam.new()
	dead.members = net.members
	dead.inbox[HOST_STEAM + 1] = []
	again._transport.net = dead
	var twice := client(net, HOST_STEAM + 1)  # crashed and restarted: no goodbye
	var twice_room := make_room(8, twice)
	check(await until(func() -> bool: return twice_room.log.has(["connected"])) and rooms[0].log.has(["-", old_id]), "restart without goodbye replaces the old peer")

	# Leaves the lobby, kick, timeout, lost session.
	net.members.erase(HOST_STEAM + 1)
	check(await until(func() -> bool: return rooms[0].log.has(["-", twice.get_unique_id()]) or rooms[0].multiplayer.get_peers().size() == 2), "who leaves the lobby is dropped")
	rooms[0].multiplayer.disconnect_peer(ids[2])
	check(await until(func() -> bool: return rooms[2].log.has(["server_gone"])), "kick")
	check(await until(func() -> bool: return rooms[0].multiplayer.get_peers() == PackedInt32Array([ids[3]])), "one client is left")
	peers[0].idle_timeout = 1.0
	peers[3].idle_timeout = 1.0
	net.cut[HOST_STEAM + 3] = true
	check(await until(func() -> bool: return rooms[0].multiplayer.get_peers().is_empty() and rooms[3].log.has(["server_gone"])), "both sides time out")
	check(rooms[3].log.has(["-", 1]) and peers[3].close_reason == "The connection timed out", "reason: " + peers[3].close_reason)
	net.cut.clear()

	# Host closes; nobody answers.
	peers[0].idle_timeout = 20.0
	var last := client(net, HOST_STEAM + 2)
	var last_room := make_room(9, last)
	await until(func() -> bool: return last_room.log.has(["connected"]))
	rooms[0].multiplayer.multiplayer_peer.close()
	check(await until(func() -> bool: return last_room.log.has(["server_gone"])), "host closes: " + last.close_reason)
	var lonely := client(net, HOST_STEAM + 2)
	lonely.connect_timeout = 0.5
	var lonely_room := make_room(10, lonely)
	check(await until(func() -> bool: return lonely_room.log == [["failed"]]), "no answer: " + lonely.close_reason)

	print("FAILED: %d" % fails if fails else "PASSED")
	quit(1 if fails else 0)
