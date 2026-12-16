extends Node

# Standalone release-pack version of web/game/tests/eos_transport_test.gd,
# including the in-memory bridge because test files are excluded from exports.
# Uses real SceneMultiplayer RPCs and the shipped EOS peer, without SDK login.
const Board = preload("res://scripts/board.gd")

const Peer = preload("res://scripts/eos_peer.gd")
const Session = preload("res://scripts/session.gd")
var checks = 0
var failures = 0

class Wire:
 extends RefCounted
 var endpoints = {}
 var code = ""
 var owner = "host"
 var members = PackedStringArray()
 var pending = []
 var delivered = []
 var held = false
 var enforce_membership = false
 var early_rejections = 0
 func flush():
  if held: return
  var packets = pending
  pending = []
  for p in packets:
   if not endpoints.has(p.to): continue
   if enforce_membership and not p.from in endpoints[p.to].get_members():
    early_rejections += 1
    endpoints[p.from].connection_closed.emit(p.to)
    continue
   endpoints[p.to].packet_received.emit(p.from,p.bytes,p.channel)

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
 var visible_members = PackedStringArray()
 var configured_relays = false
 func _init(bus,user):
  wire = bus
  uid = user
  wire.endpoints[uid] = self
 func initialize(config,_cache):
  configured_relays = config.get("force_relays",false)
  return OK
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
  wire.members = PackedStringArray([uid])
  room_members_changed.emit(get_members())
  room_ready.emit(code,uid)
  return OK
 func join_room(code):
  if wire.code != code: return ERR_DOES_NOT_EXIST
  if not uid in wire.members: wire.members.append(uid)
  for endpoint in wire.endpoints.values():
   endpoint.room_members_changed.emit(endpoint.get_members())
  room_ready.emit(code,wire.owner)
  return OK
 func send_packet(to,data,channel,_reliable):
  if stopped: return ERR_UNCONFIGURED
  var p = {"from":uid,"to":to,"bytes":data.duplicate(),"channel":channel}
  wire.pending.append(p)
  wire.delivered.append(p)
  return OK
 func get_members(): return (visible_members if not visible_members.is_empty() else wire.members).duplicate()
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

func _ready(): run.call_deferred()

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
 delayed_membership()
 await integration()
 print("EOS TRANSPORT TESTS: %d checks, %d failures"%[checks,failures])
 get_tree().quit(0 if failures == 0 else 1)

