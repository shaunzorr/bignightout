class_name SteamTransport extends RefCounted
## Moves raw packets between the members of one Steam lobby for SteamPeer.
## Tests replace it with an object that has the same functions.

const OK_RESULT := 1        # k_EResultOK
const LIMIT_EXCEEDED := 25  # k_EResultLimitExceeded: the send buffer is full, try again later
const CHANNEL := 0
const REFRESH_MSEC := 500

signal session_failed(steam_id: int, reason: String)

var lobby_id: int = 0
var _steam: Object
var _members: Dictionary = {}
var _refreshed: int = -REFRESH_MSEC


func _init(steam: Object, lobby: int) -> void:
	_steam = steam
	lobby_id = lobby
	_steam.connect("session_request", _on_session_request)
	_steam.connect("session_failed", _on_session_failed)
	_steam.connect("lobby_chat_update", _on_lobby_chat_update)


func send(steam_id: int, data: PackedByteArray, flags: int) -> int:
	return _steam.send_message(steam_id, data, flags, CHANNEL)


## [[steam_id, bytes], ...]
func receive() -> Array:
	return _steam.receive_messages(CHANNEL, 512)


func is_member(steam_id: int) -> bool:
	var now: int = Time.get_ticks_msec()
	if now - _refreshed >= REFRESH_MSEC:
		_refreshed = now
		var ids: Array = _steam.get_lobby_members(lobby_id)
		if not ids.is_empty():  # empty = we lost the lobby service for a moment: keep the last list
			_members.clear()
			for id: int in ids:
				_members[id] = true
	return _members.has(steam_id)


func close_session(steam_id: int) -> void:
	_steam.close_session(steam_id)


func _on_session_request(steam_id: int) -> void:
	_refreshed = -REFRESH_MSEC
	# A stranger gets no answer. A member that Steam has not shown to us yet tries again.
	if is_member(steam_id):
		_steam.accept_session(steam_id)


func _on_session_failed(steam_id: int, _reason: int, debug: String) -> void:
	session_failed.emit(steam_id, debug)


func _on_lobby_chat_update(lobby: int, _steam_id: int, _change: int) -> void:
	if lobby == lobby_id:
		_refreshed = -REFRESH_MSEC
