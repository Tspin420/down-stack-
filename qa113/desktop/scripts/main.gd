extends Control

const Ink = preload("res://scripts/menu_ink.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const MatchChrome = preload("res://scripts/match_chrome.gd")
var header_skin
const Board = preload("res://scripts/board.gd")
const Session = preload("res://scripts/session.gd")
const BoardView = preload("res://scripts/board_view.gd")
const Handling = preload("res://scripts/handling.gd")
const Sound = preload("res://scripts/audio.gd")
const InputSettings = preload("res://scripts/input_settings.gd")
const SettingsPage = preload("res://scripts/settings_page.gd")
const HandlingControls = preload("res://scripts/handling_controls.gd")
const InputStream = preload("res://scripts/input_stream.gd")
const DesktopShortcut = preload("res://scripts/desktop_shortcut.gd")

var input_stream = InputStream.new()
var window_focused = true
var disconnected_inputs = {}
var input_notice = ""
var status_before_input_notice = ""
var input_settings
var settings_page
var lobby_handling
var player_fields: VBoxContainer
var settings_return_mode = "home"
var settings_return_status = ""
var settings_return_focus: WeakRef
var local_profiles = {}
var restart_held = false
var sound
var session_kind = "versus"
var sound_page: VBoxContainer
var retry_button: Button
var back_button: Button
var room
var page: VBoxContainer
var body: HBoxContainer
var status: Label
var devices: OptionButton
var name_field: LineEdit
var address_field: LineEdit
var room_code_field: LineEdit
var network_transport: OptionButton
var network_port_row: HBoxContainer
var network_join_help: Label
var network_hint: Label
var eos_supported = false
var port_field: SpinBox
var das_field: HSlider
var arr_field: HSlider
var garbage_field: SpinBox
var clear_field: OptionButton
var add_button: Button
var rule_panel: VBoxContainer
var play_panel: VBoxContainer
var play_top: Label
var end_button: Button
var game_row: Control
var neon_lobby
var drawer
var drawer_column
var audio_first: HSlider
var _volume_timer: Timer
var _volume_dirty := false
var drawer_done
var screen_margin
var leave_button: Button
var models = {}
var views = {}
var countdown = 0.0
var send_clock = 0.0
var mode = "home"
var port = 42970
var config = ConfigFile.new()
var network_page: VBoxContainer
var menu_best = "—"
var host_button: Button
var join_button: Button
var cancel_connect_button: Button
var player_setup_title: Label
var player_scroll: ScrollContainer
var rules_expanded = false
var spectator_banner: PanelContainer
var spectator_label: Label

func _ready():
 _make_theme()
 _menu_inputs()
 if config.load(InputSettings.preferences_path()) != OK:
  config.load(OS.get_data_dir().path_join("Godot/app_userdata/Counterfall/preferences.cfg"))
 input_settings = InputSettings.new(config)
 get_tree().auto_accept_quit = false
 sound = Sound.new()
 add_child(sound)
 room = Session.new()
 room.name = "Session"
 add_child(room)
 room.lobby_updated.connect(_refresh_lobby)
 room.started.connect(_start_game)
 room.round_finished.connect(_round_finished)
 room.garbage_arrived.connect(_garbage)
 room.closed.connect(_closed)
 room.connection_status.connect(_connection_status)
 room.room_created.connect(_room_created)
 eos_supported = Session.eos_available()
 Input.use_accumulated_input = false
 Input.joy_connection_changed.connect(_controller_connection_changed)
 get_window().focus_exited.connect(func(): _window_focus_changed(false))
 get_window().focus_entered.connect(func(): _window_focus_changed(true))
 _build_ui()
 header_skin=MatchChrome.new()
 header_skin.install(self)
 name_field.text = str(config.get_value("player","name","Player"))
 _device_list()
 sound.set_levels(float(config.get_value("audio","sfx",0.65)),float(config.get_value("audio","music",0.22)))
 _menu_state()
 _focus_menu.call_deferred()
 for arg in OS.get_cmdline_user_args():
  if arg in ["--room-check=host","--room-check=guest"]:
   var checker = load("res://scripts/first_join_check.gd").new()
   add_child(checker)
   checker.run.call_deferred(self,arg.ends_with("host"),OS.get_cmdline_user_args())
   break
 # Screenshot-only scene demonstration, never used during normal play.
 if "--showcase" in OS.get_cmdline_user_args(): _showcase()
 # Release templates disable external --script overrides. The packaging check
 # must run inside the real game and use its actual bundled configuration.
 if "--eos-package-check" in OS.get_cmdline_user_args():
  if eos_supported:
   print("EOS PACKAGE PASS: native bridge and bundled configuration available")
   get_tree().quit(0)
  else:
   printerr("EOS PACKAGE FAIL: native bridge or bundled configuration unavailable")
   get_tree().quit(1)

func _menu_inputs():
 # Godot's built-in D-pad navigation has no A/B defaults. These UI actions
 # are separate from the saved, per-player gameplay bindings.
 for action in ["ui_accept","ui_cancel"]:
  var event = InputEventJoypadButton.new()
  event.device = -1
  event.button_index = JOY_BUTTON_A if action == "ui_accept" else JOY_BUTTON_B
  if not InputMap.action_has_event(action,event): InputMap.action_add_event(action,event)

func _make_theme():
 theme = MenuTheme.build()

func _label(text_value: String,parent: Node,point_size: int = 16,color: String = "dbe5f2") -> Label:
 var l = Label.new()
 l.text = text_value
 l.add_theme_font_size_override("font_size",point_size)
 l.add_theme_color_override("font_color",Color(color))
 parent.add_child(l)
 return l

func _button(text_value: String,parent: Node,callback: Callable) -> Button:
 var b = Button.new()
 b.text = text_value
 b.custom_minimum_size.y = 44
 b.focus_mode = Control.FOCUS_ALL
 parent.add_child(b)
 b.pressed.connect(callback)
 b.pressed.connect(func(): sound.play("menu"))
 return b

func _spin(parent: Node,label_value: String,low: float,high: float,value: float) -> SpinBox:
 var row = HBoxContainer.new()
 parent.add_child(row)
 var l = _label(label_value,row,14)
 l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 var spin = SpinBox.new()
 spin.min_value = low
 spin.max_value = high
 spin.step = 0.01
 spin.value = value
 spin.suffix = " ms"
 spin.custom_minimum_size.x = 175
 spin.get_line_edit().focus_mode = Control.FOCUS_ALL
 row.add_child(spin)
 return spin

func _build_ui():
 var bg = ColorRect.new()
 bg.color = Color.BLACK
 bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
 add_child(bg)
 bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 var margin = MarginContainer.new()
 screen_margin = margin
 margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 for side in ["left","right"]: margin.add_theme_constant_override("margin_"+side,42)
 for side in ["top","bottom"]: margin.add_theme_constant_override("margin_"+side,26)
 add_child(margin)
 page = VBoxContainer.new()
 page.add_theme_constant_override("separation",12)
 margin.add_child(page)
 var logo := Image.new()
 logo.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/icon.png"))
 if DisplayServer.get_name() != "headless": DisplayServer.set_icon(logo)
 status = _label("",page,14,"a394b5")
 status.custom_minimum_size.y = 20
 status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 spectator_banner = PanelContainer.new()
 spectator_banner.add_theme_stylebox_override("panel",MenuTheme.panel(Ink.MAGENTA,false))
 page.add_child(spectator_banner)
 spectator_label = _label("CURRENTLY SPECTATING · Add a player in the lobby to join the match.",spectator_banner,14,"ff9fdf")
 spectator_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
 spectator_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 spectator_banner.hide()
 body = HBoxContainer.new()
 body.size_flags_vertical = Control.SIZE_EXPAND_FILL
 page.add_child(body)

 front = preload("res://scripts/front.gd").new()
 front.app = self
 add_child(front)
 front.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

 _build_sound_page()
 _build_network_form()
 neon_lobby = preload("res://scripts/front.gd").new()
 neon_lobby.app = self
 add_child(neon_lobby)
 neon_lobby.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
 neon_lobby.hide()
 _build_lobby_forms()

 play_panel = VBoxContainer.new()
 play_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 play_panel.add_theme_constant_override("separation",0)
 body.add_child(play_panel)
 play_panel.hide()
 var match_header = HBoxContainer.new()
 play_panel.add_child(match_header)
 play_top = _label("",match_header,17,"f6edff")
 play_top.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 end_button = _button("End round",match_header,func(): _restart_sprint() if session_kind == "sprint" and disconnected_inputs.is_empty() else room.back_to_lobby())
 end_button.focus_mode = Control.FOCUS_NONE
 retry_button = _button("Retry sprint",match_header,_restart_sprint)
 back_button = _button("Back to lobby",match_header,room.back_to_lobby)
 leave_button = _button("Leave room",match_header,func(): room.close_session())
 game_row = Control.new()
 game_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
 game_row.resized.connect(_arrange)
 get_viewport().size_changed.connect(_arrange.call_deferred)
 play_top.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
 for button in [end_button,retry_button,back_button,leave_button]:
  button.custom_minimum_size.y = 28
  button.add_theme_font_size_override("font_size",13)
  for state in ["normal","hover","pressed","disabled","focus"]:
   var style = button.get_theme_stylebox(state).duplicate()
   style.content_margin_top = 2
   style.content_margin_bottom = 2
   button.add_theme_stylebox_override(state,style)
 play_panel.add_child(game_row)
 settings_page = SettingsPage.new()
 settings_page.settings = input_settings
 settings_page.config = config
 settings_page.profiles_saved.connect(_settings_saved)
 settings_page.canceled.connect(_return_from_settings)
 settings_page.shortcut_requested.connect(_create_desktop_shortcut)
 body.add_child(settings_page)
 settings_page.hide()
var front
var join_fields: VBoxContainer
var hosting_choice = true
func _choose_network(hosting):
 hosting_choice = hosting
 front.show_section("host" if hosting else "join")
 _network()

func _build_network_form():
 network_page = VBoxContainer.new()
 front.pin_form(network_page,Vector2(666,204),350)
 network_page.size = Vector2(640,0)
 network_page.add_theme_constant_override("separation",12)
 front.canvas.add_child(network_page)
 network_page.hide()
 MenuTheme.heading("CONNECTION",network_page)
 network_transport = OptionButton.new()
 network_transport.tooltip_text = "Use a room code for online play or an IP address for LAN."
 network_transport.add_item("Online room",0)
 network_transport.add_item("LAN / direct IP",1)
 network_transport.set_item_disabled(1,OS.has_feature("web"))
 network_transport.select(0 if eos_supported else 1)
 network_transport.custom_minimum_size.y = 46
 network_transport.item_selected.connect(_select_network_transport)
 network_page.add_child(network_transport)

 join_fields = VBoxContainer.new()
 join_fields.add_theme_constant_override("separation",6)
 network_page.add_child(join_fields)
 network_join_help = _label("",join_fields,17)
 room_code_field = LineEdit.new()
 room_code_field.placeholder_text = "Room code"
 room_code_field.accessibility_name = "Room code"
 room_code_field.tooltip_text = "Enter the room code shared by the host."
 room_code_field.max_length = 32
 address_field = LineEdit.new()
 address_field.placeholder_text = "Host address"
 address_field.accessibility_name = "Host address"
 address_field.tooltip_text = "Enter the host’s IP address for a direct connection."
 for field in [room_code_field,address_field]:
  field.custom_minimum_size.y = 48
  field.text_submitted.connect(func(_text): _join())
  join_fields.add_child(field)

 network_port_row = HBoxContainer.new()
 network_page.add_child(network_port_row)
 var label = _label("Port",network_port_row)
 label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 port_field = SpinBox.new()
 port_field.tooltip_text = "Host and guests use the same port for a direct connection."
 port_field.get_line_edit().tooltip_text = port_field.tooltip_text
 network_port_row.tooltip_text = port_field.tooltip_text
 port_field.min_value = 1024
 port_field.max_value = 65535
 port_field.value = 42970
 port_field.custom_minimum_size = Vector2(180,44)
 network_port_row.add_child(port_field)
 network_hint = _label("",network_page,15,"9db1bf")
 network_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 host_button = _button("Create room",network_page,_host)
 join_button = _button("Join room",network_page,_join)
 for button in [host_button,join_button]:
  button.custom_minimum_size.y = 56
  button.add_theme_font_override("font",Ink.display)
  button.add_theme_font_size_override("font_size",30)
  MenuTheme.button(button,Ink.YELLOW,true)
 cancel_connect_button = _button("Cancel connection",network_page,_cancel_connection)

func _build_lobby_forms():
 drawer = PanelContainer.new()
 var frame := MenuTheme.panel(Ink.TEAL,false)
 frame.set_content_margin_all(18)
 drawer.add_theme_stylebox_override("panel",frame)
 neon_lobby.canvas.add_child(drawer)
 neon_lobby.pin_form(drawer,Vector2(667,133),335)
 drawer.size = Vector2(641,528)
 drawer.hide()
 player_scroll = ScrollContainer.new()
 player_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
 player_scroll.follow_focus = true
 drawer.add_child(player_scroll)
 drawer_column = VBoxContainer.new()
 drawer_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 drawer_column.add_theme_constant_override("separation",10)
 player_scroll.add_child(drawer_column)
 player_fields = VBoxContainer.new()
 player_fields.add_theme_constant_override("separation",6)
 drawer_column.add_child(player_fields)
 player_setup_title = MenuTheme.heading("ADD YOUR PLAYER",player_fields)
 var row := HBoxContainer.new()
 row.add_theme_constant_override("separation",16)
 player_fields.add_child(row)
 name_field = LineEdit.new()
 name_field.placeholder_text = "Player name"
 name_field.tooltip_text = "The name shown in the lobby and beside your board."
 name_field.max_length = 24
 name_field.custom_minimum_size.y = 44
 devices = OptionButton.new()
 devices.tooltip_text = "Choose the keyboard or controller this player will use."
 devices.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
 devices.custom_minimum_size.y = 44
 for control in [name_field,devices]:
  var column := VBoxContainer.new()
  column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  row.add_child(column)
  var caption := "Name" if control == name_field else "Keyboard or controller"
  _label(caption,column,15,"9db1bf")
  column.tooltip_text = control.tooltip_text
  control.accessibility_name = caption
  column.add_child(control)
 devices.item_selected.connect(func(_index): _load_lobby_handling())
 var profile = _button("Player settings",player_fields,_open_settings)
 profile.tooltip_text = "Edit bindings, handling and appearance for this input."
 MenuTheme.button(profile,Ink.TEAL)
 lobby_handling = HandlingControls.new()
 player_fields.add_child(lobby_handling)
 MenuTheme.handling(lobby_handling,true)
 das_field = lobby_handling.das
 arr_field = lobby_handling.arr
 lobby_handling.changed.connect(_lobby_handling_changed)
 add_button = _button("Join as player",player_fields,_add_player)
 MenuTheme.button(add_button,Ink.GREEN,true)
 rule_panel = VBoxContainer.new()
 rule_panel.add_theme_constant_override("separation",14)
 drawer_column.add_child(rule_panel)
 MenuTheme.heading("MATCH RULES",rule_panel)
 garbage_field = _spin(rule_panel,"Garbage warning",0,5000,room.rules.garbage_ms)
 garbage_field.tooltip_text = "The warning counts only while you control a piece. Attacks cancel queued rows immediately. After the warning, rows rise on the first lock without a line clear."
 garbage_field.get_line_edit().tooltip_text = garbage_field.tooltip_text
 garbage_field.get_parent().tooltip_text = garbage_field.tooltip_text
 garbage_field.step = 1
 garbage_field.custom_arrow_step = 50.0
 var clear_label = _label("Line-clear delay",rule_panel)
 clear_field = OptionButton.new()
 clear_field.tooltip_text = "How long cleared rows flash before play continues."
 clear_label.mouse_filter = Control.MOUSE_FILTER_PASS
 clear_label.tooltip_text = clear_field.tooltip_text
 clear_field.add_item("Quick · 120 ms",120)
 clear_field.add_item("Instant · 0 ms",0)
 clear_field.add_item("Classic · varies with clear size",9999)
 clear_field.add_item("Custom pace · 250 ms",250)
 rule_panel.add_child(clear_field)
 garbage_field.value_changed.connect(func(_value): _apply_rules())
 clear_field.item_selected.connect(func(_index): _apply_rules())
 drawer_done = _button("Done",drawer_column,_close_editor)
 MenuTheme.button(drawer_done,Ink.TEAL,true)

func _build_sound_page():
 _volume_timer = Timer.new()
 _volume_timer.one_shot = true
 _volume_timer.wait_time = 0.25
 _volume_timer.timeout.connect(_flush_volume)
 add_child(_volume_timer)
 sound_page = VBoxContainer.new()
 front.pin_form(sound_page,Vector2(667,266),410)
 sound_page.size = Vector2(640,0)
 sound_page.add_theme_constant_override("separation",24)
 front.canvas.add_child(sound_page)
 sound_page.hide()
 MenuTheme.heading("VOLUME",sound_page)
 for option in [["Sound effects","sfx",0.65],["Music","music",0.22]]:
  var row = HBoxContainer.new()
  sound_page.add_child(row)
  row.custom_minimum_size.y = 52
  row.add_theme_constant_override("separation",20)
  var label_value = _label(option[0],row,16)
  label_value.custom_minimum_size.x = 130
  var slider = HSlider.new()
  slider.tooltip_text = "Set the volume of gameplay and menu sounds." if option[1] == "sfx" else "Set the volume of the background music."
  row.tooltip_text = slider.tooltip_text
  if audio_first == null: audio_first = slider
  slider.focus_mode = Control.FOCUS_ALL
  slider.max_value = 100
  slider.step = 1
  slider.value = float(config.get_value("audio",option[1],option[2]))*100
  slider.custom_minimum_size.x = 230
  slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  row.add_child(slider)
  var amount = _label("%d%%"%int(slider.value),row,16,"75ffb6")
  amount.custom_minimum_size.x = 48
  slider.value_changed.connect(func(v):
   amount.text = "%d%%"%int(v)
   config.set_value("audio",option[1],v/100.0)
   _volume_dirty = true
   _volume_timer.start()
   sound.set_levels(float(config.get_value("audio","sfx",0.65)),float(config.get_value("audio","music",0.22))))
 if sound.music is Sound.DesktopMusic:
  var playlist = preload("res://scripts/desktop_music_panel.gd").new()
  sound_page.add_child(playlist)
  playlist.build(self)
 var done = _button("Done",sound_page,_close_sound)
 MenuTheme.button(done,Ink.TEAL)

func _open_sound():
 front.show_section("sound")
 sound_page.show()
 audio_first.grab_focus()

func _flush_volume():
 if not _volume_dirty: return
 _volume_timer.stop()
 var err = InputSettings.write_preferences(config)
 _volume_dirty = err != OK
 if _volume_dirty: _set_status("Volume changed, but settings could not be saved. " + error_string(err))

func _close_sound():
 _flush_volume()
 sound_page.hide()
 front.show_section("home")

func _device_list():
 if not is_instance_valid(devices): return
 var selected = devices.get_selected_id() if devices.item_count else -1
 devices.clear()
 devices.add_item("Keyboard 1",101)
 devices.set_item_metadata(0,-1)
 devices.add_item("Keyboard 2",102)
 devices.set_item_metadata(1,-2)
 for d in Input.get_connected_joypads():
  devices.add_item("Controller %d · %s"%[d+1,Input.get_joy_name(d)],d)
  devices.set_item_metadata(devices.item_count-1,d)
 for i in devices.item_count:
  if devices.get_item_id(i) == selected: devices.select(i)
 _load_lobby_handling()

func _menu_state():
 var playing = mode=="game"
 page.get_parent().visible = playing or mode == "settings"
 neon_lobby.visible = mode=="lobby"
 status.visible = not playing or not input_notice.is_empty()
 page.add_theme_constant_override("separation",0 if playing else 10)
 for side in ["top","bottom","left","right"]:
  screen_margin.add_theme_constant_override("margin_"+side,(5 if side=="top" else 2) if playing else 32)
 if mode=="settings":
  for side in ["left","right"]:screen_margin.add_theme_constant_override("margin_"+side,72)
  screen_margin.add_theme_constant_override("margin_top",32)
  screen_margin.add_theme_constant_override("margin_bottom",35)
  status.hide()
 front.visible = mode in ["home", "network", "connecting"]
 network_page.visible = mode in ["network","connecting"]
 play_panel.visible = mode == "game"
 join_fields.visible = not hosting_choice
 host_button.visible = hosting_choice
 var use_online = _uses_online()
 var unavailable = use_online and not eos_supported
 host_button.disabled = mode == "connecting" or unavailable
 join_button.disabled = mode == "connecting" or unavailable
 host_button.text = "Create room" if use_online else "Create LAN lobby"
 join_button.text = "Join room" if use_online else "Join LAN lobby"
 network_transport.disabled = mode == "connecting"
 room_code_field.visible = use_online
 room_code_field.editable = mode != "connecting"
 join_button.visible = not hosting_choice
 address_field.visible = not use_online
 address_field.editable = mode != "connecting"
 network_port_row.visible = not use_online
 port_field.editable = mode != "connecting"
 network_join_help.text = "Enter the room code shared by your host." if use_online else "Enter the address shared by your host."
 network_hint.text = "No account signup or router setup. Share the room code with your friends." if use_online else "LAN / direct IP uses the host’s address. Internet hosting may require router port forwarding."
 if unavailable: network_hint.text = "Online play is not included in this development build. LAN / direct IP is available."
 cancel_connect_button.visible = mode == "connecting"
 var best = float(config.get_value("sprint","best_ms",0.0))
 var best_text = Handling.time_text(best) if best > 0 else "—"
 if best_text != menu_best:
  menu_best = best_text
  if front.section == "local": front.show_section("local")


 _update_spectator_status()

func _update_spectator_status():
 var in_room = mode in ["lobby","game"] or (mode == "settings" and settings_return_mode == "lobby")
 var has_player = room.roster.any(func(p): return p.owner == room.local_id())
 spectator_banner.visible = in_room and room.online and not has_player
 spectator_label.text = "CURRENTLY SPECTATING · Watching this match." if mode == "game" else "CURRENTLY SPECTATING · Add a player in the lobby to join the match."

func _focus_menu():
 if not is_inside_tree(): return
 match mode:
  "home": front.focus_first()
  "network":
   if not hosting_choice: (room_code_field if _uses_online() else address_field).grab_focus()
   elif host_button.disabled: network_transport.grab_focus()
   else: host_button.grab_focus()
  "connecting": cancel_connect_button.grab_focus()
  "lobby":
   if drawer.visible: (clear_field if rules_expanded else devices).grab_focus()
   else: neon_lobby.focus_first()
  "settings": settings_page.picker.grab_focus()

func _network():
 mode = "network"
 _set_status("")
 _menu_state()
 _focus_menu.call_deferred()

func _uses_online() -> bool:
 return network_transport.selected == 0

func _select_network_transport(_index: int):
 if mode == "connecting": return
 _set_status("")
 _menu_state()

func _set_status(message: String):
 if status.text == message: return
 status.text = message
 if is_instance_valid(front): front.refresh_notice()
 if is_instance_valid(neon_lobby): neon_lobby.refresh_notice()

func _connection_status(message: String):
 if mode == "connecting": _set_status(message)

func _room_created(code: String):
 if mode == "lobby":
  _set_status("Room ready · Share the code with your friends.")
  _refresh_lobby()

func _copy_room_code():
 if room.transport_kind not in ["eos","browser"] or room.room_code.is_empty(): return
 DisplayServer.clipboard_set(room.room_code)
 _set_status("Room code copied.")

func _cancel_connection():
 if mode != "connecting": return
 room.close_session()
 mode = "network"
 _set_status("Connection canceled.")
 _menu_state()
 _focus_menu.call_deferred()

func _go_back():
 match mode:
  "settings": settings_page._cancel()
  "connecting": _cancel_connection()
  "network":
   mode = "home"
   front.show_section("online")
   _set_status("")
   _menu_state()
   _focus_menu.call_deferred()
  "lobby":
   if drawer.visible: _close_editor()
   else: room.close_session()

func _unhandled_input(event: InputEvent):
 if mode == "home" and event.is_action_pressed("ui_cancel"):
  if sound_page.visible: _close_sound()
  elif front.section != "home": front.show_section("home")
  get_viewport().set_input_as_handled()
  return
 if mode in ["home","game","settings"] or sound_page.visible: return
 if event.is_action_pressed("ui_cancel"):
  get_viewport().set_input_as_handled()
  _go_back()

func _rules_visibility():
 var available = room.hosting and session_kind != "sprint"
 rule_panel.visible = available and rules_expanded


func _open_tab(index):
 _open_settings()
 settings_page._select_tab(index)

func _editor(person,show_rules=false):
 drawer.show()
 rules_expanded = show_rules
 _refresh_lobby()
 player_scroll.scroll_vertical = 0
 if show_rules: clear_field.grab_focus()
 elif not person.is_empty(): _edit_player(person)
 else:
  for i in devices.item_count:
   var id = devices.get_item_metadata(i)
   if not room.roster.any(func(p): return p.owner==room.local_id() and p.device==id):
    devices.select(i)
    _load_lobby_handling()
    break
  devices.grab_focus()

func _close_editor():
 drawer.hide()
 rules_expanded = false
 _refresh_lobby()

func _open_settings():
 if mode in ["game","settings","connecting"]: return
 var device = int(devices.get_item_metadata(devices.selected)) if devices.selected >= 0 else -1
 var focus_owner = get_viewport().gui_get_focus_owner()
 settings_return_focus = weakref(focus_owner) if focus_owner else null
 settings_return_mode = mode
 settings_return_status = status.text
 mode = "settings"
 _menu_state()
 _set_status("Set up your controls · Saved separately for each input profile")
 settings_page.open_for(device)
 spectator_banner.hide()
 _focus_menu.call_deferred()

func _return_from_settings():
 settings_page.close_page()
 mode = settings_return_mode
 _menu_state()
 _set_status(settings_return_status)
 if mode == "lobby": _refresh_lobby()
 _load_lobby_handling()
 var previous = settings_return_focus.get_ref() if settings_return_focus else null
 if is_instance_valid(previous) and previous.is_visible_in_tree():
  previous.grab_focus.call_deferred()
 else:
  _focus_menu.call_deferred()

func _load_lobby_handling():
 if not is_instance_valid(lobby_handling) or devices.selected < 0: return
 lobby_handling.set_values(input_settings.profile(int(devices.get_item_metadata(devices.selected))))
 _update_player_editor(true)

func _update_player_editor(load_name: bool = false):
 if devices.selected < 0: return
 var device = int(devices.get_item_metadata(devices.selected))
 var existing = room.roster.filter(func(p): return p.owner == room.local_id() and p.device == device)
 if load_name and not existing.is_empty(): name_field.text = existing[0].name
 var editing = not existing.is_empty()
 player_setup_title.text = "EDIT YOUR PLAYER" if editing else "ADD YOUR PLAYER"
 add_button.text = "Update player" if editing else ("Use this player" if session_kind == "sprint" else "Join as player")
 add_button.disabled = room.roster.size() >= 4 and not editing and session_kind != "sprint"
 if add_button.disabled: add_button.text = "Lobby is full"

func _edit_player(player: Dictionary):
 for i in devices.item_count:
  if int(devices.get_item_metadata(i)) == player.device:
   devices.select(i)
   _load_lobby_handling()
   name_field.grab_focus()
   name_field.select_all()
   return
 _set_status("Reconnect this controller to edit it, or remove the player and choose another input.")

func _remove_player(player: Dictionary):
 room.change_player(player.device,"","",player.das,player.arr,true)
 _focus_menu.call_deferred()

func _lobby_handling_changed(values: Dictionary):
 if devices.selected < 0: return
 var device = int(devices.get_item_metadata(devices.selected))
 var profile = input_settings.profile(device)
 for key in values: profile[key] = values[key]
 var updates = {input_settings.profile_key(device):profile}
 var error = input_settings.commit(config,updates)
 if error != OK:
  _load_lobby_handling()
  _set_status("Could not save handling: "+error_string(error))
  return
 _sync_player_profiles()

func _sync_player_profiles():
 if mode != "lobby": return
 for p in room.roster.duplicate():
  if p.owner == room.local_id():
   var profile = input_settings.profile(p.device)
   room.change_player(p.device,p.name,p.input,Handling.das_ms(profile.das_level),Handling.arr_ms(profile.arr_level),false,profile.soft_drop)

func _settings_saved():
 _return_from_settings()
 _sync_player_profiles()
 _set_status("Player settings saved.")

func _local():
 if mode == "connecting": room.close_session()
 rules_expanded = false
 player_scroll.scroll_vertical = 0
 session_kind = "versus"
 room.rules.mode = "versus"
 room.rules.entry_ms = 100.0
 mode = "lobby"
 room.make_local()
 _apply_rules()
 _set_status("Local room · All players on this computer")
 _focus_menu.call_deferred()

func _sprint():
 if mode == "connecting": room.close_session()
 rules_expanded = false
 player_scroll.scroll_vertical = 0
 session_kind = "sprint"
 room.rules.mode = "sprint"
 room.rules.clear_ms = 0.0
 room.rules.entry_ms = 0.0
 mode = "lobby"
 room.make_local()
 _set_status("40-line sprint · Countdown, then clear 40 as fast as you can")
 _focus_menu.call_deferred()

func _host():
 if mode == "connecting": room.close_session()
 session_kind = "versus"
 room.rules.mode = "versus"
 room.rules.entry_ms = 100.0
 if _uses_online():
  if not eos_supported:
   _set_status("Online play is not included in this development build.")
   return
  _start_online_connection(true)
  return
 port = int(port_field.value)
 var err = room.host(port)
 if err != OK:
  _set_status("Could not host on port %d (%s)."%[port,error_string(err)])
  return
 mode = "lobby"
 _apply_rules()
 _refresh_lobby()
 var addresses = []
 for a in IP.get_local_addresses():
  if ":" not in a and a != "127.0.0.1": addresses.append(a)
 _set_status("Hosting · UDP %d · LAN %s"%[port,", ".join(addresses)])

func _join():
 if mode == "connecting": return
 session_kind = "versus"
 if _uses_online():
  if not eos_supported:
   _set_status("Online play is not included in this development build.")
   return
  if room_code_field.text.strip_edges().is_empty():
   _set_status("Enter the room code first.")
   return
  _start_online_connection(false)
  return
 if address_field.text.strip_edges().is_empty():
  _set_status("Enter the host’s address first.")
  return
 var err = room.join(address_field.text.strip_edges(),int(port_field.value))
 if err != OK: _set_status("Connection could not start: "+error_string(err))
 else:
  mode = "connecting"
  _set_status("Connecting to host…")
  _menu_state()
  _focus_menu.call_deferred()

func _start_online_connection(create: bool):
 # Set the pending state before calling the session: validation may fail
 # synchronously, while the normal guest login/connection finishes later.
 mode = "connecting"
 _set_status("Creating room…" if create else "Joining room…")
 _menu_state()
 _focus_menu.call_deferred()
 var err = room.host_eos() if create else room.join_eos(room_code_field.text.strip_edges().to_upper())
 if err != OK and mode == "connecting":
  room.close_session("Could not start online play: "+error_string(err))

func _apply_rules():
 if not room.hosting or mode != "lobby" or session_kind == "sprint": return
 var clear_ms = clear_field.get_selected_id()
 if clear_ms == 9999: clear_ms = -1
 if room.rules.clear_ms != clear_ms or room.rules.garbage_ms != garbage_field.value:
  room.set_rules(clear_ms,garbage_field.value)

func _add_player():
 if devices.selected < 0: return
 var device = int(devices.get_item_metadata(devices.selected))
 var profile = input_settings.profile(device)
 profile.merge(lobby_handling.values(),true)
 var lobby = {"name":name_field.text,"das_level":int(das_field.value),"arr_level":int(arr_field.value)}
 var error = input_settings.commit(config,{input_settings.profile_key(device):profile},lobby)
 if error != OK:
  _set_status("Could not save player settings: "+error_string(error))
  return
 if session_kind == "sprint":
  for old in room.roster.duplicate():
   if old.device != device: room.change_player(old.device,"","",old.das,old.arr,true)
 room.change_player(device,name_field.text,devices.get_item_text(devices.selected),Handling.das_ms(int(das_field.value)),Handling.arr_ms(int(arr_field.value)),false,input_settings.profile(device).soft_drop)
 _close_editor()

func _refresh_lobby():
 if mode == "home" and not room.hosting: return
 if room.running: return
 var entering = mode not in ["lobby","settings"]
 if entering: player_scroll.scroll_vertical = 0
 if mode == "settings": settings_return_mode = "lobby"
 else: mode = "lobby"
 _menu_state()
 if room.transport_kind in ["eos","browser"] and room.hosting and entering: _apply_rules()
 if mode=="settings": return
 player_fields.visible = not rules_expanded
 lobby_handling.visible = not room.online
 drawer_done.visible = rules_expanded
 neon_lobby.pin_form(drawer,Vector2(667,239 if rules_expanded else 133),395 if rules_expanded else 335)
 drawer.size.y = 315 if rules_expanded else 528
 _rules_visibility()
 _update_player_editor()
 neon_lobby.roster()
 if entering: _focus_menu.call_deferred()

func _arrange():
 if not is_instance_valid(game_row) or game_row.size.y<=0: return
 var boards = game_row.get_children()
 var count = boards.size()
 if count==0: return
 var local = boards.filter(func(v): return v.own)
 var remote = boards.filter(func(v): return not v.own)
 var w = game_row.size.x
 var h = game_row.size.y
 var split = room.online and local.size()==1 and not remote.is_empty()
 var primary = minf(w*0.58,h*0.82) if split else 0
 var col = (w-primary)/(count-1 if split else count)
 var i = 0
 var equal_width = floorf(col)
 var offset = floorf((w-primary-equal_width*(count-1 if split else count))*0.5)
 for view in boards:
  var hero = split and view.own
  view.compact = count>=3 and not hero
  view.target_fraction = (0.90 if hero else (0.74 if count==2 else 0.60)) if split else [0,0.92,0.88,0.82,0.75][count]
  view.position = Vector2(0 if hero else roundf(primary)+offset+i*equal_width,0)
  view.size = Vector2(roundf(primary) if hero else equal_width,h)
  if not hero: i+=1
  view._update_layout()
 if header_skin: header_skin.align.call_deferred()

func _start_game(seed_value: int):
 drawer.hide()
 rules_expanded = false
 input_notice = ""
 mode = "game"
 settings_page.close_page()
 _menu_state()
 _set_status("40-line sprint · Restart with your assigned button" if session_kind == "sprint" else "Local input · Player-hosted match")
 play_panel.show()
 retry_button.hide()
 back_button.hide()
 leave_button.focus_mode = Control.FOCUS_NONE
 end_button.visible = room.hosting
 end_button.text = "Restart" if session_kind == "sprint" else "End round"
 models.clear()
 views.clear()
 local_profiles.clear()
 disconnected_inputs.clear()
 input_notice = ""
 input_settings.axis_latches.clear()
 for c in game_row.get_children():
  game_row.remove_child(c)
  c.queue_free()
 var local_seats = room.roster.filter(func(p): return p.owner == room.local_id())
 var viewer = local_seats[0].device if not local_seats.is_empty() else -1
 for p in room.roster:
  var model = Board.new(seed_value,{"das":p.das,"arr":p.arr,"soft_drop":p.get("soft_drop",-1.0)},room.rules)
  if p.owner == room.local_id():
   models[p.id] = model
   local_profiles[p.device] = input_settings.profile(p.device)
   if p.device >= 0 and not p.device in Input.get_connected_joypads(): disconnected_inputs[p.device] = true
  var view = BoardView.new()
  var appearance = input_settings.profile(p.device if p.owner == room.local_id() else viewer)
  view.neon = appearance.pieces
  view.neon_ghost = appearance.ghost
  view.player = p
  view.own = p.owner == room.local_id()
  view.data = model.render_snapshot()
  view.custom_minimum_size = Vector2.ZERO
  view.size_flags_vertical = Control.SIZE_EXPAND_FILL
  game_row.add_child(view)
  views[p.id] = view
 _arrange()
 countdown = 3.0
 input_stream.configure(input_settings,local_profiles)
 _sync_input_guard()
 restart_held = false
 for device in local_profiles:
  if input_settings.mask(local_profiles[device],device) & InputSettings.RESTART: restart_held = true
 sound.play("tick")
 send_clock = 0
 var focus = get_viewport().gui_get_focus_owner()
 if focus: focus.release_focus()

func _round_finished(winner_id: String):
 countdown = 0.0
 var winner = "DRAW" if room.roster.size() > 1 else "PRACTICE COMPLETE"
 for p in room.roster:
  if p.id == winner_id: winner = p.name.to_upper()+" WINS"
 play_top.text = winner
 sound.play("win" if not winner_id.is_empty() else "lose")
 _show_results(false)

func _show_results(sprint: bool):
 end_button.hide()
 retry_button.visible = sprint
 back_button.visible = room.hosting
 leave_button.focus_mode = Control.FOCUS_ALL
 var first = retry_button if sprint else (back_button if room.hosting else leave_button)
 first.grab_focus.call_deferred()

func _restart_sprint():
 if session_kind != "sprint" or room.roster.is_empty(): return
 room.running = false
 room.begin()

func _finish_sprint(board):
 room.running = false
 var time_value = Handling.time_text(board.elapsed)
 var best = float(config.get_value("sprint","best_ms",0.0))
 var record = board.completed and (best <= 0 or board.elapsed < best)
 var record_heading = "40 LINES CLEARED"
 if record:
  var candidate = ConfigFile.new()
  var result = candidate.parse(config.encode_to_text())
  if result == OK:
   candidate.set_value("sprint","best_ms",board.elapsed)
   candidate.set_value("sprint","best_pieces",board.pieces)
   result = _save_sprint_preferences(candidate)
  if result == OK:
   config.set_value("sprint","best_ms",board.elapsed)
   config.set_value("sprint","best_pieces",board.pieces)
   record_heading = "NEW BEST"
  else:
   record_heading = "RECORD TIME · COULD NOT SAVE"
   push_warning("Could not save sprint record: "+error_string(result))
 play_top.text = record_heading+"  ·  "+time_value if board.completed else "TOPPED OUT  ·  %d / 40  ·  %s"%[board.lines,time_value]
 _set_status("SPRINT RESULT  ·  %d pieces  ·  %.2f pieces/sec  ·  Retry with your restart button"%[board.pieces,board.pieces/maxf(board.elapsed/1000.0,0.001)])
 sound.play("win" if board.completed else "lose")
 _show_results(true)

func _save_sprint_preferences(candidate: ConfigFile) -> Error:
 return InputSettings.write_preferences(candidate)

func _closed(message: String):
 drawer.hide()
 var failed_connection = mode == "connecting"
 rules_expanded = false
 player_scroll.scroll_vertical = 0
 settings_page.close_page()
 mode = "network" if failed_connection else "home"
 if mode == "home" and front.section in ["host","join"]: front.show_section("online")
 _menu_state()
 models.clear()
 views.clear()
 local_profiles.clear()
 input_stream.devices.clear()
 disconnected_inputs.clear()
 input_notice = ""
 _set_status(message)
 _focus_menu.call_deferred()

func _garbage(id: String,amount: int,hole: int,packet_id: int):
 if models.has(id) and models[id].receive_garbage(amount,hole,packet_id):
  if views.has(id): views[id].data = models[id].render_snapshot()
  sound.play("warning")

func _mask(device: int) -> int:
 _sync_input_guard()
 return input_stream.peek(device)

func _input(event: InputEvent):
 if mode != "game": return
 if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion): return
 _sync_input_guard()
 if not input_stream.feed(event): return
 if countdown > 0 or not room.running or _local_input_paused(): return
 var tick_ms := 1000.0 / Engine.physics_ticks_per_second
 for p in room.roster:
  if not models.has(p.id): continue
  var board = models[p.id]
  if not input_stream.apply_pending(p.device,board,tick_ms): continue
  for cue in board.sounds: sound.play(cue)
  # Plain key releases generally leave the visible pose untouched.
  if not board.sounds.is_empty() or board.pos.y != views[p.id].data.y:
   views[p.id].data = board.render_snapshot(true)

