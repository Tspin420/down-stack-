extends SceneTree
const Board = preload("res://scripts/board.gd")
var checks = 0
var locks = 0

func advance(b, hz, action, immediate, frames):
 var dt = 1000.0/hz
 var edges = []
 for mask in [action,0]:
  if not immediate or not edges.is_empty() or not b.apply_input(mask,dt):
   edges.append(mask)
 b.step(dt,0,edges)
 for tick in range(1,frames*(hz/120)):
  b.step(dt,0)
 var snap = b.snapshot()
 snap.elapsed = snappedf(snap.elapsed,0.001)
 snap["queue"] = b.queue.duplicate()
 return snap

func compare(a,b,action,immediate,frames,context):
 var x = advance(a,120,action,immediate,frames)
 var y = advance(b,240,action,immediate,frames)
 checks += 1
 # A terminal event stops the clock on the first tick of the input.
 if not x.alive and not y.alive and absf(x.elapsed-y.elapsed)<=4.168:
  y.elapsed = x.elapsed
 if x != y:
  for key in x:
   if x[key] != y.get(key):
    push_error(str(context," mismatch ",key," ",x[key]," vs ",y.get(key)))
  return false
 return true

func _initialize():
 if Engine.physics_ticks_per_second != 240:
  push_error("Wrong candidate configuration")
  quit(1)
  return
 var rng = RandomNumberGenerator.new()
 var taps = [Board.LEFT,Board.RIGHT,Board.CW,Board.CCW,Board.HOLD]
 for immediate in [false,true]:
  for rows in range(1,5):
   var pair = [Board.new(77),Board.new(77)]
   for b in pair:
    b._spawn(6)
    b.rotation = 1
    for y in range(40-rows,40):
     b.grid[y].fill(8)
     b.grid[y][5] = 0
    b.grid[39-rows][0] = 2
   if not compare(pair[0],pair[1],Board.HARD,immediate,32,rows) or pair[0].lines != rows:
    push_error(str("clear fixture ",rows," got ",pair[0].lines))
    quit(1)
    return
  for i in 500:
   rng.seed = 915000+i
   var a = Board.new(i+1)
   var b = Board.new(i+1)
   for j in 80:
    var action = Board.HARD if j%5==4 else taps[rng.randi_range(0,4)]
    if not compare(a,b,action,immediate,15 if action==Board.HARD else 2,[i,j,immediate]):
     quit(1)
     return
    if not a.alive: break
   locks += a.pieces
 print("RATE PARITY PASS comparisons=",checks," placements=",locks)
 quit()
