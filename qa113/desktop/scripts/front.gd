extends Control
const Ink = preload("res://scripts/menu_ink.gd")
const MenuTheme = preload("res://scripts/menu_theme.gd")
const Mark = preload("res://scripts/menu_mark.gd")
const Action = preload("res://scripts/menu_action.gd")
const Field = preload("res://scripts/menu_field.gdshader")
const Layout = preload("res://scripts/menu_layout.gd")
const Motion = preload("res://scripts/menu_icon_motion.gd")
var brand_glyph := Motion.new()
var tall := false
var backdrop := ColorRect.new()
var app
var canvas := Control.new()
var layer := Control.new()
var notice := Label.new()
var art := Node2D.new()
var surface := ShaderMaterial.new()
var choices: Array[Button] = []
var start_action: Button
var current := 0
var section := "home"
var home_choice := 1
var accent := Ink.MAGENTA
var page_title := ""
var page_subtitle := ""
var left_title_size := 82
var enter_tween: Tween


func _ready() -> void:
    Ink.fonts()
    var black := ColorRect.new()
    black.mouse_filter = MOUSE_FILTER_IGNORE
    black.color = Color("020407")
    add_child(black)
    black.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
    add_child(canvas)
    canvas.size = Vector2(1440, 810)
    var bg := backdrop
    bg.mouse_filter = MOUSE_FILTER_IGNORE
    bg.size = canvas.size
    surface.shader = Field
    bg.material = surface
    canvas.add_child(bg)
    canvas.add_child(art)
    art.draw.connect(_frame)
    brand_glyph.configure(Vector2(89.0, 83.0), 0.88, 0.16, 8.0)
    canvas.add_child(brand_glyph)
    brand_glyph.draw.connect(_draw_brand_glyph)
    canvas.add_child(layer)
    layer.size = canvas.size
    layer.mouse_filter = MOUSE_FILTER_IGNORE
    canvas.add_child(notice)
    notice.mouse_filter = MOUSE_FILTER_IGNORE
    notice.position = Vector2(300, 728)
    notice.size = Vector2(840, 34)
    notice.add_theme_font_override("font", Ink.interface_face)
    notice.add_theme_font_size_override("font_size", 16)
    notice.add_theme_color_override("font_color", Color("b3bfcf"))
    notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    resized.connect(_fit)
    _fit()
    show_section("home")


func _fit() -> void:
    tall = size.x < size.y * 0.92
    canvas.size = Layout.TALL if tall else Layout.WIDE
    var factor := minf(size.x / canvas.size.x, size.y / canvas.size.y)
    canvas.scale = Vector2.ONE * factor
    canvas.position = (size - canvas.size * factor) * 0.5
    backdrop.size = canvas.size
    layer.size = canvas.size
    notice.position = Vector2(45, 1060) if tall else Vector2(300, 728)
    notice.size.x = 710 if tall else 840
    brand_glyph.rest_position = Vector2(61, 74) if tall else Vector2(89, 83)
    for item in layer.get_children():
        Layout.place(item, section, tall)
    for item in canvas.get_children():
        if item.has_meta("wide_form"):
            item.position = Vector2(79, item.get_meta("tall_start")) if tall else item.get_meta("wide_form")
    art.queue_redraw()


func pin_form(form: Control, wide: Vector2, tall_y: float) -> void:
    form.set_meta("wide_form", wide)
    form.set_meta("tall_start", tall_y)
    form.position = Vector2(79, tall_y) if tall else wide


func _place(item: CanvasItem) -> void:
    Layout.remember(item)
    Layout.place(item, section, tall)


func _poly(points: Array) -> PackedVector2Array:
    var out := PackedVector2Array()
    for i in range(0, points.size(), 2):
        out.append(Vector2(points[i], points[i + 1]))
    return out


func _draw_brand_glyph() -> void:
    for p in [Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)]:
        var sq := Rect2(p * 8.5, Vector2(7.4, 7.4))
        brand_glyph.draw_rect(sq, Color("69224e"))
        brand_glyph.draw_rect(sq, Ink.MAGENTA, false, 1.2, true)