func _window_focus_changed(focused: bool):
 window_focused = focused
 _sync_input_guard()

func _controller_connection_changed(device: int, connected: bool):
 if mode == "game" and local_profiles.has(device) and not connected:
  # Runtime IDs may be reused by a different pad. Reassignment belongs in the
  # lobby; reconnecting must never give a new device a live board implicitly.
  disconnected_inputs[device] = true
  _sync_input_guard()
 _device_list()

func _sync_input_guard():
 if mode != "game" or not is_instance_valid(sound_page) or not is_instance_valid(settings_page): return
 var blocked = not window_focused or sound_page.visible or settings_page.visible
 var pause_local = not room.online and (blocked or not disconnected_inputs.is_empty())
 for device in local_profiles:
  var enabled = not blocked and not pause_local and not disconnected_inputs.has(device)
  if input_stream.set_enabled(device,enabled):
   for p in room.roster:
    if p.device == device and models.has(p.id): models[p.id].reset_input()
 var notice = ""
 if not disconnected_inputs.is_empty():
  notice = "Controller disconnected · Return to lobby to reassign it." if room.hosting else "Controller disconnected · Leave and rejoin to reassign it."
  if room.hosting: end_button.text = "Back to lobby"
 elif blocked:
  notice = "Paused · Return to the game and release held controls." if not room.online else "Input suspended · Online match continues."
 if notice != input_notice:
  if input_notice.is_empty(): status_before_input_notice = status.text
  _set_status(notice if not notice.is_empty() else status_before_input_notice)
  input_notice = notice
  status.visible = not notice.is_empty()

