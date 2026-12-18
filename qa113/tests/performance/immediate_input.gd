extends SceneTree
const Main = preload("res://scripts/main.gd")
const Board = preload("res://scripts/board.gd")
const View = preload("res://scripts/board_view.gd")
const Settings = preload("res://scripts/input_settings.gd")
class AudioSpy:
 var cues := []
 func play(cue): cues.append(cue)

var failed := false
var app = Main.new()
var board = Board.new(9)
var dt := 1.0/Engine.physics_ticks_per_second

func check(ok: bool, label: String):
 if not ok:
  failed = true
  push_error(label)

func key(code,down):
 var e = InputEventKey.new()
 e.keycode = code
 e.physical_keycode = code
 e.pressed = down
 app._input(e)

func tap(code):
 key(code,true)
 key(code,false)

# Exercise the same ordered input with and without early handling. Every
# transition after the first deferred action must wait behind it.
func compare_paths():
 var rng := RandomNumberGenerator.new()
 rng.seed = 1389
 for hz in [120,240]:
  var ms: float = 1000.0/hz
  for rate in [0,90,-1]:
   for sprint in [true,false]:
    var base
    var live
    var held := 0
    for t in 1000:
     if t==0 or not base.alive or base.completed:
      var rules = {"entry_ms":0 if sprint else 100,"mode":"sprint" if sprint else "versus","garbage_ms":125.0}
      base = Board.new(t,{"soft_drop":rate},rules)
      live = Board.new(t,{"soft_drop":rate},rules)
      held = 0
     var changes := []
     var cues := []
     var used := 0
     for j in rng.randi_range(0,4) if rng.randf()<0.4 else 0:
      held ^= 1<<rng.randi_range(0,6)
      if changes.size()==used and live.apply_input(held,ms):
       used += 1
       cues.append_array(live.sounds)
      changes.append(held)
     if t%91==0:
      for b in [base,live]: b.receive_garbage(2,t%10,t+1)
     var attacks = base.step(ms,held,changes)
     var actual = live.step(ms,held,changes.slice(used))
     cues.append_array(live.sounds)
     if (base.snapshot()!=live.render_snapshot(true) or attacks!=actual or base.sounds!=cues
      or base.impacts!=live.impacts or base.lock_clock!=live.lock_clock or base.das_clock!=live.das_clock
      or base.soft_clock!=live.soft_clock or base.rng.state!=live.rng.state):
      check(false,"mismatch hz=%d soft=%d sprint=%s tick=%d"%[hz,rate,sprint,t])
      return

func check_entry_rotation():
 for hz in [120,240]:
  var ms: float = 1000.0/hz
  for key_mask in [Board.CW,Board.CCW]:
   for held in [true,false]:
    for lead in [1,hz/20,hz/20+1,hz/10]:
     var b = Board.new(3)
     b.queue[0] = 1
     b.step(ms,Board.HARD)
     for i in hz/10-lead: b.step(ms,0)
     var mask = key_mask if held else 0
     b.step(ms,mask,[key_mask] if held else [key_mask,0])
     for i in lead-1: b.step(ms,mask)
     var expected = (1 if key_mask==Board.CW else 3) if lead<=hz/20 else 0
     check(b.piece==1 and b.rotation==expected,"rotation window")
     b.step(ms,mask)
     check(b.rotation==expected,"duplicate rotation")
     if held: b.apply_input(0,ms)
     check(b.apply_input(key_mask,ms),"active rotation deferred")
     check(b.rotation==posmod(expected+(1 if key_mask==Board.CW else -1),4),"fresh rotation")
  for reset in [true,false]:
   var b = Board.new(7)
   b.queue[0] = 1
   b.step(ms,Board.HARD)
   for i in hz/10-2: b.step(ms,0)
   b.step(ms,0,[Board.CW,0,Board.CCW,0])
   if reset: b.reset_input()
   b.step(ms,0)
   check(b.rotation==(0 if reset else 3),"focus reset or last direction")

func _initialize():
 check_entry_rotation()
 compare_paths()
 app.mode = "game"
 app.sound = AudioSpy.new()
 app.sound_page = VBoxContainer.new()
 app.settings_page = Control.new()
 app.status = Label.new()
 app.sound_page.hide()
 app.settings_page.hide()
 app.play_top = Label.new()
 app.room = {"online":false,"hosting":true,"running":true,"roster":[{"id":"A","device":-1},{"id":"B","device":2}]}
 app.models = {"A":board,"B":Board.new(9)}
 app.local_profiles = {-1:Settings.defaults(-1),2:Settings.defaults(2)}
 app.input_stream.configure(Settings.new(),app.local_profiles)
 for id in app.models:
  var v = View.new()
  v.own = true
  v.data = app.models[id].render_snapshot()
  app.views[id] = v
 board._spawn(1)
 var x = board.pos.x
 app.countdown = 1
 tap(KEY_LEFT)
 check(board.pos.x==x,"countdown")
 app._physics_process(dt)
 app.countdown = 0
 tap(KEY_RIGHT)
 tap(KEY_X)
 var v = app.views.A
 check(board.pos.x==x+1 and board.rotation==1,"immediate model pose")
 check(v.data.x==x+1 and v.data.rotation==1 and v.data.ghost==board.ghost_y(),"immediate view pose")
 check(board.elapsed==0 and board.lock_clock==0,"extra time")
 check(app.sound.cues.count("move")==1 and app.sound.cues.count("rotate")==1,"immediate sound")
 var pad = InputEventJoypadButton.new()
 pad.device = 2
 pad.button_index = JOY_BUTTON_DPAD_LEFT
 pad.pressed = true
 app._input(pad)
 pad.pressed = false
 app._input(pad)
 check(app.views.B.data.x==x-1 and v.data.x==x+1,"isolated gamepad")
 app._physics_process(dt)
 check(board.pos.x==x+1 and board.rotation==1 and app.sound.cues.count("rotate")==1,"replay")
 check(is_equal_approx(board.elapsed,dt*1000),"tick time")
 app._window_focus_changed(false)
 tap(KEY_LEFT)
 check(board.pos.x==x+1,"focus guard")
 app._window_focus_changed(true)
 tap(KEY_C)
 check(v.data.held==1,"hold")
 var landing = board.ghost_y()
 board.receive_garbage(1,4,1)
 board.pending[0].remaining=dt*1000
 tap(KEY_SPACE)
 check(v.data.y==landing and board.pieces==0 and board.pending.size()==1,"landing before shared lock")
 tap(KEY_LEFT)
 check(v.data.y==landing and v.data.x==3,"late movement crossed hard drop")
 app._physics_process(dt)
 check(board.pieces==1 and board.pending.is_empty() and board.grid[39].count(8)==9,"garbage on deadline")
 check(app.sound.cues.count("drop")==1 and app.sound.cues.count("lock")==1,"duplicate sound")
 for item in app.views.values(): item.free()
 for item in [app.sound_page,app.settings_page,app.status,app.play_top,app]: item.free()
 if not failed: print("IMMEDIATE INPUT PASS")
 quit(int(failed))
