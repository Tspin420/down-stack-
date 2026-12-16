extends Node

# Run as a disposable scene with a temporary user:// directory and dummy mixer.
const Sound = preload("res://scripts/audio.gd")
const Music = preload("res://scripts/desktop_music.gd")
const MusicPanel = preload("res://scripts/desktop_music_panel.gd")
var checks := 0
var failures := 0

func check(ok: bool, detail: String):
 checks += 1
 if not ok:
  failures += 1
  printerr("FAIL ", detail)

func settled(player):
 var deadline := Time.get_ticks_msec() + 5000
 while player.is_processing() and Time.get_ticks_msec() < deadline:
  await get_tree().process_frame
 check(not player.is_processing() and not player._worker and not player._request, "all workers released")

func write_track(name: String, size: int) -> String:
 var file := ProjectSettings.globalize_path("user://" + name + ".wav")
 var clip := AudioStreamWAV.new()
 clip.mix_rate = 44100
 clip.format = AudioStreamWAV.FORMAT_16_BITS
 var samples := PackedByteArray()
 samples.resize(size)
 samples.fill(1)
 clip.data = samples
 check(clip.save_to_wav(file) == OK, "fixture created")
 return file

func write_mp3() -> String:
 # Synthetic silent MPEG-1 Layer III frames, 128 kbps, 44.1 kHz stereo.
 var path := ProjectSettings.globalize_path("user://silent.mp3")
 var file := FileAccess.open(path, FileAccess.WRITE)
 var frame := PackedByteArray([0xff, 0xfb, 0x90, 0x64])
 frame.resize(417)
 for i in 10000: file.store_buffer(frame)
 file.close()
 return path

func _ready():
 run.call_deferred()

func run():
 var sound = Sound.new()
 add_child(sound)
 var player = sound.music
 var stock = player.stream
 check(Music.SongRead.has_room(100, -1), "system without memory information")
 check(Music.SongRead.has_room(100, 400) and not Music.SongRead.has_room(101, 400), "memory headroom before decoding")
 var large = write_track("large", 16 * Music.SongRead.CHUNK + 2)
 var small = write_track("small", 128 * 1024)
 var canceled := Music.SongRead.new()
 canceled.cancel()
 check(canceled.read(large) == null, "cancellation before loading")
 player.select(PackedStringArray([large]))
 await settled(player)
 check(player.current_path == large and player.playing, "multi-chunk file starts")
 check(player.stream.data.size() == 16 * Music.SongRead.CHUNK + 2, "final partial chunk preserved")
 var mp3 := write_mp3()
 player.select(PackedStringArray([mp3]))
 await settled(player)
 check(player.stream is AudioStreamMP3 and player.stream.get_length() > 260.0 and player.playing, "multi-chunk MP3 starts")
 player.select(PackedStringArray())
 for i in 30:
  player.select(PackedStringArray([large]))
  player.select(PackedStringArray())
  await settled(player)
  check(player.stream == stock and player.current_path.is_empty(), "no superseded track")
 player.select(PackedStringArray([large]))
 player.select(PackedStringArray([large + ".missing.wav", small, small]))
 await settled(player)
 check(player.songs.size() == 2 and player.playing and player.current_path == small, "latest selection, duplicates and missing files")
 player.select(PackedStringArray([small + ".absent.wav"]))
 await settled(player)
 check(player.all_unavailable and player.stream == stock, "unavailable tracks fall back")
 var panel := MusicPanel.new()
 panel.player = player
 panel.reset = Button.new()
 for child in [panel.reset, panel.track, panel.shuffle]: panel.add_child(child)
 player.memory_skipped = true
 panel._refresh()
 check(panel.track.text.begins_with("Low memory") and panel.track.tooltip_text.contains("again"), "memory fallback explained")
 panel.free()
 stock = null
 player.select(PackedStringArray([large]))
 check(not player.memory_skipped, "reselection resets memory warning")
 sound.process_mode = Node.PROCESS_MODE_DISABLED
 await sound.drain()
 check(not player._worker and not player._request and not player.is_processing(), "exit joins outstanding read")
 check(not player.playing and player.stream == null, "mixer resources released")
 print("MUSIC LIFECYCLE ", checks, " checks, ", failures, " failures")
 get_tree().quit(1 if failures else 0)
