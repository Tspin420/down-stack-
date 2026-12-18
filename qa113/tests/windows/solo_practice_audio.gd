extends SceneTree

# Exercise the shipped host, input, board and mixer in one-player practice.
const Board = preload("res://scripts/board.gd")
var app
var capture := AudioEffectCapture.new()
var peak := 0.0
var over := 0
var heard_frames := 0
var measured_frames := 0
var duration := 30
var loud := true
var dig := true
var require_ceiling := true
var port := 43289
var trace := {}
var fail_count := 0

func _initialize():
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--seconds="): duration = int(arg.trim_prefix("--seconds="))
  if arg.begins_with("--port="): port = int(arg.trim_prefix("--port="))
  if arg=="--default-volume": loud = false
  if arg=="--flat": dig = false
  if arg=="--baseline": require_ceiling = false
 run.call_deferred()

func check(ok: bool, label: String):
 if not ok:
  fail_count += 1
  printerr("FAIL ",label)

func tap(key: Key):
 for down in [true,false]:
  var event := InputEventKey.new()
  event.keycode = key
  event.physical_keycode = key
  event.pressed = down
  root.push_input(event,true)
  # Immediate one-shots are consumed before the next physics update.
  if down:
   for cue in app.models.values()[0].sounds:
    trace[cue]=trace.get(cue,0)+1

func collect():
 var n := capture.get_frames_available()
 if n == 0: return
 var samples := capture.get_buffer(n)
 measured_frames += n
 for s in samples:
  var v := maxf(absf(s.x),absf(s.y))
  peak = maxf(peak,v)
  if v>1.0: over+=1
  if v>0.01: heard_frames+=1

func clip_assignments() -> Dictionary:
 var result := {}
 for cue in app.sound.voices:
  var player: AudioStreamPlayer = app.sound.voices[cue]
  var stream: AudioStreamWAV = player.stream
  var hash := HashingContext.new()
  hash.start(HashingContext.HASH_SHA256)
  hash.update(stream.data)
  result[cue] = [stream.get_instance_id(), hash.finish().hex_encode(), stream.mix_rate, player.volume_linear]
 return result

