class_name FallBoard
extends RefCounted

# Independent fixed-tick board. Rendering and network waits never advance its clocks.
# One nanosecond in milliseconds, matching the garbage deadline tolerance.
const DEADLINE_EPSILON_MS = 0.000001
const INITIAL_ROTATION_MS = 50.0
# Existing saved DAS and ARR values use 1/120-second increments. Keep
# that handling scale independent of the 240 Hz simulation.
const HANDLING_UNIT_MS = 1000.0/120.0
const W = 10
const VISIBLE_ROWS = 20
const BUFFER_ROWS = 20
const VISIBLE_TOP = BUFFER_ROWS
const H = VISIBLE_ROWS + BUFFER_ROWS
const SPAWN_Y = VISIBLE_TOP - 2
const LEFT = 1
const RIGHT = 2
const SOFT = 4
const CW = 8
const CCW = 16
const HARD = 32
const HOLD = 64
const SHAPES = [[], [[1,0],[0,1],[1,1],[2,1]], [[0,0],[0,1],[1,1],[2,1]], [[2,0],[0,1],[1,1],[2,1]], [[1,0],[2,0],[0,1],[1,1]], [[0,0],[1,0],[1,1],[2,1]], [[0,1],[1,1],[2,1],[3,1]], [[1,0],[2,0],[1,1],[2,1]]]
const JL_KICKS = {
 "01":[[0,0],[-1,0],[-1,1],[0,-2],[-1,-2]], "10":[[0,0],[1,0],[1,-1],[0,2],[1,2]],
 "12":[[0,0],[1,0],[1,-1],[0,2],[1,2]], "21":[[0,0],[-1,0],[-1,1],[0,-2],[-1,-2]],
 "23":[[0,0],[1,0],[1,1],[0,-2],[1,-2]], "32":[[0,0],[-1,0],[-1,-1],[0,2],[-1,2]],
 "30":[[0,0],[-1,0],[-1,-1],[0,2],[-1,2]], "03":[[0,0],[1,0],[1,1],[0,-2],[1,-2]]}
const I_KICKS = {
 "01":[[0,0],[-2,0],[1,0],[-2,-1],[1,2]], "10":[[0,0],[2,0],[-1,0],[2,1],[-1,-2]],
 "12":[[0,0],[-1,0],[2,0],[-1,2],[2,-1]], "21":[[0,0],[1,0],[-2,0],[1,-2],[-2,1]],
 "23":[[0,0],[2,0],[-1,0],[2,1],[-1,-2]], "32":[[0,0],[-2,0],[1,0],[-2,-1],[1,2]],
 "30":[[0,0],[1,0],[-2,0],[1,-2],[-2,1]], "03":[[0,0],[-1,0],[2,0],[-1,2],[2,-1]]}
# Wire-format bound, not a gameplay balance cap. Large attacks stay one packet.
const MAX_ATTACK = 2147483647
const GARBAGE_HOLE_CHANGE = 0.30
const DEFAULT_GARBAGE_WARNING_MS = 1000.0
const MAX_GRAVITY_LEVEL = 15
const DEFAULT_SOFT_DROP_FACTOR = 20.0

var grid = []
# Render snapshots share only this read-only copy of the settled cells.
var _grid_dirty := true
var _render_grid: Array = []
var _render_pose := Vector4i()
var _render_ghost := 0
var queue = []
var rng = RandomNumberGenerator.new()
var piece = 0
var rotation = 0
var pos = Vector2i(3,SPAWN_Y)
var held = 0
var hold_used = false
var alive = true
var completed = false
var sounds = []
var impacts = []
var lines = 0
var pieces = 0
var sent = 0
var score = 0
var combo = -1
# -1: no chain; 0: first difficult clear; 1+: displayed B2B and flat bonus.
var b2b = -1
var pending = []
var last_garbage_id = -1
var delay = 0.0
var elapsed = 0.0
var lock_clock = 0.0
var lock_resets = 0
var lowest_cell_y = -1
var gravity_clock = 0.0
var soft_clock = 0.0
# Input events can arrive between ticks. Consume their zero-time transitions
# once, leaving fixed-time work and any pending lock for the shared tick.
var _early_input := false
var _early_direction := false
var _pending_travel := -1
var previous_input = 0
var direction = 0
var das_clock = 0.0
var repeat_clock = 0.0
var last_rotate = false
var kick_index = 0
var rotation_buffer := 0
var label = ""
var label_life = 0.0
var flash_rows = []
var clear_frame := PackedByteArray()
var flash_life = 0.0
var events = []
var handling = {"das":166.6667, "arr":33.3333, "soft_drop":-1.0}
var rules = {"clear_ms":120.0, "entry_ms":100.0, "garbage_ms":DEFAULT_GARBAGE_WARNING_MS, "lock_ms":500.0, "mode":"versus"}