func _local_input_paused() -> bool:
 return not room.online and (not window_focused or sound_page.visible or settings_page.visible or not disconnected_inputs.is_empty())

func _create_desktop_shortcut():
 var result = DesktopShortcut.create()
 settings_page.shortcut_message.text = result.message

func _physics_process(dt: float):
 if mode != "game": return
 _sync_input_guard()
 var frames = {}
 for device in local_profiles: frames[device] = input_stream.take(device)
 if _local_input_paused(): return
 var restart_down = false
 var restart_pressed = false
 if session_kind == "sprint":
  for device in local_profiles:
   # Preserve complete restart taps too, including release/repress in one tick.
   var prior = restart_held
   for mask in frames[device].changes:
    if mask & InputSettings.RESTART and not prior: restart_pressed = true
    prior = bool(mask & InputSettings.RESTART)
   if frames[device].held & InputSettings.RESTART: restart_down = true
  restart_pressed = restart_pressed or (restart_down and not restart_held)
 restart_held = restart_down
 if restart_pressed:
  _restart_sprint()
  return
 # A spectator joining a live round should see the available boards immediately.
 if countdown > 0 and models.is_empty() and room.running:
  for state in room.states.values():
   if state.has("grid"):
    countdown = 0.0
    play_top.text = "HOSTING AS SPECTATOR" if room.hosting else "SPECTATING"
    break
 if countdown > 0:
  var old_beat = ceili(countdown)
  countdown -= dt
  if countdown > 0 and ceili(countdown) < old_beat: sound.play("tick")
  play_top.text = ("HOSTING AS SPECTATOR" if models.is_empty() and room.hosting else ("SPECTATING" if models.is_empty() else "GET READY"))+"  ·  "+str(maxi(1,ceili(countdown)))
  if countdown <= 0:
   for device in local_profiles:
    input_stream.discard_actions(device,Board.CW | Board.CCW | Board.HARD | Board.HOLD | InputSettings.RESTART)
   sound.play("go")
   play_top.text = "HOSTING AS SPECTATOR" if models.is_empty() and room.hosting else ("SPECTATING" if models.is_empty() else "MATCH LIVE")
  return
 if room.running:
  var outgoing = []
  for p in room.roster:
   if not models.has(p.id): continue
   var frame = frames[p.device]
   var events = models[p.id].step(dt*1000,frame.held,frame.changes)
   for cue in models[p.id].sounds: sound.play(cue)
   for impact in models[p.id].impacts: views[p.id].impact(impact)
   views[p.id].data = models[p.id].render_snapshot(true)
   for e in events: outgoing.append([p.id,e.attack])
   if session_kind == "sprint":
    var board = models[p.id]
    play_top.text = "SPRINT  ·  %d / 40  ·  %s"%[mini(board.lines,40),Handling.time_text(board.elapsed)]
    if board.completed or not board.alive:
     _finish_sprint(board)
     return
  # Use a common tick boundary for both seats. A new attack cannot
  # decrement the other seat's timer or cancel its simultaneous attack.
  for attack in outgoing: room.attack(attack[0],attack[1])
  send_clock += dt
  # At 120 Hz six physics steps equal 50 ms, up to float rounding.
  if send_clock + 1e-9 >= 0.05:
   send_clock = 0
   for id in models: room.post_state(id,views[id].data)
 for id in views:
  if not models.has(id) and room.states.get(id,{}).has("grid"): views[id].data = room.states[id]

