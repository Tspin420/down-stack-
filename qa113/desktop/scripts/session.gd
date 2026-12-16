class_name FallSession
extends Node

signal lobby_updated
signal started(seed_value)
signal round_finished(winner_id)
signal garbage_arrived(player_id, amount, hole, packet_id)
signal closed(message)
signal connection_status(message: String)
signal room_created(code: String)

const Board = preload("res://scripts/board.gd")
const EOSPeer = preload("res://scripts/eos_peer.gd")
# Round tags are required on every game RPC. Refuse older builds at admission.
const PROTOCOL = 11
const PUBLISH_INTERVAL = 0.05
const MAX_WARNING_MS = 5000.0
const ADMISSION_RETRY_MS = 1000
const ADMISSION_TIMEOUT_MS = 15000
var online = false
var hosting = false
var running = false
var roster = []
var states = {}
var rules = {"clear_ms":120.0,"entry_ms":100.0,"garbage_ms":Board.DEFAULT_GARBAGE_WARNING_MS,"lock_ms":500.0,"mode":"versus"}
var screens = 1
var seed_value = 1
# A rematch may reuse a seed. The round number is independent and monotonic
# for the lifetime of this connection, including late spectator admission.
var round_id = 0
var _last_received_packet = 0
var net = ENetMultiplayerPeer.new()
var transport_kind = "local"
var room_code = ""
var _hello_sent = false
var _admission_started = -1
var _next_hello_at = 0
var _admitted = false
var _hello_error = OK
var packet_counter = 0
var attack_rng = RandomNumberGenerator.new()
var next_target = {}
var settle_clock = 0.0
var publish_clock = 0.0
var ready_peers = {}
var _disconnect_pending = false
var _previous_server_relay = null

func _ready():
 multiplayer.peer_connected.connect(_peer_connected)
 multiplayer.peer_disconnected.connect(_peer_disconnected)
 multiplayer.connected_to_server.connect(_connected)
 multiplayer.connection_failed.connect(func(): close_session("Could not reach host. Check address, UDP port and firewall."))
 multiplayer.server_disconnected.connect(func(): close_session("Host disconnected. The match has ended."))

func local_id() -> int:
 return multiplayer.get_unique_id() if online else 1

func make_local():
 online = false
 hosting = true
 transport_kind = "local"
 lobby_updated.emit()

func host(port: int) -> Error:
 if not net is ENetMultiplayerPeer: net = ENetMultiplayerPeer.new()
 transport_kind = "lan"
 var result = net.create_server(port,12)
 if result == OK:
  # All LAN messages travel directly between a seat and its host. Avoid
  # ENet relay notices to peers that are leaving in the same network poll.
  if multiplayer is SceneMultiplayer:
   _previous_server_relay = multiplayer.server_relay
   multiplayer.server_relay = false
  multiplayer.multiplayer_peer = net
  online = true
  hosting = true
  lobby_updated.emit()
 return result

func join(address: String,port: int) -> Error:
 if not net is ENetMultiplayerPeer: net = ENetMultiplayerPeer.new()
 transport_kind = "lan"
 var result = net.create_client(address,port)
 if result == OK:
  multiplayer.multiplayer_peer = net
  online = true
  hosting = false
 return result

static func eos_available() -> bool:
 return EOSPeer.available()

func host_eos() -> Error:
 return _start_eos(true,"")

func join_eos(code: String) -> Error:
 return _start_eos(false,code)

func _start_eos(as_host: bool,code: String) -> Error:
 if online: return ERR_ALREADY_IN_USE
 net.close()
 net = EOSPeer.new()
 transport_kind = "eos"
 hosting = as_host
 _hello_sent = false
 net.status_changed.connect(func(message): connection_status.emit(message))
 net.failed.connect(func(message): close_session(message))
 net.ready.connect(_eos_connected)
 var result = net.start(as_host,code)
 if result != OK:
  net.close()
  hosting = false
 return result