func _init(seed_value: int = 1, tuning: Dictionary = {}, match_rules: Dictionary = {}):
 handling.merge(tuning, true)
 handling.das = snappedf(float(handling.das),HANDLING_UNIT_MS)
 var repeat = maxf(HANDLING_UNIT_MS,float(handling.arr))
 var nearest = snappedf(repeat,HANDLING_UNIT_MS)
 handling.arr = nearest if absf(nearest-repeat) < 0.02 else repeat
 var soft_rate = float(handling.soft_drop) if (handling.soft_drop is float or handling.soft_drop is int) else -1.0
 # Only an explicit zero selects Instant; invalid negatives must not clamp to it.
 handling.soft_drop = -1.0 if soft_rate < 0.0 or not is_finite(soft_rate) else clampf(soft_rate,0.0,120.0)
 rules.merge(match_rules, true)
 rng.seed = seed_value
 for y in H: grid.append(_empty_row())
 _fill_queue()
 _spawn()

func _empty_row() -> Array:
 var row = []
 row.resize(W)
 row.fill(0)
 return row

func _fill_queue():
 while queue.size() < 8:
  var bag = [1,2,3,4,5,6,7]
  for i in range(6,0,-1):
   var j = rng.randi_range(0,i)
   var tmp = bag[i]
   bag[i] = bag[j]
   bag[j] = tmp
  queue.append_array(bag)

# Build once for all seats. Keep the public cells() result independently editable.
static var _shapes := _build_shapes()

static func _build_shapes() -> Array:
 var table := []
 for kind in SHAPES.size():
  for rot in 4:
   var offsets := _rotate_cells(kind,rot)
   offsets.make_read_only()
   table.append(offsets)
 table.make_read_only()
 return table

func _offsets(rot: int = -1) -> Array:
 return _shapes[piece*4+(rotation if rot == -1 else rot)]

func cells(kind: int = -1, rot: int = -1) -> Array:
 if kind == -1: kind = piece
 if rot == -1: rot = rotation
 if kind < 0 or kind > 7 or rot < 0 or rot > 3: return _rotate_cells(kind,rot)
 return _shapes[kind*4+rot].duplicate()

static func _rotate_cells(kind: int, rot: int) -> Array:
 var result = []
 if kind < 1 or kind > 7: return result
 for cell in SHAPES[kind]:
  var v = Vector2i(cell[0],cell[1])
  if kind != 7:
   for r in rot:
    v = Vector2i((3 if kind == 6 else 2)-v.y,v.x)
  result.append(v)
 return result

func fits(at: Vector2i, rot: int = -1) -> bool:
 return _fits_cells(at,_offsets(rot))

func _fits_cells(at: Vector2i, offsets: Array) -> bool:
 for c in offsets:
  var p = at+c
  if p.x < 0 or p.x >= W or p.y < 0 or p.y >= H: return false
  if grid[p.y][p.x] != 0: return false
 return true

func _spawn(kind: int = 0):
 if not alive: return
 piece = kind if kind else int(queue.pop_front())
 _fill_queue()
 pos = Vector2i(3,SPAWN_Y)
 rotation = 0
 lock_clock = 0
 gravity_clock = 0
 soft_clock = 0
 lock_resets = 0
 last_rotate = false
 if not fits(pos):
  alive = false
 elif fits(pos+Vector2i(0,1)):
  pos.y += 1 # Entry step makes the bottom spawn row visible immediately.
 lowest_cell_y = _bottom_y()

