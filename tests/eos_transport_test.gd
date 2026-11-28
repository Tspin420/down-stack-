extends SceneTree

const Peer = preload("res://scripts/eos_peer.gd")
const Session = preload("res://scripts/session.gd")
var checks = 0
var failures = 0

class Wire:
 extends RefCounted
 var endpoints = {}
 var code = ""
 var owner = "host"
 var pending = []
 var delivered = []
 var held = false
 func flush():
  if held: return
  var packets = pending
  pending = []
  for p in packets:
   if endpoints.has(p.to): endpoints[p.to].packet_received.emit(p.from,p.bytes,p.channel)

class Bridge:
 extends RefCounted
 signal authenticated
 signal status_changed(message)
 signal room_ready(code,owner)
 signal room_members_changed(members)
 signal packet_received(sender,data,channel)
 signal connection_closed(sender)
 signal failed(message)
 var wire
 var uid = "host"
 var auth_pending = false
 var stopped = false
 func _init(bus,user):
  wire = bus
  uid = user
  wire.endpoints[uid] = self
 func initialize(_config,_cache): return OK
 func login_guest(_name):
  auth_pending = true
  return OK
 func tick():
  if auth_pending:
   auth_pending = false
   authenticated.emit()
  wire.flush()
 func create_room(code):
  wire.code = code
  wire.owner = uid
  room_members_changed.emit(get_members())
  room_ready.emit(code,uid)
  return OK
 func join_room(code):
  if wire.code != code: return ERR_DOES_NOT_EXIST
  room_members_changed.emit(get_members())
  room_ready.emit(code,wire.owner)
  return OK
 func send_packet(to,data,channel,_reliable):
  if stopped: return ERR_UNCONFIGURED
  var p = {"from":uid,"to":to,"bytes":data.duplicate(),"channel":channel}
  wire.pending.append(p)
  wire.delivered.append(p)
  return OK
 func get_members(): return PackedStringArray(wire.endpoints.keys())
 func get_host_user_id(): return wire.owner
 func get_local_user_id(): return uid
 func close(): stopped = true

func check(condition: bool,message: String):
 checks += 1
 if not condition:
  failures += 1
  printerr("FAIL: "+message)

func pump(host,client,rounds = 8):
 for i in rounds:
  host.poll()
  client.poll()

func _initialize(): run.call_deferred()

func run():
 check(Peer.valid_code(Peer.new_code()),"generated room code is valid")
 check(Peer.normalize_code(" ds8-abcdefgh2345 ") == "DS8-ABCDEFGH2345","room codes normalize pasted casing and spaces")
 check(not Peer.valid_code("DS8-../../evil"),"room code rejects path/invalid characters")
 check(Peer._newer(0,0xffffffff) and not Peer._newer(0xffffffff,0),"ordered sequence handles uint32 wrap")
 var wire = Wire.new()
 var hb = Bridge.new(wire,"host")
 var cb = Bridge.new(wire,"client")
 var host = Peer.new()
 var client = Peer.new()
 check(host.start(true,"",hb) == OK,"host starts asynchronous guest flow")
 host.poll()
 host.poll()
 check(host.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and host.get_unique_id() == 1,"host becomes connected peer 1")
 check(client.start(false,host.room_code,cb) == OK,"client starts room lookup")
 pump(host,client)
 check(client.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED and client.get_unique_id() == 2,"client handshake gets host-assigned peer ID")
 check(host._peers.get(2) == "client" and client._peers.get(1) == "host","authenticated EOS identities map to Godot IDs")
 var payload = PackedByteArray()
 payload.resize(8192)
 for i in payload.size(): payload[i] = i%251
 host.set_target_peer(2)
 host.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_RELIABLE)
 host.set_transfer_channel(0)
 check(host.put_packet(payload) == OK,"oversize EOS packet is fragmented")
 pump(host,client)
 check(wire.delivered.all(func(p): return p.bytes.size() <= Peer.MTU),"every outgoing datagram fits EOS MTU")
 check(client.get_available_packet_count() == 1 and client.get_packet_peer() == 1,"fragments reassemble into one authenticated packet")
 check(client.get_packet() == payload,"fragment reassembly preserves all bytes")
 check(client.get_available_packet_count() == 0,"reading packet consumes it once")
 # Reordered lossy board snapshots: the newest full snapshot wins.
 wire.held = true
 host.set_transfer_mode(MultiplayerPeer.TRANSFER_MODE_UNRELIABLE_ORDERED)
 host.set_transfer_channel(1)
 host.put_packet("old".to_utf8_buffer())
 host.put_packet("new".to_utf8_buffer())
 wire.pending.reverse()
 wire.held = false
 pump(host,client)
 check(client.get_available_packet_count() == 1 and client.get_packet() == "new".to_utf8_buffer(),"out-of-order board state cannot replace newer state")
 var valid = wire.delivered[-1].bytes.duplicate()
 var foreign = valid.duplicate()
 foreign[4] = 65
 client._receive("host",foreign,2)
 client._receive("intruder",valid,2)
 client._receive("host",PackedByteArray([0,1,2]),2)
 check(client.get_available_packet_count() == 0,"wrong room, nonmembers and short frames are ignored")
 # Bound partial-message memory without allocating hostile claimed lengths.
 var huge = valid.duplicate()
 huge.encode_u32(32,0xffffffff)
 client._receive("host",huge,2)
 check(client._partial.is_empty(),"hostile claimed packet length is rejected before allocation")
 # Timing out one reliable assembly clears every assembly for that peer;
 # walking the expired-key snapshot must remain safe after that removal.
 for sequence in [91,92]:
  var fragment = host._header(Peer.DATA)
  fragment[21] = MultiplayerPeer.TRANSFER_MODE_RELIABLE
  fragment.encode_u32(24,sequence)
  fragment.encode_u16(30,2)
  fragment.encode_u32(32,Peer.CHUNK+1)
  var body = PackedByteArray()
  body.resize(Peer.CHUNK)
  fragment.append_array(body)
  host._receive("client",fragment,1)
 check(host._partial.size() == 2,"separate partial reliable messages are tracked")
 for entry in host._partial.values(): entry.time = -10000
 host.poll()
 check(host._partial.is_empty(),"reliable timeout removes all partial data safely")
 pump(host,client)
 check(client.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED,"host disconnect ends the guest connection")
 host.close()
 client.close()
 check(hb.stopped and cb.stopped,"closing peers closes native bridge")
 wire.endpoints.clear()
 await integration()
 print("EOS TRANSPORT TESTS: %d checks, %d failures"%[checks,failures])
 quit(0 if failures == 0 else 1)

