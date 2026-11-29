#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <eos_sdk.h>
#include <eos_connect.h>
#include <eos_lobby.h>
#include <eos_p2p.h>
#include <deque>
#include <initializer_list>
#include <string>
#include <unordered_set>

namespace godot {

// Main-thread bridge. Gameplay serialization and Godot peer IDs live in GDScript.
// No Epic Account Services, identity-provider tokens, or account UI are used.
class DownstackEOS : public RefCounted {
    GDCLASS(DownstackEOS, RefCounted)

    struct Event {
        StringName name;
        Array args;
    };
    EOS_HPlatform platform = nullptr;
    EOS_HConnect connect_handle = nullptr;
    EOS_HLobby lobby_handle = nullptr;
    EOS_HP2P p2p_handle = nullptr;
    EOS_HLobbySearch search_handle = nullptr;
    EOS_HLobbyDetails joining_details = nullptr;
    EOS_ProductUserId local_user = nullptr;
    EOS_ProductUserId host_user = nullptr;
    EOS_P2P_SocketId socket_id{};
    EOS_NotificationId auth_expiration = EOS_INVALID_NOTIFICATIONID;
    EOS_NotificationId login_status = EOS_INVALID_NOTIFICATIONID;
    EOS_NotificationId lobby_update = EOS_INVALID_NOTIFICATIONID;
    EOS_NotificationId lobby_member_status = EOS_INVALID_NOTIFICATIONID;
    EOS_NotificationId connection_request = EOS_INVALID_NOTIFICATIONID;
    EOS_NotificationId connection_closed = EOS_INVALID_NOTIFICATIONID;
    EOS_NotificationId incoming_queue_full = EOS_INVALID_NOTIFICATIONID;
    std::deque<Event> events;
    std::unordered_set<std::string> member_ids;
    std::unordered_set<std::string> departed_ids;
    String requested_room;
    String room_code;
    String display_name;
    uint64_t deadline_ms = 0;
    bool registered_sdk = false;
    bool dispatching = false;
    bool close_requested = false;
    bool failed_state = false;
    bool login_in_flight = false;
    bool room_in_flight = false;
    bool renewing = false;

    static String user_id(EOS_ProductUserId id);
    static bool valid_room_code(const String &code);
    void queue(const StringName &name, std::initializer_list<Variant> args = {});
    void fail(const String &message);
    void fail_result(const char *operation, EOS_EResult result);
    void connect_login(bool renewal);
    void login_complete(EOS_ProductUserId id);
    bool install_notifications();
    bool refresh_members(bool initial = false);
    bool validate_details(EOS_HLobbyDetails details, bool joining);
    bool is_member(EOS_ProductUserId id) const;
    void release_search();
    void receive_packets();
    void close_now();
    void finish_room(const char *id);

protected:
    static void _bind_methods();

public:
    // Called once by the GDExtension scene-level teardown, never per room.
    static void shutdown_sdk();
    DownstackEOS();
    ~DownstackEOS();
    int64_t initialize(const Dictionary &config, const String &cache_path);
    int64_t login_guest(const String &name);
    int64_t create_room(const String &code);
    int64_t join_room(const String &code);
    int64_t send_packet(const String &peer_uid, const PackedByteArray &data, int64_t channel, bool reliable);
    void close();
    void tick();
    String get_local_user_id() const;
    String get_host_user_id() const;
    PackedStringArray get_members() const;
};

} // namespace godot
