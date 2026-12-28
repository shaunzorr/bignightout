#include "steamlite.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include <cstdio>
#include <cstring>
#include <string>

#ifdef _WIN32
#include <windows.h>
#else
#include <cstdlib>
#include <dlfcn.h>
#endif

using namespace godot;

static steam::Functions fn;
static bool library_loaded = false;
static bool in_use = false;

#ifdef _WIN32
static void *load_library(String &r_error) {
	HMODULE self = nullptr;
	GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, (LPCWSTR)(void *)&load_library, &self);
	std::wstring path(32768, L'\0');
	path.resize(GetModuleFileNameW(self, &path[0], (DWORD)path.size()));
	size_t slash = path.find_last_of(L"\\/");
	path = path.substr(0, slash == std::wstring::npos ? 0 : slash + 1) + L"steam_api64.dll";
	HMODULE lib = LoadLibraryW(path.c_str());
	if (!lib) {
		r_error = String("steam_api64.dll could not be loaded (Windows error ") + String::num_int64(GetLastError()) + ")";
	}
	return (void *)lib;
}
static void *find_symbol(void *p_lib, const char *p_name) {
	return (void *)GetProcAddress((HMODULE)p_lib, p_name);
}
static void set_env(const char *p_name, const char *p_value) {
	SetEnvironmentVariableA(p_name, p_value);
	_putenv_s(p_name, p_value);
}
#else
static void *load_library(String &r_error) {
	Dl_info info;
	std::string path;
	if (dladdr((void *)&load_library, &info) && info.dli_fname) {
		path = info.dli_fname;
		path = path.substr(0, path.find_last_of('/') + 1);
	}
	path += "libsteam_api.so";
	void *lib = dlopen(path.c_str(), RTLD_NOW);
	if (!lib) {
		const char *why = dlerror();
		r_error = String("libsteam_api.so could not be loaded: ") + String::utf8(why ? why : "");
	}
	return lib;
}
static void *find_symbol(void *p_lib, const char *p_name) {
	return dlsym(p_lib, p_name);
}
static void set_env(const char *p_name, const char *p_value) {
	setenv(p_name, p_value, 1);
}
#endif

static bool load_functions(String &r_error) {
	if (library_loaded) {
		return true;
	}
	void *lib = load_library(r_error);
	if (!lib) {
		return false;
	}
#define X(name, ret, symbol, args) \
	fn.name = reinterpret_cast<decltype(fn.name)>(find_symbol(lib, symbol)); \
	if (!fn.name) { \
		r_error = "The Steam library has no function " symbol; \
		return false; \
	}
	STEAM_FUNCTIONS(X)
#undef X
	library_loaded = true;
	return true;
}

static steam::Identity make_identity(int64_t p_steam_id) {
	steam::Identity id;
	memset(&id, 0, sizeof(id));
	fn.SetIdentity(&id, (uint64_t)p_steam_id);
	return id;
}

static int64_t identity_steam_id(const steam::Identity &p_id) {
	if (p_id.type != steam::IDENTITY_STEAM_ID) {
		return 0;
	}
	uint64_t id;
	memcpy(&id, p_id.data, sizeof(id));
	return (int64_t)id;
}

static String from_utf8(const char *p_text) {
	return p_text ? String::utf8(p_text) : String();
}

template <typename T>
static bool read_param(const steam::CallbackMsg &p_msg, T &r_out) {
	if (!p_msg.param || p_msg.param_size < (int)sizeof(T)) {
		return false;
	}
	memcpy(&r_out, p_msg.param, sizeof(T));
	return true;
}

SteamLite::~SteamLite() {
	shutdown();
}

