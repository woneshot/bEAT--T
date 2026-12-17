extends Node2D

## The stage samples song time. No wall clock animation during pause or a seek.
const POSE_BEATS := 8.0
const BLEND_SECONDS := 0.38

@onready var _studio: Sprite2D = $Studio
@onready var _performer: Sprite2D = $Performer
@onready var _portrait: ShaderMaterial = $Performer.material
@onready var _console: ShaderMaterial = $Console.material


func align_field(field: Rect2) -> void:
	_console.set_shader_parameter("playfield", Vector4(field.position.x, field.position.y, field.size.x, field.size.y))


func present(seconds: float, scan: Dictionary, motion: bool, hit: float) -> void:
	var time := seconds if motion else 0.0
	var bpm := clampf(float(scan.get("bpm", 120.0)), 60.0, 240.0)
	var beats := maxf(time - float(scan.get("beat_zero_sec", 0.0)), 0.0) * bpm / 60.0 if motion else 0.0
	var phrase := beats / POSE_BEATS
	var beat := pow(1.0 - fposmod(beats, 1.0), 4.0) if motion else 0.0
	var phase := int(floor(phrase)) % 3
	var transition := 1.0 - fposmod(phrase, 1.0)
	var blend := 1.0 - smoothstep(0.0, BLEND_SECONDS * bpm / (60.0 * POSE_BEATS), transition)
	var pan := Vector2(sin(time * 0.57), sin(time * 0.88))
	_studio.position = Vector2(960, 540) - pan * Vector2(23, 12)
	var exposure := 0.74 + 0.15 * beat + 0.11 * hit
	_studio.self_modulate = Color(exposure, 0.95 * exposure, exposure)
	_performer.position = Vector2(166, 495) + pan * Vector2(10, 7) + Vector2(0, 4 * beat)
	_portrait.set_shader_parameter("pose", phase)
	_portrait.set_shader_parameter("transition", blend)
	_portrait.set_shader_parameter("beat", beat)
	_console.set_shader_parameter("phase", time)
	_console.set_shader_parameter("pulse", hit)
