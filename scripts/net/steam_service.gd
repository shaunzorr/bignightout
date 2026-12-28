extends Node
## Steam lobbies, invites and peers. The native library is packed in the exe, copied to user:// at start and loaded there.
## Without Steam everything stays quiet: available = false and status says why.

signal lobby_created(lobby_id: int)
signal lobby_joined(lobby_id: int, host_steam_id: int)
signal lobby_failed(reason: String)
signal join_requested(lobby_id: int)

const APP_ID := 480
const GAME_KEY := "bignightout"
const SOURCE_DIR := "res://native/bin/"
const REQUEST_TIMEOUT := 20.0
const JOIN_ERRORS: Dictionary = {
	2: "This lobby does not exist any more", 3: "You are not allowed to join this lobby", 4: "The lobby is full",
	6: "You are banned from this lobby", 7: "Your Steam account is limited", 10: "A lobby member has blocked you",
	11: "You have blocked a lobby member", 15: "Too many tries. Wait a moment",
}

var available: bool = false
var status: String = "Steam is not started"
var persona: String = ""
var steam_id: int = 0
var lobby_id: int = 0

var _steam: Object
var _pending: String = ""  # "", "host" or "join"
var _pending_time: float = 0.0
var _max_players: int = 8
var _peer: WeakRef


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if DisplayServer.get_name() == "headless":
		status = "Steam is off (headless)"
		return
	start()
	var lobby: int = lobby_from_args(OS.get_cmdline_args())
	if available and lobby != 0:
		# Give the menu time to connect to the signal.
		await get_tree().process_frame
		await get_tree().process_frame
		join_requested.emit(lobby)


## Loads the library and connects to the Steam client. Sets available and status.
func start() -> void:
	if available:
		return
	status = _load_library()
	if not status.is_empty():
		return
	_steam = ClassDB.instantiate(&"SteamLite")
	if _steam == null:
		status = "The Steam library did not load"
		return
	status = _steam.init(APP_ID)
	if not status.is_empty():
		_steam = null
		return
	available = true
	steam_id = _steam.get_steam_id()
	persona = _steam.get_persona_name(0)
	status = "Steam: " + persona
	_steam.connect("lobby_created", _on_lobby_created)
	_steam.connect("lobby_entered", _on_lobby_entered)
	_steam.connect("join_requested", _on_join_requested)
	_steam.connect("presence_join_requested", _on_presence_join_requested)


func _process(delta: float) -> void:
	if not available:
		return
	_steam.run_callbacks()
	if not _pending.is_empty():
		_pending_time -= delta
		if _pending_time <= 0.0:
			_fail("Steam did not answer")
	if not _has_live_peer():
		_steam.receive_messages(SteamTransport.CHANNEL, 64)  # nobody reads: do not let old packets pile up


func _exit_tree() -> void:
	if _steam:
		leave_lobby()
		_steam.shutdown()
		_steam = null
	available = false


# --- lobby ---

func host_lobby(max_players: int) -> void:
	if not _require_steam():
		return
	leave_lobby()
	_max_players = max_players
	_pending = "host"
	_pending_time = REQUEST_TIMEOUT
	_steam.create_lobby(max_players)


func join_lobby(id: int) -> void:
	if not _require_steam():
		return
	if id != 0 and id == lobby_id:
		return
	leave_lobby()
	_pending = "join"
	_pending_time = REQUEST_TIMEOUT
	_steam.join_lobby(id)


func leave_lobby() -> void:
	_pending = ""
	if _steam and lobby_id != 0:
		_steam.leave_lobby(lobby_id)
		_steam.clear_rich_presence()
	lobby_id = 0


func set_joinable(on: bool) -> void:
	if available and lobby_id != 0:
		_steam.set_lobby_joinable(lobby_id, on)
		_steam.set_rich_presence("connect", "+connect_lobby %d" % lobby_id if on else "")


## Opens the overlay invite dialog. Returns false when the overlay is not active: Steam often cannot attach it to an exe
## that was not started from Steam. Then use online_friends() and invite_friend().
func invite_friends() -> bool:
	if not available or lobby_id == 0:
		return false
	_steam.invite_dialog(lobby_id)
	return _steam.is_overlay_enabled()


## [{id: int, name: String}, ...]
func online_friends() -> Array:
	return _steam.get_online_friends() if available else []


## Sends a lobby invite through Steam chat. Needs no overlay.
func invite_friend(friend_steam_id: int) -> bool:
	return available and lobby_id != 0 and _steam.invite_user(lobby_id, friend_steam_id)


func persona_of(id: int) -> String:
	return _steam.get_persona_name(id) if available else ""


# --- peers ---

## null if there is no lobby.
func create_host_peer() -> MultiplayerPeer:
	if not available or lobby_id == 0:
		return null
	var peer := SteamPeer.new()
	peer.start_host(SteamTransport.new(_steam, lobby_id), _max_players - 1)
	_peer = weakref(peer)
	return peer


