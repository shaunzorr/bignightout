class_name SteamPeer extends MultiplayerPeerExtension
## MultiplayerPeer over Steam networking messages. Star topology: the host is peer 1 and SceneMultiplayer relays
## client-to-client traffic. The transport can be a SteamTransport or any object with the same functions.

enum { MSG_HELLO = 1, MSG_WELCOME, MSG_REJECT, MSG_BYE, MSG_PING, MSG_DATA, MSG_FRAGMENT }

const PROTOCOL := 1
const HOST_ID := 1
const SEND_UNRELIABLE := 1  # k_nSteamNetworkingSend_UnreliableNoNagle
const SEND_RELIABLE := 9    # k_nSteamNetworkingSend_ReliableNoNagle
const SEND_RESTART := 32    # k_nSteamNetworkingSend_AutoRestartBrokenSession
const HEADER := 5           # type, mode, channel, sequence (2 bytes)
const FRAGMENT_SIZE := 64 * 1024
const MAX_PACKET := 16 * 1024 * 1024
const MAX_QUEUE := 32 * 1024 * 1024
const HELLO_INTERVAL := 1.0
const PING_INTERVAL := 2.0
const MAX_STEP := 0.25      # a long local freeze must not count as silence of the others

var connect_timeout: float = 20.0
var idle_timeout: float = 20.0
var close_reason: String = ""

class Link:
	var steam_id: int
	var peer_id: int
	var idle: float = 0.0
	var ping: float = 0.0
	var queue: Array[PackedByteArray] = []
	var queue_bytes: int = 0
	var fragments := PackedByteArray()
	var seq_out: Dictionary = {}  # channel -> last sequence
	var seq_in: Dictionary = {}
	var broken: String = ""

var _transport: Object
var _unique_id: int = 0
var _host_steam_id: int = 0
var _max_clients: int = 0
var _status: MultiplayerPeer.ConnectionStatus = CONNECTION_DISCONNECTED
var _links: Dictionary = {}     # peer id -> Link. A client has one link: the host.
var _by_steam: Dictionary = {}  # steam id -> Link
var _incoming: Array[Array] = []  # [peer id, mode, channel, bytes]
var _incoming_pos: int = 0
var _target: int = 0
var _channel: int = 0
var _mode: MultiplayerPeer.TransferMode = TRANSFER_MODE_RELIABLE
var _refuse: bool = false
var _last_poll: int = 0
var _connecting: float = 0.0
var _hello: float = 0.0


func start_host(transport: Object, max_clients: int) -> Error:
	if _status != CONNECTION_DISCONNECTED:
		return ERR_ALREADY_IN_USE
	_begin(transport)
	_max_clients = max_clients
	_unique_id = HOST_ID
	_status = CONNECTION_CONNECTED
	return OK


func start_client(transport: Object, host_steam_id: int) -> Error:
	if _status != CONNECTION_DISCONNECTED:
		return ERR_ALREADY_IN_USE
	if host_steam_id == 0:
		return ERR_INVALID_PARAMETER
	_begin(transport)
	_host_steam_id = host_steam_id
	_unique_id = generate_unique_id()
	_status = CONNECTION_CONNECTING
	return OK


## 0 if there is no such peer.
func steam_id_of(peer_id: int) -> int:
	return _links[peer_id].steam_id if _links.has(peer_id) else 0


func _begin(transport: Object) -> void:
	_transport = transport
	_transport.connect("session_failed", _on_session_failed)
	_last_poll = Time.get_ticks_msec()
	_connecting = 0.0
	_hello = 0.0
	close_reason = ""


# --- MultiplayerPeerExtension ---