func _eos_connected():
 online = true
 room_code = net.room_code
 multiplayer.multiplayer_peer = net
 if hosting:
  room_created.emit(room_code)
  lobby_updated.emit()
 else:
  # An already-connected custom peer can be installed without emitting
  # connected_to_server; both routes use the same idempotent handshake.
  _connected.call_deferred()

func _connected():
 if not online or hosting or _admitted or _admission_started >= 0: return
 _admission_started = Time.get_ticks_msec()
 if transport_kind == "eos":
  print("[EOS] Transport ready; requesting game lobby admission")
  connection_status.emit("Host reached. Joining the game lobby...")
 _poll_admission(_admission_started)

func _poll_admission(now: int):
 if _admission_started < 0 or _admitted or hosting or not online: return
 if now-_admission_started >= ADMISSION_TIMEOUT_MS:
  if transport_kind == "eos": print("[EOS] Game lobby admission timed out")
  close_session("Host reached, but game lobby admission timed out. Check that both players use the same build.")
  return
 if now < _next_hello_at: return
 _next_hello_at = now+ADMISSION_RETRY_MS
 var result = _send_admission_request()
 _hello_sent = result == OK
 if result != OK and result != _hello_error and transport_kind == "eos":
  print("[EOS] Could not queue admission request: "+error_string(result))
 _hello_error = result

func _send_admission_request() -> Error:
 return rpc_id(1,&"_hello",PROTOCOL)

func close_session(message: String = ""):
 running = false
 round_id = 0
 net.close()
 multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
 if _previous_server_relay != null:
  multiplayer.server_relay = _previous_server_relay
  _previous_server_relay = null
 online = false
 hosting = false
 roster.clear()
 states.clear()
 ready_peers.clear()
 _disconnect_pending = false
 screens = 1
 room_code = ""
 _hello_sent = false
 _admission_started = -1
 _next_hello_at = 0
 _admitted = false
 _hello_error = OK
 closed.emit(message)

func _exit_tree():
 net.close()

func _peer_connected(_id: int):
 pass # A protocol handshake is required before joining the room.

@rpc("any_peer","call_remote","reliable")
func _hello(version: int):
 if not hosting: return
 var sender = multiplayer.get_remote_sender_id()
 if version != PROTOCOL:
  net.disconnect_peer(sender)
  return
 if ready_peers.has(sender):
  _lobby.rpc_id(sender,roster,rules,screens)
  return
 ready_peers[sender] = true
 _broadcast_lobby()
 if running:
  _start.rpc_id(sender,seed_value,round_id)
  for id in states:
   if states[id].has("grid"): _state.rpc_id(sender,id,_pack(states[id]),round_id)

func _peer_disconnected(id: int):
 if not hosting or not ready_peers.erase(id): return
 screens = ready_peers.size()+1
 if running:
  for p in roster:
   if p.owner == id and states.has(p.id): states[p.id].alive = false
 else:
  roster = roster.filter(func(p): return p.owner != id)
 # ENet can report multiple departures during one poll. Let it remove all
 # closed channels before we send an updated roster to the remaining peers.
 if not _disconnect_pending:
  _disconnect_pending = true
  _flush_disconnect.call_deferred()

func _flush_disconnect():
 if _disconnect_pending and hosting and online: _broadcast_lobby()

func change_player(device: int,player_name: String,device_name: String,das: float,arr: float,remove: bool = false,soft_drop: float = -1.0):
 if hosting: _change(local_id(),device,player_name,device_name,das,arr,remove,soft_drop)
 elif online: _request_player.rpc_id(1,device,player_name,device_name,das,arr,remove,soft_drop)

@rpc("any_peer","call_remote","reliable")
func _request_player(device: int,player_name: String,device_name: String,das: float,arr: float,remove: bool,soft_drop: float):
 if hosting and ready_peers.has(multiplayer.get_remote_sender_id()):
  _change(multiplayer.get_remote_sender_id(),device,player_name,device_name,das,arr,remove,soft_drop)

