extends Control
const Glass = preload("res://scripts/menu_glass.gdshader")
const Motion = preload("res://scripts/menu_icon_motion.gd")

var kind := 0
var hue := Color.WHITE
var unit := 94.0
var mat := ShaderMaterial.new()
var sprite := ColorRect.new()
var drift := Motion.new()
var signature_clock := 0.0


func setup(shape: int, tint: Color, cell: float) -> void:
    kind = shape
    hue = tint
    unit = cell


func _ready() -> void:
    mouse_filter = MOUSE_FILTER_IGNORE
    sprite.mouse_filter = MOUSE_FILTER_IGNORE
    mat.shader = Glass
    mat.set_shader_parameter("glyph", kind)
    mat.set_shader_parameter("neon", Vector3(hue.r, hue.g, hue.b))
    mat.set_shader_parameter("cell", unit)
    sprite.material = mat
    var turn := Motion.Turn.GEAR if kind == 3 else Motion.Turn.NONE
    var phase: float = [0.12, 0.43, 0.81, 0.35][kind]
    var period: float = [8.0, 6.0, 4.8, 8.0][kind]
    var travel := clampf(unit * 0.047, 0.92, 4.7)
    drift.configure(size * 0.5, travel, phase, period, turn)
    drift.add_child(sprite)
    add_child(drift)
    resized.connect(_layout)
    visibility_changed.connect(_sync_processing)
    _sync_processing()
    _layout()


func _layout() -> void:
    drift.rest_position = size * 0.5
    sprite.position = -size * 0.5
    sprite.size = size
    mat.set_shader_parameter("rect_size", size)


func _sync_processing() -> void:
    set_process(kind == 0 and is_visible_in_tree())


func _process(delta: float) -> void:
    signature_clock = fposmod(signature_clock + delta, 4.0)
    mat.set_shader_parameter("phase", signature_clock / 4.0)


func light(level: float) -> void:
    mat.set_shader_parameter("focus", level)