func _poll() -> void:
	if _status == CONNECTION_DISCONNECTED:
		return
	var now: int = Time.get_ticks_msec()
	var delta: float = minf((now - _last_poll) / 1000.0, MAX_STEP)
	_last_poll = now
	for message: Array in _transport.receive():
		_on_message(message[0], message[1])
		if _status == CONNECTION_DISCONNECTED:
			return
	if _status == CONNECTION_CONNECTING:
		_connecting += delta
		_hello -= delta
		if _connecting > connect_timeout:
			_disconnect_client("The host did not answer")
			return
		if _hello <= 0.0:
			_hello = HELLO_INTERVAL
			var hello := PackedByteArray([MSG_HELLO, PROTOCOL, 0, 0, 0, 0])
			hello.encode_u32(2, _unique_id)
			_transport.send(_host_steam_id, hello, SEND_RELIABLE | SEND_RESTART)
	for link: Link in _links.values():
		_update_link(link, delta)
		if _status == CONNECTION_DISCONNECTED:
			return


func _update_link(link: Link, delta: float) -> void:
	link.idle += delta
	link.ping += delta
	if link.broken.is_empty():
		_flush(link)
	if link.broken.is_empty() and link.ping >= PING_INTERVAL:
		link.ping = 0.0
		_transport.send(link.steam_id, PackedByteArray([MSG_PING]), SEND_UNRELIABLE)
	if link.idle > idle_timeout:
		link.broken = "The connection timed out"
	elif not _transport.is_member(link.steam_id):
		link.broken = "The player left the lobby"
	if not link.broken.is_empty():
		_drop(link, link.broken)


func _get_unique_id() -> int:
	return _unique_id


func _is_server() -> bool:
	return _unique_id == HOST_ID


func _is_server_relay_supported() -> bool:
	return true


func _get_connection_status() -> MultiplayerPeer.ConnectionStatus:
	return _status


func _get_max_packet_size() -> int:
	return MAX_PACKET


func _get_available_packet_count() -> int:
	return _incoming.size() - _incoming_pos


func _get_packet_peer() -> int:
	return _incoming[_incoming_pos][0] if _get_available_packet_count() > 0 else 0


func _get_packet_mode() -> MultiplayerPeer.TransferMode:
	return _incoming[_incoming_pos][1] if _get_available_packet_count() > 0 else TRANSFER_MODE_RELIABLE


func _get_packet_channel() -> int:
	return _incoming[_incoming_pos][2] if _get_available_packet_count() > 0 else 0


func _get_packet_script() -> PackedByteArray:
	if _get_available_packet_count() == 0:
		return PackedByteArray()
	var bytes: PackedByteArray = _incoming[_incoming_pos][3]
	_incoming_pos += 1
	if _incoming_pos == _incoming.size():
		_incoming.clear()
		_incoming_pos = 0
	return bytes


func _put_packet_script(buffer: PackedByteArray) -> Error:
	if _status != CONNECTION_CONNECTED:
		return ERR_UNCONFIGURED
	if buffer.size() > MAX_PACKET:
		return ERR_OUT_OF_MEMORY
	if _target > 0:
		if not _links.has(_target):
			return ERR_INVALID_PARAMETER
		_send_data(_links[_target], buffer)
		return OK
	for id: int in _links:
		if id != -_target:
			_send_data(_links[id], buffer)
	return OK


func _set_target_peer(peer: int) -> void:
	_target = peer


func _set_transfer_channel(channel: int) -> void:
	_channel = channel


func _get_transfer_channel() -> int:
	return _channel


func _set_transfer_mode(mode: MultiplayerPeer.TransferMode) -> void:
	_mode = mode


func _get_transfer_mode() -> MultiplayerPeer.TransferMode:
	return _mode


func _set_refuse_new_connections(enable: bool) -> void:
	_refuse = enable


func _is_refusing_new_connections() -> bool:
	return _refuse


func _disconnect_peer(peer: int, force: bool) -> void:
	if not _links.has(peer):
		return
	var link: Link = _links[peer]
	_send_bye(link)
	if not _is_server():
		if force:
			_reset()
		else:
			_disconnect_client("")
	else:
		_forget(link)
		if not force:
			peer_disconnected.emit(peer)