func _change(owner: int,device: int,player_name: String,device_name: String,das: float,arr: float,remove: bool,soft_drop: float):
 if running or device < -2 or device > 31 or not is_finite(das) or not is_finite(arr) or not is_finite(soft_drop): return
 if soft_drop < 0 and soft_drop != -1.0: return
 var id = str(owner)+":"+str(device)
 var index = -1
 for i in roster.size():
  if roster[i].id == id: index = i
 if remove:
  if index >= 0: roster.remove_at(index)
 elif index >= 0 or roster.size() < 4:
  var p = {"id":id,"owner":owner,"device":device,"name":player_name.strip_edges().substr(0,20),"input":device_name.substr(0,40),"das":clampf(das,83.3333,300.0),"arr":clampf(arr,16.6667,100.0),"soft_drop":clampf(soft_drop,-1.0,120.0)}
  if p.name.is_empty(): p.name = "Player "+str(roster.size()+1)
  if index >= 0: roster[index] = p
  else: roster.append(p)
 _broadcast_lobby()

func set_rules(clear_ms: float,garbage_ms: float):
 if not hosting or running: return
 if not is_finite(clear_ms) or not is_finite(garbage_ms): return
 clear_ms = clampf(clear_ms,-1.0,1000.0)
 garbage_ms = clampf(garbage_ms,0.0,MAX_WARNING_MS)
 if rules.clear_ms == clear_ms and rules.garbage_ms == garbage_ms: return
 rules.clear_ms = clear_ms
 rules.garbage_ms = garbage_ms
 _broadcast_lobby()

func _broadcast_lobby():
 _send_lobby()
 lobby_updated.emit()

func _send_lobby():
 _disconnect_pending = false
 screens = ready_peers.size()+1
 if online:
  for peer in ready_peers: _lobby.rpc_id(peer,roster,rules,screens)

@rpc("authority","call_local","reliable")
func _lobby(players: Array,settings: Dictionary,screen_count: int):
 if not hosting and not _admitted:
  _admitted = true
  _admission_started = -1
  if transport_kind == "eos":
   net.admission_pending = false
   print("[EOS] Game lobby admission confirmed")
 roster = players
 rules = settings
 screens = screen_count
 lobby_updated.emit()

func begin():
 if not hosting or running or roster.is_empty(): return
 seed_value = randi_range(1,2147483647)
 var epoch = round_id+1
 if online:
  for peer in ready_peers: _start.rpc_id(peer,seed_value,epoch)
 _start(seed_value,epoch)

@rpc("authority","call_remote","reliable")
func _start(value: int,epoch: int = 0):
 if epoch == 0 and not online: epoch = round_id+1
 if epoch <= round_id: return
 round_id = epoch
 publish_clock = 0.0
 _last_received_packet = 0
 seed_value = value
 running = true
 states.clear()
 next_target.clear()
 packet_counter = 0
 settle_clock = 0
 attack_rng.seed = seed_value+93
 for seat in roster.size():
  var id = roster[seat].id
  states[id] = {"alive":true}
  next_target[id] = (seat+1) % roster.size()
 started.emit(value)

func back_to_lobby():
 if not hosting: return
 if online:
  for peer in ready_peers: _return_to_lobby.rpc_id(peer,round_id)
 _return_to_lobby(round_id)

@rpc("authority","call_remote","reliable")
func _return_to_lobby(epoch: int):
 if epoch != round_id: return
 running = false
 if hosting:
  roster = roster.filter(func(p): return p.owner == 1 or ready_peers.has(p.owner))
 # Refresh locally before sending, as the host UI can apply rules on entry.
 lobby_updated.emit()
 if hosting: _send_lobby()

