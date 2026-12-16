extends VBoxContainer
const Ink=preload("res://scripts/menu_ink.gd")
const ProfileLook=preload("res://scripts/menu_theme.gd")
const Settings = preload("res://scripts/input_settings.gd")
const HandlingControls = preload("res://scripts/handling_controls.gd")
signal profiles_saved
signal canceled
signal shortcut_requested
var shortcut_message: Label
var settings
var config: ConfigFile
var columns := BoxContainer.new()
var picker: OptionButton
var handling
var apply_button: Button
var cancel_button: Button
var hint: Label
var message: Label
var shared: Label
var cancel_capture: Button
var rows =[]
var drafts = { }
var draft_devices = { }
var device = -1
var profile_id = ""
var capture_action = -1
var capture_slot = 0
var ready_axes = { }
func _ready():
 size_flags_horizontal = Control.SIZE_EXPAND_FILL
 size_flags_vertical = Control.SIZE_EXPAND_FILL
 add_theme_constant_override("separation", 14)
 Ink.fonts()
 var heading:=HBoxContainer.new()
 heading.add_theme_constant_override("separation",23)
 add_child(heading)
 var sign:=preload("res://scripts/menu_mark.gd").new()
 sign.setup(3,Ink.TEAL,22)
 sign.custom_minimum_size=Vector2(62,66)
 sign.size=sign.custom_minimum_size
 heading.add_child(sign)
 var page_title=_label("SETTINGS",heading,54)
 page_title.add_theme_font_override("font",Ink.display)
 page_title.add_theme_color_override("font_color",Ink.WHITE)
 var rule:=ColorRect.new()
 rule.custom_minimum_size.y=1
 rule.mouse_filter=Control.MOUSE_FILTER_IGNORE
 rule.color=Color("25454b")
 add_child(rule)
 Input.joy_connection_changed.connect(_connection_changed)
 var scroll = ScrollContainer.new()
 scroll.follow_focus = true
 scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
 scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
 add_child(scroll)
 resized.connect(_fit_columns)
 columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 columns.add_theme_constant_override("separation", 62)
 scroll.add_child(columns)
 var left = VBoxContainer.new()
 left.custom_minimum_size.x = 308
 left.add_theme_constant_override("separation", 14)
 columns.add_child(left)
 var device_label = _label("INPUT DEVICE", left, 16)
 picker = OptionButton.new()
 picker.tooltip_text = "Choose the keyboard or controller profile to edit."
 device_label.mouse_filter = Control.MOUSE_FILTER_PASS
 device_label.tooltip_text = picker.tooltip_text
 picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
 left.add_child(picker)
 picker.item_selected.connect(func(i): _select_device(int(picker.get_item_metadata(i))))
 var nav_gap:=Control.new()
 nav_gap.custom_minimum_size.y=11
 left.add_child(nav_gap)
 var tabs = []
 for title in ["BINDS","HANDLING","APPEARANCE"]:
  var tab = _button(title,left,_select_tab.bind(tabs.size()))
  tab.tooltip_text = ProfileLook.SETTINGS_HELP[title]
  tab.custom_minimum_size = Vector2(245,54)
  tab.add_theme_font_size_override("font_size",32)
  tab.add_theme_font_override("font",Ink.display)
  tabs.append(tab)
  nav.append(tab)
 handling = HandlingControls.new()
 columns.add_child(handling)
 handling.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 ProfileLook.handling(handling)
 handling.changed.connect(func(values):
  for key in values: _draft()[key] = values[key]
  message.text = "Handling updated. Apply & back to save.")
 var appearance = VBoxContainer.new()
 appearance.add_theme_constant_override("separation",16)
 columns.add_child(appearance)
 appearance.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 var visual_title=_label("APPEARANCE",appearance,39)
 visual_title.add_theme_font_override("font",Ink.display)
 for key in ["pieces","ghost"]:
  var toggle = CheckButton.new()
  toggle.text = "Neon pieces" if key == "pieces" else "Neon ghost"
  if key == "pieces":
   toggle.tooltip_text = "Use glowing blocks that ripple when placed.\nSwitch off for solid classic blocks."
  else:
   toggle.tooltip_text = "Give the landing guide a neon outline.\nSwitch off for the classic outline."
  toggle.custom_minimum_size.y = 48
  toggle.toggled.connect(func(enabled):
   if drafts.has(profile_id): _draft()[key] = enabled)
  appearance.add_child(toggle)
  switches[key] = toggle
 var shortcut = _button("Create desktop shortcut",appearance,func(): shortcut_requested.emit())
 shortcut.tooltip_text = "Put a shortcut to this copy of Downstack on your desktop."
 shortcut.visible = not OS.has_feature("web")
 shortcut.disabled = not preload("res://scripts/desktop_shortcut.gd").available()
 shortcut_message = _label("",appearance,13)
 shortcut_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 var right = VBoxContainer.new()
 right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 right.add_theme_constant_override("separation", 10)
 columns.add_child(right)
 var bind_title=_label("BINDS",right,39)
 bind_title.add_theme_font_override("font",Ink.display)
 var instructions = HBoxContainer.new()
 right.add_child(instructions)
 hint = _label("Select a binding to change it.", instructions, 14)
 hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 cancel_capture = _button("Cancel capture", instructions, _cancel_capture)
 cancel_capture.tooltip_text = "Keep the current binding."
 cancel_capture.hide()
 sections = [right,handling,appearance]
 _select_tab(0)
 var grid = GridContainer.new()
 grid.columns = 5
 grid.add_theme_constant_override("h_separation", 8)
 grid.add_theme_constant_override("v_separation", 7)
 right.add_child(grid)
 for label_value in["Action", "Primary", "", "Alternate", ""]: _label(label_value, grid, 14)
 for i in Settings.ACTIONS.size():
  _label(Settings.ACTIONS[i], grid, 15).custom_minimum_size.x = 158
  var pair =[]
  for slot in 2:
   var button = _button("", grid, _begin_capture.bind(i, slot))
   button.custom_minimum_size = Vector2(128, 38)
   button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
   button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
   button.add_theme_font_size_override("font_size", 14)
   pair.append(button)
   var clear = _button("×", grid, _clear.bind(i, slot))
   clear.tooltip_text = "Remove the %s binding for %s." % ["primary" if slot == 0 else "alternate", Settings.ACTIONS[i].to_lower()]
   clear.custom_minimum_size = Vector2(30, 38)
  rows.append(pair)
 shared = _label("", right, 13)
 shared.custom_minimum_size.y = 36
 shared.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

 message = _label("", self, 14)
 message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 message.custom_minimum_size.y = 26
 var actions = HBoxContainer.new()
 actions.add_theme_constant_override("separation", 10)
 add_child(actions)
 var reset = _button("Reset this profile", actions, _reset_profile)
 reset.tooltip_text = "Restore the default bindings and handling for this profile."
 var spacer = Control.new()
 spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 actions.add_child(spacer)
 cancel_button = _button("Cancel", actions, _cancel)
 cancel_button.tooltip_text = "Discard edits made since you opened settings."
 apply_button = _button("Apply & back", actions, _apply)
 apply_button.tooltip_text = "Save your changes and return to the previous menu."
 for element in [picker,cancel_button,apply_button]:
  ProfileLook.button(element,Ink.TEAL)
 ProfileLook.button(reset,Ink.TEAL)
 _fit_columns()
