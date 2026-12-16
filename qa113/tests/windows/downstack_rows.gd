extends SceneTree
const Board = preload("res://scripts/board.gd")
var failures := 0
var placements := 0
var clears := 0
var compare_display := true

func _initialize():
 compare_display = not "--model-only" in OS.get_cmdline_user_args()
 run.call_deferred()

func check(ok: bool,detail: String):
 if not ok:
  if failures<8: printerr("FAIL ",detail)
  failures+=1

func filled_after_landing(board) -> Array:
 var filled: Array = board.grid.duplicate(true)
 var bottom := Vector2i(board.pos.x,board.ghost_y())
 for c in board.cells(): filled[bottom.y+c.y][bottom.x+c.x] = board.piece
 return filled

func compare_lock(board, filled: Array, ready: int = 0):
 var expected := []
 var completed := []
 for y in Board.H:
  if filled[y].has(0): expected.append(filled[y])
  else: completed.append(y)
 for i in completed.size(): expected.push_front(board._empty_row())
 var old_lines: int = board.lines
 board.previous_input=0
 board.step(0.0,Board.HARD)
 placements+=1
 clears+=completed.size()
 check(board.lines-old_lines==completed.size(),"line count at placement %d"%placements)
 check(board.flash_rows==completed,"only full rows cleared at placement %d"%placements)
 var risen := 0
 if ready and "garbage" in board.sounds:
  # An independent count of the new rows follows the old non-garbage floor marker.
  for i in range(1,ready+1):
   if board.grid[Board.H-i].count(8)==9: risen+=1
   else: break
  check(risen>0 and risen<=ready,"ready rows are visible below the old floor")
 check(expected.slice(risen,Board.H)==board.grid.slice(0,Board.H-risen),"all surviving rows and holes retain their order at placement %d"%placements)
 var snapshot: Dictionary = board.snapshot()
 check(snapshot.grid==board.grid,"visible board snapshot follows the model")
 if compare_display and not completed.is_empty() and float(board.rules.clear_ms)>0:
  var pre: PackedByteArray = snapshot.get("clear_frame",PackedByteArray())
  check(pre.size()==Board.VISIBLE_ROWS*Board.W,"completed line has a visible pre-collapse frame")
  if pre.size()==Board.VISIBLE_ROWS*Board.W:
   for y in Board.VISIBLE_ROWS:
    for x in Board.W:
     if pre[y*Board.W+x]!=filled[Board.VISIBLE_TOP+y][x]:
      check(false,"clear frame matches every cell before collapse")
      return
 return snapshot

func repeated_quads():
 var app=load("res://main.tscn").instantiate()
 root.add_child(app)
 app.set_physics_process(false)
 app._local()
 var room=app.room
 room.set_process(false)
 for device in [-1,-2]: room.change_player(device,"Dig "+str(-device),"Keyboard",150,30)
 room.begin()
 app.countdown=0
 var left=app.models["1:-1"]
 var right=app.models["1:-2"]
 for b in [left,right]:
  for y in range(Board.H-18,Board.H):
   b.grid[y].fill(8)
   b.grid[y][5 if y<Board.H-2 else 1]=0
 var floor_rows: Array = left.grid.slice(Board.H-2,Board.H).duplicate(true)
 for n in 4:
  for b in [left,right]:
   b._spawn(6)
   check(b.rotate(1),"vertical I can enter open shaft")
   var snapshot=compare_lock(b,filled_after_landing(b))
   var id="1:-1" if b==left else "1:-2"
   app.views[id].data=snapshot
   if compare_display:
    var view=app.views[id]
    check(view._clear_seconds>0,"the completed locations are visible on receipt")
    view._process(0.12)
    view.data=snapshot.duplicate(true)
    check(view._clear_seconds==0,"a repeated or final snapshot cannot replay a cleared row")
   room.post_state(id,snapshot)
   check(app.views[id].data.grid.slice(Board.H-2,Board.H)==floor_rows,"both local boards keep their two gray floor rows")
   check(room.states[id].grid==b.grid,"published and local wells agree")
   b.step(130,0)
   if compare_display: check(not b.snapshot().has("clear_frame"),"finished line effect never reappears")
 check(left.lines==16 and right.lines==16,"sixteen gray lines dug on each board")
 app.queue_free()

func random_digs():
 for seed_value in range(1,101):
  var b=Board.new(seed_value)
  var rng=RandomNumberGenerator.new()
  rng.seed=seed_value*6037
  var hole=rng.randi_range(1,8)
  for y in range(Board.H-12,Board.H):
   if rng.randf()<0.32: hole=rng.randi_range(1,8)
   b.grid[y].fill(8)
   b.grid[y][hole]=0
   if rng.randf()<0.18: b.grid[y][rng.randi_range(0,9)]=0
  for turn in 20:
   b._spawn(6 if turn%4==0 else 0)
   if not b.alive: break
   var poses=[]
   var best=-10000
   for rot in (1 if b.piece==7 else 4):
    b.rotation=rot
    for x in range(-2,Board.W):
     b.pos=Vector2i(x,Board.SPAWN_Y)
     if not b.fits(b.pos): continue
     var landed=filled_after_landing(b)
     var value=0
     for row in landed: value+=500 if not row.has(0) else 0
     value+=b.ghost_y()*8
     if value>best:
      poses.clear()
      best=value
     if value==best: poses.append(Vector3i(x,Board.SPAWN_Y,rot))
   if poses.is_empty(): break
   var pose=poses[rng.randi_range(0,poses.size()-1)]
   b.pos=Vector2i(pose.x,pose.y)
   b.rotation=pose.z
   compare_lock(b,filled_after_landing(b))

func irregular_rows():
 for mask in range(1,16):
  var b=Board.new(mask,{},{"clear_ms":120,"garbage_ms":0})
  for y in 4:
   b.grid[Board.H-4+y].fill(8)
   b.grid[Board.H-4+y][5]=0
   if not (mask&(1<<y)): b.grid[Board.H-4+y][2]=0
  b.grid[Board.H-5][0]=3
  b._spawn(6)
  b.rotate(1)
  compare_lock(b,filled_after_landing(b))
 var b=Board.new(3,{},{"clear_ms":0,"garbage_ms":0})
 b.grid[Board.H-1][2]=8
 b.receive_garbage(3,4,1)
 compare_lock(b,filled_after_landing(b),3)
 check(b.grid[Board.H-4][2]==8,"a simultaneous rise preserves the older gray block")
 var fast=Board.new(1,{},{"clear_ms":0,"entry_ms":0})
 for y in range(Board.H-4,Board.H):
  fast.grid[y].fill(8)
  fast.grid[y][5]=0
 fast._spawn(6)
 fast.rotate(1)
 var snapshot=compare_lock(fast,filled_after_landing(fast))
 check(not snapshot.has("clear_frame") and fast.piece!=0,"instant handling never holds a stale stack over the next piece")

func run():
 repeated_quads()
 irregular_rows()
 random_digs()
 print("ROW CONSERVATION ",placements," placements, ",clears," cleared rows, ",failures," failures")
 await process_frame
 quit(1 if failures else 0)