func _bottom_y() -> int:
 var bottom = pos.y
 for cell in _offsets(): bottom = maxi(bottom,pos.y+cell.y)
 return bottom

func _remember_depth():
 lowest_cell_y = maxi(lowest_cell_y,_bottom_y())

func _descend(distance: int):
 if distance <= 0: return
 pos.y += distance
 last_rotate = false
 var bottom = _bottom_y()
 if bottom > lowest_cell_y:
  lowest_cell_y = bottom
  lock_clock = 0

func _reset_lock(was_grounded: bool):
 if was_grounded and lock_resets < 15:
  lock_clock = 0
  lock_resets += 1

func move(dx: int) -> bool:
 var grounded = not fits(pos+Vector2i(0,1))
 if fits(pos+Vector2i(dx,0)):
  pos.x += dx
  sounds.append("move")
  last_rotate = false
  _reset_lock(grounded)
  return true
 return false

func rotate(turn: int) -> bool:
 if piece == 7:
  _reset_lock(not fits(pos+Vector2i(0,1)))
  sounds.append("rotate")
  return true # O rotates around its center without changing occupied cells.
 var next = posmod(rotation+turn,4)
 var key = str(rotation)+str(next)
 var kicks = (I_KICKS if piece == 6 else JL_KICKS)[key]
 var grounded = not fits(pos+Vector2i(0,1))
 for i in kicks.size():
  var at = pos+Vector2i(kicks[i][0],-kicks[i][1])
  if fits(at,next):
   pos = at
   rotation = next
   last_rotate = true
   kick_index = i
   _remember_depth()
   sounds.append("seat" if _spin_type() and not fits(pos+Vector2i.DOWN) else "rotate")
   _reset_lock(grounded)
   return true
 return false

func ghost_y() -> int:
 # Between pieces there is no landing to search for. Reuse the same
 # rotated cells for each candidate row of an active piece.
 var offsets = _offsets()
 if offsets.is_empty(): return 0
 var p = pos
 while _fits_cells(p+Vector2i.DOWN,offsets): p.y += 1
 return p.y

func receive_garbage(amount: int, hole: int, packet_id: int) -> bool:
 if not alive or completed or rules.mode == "sprint": return false
 if amount <= 0 or amount > MAX_ATTACK or packet_id <= last_garbage_id: return false
 # Attacks arrive in order on the room's reliable channel.
 last_garbage_id = packet_id
 pending.append({"amount":amount, "hole":clampi(hole,0,W-1), "remaining":float(rules.garbage_ms), "id":packet_id})
 return true

func _cancel(attack: int) -> int:
 while attack > 0 and not pending.is_empty():
  var n = mini(attack,int(pending[0].amount))
  attack -= n
  pending[0].amount -= n
  if pending[0].amount == 0: pending.pop_front()
 return attack

func _raise_garbage():
 if pending.is_empty() or pending[0].remaining > 0: return
 _grid_dirty = true
 var first = pending[0]
 var hole = int(first.hole)
 var holes = RandomNumberGenerator.new()
 holes.seed = hash([rng.seed,first.id])
 var amount = 0
 while not pending.is_empty() and pending[0].remaining <= 0:
  amount += int(pending.pop_front().amount)
 # Rows due on the same placement rise together. Each new rise starts
 # in a uniformly chosen column, independent of the preceding rise.
 if amount > H: alive = false
 for i in mini(amount,H):
  if i > 0 and holes.randf() < GARBAGE_HOLE_CHANGE:
   hole = (hole + holes.randi_range(1,W-1)) % W
  var removed = grid.pop_front()
  if removed.count(0) != W: alive = false
  var row = _empty_row()
  row.fill(8)
  row[hole] = 0
  grid.append(row)
 sounds.append("garbage")

static func combo_attack(base_attack: int, combo_index: int) -> int:
 # TETR.IO multiplier table: first clear is index 0. The logarithmic minimum
 # lets ordinary singles send during a combo even though their base is zero.
 var attack = float(base_attack)*(1.0+0.25*maxi(0,combo_index))
 if combo_index > 1: attack = maxf(attack,log(1.0+1.25*combo_index))
 return floori(attack)

