extends Node
# Only run through regression.py, with a disposable preference file.
const Main = preload("res://scripts/main.gd")
const Board = preload("res://scripts/board.gd")
const Settings = preload("res://scripts/input_settings.gd")
var checks = 0
var errors = 0

func check(test:bool, reason:String):
 checks += 1
 if not test:
  errors += 1
  printerr("FAIL ",reason)

func _ready():
 run.call_deferred()

func run():
 var game = Main.new()
 add_child(game)
 game.room.set_process(false)
 game.set_physics_process(false)
 var saved = ConfigFile.new()
 var path = Settings.preferences_path()
 game.config.set_value("sprint","best_ms",42567.0)
 game.config.set_value("audio","sfx",0.65)
 check(Settings.write_preferences(game.config)==OK,"save initial profile")
 game._open_sound()
 for n in 70: game.audio_first.value = n
 check(is_equal_approx(game.sound.sfx_volume,0.69),"gain follows slider")
 check(game._volume_dirty and saved.load(path)==OK and saved.get_value("audio","sfx")==0.65,"volume drag deferred")
 game._close_sound()
 check(not game._volume_dirty and saved.load(path)==OK and saved.get_value("audio","sfx")==0.69,"flush on menu exit")
 game._open_sound()
 game.audio_first.value = 36
 await get_tree().create_timer(.38).timeout
 check(not game._volume_dirty and saved.load(path)==OK and saved.get_value("audio","sfx")==0.36,"flush idle changes")
 game._close_sound()
 game._local()
 game.name_field.text = "Desk"
 game._add_player()
 check(saved.load(path)==OK and saved.get_value("player","name")=="Desk","saved player label")
 check(saved.get_value("sprint","best_ms")==42567.0 and saved.has_section("input_profiles"),"record and bindings retained")
 check(saved.get_value("handling","arr_level")==int(game.arr_field.value),"saved handling")
 game.room.roster.clear()
 game.room.ready_peers[2] = true
 game.room._change(2,-1,"Remote","Keyboard",150,30,false,-1.0)
 game.room.begin()
 game._window_focus_changed(true)
 var id = game.room.roster[0].id
 check(game.models.is_empty() and game.countdown>0,"spectator starts in countdown")
 var live = Board.new().snapshot()
 live.lines = 19
 game.room._state(id,game.room._pack(live),game.room.round_id)
 game._physics_process(1.0/120)
 check(game.countdown==0 and game.views[id].data.lines==19,"first spectator state displays immediately")
 game.room.back_to_lobby()
 game.room.begin()
 check(game.room.running and game.countdown>0,"spectator present for rematch")
 game.room._finish(id,game.room.round_id)
 game._physics_process(1.0/120)
 check(game.countdown==0 and game.play_top.text=="REMOTE WINS","early result survives countdown")
 print("DESKTOP CHECKS ",checks," checks, ",errors," failures")
 game.request_exit(1 if errors else 0)