func _showcase():
 _local()
 room.change_player(-1,"Jacob","Keyboard 1",83.3333,16.6667)
 room.change_player(-2,"Guest","Keyboard 2",166.6667,33.3333)
 room.change_player(0,"Rival","Controller 1",100.0,20.0)
 room.change_player(1,"Rival 2","Controller 2",150.0,25.0)
 room.begin()
 countdown = 0
 room.running = false
 var n = 0
 for id in models:
  var board = models[id]
  for y in range(Board.H-6+n%2,Board.H):
   for x in 10:
    if x != 4 and x != 5: board.grid[y][x] = (x+y+n)%7+1
  board.pos.y = Board.VISIBLE_TOP+3+n
  board.lines = 20+n*8
  board.sent = 12+n*3
  if n == 1: board.receive_garbage(4,5,1)
  views[id].data = board.render_snapshot()
  n += 1
 play_top.text = "MATCH VIEW  ·  4 PLAYERS  ·  GARBAGE WARNING %.0f ms" % room.rules.garbage_ms

var quitting = false
func _notification(what):
 if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
  request_exit()

func request_exit(code = 0):
 if quitting: return
 quitting = true
 _flush_volume()
 process_mode = Node.PROCESS_MODE_DISABLED
 if sound.has_method("drain"): await sound.drain()
 get_tree().quit(code)
