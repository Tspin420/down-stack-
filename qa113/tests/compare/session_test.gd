extends Node

# Run with the native Godot release test harness in each client pack.
const Board = preload("res://scripts/board.gd")
const Session = preload("res://scripts/session.gd")
var checks = 0
var failed = 0

class CountingSession:
 extends "res://scripts/session.gd"
 var encodes = 0
 var decodes = 0
 func _pack(data: Dictionary) -> PackedByteArray:
  encodes += 1
  return super._pack(data)
 func _unpack(payload: PackedByteArray) -> Dictionary:
  decodes += 1
  return super._unpack(payload)

func check(test: bool,message: String):
 checks += 1
 if not test:
  failed += 1
  printerr("FAIL ",message)

func _ready():
 run.call_deferred()

func run():
 test_validation()
 test_rematch()
 test_send_clock()
 print("SESSION TESTS: ",checks," checks, ",failed," failures")
 get_tree().quit(1 if failed else 0)

func test_validation():
 var session = Session.new()
 var b = Board.new(42,{},{"garbage_ms":5000.0})
 b.receive_garbage(4,5,1)
 b.receive_garbage(8,6,2)
 var s = session._unpack(session._pack(b.snapshot()))
 check(session._valid_state(s),"real snapshot with two packets and five-second warnings")
 for value in ["oops",null,false,INF,-INF,NAN,-1.0,1e24]:
  s.elapsed = value
  check(not session._valid_state(s),"invalid elapsed "+str(value))
 s.elapsed = 12345
 for value in ["10",null,true,INF,-INF,NAN,-1.0,5001]:
  s.pending[0].remaining = value
  check(not session._valid_state(s),"invalid warning "+str(value))
 s.pending[0].remaining = 0
 check(session._valid_state(s),"ready queue and integer clock")
 for value in ["1",null,false,-1,0,1]:
  s.pending[1].id = value
  check(not session._valid_state(s),"invalid or repeated attack ID "+str(value))
 s.pending[1].id = 2
 for field in ["x","y","ghost","lines","pieces","sent","score","completed","goal"]:
  var saved = s[field]
  s[field] = -100
  check(not session._valid_state(s),"invalid "+field)
  s[field] = saved
 check(session._valid_state(s),"restored valid state")
 check(session._unpack(PackedByteArray()).is_empty(),"empty payload")
 var oversized = PackedByteArray()
 oversized.resize(8193)
 check(session._unpack(oversized).is_empty(),"oversized payload")
 session.free()

func test_rematch():
 var room = CountingSession.new()
 add_child(room)
 room.set_process(false)
 room.make_local()
 room.set_rules(120,0)
 check(room.rules.garbage_ms == 0,"zero warning allowed")
 room.set_rules(-1,5000)
 check(room.rules.garbage_ms == 5000 and room.rules.clear_ms == -1,"classic and longest warning allowed")
 room.set_rules(0,NAN)
 check(room.rules.garbage_ms == 5000 and room.rules.clear_ms == -1,"invalid lobby times ignored")
 room.change_player(-1,"Host","Keyboard",150,30)
 # Direct calls use Godot's no-remote-sender ID as the simulated guest.
 var owner = room.multiplayer.get_remote_sender_id()
 room.ready_peers[owner] = true
 room._change(owner,-1,"Guest","Keyboard",150,30,false,-1.0)
 var a = room.roster[0].id
 var b = room.roster[1].id
 var packets = []
 var winners = []
 room.garbage_arrived.connect(func(id,amount,hole,number): packets.append([id,amount,hole,number]))
 room.round_finished.connect(func(id): winners.append(id))
 room.begin()
 var first = room.round_id
 var seed_value = room.seed_value
 var data = Board.new(seed_value).snapshot()
 data.lines = 13
 data.elapsed = 500.0
 var old_packet = room._pack(data)
 room._submit_state(b,old_packet,first)
 check(room.states[b].get("lines") == 13,"current owner submission accepted")
 room._attack(b,2,first)
 check(packets.size() == 1 and packets[0][0] == a,"current attack arrives immediately")
 room.back_to_lobby()
 room._start(seed_value)
 var current = room.round_id
 check(current > first and room.running,"new epoch despite repeating the same seed")
 room._start(seed_value+1,first)
 room._start(seed_value+1,current)
 check(room.seed_value == seed_value and room.round_id == current,"delayed or duplicate start ignored")
 var before = room.decodes
 room._submit_state(b,old_packet,first)
 room._submit_state(a,old_packet,current)
 room._state(a,old_packet)
 room._state(a,old_packet,first)
 room._state("missing",old_packet,current)
 check(room.decodes == before and not room.states[b].has("grid") and not room.states[a].has("grid"),"old, untagged, unknown and unowned states rejected before decode")
 room._attack(b,5,first)
 room._garbage(a,5,3,99,first)
 room._finish(b,first)
 room._return_to_lobby(first)
 check(room.running and winners.is_empty() and packets.size() == 1,"expired attacks, finish and lobby return ignored")
 room._attack(b,3,current)
 room._garbage(a,3,4,1,current)
 check(packets.size() == 2 and packets.back()[1] == 3 and packets.back()[3] == 1,"new ID sequence starts cleanly and duplicates are silent")
 room._state(a,old_packet,current)
 check(room.states[a].get("lines") == 13,"current snapshot accepted")
 data.lines = 12
 data.elapsed = 499
 room._state(a,room._pack(data),current)
 check(room.states[a].lines == 13,"older snapshot cannot rewind elapsed time")
 data.elapsed = 501
 data.alive = false
 room._state(a,room._pack(data),current)
 data.elapsed = 502
 data.alive = true
 room._state(a,room._pack(data),current)
 check(not room.states[a].alive,"late snapshot cannot revive an eliminated seat")
 room._finish(b,current)
 room._finish(a,current)
 check(winners == [b] and not room.running,"finish delivered exactly once")
 room.close_session()
 check(room.round_id == 0,"leaving clears the previous host's epoch")
 room.free()

func test_send_clock():
 var room = CountingSession.new()
 for rate in [20,30,60,75,90,120,144,165,240,360]:
  room.publish_clock = 0.0
  var slots = 0
  for frame in 10*rate:
   if room._advance_publication(1.0/rate): slots += 1
  check(slots == 200,"20 Hz publication at "+str(rate)+" FPS")
 room.publish_clock = 0.0
 check(room._advance_publication(0.275) and absf(room.publish_clock-0.025) < 1e-8,"a hitch skips expired slots and retains phase")
 check(not room._advance_publication(0.024) and room._advance_publication(0.001),"no catch-up burst")
 room.hosting = true
 room.online = true
 room.running = true
 room.roster = [{"id":"seat"}]
 room.states = {"seat":Board.new().snapshot()}
 room._process(0.1)
 check(room.encodes == 0,"no compression without receivers")
 room.ready_peers[2] = true
 room.states = {"seat":{"alive":true}}
 room._process(0.1)
 check(room.encodes == 0,"no compression of incomplete countdown states")
 if Session.PROTOCOL == 11:
  room.roster[0].owner = 2
  room.states = {"seat":Board.new().snapshot()}
  room._process(0.1)
  check(room.encodes == 0,"no compression for owner-only delivery")
 room.free()