func integration():
 # Exercise the actual SceneMultiplayer RPC path with the real FallSession,
 # including two locally-owned players. Only the EOS SDK boundary is mocked.
 var wire = Wire.new()
 var hb = Bridge.new(wire,"host")
 var cb = Bridge.new(wire,"client")
 var scopes = []
 var sessions = []
 for label in ["HostScope","ClientScope"]:
  var scope = Node.new()
  scope.name = label
  root.add_child(scope)
  var api = SceneMultiplayer.new()
  api.root_path = scope.get_path()
  set_multiplayer(api,scope.get_path())
  var room = Session.new()
  room.name = "Session"
  scope.add_child(room)
  room.net = Peer.new()
  room.transport_kind = "eos"
  room.hosting = label == "HostScope"
  room.net.ready.connect(room._eos_connected)
  room.net.failed.connect(func(message): printerr("FAIL: mock integration "+message))
  scopes.append(scope)
  sessions.append(room)
 var server = sessions[0]
 var guest = sessions[1]
 server.net.start(true,"",hb)
 for i in 3: await process_frame
 guest.net.start(false,server.room_code,cb)
 for i in 20: await process_frame
 check(server.online and guest.online,"real sessions attach online peers")
 check(server.ready_peers.has(2),"Godot RPC delivers protocol handshake through EOS adapter")
 guest.change_player(-1,"Guest one","Keyboard",166.67,33.33,false,5.0)
 guest.change_player(-2,"Guest two","Keyboard 2",100.0,20.0,false,-1.0)
 for i in 20: await process_frame
 check(server.roster.size() == 2 and guest.roster.size() == 2,"two local guest players replicate to host and back")
 if server.roster.size() == 2:
  check(server.roster[0].owner == 2 and server.roster[1].owner == 2,"replicated players retain authenticated owner")
 server.begin()
 for i in 10: await process_frame
 check(server.running and guest.running and server.seed_value == guest.seed_value,"start seed crosses actual Godot RPC transport")
 guest.close_session()
 for i in 5: await process_frame
 check(not server.ready_peers.has(2),"disconnected guest is removed from host session")
 check(guest.host(0) == OK and guest.net is ENetMultiplayerPeer,"same session switches from EOS to LAN after leaving")
 guest.close_session()
 server.close_session()
 for scope in scopes:
  set_multiplayer(null,scope.get_path())
  scope.queue_free()
 wire.endpoints.clear()
 await process_frame
