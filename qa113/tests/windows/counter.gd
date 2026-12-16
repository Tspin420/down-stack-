extends SceneTree
func _initialize():
 call_deferred("run")
func run():
 var app=load("res://main.tscn").instantiate()
 root.add_child(app)
 app.set_physics_process(false)
 root.size=Vector2i(2560,1440)
 app._local()
 var r=app.room
 r.change_player(-1,"P1","Keyboard",150,30)
 r.change_player(-2,"P2","Keyboard 2",150,30)
 assert(r.rules.garbage_ms==1000)
 r.begin()
 app.countdown=0
 for b in app.models.values():
  b.piece=6
  b.rotation=1
  b.pos=Vector2i(2,36)
  b.lock_clock=499
  for y in range(36,40):
   b.grid[y].fill(8)
   b.grid[y][4]=0
  b.grid[35][0]=2
 app._physics_process(0.01)
 for b in app.models.values():
  assert(b.sent==4 and b.pending.size()==1)
  assert(b.pending[0].remaining==1000)
  while b.piece==0 and b.alive: b.step(10,0)
  assert(b.pending[0].remaining==1000)
  b.step(990,0)
  assert(b.pending[0].remaining==10)
  b.step(0,b.HARD)
  assert(b.pending.size()==1)
  while b.piece==0 and b.alive: b.step(10,0)
  assert(b.pending[0].remaining==10)
  b.step(10,0)
  assert(b.pending[0].remaining==0)
  for i in 20: b.step(10,0)
  b.step(0,b.HARD)
  assert(b.pending.is_empty() and b.grid[39].count(8)==9)
 r.running=false
 app._round_finished("1:-1")
 for i in 6: await process_frame
 assert(app.back_button.is_visible_in_tree() and app.back_button.get_global_rect().end.y<100)
 print("PASS simultaneous quads, full 1000 ms of control on both sides, release, display and results")
 app.request_exit()