String SteamLite::init(int64_t p_app_id) {
	if (ready) {
		return String();
	}
	if (in_use) {
		return "Steam is already in use";
	}
	String error;
	if (!load_functions(error)) {
		return error;
	}
	char app[32];
	snprintf(app, sizeof(app), "%lld", (long long)p_app_id);
	set_env("SteamAppId", app);
	set_env("SteamGameId", app);

	steam::ErrMsg message;
	memset(&message, 0, sizeof(message));
	int result = fn.InitFlat(&message);
	message[sizeof(message) - 1] = 0;
	if (result != 0) {
		if (result == 2 || !fn.IsRunning()) {
			return "Steam is not running";
		}
		if (result == 3) {
			return "The Steam client is out of date";
		}
		error = from_utf8(message);
		return error.is_empty() ? String("Steam did not start") : error;
	}
	fn.DispatchInit();
	pipe = fn.GetPipe();
	user = fn.User();
	friends = fn.Friends();
	utils = fn.Utils();
	matchmaking = fn.Matchmaking();
	messages = fn.Messages();
	net_utils = fn.NetUtils();
	if (!pipe || !user || !friends || !utils || !matchmaking || !messages || !net_utils) {
		fn.Shutdown();
		return "The Steam client is out of date";
	}
	ready = true;
	in_use = true;
	fn.SetConfigInt(net_utils, steam::CONFIG_SEND_BUFFER_SIZE, 4 * 1024 * 1024);
	fn.InitRelay(net_utils);
	return String();
}

void SteamLite::shutdown() {
	if (!ready) {
		return;
	}
	ready = false;
	in_use = false;
	create_call = join_call = 0;
	events.clear();
	fn.Shutdown();
}

void SteamLite::push(const char *p_name, const Array &p_args) {
	events.push_back({ StringName(p_name), p_args });
}

void SteamLite::run_callbacks() {
	if (!ready) {
		return;
	}
	fn.DispatchRunFrame(pipe);
	steam::CallbackMsg msg;
	while (fn.DispatchNext(pipe, &msg)) {
		on_callback(msg);
		fn.DispatchFree(pipe);
	}
	// Emit after the loop: a handler can call shutdown() or drop the last reference.
	Ref<SteamLite> keep(this);
	std::vector<Event> pending;
	pending.swap(events);
	for (const Event &e : pending) {
		Array args;
		args.push_back(e.name);
		args.append_array(e.args);
		callv("emit_signal", args);
	}
}

void SteamLite::on_call_result(const steam::APICallCompleted &p_done) {
	bool failed = false;
	if (create_call != 0 && p_done.call == create_call) {
		create_call = 0;
		steam::LobbyCreated data = {};
		bool ok = p_done.callback == steam::LobbyCreated::ID && fn.DispatchResult(pipe, p_done.call, &data, sizeof(data), steam::LobbyCreated::ID, &failed);
		// 2 = k_EResultFail
		push("lobby_created", Array::make(ok && !failed ? (int64_t)data.result : (int64_t)2, (int64_t)data.lobby));
	} else if (join_call != 0 && p_done.call == join_call) {
		join_call = 0;
		steam::LobbyEnter data = {};
		bool ok = p_done.callback == steam::LobbyEnter::ID && fn.DispatchResult(pipe, p_done.call, &data, sizeof(data), steam::LobbyEnter::ID, &failed);
		// 5 = k_EChatRoomEnterResponseError
		push("lobby_entered", Array::make(join_id, ok && !failed ? (int64_t)data.response : (int64_t)5));
	}
}