func _fit_columns():
 columns.vertical = size.x < 1050
 columns.add_theme_constant_override("separation",18 if columns.vertical else 62)

func _button(value: String, parent: Node, callback: Callable) -> Button:
 var button = Button.new()
 button.text = value
 button.add_theme_font_override("font",Ink.interface_face)
 button.add_theme_constant_override("outline_size",0)
 button.focus_mode = Control.FOCUS_ALL
 button.custom_minimum_size.y = 40
 parent.add_child(button)
 button.pressed.connect(callback)
 return button
func _reset_profile():
 _cancel_capture()
 var visual = _draft()
 drafts[profile_id] = Settings.defaults(device)
 for key in switches: _draft()[key] = visual.get(key,true)
 message.text = "Default bindings and handling restored. Apply & back to save."
 _refresh()
func _cancel():
 close_page()
 canceled.emit()
func close_page():
 _cancel_capture()
 drafts.clear()
 draft_devices.clear()
 hide()
func _input(event: InputEvent):
 if not is_visible_in_tree(): return
 if capture_action >= 0:
  _capture_event(event)
 elif event.is_action_pressed("ui_cancel"):
  get_viewport().set_input_as_handled()
  _cancel()
func _label(value: String, parent: Node, font_size: int) -> Label:
 var item = Label.new()
 item.text = value
 item.add_theme_font_override("font",Ink.interface_face)
 item.add_theme_font_size_override("font_size", font_size)
 parent.add_child(item)
 return item
func _populate(preferred: int):
 picker.clear()
 picker.add_item("Keyboard 1")
 picker.set_item_metadata(0, -1)
 picker.add_item("Keyboard 2")
 picker.set_item_metadata(1, -2)
 for id in Input.get_connected_joypads():
  picker.add_item("Controller %d · %s" %[id + 1, Input.get_joy_name(id)])
  picker.set_item_metadata(picker.item_count - 1, id)
 var selected = 0
 for i in picker.item_count:
  if int(picker.get_item_metadata(i)) == preferred: selected = i
 picker.select(selected)
 _select_device(int(picker.get_item_metadata(selected)))
