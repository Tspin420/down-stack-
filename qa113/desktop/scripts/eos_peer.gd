class_name DownstackEOSPeer
extends MultiplayerPeerExtension

# EOS transports authenticated bytes; this adapter preserves Godot's existing
# host-authoritative RPC protocol. No game state is deserialized here.
signal ready
signal status_changed(message: String)
signal failed(message: String)

const CONFIG_PATH = "res://eos_credentials.cfg"
const HEADER = 36
const MTU = 1170
const CHUNK = MTU - HEADER
const MAX_PACKET = 65536
const MAX_IN_FLIGHT = 24
const MAX_QUEUED = 512
const CONNECT_TIMEOUT = 45_000
const MEMBERSHIP_PROBE_MS = 2500
const MAX_MEMBERSHIP_PROBES = 6
const HELLO = 1
const WELCOME = 2
const DATA = 3
const GOODBYE = 4
const MAGIC = 0x384f5344 # DSO8, little endian.
const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var bridge: Object
var room_code = ""
var _host_uid = ""
var _members = PackedStringArray()
var _server = false
var _status = CONNECTION_DISCONNECTED
var _id = 0
var _next_id = 2
var _peers = {} # Godot peer ID -> EOS Product User ID (never supplied by a packet).
var _blocked = {}
var _target = 0
var _mode = TRANSFER_MODE_RELIABLE
var _channel = 0
var _refuse = false
var _sequence = {}
var _last_ordered = {}
var _partial = {}
var _incoming = []
var _events = []
var _started_at = 0
var _last_hello = 0
var _last_offer = -500
var _host_contact = false
var _room_ready = false
var _closed = false
var admission_pending = true
var _next_probe_at = 0
var _probe_count = 0
var _control_errors = {}

static func configuration() -> Dictionary:
 var cfg = ConfigFile.new()
 if cfg.load(CONFIG_PATH) != OK: return {}
 var values = {}
 for key in ["product_id","sandbox_id","deployment_id","client_id","client_secret"]:
  var value = str(cfg.get_value("eos",key,""))
  if value.is_empty(): return {}
  values[key] = value
 return values

static func available() -> bool:
 return ClassDB.class_exists("DownstackEOS") and not configuration().is_empty()

static func normalize_code(code: String) -> String:
 return code.strip_edges().to_upper().replace(" ","")

static func valid_code(code: String) -> bool:
 if code.length() != 16 or not code.begins_with("DS8-"): return false
 for letter in code.substr(4):
  if not CODE_ALPHABET.contains(letter): return false
 return true

static func new_code() -> String:
 var bytes = Crypto.new().generate_random_bytes(12)
 var code = "DS8-"
 for value in bytes: code += CODE_ALPHABET[value % CODE_ALPHABET.length()]
 return code

func start(as_host: bool, code: String = "", native_bridge: Object = null, force_relays: bool = true) -> Error:
 if _status != CONNECTION_DISCONNECTED or _closed: return ERR_ALREADY_IN_USE
 room_code = new_code() if as_host and code.is_empty() else normalize_code(code)
 if not valid_code(room_code): return ERR_INVALID_PARAMETER
 if native_bridge == null and not available(): return ERR_UNAVAILABLE
 bridge = native_bridge if native_bridge != null else ClassDB.instantiate("DownstackEOS")
 _server = as_host
 _status = CONNECTION_CONNECTING
 _started_at = Time.get_ticks_msec()
 print("[EOS] Starting %s; relay=%s"%["host" if as_host else "guest","forced" if force_relays else "automatic"])
 # Queue native callbacks: a UI failure/cancel can free a session, so never
 # release the EOS platform from within one of its own callbacks.
 bridge.authenticated.connect(func(): _queue_event(["auth"]))
 bridge.status_changed.connect(func(message): _queue_event(["status",message]))
 bridge.room_ready.connect(func(code_value,owner): _queue_event(["room",code_value,owner]))
 bridge.room_members_changed.connect(func(members): _queue_event(["members",members]))
 bridge.packet_received.connect(func(sender,data,channel): _queue_event(["packet",sender,data,channel]))
 bridge.connection_closed.connect(func(sender): _queue_event(["disconnect",sender]))
 bridge.failed.connect(func(message): _queue_event(["error",message]))
 var cache_path = ProjectSettings.globalize_path("user://eos")
 DirAccess.make_dir_recursive_absolute(cache_path)
 var config = configuration()
 config.force_relays = force_relays
 var error = bridge.initialize(config,cache_path)
 if error == OK: error = bridge.login_guest("Downstack player")
 if error != OK:
  _close()
  return error
 return OK

