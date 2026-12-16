extends VBoxContainer
const Settings = preload("res://scripts/input_settings.gd")
const FIXED_RATES =[5.0, 10.0, 15.0, 20.0, 30.0, 45.0, 60.0, 75.0, 90.0, 120.0]
const SOFT_DROP_HELP = "How fast the piece falls while you hold soft drop."
signal changed(values: Dictionary)
var das: HSlider
var arr: HSlider
var soft: HSlider
var automatic = true
var soft_value: Label
var instant_soft: CheckButton
var reset_button: Button
func _ready():
 add_theme_constant_override("separation", 10)
 das = _slider("DAS speed", 0, "How long you hold left or right before movement repeats.\nHigher settings shorten the wait.")
 arr = _slider("ARR speed", 0, "How fast the piece moves from column to column\nonce sideways movement starts repeating.")
 soft = _slider("Soft drop", 0, SOFT_DROP_HELP)
 soft_value = soft.get_parent().get_child(2)
 instant_soft = CheckButton.new()
 instant_soft.text = "Instant soft drop"
 instant_soft.focus_mode = Control.FOCUS_ALL
 instant_soft.tooltip_text = "Soft drop sends the piece straight to the floor.\nYou can still move or rotate it until it locks."
 add_child(instant_soft)
 reset_button = Button.new()
 reset_button.text = "Reset handling"
 reset_button.custom_minimum_size.y = 44
 reset_button.tooltip_text = "Restore default movement and soft-drop speeds for this input."
 add_child(reset_button)
 reset_button.pressed.connect(func():
  set_values(Settings.defaults(-1))
  changed.emit(values()))
 das.value_changed.connect(func(_v): changed.emit(values()))
 arr.value_changed.connect(func(_v): changed.emit(values()))
 soft.value_changed.connect(func(_v):
  automatic = false
  instant_soft.set_pressed_no_signal(false)
  _soft_label()
  changed.emit(values()))
 instant_soft.toggled.connect(func(_on):
  _soft_label()
  changed.emit(values()))
 set_values(Settings.defaults(-1))
func _slider(title: String, initial: int, description: String) -> HSlider:
 var row = HBoxContainer.new()
 row.tooltip_text = description
 row.add_theme_constant_override("separation", 8)
 add_child(row)
 var label = Label.new()
 label.text = title
 label.add_theme_font_size_override("font_size", 14)
 label.custom_minimum_size.x = 90
 row.add_child(label)
 var slider = HSlider.new()
 slider.tooltip_text = description
 slider.min_value = 1
 slider.max_value = 10
 slider.step = 1
 slider.value = initial
 slider.custom_minimum_size = Vector2(170, 34)
 slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
 slider.focus_mode = Control.FOCUS_ALL
 row.add_child(slider)
 var number = Label.new()
 number.text = "%d / 10" % initial
 number.custom_minimum_size.x = 62
 number.add_theme_font_size_override("font_size", 14)
 number.add_theme_color_override("font_color", Color("44ceff"))
 row.add_child(number)
 slider.value_changed.connect(func(v): number.text = "%d / 10" % int(v))
 return slider
func set_values(profile: Dictionary):
 das.set_value_no_signal(profile.get("das_level", 0) if profile.get("das_level", 0) else 5)
 arr.set_value_no_signal(profile.get("arr_level", 0) if profile.get("arr_level", 0) else 5)
 das.get_parent().get_child(2).text = "%d / 10" % int(das.value)
 arr.get_parent().get_child(2).text = "%d / 10" % int(arr.value)
 var rate = float(profile.get("soft_drop", -1.0))
 instant_soft.set_pressed_no_signal(rate == 0)
 automatic = rate < 0
 soft.set_value_no_signal(5 if rate <= 0 else FIXED_RATES.find(rate) + 1)
 _soft_label()
func values() -> Dictionary:
 return { "das_level": int(das.value), "arr_level": int(arr.value), "soft_drop": 0.0 if instant_soft.button_pressed else(-1.0 if automatic else FIXED_RATES[int(soft.value) - 1]) }
func _soft_label():
 var rate = float(values().soft_drop)
 soft.editable = rate != 0
 soft.modulate.a = 0.45 if rate == 0 else 1.0
 soft_value.text = "Auto" if automatic and rate != 0 else "%d / 10" % int(soft.value)
 var help_text := SOFT_DROP_HELP + ("\nUsing the default speed." if rate < 0 else "\nSet to %s." % Settings.soft_text(rate))
 if rate == 0: help_text = "Turn off Instant soft drop to adjust the falling speed."
 soft.tooltip_text = help_text
 soft.get_parent().tooltip_text = help_text
