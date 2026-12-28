// A stand-in for libsteam_api.so (Linux only). Each process is one Steam user; messages go through unix sockets.
// Used by tests/test_steam_native.sh to run SteamLite, SteamSvc and SteamPeer end to end without a Steam client.
#include "../native/src/steam_abi.h"

#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <map>
#include <string>
#include <vector>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

using namespace steam;
#define API extern "C" __attribute__((visibility("default")))

static const uint64_t HOST = 76561190000000001ull, GUEST = 76561190000000002ull, LOBBY = 109775241234567890ull;
static uint64_t me;
static int sock = -1;
static std::map<std::string, std::string> data;
struct Raw { int id; std::vector<uint8_t> bytes; };
static std::deque<Raw> queue;
static std::map<APICall, Raw> results;
static APICall next_call = 100;
static bool guest_known = false, joined = false, accepted = false;
static int fake_object;

template <class T> static Raw raw(const T &v) {
	const uint8_t *p = (const uint8_t *)&v;
	return { (int)T::ID, std::vector<uint8_t>(p, p + sizeof(T)) };
}
template <class T> static APICall finish(const T &v) {
	APICall call = next_call++;
	results[call] = raw(v);
	APICallCompleted done = { call, T::ID, (uint32_t)sizeof(T) };
	queue.push_back(raw(done));
	return call;
}
static sockaddr_un address(uint64_t id) {
	sockaddr_un a = {};
	a.sun_family = AF_UNIX;
	snprintf(a.sun_path, sizeof(a.sun_path), "%s/%llu", getenv("MOCK_STEAM_DIR"), (unsigned long long)id);
	return a;
}

