extends Node

const Board = preload("res://scripts/board.gd")
const Main = preload("res://scripts/main.gd")
const TICK = 1000.0 / 240.0
var checks = 0
var failed = 0

func _ready():
 run.call_deferred()

func check(ok, detail):
 checks += 1
 if not ok:
  failed += 1
  printerr("FAIL ", detail)

func near(a, b):
 return absf(a - b) < 0.00001

func rows(board):
 var total = 0
 for row in board.grid:
  if row.count(8) == 9: total += 1
 return total

func tick(board, count):
 for i in count: board.step(TICK, 0)

func ready_for_drop(board, count):
 # One I placement that clears exactly count lines, without a perfect clear.
 for row in board.grid: row.fill(0)
 for y in range(Board.H - count, Board.H):
  board.grid[y].fill(3)
  board.grid[y][5] = 0
 board.grid[Board.H-1-count][0] = 4
 board.piece = 6 if count else 7
 board.rotation = 1 if count else 0
 board.pos = Vector2i(3, Board.SPAWN_Y)
 board.last_rotate = false

func drop(board, count = 0):
 check(board.piece != 0, "drop only while control is available")
 ready_for_drop(board, count)
 board.step(TICK, 0, [Board.HARD, 0])

func await_piece(board):
 var before = board.pending.duplicate(true)
 var ticks = 0
 while board.piece == 0 and ticks < 300:
  board.step(TICK, 0)
  ticks += 1
 check(board.piece != 0 and board.alive, "next piece spawned")
 check(board.pending == before, "clear and entry preserve all packet timers")
 return ticks

func test_boundaries():
 for count in [239, 240, 241]:
  var b = Board.new(42)
  b.receive_garbage(6, 3, 1)
  check(b.snapshot().pending[0].remaining == 1000.0, "immediate warning")
  tick(b, count-1)
  check(rows(b) == 0 and b.pending.size() == 1, "expiry alone never raises")
  drop(b)
  check(rows(b) == (0 if count < 240 else 6), "non-clear at tick " + str(count))
  print("CONTROL tick ", count, " raised ", rows(b))
 for count in [1, 239, 240, 300]:
  var b = Board.new(3)
  b.receive_garbage(6, 0, 1)
  tick(b, count-1)
  drop(b, 4)
  check(b.sent == 0 and rows(b) == 0 and b.pending.size() == 1 and b.pending[0].amount == 2, "quad cancels four and blocks two")
  check(near(b.pending[0].remaining, maxf(0, 1000-count*TICK)), "partial cancellation keeps elapsed time")
  await_piece(b)
  tick(b, maxi(0,239-count))
  drop(b)
  check(b.pending.is_empty() and rows(b) == 2, "release only the two remaining rows")

