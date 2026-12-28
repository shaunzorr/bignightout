extends Node
## Session control: Steam lobby, LAN, solo. Keeps the roster and starts or ends a match.

signal roster_changed
signal match_started(seed_value: int)
signal match_ended
signal left(reason: String)
signal message(text: String)

const PORT := 27815
const MAX_PLAYERS := 8
const VERSION := "0.1.0"

var my_name := "Player"
var roster: Dictionary = {}      # peer id -> name
var mode := ""                   # "", solo, lan, steam
var in_match := false
var _join_timer := 0.0


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func() -> void: leave("Connection failed"))
	multiplayer.server_disconnected.connect(func() -> void: leave("The host closed the game"))
	SteamSvc.lobby_created.connect(func(_id: int) -> void:
		_open(SteamSvc.create_host_peer(), "steam"))
	SteamSvc.lobby_joined.connect(func(_id: int, host: int) -> void:
		if host != SteamSvc.steam_id:
			_open(SteamSvc.create_client_peer(host), "steam"))
	SteamSvc.lobby_failed.connect(func(r: String) -> void: message.emit(r))
	SteamSvc.join_requested.connect(func(id: int) -> void:
		if mode != "":
			leave("")
		message.emit("Joining Steam lobby...")
		SteamSvc.join_lobby(id))


func is_host() -> bool:
	return mode != "" and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


func solo() -> void:
	_open(OfflineMultiplayerPeer.new(), "solo")


func host_lan() -> void:
	var p := ENetMultiplayerPeer.new()
	if p.create_server(PORT, MAX_PLAYERS - 1) != OK:
		message.emit("Cannot open port %d" % PORT)
		return
	_open(p, "lan")


func join_lan(ip: String) -> void:
	var p := ENetMultiplayerPeer.new()
	if p.create_client(ip, PORT) != OK:
		message.emit("Bad address")
		return
	message.emit("Connecting to %s..." % ip)
	_open(p, "lan")


func host_steam() -> void:
	message.emit("Making a Steam lobby...")
	SteamSvc.host_lobby(MAX_PLAYERS)


func _open(p: MultiplayerPeer, m: String) -> void:
	if p == null:
		message.emit("Cannot open the connection")
		return
	mode = m
	roster.clear()
	multiplayer.multiplayer_peer = p
	if multiplayer.is_server():
		roster[1] = my_name
		roster_changed.emit()
	else:
		_join_timer = 20.0


func _process(delta: float) -> void:
	if _join_timer > 0.0:
		_join_timer -= delta
		if _join_timer <= 0.0 and roster.is_empty():
			leave("No answer from the host")


func leave(reason := "") -> void:
	if mode == "":
		return
	var was := mode
	mode = ""
	in_match = false
	_join_timer = 0.0
	var p := multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if p and not p is OfflineMultiplayerPeer:
		p.close()
	if was == "steam":
		SteamSvc.leave_lobby()
	roster.clear()
	Voice.clear()
	left.emit(reason)


func _on_connected() -> void:
	_hello.rpc_id(1, my_name, VERSION)


func _on_peer_connected(_id: int) -> void:
	pass   # The host waits for _hello.


func _on_peer_disconnected(id: int) -> void:
	if roster.erase(id):
		roster_changed.emit()
		if multiplayer.is_server():
			_roster.rpc(roster)


@rpc("any_peer", "reliable")
func _hello(n: String, version: String) -> void:
	if not multiplayer.is_server():
		return
	var id := multiplayer.get_remote_sender_id()
	if version != VERSION or in_match or roster.size() >= MAX_PLAYERS:
		_refused.rpc_id(id, "Different game version" if version != VERSION else ("A match is in progress" if in_match else "The game is full"))
		return
	roster[id] = n.strip_edges().left(20) if n.strip_edges() != "" else "Player %d" % roster.size()
	roster_changed.emit()
	_roster.rpc(roster)


@rpc("authority", "reliable")
func _refused(reason: String) -> void:
	leave(reason)


@rpc("authority", "reliable")
func _roster(r: Dictionary) -> void:
	roster = r
	_join_timer = 0.0
	roster_changed.emit()


func start_match(seed_value := 0) -> void:
	if not is_host() or in_match:
		return
	if seed_value == 0:
		seed_value = randi_range(1, 999999)
	if mode == "steam":
		SteamSvc.set_joinable(false)
	_start.rpc(seed_value, roster)


@rpc("authority", "call_local", "reliable")
func _start(seed_value: int, r: Dictionary) -> void:
	roster = r
	in_match = true
	match_started.emit(seed_value)


func end_match() -> void:
	if not is_host():
		return
	if mode == "steam":
		SteamSvc.set_joinable(true)
	_end.rpc()


@rpc("authority", "call_local", "reliable")
func _end() -> void:
	in_match = false
	match_ended.emit()
