extends AudioStreamPlayer

signal track_changed

var songs := PackedStringArray()
var shuffle_enabled := false
var current_path := ""
var all_unavailable := false
var memory_skipped := false

var _soundtrack: AudioStream
var _playable: Array[String] = []
var _remaining: Array[String] = []
var _random := RandomNumberGenerator.new()
var _worker: Thread
var _request: SongRead
var _loading_path := ""
var _revision := 0
var _loading_revision := 0
var _closed := false

func _ready() -> void:
 _soundtrack = stream
 finished.connect(_next)
 set_process(false)

func select(paths: PackedStringArray) -> void:
 if _closed: return
 if _request: _request.cancel()
 _revision += 1
 songs = PackedStringArray()
 var seen := {}
 for path in paths:
  if not path.is_absolute_path() or path.get_extension().to_lower() not in ["mp3", "ogg", "wav"]: continue
  var key := path.to_lower() if OS.get_name() == "Windows" else path
  if seen.has(key): continue
  seen[key] = true
  songs.append(path)
 _playable.assign(songs)
 _remaining.clear()
 all_unavailable = false
 memory_skipped = false
 if songs.is_empty():
  _use_soundtrack()
 else:
  _next()
 track_changed.emit()

func set_shuffle(enabled: bool) -> void:
 if enabled == shuffle_enabled: return
 shuffle_enabled = enabled
 if enabled:
  _mix_remaining()
 else:
  var unplayed := {}
  for path in _remaining: unplayed[path] = true
  _remaining.clear()
  for path in _playable:
   if unplayed.has(path): _remaining.append(path)

func _mix_remaining() -> void:
 # Music choices must not consume random numbers used by the game.
 for i in range(_remaining.size() - 1, 0, -1):
  var j := _random.randi_range(0, i)
  var temp := _remaining[i]
  _remaining[i] = _remaining[j]
  _remaining[j] = temp

func _next() -> void:
 if _closed or songs.is_empty() or _worker: return
 if _playable.is_empty():
  all_unavailable = true
  _use_soundtrack()
  track_changed.emit()
  return
 if _remaining.is_empty():
  _remaining.assign(_playable)
  if shuffle_enabled:
   _mix_remaining()
   if _remaining.size() > 1 and _remaining[0] == current_path:
    _remaining.push_back(_remaining.pop_front())
 _loading_path = _remaining.pop_front()
 if _loading_path == current_path and stream != _soundtrack:
  if not playing: play()
  return
 _loading_revision = _revision
 _request = SongRead.new()
 _worker = Thread.new()
 if _worker.start(_request.read.bind(_loading_path), Thread.PRIORITY_LOW) == OK:
  set_process(true)
 else:
  _worker = null
  _request = null
  all_unavailable = true
  _use_soundtrack()
  track_changed.emit()

# A worker owns only this request. Playlist changes can cancel disk reads
# without sharing any node state, touching the mixer, or starting a second job.
class SongRead:
 const CHUNK := 1024 * 1024
 var _mutex := Mutex.new()
 var _canceled := false
 var memory_skipped := false

 func cancel() -> void:
  _mutex.lock()
  _canceled = true
  _mutex.unlock()

 func _stopped() -> bool:
  _mutex.lock()
  var value := _canceled
  _mutex.unlock()
  return value

 static func has_room(length: int, available: int) -> bool:
  # Leave space for buffer growth and decoding. A missing OS estimate
  # must not disqualify a file.
  return available <= 0 or length <= (available >> 2)

 func read(path: String) -> AudioStream:
  if _stopped(): return null
  var file := FileAccess.open(path, FileAccess.READ)
  if not file: return null
  var length := file.get_length()
  var available := int(OS.get_memory_info().get("available", -1))
  if length <= 0: return null
  if not has_room(length, available):
   memory_skipped = true
   return null
  var data := PackedByteArray()
  while data.size() < length:
   if _stopped(): return null
   var size := mini(CHUNK, length - data.size())
   var chunk := file.get_buffer(size)
   if chunk.size() != size: return null
   var before := data.size()
   data.append_array(chunk)
   if data.size() != before + size:
    memory_skipped = true
    return null
  file.close()
  if _stopped(): return null
  var song: AudioStream
  match path.get_extension().to_lower():
   "mp3":
    var mp3 := AudioStreamMP3.load_from_buffer(data)
    if mp3: mp3.loop = false
    song = mp3
   "ogg":
    var ogg := AudioStreamOggVorbis.load_from_buffer(data)
    if ogg: ogg.loop = false
    song = ogg
   "wav":
    var wav := AudioStreamWAV.load_from_buffer(data)
    if wav: wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
    song = wav
  return song if song and not _stopped() and song.get_length() > 0.0 else null

func _process(_delta: float) -> void:
 if not _worker or _worker.is_alive(): return
 var song: AudioStream = _worker.wait_to_finish()
 _worker = null
 if _loading_revision == _revision and _request.memory_skipped: memory_skipped = true
 _request = null
 set_process(false)
 # A different playlist or a reset can arrive while a file is being decoded.
 if _loading_revision != _revision:
  _next()
 elif not song:
  _playable.erase(_loading_path)
  _next()
 else:
  current_path = _loading_path
  stream = song
  play()
  track_changed.emit()

func _use_soundtrack() -> void:
 current_path = ""
 if stream != _soundtrack:
  stream = _soundtrack
  play()

func _stop_loading() -> void:
 _closed = true
 set_process(false)
 if _request: _request.cancel()

# An in-progress native decode cannot be interrupted. Keep pumping frames
# during normal shutdown and always join the thread before freeing the player.
func drain() -> void:
 _stop_loading()
 while _worker and _worker.is_alive():
  await get_tree().process_frame
 shutdown()

func shutdown() -> void:
 _stop_loading()
 if _worker:
  _worker.wait_to_finish()
  _worker = null
 _request = null
 _soundtrack = null

func _exit_tree() -> void:
 shutdown()