func post_state(id: String,data: Dictionary):
 if not running: return
 if not _owns(local_id(),id): return
 # Owners already have the latest state. Only send their board to other screens.
 states[id] = data
 if online and not hosting: _submit_state.rpc_id(1,id,_pack(data),round_id)

func _pack(data: Dictionary) -> PackedByteArray:
 return var_to_bytes(data).compress(FileAccess.COMPRESSION_DEFLATE)

func _unpack(payload: PackedByteArray) -> Dictionary:
 if payload.is_empty() or payload.size() > 8192: return {}
 var decoded = payload.decompress_dynamic(65536,FileAccess.COMPRESSION_DEFLATE)
 if decoded.is_empty(): return {}
 var result = bytes_to_var(decoded)
 return result if result is Dictionary else {}

func _owns(owner: int,id: String) -> bool:
 for p in roster:
  if p.id == id: return p.owner == owner
 return false

func _valid_state(data: Dictionary) -> bool:
 if not data.has_all(["grid","piece","rotation","x","y","held","next","alive","lines","pieces","sent","score","pending","ghost","label","elapsed","flash","combo","b2b"]): return false
 if not (data.elapsed is float or data.elapsed is int) or not is_finite(data.elapsed) or data.elapsed < 0 or data.elapsed > 9007199254740991: return false
 if not data.get("completed") is bool or not data.get("goal") is int or data.goal not in [0,40]: return false
 if not data.grid is Array or data.grid.size() != Board.H: return false
 for row in data.grid:
  if not row is Array or row.size() != Board.W: return false
  for value in row:
   if not value is int or value < 0 or value > 8: return false
 for key in ["piece","rotation","x","y","held","lines","pieces","sent","score","ghost","combo","b2b"]:
  if not data[key] is int: return false
 if data.combo < -1 or data.b2b < -1: return false
 if data.piece < 0 or data.piece > 7 or data.held < 0 or data.held > 7 or data.rotation < 0 or data.rotation > 3: return false
 if data.lines < 0 or data.pieces < 0 or data.sent < 0 or data.score < 0: return false
 # Piece origins can be outside the grid by an offset of the 4x4 rotation box.
 if data.x < -3 or data.x >= Board.W or data.y < -3 or data.y >= Board.H or data.ghost < -3 or data.ghost >= Board.H: return false
 if not data.next is Array or data.next.size() != 5: return false
 for n in data.next:
  if not n is int or n < 1 or n > 7: return false
 if not data.pending is Array or data.pending.size() > 128: return false
 var last_id = -1
 for p in data.pending:
  if not p is Dictionary or not p.has_all(["amount","remaining","hole","id"]): return false
  if not p.amount is int or p.amount < 1 or p.amount > Board.MAX_ATTACK: return false
  if not p.hole is int or p.hole < 0 or p.hole >= Board.W: return false
  if p.has("row_holes"): return false
  if not p.id is int or p.id <= last_id: return false
  last_id = p.id
  if not (p.remaining is float or p.remaining is int) or not is_finite(p.remaining) or p.remaining < 0 or p.remaining > MAX_WARNING_MS: return false
 if data.has("clear_frame"):
  if not data.clear_frame is PackedByteArray or data.clear_frame.size()!=Board.VISIBLE_ROWS*Board.W: return false
  for cell in data.clear_frame:
   if cell>8: return false
 if not data.label is String or data.label.length() > 40: return false
 if not data.flash is Array or data.flash.size() > 4: return false
 for v in data.flash:
  if not v is int or v < 0 or v >= Board.H: return false
 return data.alive is bool

@rpc("any_peer","call_remote","unreliable_ordered",1)
func _submit_state(id: String,payload: PackedByteArray,epoch: int):
 var owner = multiplayer.get_remote_sender_id()
 if not hosting or not ready_peers.has(owner) or not _owns(owner,id): return
 _receive_state(id,payload,epoch)