func _frame() -> void:
    # Top and bottom traces tuck around the safe area like the edge of a playfield.
    if tall:
        art.draw_set_transform(Vector2.ZERO, 0, Layout.TALL / Layout.WIDE)
    var rail := Color("23404b")
    art.draw_polyline(_poly([38, 155, 38, 81, 68, 51, 386, 51]), Color(rail, 0.84), 1.15, true)
    art.draw_polyline(_poly([401, 51, 1373, 51, 1402, 80, 1402, 193]), Color(rail, 0.72), 1.0, true)
    art.draw_polyline(_poly([38, 618, 38, 729, 68, 759, 397, 759]), Color(rail, 0.82), 1.15, true)
    art.draw_polyline(_poly([410, 759, 1372, 759, 1402, 729, 1402, 626]), Color(rail, 0.82), 1.15, true)
    Ink.trace(art, _poly([38, 119, 38, 82, 68, 52, 170, 52]), Ink.TEAL, 1.55, 0.78)
    Ink.trace(art, _poly([1273, 52, 1372, 52, 1402, 82, 1402, 116]), Ink.TEAL, 1.55, 0.54)
    Ink.trace(art, _poly([38, 696, 38, 729, 68, 758, 147, 758]), Ink.MAGENTA, 1.55, 0.59)
    Ink.trace(art, _poly([1300, 758, 1372, 758, 1402, 728, 1402, 704]), Ink.MAGENTA, 1.55, 0.49)
    art.draw_set_transform_matrix(Transform2D.IDENTITY)
    if section != "home":
        Ink.write(
            art, Vector2(94, 90) if tall else Vector2(123, 98), "DOWNSTACK", Ink.display, 28, Color("d4e2e7")
        )
    if section == "home":
        Ink.write(
            art,
            Vector2(400, 454) if tall else Vector2(720, 571),
            "DOWNSTACK",
            Ink.display,
            77,
            Ink.WHITE,
            0.5
        )
    elif not page_title.is_empty():
        Ink.write(
            art,
            Vector2(500, 208) if tall else Vector2(347, 573),
            page_title,
            Ink.display,
            56 if tall else left_title_size,
            Ink.WHITE,
            0.5
        )
        if not page_subtitle.is_empty():
            Ink.write(
                art,
                Vector2(500, 247) if tall else Vector2(347, 608),
                page_subtitle,
                Ink.interface_face,
                20,
                accent,
                0.5
            )


func clear_page(next: String, color: Color) -> void:
    section = next
    brand_glyph.visible = section != "home"
    accent = color
    page_title = ""
    page_subtitle = ""
    left_title_size = 82
    for child in layer.get_children():
        layer.remove_child(child)
        child.queue_free()
    choices.clear()
    start_action = null
    current = 0
    notice.text = ""
    surface.set_shader_parameter("home", section == "home")
    surface.set_shader_parameter("accent", Vector3(color.r, color.g, color.b))
    art.queue_redraw()


func animate_entry() -> void:
    if enter_tween:
        enter_tween.kill()
    layer.modulate.a = 0.64
    layer.position = Vector2(0, 5)
    enter_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    enter_tween.tween_property(layer, "modulate:a", 1.0, 0.16)
    enter_tween.tween_property(layer, "position", Vector2.ZERO, 0.19)


func fixed_mark(sh: int, hue: Color, center: Vector2, unit: float) -> void:
    var r := Vector2(maxf(330.0, unit * 4.05), unit * 3.3)
    var mark := Mark.new()
    mark.setup(sh, hue, unit)
    mark.position = center - r * 0.5
    mark.size = r
    layer.add_child(mark)
    mark.set_meta("tall_center", true)
    _place(mark)


