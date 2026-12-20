extends Node
# Reproducible model test. No OS input, remote connections or player profile.
const Board = preload("res://scripts/board.gd")
const Session = preload("res://scripts/session.gd")
const DT = 1000.0/240.0
var TARGET := 250000
var room = Session.new()
var shard = 0
var current_seed = 0
var batch = 0
var frame = 0
var history = []
var ticks = 0
var locks = 0
var cleared = 0
var packets = 0
var games = 0
var checks = 0
var bags = 0
var action_count = 0
var garbage_rows = 0

func _ready():
 shard = int(OS.get_cmdline_user_args()[0])
 batch = int(OS.get_environment("GITHUB_RUN_NUMBER"))
 print("Stress batch=",batch," shard=",shard)
 if OS.get_cmdline_user_args().has("--quick"): TARGET = 75000
 run.call_deferred()

func problem(reason):
 printerr("FAIL ", reason, " shard=",shard," seed=", current_seed," tick=",frame," recent=", history)
 return false

func occupied(board):
 var n = 0
 for row in board.grid:
  n += Board.W-row.count(0)
 return n

func validate(board, twin):
 var snap = board.snapshot()
 if snap != twin.snapshot() or board.queue != twin.queue:
  return problem("replay diverged")
 if snap != board.render_snapshot() or snap != twin.render_snapshot(true):
  return problem("stale render snapshot")
 if not room._valid_state(room._unpack(room._pack(snap))):
  return problem("own snapshot rejected by session")
 if board.alive and board.piece:
  var landing = Vector2i(board.pos.x,snap.ghost)
  if not board.fits(board.pos) or landing.y<board.pos.y or not board.fits(landing) or board.fits(landing+Vector2i.DOWN):
   return problem("invalid active piece or ghost")
 checks += 1
 return true

func play_one():
 var rng = RandomNumberGenerator.new()
 rng.seed = current_seed
 var tune = {"das":[83.3333,166.6667,300.0][rng.randi_range(0,2)],"arr":[16.6667,33.3333,100.0][rng.randi_range(0,2)],"soft_drop":[-1.0,0.0,30.0,90.0,120.0][rng.randi_range(0,4)]}
 var rules = {"mode":"sprint" if current_seed%7==0 else "versus","entry_ms":[0.0,100.0][current_seed%2],"clear_ms":[0.0,120.0,-1.0][current_seed%3]}
 var a = Board.new(current_seed,tune,rules)
 var b = Board.new(current_seed,tune.duplicate(),rules.duplicate())
 var count = 0
 var mask = 0
 history.clear()
 # Some trials start high in gravity or in a dig with a nearly full bottom.
 if rules.mode=="versus" and current_seed%5==0:
  a.lines = rng.randi_range(90,170)
  b.lines = a.lines
 if current_seed%3==0:
  var hole = rng.randi_range(0,9)
  for y in range(Board.H-rng.randi_range(1,8),Board.H):
   a.grid[y].fill(8)
   a.grid[y][hole]=0
   b.grid[y]=a.grid[y].duplicate()
  count = occupied(a)
 for tick in 12000:
  frame = tick
  var packet = []
  if tick%47==0 and rng.randi_range(0,3)==0:
   var amount = rng.randi_range(1,6)
   var column = rng.randi_range(0,9)
   packet=[amount,column,tick]
   var expected = rules.mode!="sprint"
   if a.receive_garbage(amount,column,tick)!=expected or b.receive_garbage(amount,column,tick)!=expected:
    return problem("garbage acceptance")
   if a.receive_garbage(amount,column,tick):
    return problem("duplicate packet accepted")
   if expected: packets+=1
  var edges = []
  if rng.randi_range(0,19)==0:
   a.reset_input()
   b.reset_input()
   mask=0
  if rng.randi_range(0,3)==0:
   mask = rng.randi_range(0,7)
   edges.append(mask)
  if rng.randi_range(0,3)==0:
   var key = [Board.CW,Board.CCW,Board.HOLD,Board.LEFT,Board.RIGHT,Board.SOFT][rng.randi_range(0,5)]
   edges.append(mask|key)
   edges.append(mask)
  if rng.randi_range(0,10)==0:
   edges.append(mask|Board.HARD)
   edges.append(mask)
  if not edges.is_empty() or not packet.is_empty():
   history.append([tick,packet,edges,mask])
   if history.size()>12: history.pop_front()
  action_count+=edges.size()
  var before = a.pieces
  var lines = a.lines
  var sent = a.sent
  var result = a.step(DT,mask,edges)
  # Compare immediate event delivery with the fixed-step reference.
  var applied = 0
  var cues = []
  for edge in edges:
   if not b.apply_input(edge,DT): break
   cues.append_array(b.sounds)
   applied += 1
  var twin_result = b.step(DT,mask,edges.slice(applied))
  cues.append_array(b.sounds)
  ticks+=1
  if result!=twin_result or a.sounds!=cues or a.impacts!=b.impacts or a.alive!=b.alive:
   return problem("different outcomes from identical inputs")
  var attack = 0
  for event in result: attack+=event.attack
  if a.sent-sent!=attack or (rules.mode=="sprint" and attack!=0):
   return problem("outgoing attack accounting")
  if a.pieces!=before:
   var rows = a.lines-lines
   if a.pieces-before!=1 or rows<0 or rows>4 or a.sounds.count("lock")+a.sounds.count("soft")!=1:
    return problem("lock/clear/sound count")
   locks+=1
   cleared+=rows
   var predicted = count+4-10*rows
   count = occupied(a)
   if a.alive:
    var extra = count-predicted
    if extra<0 or extra%9!=0 or (extra>0)!=a.sounds.has("garbage") or (rows>0 and extra>0):
     return problem("settled block conservation")
    garbage_rows+=int(extra/9.0)
  if tick%97==0 or a.pieces!=before or not a.alive:
   if not validate(a,b): return false
  if not a.alive or a.completed or locks>=TARGET: return true
 return problem("round did not terminate")

func run():
 var bag_board = Board.new(240000+batch*4+shard)
 for n in 10000:
  var group = [bag_board.piece]
  for i in 6:
   bag_board._spawn()
   group.append(bag_board.piece)
  group.sort()
  if group != [1,2,3,4,5,6,7]:
   room.free()
   printerr("FAIL shard=",shard," seven-bag index=",n)
   get_tree().quit(1)
   return
  bags+=1
  bag_board._spawn()
 while locks<TARGET:
  current_seed=240000000+batch*4000000+shard*1000000+games
  if not play_one():
   room.free()
   get_tree().quit(1)
   return
  games+=1
  if games%200==0:
   print("progress ",shard," ",games," games ",locks," locks ",OS.get_static_memory_usage()," bytes")
   await get_tree().process_frame
 room.free()
 if cleared==0 or garbage_rows==0 or action_count<TARGET:
  printerr("FAIL missing coverage")
  get_tree().quit(1)
  return
 print("FUZZ PASS ",JSON.stringify({"batch":batch,"shard":shard,"trials":games,"locks":locks,"lines":cleared,"ticks":ticks,"bags":bags,"packets":packets,"raised":garbage_rows,"transitions":action_count,"snapshots":checks}))
 get_tree().quit(0)
