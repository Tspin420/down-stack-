extends Node2D

enum Turn { NONE, GEAR }
const GEAR_PERIOD := 24.0

var rest_position := Vector2.ZERO
var travel := 0.0
var phase := 0.0
var float_period := 6.0
var turn := Turn.NONE
var elapsed := 0.0


func configure(
    origin: Vector2, pixels: float, phase_turns: float, seconds: float, style: Turn = Turn.NONE
) -> void:
    rest_position = origin
    travel = pixels
    phase = phase_turns
    float_period = seconds
    turn = style
    _update_pose()


func _ready() -> void:
    visibility_changed.connect(_sync_processing)
    _sync_processing()


func _sync_processing() -> void:
    set_process(is_visible_in_tree())


func _process(delta: float) -> void:
    elapsed = fposmod(elapsed + delta, GEAR_PERIOD)
    _update_pose()


func _update_pose() -> void:
    var angle := TAU * (elapsed / float_period + phase)
    position = rest_position + Vector2(0.24 * cos(angle), sin(angle)) * travel
    rotation = TAU * elapsed / GEAR_PERIOD if turn == Turn.GEAR else 0.0