@rpc("authority","call_remote","unreliable_ordered",1)
func _state(id: String,payload: PackedByteArray,epoch: int = 0):
 _receive_state(id,payload,epoch)

func _receive_state(id: String,payload: PackedByteArray,epoch: int):
 # Snapshots and round control travel on separate channels. Check the round
 # and roster before decoding, including during the first countdown frame.
 if not running or epoch != round_id or epoch <= 0 or not states.has(id): return
 var data = _unpack(payload)
 if not _valid_state(data): return
 var prior = states[id]
 if data.elapsed < prior.get("elapsed",0) or (not prior.alive and data.alive): return
 states[id] = data

func attack(id: String,amount: int):
 if hosting: _route_attack(local_id(),id,amount)
 elif online: _attack.rpc_id(1,id,amount,round_id)

@rpc("any_peer","call_remote","reliable")
func _attack(id: String,amount: int,epoch: int):
 var owner = multiplayer.get_remote_sender_id()
 if hosting and epoch == round_id and ready_peers.has(owner): _route_attack(owner,id,amount)

func _route_attack(owner: int,id: String,amount: int):
 if not running or not _owns(owner,id) or amount < 1 or amount > Board.MAX_ATTACK: return
 if not states.get(id,{}).get("alive",false): return
 for turn in roster.size():
  var seat = (int(next_target[id])+turn) % roster.size()
  var target = roster[seat].id
  if target == id or not states.get(target,{}).get("alive",false): continue
  next_target[id] = (seat+1) % roster.size()
  packet_counter += 1
  var hole = attack_rng.randi_range(0,Board.W-1)
  if online:
   for peer in ready_peers: _garbage.rpc_id(peer,target,amount,hole,packet_counter,round_id)
  _garbage(target,amount,hole,packet_counter,round_id)
  return

@rpc("authority","call_remote","reliable")
func _garbage(id: String,amount: int,hole: int,number: int,epoch: int):
 if not running or epoch != round_id or number <= _last_received_packet or not states.has(id): return
 if amount < 1 or amount > Board.MAX_ATTACK or hole < 0 or hole >= Board.W: return
 _last_received_packet = number
 garbage_arrived.emit(id,amount,hole,number)

@rpc("authority","call_remote","reliable")
func _finish(winner_id: String,epoch: int):
 if not running or epoch != round_id: return
 running = false
 round_finished.emit(winner_id)

func _advance_publication(dt: float) -> bool:
 # Carry fractional frame time forward. After a hitch, send the latest state
 # once instead of replaying several identical snapshots to catch up.
 publish_clock += dt
 var slots = floori((publish_clock+1e-9)/PUBLISH_INTERVAL)
 if slots < 1: return false
 publish_clock = maxf(0.0,publish_clock-slots*PUBLISH_INTERVAL)
 return true

func _process(dt: float):
 if transport_kind == "eos" and not online and net.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTING:
  net.poll()
 if _admission_started >= 0: _poll_admission(Time.get_ticks_msec())
 if not hosting or not running: return
 if online and not ready_peers.is_empty() and _advance_publication(dt):
  for seat in roster:
   var state = states.get(seat.id)
   if not state or not state.has("grid"): continue
   var snapshot: PackedByteArray
   for peer in ready_peers:
    if peer == seat.owner: continue
    if snapshot.is_empty(): snapshot = _pack(state)
    _state.rpc_id(peer,seat.id,snapshot,round_id)
 # Counting can stop as soon as two surviving boards rule out a winner.
 var survivors := 0
 var winner := ""
 for p in roster:
  var state = states.get(p.id)
  if not state or state.alive:
   survivors += 1
   if survivors > 1: break
   winner = p.id
 if survivors == 0 or (roster.size() > 1 and survivors == 1):
  settle_clock += dt
  if settle_clock >= 0.2:
   if online:
    for peer in ready_peers: _finish.rpc_id(peer,winner,round_id)
   _finish(winner,round_id)
 else: settle_clock = 0