func _close() -> void:
	for link: Link in _links.values():
		_send_bye(link)
	_reset()


# --- sending ---

func _send_data(link: Link, buffer: PackedByteArray) -> void:
	if not link.broken.is_empty():
		return
	var head := PackedByteArray([MSG_DATA, _mode, _channel & 0xFF, 0, 0])
	if _mode == TRANSFER_MODE_RELIABLE:
		var start: int = 0
		while buffer.size() - start > FRAGMENT_SIZE:
			var part := PackedByteArray([MSG_FRAGMENT])
			part.append_array(buffer.slice(start, start + FRAGMENT_SIZE))
			_send_reliable(link, part)
			start += FRAGMENT_SIZE
		head.append_array(buffer.slice(start) if start > 0 else buffer)
		_send_reliable(link, head)
		return
	if _mode == TRANSFER_MODE_UNRELIABLE_ORDERED:
		var seq: int = (link.seq_out.get(_channel, 0) + 1) & 0xFFFF
		link.seq_out[_channel] = seq
		head.encode_u16(3, seq)
	head.append_array(buffer)
	_transport.send(link.steam_id, head, SEND_UNRELIABLE)


func _send_reliable(link: Link, bytes: PackedByteArray) -> void:
	if link.queue.is_empty() and _try_send(link, bytes):
		return
	if not link.broken.is_empty():
		return
	link.queue.append(bytes)
	link.queue_bytes += bytes.size()
	if link.queue_bytes > MAX_QUEUE:
		link.broken = "The connection is too slow"


## False if the packet must wait, or if the link broke. A broken link is dropped in the next poll.
func _try_send(link: Link, bytes: PackedByteArray) -> bool:
	var result: int = _transport.send(link.steam_id, bytes, SEND_RELIABLE)
	if result == SteamTransport.OK_RESULT:
		return true
	if result != SteamTransport.LIMIT_EXCEEDED:
		link.broken = "Steam could not send (error %d)" % result
	return false


func _flush(link: Link) -> void:
	var sent: int = 0
	while sent < link.queue.size() and _try_send(link, link.queue[sent]):
		link.queue_bytes -= link.queue[sent].size()
		sent += 1
	if sent > 0:
		link.queue = link.queue.slice(sent)


func _send_bye(link: Link) -> void:
	if link.broken.is_empty():
		_flush(link)
		_transport.send(link.steam_id, PackedByteArray([MSG_BYE]), SEND_RELIABLE)


# --- receiving ---