func delayed_membership():
 # Model the native bridge rejecting traffic before its lobby cache catches up.
 # Joining the EOS lobby does not mean the host has received that update yet.
 var wire = Wire.new()
 wire.enforce_membership = true
 var hb = Bridge.new(wire,"host")
 var cb = Bridge.new(wire,"client")
 hb.visible_members = PackedStringArray(["host"])
 var host = Peer.new()
 var client = Peer.new()
 host.start(true,"",hb)
 host.poll()
 host.poll()
 client.start(false,host.room_code,cb)
 client._started_at = Time.get_ticks_msec()-Peer.CONNECT_TIMEOUT-1
 client.poll() # Authentication success gives lobby lookup a fresh budget.
 client._started_at = Time.get_ticks_msec()-Peer.CONNECT_TIMEOUT-1
 client.poll() # Room admission gives the host handshake a fresh budget.
 pump(host,client)
 check(wire.early_rejections == 0,"guest waits for host membership before sending connection traffic")
 check(client.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING,"delayed host membership keeps the guest pending")
 check(Time.get_ticks_msec()-client._started_at < 1000,"login and room lookup cannot consume the host handshake deadline")
 client._receive("intruder",host._header(Peer.HELLO),0)
 check(not client._host_contact,"a nonmember cannot trigger the guest handshake")
 hb.visible_members = PackedStringArray(["host","client"])
 hb.room_members_changed.emit(hb.visible_members)
 host.poll()
 wire.pending.clear() # Drop first offer to exercise the host's retry path.
 host._last_offer = -500
 pump(host,client)
 check(client.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED,"late host membership completes the handshake without reconnecting")
 check(hb.configured_relays and cb.configured_relays,"normal online connections force Epic relay on both ends")
 var admitted = host._peers.size()
 host._receive("client",client._header(Peer.HELLO),0)
 pump(host,client)
 check(host._peers.size() == admitted and client.get_unique_id() == 2,"repeated handshake packets do not allocate another player ID")
 host.close()
 client.close()
 wire.endpoints.clear()
 # An unresponsive/older host must report failure once and stop all traffic.
 wire = Wire.new()
 hb = Bridge.new(wire,"host")
 cb = Bridge.new(wire,"client")
 host = Peer.new()
 client = Peer.new()
 host.start(true,"",hb)
 host.poll()
 host.poll()
 var errors = []
 client.failed.connect(func(message): errors.append(message))
 client.start(false,host.room_code,cb)
 client.poll()
 client.poll()
 client._started_at = Time.get_ticks_msec()-Peer.CONNECT_TIMEOUT-1
 client.poll()
 client.poll()
 check(errors.size() == 1 and errors[0].contains("Room found") and cb.stopped,"host timeout emits one specific failure and closes the bridge")
 check(client.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED,"timeout stops the connecting state")
 host.close()
 client.close()
 wire.endpoints.clear()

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
  get_tree().root.add_child(scope)
  var api = SceneMultiplayer.new()
  api.root_path = scope.get_path()
  get_tree().set_multiplayer(api,scope.get_path())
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
 for i in 3: await get_tree().process_frame
 guest.net.start(false,server.room_code,cb)
 for i in 20: await get_tree().process_frame
 check(server.online and guest.online,"real sessions attach online peers")
 check(server.ready_peers.has(2),"Godot RPC delivers protocol handshake through EOS adapter")
 guest.change_player(-1,"Guest one","Keyboard",166.67,33.33,false,5.0)
 guest.change_player(-2,"Guest two","Keyboard 2",100.0,20.0,false,-1.0)
 for i in 20: await get_tree().process_frame
 check(server.roster.size() == 2 and guest.roster.size() == 2,"two local guest players replicate to host and back")
 if server.roster.size() == 2:
  check(server.roster[0].owner == 2 and server.roster[1].owner == 2,"replicated players retain authenticated owner")
 server.begin()
 for i in 10: await get_tree().process_frame
 check(server.running and guest.running and server.seed_value == guest.seed_value,"start seed crosses actual Godot RPC transport")
 var first = server.round_id
 var id = guest.roster[0].id
 var second = guest.roster[1].id
 var packets = []
 guest.garbage_arrived.connect(func(target,amount,hole,number): packets.append([target,amount,hole,number]))
 var state = Board.new().snapshot()
 state.lines = 13
 state.elapsed = 251
 guest.post_state(id,state)
 guest.attack(id,4)
 for i in 10: await get_tree().process_frame
 # Even an uncapped headless run must cross a publication deadline.
 server._process(Session.PUBLISH_INTERVAL)
 for i in 10: await get_tree().process_frame
 check(guest.states[id].get("lines",-1)==13 and server.states[id].get("lines",-1)==13,"owner and host agree on submitted state")
 check(packets.size()==1 and packets[0][0]==second and packets[0][1]==4,"immediate reliable attack via mock EOS")
 server.back_to_lobby()
 for i in 10: await get_tree().process_frame
 check(not guest.running,"lobby return synchronized")
 server.begin()
 for i in 12: await get_tree().process_frame
 check(guest.round_id==first+1 and guest.round_id==server.round_id,"same epoch after rematch")
 guest._submit_state.rpc_id(1,id,guest._pack(state),first)
 guest._attack.rpc_id(1,id,6,first)
 server._garbage.rpc_id(2,id,4,1,999,first)
 server._finish.rpc_id(2,second,first)
 server._state.rpc_id(2,id,server._pack(state),first)
 for i in 20: await get_tree().process_frame
 check(not server.states[id].has("grid") and not guest.states[id].has("grid") and guest.running and packets.size()==1,"late RPCs from prior round rejected")
 state.elapsed = 50
 state.lines = 1
 guest.post_state(id,state)
 guest.attack(id,2)
 for i in 10: await get_tree().process_frame
 # Even an uncapped headless run must cross a publication deadline.
 server._process(Session.PUBLISH_INTERVAL)
 for i in 10: await get_tree().process_frame
 check(server.states[id].get("lines",-1)==1 and guest.states[id].get("lines",-1)==1 and packets.size()==2 and packets[1][1]==2,"current epoch still accepted")
 guest.close_session()
 for i in 5: await get_tree().process_frame
 check(not server.ready_peers.has(2),"disconnected guest is removed from host session")
 check(guest.host(0) == OK and guest.net is ENetMultiplayerPeer,"same session switches from EOS to LAN after leaving")
 guest.close_session()
 server.close_session()
 for scope in scopes:
  get_tree().set_multiplayer(null,scope.get_path())
  scope.queue_free()
 wire.endpoints.clear()
 await get_tree().process_frame