func _queue_event(event: Array):
 if _closed: return
 if _events.size() < MAX_QUEUED: _events.append(event)
 elif event[0] != "packet":
  # Keep control failures visible even if a malicious member floods packets.
  _events.pop_front()
  _events.append(event)

func _poll():
 if _closed or bridge == null: return
 bridge.tick()
 var events = _events
 _events = []
 for event in events:
  if _closed: return
  match event[0]:
   "auth":
    _started_at = Time.get_ticks_msec()
    var error = bridge.create_room(room_code) if _server else bridge.join_room(room_code)
    if error != OK: _fail("Could not open the online room. Please try again.")
   "status": _report(event[1])
   "members": _update_members(event[1])
   "room": _opened(event[1],event[2])
   "packet": _receive(event[1],event[2],event[3])
   "disconnect": _lost_user(event[1])
   "error": _fail(event[1])
 if _closed: return
 var now = Time.get_ticks_msec()
 if _status == CONNECTION_CONNECTING:
  if now - _started_at > CONNECT_TIMEOUT:
   if _room_ready:
    _fail("Room found, but the host connection timed out. Both players should use the latest test build, then create a new room.")
   else:
    _fail("Could not connect to the online room. Check the code and internet connection.")
   return
  if _room_ready and not _server and _host_contact and now - _last_hello >= 500:
   _last_hello = now
   _send_control(_host_uid,HELLO)
  elif _room_ready and not _server and not _host_contact and now >= _next_probe_at and _probe_count < MAX_MEMBERSHIP_PROBES:
   # A delayed guest contact makes the native host re-read its EOS lobby
   # details when the joining member was absent from its first cached list.
   _probe_count += 1
   _next_probe_at = now + MEMBERSHIP_PROBE_MS * mini(_probe_count,3)
   if _probe_count == 1: print("[EOS] Waiting for host membership; probing confirmed lobby owner")
   _send_control(_host_uid,HELLO)
 if _server and _room_ready and not _refuse and now - _last_offer >= 500:
  _last_offer = now
  # The native bridge pre-accepts these authenticated members before notifying
  # us. Initiating here prevents the guest racing that membership notification.
  for uid in _members:
   if uid != bridge.get_local_user_id() and not _blocked.has(uid) and _peers.find_key(uid) == null:
    _send_control(uid,HELLO)
 for key in _partial.keys():
  if _closed: return
  if not _partial.has(key): continue
  if now - _partial[key].time > 5000:
   var reliable = _partial[key].mode == TRANSFER_MODE_RELIABLE
   var uid = _partial[key].uid
   _partial.erase(key)
   if reliable: _transport_failure(uid,"A reliable connection timed out.")

func _report(message: String):
 print("[EOS] "+message)
 status_changed.emit(message)

func _opened(code: String,owner: String):
 if code != room_code or owner.is_empty():
  _fail("The online room returned invalid connection information.")
  return
 _host_uid = owner
 _members = bridge.get_members()
 if not owner in _members:
  _fail("The host has left this room.")
  return
 _room_ready = true
 _started_at = Time.get_ticks_msec() # Give P2P its own budget after login/join.
 _next_probe_at = _started_at + MEMBERSHIP_PROBE_MS
 if _server:
  if owner != bridge.get_local_user_id():
   _fail("Could not verify the online host.")
   return
  _id = 1
  _status = CONNECTION_CONNECTED
  print("[EOS] Host room ready")
  ready.emit()
 else:
  # Wait for host contact: room admission on this machine does not guarantee
  # the host has received its membership update yet.
  _report("Room found. Waiting for host connection...")

func _update_members(members: PackedStringArray):
 if members != _members:
  print("[EOS] Room membership updated: %d players"%members.size())
  _last_offer = -500
 _members = members
 for id in _peers.keys():
  if not _peers[id] in _members: _drop_peer(id)
 if _room_ready and not _server and not _host_uid in _members:
  _fail("Host disconnected. The match has ended.")

func _header(kind: int) -> PackedByteArray:
 var packet = PackedByteArray()
 packet.resize(HEADER)
 packet.encode_u32(0,MAGIC)
 var code = room_code.to_ascii_buffer()
 for i in 16: packet[4+i] = code[i]
 packet[20] = kind
 return packet

func _send_control(uid: String,kind: int,assigned_id: int = 0) -> Error:
 var packet = _header(kind)
 packet.encode_u32(24,assigned_id)
 var result = bridge.send_packet(uid,packet,0,true)
 if result != OK and _control_errors.get(uid,OK) != result:
  print("[EOS] Control send failed (stage %d): %s"%[kind,error_string(result)])
 if result == OK: _control_errors.erase(uid)
 else: _control_errors[uid] = result
 return result