void SteamLite::on_callback(const steam::CallbackMsg &p_msg) {
	switch (p_msg.id) {
		case steam::APICallCompleted::ID: {
			steam::APICallCompleted d;
			if (read_param(p_msg, d)) {
				on_call_result(d);
			}
		} break;
		case steam::GameLobbyJoinRequested::ID: {
			steam::GameLobbyJoinRequested d;
			if (read_param(p_msg, d)) {
				push("join_requested", Array::make((int64_t)d.lobby, (int64_t)d.friend_id));
			}
		} break;
		case steam::RichPresenceJoinRequested::ID: {
			steam::RichPresenceJoinRequested d;
			if (read_param(p_msg, d)) {
				d.connect[sizeof(d.connect) - 1] = 0;
				push("presence_join_requested", Array::make(from_utf8(d.connect), (int64_t)d.friend_id));
			}
		} break;
		case steam::LobbyChatUpdate::ID: {
			steam::LobbyChatUpdate d;
			if (read_param(p_msg, d)) {
				push("lobby_chat_update", Array::make((int64_t)d.lobby, (int64_t)d.user_changed, (int64_t)d.state_change));
			}
		} break;
		case steam::SessionRequest::ID: {
			steam::SessionRequest d;
			if (read_param(p_msg, d)) {
				push("session_request", Array::make(identity_steam_id(d.remote)));
			}
		} break;
		case steam::SessionFailed::ID: {
			steam::SessionFailed d;
			if (read_param(p_msg, d)) {
				d.info.end_debug[sizeof(d.info.end_debug) - 1] = 0;
				push("session_failed", Array::make(identity_steam_id(d.info.remote), (int64_t)d.info.end_reason, from_utf8(d.info.end_debug)));
			}
		} break;
	}
}

int64_t SteamLite::get_steam_id() const {
	return ready ? (int64_t)fn.GetSteamID(user) : 0;
}

bool SteamLite::is_logged_on() const {
	return ready && fn.LoggedOn(user);
}

bool SteamLite::is_overlay_enabled() const {
	return ready && fn.OverlayEnabled(utils);
}

String SteamLite::get_persona_name(int64_t p_steam_id) const {
	if (!ready) {
		return String();
	}
	if (p_steam_id == 0 || p_steam_id == get_steam_id()) {
		return from_utf8(fn.PersonaName(friends));
	}
	return from_utf8(fn.FriendName(friends, (uint64_t)p_steam_id));
}

Array SteamLite::get_online_friends() const {
	Array out;
	if (!ready) {
		return out;
	}
	int count = fn.FriendCount(friends, steam::FRIEND_FLAG_IMMEDIATE);
	for (int i = 0; i < count; i++) {
		uint64_t id = fn.FriendByIndex(friends, i, steam::FRIEND_FLAG_IMMEDIATE);
		if (id == 0 || fn.FriendState(friends, id) == 0) {
			continue;
		}
		Dictionary d;
		d["id"] = (int64_t)id;
		d["name"] = from_utf8(fn.FriendName(friends, id));
		out.push_back(d);
	}
	return out;
}

void SteamLite::create_lobby(int64_t p_max_members) {
	if (ready) {
		create_call = fn.CreateLobby(matchmaking, steam::LOBBY_FRIENDS_ONLY, (int)p_max_members);
	}
}

void SteamLite::join_lobby(int64_t p_lobby) {
	if (ready) {
		join_id = p_lobby;
		join_call = fn.JoinLobby(matchmaking, (uint64_t)p_lobby);
	}
}

void SteamLite::leave_lobby(int64_t p_lobby) {
	if (ready) {
		fn.LeaveLobby(matchmaking, (uint64_t)p_lobby);
	}
}

bool SteamLite::set_lobby_data(int64_t p_lobby, const String &p_key, const String &p_value) {
	return ready && fn.SetLobbyData(matchmaking, (uint64_t)p_lobby, p_key.utf8().get_data(), p_value.utf8().get_data());
}

String SteamLite::get_lobby_data(int64_t p_lobby, const String &p_key) const {
	return ready ? from_utf8(fn.GetLobbyData(matchmaking, (uint64_t)p_lobby, p_key.utf8().get_data())) : String();
}

int64_t SteamLite::get_lobby_owner(int64_t p_lobby) const {
	return ready ? (int64_t)fn.LobbyOwner(matchmaking, (uint64_t)p_lobby) : 0;
}

