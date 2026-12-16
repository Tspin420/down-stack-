extends RefCounted
const Ink = preload("res://scripts/menu_ink.gd")
const SETTINGS_HELP = {
    "SETTINGS": "Set up controls, handling and appearance for each player.",
    "BINDS": "Choose the keys or controller inputs for each action.",
    "HANDLING": "Adjust sideways movement and soft drop for this player.",
    "APPEARANCE": "Choose the look of this player’s blocks and landing guide.",
    "SOUND": "Adjust sound effects and music separately.",
    "EDIT": "Edit this player’s name, input device and settings.",
    "MATCH RULES": "Set the garbage warning time and line-clear delay for everyone.",
}


static func panel(hue: Color, active: bool) -> StyleBoxFlat:
    var style := StyleBoxFlat.new()
    style.bg_color = Color("071217").lerp(hue, 0.085 if active else 0.012)
    style.border_color = Color(hue, 0.91 if active else 0.32)
    style.set_border_width_all(1)
    style.border_width_left = 3 if active else 1
    style.set_corner_radius_all(3)
    style.content_margin_left = 15
    style.content_margin_right = 15
    style.content_margin_top = 5
    style.content_margin_bottom = 5
    style.shadow_size = 3 if active else 0
    style.shadow_color = Color(hue, 0.11)
    return style


static func button(b: Button, hue: Color, selected: bool = false) -> void:
    b.add_theme_stylebox_override("normal", panel(hue, selected))
    b.add_theme_stylebox_override("hover", panel(hue, true))
    b.add_theme_stylebox_override("pressed", panel(hue, true))
    var focus := panel(hue, true)
    focus.draw_center = false
    b.add_theme_stylebox_override("focus", focus)
    b.add_theme_color_override("font_color", Ink.WHITE if selected else Color("b9cbd1"))


static func lamp(color: Color) -> Texture2D:
    var data := (
        '<svg width="18" height="18" xmlns="http://www.w3.org/2000/svg"><rect x="1.5" y="1.5" width="15" height="15" rx="1.4" fill="#104237" stroke="#'
        + color.to_html(false)
        + '" stroke-width="2.4"/><rect x="4" y="4" width="10" height="10" rx="0.8" fill="none" stroke="#c2ffe4" stroke-width="1"/></svg>'
    )
    var img := Image.new()
    img.load_svg_from_string(data, 2.0)
    var tex := ImageTexture.create_from_image(img)
    tex.set_size_override(Vector2i(18, 18))
    return tex


static func handling(node: VBoxContainer, compact: bool = false) -> void:
    var top := Label.new()
    top.text = "HANDLING"
    top.add_theme_font_override("font", Ink.display)
    top.add_theme_font_size_override("font_size", 23 if compact else 39)
    top.add_theme_color_override("font_color", Ink.WHITE)
    node.add_child(top)
    node.move_child(top, 0)
    node.add_theme_constant_override("separation", 5 if compact else 17)
    var thumb := lamp(Ink.GREEN)
    for slider in [node.das, node.arr, node.soft]:
        var row: HBoxContainer = slider.get_parent()
        row.custom_minimum_size.y = 34 if compact else 50
        row.add_theme_constant_override("separation", 18)
        var tag: Label = row.get_child(0)
        tag.custom_minimum_size.x = 140
        tag.add_theme_font_override("font", Ink.interface_face)
        tag.add_theme_font_size_override("font_size", 20)
        var value: Label = row.get_child(2)
        value.custom_minimum_size.x = 85
        value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
        value.add_theme_font_override("font", Ink.mono)
        value.add_theme_font_size_override("font_size", 20)
        value.add_theme_color_override("font_color", Color("baffdf"))
        slider.tick_count = 10
        slider.ticks_on_borders = true
        for item in ["grabber", "grabber_highlight", "grabber_disabled"]:
            slider.add_theme_icon_override(item, thumb)
        for item in ["slider", "grabber_area", "grabber_area_highlight"]:
            var track := StyleBoxFlat.new()
            track.bg_color = Color("20363f") if item == "slider" else Ink.GREEN
            track.set_content_margin_all(2.2)
            track.set_corner_radius_all(1)
            slider.add_theme_stylebox_override(item, track)
    node.instant_soft.add_theme_font_override("font", Ink.interface_face)
    node.instant_soft.add_theme_font_size_override("font_size", 19)
    node.instant_soft.custom_minimum_size.y = 32 if compact else 48
    if compact:
        node.reset_button.custom_minimum_size.y = 32
    node.reset_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
    node.reset_button.add_theme_font_override("font", Ink.interface_face)
    button(node.reset_button, Ink.TEAL)