func _receive(uid: String,packet: PackedByteArray,eos_channel: int):
 if not _room_ready or not uid in _members or _blocked.has(uid): return
 if packet.size() < HEADER or packet.size() > MTU: return
 if packet.decode_u32(0) != MAGIC or packet.slice(4,20).get_string_from_ascii() != room_code: return
 var kind = packet[20]
 if kind != DATA:
  if eos_channel != 0 or packet.size() != HEADER: return
  if kind == HELLO and not _server and uid == _host_uid and _status == CONNECTION_CONNECTING:
   if not _host_contact: _report("Host reached. Completing connection...")
   _host_contact = true
   _last_hello = Time.get_ticks_msec()
   _send_control(_host_uid,HELLO)
   return
  if kind == HELLO and _server and uid != bridge.get_local_user_id():
   var existing = _peers.find_key(uid)
   if existing != null:
    _send_control(uid,WELCOME,existing)
   elif not _refuse and _peers.size() < 12:
    var assigned = _next_id
    _next_id += 1
    if _send_control(uid,WELCOME,assigned) == OK:
     _peers[assigned] = uid
     print("[EOS] Guest transport connected")
     peer_connected.emit(assigned)
  elif kind == WELCOME and not _server and uid == _host_uid and _status == CONNECTION_CONNECTING:
   var assigned = packet.decode_u32(24)
   if assigned < 2 or assigned > 2147483647: return
   _id = assigned
   _peers[1] = uid
   _status = CONNECTION_CONNECTED
   print("[EOS] Host transport connected")
   ready.emit() # Session attaches to SceneMultiplayer before its peer signal.
   if not _closed: peer_connected.emit(1)
  elif kind == GOODBYE:
   _lost_user(uid)
  return
 var source = _peers.find_key(uid)
 if source == null or _status != CONNECTION_CONNECTED: return
 var mode = packet[21]
 var channel = packet[22]
 if mode > TRANSFER_MODE_RELIABLE or channel > 31: return
 if eos_channel != (1 if mode == TRANSFER_MODE_RELIABLE else 2): return
 var sequence = packet.decode_u32(24)
 var index = packet.decode_u16(28)
 var count = packet.decode_u16(30)
 var length = packet.decode_u32(32)
 if length < 1 or length > MAX_PACKET or count != ceili(float(length)/CHUNK) or index >= count: return
 if packet.size() - HEADER != mini(CHUNK,length-index*CHUNK): return
 var order_key = "%s:%d:%d"%[uid,mode,channel]
 if mode == TRANSFER_MODE_UNRELIABLE_ORDERED and _last_ordered.has(order_key):
  if not _newer(sequence,_last_ordered[order_key]): return
 var key = "%s:%d"%[order_key,sequence]
 if not _partial.has(key):
  var pending_for_user = 0
  for pending in _partial.values():
   if pending.uid == uid: pending_for_user += 1
  if pending_for_user >= MAX_IN_FLIGHT:
   if mode == TRANSFER_MODE_RELIABLE: _transport_failure(uid,"The connection exceeded its packet limit.")
   return
  _partial[key] = {"uid":uid,"mode":mode,"channel":channel,"length":length,"count":count,"parts":{},"time":Time.get_ticks_msec()}
 var entry = _partial[key]
 if entry.length != length or entry.count != count: return
 entry.parts[index] = packet.slice(HEADER)
 if entry.parts.size() != count: return
 var bytes = PackedByteArray()
 for i in count: bytes.append_array(entry.parts[i])
 _partial.erase(key)
 if mode == TRANSFER_MODE_UNRELIABLE_ORDERED: _last_ordered[order_key] = sequence
 if _incoming.size() >= MAX_QUEUED:
  if mode == TRANSFER_MODE_RELIABLE: _transport_failure(uid,"The connection received too much data.")
  return
 _incoming.append({"peer":source,"mode":mode,"channel":channel,"bytes":bytes})

static func _newer(value: int,previous: int) -> bool:
 var distance = (value-previous)&0xffffffff
 return distance > 0 and distance < 0x80000000

