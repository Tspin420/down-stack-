extends RefCounted
const MAGENTA = Color("ff3dba")
const TEAL = Color("52f3ee")
const GREEN = Color("58ff9c")
const YELLOW = Color("ffcf48")
const WHITE = Color("f3f6fa")
const SOFT = Color("9db1bf")
static var display: FontFile
static var interface_face: FontFile
static var mono: FontFile


static func _font(path: String, dist: bool = true) -> FontFile:
    var face := FontFile.new()
    face.data = FileAccess.get_file_as_bytes(path)
    face.multichannel_signed_distance_field = dist
    if dist:
        face.msdf_size = 96
        face.msdf_pixel_range = 24
    else:
        face.oversampling = 2.0
    return face


static func fonts() -> void:
    if display != null:
        return
    # Rasterize the italic headings from their outlines. MSDF cuts into the A and 2.
    display = _font("res://neon/display.ttf", false)
    interface_face = _font("res://neon/interface.ttf")
    mono = _font("res://neon/time.ttf")


static func write(
    c: CanvasItem, at: Vector2, t: String, font: Font, pts: int, color: Color, align: float = 0.0
) -> void:
    var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, pts).x
    c.draw_string(font, at - Vector2(w * align, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, pts, color)


static func trace(
    c: CanvasItem, pts: PackedVector2Array, hue: Color, width: float = 1.5, strength: float = 1.0
) -> void:
    for pair in [[5.0, 0.025], [2.9, 0.065], [1.55, 0.16]]:
        c.draw_polyline(pts, Color(hue, pair[1] * strength), width * pair[0], true)
    c.draw_polyline(pts, Color(hue.lerp(Color.WHITE, 0.23), strength), width, true)


static func icon(c: CanvasItem, at: Vector2, kind: String, hue: Color, s: float = 1.0) -> void:
    c.draw_set_transform(at, 0, Vector2.ONE * s)
    var paths: Array = []
    match kind:
        "sprint":
            paths = [
                [-13, -8, -4, -8], [-17, 0, -7, 0], [-13, 8, -4, 8], [-1, -10, 15, -10, 15, 6, 0, 6, 0, -10]
            ]
        "multi":
            paths = [
                [-13, -10, -2, -10, -2, 8, -13, 8, -13, -10],
                [3, -6, 14, -6, 14, 12, 3, 12, 3, -6],
                [-12, 4, -8, 4, -8, 0, -3, 0],
                [4, 7, 8, 7, 8, 3, 13, 3]
            ]
        "host":
            paths = [[-12, 1, -12, 10, 12, 10, 12, 1], [0, 6, 0, -13], [-6, -7, 0, -13, 6, -7]]
        "join":
            paths = [[-7, -10, 12, -10, 12, 10, -7, 10], [-15, 0, 4, 0], [-2, -6, 4, 0, -2, 6]]
        "binds":
            paths = [
                [-14, -9, 14, -9, 14, 9, -14, 9, -14, -9],
                [-9, -2, -6, -2],
                [-2, -2, 1, -2],
                [5, -2, 8, -2],
                [-6, 4, 7, 4]
            ]
        "handling":
            paths = [
                [-14, -8, 0, -8],
                [5, -8, 14, -8],
                [-14, 1, -7, 1],
                [-2, 1, 14, 1],
                [-14, 9, 6, 9],
                [10, 9, 14, 9],
                [2, -11, 2, -5],
                [-5, -2, -5, 4],
                [8, 6, 8, 12]
            ]
        "appearance":
            paths = [
                [-13, 0, -7, -7, 0, -9, 7, -7, 13, 0, 7, 7, 0, 9, -7, 7, -13, 0],
                [-3, 0, 0, -3, 3, 0, 0, 3, -3, 0]
            ]
        "gear":
            for i in 8:
                var v := Vector2.from_angle(TAU * i / 8.0)
                c.draw_line(v * 8, v * 12, hue, 3, true)
            c.draw_arc(Vector2.ZERO, 8, 0, TAU, 32, hue, 2.4, true)
            c.draw_arc(Vector2.ZERO, 2.5, 0, TAU, 16, hue, 1.6, true)
        "sound":
            paths = [
                [-11, -3, -6, -3, 0, -9, 0, 9, -6, 3, -11, 3, -11, -3],
                [4, -5, 7, -2, 7, 2, 4, 5],
                [8, -8, 12, -4, 12, 4, 8, 8]
            ]
        "back":
            paths = [[-9, 0, 10, 0], [-2, -7, -9, 0, -2, 7]]
        "go":
            paths = [[-4, -7, 3, 0, -4, 7]]
        "fullscreen":
            paths = [
                [-11, -3, -11, -9, -4, -9],
                [4, -9, 11, -9, 11, -3],
                [11, 3, 11, 9, 4, 9],
                [-4, 9, -11, 9, -11, 3]
            ]
        "quit":
            paths = [[-4, -8, -10, -8, -10, 8, -4, 8], [0, -6, 6, 0, 0, 6], [-4, 0, 6, 0]]
        "plus":
            paths = [[-9, 0, 9, 0], [0, -9, 0, 9]]
        "edit":
            paths = [[-10, 8, -8, 2, 4, -10, 10, -4, -2, 8, -10, 8], [2, -8, 8, -2]]
        "cross":
            paths = [[-6, -6, 6, 6], [-6, 6, 6, -6]]
        "copy":
            paths = [[-8, -5, 5, -5, 5, 9, -8, 9, -8, -5], [-4, -9, 9, -9, 9, 5]]
    for pattern in paths:
        var pts := PackedVector2Array()
        for i in range(0, pattern.size(), 2):
            pts.append(Vector2(pattern[i], pattern[i + 1]))
        trace(c, pts, hue, 1.6, 0.91)
    c.draw_set_transform_matrix(Transform2D.IDENTITY)