Array SteamLite::get_lobby_members(int64_t p_lobby) const {
	Array out;
	if (ready) {
		int count = fn.NumMembers(matchmaking, (uint64_t)p_lobby);
		for (int i = 0; i < count; i++) {
			out.push_back((int64_t)fn.MemberByIndex(matchmaking, (uint64_t)p_lobby, i));
		}
	}
	return out;
}

bool SteamLite::set_lobby_joinable(int64_t p_lobby, bool p_on) {
	return ready && fn.SetJoinable(matchmaking, (uint64_t)p_lobby, p_on);
}

void SteamLite::invite_dialog(int64_t p_lobby) {
	if (ready) {
		fn.InviteDialog(friends, (uint64_t)p_lobby);
	}
}

bool SteamLite::invite_user(int64_t p_lobby, int64_t p_steam_id) {
	return ready && fn.InviteUser(matchmaking, (uint64_t)p_lobby, (uint64_t)p_steam_id);
}

bool SteamLite::set_rich_presence(const String &p_key, const String &p_value) {
	return ready && fn.SetPresence(friends, p_key.utf8().get_data(), p_value.utf8().get_data());
}

void SteamLite::clear_rich_presence() {
	if (ready) {
		fn.ClearPresence(friends);
	}
}

int64_t SteamLite::send_message(int64_t p_steam_id, const PackedByteArray &p_data, int64_t p_flags, int64_t p_channel) {
	if (!ready || p_steam_id == 0) {
		return 3; // k_EResultNoConnection
	}
	steam::Identity id = make_identity(p_steam_id);
	return fn.Send(messages, id, p_data.ptr(), (uint32_t)p_data.size(), (int)p_flags, (int)p_channel);
}

Array SteamLite::receive_messages(int64_t p_channel, int64_t p_max) {
	Array out;
	if (!ready) {
		return out;
	}
	steam::Message *batch[64];
	while (out.size() < p_max) {
		int want = (int)MIN((int64_t)64, p_max - out.size());
		int count = fn.Receive(messages, (int)p_channel, batch, want);
		for (int i = 0; i < count; i++) {
			PackedByteArray bytes;
			if (batch[i]->size > 0 && batch[i]->data) {
				bytes.resize(batch[i]->size);
				memcpy(bytes.ptrw(), batch[i]->data, batch[i]->size);
			}
			out.push_back(Array::make(identity_steam_id(batch[i]->peer), bytes));
			fn.ReleaseMessage(batch[i]);
		}
		if (count < want) {
			break;
		}
	}
	return out;
}

bool SteamLite::accept_session(int64_t p_steam_id) {
	return ready && fn.Accept(messages, make_identity(p_steam_id));
}

bool SteamLite::close_session(int64_t p_steam_id) {
	return ready && fn.CloseSession(messages, make_identity(p_steam_id));
}

