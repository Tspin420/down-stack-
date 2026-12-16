extends VBoxContainer

const DesktopMusic = preload("res://scripts/desktop_music.gd")
const InputSettings = preload("res://scripts/input_settings.gd")
const Ink = preload("res://scripts/menu_ink.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")

var player: DesktopMusic
var config: ConfigFile
var track := Label.new()
var choose: Button
var shuffle := CheckButton.new()
var reset: Button
var picker: FileDialog
var save_failed := false

func build(app) -> void:
 player = app.sound.music
 config = app.config
 add_theme_constant_override("separation", 10)
 MenuTheme.heading("SOUNDTRACK", self, 24)
 track.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
 track.add_theme_color_override("font_color", Ink.TEAL)
 add_child(track)
 var row := HBoxContainer.new()
 row.add_theme_constant_override("separation", 12)
 add_child(row)
 choose = app._button("Choose songs…", row, _choose_songs)
 choose.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 choose.tooltip_text = "Choose one or more MP3, Ogg Vorbis or WAV files from this computer."
 MenuTheme.button(choose, Ink.TEAL)
 shuffle.text = "Shuffle"
 shuffle.tooltip_text = "Play each song once per shuffle."
 row.add_child(shuffle)
 reset = app._button("Use game music", row, _reset)
 reset.tooltip_text = "Clear this playlist and play the original Downstack soundtrack."
 MenuTheme.button(reset, Ink.TEAL)
 player.track_changed.connect(_refresh)
 var saved_shuffle = config.get_value("audio", "shuffle", false)
 player.set_shuffle(saved_shuffle is bool and saved_shuffle)
 shuffle.set_pressed_no_signal(player.shuffle_enabled)
 shuffle.toggled.connect(_set_shuffle)
 var paths = config.get_value("audio", "playlist", PackedStringArray())
 if paths is PackedStringArray: player.select(paths)
 _refresh()

func _choose_songs() -> void:
 if not picker:
  picker = FileDialog.new()
  picker.access = FileDialog.ACCESS_FILESYSTEM
  picker.file_mode = FileDialog.FILE_MODE_OPEN_FILES
  picker.title = "Choose songs"
  picker.filters = PackedStringArray(["*.mp3,*.ogg,*.wav;Music files"])
  picker.use_native_dialog = true
  picker.exclusive = true
  add_child(picker)
  picker.files_selected.connect(_use_files)
  picker.canceled.connect(_return_focus)
 var folder := OS.get_system_dir(OS.SYSTEM_DIR_MUSIC)
 if not player.songs.is_empty() and DirAccess.dir_exists_absolute(player.songs[0].get_base_dir()):
  folder = player.songs[0].get_base_dir()
 if DirAccess.dir_exists_absolute(folder): picker.current_dir = folder
 picker.popup_centered_clamped(Vector2i(820, 540))

func _return_focus() -> void:
 if is_visible_in_tree(): choose.grab_focus.call_deferred()

func _use_files(paths: PackedStringArray) -> void:
 if not paths.is_empty():
  player.select(paths)
  _save()
 _return_focus()

func _set_shuffle(enabled: bool) -> void:
 player.set_shuffle(enabled)
 _save()

func _reset() -> void:
 player.select(PackedStringArray())
 _save()
 _return_focus()

func _save() -> void:
 config.set_value("audio", "playlist", player.songs)
 config.set_value("audio", "shuffle", player.shuffle_enabled)
 save_failed = InputSettings.write_preferences(config) != OK
 _refresh()

func _refresh() -> void:
 reset.visible = not player.songs.is_empty()
 shuffle.visible = player.songs.size() > 1
 if player.all_unavailable:
  track.text = "Low memory · Playing game soundtrack" if player.memory_skipped else "Songs unavailable · Playing game soundtrack"
 elif player.songs.is_empty():
  track.text = "Game soundtrack"
 elif player.current_path.is_empty() or player.current_path not in player.songs:
  track.text = "Loading music…"
 else:
  track.text = player.current_path.get_file().get_basename()
  if player.memory_skipped: track.text += " · Low memory, some songs skipped"
 if save_failed: track.text += " · Couldn’t save playlist"
 track.tooltip_text = track.text
 if player.memory_skipped:
  track.tooltip_text += "\nSelect the songs again when more memory is available."
