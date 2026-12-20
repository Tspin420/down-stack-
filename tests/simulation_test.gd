extends SceneTree
const Board = preload("res://scripts/board.gd")
const Session = preload("res://scripts/session.gd")
var failed = false

func check(ok, message):
 if not ok:
  failed = true
  push_error(message)

func _initialize():
 var hz = Engine.physics_ticks_per_second
 check(hz == 240 and Engine.max_physics_steps_per_frame == 16, "Simulation settings")
 var dt = 1000.0 / hz
 var b = Board.new(3)
 var y = b.pos.y
 b.receive_garbage(2,3,1)
 for i in hz-1: b.step(dt,0)
 check(b.pos.y == y and b.pending[0].remaining > 0,"Early gravity or garbage")
 b.step(dt,0)
 check(b.pos.y == y+1 and b.pending[0].remaining == 0,"Late gravity or garbage")
 b = Board.new(7)
 b.step(dt,Board.HARD)
 for i in 23: b.step(dt,0)
 check(b.piece == 0,"Early entry")
 b.step(dt,0)
 check(b.piece != 0,"Late entry")
 b = Board.new(9,{"soft_drop":0.0})
 for i in 119: b.step(dt,Board.SOFT)
 check(b.pieces == 0,"Early lock")
 b.step(dt,Board.SOFT)
 check(b.pieces == 1,"Late lock")
 for fps in [30,60,120,144,240]:
  var session = Session.new()
  var sent = 0
  for i in fps:
   if session._advance_publication(1.0/fps): sent += 1
  check(sent == 20,"Snapshot count at %d fps" % fps)
  session.free()
 if not failed: print("SIMULATION PASS")
 quit(int(failed))