void SteamLite::_bind_methods() {
	ClassDB::bind_method(D_METHOD("init", "app_id"), &SteamLite::init);
	ClassDB::bind_method(D_METHOD("shutdown"), &SteamLite::shutdown);
	ClassDB::bind_method(D_METHOD("is_ready"), &SteamLite::is_ready);
	ClassDB::bind_method(D_METHOD("run_callbacks"), &SteamLite::run_callbacks);
	ClassDB::bind_method(D_METHOD("get_steam_id"), &SteamLite::get_steam_id);
	ClassDB::bind_method(D_METHOD("is_logged_on"), &SteamLite::is_logged_on);
	ClassDB::bind_method(D_METHOD("is_overlay_enabled"), &SteamLite::is_overlay_enabled);
	ClassDB::bind_method(D_METHOD("get_persona_name", "steam_id"), &SteamLite::get_persona_name);
	ClassDB::bind_method(D_METHOD("get_online_friends"), &SteamLite::get_online_friends);
	ClassDB::bind_method(D_METHOD("create_lobby", "max_members"), &SteamLite::create_lobby);
	ClassDB::bind_method(D_METHOD("join_lobby", "lobby"), &SteamLite::join_lobby);
	ClassDB::bind_method(D_METHOD("leave_lobby", "lobby"), &SteamLite::leave_lobby);
	ClassDB::bind_method(D_METHOD("set_lobby_data", "lobby", "key", "value"), &SteamLite::set_lobby_data);
	ClassDB::bind_method(D_METHOD("get_lobby_data", "lobby", "key"), &SteamLite::get_lobby_data);
	ClassDB::bind_method(D_METHOD("get_lobby_owner", "lobby"), &SteamLite::get_lobby_owner);
	ClassDB::bind_method(D_METHOD("get_lobby_members", "lobby"), &SteamLite::get_lobby_members);
	ClassDB::bind_method(D_METHOD("set_lobby_joinable", "lobby", "on"), &SteamLite::set_lobby_joinable);
	ClassDB::bind_method(D_METHOD("invite_dialog", "lobby"), &SteamLite::invite_dialog);
	ClassDB::bind_method(D_METHOD("invite_user", "lobby", "steam_id"), &SteamLite::invite_user);
	ClassDB::bind_method(D_METHOD("set_rich_presence", "key", "value"), &SteamLite::set_rich_presence);
	ClassDB::bind_method(D_METHOD("clear_rich_presence"), &SteamLite::clear_rich_presence);
	ClassDB::bind_method(D_METHOD("send_message", "steam_id", "data", "flags", "channel"), &SteamLite::send_message);
	ClassDB::bind_method(D_METHOD("receive_messages", "channel", "max"), &SteamLite::receive_messages);
	ClassDB::bind_method(D_METHOD("accept_session", "steam_id"), &SteamLite::accept_session);
	ClassDB::bind_method(D_METHOD("close_session", "steam_id"), &SteamLite::close_session);

	ADD_SIGNAL(MethodInfo("lobby_created", PropertyInfo(Variant::INT, "result"), PropertyInfo(Variant::INT, "lobby")));
	ADD_SIGNAL(MethodInfo("lobby_entered", PropertyInfo(Variant::INT, "lobby"), PropertyInfo(Variant::INT, "response")));
	ADD_SIGNAL(MethodInfo("lobby_chat_update", PropertyInfo(Variant::INT, "lobby"), PropertyInfo(Variant::INT, "steam_id"), PropertyInfo(Variant::INT, "change")));
	ADD_SIGNAL(MethodInfo("join_requested", PropertyInfo(Variant::INT, "lobby"), PropertyInfo(Variant::INT, "friend_id")));
	ADD_SIGNAL(MethodInfo("presence_join_requested", PropertyInfo(Variant::STRING, "connect"), PropertyInfo(Variant::INT, "friend_id")));
	ADD_SIGNAL(MethodInfo("session_request", PropertyInfo(Variant::INT, "steam_id")));
	ADD_SIGNAL(MethodInfo("session_failed", PropertyInfo(Variant::INT, "steam_id"), PropertyInfo(Variant::INT, "reason"), PropertyInfo(Variant::STRING, "debug")));
}

static void initialize(ModuleInitializationLevel p_level) {
	if (p_level == MODULE_INITIALIZATION_LEVEL_SCENE) {
		GDREGISTER_CLASS(SteamLite);
	}
}

static void uninitialize(ModuleInitializationLevel p_level) {}

extern "C" GDExtensionBool GDE_EXPORT steamlite_init(GDExtensionInterfaceGetProcAddress p_get_proc, GDExtensionClassLibraryPtr p_library, GDExtensionInitialization *r_init) {
	GDExtensionBinding::InitObject init_obj(p_get_proc, p_library, r_init);
	init_obj.register_initializer(initialize);
	init_obj.register_terminator(uninitialize);
	init_obj.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init_obj.init();
}