func _put_packet_script(bytes: PackedByteArray) -> Error:
 if _status != CONNECTION_CONNECTED or bridge == null: return ERR_UNCONFIGURED
 if bytes.is_empty() or bytes.size() > MAX_PACKET or _channel < 0 or _channel > 31: return ERR_INVALID_PARAMETER
 var destinations = []
 if _target > 0:
  if not _peers.has(_target): return ERR_INVALID_PARAMETER
  destinations.append(_peers[_target])
 else:
  for id in _peers:
   if _target == 0 or id != -_target: destinations.append(_peers[id])
 var order_key = "%d:%d"%[_mode,_channel]
 var sequence = (int(_sequence.get(order_key,0))+1)&0xffffffff
 _sequence[order_key] = sequence
 var count = ceili(float(bytes.size())/CHUNK)
 for uid in destinations:
  for index in count:
   var packet = _header(DATA)
   packet[21] = _mode
   packet[22] = _channel
   packet.encode_u32(24,sequence)
   packet.encode_u16(28,index)
   packet.encode_u16(30,count)
   packet.encode_u32(32,bytes.size())
   packet.append_array(bytes.slice(index*CHUNK,mini((index+1)*CHUNK,bytes.size())))
   var error = bridge.send_packet(uid,packet,1 if _mode == TRANSFER_MODE_RELIABLE else 2,_mode == TRANSFER_MODE_RELIABLE)
   if error != OK:
    if _mode == TRANSFER_MODE_RELIABLE and (_server or not admission_pending or index > 0):
     _queue_event(["disconnect",uid])
    return error
 return OK

func _get_packet_script() -> PackedByteArray:
 return _incoming.pop_front().bytes if not _incoming.is_empty() else PackedByteArray()
func _get_available_packet_count() -> int: return _incoming.size()
func _get_max_packet_size() -> int: return MAX_PACKET
func _get_packet_peer() -> int: return _incoming[0].peer if not _incoming.is_empty() else 0
func _get_packet_channel() -> int: return _incoming[0].channel if not _incoming.is_empty() else 0
func _get_packet_mode() -> MultiplayerPeer.TransferMode: return _incoming[0].mode if not _incoming.is_empty() else TRANSFER_MODE_RELIABLE
func _set_target_peer(value: int): _target = value
func _set_transfer_channel(value: int): _channel = value
func _get_transfer_channel() -> int: return _channel
func _set_transfer_mode(value: MultiplayerPeer.TransferMode): _mode = value
func _get_transfer_mode() -> MultiplayerPeer.TransferMode: return _mode
func _get_unique_id() -> int: return _id
func _is_server() -> bool: return _server
func _get_connection_status() -> MultiplayerPeer.ConnectionStatus: return _status
func _set_refuse_new_connections(value: bool): _refuse = value
func _is_refusing_new_connections() -> bool: return _refuse
func _is_server_relay_supported() -> bool: return false

func _disconnect_peer(id: int,_force: bool):
 if not _peers.has(id): return
 var uid = _peers[id]
 _send_control(uid,GOODBYE)
 _blocked[uid] = true
 _drop_peer(id)

func _drop_peer(id: int):
 if not _peers.has(id): return
 var uid = _peers[id]
 _peers.erase(id)
 _incoming = _incoming.filter(func(entry): return entry.peer != id)
 for key in _partial.keys():
  if _partial[key].uid == uid: _partial.erase(key)
 for key in _last_ordered.keys():
  if key.begins_with(uid+":"): _last_ordered.erase(key)
 peer_disconnected.emit(id)

func _lost_user(uid: String):
 if not _server and uid == _host_uid and _room_ready and _status == CONNECTION_CONNECTING and not _host_contact:
  # An early connection request may be declined until membership propagates.
  # Actual host departure arrives separately through the lobby member update.
  return
 var id = _peers.find_key(uid)
 if id != null: _drop_peer(id)
 if not _server and uid == _host_uid: _fail("Host disconnected. The match has ended.")

func _transport_failure(uid: String,message: String):
 if _server:
  var id = _peers.find_key(uid)
  if id != null: _disconnect_peer(id,true)
 else: _fail(message)

func _fail(message: String):
 if _closed: return
 print("[EOS] Connection failed: "+message)
 _close()
 failed.emit(message)

func _close():
 if _closed: return
 _closed = true
 if bridge != null:
  for uid in _peers.values(): _send_control(uid,GOODBYE)
  for signal_name in ["authenticated","status_changed","room_ready","room_members_changed","packet_received","connection_closed","failed"]:
   for connection in bridge.get_signal_connection_list(signal_name):
    bridge.disconnect(signal_name,connection.callable)
  bridge.close()
  bridge = null
 _status = CONNECTION_DISCONNECTED
 _peers.clear()
 _control_errors.clear()
 _partial.clear()
 _incoming.clear()
 _events.clear()