func run():
 app=load("res://main.tscn").instantiate()
 root.add_child(app)
 app.set_physics_process(false)
 app._choose_network(true)
 app.network_transport.select(1)
 app.network_transport.item_selected.emit(1)
 app.room.net.set_bind_ip("127.0.0.1")
 app.port_field.value=port
 app.host_button.pressed.emit()
 if app.mode!="lobby":
  printerr("FAIL solo host ",app.mode)
  app.request_exit(1)
  return
 app.add_button.pressed.emit()
 check(app.room.online and app.room.hosting and app.room.roster.size()==1,"solo online host")
 app.neon_lobby.start_action.pressed.emit()
 app._window_focus_changed(true)
 app.countdown=0.001
 app._physics_process(1.0/240)
 var board=app.models.values()[0]
 board.piece=7
 board.queue.fill(7)
 if not app.sound.music.playing: app.sound.music.play()
 app.sound.set_levels(1.0 if loud else 0.65,1.0 if loud else 0.22)
 capture.buffer_length=0.5
 AudioServer.add_bus_effect(0,capture)
 var original_clips := clip_assignments()
 var start_ms:=Time.get_ticks_msec()
 var drop_interval:=72 if dig else 80
 for tick in range(duration*240):
  await physics_frame
  if tick%drop_interval==0 and board.piece==7:
   if dig:
    # Only the stack is prepared. Real keyboard taps drive each clear and sound.
    if board.pieces%8==0:
     # The anchor above the stack survives all eight doubles.
     for y in range(Board.H-16,Board.H):
      board.grid[y].fill(8)
      board.grid[y][4]=0
      board.grid[y][5]=0
     board.grid[Board.H-17].fill(0)
     board.grid[Board.H-17][0]=2
    if board.pieces%3==0: tap(KEY_C)
    tap(KEY_X)
    tap(KEY_LEFT)
    tap(KEY_RIGHT)
   else:
    # Tiling five O pieces across an empty board produces a perfect clear.
    var lane:int=board.pieces%5
    var dx:=2*lane-4
    tap(KEY_X)
    for n in absi(dx): tap(KEY_LEFT if dx<0 else KEY_RIGHT)
   tap(KEY_SPACE)
  app._physics_process(1.0/240)
  if board.piece==0: board.queue.fill(7)
  for cue in board.sounds:
   trace[cue]=trace.get(cue,0)+1
  if tick%12==0: collect()
  if tick>0 and tick%7200==0: print("practice ",tick/240,"s, pieces=",board.pieces," lines=",board.lines," peak=",peak," clipped_frames=",over)
 collect()
 check(clip_assignments()==original_clips,"each cue retained the same PCM, sample rate, voice gain and stream through practice")
 var music_position:float=app.sound.music.get_playback_position()
 print("solo mix seconds=",duration," elapsed_ms=",Time.get_ticks_msec()-start_ms," pieces=",board.pieces," lines=",board.lines," cues=",trace," volume=",app.sound.sfx_volume," peak=",peak," clipped_frames=",over," heard_frames=",heard_frames," frames=",measured_frames," capture_drops=",capture.get_discarded_frames()," music_position=",music_position)
 check(app.room.running and board.alive and board.pieces>=duration*2,"practice sustained")
 check(trace.get("drop",0)==board.pieces and trace.get("lock",0)==board.pieces,"one launch and one lock per hard drop")
 check(trace.has("combo-5" if dig else "perfect") and trace.has("move"),"clears and moves reached sound dispatch")
 check(measured_frames>duration*AudioServer.get_mix_rate()*0.85 and heard_frames>duration*1000,"audio continued through run")
 check(capture.get_discarded_frames()==0,"capture kept up")
 if require_ceiling:
  check(peak<=0.90 and over==0,"mixed output stayed below full scale")
  check(app.sound.voices.soft.stream==app.sound.voices.lock.stream,"soft locks reuse the approved lock")
  check(app.sound.voices.tspin.stream==app.sound.voices.clear4.stream,"spin clear uses the approved quad cue")
  for cue in app.sound.CLEAR_CUES:
   var chain: AudioStreamPlayer = app.sound.voices["chain"+cue]
   check(chain.stream==app.sound.voices[cue].stream and is_equal_approx(chain.volume_linear,0.8),"combo reuses "+cue)
 # Let the final one-shots decay, then verify the output between actions.
 # A fresh piece at level one takes long enough to fall that there is no lock here.
 var lines:int = board.lines
 board.lines = 0
 app.sound.set_levels(app.sound.sfx_volume,0.0)
 for tick in 720:
  await physics_frame
  app._physics_process(1.0/240)
  if tick%12==0: collect()
 board.lines = lines
 collect()
 var quiet_peak:=0.0
 for tick in 192:
  await physics_frame
  if tick%12==0:
   var available:=capture.get_frames_available()
   if available:
    for s in capture.get_buffer(available):
     quiet_peak=maxf(quiet_peak,maxf(absf(s.x),absf(s.y)))
 check(quiet_peak<0.0001,"effects settled to silence with input released")
 var still_playing:=[]
 for cue in app.sound.voices:
  if app.sound.voices[cue].playing: still_playing.append(cue)
 check(still_playing.is_empty(),"effect voices stopped")
 print("settled output peak=",quiet_peak," active effects=",still_playing)
 for i in range(AudioServer.get_bus_effect_count(0)-1,-1,-1):
  if AudioServer.get_bus_effect(0,i)==capture: AudioServer.remove_bus_effect(0,i)
 print("SOLO MIX END failures=",fail_count)
 app.request_exit(1 if fail_count else 0)
