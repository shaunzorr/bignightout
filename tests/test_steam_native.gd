extends SceneTree
## Run by tests/test_steam_native.sh.

const LOBBY := 109775241234567890

class Room extends Node:
	var got: Array = []

	@rpc("any_peer", "call_remote", "reliable")
	func hello(value: Variant) -> void:
		got.append(value)

var fails: int = 0


func check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func until(condition: Callable) -> bool:
	var end: int = Time.get_ticks_msec() + 8000
	while not condition.call():
		if Time.get_ticks_msec() > end:
			return false
		await process_frame
	return true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var svc: Node = load("res://scripts/net/steam_service.gd").new()
	root.add_child(svc)
	check(not svc.available, "off in headless: " + svc.status)
	svc.start()
	check(svc.available, svc.status)
	var is_host: bool = svc.steam_id == 76561190000000001
	check(svc.persona == ("Höst" if is_host else "Guest"), "persona")
	check(svc.online_friends().size() == 1, "friends: %s" % [svc.online_friends()])
	var events: Array = []
	svc.lobby_created.connect(func(id: int) -> void: events.append(["created", id]))
	svc.lobby_joined.connect(func(id: int, host: int) -> void: events.append(["joined", id, host]))
	svc.lobby_failed.connect(func(reason: String) -> void: events.append(["failed", reason]))
	var room := Room.new()
	room.name = "Room"
	root.add_child(room)
	var api: MultiplayerAPI = root.multiplayer
	var big := PackedByteArray()
	big.resize(200 * 1024)
	big.fill(9)
	if is_host:
		svc.host_lobby(4)
		await until(func() -> bool: return events.size() == 1)
		check(events == [["created", LOBBY]], "lobby created")
		check(svc.invite_friend(76561190000000002) and not svc.invite_friends(), "invite without overlay")
		api.multiplayer_peer = svc.create_host_peer()
		check(await until(func() -> bool: return api.get_peers().size() == 1), "guest connects")
		check(api.multiplayer_peer.steam_id_of(api.get_peers()[0]) == 76561190000000002, "guest Steam id")
		room.hello.rpc(big)
		check(await until(func() -> bool: return room.got.size() == 1) and room.got[0] == big, "200 KB from the guest")
		check(await until(func() -> bool: return api.get_peers().is_empty()), "guest leaves")
	else:
		svc.join_lobby(5)
		await until(func() -> bool: return events.size() == 1)
		check(events == [["failed", "This lobby does not exist any more"]], "join of a missing lobby fails")
		events.clear()
		svc.join_lobby(LOBBY)
		await until(func() -> bool: return events.size() == 1)
		check(events == [["joined", LOBBY, 76561190000000001]], "lobby joined")
		api.multiplayer_peer = svc.create_client_peer(events[0][2])
		check(await until(func() -> bool: return api.get_peers().size() == 1), "connects to the host")
		room.hello.rpc_id(1, big)
		check(await until(func() -> bool: return room.got.size() == 1) and room.got[0] == big, "200 KB from the host")
		await create_timer(0.3).timeout
		api.multiplayer_peer.close()
		await create_timer(0.2).timeout
	api.multiplayer_peer = null
	svc.free()
	quit(1 if fails else 0)
