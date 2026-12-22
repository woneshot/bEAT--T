@tool
extends Control

const StageSkin = preload("res://scripts/ui/stage_skin.gd")
const Frame = preload("res://scripts/ui/scan/scan_frame.gd")
const Rules = preload("res://scripts/gameplay/game_rules.gd")

@export var cue_color := StageSkin.LIGHT
@export var special_color := StageSkin.GOLD
@export var perfect_color := Color("#75e6ff")
@export var good_color := Color("#fff0b8")
@export var hit_color := Color("#ffd166")
@export var miss_color := Color("#ff667d")

@onready var _title: Label = $TrackTitle
@onready var _details: Label = $MapInfo
@onready var _cue: Label = $Action
@onready var _following: Label = $Following
@onready var _combo: Label = $Combo
@onready var _judgment: Label = $Judgment

var _skin := StageSkin.new(self)
var _score := 0
var _accuracy := 100.0


func _draw() -> void:
	_skin.draw_stage()
	_skin.draw_meters(_score, _accuracy)


func bind(chart: Dictionary) -> void:
	var gen: Dictionary = chart.get("generation", {})
	var rating := int(gen.get("rating", {}).get("level", 0))
	var details := "%.1f BPM   %s / %s" % [float(chart.scan.bpm),
		String(gen.get("difficulty", "low")).to_upper(), String(gen.get("speed", "mid")).to_upper()]
	_title.text = chart.get("title", "Untitled Track")
	_details.text = details + ("   LV %d" % rating if rating > 0 else "")


func present(frame: Frame) -> void:
	var session: GameSession = frame.session
	var last := session.last_judgment()
	var age := frame.time - float(last.get("time_sec", -10.0))
	var pulse := clampf(1.0 - age / 0.2, 0, 1) if frame.motion and last.get("grade") != "miss" else 0.0
	var score := session.million_score()
	var accuracy := session.accuracy()
	if _score != score or not is_equal_approx(_accuracy, accuracy):
		_score = score
		_accuracy = accuracy
		queue_redraw()
	_combo.text = "COMBO   %d" % session.combo
	_combo.scale = Vector2.ONE * (1.0 + 0.07 * pulse)
	_judgment.visible = not last.is_empty() and age >= 0 and age <= 0.38
	if _judgment.visible:
		var grade := String(last.grade)
		_judgment.text = grade.to_upper() + timing_hint(last)
		_judgment.modulate = Color(_grade_color(grade), clampf((0.38 - age) / 0.14, 0, 1))
	var action := ""
	var following: Array[String] = []
	var transfer := frame.active_transfer_hint()
	if not session.active_roll_chain().is_empty():
		action = "HOLD" if frame.time < float(session.active_roll_chain().end_sec) - 0.11 else "RELEASE"
	elif not transfer.is_empty():
		var next_action := "LOCK" if transfer.to_lock else "HOLD"
		var target := "%s %s" % [next_action, Rules.LANE_KEYS[int(transfer.to)]]
		action = target if transfer.automatic else "RELEASE %s  /  %s" % [Rules.LANE_KEYS[int(transfer.from)], target]
		following = frame.upcoming_group_labels(int(transfer.get("group_index", -1)), 5)
	else:
		var group := frame.next_pending_group()
		if not group.get("notes", []).is_empty():
			action = "NEXT   " + frame.format_group_keys(group)
			var skip_chain := -1
			for note: Dictionary in group["notes"]:
				if note.get("pattern", "") == "roll":
					skip_chain = int(note.get("roll_chain_index", -1))
					break
			following = frame.upcoming_group_labels(int(group.get("group_index", -1)), 5, skip_chain)
	_cue.text = action
	_cue.modulate = cue_color if action.begins_with("NEXT") else special_color
	_following.text = " / ".join(following)


func current_cue() -> Label:
	return _judgment if _judgment.visible else _cue


static func timing_hint(judgment: Dictionary) -> String:
	var delta := float(judgment.get("delta_ms", 0.0))
	if judgment.get("grade", "") not in ["good", "hit"] or is_zero_approx(delta):
		return ""
	return "   %s %d ms" % ["EARLY" if delta < 0 else "LATE", roundi(absf(delta))]


func _grade_color(grade: String) -> Color:
	match grade:
		"perfect":
			return perfect_color
		"good":
			return good_color
		"hit":
			return hit_color
		"miss":
			return miss_color
		_:
			return Color.WHITE