static func build() -> Theme:
    Ink.fonts()
    var theme := Theme.new()
    theme.default_font = Ink.interface_face
    theme.default_font_size = 17
    var quiet := panel(Ink.TEAL, false)
    var active := panel(Ink.TEAL, true)
    var focus := active.duplicate() as StyleBoxFlat
    focus.draw_center = false
    focus.border_width_left = 3
    var muted := panel(Color("5d757e"), false)
    for type in ["Button", "OptionButton", "CheckButton"]:
        theme.set_stylebox("normal", type, quiet)
        theme.set_stylebox("hover", type, active)
        theme.set_stylebox("pressed", type, active)
        theme.set_stylebox("focus", type, focus)
        theme.set_stylebox("disabled", type, muted)
        theme.set_color("font_color", type, Ink.WHITE)
        theme.set_color("font_disabled_color", type, Color("779099"))
    theme.set_stylebox("normal", "LineEdit", quiet)
    theme.set_stylebox("focus", "LineEdit", active)
    theme.set_stylebox("panel", "PopupMenu", quiet)
    theme.set_stylebox("hover", "PopupMenu", active)
    theme.set_constant("v_separation", "PopupMenu", 12)
    var tip := panel(Ink.TEAL, false)
    tip.bg_color = Color("0a161c")
    tip.border_color = Color("448986")
    tip.content_margin_top = 9
    tip.content_margin_bottom = 9
    theme.set_stylebox("panel", "TooltipPanel", tip)
    theme.set_font("font", "TooltipLabel", Ink.interface_face)
    theme.set_font_size("font_size", "TooltipLabel", 16)
    theme.set_color("font_color", "TooltipLabel", Ink.WHITE)
    for active_state in [false, true]:
        var icon := switch_icon(active_state)
        var state := "checked" if active_state else "unchecked"
        theme.set_icon(state, "CheckButton", icon)
        theme.set_icon(state + "_mirrored", "CheckButton", icon)
    theme.set_color("font_color", "Label", Ink.WHITE)
    var shell := panel(Ink.TEAL, false)
    shell.set_content_margin_all(22)
    theme.set_stylebox("panel", "AcceptDialog", shell)
    theme.set_stylebox("grabber_area", "VScrollBar", quiet)
    var thumb := lamp(Ink.TEAL)
    for state in ["grabber", "grabber_highlight", "grabber_disabled"]:
        theme.set_icon(state, "HSlider", thumb)
    for state in ["slider", "grabber_area", "grabber_area_highlight"]:
        var track := StyleBoxFlat.new()
        track.bg_color = Color("21373e") if state == "slider" else Ink.TEAL
        track.set_content_margin_all(2)
        theme.set_stylebox(state, "HSlider", track)
    theme.set_stylebox("focus", "Slider", focus)
    return theme


static func heading(text: String, parent: Node, points := 34) -> Label:
    Ink.fonts()
    var label := Label.new()
    label.text = text
    label.add_theme_font_override("font", Ink.display)
    label.add_theme_font_size_override("font_size", points)
    parent.add_child(label)
    return label


static func switch_icon(enabled: bool) -> Texture2D:
    var accent := "#64f2cd" if enabled else "#59747d"
    var inner := "#173b33" if enabled else "#0d171d"
    var x := 24 if enabled else 4
    var cap := "#d2fff1" if enabled else "#91a4ae"
    var data := (
        '<svg xmlns="http://www.w3.org/2000/svg" width="43" height="20"><rect x="1" y="1" width="41" height="18" rx="3" fill="%s" stroke="%s" stroke-width="1.5"/><rect x="%d" y="4" width="15" height="12" rx="1.5" fill="%s" stroke="%s"/></svg>'
        % [inner, accent, x, accent, cap]
    )
    var image := Image.new()
    image.load_svg_from_string(data, 2)
    var texture := ImageTexture.create_from_image(image)
    texture.set_size_override(Vector2i(43, 20))
    return texture
