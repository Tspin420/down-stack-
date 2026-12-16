extends Node

const Board = preload("res://scripts/board.gd")
const TICK = 1000.0 / 120.0
var checks = 0
var failures = 0

func check(ok: bool, message: String):
 checks += 1
 if not ok:
  failures += 1
  printerr("FAIL ",message)

func check_view(board, stage: String):
 var view = board.render_snapshot()
 check(view == board.snapshot(),stage+" matches isolated snapshot")
 var landing = 0
 if board.piece:
  var at = board.pos
  while board.fits(at+Vector2i.DOWN): at.y += 1
  landing = at.y
 check(landing == view.ghost and landing == board.ghost_y(),stage+" matches landing")
 return view

func _ready():
 run.call_deferred()

func run():
 var b = Board.new(15)
 b._spawn(7)
 b.receive_garbage(2,1,7)
 var first = check_view(b,"initial")
 var frozen = b.snapshot()
 check(first.grid.is_read_only(),"grid is immutable")
 for row in first.grid: check(row.is_read_only(),"cached row is immutable")
 check(bytes_to_var(var_to_bytes(first)) == frozen,"cached view survives serialization")
 var independent = b.snapshot()
 independent.grid[0][0] = 3
 independent.next.clear()
 independent.pending[0].amount = 1
 check(first == frozen and b.snapshot() == frozen,"ordinary snapshot is isolated and editable")
 b.step(TICK,0)
 var second = check_view(b,"next tick")
 check(is_same(first.grid,second.grid),"unchanged grid reused")
 check(first == frozen and second.pending[0].remaining < first.pending[0].remaining,"packet timers advance independently")
 b.grid[Board.H-5][4] = 2
 var changed = check_view(b,"direct cell edit")
 check(not is_same(changed.grid,first.grid) and changed.ghost < first.ghost,"direct edit invalidates both caches")
 b.step(TICK,Board.LEFT)
 b.step(TICK,0)
 b.step(TICK,Board.LEFT)
 var moved = check_view(b,"movement")
 check(is_same(moved.grid,changed.grid) and moved.ghost > changed.ghost,"new landing on same field")
 b.step(TICK,Board.HOLD)
 check_view(b,"hold")
 b.step(TICK,Board.CW)
 check_view(b,"rotation")
 b.step(TICK,Board.HARD)
 check_view(b,"lock")
 check(b.piece == 0 and b.ghost_y() == 0,"no landing between pieces")
 for i in 15: b.step(TICK,0)
 check_view(b,"entry")
 b.pending[0].remaining = 0
 b._raise_garbage()
 check_view(b,"garbage")
 check(first == frozen,"retained frame never follows live grid")

 b = Board.new(39)
 for y in range(Board.H-4,Board.H):
  b.grid[y].fill(8)
  b.grid[y][5] = 0
 b._spawn(6)
 b.rotate(1)
 var well = check_view(b,"well")
 b.step(TICK,Board.HARD)
 var cleared = check_view(b,"clear")
 check(b.lines == 4 and well.grid[Board.H-1].count(8) == 9 and cleared.grid[Board.H-1].count(8) == 0,"clear invalidates grid without changing earlier view")
 for i in 30: b.step(TICK,0)
 check_view(b,"spawn after clear")
 check(cleared.flash.size() == 4 and b.render_snapshot().flash.is_empty(),"flash expires independently")

 var dice = RandomNumberGenerator.new()
 dice.seed = 5027
 for match_index in 8:
  b = Board.new(match_index+900,{},{"garbage_ms":100,"clear_ms":0,"entry_ms":0})
  for tick in 240:
   if tick % 73 == 0: b.receive_garbage(1,2,tick+1)
   var actions = [0,0,Board.LEFT,Board.RIGHT,Board.SOFT,Board.CW,Board.CCW,Board.HOLD]
   b.step(TICK,Board.HARD if tick % 21 == 20 else actions[dice.randi_range(0,actions.size()-1)])
   check_view(b,"mixed input %d,%d"%[match_index,tick])
   if not b.alive: break
 print("RENDER SNAPSHOTS ",checks," checks, ",failures," failures")
 get_tree().quit(1 if failures else 0)
