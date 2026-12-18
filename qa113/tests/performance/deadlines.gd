extends SceneTree
const Board = preload("res://scripts/board.gd")
var failures := 0

func check(ok: bool, message: String):
 if not ok:
  failures += 1
  push_error(message)

func _initialize():
 for hz in [60,120,240,480]:
  var dt: float = 1000.0/hz
  # Start both clocks exactly on a step boundary.
  var b = Board.new(1)
  b.step(dt,Board.HARD)
  for i in range(1,hz/10):
   b.step(dt,0)
   check(b.piece==0,"early entry")
  b.step(dt,0)
  check(b.piece!=0,"late entry at %d Hz"%hz)
  b = Board.new(2)
  b.pos.y = b.ghost_y()
  for i in range(1,hz/2):
   b.step(dt,0)
   check(b.pieces==0,"early lock")
  b.step(dt,0)
  check(b.pieces==1,"late lock at %d Hz"%hz)
  b = Board.new(3,{},{"lock_ms":500.01,"entry_ms":100.01})
  b.pos.y=b.ghost_y()
  for i in hz/2: b.step(dt,0)
  check(b.pieces==0,"rounded down fractional lock")
  b.step(dt,0)
  for i in hz/10: b.step(dt,0)
  check(b.piece==0,"rounded down fractional entry")
  b.step(dt,0)
  check(b.piece!=0,"missed fractional entry")
  b = Board.new(4,{"das":83.333333,"arr":16.666667})
  var start = b.pos.x
  b.step(dt,0,[Board.RIGHT,0])
  check(b.pos.x==start+1,"lost same-step tap")
  b = Board.new(5,{"das":83.333333,"arr":16.666667})
  start = b.pos.x
  for tick in range(hz/10+1):
   b.step(dt,Board.RIGHT,[Board.RIGHT] if tick==0 else [])
   var expected = 1 + int(tick>=hz/12) + int(tick>=hz/10)
   check(b.pos.x==start+expected,"repeat mismatch at %d Hz"%hz)
  # A queued edge occurs at the start of its step, before elapsed time advances.
  b = Board.new(6)
  b.step(dt,0,[Board.HARD,0])
  for i in range(1,hz/10-1): b.step(dt,0)
  check(b.piece==0,"early entry after tap")
  b.step(dt,0)
  check(b.piece!=0 and b.pieces==1,"late entry after tap")
 if failures==0: print("DEADLINES PASS")
 quit(int(failures!=0))