func button(
    title: String,
    rect: Rect2,
    callback: Callable,
    style: String,
    icon: String,
    hue: Color,
    extra: String = "",
    sh: int = -1,
    cell: float = 80.0
) -> Button:
    var hit: Button = app._button("", layer, callback)
    hit.accessibility_name = title
    hit.tooltip_text = MenuTheme.SETTINGS_HELP.get(title, "")
    hit.position = rect.position
    hit.size = rect.size
    hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
    var empty := StyleBoxEmpty.new()
    for state in ["normal", "focus", "hover", "pressed", "hover_pressed", "disabled", "disabled_focus"]:
        hit.add_theme_stylebox_override(state, empty)
    var face := Action.new()
    face.attach(hit, title, icon, hue, style, extra, sh, cell)
    hit.mouse_entered.connect(hit.grab_focus)
    hit.focus_entered.connect(
        func():
            var i := choices.find(hit)
            if i >= 0:
                current = i
                if section == "home":
                    home_choice = i
    )
    choices.append(hit)
    _place(hit)
    return hit


func nav_vertical() -> void:
    for i in choices.size():
        var b := choices[i]
        b.focus_neighbor_top = b.get_path_to(choices[posmod(i - 1, choices.size())])
        b.focus_neighbor_bottom = b.get_path_to(choices[(i + 1) % choices.size()])


func nav_home() -> void:
    var neighbors = [[0, 1, 0, 3], [0, 1, 1, 2], [4, 2, 1, 2], [3, 4, 0, 3], [3, 2, 0, 4]]
    for i in choices.size():
        for j in 4:
            choices[i].set_focus_neighbor(
                [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM][j],
                choices[i].get_path_to(choices[neighbors[i][j]])
            )


func focus_first() -> void:
    if is_visible_in_tree() and not choices.is_empty():
        choices[clampi(current, 0, choices.size() - 1)].grab_focus()


func back(callback: Callable) -> Button:
    return button("BACK", Rect2(83, 670, 138, 55), callback, "minor", "back", Ink.TEAL)


func show_section(next: String) -> void:
    match next:
        "home":
            clear_page("home", Ink.MAGENTA)
            fixed_mark(0, Ink.MAGENTA, Vector2(720, 331), 126)
            button(
                "ONLINE",
                Rect2(129, 180, 340, 340),
                show_section.bind("online"),
                "mark",
                "",
                Ink.YELLOW,
                "",
                1,
                79
            )
            button(
                "LOCAL PLAY",
                Rect2(955, 180, 340, 340),
                show_section.bind("local"),
                "mark",
                "",
                Ink.GREEN,
                "",
                2,
                79
            )
            button(
                "SETTINGS",
                Rect2(1164, 672, 180, 53),
                show_section.bind("settings"),
                "minor",
                "gear",
                Ink.TEAL
            )
            if OS.has_feature("web"):
                button(
                    "FULLSCREEN",
                    Rect2(82, 672, 190, 53),
                    app._toggle_fullscreen,
                    "minor",
                    "fullscreen",
                    Ink.TEAL
                )
            else:
                button("QUIT", Rect2(83, 672, 118, 53), app.request_exit, "minor", "quit", Ink.MAGENTA)
            button(
                "SOUND",
                Rect2(280 if OS.has_feature("web") else 222, 672, 145, 53),
                app._open_sound,
                "minor",
                "sound",
                Ink.TEAL
            )
            current = home_choice
            nav_home()
        "local":
            clear_page("local", Ink.GREEN)
            page_title = "LOCAL PLAY"
            fixed_mark(2, accent, Vector2(347, 325), 111)
            button(
                "40-LINE SPRINT",
                Rect2(663, 269, 648, 122),
                app._sprint,
                "row",
                "sprint",
                accent,
                app.menu_best
            )
            button("LOCAL MULTIPLAYER", Rect2(663, 415, 648, 98), app._local, "row", "multi", accent)
            back(show_section.bind("home"))
            nav_vertical()
        "online":
            clear_page("online", Ink.YELLOW)
            page_title = "ONLINE"
            fixed_mark(1, accent, Vector2(347, 337), 117)
            button(
                "HOST ROOM", Rect2(663, 278, 648, 104), app._choose_network.bind(true), "row", "host", accent
            )
            button(
                "JOIN ROOM", Rect2(663, 408, 648, 104), app._choose_network.bind(false), "row", "join", accent
            )
            back(show_section.bind("home"))
            nav_vertical()
        "sound":
            clear_page("sound", Ink.TEAL)
            page_title = "SOUND"
            var speaker := Motion.new()
            var holder := Control.new()
            holder.mouse_filter = MOUSE_FILTER_IGNORE
            holder.position = Vector2(347, 338)
            holder.set_meta("tall_center", true)
            layer.add_child(holder)
            _place(holder)
            speaker.configure(Vector2.ZERO, 3.0, 0.38, 6.0)
            holder.add_child(speaker)
            speaker.draw.connect(func(): Ink.icon(speaker, Vector2.ZERO, "sound", Ink.TEAL, 6.2))
            back(app._close_sound)
        "host", "join":
            clear_page(next, Ink.YELLOW)
            page_title = "HOST ROOM" if next == "host" else "JOIN ROOM"
            fixed_mark(1, accent, Vector2(347, 337), 109)
            back(app._go_back)
            button("SETTINGS", Rect2(1155, 672, 190, 53), app._open_settings, "minor", "gear", Ink.TEAL)
        "settings":
            clear_page("settings", Ink.TEAL)
            page_title = "SETTINGS"
            fixed_mark(3, accent, Vector2(347, 337), 103)
            var titles := ["BINDS", "HANDLING", "APPEARANCE"]
            var hues := [Ink.TEAL, Ink.GREEN, Ink.MAGENTA]
            for i in 3:
                button(
                    titles[i],
                    Rect2(663, 219 + i * 113, 648, 87),
                    app._open_tab.bind(i),
                    "row",
                    titles[i].to_lower(),
                    hues[i]
                )
            back(show_section.bind("home"))
            nav_vertical()
    refresh_notice()
    art.queue_redraw()
    animate_entry()
    focus_first()


