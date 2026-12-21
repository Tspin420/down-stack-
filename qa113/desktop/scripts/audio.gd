extends Node

# Each name identifies one recording. Variations reuse that recording on their own
# player, so a soft lock or combo can overlap another cue without changing its gain.
const RECORDINGS = [
 "move", "rotate", "hold", "drop", "lock", "seat",
 "clear1", "clear2", "clear3", "clear4", "perfect",
 "combo-1", "combo-2", "combo-3", "combo-4", "combo-5",
 "garbage", "warning", "tick", "go", "win", "lose", "menu"
]
const CLEAR_CUES = ["clear1", "clear2", "clear3", "clear4", "tspin", "perfect"]
const SFX_BUS = &"SFX"
const DesktopMusic = preload("res://scripts/desktop_music.gd")

var closing = false
var voices: Dictionary[String, AudioStreamPlayer] = {}
var music: AudioStreamPlayer
var sfx_volume = 0.65
var music_volume = 0.22
var last_play = {}

func _ready():
 for effect in RECORDINGS:
  var bytes := FileAccess.get_file_as_bytes("res://neon/%s.wav" % effect)
  _add_voice(effect, AudioStreamWAV.load_from_buffer(bytes))
 _add_voice("soft", voices["lock"].stream, 0.72)
 _add_voice("tspin", voices["clear4"].stream)
 for cue in CLEAR_CUES:
  _add_voice("chain" + cue, voices[cue].stream, 0.8)

 music = DesktopMusic.new() if OS.has_feature("pc") and not OS.has_feature("web") else AudioStreamPlayer.new()
 var loop: AudioStreamWAV = load("res://assets/audio/music.wav")
 loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
 loop.loop_begin = 0
 loop.loop_end = roundi(loop.get_length() * loop.mix_rate)
 music.stream = loop
 add_child(music)
 set_levels(sfx_volume, music_volume)
 if DisplayServer.get_name() != "headless": music.play()

func _add_voice(cue: String, stream: AudioStream, gain: float = 1.0):
 var voice := AudioStreamPlayer.new()
 voice.stream = stream
 voice.bus = SFX_BUS
 voice.volume_linear = gain
 voice.max_polyphony = 4
 add_child(voice)
 voices[cue] = voice

func set_levels(sfx: float, background: float):
 sfx_volume = clampf(sfx, 0.0, 1.0)
 music_volume = clampf(background, 0.0, 1.0)
 AudioServer.set_bus_volume_linear(AudioServer.get_bus_index(SFX_BUS), sfx_volume)
 if music: music.volume_linear = music_volume

func play(effect: String):
 if closing or not voices.has(effect) or sfx_volume <= 0: return
 # The hard drop sample already contains the landing. Natural locks use soft.
 if effect == "lock": return
 var now = Time.get_ticks_msec()
 if effect == "move" and now - int(last_play.get(effect, -1000)) < 42: return
 last_play[effect] = now
 voices[effect].play()

func _exit_tree():
 if is_instance_valid(music): music.stop()
 for voice in voices.values():
  if is_instance_valid(voice): voice.stop()

# Stop enqueuing sounds before waiting for the mixer to release its playbacks.
# Observe IDs only so this check cannot keep the streams alive itself.
func drain():
 closing = true
 var ids := {}
 for player in voices.values()+[music]:
  if player.stream != null:
   ids[player.stream.get_instance_id()] = true
   player.stop()
   player.stream = null
 if music is DesktopMusic: await music.drain()
 var deadline = Time.get_ticks_msec()+500
 while ids.keys().any(func(id): return is_instance_id_valid(id)):
  if Time.get_ticks_msec() >= deadline:
   push_warning("Audio shutdown timed out")
   break
  await get_tree().process_frame
