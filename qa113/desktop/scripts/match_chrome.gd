extends RefCounted
const Ink = preload("res://scripts/menu_ink.gd")
var app
var left := Control.new()
var right := Control.new()
var status_letters := Node2D.new()
var last_value := ""


func _style(col: Color, body: Color, bright: float) -> StyleBoxFlat:
    var face := StyleBoxFlat.new()
    face.bg_color = body
    face.border_color = Color(col, bright)
    face.set_border_width_all(1)
    face.set_corner_radius_all(3)
    face.shadow_color = Color(col, 0.17 * bright)
    face.shadow_size = 3
    face.content_margin_top = 0
    face.content_margin_bottom = 0
    face.content_margin_left = 29
    face.content_margin_right = 12
    return face


func install(host) -> void:
    app = host
    Ink.fonts()
    var parent = app.play_top.get_parent()
    parent.add_child(left)
    parent.move_child(left, 0)
    parent.add_child(right)
    left.mouse_filter = Control.MOUSE_FILTER_IGNORE
    right.mouse_filter = Control.MOUSE_FILTER_IGNORE
    app.play_top.self_modulate = Color(1, 1, 1, 0)
    app.play_top.add_child(status_letters)
    status_letters.draw.connect(_draw_status)
    app.play_top.resized.connect(status_letters.queue_redraw)
    # Text changes on the real label also redraw the handmade sprint badge in the same frame.
    app.play_top.draw.connect(_status_changed)
    for b in [app.end_button, app.retry_button, app.back_button, app.leave_button]:
        b.draw.connect(_draw_button.bind(b))
        b.add_theme_font_override("font", Ink.interface_face)
        b.add_theme_constant_override("outline_size", 0)
        b.add_theme_font_size_override("font_size", 13)
        b.add_theme_color_override("font_color", Color("c8dddd"))
        b.add_theme_color_override("font_hover_color", Color.WHITE)
        b.add_theme_stylebox_override("normal", _style(Ink.TEAL, Color("092024"), 0.76))
        b.add_theme_stylebox_override("hover", _style(Ink.TEAL, Color("0a2728"), 0.96))
        b.add_theme_stylebox_override("pressed", _style(Ink.TEAL, Color("134245"), 1.0))
        b.add_theme_stylebox_override("focus", _style(Ink.TEAL, Color(0, 0, 0, 0), 1.0))


func _draw_button(b: Button) -> void:
    var p := Vector2(14.0, b.size.y * 0.5)
    if b == app.end_button or b == app.retry_button:
        var radius := 4.0
        b.draw_arc(p, radius, -1.8, 3.9, 20, Ink.TEAL, 1.25, true)
        b.draw_polyline(
            PackedVector2Array([p + Vector2(-4.5, -5), p + Vector2(-4.5, -1.5), p + Vector2(-1, -2.0)]),
            Ink.TEAL,
            1.1,
            true
        )
    else:
        Ink.icon(b, p, "quit", Ink.TEAL, 0.56)


func _status_changed() -> void:
    if last_value != app.play_top.text:
        last_value = app.play_top.text
        status_letters.queue_redraw()


func _draw_status() -> void:
    var value: String = app.play_top.text
    if value.is_empty():
        return
    if value.begins_with("SPRINT  ·"):
        value = "40-LINE SPRINT"
    var height: float = app.play_top.size.y
    var cell := maxf(3.0, minf(6.2, height * 0.197))
    var y := height * 0.5 - cell
    for p in [Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)]:
        var r := Rect2(Vector2(1, y) + p * cell, Vector2.ONE * (cell - 0.35))
        status_letters.draw_rect(r, Color("66183e"))
        status_letters.draw_rect(r, Ink.MAGENTA, false, 0.83, true)
    var max_w: float = app.play_top.size.x - 3.0 * cell - 12.0
    var pts := 21 if value == "40-LINE SPRINT" else 17
    var face: Font = Ink.display if value == "40-LINE SPRINT" else Ink.interface_face
    status_letters.draw_string(
        face,
        Vector2(cell * 3 + 10, height * 0.5 + pts * 0.32),
        value,
        HORIZONTAL_ALIGNMENT_LEFT,
        max_w,
        pts,
        Ink.WHITE
    )
    var end_text := cell * 3 + 25 + face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, pts).x
    if end_text < app.play_top.size.x - 18:
        status_letters.draw_line(
            Vector2(end_text, height * 0.5),
            Vector2(app.play_top.size.x - 9, height * 0.5),
            Color("24434a"),
            0.83,
            true
        )
        status_letters.draw_line(
            Vector2(end_text, height * 0.5),
            Vector2(end_text + minf(23.0, app.play_top.size.x - 10 - end_text), height * 0.5),
            Color(Ink.MAGENTA, 0.53),
            1.0,
            true
        )


func align() -> void:
    if app.views.is_empty() or not app.play_panel.is_visible_in_tree():
        return
    var parent: HBoxContainer = app.play_top.get_parent()
    var xmin := INF
    var xmax := -INF
    for view in app.views.values():
        if not is_instance_valid(view):
            continue
        var t: Transform2D = (
            parent.get_global_transform_with_canvas().affine_inverse()
            * view.get_global_transform_with_canvas()
        )
        var holding: Rect2 = t * view._hold_rect
        var next_piece: Rect2 = t * view._next_rect
        var playfield: Rect2 = t * Rect2(view._origin, Vector2(10, 20) * view._cell)
        xmin = minf(xmin, minf(holding.position.x, playfield.position.x))
        xmax = maxf(xmax, maxf(next_piece.end.x, playfield.end.x))
    if not is_finite(xmin):
        return
    var gap := parent.get_theme_constant("separation")
    if xmax - xmin < minf(parent.size.x, 575.0):
        var middle: float = (xmax + xmin) * 0.5
        xmin = minf(xmin, middle - 287.5)
        xmax = maxf(xmax, middle + 287.5)
    left.custom_minimum_size.x = maxf(0, xmin - gap)
    right.custom_minimum_size.x = maxf(0, parent.size.x - xmax - gap)
