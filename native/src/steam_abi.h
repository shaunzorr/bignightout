// Minimal hand-written ABI for the Steam flat C API (types, callback layouts, function table).
// Checked against steam_api.json / steam_api_flat.h of the SDK that has SteamUser023, SteamFriends018, SteamUtils011,
// SteamMatchMaking009, SteamNetworkingMessages002 and SteamNetworkingUtils004. native/bin ships the matching DLL.
#pragma once
#include <cstddef>
#include <cstdint>

namespace steam {

typedef int32_t HPipe;
typedef uint64_t APICall;
typedef char ErrMsg[1024];

enum {
	RESULT_OK = 1,
	LOBBY_FRIENDS_ONLY = 1,
	FRIEND_FLAG_IMMEDIATE = 4,
	CONFIG_SEND_BUFFER_SIZE = 9,
	IDENTITY_STEAM_ID = 16,
};

#pragma pack(push, 1)
struct Identity {
	int32_t type;
	int32_t size;
	char data[128];
};
#pragma pack(pop)
static_assert(sizeof(Identity) == 136, "SteamNetworkingIdentity");

// GCC on Linux does not expand macros in this pragma.
#ifdef _WIN32
#pragma pack(push, 8) // VALVE_CALLBACK_PACK_LARGE
#else
#pragma pack(push, 4) // VALVE_CALLBACK_PACK_SMALL
#endif
struct CallbackMsg {
	int32_t user;
	int32_t id;
	uint8_t *param;
	int32_t param_size;
};
struct APICallCompleted { // 703
	enum { ID = 703 };
	APICall call;
	int32_t callback;
	uint32_t param_size;
};
struct GameLobbyJoinRequested { // 333
	enum { ID = 333 };
	uint64_t lobby;
	uint64_t friend_id;
};
struct RichPresenceJoinRequested { // 337
	enum { ID = 337 };
	uint64_t friend_id;
	char connect[256];
};
struct LobbyEnter { // 504
	enum { ID = 504 };
	uint64_t lobby;
	uint32_t permissions;
	bool locked;
	uint32_t response;
};
struct LobbyChatUpdate { // 506
	enum { ID = 506 };
	uint64_t lobby;
	uint64_t user_changed;
	uint64_t user_making_change;
	uint32_t state_change;
};
struct LobbyCreated { // 513
	enum { ID = 513 };
	int32_t result;
	uint64_t lobby;
};
struct SessionRequest { // 1251
	enum { ID = 1251 };
	Identity remote;
};
struct ConnectionInfo {
	Identity remote;
	int64_t user_data;
	uint32_t listen_socket;
	uint8_t addr[18];
	uint16_t pad1;
	uint32_t pop_remote;
	uint32_t pop_relay;
	int32_t state;
	int32_t end_reason;
	char end_debug[128];
	char description[128];
	int32_t flags;
	uint32_t reserved[63];
};
struct SessionFailed { // 1252
	enum { ID = 1252 };
	ConnectionInfo info;
};
#pragma pack(pop)

struct Message {
	void *data;
	int32_t size;
	uint32_t conn;
	Identity peer;
	int64_t conn_user_data;
	int64_t time_received;
	int64_t number;
	void (*free_data)(Message *);
	void (*release)(Message *);
	int32_t channel;
	int32_t flags;
	int64_t user_data;
	uint16_t lane;
	uint16_t pad;
};

#ifdef _WIN32
static_assert(sizeof(CallbackMsg) == 24 && offsetof(LobbyCreated, lobby) == 8 && sizeof(LobbyCreated) == 16, "pack 8");
static_assert(sizeof(LobbyEnter) == 24 && sizeof(LobbyChatUpdate) == 32, "pack 8");
#else
static_assert(sizeof(CallbackMsg) == 20 && offsetof(LobbyCreated, lobby) == 4 && sizeof(LobbyCreated) == 12, "pack 4");
static_assert(sizeof(LobbyEnter) == 20 && sizeof(LobbyChatUpdate) == 28, "pack 4");
#endif
static_assert(offsetof(LobbyEnter, response) == 16 && offsetof(LobbyChatUpdate, state_change) == 24, "lobby");
static_assert(sizeof(APICallCompleted) == 16, "SteamAPICallCompleted_t");
static_assert(sizeof(RichPresenceJoinRequested) == 264, "GameRichPresenceJoinRequested_t");
static_assert(offsetof(ConnectionInfo, addr) == 148 && offsetof(ConnectionInfo, end_reason) == 180, "SteamNetConnectionInfo_t");
static_assert(sizeof(ConnectionInfo) == 696, "SteamNetConnectionInfo_t");
static_assert(offsetof(Message, peer) == 16 && offsetof(Message, channel) == 192, "SteamNetworkingMessage_t");

// X(member, return type, exported symbol, arguments)
#define STEAM_FUNCTIONS(X) \
	X(InitFlat, int, "SteamAPI_InitFlat", (ErrMsg *)) \
	X(IsRunning, bool, "SteamAPI_IsSteamRunning", ()) \
	X(Shutdown, void, "SteamAPI_Shutdown", ()) \
	X(GetPipe, HPipe, "SteamAPI_GetHSteamPipe", ()) \
	X(DispatchInit, void, "SteamAPI_ManualDispatch_Init", ()) \
	X(DispatchRunFrame, void, "SteamAPI_ManualDispatch_RunFrame", (HPipe)) \
	X(DispatchNext, bool, "SteamAPI_ManualDispatch_GetNextCallback", (HPipe, CallbackMsg *)) \
	X(DispatchFree, void, "SteamAPI_ManualDispatch_FreeLastCallback", (HPipe)) \
	X(DispatchResult, bool, "SteamAPI_ManualDispatch_GetAPICallResult", (HPipe, APICall, void *, int, int, bool *)) \
	X(User, void *, "SteamAPI_SteamUser_v023", ()) \
	X(Friends, void *, "SteamAPI_SteamFriends_v018", ()) \
	X(Utils, void *, "SteamAPI_SteamUtils_v011", ()) \
	X(Matchmaking, void *, "SteamAPI_SteamMatchmaking_v009", ()) \
	X(Messages, void *, "SteamAPI_SteamNetworkingMessages_SteamAPI_v002", ()) \
	X(NetUtils, void *, "SteamAPI_SteamNetworkingUtils_SteamAPI_v004", ()) \
	X(GetSteamID, uint64_t, "SteamAPI_ISteamUser_GetSteamID", (void *)) \
	X(LoggedOn, bool, "SteamAPI_ISteamUser_BLoggedOn", (void *)) \
	X(OverlayEnabled, bool, "SteamAPI_ISteamUtils_IsOverlayEnabled", (void *)) \
	X(PersonaName, const char *, "SteamAPI_ISteamFriends_GetPersonaName", (void *)) \
	X(FriendName, const char *, "SteamAPI_ISteamFriends_GetFriendPersonaName", (void *, uint64_t)) \
	X(FriendCount, int, "SteamAPI_ISteamFriends_GetFriendCount", (void *, int)) \
	X(FriendByIndex, uint64_t, "SteamAPI_ISteamFriends_GetFriendByIndex", (void *, int, int)) \
	X(FriendState, int, "SteamAPI_ISteamFriends_GetFriendPersonaState", (void *, uint64_t)) \
	X(InviteDialog, void, "SteamAPI_ISteamFriends_ActivateGameOverlayInviteDialog", (void *, uint64_t)) \
	X(SetPresence, bool, "SteamAPI_ISteamFriends_SetRichPresence", (void *, const char *, const char *)) \
	X(ClearPresence, void, "SteamAPI_ISteamFriends_ClearRichPresence", (void *)) \
	X(CreateLobby, APICall, "SteamAPI_ISteamMatchmaking_CreateLobby", (void *, int, int)) \
	X(JoinLobby, APICall, "SteamAPI_ISteamMatchmaking_JoinLobby", (void *, uint64_t)) \
	X(LeaveLobby, void, "SteamAPI_ISteamMatchmaking_LeaveLobby", (void *, uint64_t)) \
	X(InviteUser, bool, "SteamAPI_ISteamMatchmaking_InviteUserToLobby", (void *, uint64_t, uint64_t)) \
	X(NumMembers, int, "SteamAPI_ISteamMatchmaking_GetNumLobbyMembers", (void *, uint64_t)) \
	X(MemberByIndex, uint64_t, "SteamAPI_ISteamMatchmaking_GetLobbyMemberByIndex", (void *, uint64_t, int)) \
	X(GetLobbyData, const char *, "SteamAPI_ISteamMatchmaking_GetLobbyData", (void *, uint64_t, const char *)) \
	X(SetLobbyData, bool, "SteamAPI_ISteamMatchmaking_SetLobbyData", (void *, uint64_t, const char *, const char *)) \
	X(SetJoinable, bool, "SteamAPI_ISteamMatchmaking_SetLobbyJoinable", (void *, uint64_t, bool)) \
	X(LobbyOwner, uint64_t, "SteamAPI_ISteamMatchmaking_GetLobbyOwner", (void *, uint64_t)) \
	X(Send, int, "SteamAPI_ISteamNetworkingMessages_SendMessageToUser", (void *, const Identity &, const void *, uint32_t, int, int)) \
	X(Receive, int, "SteamAPI_ISteamNetworkingMessages_ReceiveMessagesOnChannel", (void *, int, Message **, int)) \
	X(Accept, bool, "SteamAPI_ISteamNetworkingMessages_AcceptSessionWithUser", (void *, const Identity &)) \
	X(CloseSession, bool, "SteamAPI_ISteamNetworkingMessages_CloseSessionWithUser", (void *, const Identity &)) \
	X(InitRelay, void, "SteamAPI_ISteamNetworkingUtils_InitRelayNetworkAccess", (void *)) \
	X(SetConfigInt, bool, "SteamAPI_ISteamNetworkingUtils_SetGlobalConfigValueInt32", (void *, int, int32_t)) \
	X(SetIdentity, void, "SteamAPI_SteamNetworkingIdentity_SetSteamID64", (Identity *, uint64_t)) \
	X(ReleaseMessage, void, "SteamAPI_SteamNetworkingMessage_t_Release", (Message *))

struct Functions {
#define X(name, ret, symbol, args) ret(*name) args = nullptr;
	STEAM_FUNCTIONS(X)
#undef X
};

} // namespace steam
