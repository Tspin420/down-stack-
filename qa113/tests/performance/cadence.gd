extends SceneTree
const Board = preload("res://scripts/board.gd")
const Handling = preload("res://scripts/handling.gd")
const Session = preload("res://scripts/session.gd")
var failed := false

func check(ok: bool, what: String):
 if not ok:
  push_error(what)
  failed = true

func check_rate(hz: int):
 var dt := 1000.0/hz
 for level in range(11):
  var das := Handling.das_ms(level)
  var arr := Handling.arr_ms(level)
  var b = Board.new(8,{"das":das,"arr":arr})
  b._spawn(1)
  var x = b.pos.x
  b.apply_input(Board.RIGHT,dt)
  check(b.pos.x==x+1,"initial movement")
  var times = []
  for i in hz:
   var last = b.pos.x
   b.step(dt,Board.RIGHT)
   if b.pos.x!=last:
    var target = das+arr*times.size()
    times.append(snappedf(i*dt,0.001))
    check(i*dt>=target-0.001 and i*dt<target+dt+0.001,"DAS/ARR %d %d"%[level,hz])
   if times.size()==3: break
  check(times.size()==3,"repeat count")
  if level in [0,6,10]: print(hz," level ",level," repeats ",times)
 var b = Board.new(2)
 var y = b.pos.y
 b.receive_garbage(2,3,1)
 for i in hz-1: b.step(dt,0)
 check(b.pos.y==y and b.pending[0].remaining>0,"early gravity or garbage")
 b.step(dt,0)
 check(b.pos.y==y+1 and b.pending[0].remaining==0,"late gravity or garbage")
 check(absf(b.elapsed-1000.0)<0.00001,"elapsed")
 b.step(dt,Board.HARD)
 check(b.grid[39].count(8)==9,"missing garbage")
 b = Board.new(3)
 b._spawn(7)
 b.grid[39].fill(8)
 b.grid[39][4]=0
 b.grid[39][5]=0
 b.step(dt,Board.HARD)
 check(b.lines==1 and b.delay==220,"clear plus entry")
 var ticks := 0
 while b.piece==0 and ticks<hz:
  b.step(dt,0)
  ticks+=1
 check(ticks==ceili(220.0/dt),"clear time")
 print(hz," clear to spawn ms ",ticks*dt)
 var session = Session.new()
 var sent := 0
 for i in hz:
  if session._advance_publication(1.0/hz): sent+=1
 check(sent==20,"publication rate")
 session.free()

func _initialize():
 check(Engine.physics_ticks_per_second==240 and Engine.max_physics_steps_per_frame==16,"240 Hz and catch-up window")
 for hz in [120,240]: check_rate(hz)
 for rate in [-1,0,5,10,15,20,30,45,60,75,90,120]:
  var a = Board.new(9,{"soft_drop":rate})
  var b = Board.new(9,{"soft_drop":rate})
  a.apply_input(Board.SOFT,1000.0/120)
  b.apply_input(Board.SOFT,1000.0/240)
  for i in 60:
   a.step(1000.0/120,Board.SOFT)
   for j in 2: b.step(1000.0/240,Board.SOFT)
   check(a.pos==b.pos and a.score==b.score and a.piece==b.piece,"soft %d tick %d"%[rate,i])
 if not failed: print("CADENCE PASS")
 quit(int(failed))
