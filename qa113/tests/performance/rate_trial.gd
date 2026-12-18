extends SceneTree
# Synthetic keyboard replay. Timings exclude GPU, audio, network and display latency.
var failed := false
const Board=preload("res://scripts/board.gd")
const Stream=preload("res://scripts/input_stream.gd")
const Settings=preload("res://scripts/input_settings.gd")
const View=preload("res://scripts/board_view.gd")
const Handling=preload("res://scripts/handling.gd")
var stream=Stream.new()
var view=View.new()
func tap(key):
 var e=InputEventKey.new()
 e.physical_keycode=key
 e.keycode=key
 e.pressed=true
 stream.feed(e)
 e.pressed=false
 stream.feed(e)
func run(hz):
 var b=Board.new(11)
 var ticks=hz*60
 var t0=Time.get_ticks_usec()
 var moves=0
 var taps=0
 var drops=0
 for i in ticks:
  if not b.alive: b=Board.new(11+2*i/hz)
  var j=i%(hz/2)
  if j==0: tap(KEY_X)
  if j==hz/10: tap(KEY_RIGHT if (2*i/hz)%2 else KEY_LEFT)
  if j==hz/4: tap(KEY_SPACE)
  var f=stream.take(-1)
  if f.changes.size()==2: taps+=1
  b.step(1000.0/hz,f.held,f.changes)
  if "move" in b.sounds: moves+=1
  if "drop" in b.sounds: drops+=1
  view.data=b.render_snapshot(true)
 if taps!=360 or drops!=120: failed=true
 print(hz," ms/sec ", (Time.get_ticks_usec()-t0)/60000.0," taps ",taps," moves ",moves," drops ",drops)
func _initialize():
 print("Hz ",Engine.physics_ticks_per_second," step cap ",Engine.max_physics_steps_per_frame)
 if Engine.physics_ticks_per_second!=240 or Engine.max_physics_steps_per_frame!=16: failed=true
 view.own=true
 stream.configure(Settings.new(),{-1:Settings.defaults(-1)})
 for i in 5:
  for j in 3: run([120,240,480][(i+j)%3])
 for hz in [120,240,480]:
  for level in [6,7,8,9,10]:
   var b=Board.new(1,{"das":Handling.das_ms(10),"arr":Handling.arr_ms(level)})
   var x=b.pos.x
   var stamps=[]
   for i in hz/3:
    b.step(1000.0/hz,Board.RIGHT,[Board.RIGHT] if i==0 else [])
    if b.pos.x!=x:
     stamps.append(snappedf(i*1000.0/hz,0.01))
     x=b.pos.x
   print(hz," ARR ",level," ",stamps)
 view.free()
 if not failed: print("RATE TRIAL PASS")
 quit(int(failed))
