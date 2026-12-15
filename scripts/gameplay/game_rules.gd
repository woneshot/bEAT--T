class_name GameRules
extends RefCounted

const GRID_COLUMNS := 16
const GRID_ROWS := 9
const LOGICAL_SIZE := Vector2(1920.0, 1080.0)
const PLAYFIELD_RECT := Rect2(240.0, 135.0, 1440.0, 810.0)
const CELL_SIZE := 90.0
const HIT_RADIUS := 45.0

const PERFECT_MS := 45.0
const GOOD_MS := 90.0
const HOLD_GRACE_MS := 120.0

const SCORE_PERFECT := 1000
const SCORE_GOOD := 500
const SCORE_MISS := 0

const NOTE_TYPES := [
	"space_tap",
	"mouse_tap",
	"space_hold",
	"mouse_hold",
	"drag",
]


static func cell_center(cell: Vector2i) -> Vector2:
	return PLAYFIELD_RECT.position + Vector2(
		(float(cell.x) + 0.5) * CELL_SIZE,
		(float(cell.y) + 0.5) * CELL_SIZE
	)


static func is_valid_cell(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.x < GRID_COLUMNS and cell.y >= 0 and cell.y < GRID_ROWS


static func judge_delta(delta_ms: float) -> String:
	var absolute_delta := absf(delta_ms)
	if absolute_delta <= PERFECT_MS:
		return "perfect"
	if absolute_delta <= GOOD_MS:
		return "good"
	return "miss"


static func score_for_grade(grade: String) -> int:
	match grade:
		"perfect":
			return SCORE_PERFECT
		"good":
			return SCORE_GOOD
		_:
			return SCORE_MISS


static func is_pointer_hit(center: Vector2, pointer: Vector2) -> bool:
	return center.distance_to(pointer) <= HIT_RADIUS


static func rank_for_accuracy(accuracy: float) -> String:
	if accuracy >= 98.0:
		return "S+"
	if accuracy >= 95.0:
		return "S"
	if accuracy >= 90.0:
		return "A"
	if accuracy >= 80.0:
		return "B"
	if accuracy >= 70.0:
		return "C"
	return "D"