func create_client_peer(host_steam_id: int) -> MultiplayerPeer:
	if not available or lobby_id == 0:
		return null
	var peer := SteamPeer.new()
	if peer.start_client(SteamTransport.new(_steam, lobby_id), host_steam_id) != OK:
		return null
	_peer = weakref(peer)
	return peer


func _has_live_peer() -> bool:
	var peer: MultiplayerPeer = _peer.get_ref() if _peer else null
	return peer != null and peer.get_connection_status() != MultiplayerPeer.CONNECTION_DISCONNECTED


# --- Steam events ---

func _on_lobby_created(result: int, id: int) -> void:
	if _pending != "host":
		if result == 1:
			_steam.leave_lobby(id)  # cancelled in the meantime
		return
	if result != 1:
		_fail("Steam could not create a lobby (error %d)" % result)
		return
	_pending = ""
	lobby_id = id
	_steam.set_lobby_data(id, "game", GAME_KEY)
	_steam.set_lobby_data(id, "host", str(steam_id))
	set_joinable(true)
	lobby_created.emit(id)


func _on_lobby_entered(id: int, response: int) -> void:
	if _pending != "join":
		if response == 1 and id != lobby_id:
			_steam.leave_lobby(id)
		return
	if response != 1:
		_fail(JOIN_ERRORS.get(response, "Steam could not join the lobby (error %d)" % response))
		return
	_pending = ""
	lobby_id = id
	var host: int = _steam.get_lobby_data(id, "host").to_int()
	if _steam.get_lobby_data(id, "game") != GAME_KEY:
		_fail("This lobby is for a different game")
	elif host == 0 or host == steam_id or not _steam.get_lobby_members(id).has(host):
		_fail("The host has left")
	else:
		_steam.set_rich_presence("connect", "+connect_lobby %d" % id)
		lobby_joined.emit(id, host)


func _on_join_requested(id: int, _friend_id: int) -> void:
	if id != 0 and id != lobby_id:
		join_requested.emit(id)


func _on_presence_join_requested(connect_text: String, friend_id: int) -> void:
	_on_join_requested(lobby_from_args(connect_text.split(" ", false)), friend_id)


func _fail(reason: String) -> void:
	leave_lobby()
	lobby_failed.emit(reason)


func _require_steam() -> bool:
	if not available:
		lobby_failed.emit(status)
	return available


## 0 if there is no "+connect_lobby <id>".
static func lobby_from_args(args: PackedStringArray) -> int:
	var i: int = args.find("+connect_lobby")
	if i < 0 or i + 1 >= args.size() or not args[i + 1].is_valid_int():
		return 0
	return args[i + 1].to_int()


# --- native library ---

## Returns "" or the reason of the failure.
func _load_library() -> String:
	if ClassDB.class_exists(&"SteamLite"):
		return ""
	var files: Dictionary
	var library: String
	if OS.has_feature("windows") and OS.has_feature("x86_64"):
		library = "steamlite.dll"
		files = {"steamlite.dll.bin": library, "steam_api64.dll.bin": "steam_api64.dll"}
	elif OS.has_feature("linux") and OS.has_feature("x86_64"):
		library = "steamlite.so"
		files = {"steamlite.so.bin": library, "libsteam_api.so.bin": "libsteam_api.so"}
	else:
		return "Steam is not supported on this system"

	var hashes: String = ""
	for source: String in files:
		if not FileAccess.file_exists(SOURCE_DIR + source):
			return "The Steam files are missing from this build"
		hashes += FileAccess.get_md5(SOURCE_DIR + source)
	var dir: String = "user://native/" + hashes.md5_text().left(16)
	DirAccess.make_dir_recursive_absolute(dir)
	for source: String in files:
		if not _copy(SOURCE_DIR + source, dir.path_join(files[source])):
			return "Could not write the Steam files to " + ProjectSettings.globalize_path(dir)

	var config: String = "[configuration]\n\nentry_symbol = \"steamlite_init\"\ncompatibility_minimum = \"4.6\"\n\n[libraries]\n\n"
	config += "windows.x86_64 = \"steamlite.dll\"\nlinux.x86_64 = \"steamlite.so\"\n"
	var path: String = dir.path_join("steamlite.gdextension")
	if not FileAccess.file_exists(path) or FileAccess.get_file_as_string(path) != config:
		var file := FileAccess.open(path, FileAccess.WRITE)
		if file == null:
			return "Could not write the Steam files"
		file.store_string(config)
		file.close()
	var result: int = GDExtensionManager.load_extension(path)
	if result != GDExtensionManager.LOAD_STATUS_OK and result != GDExtensionManager.LOAD_STATUS_ALREADY_LOADED:
		return "The Steam library did not load"
	return "" if ClassDB.class_exists(&"SteamLite") else "The Steam library did not load"


func _copy(from: String, to: String) -> bool:
	if FileAccess.file_exists(to) and FileAccess.get_md5(to) == FileAccess.get_md5(from):
		return true
	var file := FileAccess.open(to, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(FileAccess.get_file_as_bytes(from))
	file.close()
	return FileAccess.get_md5(to) == FileAccess.get_md5(from)
