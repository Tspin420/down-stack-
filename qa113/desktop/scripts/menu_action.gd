extends Control
const Ink = preload("res://scripts/menu_ink.gd")
const Rail = preload("res://scripts/menu_rail.gdshader")
const Mark = preload("res://scripts/menu_mark.gd")
const Motion = preload("res://scripts/menu_icon_motion.gd")
var symbol_motion
var hit: Button
var title_text := ""
var detail := ""
var icon_name := ""
var hue := Color.WHITE
var format := "row"
var cell := 80.0
var shape := -1
var level := 0.0
var timer: Tween
var beam: Tween
var surface := ShaderMaterial.new()
var glyph
var lettering := Node2D.new()


func attach(
    b: Button,
    t: String,
    symbol: String,
    color: Color,
    style: String,
    extra: String = "",
    sh: int = -1,
    step: float = 80.0
) -> void:
    hit = b
    title_text = t
    icon_name = symbol
    hue = color
    format = style
    detail = extra
    shape = sh
    cell = step
    Ink.fonts()
    mouse_filter = MOUSE_FILTER_IGNORE
    size = b.size
    pivot_offset = size * 0.5
    b.add_child(self)
    if format == "mark":
        glyph = Mark.new()
        glyph.setup(shape, hue, cell)
        glyph.position = Vector2(0, 0)
        glyph.size = Vector2(size.x, size.y - 51.0)
        add_child(glyph)
    elif format == "row":
        var sheet := ColorRect.new()
        sheet.mouse_filter = MOUSE_FILTER_IGNORE
        sheet.position = Vector2(-12, -12)
        sheet.size = size + Vector2(24, 24)
        surface.shader = Rail
        surface.set_shader_parameter("surface_size", size)
        surface.set_shader_parameter("accent", Vector3(hue.r, hue.g, hue.b))
        sheet.material = surface
        add_child(sheet)
    if not icon_name.is_empty():
        var origin := Vector2(18.0, size.y * 0.5)
        if format == "row":
            origin = Vector2(47.0, size.y * 0.5 - (13.0 if not detail.is_empty() else 0.0))
        symbol_motion = Motion.new()
        var phase := float(posmod(title_text.hash() + roundi(hit.position.y), 997)) / 997.0
        var turn := Motion.Turn.GEAR if icon_name == "gear" else Motion.Turn.NONE
        symbol_motion.configure(origin, 1.25 if format == "row" else 1.0, phase, 6.0, turn)
        add_child(symbol_motion)
        symbol_motion.draw.connect(_paint_symbols)
    add_child(lettering)
    lettering.draw.connect(_paint)
    hit.focus_entered.connect(emphasize.bind(1.0))
    hit.focus_exited.connect(emphasize.bind(0.0))
    hit.button_down.connect(emphasize.bind(0.50))
    hit.button_up.connect(func(): emphasize(1.0 if hit.has_focus() else 0.0))
    _set_level(0.0)


func emphasize(to: float) -> void:
    if timer:
        timer.kill()
    timer = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
    timer.tween_method(_set_level, level, to, 0.15 if to >= level else 0.19)
    if beam:
        beam.kill()
    if format != "row":
        return
    if to == 1.0:
        beam = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
        beam.tween_method(_sweep, -0.15, 1.20, 0.38)
    else:
        _sweep(-1.0)


func _sweep(x: float) -> void:
    surface.set_shader_parameter("sweep", x)


func _set_level(x: float) -> void:
    level = x
    if glyph:
        glyph.light(x)
    var grow := 0.012 if format == "row" else (0.033 if format == "mark" else 0.016)
    scale = Vector2.ONE * (1.0 + grow * x)
    position = Vector2(0.0, -(5.5 if format == "mark" else 2.0) * x)
    if format == "row":
        surface.set_shader_parameter("focus", x)
    lettering.queue_redraw()
    if symbol_motion:
        symbol_motion.queue_redraw()


func _paint_symbols() -> void:
    var moment := hue.darkened(0.37).lerp(hue, level)
    if format == "minor":
        Ink.icon(symbol_motion, Vector2.ZERO, icon_name, moment, 0.82)
        return
    Ink.icon(symbol_motion, Vector2.ZERO, icon_name, moment, 1.20)
    var arrow_at: Vector2 = Vector2(size.x - 41.0, size.y * 0.5) - symbol_motion.rest_position
    Ink.icon(symbol_motion, arrow_at, "go", Color(moment, 0.4 + 0.6 * level), 0.88 + 0.14 * level)


func _paint() -> void:
    var c := lettering
    var bright := Color("b1c4cd").lerp(Ink.WHITE, level)
    if format == "mark":
        var mid := Vector2(size.x * 0.5, size.y - 30.0)
        Ink.write(c, mid, title_text, Ink.display, 45, Color("c9d8df").lerp(Ink.WHITE, level), 0.5)
        var span := Ink.display.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 45).x
        var rail := span * 0.5 + 8.0
        var y := size.y - 15.0
        c.draw_line(Vector2(mid.x - rail, y), Vector2(mid.x + rail, y), Color(hue, 0.14), 1, true)
        if level > 0.02:
            Ink.trace(
                c,
                PackedVector2Array([Vector2(mid.x - rail, y), Vector2(mid.x - rail + 2 * rail * level, y)]),
                hue,
                2,
                level
            )
        return
    if format == "minor":
        var h := size.y * 0.5
        var x := 8.0
        if not icon_name.is_empty():
            x = 39.0
        var pts := 22 if title_text.length() < 14 else 20
        Ink.write(c, Vector2(x, h + 7.5), title_text, Ink.interface_face, pts, bright)
        if level > 0.01:
            var width := minf(
                size.x,
                x + Ink.interface_face.get_string_size(title_text, HORIZONTAL_ALIGNMENT_LEFT, -1, pts).x + 7
            )
            Ink.trace(
                c, PackedVector2Array([Vector2(3, size.y - 4), Vector2(width, size.y - 4)]), hue, 1.7, level
            )
        return
    var has_data := not detail.is_empty()
    var center := Vector2(47, size.y * 0.5 - (13.0 if has_data else 0.0))
    var label_size := 50 if size.y >= 95 else 42
    var text_at := Vector2(94, center.y + label_size * 0.32)
    Ink.write(c, text_at, title_text, Ink.display, label_size, bright)
    if has_data:
        var info_y := text_at.y + 31
        Ink.write(c, Vector2(95, info_y), "PERSONAL BEST", Ink.interface_face, 14, Color("9eafbe"))
        Ink.write(c, Vector2(222, info_y + 1), detail, Ink.mono, 18, Color("e1f4e9"))