func test_pauses():
 for clear in [0, 120, -1]:
  var b = Board.new(2, {}, {"clear_ms":clear})
  drop(b, 4)
  b.receive_garbage(5, 1, 1)
  var paused = await_piece(b)
  check(paused > 0 and b.pending[0].remaining == 1000.0, "received while waiting for a piece")
  print("CONTROL clear ", clear, " paused ", paused, " ticks, remaining ", b.pending[0].remaining)
  tick(b, 119)
  drop(b)
  check(near(b.pending[0].remaining, 500), "first half-second spent")
  tick(b, 4)
  b.receive_garbage(3, 5, 2)
  await_piece(b)
  check(near(b.pending[0].remaining, 500) and b.pending[1].remaining == 1000, "separate timers across entry")
  tick(b, 119)
  drop(b)
  check(rows(b) == 5 and b.pending.size() == 1 and near(b.pending[0].remaining, 500), "only the older attack is ready")
  await_piece(b)
  tick(b, 119)
  # Use the live board here to ensure the original five remain in place.
  b.step(TICK, 0, [Board.HARD, 0])
  check(rows(b) == 8 and b.pending.is_empty(), "second attack rises after its own active second")
 var b = Board.new(8)
 b.receive_garbage(6, 7, 1)
 tick(b, 119)
 drop(b, 4)
 check(near(b.pending[0].remaining, 500.0), "quad midway preserves half the warning")
 tick(b, 6)
 b.receive_garbage(1, 0, 2)
 await_piece(b)
 check(near(b.pending[0].remaining, 500.0) and b.pending[1].remaining == 1000, "mid-clear delivery pauses independently")
 tick(b, 119)
 drop(b)
 check(rows(b) == 2 and b.pending.size() == 1 and near(b.pending[0].remaining, 500.0), "mid-clear delivery never inherits the old deadline")
 b = Board.new(8)
 b.receive_garbage(4, 1, 1)
 tick(b, 239)
 for i in 2:
  drop(b, 1)
  check(rows(b) == 0 and b.pending[0].amount == 4 and b.pending[0].remaining == 0, "a zero-attack single blocks ready rows")
  await_piece(b)
 drop(b)
 check(rows(b) == 4 and b.pending.is_empty(), "first non-clear after blocking")
 b = Board.new(12, {}, {"garbage_ms":500.0,"entry_ms":0.0,"clear_ms":0.0})
 b.receive_garbage(2, 5, 1)
 b.step(TICK, 0, [Board.HOLD, 0, Board.LEFT, 0, Board.CW, 0])
 check(near(b.pending[0].remaining,500-TICK), "hold and input bursts spend one tick")
 tick(b, 118)
 drop(b, 4)
 check(b.piece != 0 and b.pending.is_empty() and b.sent == 2 and rows(b) == 0, "counter sends excess at a custom deadline")
 b = Board.new(7, {}, {"garbage_ms":0.0})
 b.receive_garbage(9, 2, 1)
 drop(b)
 check(rows(b) == 9, "zero warning keeps existing packet size")
 b = Board.new(8, {}, {"mode":"sprint"})
 b.receive_garbage(4, 1, 1)
 drop(b, 2)
 tick(b, 12)
 check(b.pending.is_empty() and b.sent == 0 and near(b.elapsed,13*TICK), "sprint timer still runs during entry")

func test_match():
 var app = Main.new()
 get_tree().root.add_child(app)
 app.set_physics_process(false)
 app._local()
 app.room.set_process(false)
 check(app.garbage_field.value == 1000 and app.room.rules.garbage_ms == 1000, "lobby and room defaults")
 app.garbage_field.value = 750
 app._apply_rules()
 check(app.room.rules.garbage_ms == 750, "custom lobby warning is respected")
 app.garbage_field.value = 1000
 app._apply_rules()
 for device in [-1,-2]: app.room.change_player(device, "Test", "Keyboard", 150, 30)
 app.room.begin()
 app._window_focus_changed(true)
 app.countdown = 0
 check(app.models.size() == 2, "local seats")
 for b in app.models.values(): ready_for_drop(b, 4)
 for device in [-1,-2]: app.input_stream.devices[device].changes.assign([Board.HARD,0])
 app._physics_process(1.0/240.0)
 for id in app.models:
  var b = app.models[id]
  check(b.sent == 4 and b.pending.size() == 1 and b.pending[0].amount == 4 and b.pending[0].remaining == 1000, "simultaneous quads receive full warnings " + id)
  check(app.views[id].data.pending == b.pending, "same tick meter update " + id)
  check(b.piece == 0, "in clear delay " + id)
  await_piece(b)
  tick(b, 239)
  drop(b)
  check(rows(b) == 4 and b.pending.is_empty(), "first eligible lock " + id)
 app.room.running = false
 if app.sound.has_method("drain"): await app.sound.drain()
 app.queue_free()
 await get_tree().create_timer(0.2).timeout

func run():
 test_boundaries()
 test_pauses()
 await test_match()
 print("CONTROL TESTS ",checks," checks, ",failed," failures")
 get_tree().quit(0 if failed == 0 else 1)
