extends Node
# Two simulated hours, 240 steps/second. Repeated grey-row doubles use normal
# piece locks, warning timers and clear delays. This does not simulate the GPU
# or audio device, network traffic or two hours of wall time.
const Board = preload("res://scripts/board.gd")
const Session = preload("res://scripts/session.gd")
const TICK = 1000.0/240.0

func _ready():
 run.call_deferred()

func stats(minutes: int, board):
 print("SOAK minute=",minutes," pieces=",board.pieces," lines=",board.lines,
  " objects=",Performance.get_monitor(Performance.OBJECT_COUNT),
  " orphans=",Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT),
  " resources=",Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
  " memory=",OS.get_static_memory_usage())

func run():
 var board = Board.new(31415)
 var room = Session.new()
 var bad = 0
 var last = {}
 var total = 0
 var initial_objects = 0
 var initial_orphans = 0
 for minute in 120:
  for tick in 14400:
   var drop = tick % 96 == 0
   if drop:
    if not board.alive or board.piece == 0:
     bad+=1
     break
    if board.pieces % 8 == 0:
     for y in range(Board.H-16,Board.H):
      board.grid[y].fill(8)
      board.grid[y][4]=0
      board.grid[y][5]=0
     board.grid[Board.H-17].fill(0)
     board.grid[Board.H-17][0]=2
    board.piece = 7
    board.rotation = 0
    board.pos = Vector2i(3,Board.SPAWN_Y)
    board.receive_garbage(1,2,board.pieces+1)
   board.step(TICK,0,[Board.HARD,0] if drop else [])
   last = board.render_snapshot(true)
   if tick%240 == 0:
    if last != board.snapshot() or not room._valid_state(room._unpack(room._pack(last))):
     bad += 1
   total += 1
  await get_tree().process_frame
  if minute == 1:
   initial_objects = Performance.get_monitor(Performance.OBJECT_COUNT)
   initial_orphans = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
   stats(minute+1,board)
  if (minute+1)%20==0: stats(minute+1,board)
  if bad>0:break
 if Performance.get_monitor(Performance.OBJECT_COUNT) > initial_objects+5: bad+=1
 if Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) > initial_orphans: bad+=1
 if total!=1728000 or board.pieces!=18000 or board.lines!=36000 or not board.pending.is_empty(): bad+=1
 room.free()
 print("BOARD SOAK ",total," steps, ",board.pieces," placements, ",board.lines," lines, ",bad," failures")
 get_tree().quit(1 if bad else 0)