func _corner(x: int,y: int) -> bool:
 return x < 0 or x >= W or y < 0 or y >= H or grid[y][x] != 0

func _spin_type() -> int:
 if piece != 1 or not last_rotate: return 0
 var p = pos+Vector2i(1,1)
 var corners = [_corner(p.x-1,p.y-1),_corner(p.x+1,p.y-1),_corner(p.x+1,p.y+1),_corner(p.x-1,p.y+1)]
 var count = 0
 for c in corners:
  if c: count += 1
 if count < 3: return 0
 return 2 if (corners[rotation] and corners[(rotation+1)%4]) or kick_index == 4 else 1

func _lock(travel = -1):
 _grid_dirty = true
 sounds.append("lock" if travel >= 0 else "soft")
 var spin = _spin_type()
 var all_hidden = true
 var touched_rows: Array[int] = []
 for c in _offsets():
  var p = pos+c
  if p.y >= VISIBLE_TOP: all_hidden = false
  if p.y < 0: alive = false
  elif p.y < H:
   grid[p.y][p.x] = piece
   if not touched_rows.has(p.y): touched_rows.append(p.y)
 if all_hidden: alive = false
 pieces += 1
 flash_rows.clear()
 clear_frame.clear()
 for y in touched_rows:
  if not grid[y].has(0): flash_rows.append(y)
 flash_rows.sort()
 var cleared = flash_rows.size()
 # Record the completed rows in place so the clear is visible before the well settles.
 if cleared>0 and float(rules.clear_ms)!=0.0:
  clear_frame.resize(VISIBLE_ROWS*W)
  for y in VISIBLE_ROWS:
   for x in W: clear_frame[y*W+x]=grid[VISIBLE_TOP+y][x]
 impacts.append({"kind":piece,"rot":rotation,"at":pos-Vector2i(0,VISIBLE_TOP),"travel":travel,"spin":spin,"rows":flash_rows.duplicate(),"perfect":false})
 for i in range(flash_rows.size()-1,-1,-1): grid.remove_at(flash_rows[i])
 for i in cleared: grid.push_front(_empty_row())
 var attack = 0
 if cleared > 0:
  lines += cleared
  combo += 1
  var difficult = cleared == 4 or spin > 0
  attack = [0,0,1,2,4][cleared]
  score += [0,100,300,500,800][cleared]
  if spin == 2:
   attack = [0,2,4,6][mini(cleared,3)]
   score += 400*cleared
  elif spin == 1:
   attack = [0,0,1][mini(cleared,2)]
  b2b = b2b+1 if difficult else -1
  # Downstack B2B is a growing flat bonus AFTER the combo calculation. It is
  # never multiplied, stored for a surge, or paid out when the chain breaks.
  attack = combo_attack(attack,combo)+maxi(0,b2b)
  var perfect = true
  for row in grid:
   if row.count(0) != W:
    perfect = false
    break
  if perfect: attack = 10
  impacts.back().perfect = perfect
  var cue = "perfect" if perfect else ("tspin" if spin else "clear"+str(cleared))
  sounds.append(("chain" if combo > 0 else "")+cue)
  if combo > 0: sounds.append("combo-"+str(mini(combo,5)))
  label = "PERFECT CLEAR" if perfect else ("T-SPIN " if spin == 2 else ("MINI " if spin == 1 else ""))+["","SINGLE","DOUBLE","TRIPLE","QUAD"][cleared]
  label_life = 1000
  flash_life = minf(110.0,float(rules.clear_ms)) if float(rules.clear_ms)>=0 else 110.0
  attack = _cancel(attack)
  if rules.mode == "sprint": attack = 0
  if attack > 0:
   sent += attack
   events.append({"attack":attack})
 else:
  combo = -1
  # A clear blocks ready rows without restarting their warning.
  _raise_garbage()
 hold_used = false
 piece = 0
 if rules.mode == "sprint" and lines >= 40 and alive:
  completed = true
  delay = 0
  return
 var clear_delay = float(rules.clear_ms)
 if clear_delay < 0:
  clear_delay = [0,583.3333,666.6667,666.6667,750.0][cleared]
 delay = float(rules.entry_ms)+(clear_delay if cleared > 0 else 0.0)
 if delay <= 0: _spawn()