API int SteamAPI_InitFlat(ErrMsg *) {
	const char *app = getenv("SteamAppId");
	if (!app || strcmp(app, "480")) return 1;
	me = strtoull(getenv("MOCK_STEAM_ID"), nullptr, 10);
	sock = socket(AF_UNIX, SOCK_DGRAM | SOCK_NONBLOCK, 0);
	int size = 1 << 20;
	setsockopt(sock, SOL_SOCKET, SO_SNDBUF, &size, sizeof(size));
	sockaddr_un a = address(me);
	unlink(a.sun_path);
	return bind(sock, (sockaddr *)&a, sizeof(a)) == 0 ? 0 : 1;
}
API bool SteamAPI_IsSteamRunning() { return true; }
API void SteamAPI_Shutdown() { close(sock); }
API HPipe SteamAPI_GetHSteamPipe() { return 7; }
API void SteamAPI_ManualDispatch_Init() {}
API void SteamAPI_ManualDispatch_RunFrame(HPipe) {}
API bool SteamAPI_ManualDispatch_GetNextCallback(HPipe pipe, CallbackMsg *m) {
	if (pipe != 7 || queue.empty()) return false;
	*m = { 1, queue.front().id, queue.front().bytes.data(), (int)queue.front().bytes.size() };
	return true;
}
API void SteamAPI_ManualDispatch_FreeLastCallback(HPipe) { queue.pop_front(); }
API bool SteamAPI_ManualDispatch_GetAPICallResult(HPipe, APICall call, void *out, int size, int id, bool *failed) {
	*failed = false;
	auto it = results.find(call);
	if (it == results.end() || it->second.id != id || (int)it->second.bytes.size() != size) return false;
	memcpy(out, it->second.bytes.data(), size);
	return true;
}
#define ACCESSOR(name) API void *name() { return &fake_object; }
ACCESSOR(SteamAPI_SteamUser_v023) ACCESSOR(SteamAPI_SteamFriends_v018) ACCESSOR(SteamAPI_SteamUtils_v011)
ACCESSOR(SteamAPI_SteamMatchmaking_v009) ACCESSOR(SteamAPI_SteamNetworkingMessages_SteamAPI_v002)
ACCESSOR(SteamAPI_SteamNetworkingUtils_SteamAPI_v004)
API uint64_t SteamAPI_ISteamUser_GetSteamID(void *) { return me; }
API bool SteamAPI_ISteamUser_BLoggedOn(void *) { return true; }
API bool SteamAPI_ISteamUtils_IsOverlayEnabled(void *) { return false; }
API const char *SteamAPI_ISteamFriends_GetPersonaName(void *) { return me == HOST ? "Höst" : "Guest"; }
API const char *SteamAPI_ISteamFriends_GetFriendPersonaName(void *, uint64_t id) { return id == HOST ? "Höst" : "Guest"; }
API int SteamAPI_ISteamFriends_GetFriendCount(void *, int) { return 1; }
API uint64_t SteamAPI_ISteamFriends_GetFriendByIndex(void *, int, int) { return me == HOST ? GUEST : HOST; }
API int SteamAPI_ISteamFriends_GetFriendPersonaState(void *, uint64_t) { return 1; }
API void SteamAPI_ISteamFriends_ActivateGameOverlayInviteDialog(void *, uint64_t) {}
API bool SteamAPI_ISteamFriends_SetRichPresence(void *, const char *, const char *) { return true; }
API void SteamAPI_ISteamFriends_ClearRichPresence(void *) {}
API APICall SteamAPI_ISteamMatchmaking_CreateLobby(void *, int type, int) {
	joined = true;
	return finish(LobbyCreated{ type == 1 ? 1 : 2, LOBBY });
}
API APICall SteamAPI_ISteamMatchmaking_JoinLobby(void *, uint64_t id) {
	bool ok = id == LOBBY;
	joined = guest_known = ok;
	if (ok) {
		data["game"] = "bignightout"; // the lobby service would send these
		data["host"] = std::to_string(HOST);
	}
	return finish(LobbyEnter{ id, 0, false, ok ? 1u : 2u });
}
API void SteamAPI_ISteamMatchmaking_LeaveLobby(void *, uint64_t) { joined = false; }
API bool SteamAPI_ISteamMatchmaking_InviteUserToLobby(void *, uint64_t lobby, uint64_t) { return lobby == LOBBY; }
API int SteamAPI_ISteamMatchmaking_GetNumLobbyMembers(void *, uint64_t) { return !joined ? 0 : guest_known ? 2 : 1; }
API uint64_t SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex(void *, uint64_t, int i) { return i == 0 ? HOST : GUEST; }
API const char *SteamAPI_ISteamMatchmaking_GetLobbyData(void *, uint64_t, const char *key) { return data[key].c_str(); }
API bool SteamAPI_ISteamMatchmaking_SetLobbyData(void *, uint64_t, const char *key, const char *value) { data[key] = value; return true; }
API bool SteamAPI_ISteamMatchmaking_SetLobbyJoinable(void *, uint64_t, bool) { return true; }
API uint64_t SteamAPI_ISteamMatchmaking_GetLobbyOwner(void *, uint64_t) { return HOST; }
API void SteamAPI_SteamNetworkingIdentity_SetSteamID64(Identity *id, uint64_t steam) {
	id->type = IDENTITY_STEAM_ID;
	id->size = 8;
	memcpy(id->data, &steam, 8);
}
static uint64_t steam_of(const Identity &id) { uint64_t v; memcpy(&v, id.data, 8); return v; }
API int SteamAPI_ISteamNetworkingMessages_SendMessageToUser(void *, const Identity &to, const void *bytes, uint32_t size, int flags, int channel) {
	if (channel != 0) return 8;
	sockaddr_un a = address(steam_of(to));
	if (sendto(sock, bytes, size, 0, (sockaddr *)&a, sizeof(a)) >= 0) return 1;
	if (errno == EAGAIN || errno == ENOBUFS) return flags & 8 ? 25 : 1;
	return 1; // nobody there: Steam also answers OK and fails later
}
static std::deque<Message *> held;
API int SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel(void *, int, Message **out, int max) {
	static std::vector<char> buffer(1 << 20);
	for (;;) {
		sockaddr_un from = {};
		socklen_t len = sizeof(from);
		ssize_t size = recvfrom(sock, buffer.data(), buffer.size(), 0, (sockaddr *)&from, &len);
		if (size < 0) break;
		Message *m = new Message();
		uint64_t id = strtoull(strrchr(from.sun_path, '/') + 1, nullptr, 10);
		SteamAPI_SteamNetworkingIdentity_SetSteamID64(&m->peer, id);
		m->data = malloc(size + 1);
		memcpy(m->data, buffer.data(), size);
		m->size = (int)size;
		held.push_back(m);
		if (me == HOST && !guest_known) { // the lobby and the session request follow the first message
			guest_known = true;
			queue.push_back(raw(LobbyChatUpdate{ LOBBY, id, id, 1 }));
			SessionRequest r = {};
			r.remote = m->peer;
			queue.push_back(raw(r));
		}
	}
	if (me == HOST && !accepted) return 0;
	int n = 0;
	while (n < max && !held.empty()) {
		out[n++] = held.front();
		held.pop_front();
	}
	return n;
}
API void SteamAPI_SteamNetworkingMessage_t_Release(Message *m) { free(m->data); delete m; }
API bool SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser(void *, const Identity &id) { accepted = steam_of(id) == GUEST; return accepted; }
API bool SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser(void *, const Identity &) { return true; }
API void SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess(void *) {}
API bool SteamAPI_ISteamNetworkingUtils_SetGlobalConfigValueInt32(void *, int, int32_t) { return true; }
