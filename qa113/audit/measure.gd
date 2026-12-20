extends SceneTree
# Capture observations only. The expected values live outside Godot.
const Board = preload("res://scripts/board.gd")
const Handling = preload("res://scripts/handling.gd")
var hz = Engine.physics_ticks_per_second
var dt = 1000.0 / hz
var results = {"gravity":[], "arr":[], "lock":[]}

func falls():
 for level in 15:
  for shape in range(1,8):
   var b = Board.new(1)
   b._spawn(shape)
   b.lines = level*10
   var ticks = []
   for i in 25*hz:
    var before = b.pos.y
    b.step(dt,0)
    if b.pieces: break
    for j in range(b.pos.y-before): ticks.append(i+1)
   results.gravity.append(ticks)

func movement():
 for das in 11:
  for arr in 11:
   for key in [Board.LEFT,Board.RIGHT]:
    var b = Board.new(12,{"das":Handling.das_ms(das),"arr":Handling.arr_ms(arr)})
    b._spawn(1)
    var moves = []
    if b.has_method("apply_input"): b.apply_input(key,dt)
    for i in 2*hz:
     b.step(dt,key)
     if b.pos.x != 3: moves.append([i,b.pos.x-3])
     # Recenter horizontally to keep the wall from masking later repeats.
     b.pos.x = 3
    results.arr.append(moves)

func locks():
 for shape in range(1,8):
  for resets in [0,1,14,15,16,20]:
   var b = Board.new(1)
   b._spawn(shape)
   b.pos.y = b.ghost_y()
   var n = 0
   var count = 0
   while b.pieces==0 and n<4*hz:
    if n>0 and n%(hz/10)==0 and count<resets:
     if not b.move(1 if count%2==0 else -1):
      push_error("Grounded move failed")
     count+=1
    b.step(dt,0)
    n+=1
   results.lock.append([n,b.lock_resets,b.pieces])

func _initialize():
 if hz!=240 or Engine.max_physics_steps_per_frame!=16:
  push_error("Unexpected simulation configuration")
  quit(1)
  return
 falls()
 movement()
 locks()
 var file = FileAccess.open("res://observations.json",FileAccess.WRITE)
 file.store_string(JSON.stringify(results))
 file.close()
 print("MEASURED")
 quit()