func reset_input():
 rotation_buffer = 0
 _early_direction = false
 previous_input = 0
 direction = 0
 das_clock = 0
 repeat_clock = 0

func gravity_interval_ms() -> float:
 # March 2009 guideline, sections 6, 7 and 12.2: ten lines per level,
 # (0.8 - (level - 1) * 0.007)^(level - 1) seconds per cell; Sprint stays
 # at its starting level. Endless versus holds the last documented level.
 if rules.mode == "sprint": return 1000.0
 var stage = clampi(floori(lines/10.0),0,MAX_GRAVITY_LEVEL-1)
 return 1000.0*pow(0.8-stage*0.007,stage)

func apply_input(mask: int, tick_ms: float) -> bool:
 # During entry, let the tick consume inputs in their original order. Once a
 # hard drop lands, later inputs must follow its lock, even in zero-entry sprint.
 if not alive or completed or piece == 0 or _pending_travel >= 0: return false
 sounds.clear()
 if not _early_input:
  # The normal transition loop sees this tick's soft-drop budget. Reserve
  # it only once, including when several press/release pairs arrive together.
  soft_clock -= tick_ms
  _early_input = true
 var before = direction
 _advance(0.0,mask,false,true)
 _early_direction = _early_direction or before != direction
 return true

func step(dt_ms: float, mask: int, changes: Array = []) -> Array:
 events.clear()
 sounds.clear()
 impacts.clear()
 if (not alive or completed) and not _early_input: return []
 # Tick clocks once, before any action can finish the sprint or lock a piece.
 # In particular, a garbage deadline on this tick applies to that lock.
 elapsed += dt_ms
 flash_life = maxf(0,flash_life-dt_ms)
 label_life = maxf(0,label_life-dt_ms)
 # Spend only ticks that start with a playable piece. Clear and entry
 # delays still run between pieces, but each warning keeps its balance.
 if piece != 0 and dt_ms > 0.0:
  for packet in pending:
   var remaining_ms = float(packet.remaining) - dt_ms
   # Absorb rounding at exact tick deadlines without granting an extra tick.
   packet.remaining = 0.0 if remaining_ms < DEADLINE_EPSILON_MS else remaining_ms
 if not _early_input: soft_clock -= dt_ms
 var changed_direction = _early_direction
 _early_input = false
 _early_direction = false
 if _pending_travel >= 0:
  _lock(_pending_travel)
  _pending_travel = -1
 for transition in changes:
  var before = direction
  _advance(0.0,int(transition))
  changed_direction = changed_direction or before != direction
 # Transitions cost no extra gravity, warning, lock, or sprint time.
 _advance(dt_ms,mask,changed_direction)
 # Only actual idle ticks discard overdue time. A zero-time release/repress
 # must preserve the fractional remainder of rates such as 90 cells/second.
 if not mask & SOFT: soft_clock = maxf(0.0,soft_clock)
 return events.duplicate(true)