func label(s: String, rect: Rect2, face: Font, points: int, color: Color) -> Label:
    var l := Label.new()
    l.text = s
    l.add_theme_font_override("font", face)
    l.add_theme_font_size_override("font_size", points)
    l.add_theme_color_override("font_color", color)
    l.mouse_filter = MOUSE_FILTER_IGNORE
    l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    l.position = rect.position
    l.size = rect.size
    l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    layer.add_child(l)
    _place(l)
    return l


func separator(x: float, y: float, w: float) -> void:
    var line := ColorRect.new()
    line.color = Color("24404a")
    line.position = Vector2(x, y)
    line.size = Vector2(w, 1.25)
    line.mouse_filter = MOUSE_FILTER_IGNORE
    layer.add_child(line)
    _place(line)


func roster() -> void:
    var previous := get_viewport().gui_get_focus_owner()
    var previous_id := ""
    if previous in choices and is_instance_valid(previous):
        previous_id = previous.get_meta("menu_id", previous.accessibility_name)
    var room = app.room
    var online: bool = room.online
    var sprint: bool = app.session_kind == "sprint"
    var count: int = room.roster.size()
    clear_page("lobby", Ink.YELLOW if online else Ink.GREEN)
    page_title = "40-LINE SPRINT" if sprint else ("ONLINE ROOM" if online else "LOCAL PLAY")
    left_title_size = 68 if sprint else 76
    fixed_mark(1 if online else 2, accent, Vector2(347, 330), 96)
    if not sprint:
        page_subtitle = "MULTIPLAYER LOBBY"
    if online and not room.room_code.is_empty():
        label("ROOM CODE", Rect2(118, 606, 126, 43), Ink.interface_face, 14, Ink.SOFT)
        var code := LineEdit.new()
        code.text = room.room_code
        code.accessibility_name = "Room code"
        code.editable = false
        code.focus_entered.connect(code.select_all)
        code.add_theme_stylebox_override("read_only", StyleBoxEmpty.new())
        code.add_theme_font_override("font", Ink.mono)
        code.add_theme_font_size_override("font_size", 18)
        code.add_theme_color_override("font_uneditable_color", Ink.WHITE)
        code.position = Vector2(224, 604)
        code.size = Vector2(201, 44)
        layer.add_child(code)
        _place(code)
        button("COPY", Rect2(430, 606, 120, 44), app._copy_room_code, "minor", "copy", accent)
    refresh_notice()
    if app.drawer.visible:
        back(app._close_editor)
        art.queue_redraw()
        return
    var y := 197.0
    if sprint:
        label("PERSONAL BEST", Rect2(668, 175, 560, 35), Ink.interface_face, 16, Ink.SOFT)
        label(
            app.menu_best if app.menu_best != "—" else "--:--.---",
            Rect2(665, 202, 630, 85),
            Ink.display,
            74,
            Ink.WHITE
        )
        y = 327
    else:
        label("%s / 4  PLAYERS" % count, Rect2(666, 149, 630, 48), Ink.display, 38, Ink.WHITE)
        separator(667, 207, 642)
        y = 220
    for i in count:
        var p = room.roster[i]
        var mine: bool = p.owner == room.local_id()
        var device_name: String = p.input if mine else ("HOST" if p.owner == 1 else "REMOTE")
        label(p.name, Rect2(676, y, 266, 55), Ink.interface_face, 25, Ink.WHITE).tooltip_text = p.name
        label(device_name, Rect2(950, y, 164, 55), Ink.mono, 16, Ink.SOFT).tooltip_text = device_name
        if mine:
            (
                button("EDIT", Rect2(1129, y + 3, 120, 48), app._editor.bind(p), "minor", "edit", accent)
                . set_meta("menu_id", "edit_" + str(p.id))
            )
            if not sprint:
                button("", Rect2(1264, y + 3, 48, 48), app._remove_player.bind(p), "minor", "cross", Ink.MAGENTA).accessibility_name = (
                    "Remove " + p.name
                )
        separator(667, y + 58, 642)
        y += 71
    if count < (1 if sprint else 4):
        current = choices.size()
        button("ADD PLAYER", Rect2(667, y + 9, 640, 72), app._editor.bind({}), "row", "plus", accent)
    if room.hosting:
        if not sprint:
            button(
                "MATCH RULES",
                Rect2(667, 644, 235, 56),
                app._editor.bind({}, true),
                "minor",
                "handling",
                Ink.TEAL
            )
        if count:
            current = choices.size()
            start_action = button(
                "START SPRINT" if sprint else ("PRACTICE" if count == 1 else "START MATCH"),
                Rect2(930, 624, 379, 77),
                room.begin,
                "row",
                "go",
                accent
            )
    else:
        label("WAITING FOR HOST", Rect2(910, 637, 390, 55), Ink.display, 36, Ink.SOFT)
    back(app._go_back)
    if online:
        button("SETTINGS", Rect2(241, 672, 177, 52), app._open_settings, "minor", "gear", Ink.TEAL)
    if not previous_id.is_empty():
        for i in choices.size():
            if choices[i].get_meta("menu_id", choices[i].accessibility_name) == previous_id:
                current = i
                break
    art.queue_redraw()
    focus_first()


func refresh_notice() -> void:
    if not is_visible_in_tree():
        return
    var message: String = app.status.text
    var show_status := (
        section in ["host", "join"]
        or message.begins_with("Could")
        or message.begins_with("Reconnect")
        or message == "Room code copied."
        or message.begins_with("Hosting · UDP")
    )
    if (
        section == "lobby"
        and app.room.online
        and not app.room.roster.any(func(p): return p.owner == app.room.local_id())
    ):
        if not show_status:
            message = "SPECTATING  ·  Add a player to join the match."
        show_status = true
    var caption := message if show_status else ""
    if notice.text != caption:
        notice.text = caption