func _on_message(from: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty() or from == 0:
		return
	if not _transport.is_member(from):
		_transport.close_session(from)
		return
	var link: Link = _by_steam.get(from)
	if link:
		link.idle = 0.0
	match bytes[0]:
		MSG_HELLO:
			if _is_server():
				_on_hello(from, link, bytes)
		MSG_WELCOME:
			if _status == CONNECTION_CONNECTING and from == _host_steam_id and bytes.size() == 5 \
					and bytes.decode_u32(1) == _unique_id:
				_status = CONNECTION_CONNECTED
				_add_link(from, HOST_ID)
				peer_connected.emit(HOST_ID)
		MSG_REJECT:
			# The id check ignores an answer to an earlier attempt.
			if _status == CONNECTION_CONNECTING and from == _host_steam_id and bytes.size() >= 5 \
					and bytes.decode_u32(1) == _unique_id:
				_disconnect_client(bytes.slice(5, 205).get_string_from_utf8())
		MSG_BYE:
			if link:
				_drop(link, "The host closed the game")
		MSG_FRAGMENT:
			if link == null:
				_on_unknown(from)
			elif link.fragments.size() + bytes.size() > MAX_PACKET + HEADER:
				link.broken = "A packet is too large"
			else:
				link.fragments.append_array(bytes.slice(1))
		MSG_DATA:
			if link == null:
				_on_unknown(from)
			elif bytes.size() >= HEADER:
				_on_data(link, bytes)


func _on_data(link: Link, bytes: PackedByteArray) -> void:
	var mode: int = bytes[1]
	var channel: int = bytes[2]
	var payload: PackedByteArray = bytes.slice(HEADER)
	match mode:
		TRANSFER_MODE_RELIABLE:
			if not link.fragments.is_empty():
				link.fragments.append_array(payload)
				payload = link.fragments
				link.fragments = PackedByteArray()
		TRANSFER_MODE_UNRELIABLE_ORDERED:
			var seq: int = bytes.decode_u16(3)
			if link.seq_in.has(channel):
				var ahead: int = (seq - link.seq_in[channel]) & 0xFFFF
				if ahead == 0 or ahead >= 0x8000:
					return
			link.seq_in[channel] = seq
		TRANSFER_MODE_UNRELIABLE:
			pass
		_:
			return
	_incoming.append([link.peer_id, mode, channel, payload])


## Data from a member without a link: this host has restarted or has dropped it. Tell it.
func _on_unknown(from: int) -> void:
	if _is_server():
		_transport.send(from, PackedByteArray([MSG_BYE]), SEND_RELIABLE)


func _on_hello(from: int, link: Link, bytes: PackedByteArray) -> void:
	if bytes.size() < 6:
		return
	var id: int = bytes.decode_u32(2)
	if link and link.peer_id == id:
		_answer(from, MSG_WELCOME, id)  # a repeated hello
		return
	if link:
		_drop(link, "The player reconnected")
		if _status != CONNECTION_CONNECTED:
			return
	if bytes[1] != PROTOCOL:
		_answer(from, MSG_REJECT, id, "The host has a different game version")
	elif _refuse:
		_answer(from, MSG_REJECT, id, "The host does not accept new players now")
	elif _links.size() >= _max_clients:
		_answer(from, MSG_REJECT, id, "The game is full")
	elif id <= HOST_ID or id > 0x7FFFFFFF or _links.has(id):
		_answer(from, MSG_REJECT, id, "Try again")
	else:
		_answer(from, MSG_WELCOME, id)
		_add_link(from, id)
		peer_connected.emit(id)


func _answer(to: int, type: int, id: int, text: String = "") -> void:
	var bytes := PackedByteArray([type, 0, 0, 0, 0])
	bytes.encode_u32(1, id)
	bytes.append_array(text.to_utf8_buffer())
	_transport.send(to, bytes, SEND_RELIABLE | SEND_RESTART)


func _on_session_failed(steam_id: int, reason: String) -> void:
	var link: Link = _by_steam.get(steam_id)
	if link:
		link.broken = "Steam lost the connection. " + reason


# --- links ---

func _add_link(steam_id: int, peer_id: int) -> void:
	var link := Link.new()
	link.steam_id = steam_id
	link.peer_id = peer_id
	_links[peer_id] = link
	_by_steam[steam_id] = link


func _forget(link: Link) -> void:
	_links.erase(link.peer_id)
	_by_steam.erase(link.steam_id)


func _drop(link: Link, reason: String) -> void:
	if _is_server():
		_forget(link)
		peer_disconnected.emit(link.peer_id)
	else:
		_disconnect_client(reason)


func _disconnect_client(reason: String) -> void:
	close_reason = reason
	if _status == CONNECTION_CONNECTED:
		peer_disconnected.emit(HOST_ID)
	_reset()


func _reset() -> void:
	_status = CONNECTION_DISCONNECTED
	_links.clear()
	_by_steam.clear()
	_incoming.clear()
	_incoming_pos = 0
	_unique_id = 0
	_refuse = false
	if _transport and _transport.is_connected("session_failed", _on_session_failed):
		_transport.disconnect("session_failed", _on_session_failed)
	_transport = null