var sections = []
var switches = {}
var nav = []
func _select_tab(index):
 if capture_action >= 0: _cancel_capture()
 for i in sections.size():
  sections[i].visible = i == index
  var c:Color=[Ink.TEAL,Ink.GREEN,Ink.MAGENTA][i]
  ProfileLook.button(nav[i],c,i==index)
func open_for(preferred: int = -1):
 _select_tab(0)
 drafts.clear()
 draft_devices.clear()
 capture_action = -1
 message.text = ""
 _populate(preferred)
 show()
func _select_device(value: int):
 _cancel_capture()
 device = value
 var key = settings.profile_key(device)
 profile_id = key
 if not drafts.has(key): drafts[key] = settings.profile(device)
 draft_devices[key] = device
 _refresh()
func _draft() -> Dictionary:
 return drafts[profile_id]
func _refresh():
 if drafts.is_empty() or not drafts.has(profile_id): return
 var current = _draft()
 handling.set_values(current)
 for key in switches: switches[key].set_pressed_no_signal(current.get(key,true))
 for action in Settings.ACTIONS.size():
  for slot in 2:
   var binding = current.bindings[action][slot]
   rows[action][slot].text = "Press input…" if action == capture_action and slot == capture_slot else("+ Bind input" if binding.is_empty() else Settings.binding_text(binding))
   var action_name: String = Settings.ACTIONS[action].to_lower()
   var slot_name := "primary" if slot == 0 else "alternate"
   var help_text := "Assign the %s input for %s." % [slot_name, action_name]
   if not binding.is_empty(): help_text += "\nCurrently assigned to " + Settings.binding_text(binding) + "."
   rows[action][slot].tooltip_text = "" if action == capture_action and slot == capture_slot else help_text
 var invalid =[]
 for value in drafts.values(): invalid.append_array(Settings.missing(value))
 apply_button.disabled = not invalid.is_empty() or capture_action >= 0
 if not invalid.is_empty(): message.text = "Assign at least one binding for: " + ", ".join(invalid)
 var conflicts =[]
 if device < 0:
  var other = -2 if device == -1 else -1
  var other_profile = drafts.get(settings.profile_key(other), settings.profile(other))
  for action in Settings.REQUIRED:
   for binding in current.bindings[action]:
    if binding.is_empty(): continue
    for other_action in Settings.REQUIRED:
     for other_binding in other_profile.bindings[other_action]:
      if Settings.token(binding) == Settings.token(other_binding) and not Settings.binding_text(binding) in conflicts:
       conflicts.append(Settings.binding_text(binding))
 shared.text = "Shared with the other keyboard profile: " + ", ".join(conflicts) + ". Both players respond if both join." if not conflicts.is_empty() else("Same-model controllers use connection order for separate saved profiles." if device >= 0 else "Connect a controller to configure its buttons, D-pad, triggers and sticks.")
func _begin_capture(action: int, slot: int):
 capture_action = action
 capture_slot = slot
 ready_axes.clear()
 if device >= 0:
  for axis in JOY_AXIS_MAX:
   if absf(Input.get_joy_axis(device, axis)) < 0.35: ready_axes[axis] = true
 hint.text = "Press input for " + Settings.ACTIONS[action] + ". Esc cancels."
 cancel_capture.show()
 _refresh()
func _cancel_capture():
 capture_action = -1
 if is_instance_valid(hint): hint.text = "Select a binding to change it."
 if is_instance_valid(cancel_capture): cancel_capture.hide()
 if not drafts.is_empty(): _refresh()
func _capture_event(event: InputEvent):
 if capture_action < 0: return
 if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
  _cancel_capture()
  get_viewport().set_input_as_handled()
  return
 if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
  get_viewport().set_input_as_handled()
 var binding = Settings.from_event(event, device, ready_axes)
 if binding.is_empty():
  return
 message.text = Settings.assign(_draft(), capture_action, capture_slot, binding)
 _cancel_capture()
func _clear(action: int, slot: int):
 _cancel_capture()
 _draft().bindings[action][slot] = { }
 message.text = "Binding cleared. Apply & back to save."
 _refresh()
func _apply():
 if capture_action >= 0: return
 var updates = { }
 for key in drafts:
  if not Settings.missing(drafts[key]).is_empty(): return
  updates[key] = Settings.sanitize(drafts[key], draft_devices[key])
 var error = settings.commit(config, updates)
 if error != OK:
  message.text = "Could not save preferences: " + error_string(error)
  return
 close_page()
 profiles_saved.emit()
func _connection_changed(_id: int, _connected: bool):
 if is_visible_in_tree():
  capture_action = -1
  _populate(device)
  message.text = "Controller list updated. Review the selected input profile."
