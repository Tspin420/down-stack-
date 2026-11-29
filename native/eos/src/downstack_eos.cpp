#include "downstack_eos.h"

#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/classes/global_constants.hpp>
#include <eos_init.h>
#include <algorithm>
#include <cstring>
#include <vector>

namespace godot {
namespace {
// EOS requires a single initialization for the process. Multiple bridge objects
// may coexist briefly while an old network session is being removed.
unsigned sdk_users = 0;
bool sdk_owned = false;
bool sdk_initialized = false;
bool sdk_shutdown = false;
constexpr char BUCKET[] = "downstack-p8";
constexpr uint32_t MAX_MEMBERS = 13;
constexpr uint32_t MAX_PACKET_BYTES = 1170;
constexpr unsigned MAX_PACKETS_PER_TICK = 256;
constexpr size_t MAX_EVENTS = 512;
constexpr uint64_t OPERATION_TIMEOUT_MS = 30000;
uint64_t now_ms() { return Time::get_singleton()->get_ticks_msec(); }
std::string utf8(const String &s) { return std::string(s.utf8().get_data()); }
}

void DownstackEOS::_bind_methods() {
    ClassDB::bind_method(D_METHOD("initialize", "config", "cache_path"), &DownstackEOS::initialize);
    ClassDB::bind_method(D_METHOD("login_guest", "display_name"), &DownstackEOS::login_guest);
    ClassDB::bind_method(D_METHOD("create_room", "code"), &DownstackEOS::create_room);
    ClassDB::bind_method(D_METHOD("join_room", "code"), &DownstackEOS::join_room);
    ClassDB::bind_method(D_METHOD("send_packet", "peer_uid", "data", "channel", "reliable"), &DownstackEOS::send_packet);
    ClassDB::bind_method(D_METHOD("close"), &DownstackEOS::close);
    ClassDB::bind_method(D_METHOD("tick"), &DownstackEOS::tick);
    ClassDB::bind_method(D_METHOD("get_local_user_id"), &DownstackEOS::get_local_user_id);
    ClassDB::bind_method(D_METHOD("get_host_user_id"), &DownstackEOS::get_host_user_id);
    ClassDB::bind_method(D_METHOD("get_members"), &DownstackEOS::get_members);
    ADD_SIGNAL(MethodInfo("authenticated"));
    ADD_SIGNAL(MethodInfo("status_changed", PropertyInfo(Variant::STRING, "message")));
    ADD_SIGNAL(MethodInfo("room_ready", PropertyInfo(Variant::STRING, "code"), PropertyInfo(Variant::STRING, "host_uid")));
    ADD_SIGNAL(MethodInfo("room_members_changed", PropertyInfo(Variant::PACKED_STRING_ARRAY, "members")));
    ADD_SIGNAL(MethodInfo("packet_received", PropertyInfo(Variant::STRING, "sender"), PropertyInfo(Variant::PACKED_BYTE_ARRAY, "data"), PropertyInfo(Variant::INT, "channel")));
    ADD_SIGNAL(MethodInfo("connection_closed", PropertyInfo(Variant::STRING, "sender")));
    ADD_SIGNAL(MethodInfo("failed", PropertyInfo(Variant::STRING, "message")));
}

DownstackEOS::DownstackEOS() {
    socket_id.ApiVersion = EOS_P2P_SOCKETID_API_LATEST;
    std::strcpy(socket_id.SocketName, "Downstack8");
}
DownstackEOS::~DownstackEOS() { close_now(); }

String DownstackEOS::user_id(EOS_ProductUserId id) {
    if (!id || !EOS_ProductUserId_IsValid(id)) return {};
    char buffer[EOS_PRODUCTUSERID_MAX_LENGTH + 1]{};
    int32_t size = sizeof(buffer);
    return EOS_ProductUserId_ToString(id, buffer, &size) == EOS_EResult::EOS_Success ? String(buffer) : String();
}
bool DownstackEOS::valid_room_code(const String &code) {
    if (code.length() != 16 || !code.begins_with("DS8-")) return false;
    for (int i = 4; i < code.length(); ++i) {
        const char32_t c = code[i];
        if (!((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9'))) return false;
    }
    return true;
}
void DownstackEOS::queue(const StringName &name, std::initializer_list<Variant> args) {
    if (close_requested || (failed_state && name != StringName("failed"))) return;
    if (events.size() >= MAX_EVENTS) {
        fail("Online event queue overflowed. Please reconnect.");
        return;
    }
    Event event;
    event.name = name;
    for (const auto &arg : args) event.args.push_back(arg);
    events.push_back(std::move(event));
}
void DownstackEOS::fail(const String &message) {
    if (failed_state || close_requested) return;
    failed_state = true;
    login_in_flight = false;
    room_in_flight = false;
    deadline_ms = 0;
    events.clear();
    queue("failed", {message});
}
void DownstackEOS::fail_result(const char *operation, EOS_EResult result) {
    // Only enum names are surfaced. Never log credentials, tokens, HTTP bodies,
    // or the SDK's verbose output.
    fail(String(operation) + " (" + String(EOS_EResult_ToString(result)) + ").");
}

int64_t DownstackEOS::initialize(const Dictionary &config, const String &cache_path) {
    if (sdk_shutdown) return ERR_UNAVAILABLE;
    if (dispatching || platform || registered_sdk) return ERR_ALREADY_IN_USE;
    for (const char *key : {"product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"}) {
        if (!config.has(key) || config[key].get_type() != Variant::STRING || String(config[key]).is_empty()) return ERR_UNCONFIGURED;
    }
    if (!cache_path.is_absolute_path()) return ERR_INVALID_PARAMETER;
    close_requested = false;
    failed_state = false;
    if (!sdk_initialized) {
        EOS_InitializeOptions init{};
        init.ApiVersion = EOS_INITIALIZE_API_LATEST;
        init.ProductName = "Downstack";
        init.ProductVersion = "0.9.2-eos";
        const auto result = EOS_Initialize(&init);
        if (result != EOS_EResult::EOS_Success && result != EOS_EResult::EOS_AlreadyConfigured) return ERR_CANT_CREATE;
        sdk_owned = result == EOS_EResult::EOS_Success;
        sdk_initialized = true;
    }
    ++sdk_users;
    registered_sdk = true;
    const auto product = String(config["product_id"]).utf8();
    const auto sandbox = String(config["sandbox_id"]).utf8();
    const auto deployment = String(config["deployment_id"]).utf8();
    const auto client = String(config["client_id"]).utf8();
    const auto secret = String(config["client_secret"]).utf8();
    const auto cache = cache_path.utf8();
    EOS_Platform_Options options{};
    options.ApiVersion = EOS_PLATFORM_OPTIONS_API_LATEST;
    options.ProductId = product.get_data();
    options.SandboxId = sandbox.get_data();
    options.DeploymentId = deployment.get_data();
    options.ClientCredentials.ClientId = client.get_data();
    options.ClientCredentials.ClientSecret = secret.get_data();
    options.bIsServer = EOS_FALSE;
    options.Flags = EOS_PF_DISABLE_OVERLAY | EOS_PF_DISABLE_SOCIAL_OVERLAY;
    options.CacheDirectory = cache.get_data();
    options.TickBudgetInMilliseconds = 3;
    platform = EOS_Platform_Create(&options);
    if (!platform) { close_now(); return ERR_CANT_CREATE; }
    connect_handle = EOS_Platform_GetConnectInterface(platform);
    lobby_handle = EOS_Platform_GetLobbyInterface(platform);
    p2p_handle = EOS_Platform_GetP2PInterface(platform);
    if (!connect_handle || !lobby_handle || !p2p_handle) { close_now(); return ERR_CANT_CREATE; }
    EOS_P2P_SetRelayControlOptions relay{};
    relay.ApiVersion = EOS_P2P_SETRELAYCONTROL_API_LATEST;
    relay.RelayControl = config.get("force_relays", false) == Variant(true)
        ? EOS_ERelayControl::EOS_RC_ForceRelays : EOS_ERelayControl::EOS_RC_AllowRelays;
    if (EOS_P2P_SetRelayControl(p2p_handle, &relay) != EOS_EResult::EOS_Success) { close_now(); return ERR_CANT_CREATE; }
    EOS_P2P_SetPacketQueueSizeOptions limits{};
    limits.ApiVersion = EOS_P2P_SETPACKETQUEUESIZE_API_LATEST;
    limits.IncomingPacketQueueMaxSizeBytes = 1024 * 1024;
    limits.OutgoingPacketQueueMaxSizeBytes = 1024 * 1024;
    if (EOS_P2P_SetPacketQueueSize(p2p_handle, &limits) != EOS_EResult::EOS_Success) { close_now(); return ERR_CANT_CREATE; }
    return OK;
}

int64_t DownstackEOS::login_guest(const String &name) {
    if (!platform || close_requested || failed_state) return ERR_UNCONFIGURED;
    if (login_in_flight || local_user) return ERR_ALREADY_IN_USE;
    display_name = name.strip_edges().substr(0, 20);
    if (display_name.is_empty()) display_name = "Player";
    // SDK display names have a UTF-8 byte cap, not a Unicode code-point cap.
    while (display_name.utf8().length() > EOS_CONNECT_USERLOGININFO_DISPLAYNAME_MAX_LENGTH) display_name = display_name.substr(0, display_name.length() - 1);
    login_in_flight = true;
    deadline_ms = now_ms() + OPERATION_TIMEOUT_MS;
    queue("status_changed", {"Connecting as a guest…"});
    EOS_Connect_CreateDeviceIdOptions options{};
    options.ApiVersion = EOS_CONNECT_CREATEDEVICEID_API_LATEST;
#ifdef _WIN32
    options.DeviceModel = "PC Windows";
#else
    options.DeviceModel = "PC Linux";
#endif
    EOS_Connect_CreateDeviceId(connect_handle, &options, this, [](const EOS_Connect_CreateDeviceIdCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (self->close_requested || self->failed_state) return;
        if (data->ResultCode != EOS_EResult::EOS_Success && data->ResultCode != EOS_EResult::EOS_DuplicateNotAllowed) {
            self->fail_result("Guest sign-in could not start", data->ResultCode); return;
        }
        self->connect_login(false);
    });
    return OK;
}

void DownstackEOS::connect_login(bool renewal) {
    renewing = renewal;
    login_in_flight = true;
    deadline_ms = now_ms() + OPERATION_TIMEOUT_MS;
    EOS_Connect_Credentials credentials{};
    credentials.ApiVersion = EOS_CONNECT_CREDENTIALS_API_LATEST;
    credentials.Type = EOS_EExternalCredentialType::EOS_ECT_DEVICEID_ACCESS_TOKEN;
    // Device ID credentials are managed locally by the EOS SDK; no token string.
    credentials.Token = nullptr;
    const auto name = display_name.utf8();
    EOS_Connect_UserLoginInfo info{};
    info.ApiVersion = EOS_CONNECT_USERLOGININFO_API_LATEST;
    info.DisplayName = name.get_data();
    EOS_Connect_LoginOptions options{};
    options.ApiVersion = EOS_CONNECT_LOGIN_API_LATEST;
    options.Credentials = &credentials;
    options.UserLoginInfo = &info;
    EOS_Connect_Login(connect_handle, &options, this, [](const EOS_Connect_LoginCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (self->close_requested || self->failed_state) return;
        if (data->ResultCode == EOS_EResult::EOS_Success) { self->login_complete(data->LocalUserId); return; }
        if (data->ResultCode == EOS_EResult::EOS_InvalidUser && data->ContinuanceToken && !self->renewing) {
            EOS_Connect_CreateUserOptions create{};
            create.ApiVersion = EOS_CONNECT_CREATEUSER_API_LATEST;
            create.ContinuanceToken = data->ContinuanceToken;
            EOS_Connect_CreateUser(self->connect_handle, &create, self, [](const EOS_Connect_CreateUserCallbackInfo *created) {
                auto *bridge = static_cast<DownstackEOS *>(created->ClientData);
                if (bridge->close_requested || bridge->failed_state) return;
                if (created->ResultCode == EOS_EResult::EOS_Success) bridge->login_complete(created->LocalUserId);
                else bridge->fail_result("Guest sign-in failed", created->ResultCode);
            });
            return;
        }
        self->fail_result(self->renewing ? "Guest session could not be renewed" : "Guest sign-in failed", data->ResultCode);
    });
}

void DownstackEOS::login_complete(EOS_ProductUserId id) {
    if (!id || !EOS_ProductUserId_IsValid(id)) { fail("Guest sign-in returned an invalid player ID."); return; }
    if (renewing && local_user != id) { fail("Guest identity changed. Rejoin the room."); return; }
    local_user = id;
    login_in_flight = false;
    deadline_ms = 0;
    if (renewing) { renewing = false; return; }
    if (!install_notifications()) { fail("Online notifications could not start."); return; }
    queue("authenticated");
}

bool DownstackEOS::install_notifications() {
    EOS_Connect_AddNotifyAuthExpirationOptions expiration{};
    expiration.ApiVersion = EOS_CONNECT_ADDNOTIFYAUTHEXPIRATION_API_LATEST;
    auth_expiration = EOS_Connect_AddNotifyAuthExpiration(connect_handle, &expiration, this, [](const EOS_Connect_AuthExpirationCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (!self->close_requested && !self->failed_state && data->LocalUserId == self->local_user && !self->login_in_flight) self->connect_login(true);
    });
    EOS_Connect_AddNotifyLoginStatusChangedOptions status{};
    status.ApiVersion = EOS_CONNECT_ADDNOTIFYLOGINSTATUSCHANGED_API_LATEST;
    login_status = EOS_Connect_AddNotifyLoginStatusChanged(connect_handle, &status, this, [](const EOS_Connect_LoginStatusChangedCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (data->LocalUserId == self->local_user && data->CurrentStatus == EOS_ELoginStatus::EOS_LS_NotLoggedIn) self->fail("Guest session ended. Please reconnect.");
    });
    EOS_Lobby_AddNotifyLobbyUpdateReceivedOptions update{};
    update.ApiVersion = EOS_LOBBY_ADDNOTIFYLOBBYUPDATERECEIVED_API_LATEST;
    lobby_update = EOS_Lobby_AddNotifyLobbyUpdateReceived(lobby_handle, &update, this, [](const EOS_Lobby_LobbyUpdateReceivedCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (!self->close_requested && !self->failed_state && !self->room_code.is_empty() && self->room_code == String(data->LobbyId)) self->refresh_members();
    });
    EOS_Lobby_AddNotifyLobbyMemberStatusReceivedOptions member{};
    member.ApiVersion = EOS_LOBBY_ADDNOTIFYLOBBYMEMBERSTATUSRECEIVED_API_LATEST;
    lobby_member_status = EOS_Lobby_AddNotifyLobbyMemberStatusReceived(lobby_handle, &member, this, [](const EOS_Lobby_LobbyMemberStatusReceivedCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (self->close_requested || self->failed_state || self->room_code.is_empty() || self->room_code != String(data->LobbyId)) return;
        if (data->CurrentStatus == EOS_ELobbyMemberStatus::EOS_LMS_JOINED) {
            self->departed_ids.erase(utf8(user_id(data->TargetUserId)));
            self->refresh_members();
        } else if (data->CurrentStatus == EOS_ELobbyMemberStatus::EOS_LMS_PROMOTED) {
            self->fail("The host changed. Please create a new room.");
        } else {
            // EOS status is authoritative even when a copied details handle is stale.
            if (data->TargetUserId == self->local_user) { self->fail("You left the online room or the room was closed."); return; }
            if (data->TargetUserId == self->host_user) { self->fail("Host disconnected. The match has ended."); return; }
            const auto id = utf8(user_id(data->TargetUserId));
            if (self->departed_ids.size() >= 512) { self->fail("Room activity limit reached. Please create a new room."); return; }
            self->departed_ids.insert(id);
            if (self->member_ids.erase(id)) {
                EOS_P2P_CloseConnectionOptions close{};
                close.ApiVersion = EOS_P2P_CLOSECONNECTION_API_LATEST;
                close.LocalUserId = self->local_user;
                close.RemoteUserId = data->TargetUserId;
                close.SocketId = &self->socket_id;
                EOS_P2P_CloseConnection(self->p2p_handle, &close);
                self->queue("room_members_changed", {self->get_members()});
            }
        }
    });
    EOS_P2P_AddNotifyPeerConnectionRequestOptions request{};
    request.ApiVersion = EOS_P2P_ADDNOTIFYPEERCONNECTIONREQUEST_API_LATEST;
    request.LocalUserId = local_user;
    request.SocketId = nullptr; // Room-specific socket is assigned after lobby admission.
    connection_request = EOS_P2P_AddNotifyPeerConnectionRequest(p2p_handle, &request, this, [](const EOS_P2P_OnIncomingConnectionRequestInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (self->close_requested || self->failed_state || !data->SocketId || std::strcmp(data->SocketId->SocketName, self->socket_id.SocketName) != 0) return;
        if (!self->is_member(data->RemoteUserId) && !self->room_code.is_empty()) self->refresh_members();
        if (self->is_member(data->RemoteUserId)) {
            EOS_P2P_AcceptConnectionOptions accept{};
            accept.ApiVersion = EOS_P2P_ACCEPTCONNECTION_API_LATEST;
            accept.LocalUserId = self->local_user;
            accept.RemoteUserId = data->RemoteUserId;
            accept.SocketId = &self->socket_id;
            EOS_P2P_AcceptConnection(self->p2p_handle, &accept);
        } else {
            EOS_P2P_CloseConnectionOptions reject{};
            reject.ApiVersion = EOS_P2P_CLOSECONNECTION_API_LATEST;
            reject.LocalUserId = self->local_user;
            reject.RemoteUserId = data->RemoteUserId;
            reject.SocketId = &self->socket_id;
            EOS_P2P_CloseConnection(self->p2p_handle, &reject);
        }
    });
    EOS_P2P_AddNotifyPeerConnectionClosedOptions closed{};
    closed.ApiVersion = EOS_P2P_ADDNOTIFYPEERCONNECTIONCLOSED_API_LATEST;
    closed.LocalUserId = local_user;
    closed.SocketId = nullptr;
    connection_closed = EOS_P2P_AddNotifyPeerConnectionClosed(p2p_handle, &closed, this, [](const EOS_P2P_OnRemoteConnectionClosedInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (!self->close_requested && !self->failed_state && self->is_member(data->RemoteUserId) && data->SocketId &&
            std::strcmp(data->SocketId->SocketName, self->socket_id.SocketName) == 0 && data->Reason != EOS_EConnectionClosedReason::EOS_CCR_ClosedByLocalUser) self->queue("connection_closed", {user_id(data->RemoteUserId)});
    });
    EOS_P2P_AddNotifyIncomingPacketQueueFullOptions queue_full{};
    queue_full.ApiVersion = EOS_P2P_ADDNOTIFYINCOMINGPACKETQUEUEFULL_API_LATEST;
    incoming_queue_full = EOS_P2P_AddNotifyIncomingPacketQueueFull(p2p_handle, &queue_full, this, [](const EOS_P2P_OnIncomingPacketQueueFullInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (data->OverflowPacketLocalUserId == self->local_user) self->fail("Online receive queue overflowed. Please reconnect.");
    });
    return incoming_queue_full != EOS_INVALID_NOTIFICATIONID && auth_expiration != EOS_INVALID_NOTIFICATIONID && login_status != EOS_INVALID_NOTIFICATIONID &&
           lobby_update != EOS_INVALID_NOTIFICATIONID && lobby_member_status != EOS_INVALID_NOTIFICATIONID &&
           connection_request != EOS_INVALID_NOTIFICATIONID && connection_closed != EOS_INVALID_NOTIFICATIONID;
}

int64_t DownstackEOS::create_room(const String &code) {
    if (!local_user || close_requested || failed_state) return ERR_UNCONFIGURED;
    if (room_in_flight || !room_code.is_empty()) return ERR_ALREADY_IN_USE;
    if (!valid_room_code(code)) return ERR_INVALID_PARAMETER;
    requested_room = code;
    room_in_flight = true;
    deadline_ms = now_ms() + OPERATION_TIMEOUT_MS;
    queue("status_changed", {"Creating room…"});
    const auto id = code.utf8();
    EOS_Lobby_CreateLobbyOptions options{};
    options.ApiVersion = EOS_LOBBY_CREATELOBBY_API_LATEST;
    options.LocalUserId = local_user;
    options.MaxLobbyMembers = MAX_MEMBERS;
    options.PermissionLevel = EOS_ELobbyPermissionLevel::EOS_LPL_PUBLICADVERTISED;
    options.bPresenceEnabled = EOS_FALSE;
    options.bAllowInvites = EOS_FALSE;
    options.BucketId = BUCKET;
    options.bDisableHostMigration = EOS_TRUE;
    options.bEnableRTCRoom = EOS_FALSE;
    options.LobbyId = id.get_data();
    options.bEnableJoinById = EOS_FALSE;
    options.bRejoinAfterKickRequiresInvite = EOS_TRUE;
    EOS_Lobby_CreateLobby(lobby_handle, &options, this, [](const EOS_Lobby_CreateLobbyCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (self->close_requested || self->failed_state) return;
        if (data->ResultCode != EOS_EResult::EOS_Success) { self->fail_result("Room could not be created", data->ResultCode); return; }
        self->finish_room(data->LobbyId);
    });
    return OK;
}

int64_t DownstackEOS::join_room(const String &code) {
    if (!local_user || close_requested || failed_state) return ERR_UNCONFIGURED;
    if (room_in_flight || !room_code.is_empty()) return ERR_ALREADY_IN_USE;
    if (!valid_room_code(code)) return ERR_INVALID_PARAMETER;
    requested_room = code;
    EOS_Lobby_CreateLobbySearchOptions search{};
    search.ApiVersion = EOS_LOBBY_CREATELOBBYSEARCH_API_LATEST;
    search.MaxResults = 1;
    auto result = EOS_Lobby_CreateLobbySearch(lobby_handle, &search, &search_handle);
    if (result != EOS_EResult::EOS_Success) return ERR_CANT_CREATE;
    const auto id = code.utf8();
    EOS_LobbySearch_SetLobbyIdOptions by_id{};
    by_id.ApiVersion = EOS_LOBBYSEARCH_SETLOBBYID_API_LATEST;
    by_id.LobbyId = id.get_data();
    result = EOS_LobbySearch_SetLobbyId(search_handle, &by_id);
    if (result != EOS_EResult::EOS_Success) { release_search(); return ERR_INVALID_PARAMETER; }
    room_in_flight = true;
    deadline_ms = now_ms() + OPERATION_TIMEOUT_MS;
    queue("status_changed", {"Finding room…"});
    EOS_LobbySearch_FindOptions find{};
    find.ApiVersion = EOS_LOBBYSEARCH_FIND_API_LATEST;
    find.LocalUserId = local_user;
    EOS_LobbySearch_Find(search_handle, &find, this, [](const EOS_LobbySearch_FindCallbackInfo *data) {
        auto *self = static_cast<DownstackEOS *>(data->ClientData);
        if (self->close_requested || self->failed_state) return;
        if (data->ResultCode != EOS_EResult::EOS_Success) { self->fail_result("Room search failed", data->ResultCode); return; }
        EOS_LobbySearch_GetSearchResultCountOptions count{};
        count.ApiVersion = EOS_LOBBYSEARCH_GETSEARCHRESULTCOUNT_API_LATEST;
        if (EOS_LobbySearch_GetSearchResultCount(self->search_handle, &count) != 1) {
            self->fail("Room not found or full. Check the code and ask the host to keep the room open."); return;
        }
        EOS_LobbySearch_CopySearchResultByIndexOptions copy{};
        copy.ApiVersion = EOS_LOBBYSEARCH_COPYSEARCHRESULTBYINDEX_API_LATEST;
        copy.LobbyIndex = 0;
        const auto result = EOS_LobbySearch_CopySearchResultByIndex(self->search_handle, &copy, &self->joining_details);
        if (result != EOS_EResult::EOS_Success) { self->fail_result("Room details could not be read", result); return; }
        if (!self->validate_details(self->joining_details, true)) { self->fail("This code is not a compatible Downstack room."); return; }
        EOS_Lobby_JoinLobbyOptions join{};
        join.ApiVersion = EOS_LOBBY_JOINLOBBY_API_LATEST;
        join.LocalUserId = self->local_user;
        join.LobbyDetailsHandle = self->joining_details;
        join.bPresenceEnabled = EOS_FALSE;
        self->queue("status_changed", {"Joining room…"});
        EOS_Lobby_JoinLobby(self->lobby_handle, &join, self, [](const EOS_Lobby_JoinLobbyCallbackInfo *joined) {
            auto *bridge = static_cast<DownstackEOS *>(joined->ClientData);
            if (bridge->close_requested || bridge->failed_state) return;
            if (joined->ResultCode != EOS_EResult::EOS_Success) { bridge->fail_result("Room could not be joined", joined->ResultCode); return; }
            bridge->finish_room(joined->LobbyId);
            bridge->release_search();
        });
    });
    return OK;
}

bool DownstackEOS::validate_details(EOS_HLobbyDetails details, bool joining) {
    EOS_LobbyDetails_CopyInfoOptions copy{};
    copy.ApiVersion = EOS_LOBBYDETAILS_COPYINFO_API_LATEST;
    EOS_LobbyDetails_Info *info = nullptr;
    if (EOS_LobbyDetails_CopyInfo(details, &copy, &info) != EOS_EResult::EOS_Success || !info) return false;
    const bool valid = info->LobbyId && String(info->LobbyId) == requested_room && info->BucketId &&
        std::strcmp(info->BucketId, BUCKET) == 0 && info->MaxMembers == MAX_MEMBERS &&
        info->bAllowHostMigration == EOS_FALSE && info->bRTCRoomEnabled == EOS_FALSE &&
        EOS_ProductUserId_IsValid(info->LobbyOwnerUserId) &&
        (!joining || (info->AvailableSlots > 0 && info->LobbyOwnerUserId != local_user));
    EOS_LobbyDetails_Info_Release(info);
    return valid;
}

void DownstackEOS::finish_room(const char *id) {
    if (!id || requested_room != String(id)) { fail("Online service returned an unexpected room."); return; }
    room_code = String(id);
    // Include the unguessable room code so delayed traffic from a previous room
    // cannot become a connection attempt in a later room with the same players.
    const auto socket_name = (String("Downstack8") + room_code.replace("-", "")).utf8();
    std::strncpy(socket_id.SocketName, socket_name.get_data(), sizeof(socket_id.SocketName) - 1);
    socket_id.SocketName[sizeof(socket_id.SocketName) - 1] = 0;
    room_in_flight = false;
    deadline_ms = 0;
    if (!refresh_members(true)) return;
    queue("room_ready", {room_code, get_host_user_id()});
}

bool DownstackEOS::refresh_members(bool initial) {
    if (room_code.is_empty() || close_requested || failed_state) return false;
    const auto id = room_code.utf8();
    EOS_Lobby_CopyLobbyDetailsHandleOptions copy{};
    copy.ApiVersion = EOS_LOBBY_COPYLOBBYDETAILSHANDLE_API_LATEST;
    copy.LocalUserId = local_user;
    copy.LobbyId = id.get_data();
    EOS_HLobbyDetails details = nullptr;
    const auto result = EOS_Lobby_CopyLobbyDetailsHandle(lobby_handle, &copy, &details);
    if (result != EOS_EResult::EOS_Success || !details) { fail_result("Room membership could not be read", result); return false; }
    if (!validate_details(details, false)) { EOS_LobbyDetails_Release(details); fail("Room settings changed. Please reconnect."); return false; }
    EOS_LobbyDetails_GetLobbyOwnerOptions owner{};
    owner.ApiVersion = EOS_LOBBYDETAILS_GETLOBBYOWNER_API_LATEST;
    const auto new_host = EOS_LobbyDetails_GetLobbyOwner(details, &owner);
    if (host_user && new_host != host_user) { EOS_LobbyDetails_Release(details); fail("Host changed. Please create a new room."); return false; }
    host_user = new_host;
    EOS_LobbyDetails_GetMemberCountOptions count{};
    count.ApiVersion = EOS_LOBBYDETAILS_GETMEMBERCOUNT_API_LATEST;
    const auto total = EOS_LobbyDetails_GetMemberCount(details, &count);
    if (total == 0 || total > MAX_MEMBERS) { EOS_LobbyDetails_Release(details); fail("Room membership is invalid."); return false; }
    std::unordered_set<std::string> next;
    for (uint32_t i = 0; i < total; ++i) {
        EOS_LobbyDetails_GetMemberByIndexOptions member{};
        member.ApiVersion = EOS_LOBBYDETAILS_GETMEMBERBYINDEX_API_LATEST;
        member.MemberIndex = i;
        auto uid = EOS_LobbyDetails_GetMemberByIndex(details, &member);
        auto value = utf8(user_id(uid));
        if (value.empty() || departed_ids.count(value)) continue;
        next.insert(value);
    }
    EOS_LobbyDetails_Release(details);
    if (!next.count(utf8(get_local_user_id())) || !next.count(utf8(get_host_user_id()))) {
        fail("You or the host are no longer in the room."); return false;
    }
    const bool changed = next != member_ids;
    member_ids = std::move(next);
    // Pre-accept only validated members, avoiding a race between lobby arrival
    // and the first P2P connection request.
    for (const auto &member : member_ids) {
        auto uid = EOS_ProductUserId_FromString(member.c_str());
        if (uid == local_user) continue;
        EOS_P2P_AcceptConnectionOptions accept{};
        accept.ApiVersion = EOS_P2P_ACCEPTCONNECTION_API_LATEST;
        accept.LocalUserId = local_user;
        accept.RemoteUserId = uid;
        accept.SocketId = &socket_id;
        EOS_P2P_AcceptConnection(p2p_handle, &accept);
    }
    if (changed || initial) queue("room_members_changed", {get_members()});
    return true;
}

bool DownstackEOS::is_member(EOS_ProductUserId id) const {
    return id && id != local_user && !room_code.is_empty() && member_ids.count(utf8(user_id(id))) != 0;
}
int64_t DownstackEOS::send_packet(const String &peer_uid, const PackedByteArray &data, int64_t channel, bool reliable) {
    if (!platform || !local_user || room_code.is_empty() || failed_state || close_requested) return ERR_UNCONFIGURED;
    if (channel < 0 || channel > 2 || data.is_empty() || data.size() > MAX_PACKET_BYTES) return ERR_INVALID_PARAMETER;
    const auto id = peer_uid.utf8();
    auto remote = EOS_ProductUserId_FromString(id.get_data());
    if (!is_member(remote)) return ERR_UNAUTHORIZED;
    EOS_P2P_SendPacketOptions packet{};
    packet.ApiVersion = EOS_P2P_SENDPACKET_API_LATEST;
    packet.LocalUserId = local_user;
    packet.RemoteUserId = remote;
    packet.SocketId = &socket_id;
    packet.Channel = static_cast<uint8_t>(channel);
    packet.DataLengthBytes = static_cast<uint32_t>(data.size());
    packet.Data = data.ptr();
    packet.bAllowDelayedDelivery = reliable ? EOS_TRUE : EOS_FALSE;
    packet.Reliability = reliable ? EOS_EPacketReliability::EOS_PR_ReliableOrdered : EOS_EPacketReliability::EOS_PR_UnreliableUnordered;
    packet.bDisableAutoAcceptConnection = EOS_TRUE;
    const auto result = EOS_P2P_SendPacket(p2p_handle, &packet);
    if (result == EOS_EResult::EOS_Success) return OK;
    if (result == EOS_EResult::EOS_LimitExceeded) return ERR_OUT_OF_MEMORY;
    if (result == EOS_EResult::EOS_NoConnection) return ERR_CONNECTION_ERROR;
    return FAILED;
}

void DownstackEOS::receive_packets() {
    if (!local_user || room_code.is_empty() || failed_state) return;
    // The SDK queue is separately bounded to 1 MiB. Drain only a fixed count
    // each frame, and bound every copied packet before it reaches GDScript.
    uint8_t buffer[MAX_PACKET_BYTES];
    for (unsigned i = 0; i < MAX_PACKETS_PER_TICK && events.size() < MAX_EVENTS; ++i) {
        EOS_P2P_ReceivePacketOptions options{};
        options.ApiVersion = EOS_P2P_RECEIVEPACKET_API_LATEST;
        options.LocalUserId = local_user;
        options.MaxDataSizeBytes = sizeof(buffer);
        EOS_ProductUserId sender = nullptr;
        EOS_P2P_SocketId socket{};
        socket.ApiVersion = EOS_P2P_SOCKETID_API_LATEST;
        uint8_t channel = 0;
        uint32_t size = 0;
        const auto result = EOS_P2P_ReceivePacket(p2p_handle, &options, &sender, &socket, &channel, buffer, &size);
        if (result == EOS_EResult::EOS_NotFound) break;
        if (result != EOS_EResult::EOS_Success) { fail_result("Online packet receive failed", result); break; }
        if (size == 0 || size > MAX_PACKET_BYTES || channel > 2 || std::strcmp(socket.SocketName, socket_id.SocketName) || !is_member(sender)) continue;
        PackedByteArray packet;
        packet.resize(size);
        std::memcpy(packet.ptrw(), buffer, size);
        queue("packet_received", {user_id(sender), packet, static_cast<int64_t>(channel)});
    }
}

void DownstackEOS::tick() {
    if (dispatching) return;
    // A signal handler may drop its last script reference or call close().
    // Keep the object alive and postpone releasing the platform until dispatch ends.
    Ref<DownstackEOS> keep_alive(this);
    if (close_requested) { close_now(); return; }
    dispatching = true;
    if (platform) {
        EOS_Platform_Tick(platform);
        if (!failed_state && deadline_ms && now_ms() >= deadline_ms) fail("Online connection timed out. Check your connection and try again.");
        if (!failed_state) receive_packets();
    }
    unsigned dispatched = 0;
    while (!events.empty() && !close_requested && dispatched++ < MAX_EVENTS) {
        Event event = std::move(events.front());
        events.pop_front();
        switch (event.args.size()) {
            case 0: emit_signal(event.name); break;
            case 1: emit_signal(event.name, event.args[0]); break;
            case 2: emit_signal(event.name, event.args[0], event.args[1]); break;
            case 3: emit_signal(event.name, event.args[0], event.args[1], event.args[2]); break;
        }
    }
    dispatching = false;
    if (close_requested) close_now();
}
void DownstackEOS::release_search() {
    if (joining_details) { EOS_LobbyDetails_Release(joining_details); joining_details = nullptr; }
    if (search_handle) { EOS_LobbySearch_Release(search_handle); search_handle = nullptr; }
}
void DownstackEOS::close() {
    close_requested = true;
    events.clear();
    if (!dispatching) close_now();
}
void DownstackEOS::close_now() {
    close_requested = true;
    events.clear();
    if (platform) {
        if (auth_expiration != EOS_INVALID_NOTIFICATIONID) EOS_Connect_RemoveNotifyAuthExpiration(connect_handle, auth_expiration);
        if (login_status != EOS_INVALID_NOTIFICATIONID) EOS_Connect_RemoveNotifyLoginStatusChanged(connect_handle, login_status);
        if (lobby_update != EOS_INVALID_NOTIFICATIONID) EOS_Lobby_RemoveNotifyLobbyUpdateReceived(lobby_handle, lobby_update);
        if (lobby_member_status != EOS_INVALID_NOTIFICATIONID) EOS_Lobby_RemoveNotifyLobbyMemberStatusReceived(lobby_handle, lobby_member_status);
        if (connection_request != EOS_INVALID_NOTIFICATIONID) EOS_P2P_RemoveNotifyPeerConnectionRequest(p2p_handle, connection_request);
        if (connection_closed != EOS_INVALID_NOTIFICATIONID) EOS_P2P_RemoveNotifyPeerConnectionClosed(p2p_handle, connection_closed);
        if (incoming_queue_full != EOS_INVALID_NOTIFICATIONID) EOS_P2P_RemoveNotifyIncomingPacketQueueFull(p2p_handle, incoming_queue_full);
        if (local_user) {
            EOS_P2P_CloseConnectionsOptions connections{};
            connections.ApiVersion = EOS_P2P_CLOSECONNECTIONS_API_LATEST;
            connections.LocalUserId = local_user;
            connections.SocketId = &socket_id;
            EOS_P2P_CloseConnections(p2p_handle, &connections);
            if (!room_code.is_empty()) {
                const auto id = room_code.utf8();
                if (host_user == local_user) {
                    EOS_Lobby_DestroyLobbyOptions destroy{};
                    destroy.ApiVersion = EOS_LOBBY_DESTROYLOBBY_API_LATEST;
                    destroy.LocalUserId = local_user;
                    destroy.LobbyId = id.get_data();
                    EOS_Lobby_DestroyLobby(lobby_handle, &destroy, nullptr, [](const EOS_Lobby_DestroyLobbyCallbackInfo *) {});
                } else {
                    EOS_Lobby_LeaveLobbyOptions leave{};
                    leave.ApiVersion = EOS_LOBBY_LEAVELOBBY_API_LATEST;
                    leave.LocalUserId = local_user;
                    leave.LobbyId = id.get_data();
                    EOS_Lobby_LeaveLobby(lobby_handle, &leave, nullptr, [](const EOS_Lobby_LeaveLobbyCallbackInfo *) {});
                }
                // Best-effort flush only; no UI-blocking wait. If the request
                // cannot complete, disconnect expiry closes non-migrating rooms.
                EOS_Platform_Tick(platform);
            }
        }
        release_search();
        // All callbacks run during Tick. Release cancels remaining work before
        // this object's memory or callback context can be destroyed.
        EOS_Platform_Release(platform);
    }
    platform = nullptr;
    connect_handle = nullptr;
    lobby_handle = nullptr;
    p2p_handle = nullptr;
    local_user = nullptr;
    host_user = nullptr;
    auth_expiration = login_status = lobby_update = lobby_member_status = connection_request = connection_closed = incoming_queue_full = EOS_INVALID_NOTIFICATIONID;
    member_ids.clear();
    departed_ids.clear();
    room_code = String();
    requested_room = String();
    deadline_ms = 0;
    login_in_flight = room_in_flight = renewing = false;
    if (registered_sdk) {
        registered_sdk = false;
        --sdk_users;
    }
}
void DownstackEOS::shutdown_sdk() {
    // EOS permits Initialize once per process; Shutdown makes all subsequent
    // SDK calls invalid. Leaving a room must only release its platform.
    if (sdk_initialized && sdk_owned && !sdk_shutdown && sdk_users == 0) {
        EOS_Shutdown();
        sdk_shutdown = true;
        sdk_owned = false;
    }
}
String DownstackEOS::get_local_user_id() const { return user_id(local_user); }
String DownstackEOS::get_host_user_id() const { return user_id(host_user); }
PackedStringArray DownstackEOS::get_members() const {
    PackedStringArray result;
    std::vector<std::string> ordered(member_ids.begin(), member_ids.end());
    std::sort(ordered.begin(), ordered.end());
    for (const auto &id : ordered) result.push_back(String(id.c_str()));
    return result;
}

} // namespace godot
