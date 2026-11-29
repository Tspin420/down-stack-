extends SceneTree

# Integration smoke test on two separate CI runners. Uses the saved player-client
# credential, guest identities and forced EOS relay; never prints credentials.
const Session = preload("res://scripts/session.gd")
const Peer = preload("res://scripts/eos_peer.gd")
const Board = preload("res://scripts/board.gd")
var role = "host"
var code = ""
var force_relays = false
var room
var elapsed = 0.0
var retry_at = -1.0
var complete_at = -1.0
var reported = false
var started_match = false
var local_player_added = false
var round_observed = false
var garbage_observed = false
var peer_left = false
var published = false
var remote_state_observed = false

func _initialize():
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--role="): role = arg.trim_prefix("--role=")
  elif arg.begins_with("--code="): code = arg.trim_prefix("--code=")
  elif arg == "--force-relays": force_relays = true
 setup.call_deferred()

func setup():
 if not role in ["host","client"] or not Peer.valid_code(code):
  fail("Invalid test role or room code.")
  return
 if not Session.eos_available():
  fail("EOS binary or build credential is unavailable.")
  return
 room = Session.new()
 room.name = "Session"
 root.add_child(room)
 room.closed.connect(_closed)
 room.lobby_updated.connect(_lobby)
 room.started.connect(_started)
 room.garbage_arrived.connect(_garbage)
 _attempt()

func _attempt():
 retry_at = -1
 room.net.close()
 room.net = Peer.new()
 room.transport_kind = "eos"
 room.hosting = role == "host"
 room._hello_sent = false
 room.net.ready.connect(room._eos_connected)
 room.net.failed.connect(func(message): room.close_session(message))
 var error = room.net.start(role == "host",code,null,force_relays)
 if error != OK: fail("Could not start EOS bridge (error %d)."%error)

func _lobby():
 if not room.online or reported: return
 if not local_player_added:
  local_player_added = true
  room.change_player(-1,"Relay host" if role == "host" else "Relay guest","Test",166.67,33.33,false,-1.0)
 if role == "host" and room.roster.size() == 2 and room.screens == 2 and not started_match:
  started_match = true
  room.begin.call_deferred()

func _started(seed_value):
 round_observed = true
 # Dense board exercises fragmented compressed snapshots through real RPC.
 for player in room.roster:
  if player.owner == room.local_id():
   var board = Board.new(seed_value,{"soft_drop":-1.0},room.rules)
   for y in Board.H:
    for x in Board.W: board.grid[y][x] = (x+y)%8
   room.post_state(player.id,board.snapshot())
   published = true
 # Attack only after the peer has begun its round and submitted state.
 if role == "host":
  send_test_attack.call_deferred()

func send_test_attack():
 await create_timer(2.0).timeout
 if reported or not room.running: return
 for player in room.roster:
  if player.owner == 1: room.attack(player.id,4)

func _garbage(player_id,amount,_hole,_packet):
 if reported or amount != 4: return
 if role == "client" and player_id.begins_with(str(room.local_id())+":"):
  garbage_observed = true
  # Ack using an ordinary game RPC; host observes a returned attack.
  room.attack(player_id,4)
  complete_at = elapsed+2.0
 elif role == "host" and player_id.begins_with("1:"):
  garbage_observed = true

func _closed(_message):
 if reported: return
 if role == "client" and not round_observed and elapsed < 150:
  local_player_added = false
  retry_at = elapsed+3.0 # Other runner may still be finishing regression tests.
 else: fail("Online session closed before the relay test completed.")

func _process(delta):
 elapsed += delta
 if reported: return false
 if elapsed > 210:
  fail("Timed out waiting for the second runner and relay exchange.")
  return false
 if retry_at >= 0 and elapsed >= retry_at: _attempt()
 if room != null and room.online and round_observed:
  for player in room.roster:
   if player.owner != room.local_id() and room.states.get(player.id,{}).has("grid"):
    remote_state_observed = true
 if room != null and room.online and round_observed and garbage_observed and published and remote_state_observed:
  if role == "client" and complete_at >= 0 and elapsed >= complete_at:
   succeed()
  elif role == "host" and room.ready_peers.is_empty():
   peer_left = true
   succeed()
 return false

func succeed():
 if reported: return
 reported = true
 print("EOS LIVE PASS: "+role+" guest login, room membership, game RPC, board state, garbage exchange"+(" via forced relay" if force_relays else ""))
 room.close_session()
 # Exercise leave -> reinitialize platform without restarting SDK process.
 var probe = ClassDB.instantiate("DownstackEOS")
 var cfg = Peer.configuration()
 var cache = ProjectSettings.globalize_path("user://eos")
 if probe.initialize(cfg,cache) != OK:
  printerr("FAIL: EOS platform could not reopen after leaving.")
  probe.close()
  quit(1)
  return
 probe.close()
 quit(0)

func fail(message):
 if reported: return
 reported = true
 printerr("FAIL: EOS live test: "+message)
 if room != null: room.close_session()
 quit(1)
