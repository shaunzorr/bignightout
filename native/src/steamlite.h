#pragma once
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <vector>

#include "steam_abi.h"

// Small wrapper around the Steam flat API. Only one instance can be initialised at a time.
// Every method is safe to call when Steam is not running.
class SteamLite : public godot::RefCounted {
	GDCLASS(SteamLite, godot::RefCounted)

	bool ready = false;
	steam::HPipe pipe = 0;
	void *user = nullptr, *friends = nullptr, *utils = nullptr;
	void *matchmaking = nullptr, *messages = nullptr, *net_utils = nullptr;
	steam::APICall create_call = 0, join_call = 0;
	int64_t join_id = 0;

	struct Event {
		godot::StringName name;
		godot::Array args;
	};
	std::vector<Event> events;

	void push(const char *p_name, const godot::Array &p_args);
	void on_call_result(const steam::APICallCompleted &p_done);
	void on_callback(const steam::CallbackMsg &p_msg);

protected:
	static void _bind_methods();

public:
	~SteamLite();

	godot::String init(int64_t p_app_id); // "" = success, else the reason
	void shutdown();
	bool is_ready() const { return ready; }
	void run_callbacks();

	int64_t get_steam_id() const;
	bool is_logged_on() const;
	bool is_overlay_enabled() const;
	godot::String get_persona_name(int64_t p_steam_id) const;
	godot::Array get_online_friends() const; // [{id, name}]

	void create_lobby(int64_t p_max_members);
	void join_lobby(int64_t p_lobby);
	void leave_lobby(int64_t p_lobby);
	bool set_lobby_data(int64_t p_lobby, const godot::String &p_key, const godot::String &p_value);
	godot::String get_lobby_data(int64_t p_lobby, const godot::String &p_key) const;
	int64_t get_lobby_owner(int64_t p_lobby) const;
	godot::Array get_lobby_members(int64_t p_lobby) const;
	bool set_lobby_joinable(int64_t p_lobby, bool p_on);
	void invite_dialog(int64_t p_lobby);
	bool invite_user(int64_t p_lobby, int64_t p_steam_id);
	bool set_rich_presence(const godot::String &p_key, const godot::String &p_value);
	void clear_rich_presence();

	int64_t send_message(int64_t p_steam_id, const godot::PackedByteArray &p_data, int64_t p_flags, int64_t p_channel); // EResult, 1 = OK
	godot::Array receive_messages(int64_t p_channel, int64_t p_max); // [[steam_id, bytes], ...]
	bool accept_session(int64_t p_steam_id);
	bool close_session(int64_t p_steam_id);
};
