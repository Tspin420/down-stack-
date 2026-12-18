extends SceneTree
const Board = preload("res://scripts/board.gd")
const View = preload("res://scripts/board_view.gd")
var counts := [0,0,0]
var failed := false

func _initialize():
 run.call_deferred()

func check(ok: bool, message: String):
 if not ok:
  failed = true
  push_error(message)

func run():
 var b = Board.new(7,{},{"mode":"sprint"})
 var v = View.new()
 v.size = Vector2(800,800)
 v.player = {"name":"Sprint"}
 v.own = true
 v.data = b.render_snapshot()
 root.add_child(v)
 v._surround.draw.connect(func(): counts[0]+=1)
 v._stack.draw.connect(func(): counts[1]+=1)
 if "_clock" in v: v._clock.draw.connect(func(): counts[2]+=1)
 await process_frame
 await process_frame
 counts.fill(0)
 for i in 120:
  b.step(1000.0/120,0)
  v.data = b.render_snapshot()
  await process_frame
 print("Sprint redraws [surround, stack, clock] ",counts)
 check(counts == [0,0,120],"clock invalidation")
 if "_clock" in v:
  check(v._clock_width>0,"clock geometry missing")
  var width = v._clock_width
  v.size = Vector2(450,500)
  await process_frame
  check(v._clock_width != width,"clock resize")
 b = Board.new(5)
 v.own = false
 v.data = b.render_snapshot()
 await process_frame
 counts.fill(0)
 for i in 20:
  b.step(50,0)
  v.data = bytes_to_var(var_to_bytes(b.render_snapshot()))
  await process_frame
 print("Remote redraws ",counts)
 check(counts[1]==0,"unchanged stack")
 b.grid[39][3]=8
 v.data = bytes_to_var(var_to_bytes(b.render_snapshot()))
 await process_frame
 check(counts[1]==1,"remote board mutation")
 b.receive_garbage(3,2,1)
 v.data = b.render_snapshot()
 await process_frame
 check(counts[1]==2,"meter change")
 b.step(1000.0/120,Board.HARD)
 v.data = b.render_snapshot()
 await process_frame
 check(counts[1]==3,"lock")
 v.queue_free()
 if not failed: print("RENDER WORK PASS")
 quit(int(failed))