func _advance(dt_ms: float, mask: int, skip_das: bool = false, early: bool = false):
 if not alive or completed: return
 var edges = mask & ~previous_input
 # Keep the cadence through short releases. Controller chatter must not grant
 # another immediate cell on every rising edge. Idle time never banks drops.
 # A rate change must not spend previously accumulated gravity time as a burst.
 if bool(mask & SOFT) != bool(previous_input & SOFT): gravity_clock = 0.0
 previous_input = mask
 var want_dir = -1 if mask & LEFT else (1 if mask & RIGHT else 0)
 # Last pressed direction wins when both are held.
 if mask & LEFT and mask & RIGHT:
  want_dir = -1 if edges & LEFT else (1 if edges & RIGHT else direction)
 var dir_changed = want_dir != direction
 if dir_changed:
  direction = want_dir
  das_clock = 0
  repeat_clock = 0
 elif direction != 0 and not skip_das:
  das_clock += dt_ms
 if piece == 0:
  # Use the existing entry clock. Only a fresh press in the final 50 ms
  # counts, and the last direction wins even if the player releases it.
  if delay <= INITIAL_ROTATION_MS + DEADLINE_EPSILON_MS and edges & (CW | CCW):
   rotation_buffer = 1 if edges & CW else -1
  edges &= ~(CW | CCW)
  delay -= dt_ms
  if delay > DEADLINE_EPSILON_MS: return
  _spawn()
  if alive and rotation_buffer != 0: rotate(rotation_buffer)
  rotation_buffer = 0
 if not alive: return
 if edges & HOLD and not hold_used:
  var old = held
  held = piece
  _spawn(old)
  hold_used = true
  sounds.append("hold")
 if not alive: return
 if edges & CW: rotate(1)
 elif edges & CCW: rotate(-1)
 if direction != 0:
  if dir_changed: move(direction)
  elif dt_ms > 0 and das_clock+0.0001 >= float(handling.das):
   if repeat_clock <= 0.0001:
    move(direction)
    repeat_clock += float(handling.arr)
   repeat_clock -= dt_ms
 if edges & HARD:
  sounds.append("drop")
  var target_y = ghost_y()
  score += (target_y-pos.y)*2
  var travel = target_y-pos.y
  _descend(travel)
  # Show the landing immediately. Finalize the lock after garbage deadlines
  # advance and before any later transitions, exactly as in step().
  if early: _pending_travel = travel
  else: _lock(travel)
  return
 var gravity = gravity_interval_ms()
 var instant_soft = bool(mask & SOFT) and float(handling.soft_drop) == 0.0
 if instant_soft:
  var distance = ghost_y()-pos.y
  if distance > 0:
   _descend(distance)
   score += distance
  gravity_clock = 0.0
  soft_clock = 0.0
 elif mask & SOFT:
  var interval = gravity/DEFAULT_SOFT_DROP_FACTOR if float(handling.soft_drop) < 0 else minf(gravity,1000.0/maxf(1.0,float(handling.soft_drop)))
  gravity_clock = 0.0
  while soft_clock <= 0.0001:
   soft_clock += interval
   if fits(pos+Vector2i(0,1)):
    _descend(1)
    score += 1
   else:
    # Do not store catch-up time while grounded or inside an entry delay.
    soft_clock = interval
    break
 else:
  gravity_clock += dt_ms
  while gravity_clock+0.0001 >= gravity:
   gravity_clock -= gravity
   if fits(pos+Vector2i(0,1)):
    _descend(1)
   else:
    gravity_clock = 0.0
    break
 if not early and not fits(pos+Vector2i(0,1)):
  lock_clock += dt_ms
  if lock_clock + DEADLINE_EPSILON_MS >= float(rules.lock_ms): _lock()
 return

func snapshot() -> Dictionary:
 return _snapshot(grid.duplicate(true),ghost_y() if piece else 0)

# Live play writes the grid only in _lock and _raise_garbage. Showcase and
# replay callers may edit rows directly, so retain value checking by default.
func render_snapshot(live_step: bool = false) -> Dictionary:
 var pose := Vector4i(piece,rotation,pos.x,pos.y)
 var changed: bool = _grid_dirty if live_step else grid != _render_grid
 _grid_dirty = false
 if changed:
  _render_grid = grid.duplicate(true)
  for row in _render_grid: row.make_read_only()
  _render_grid.make_read_only()
 if changed or pose != _render_pose:
  _render_pose = pose
  _render_ghost = ghost_y() if piece else 0
 return _snapshot(_render_grid,_render_ghost)

func _snapshot(settled: Array, landing: int) -> Dictionary:
 var result = {"grid":settled,"piece":piece,"rotation":rotation,"x":pos.x,"y":pos.y,"held":held,"next":queue.slice(0,5),"alive":alive,"completed":completed,"goal":40 if rules.mode == "sprint" else 0,"lines":lines,"pieces":pieces,"sent":sent,"score":score,"combo":combo,"b2b":b2b,"pending":pending.duplicate(true),"label":label if label_life > 0 else "","ghost":landing,"elapsed":elapsed,"flash":flash_rows.duplicate() if flash_life > 0 else []}
 if alive and not completed and flash_life>0 and piece==0 and not clear_frame.is_empty():
  result["clear_frame"] = clear_frame.duplicate()
 return result
