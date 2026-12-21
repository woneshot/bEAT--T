class_name ResultStore
extends RefCounted

# Versioned local player results. Results are keyed by the stable chart_id
# (audio fingerprint + seed + difficulty + speed + focus + generator version
# + chart hash), while progress summaries are grouped by track + difficulty
# across the three user-facing seed variations.

const Settings = preload("res://scripts/gameplay/game_settings.gd")

const RESULTS_PATH := "user://beat_results_v2.json"
const STORE_VERSION := 1


static func record_result(
	chart: Dictionary,
	session: RefCounted,
	seed_value: int = -1,
	path: String = RESULTS_PATH
) -> Dictionary:
	if chart.is_empty() or session == null:
		return {"ok": false, "error": "Missing chart or session."}
	if not bool(session.get("finished")):
		return {"ok": false, "error": "The run is not finished."}
	var data := load_data(path)
	var records: Dictionary = data["records"]
	var generation: Dictionary = chart.get("generation", {})
	var difficulty := Settings.normalize_difficulty(String(generation.get("difficulty", "low")))
	var used_seed := seed_value
	if used_seed < 0:
		used_seed = int(generation.get("seed", Settings.DEFAULT_CHART_SEED))
	if used_seed not in Settings.CHART_SEEDS:
		used_seed = Settings.normalize_chart_seed(used_seed)
	var chart_id := String(chart.get("chart_id", generation.get("chart_id", "")))
	if chart_id.is_empty():
		chart_id = _fallback_chart_id(chart, used_seed)
	var accuracy := float(session.call("accuracy"))
	var score := int(session.call("million_score"))
	var max_combo := int(session.get("max_combo"))
	var miss_count := int(session.get("miss_count"))
	var full_combo := miss_count == 0
	var track_key := String(chart.get("audio", chart.get("title", "unknown")))
	var source_sha := String(generation.get("source_sha256", ""))
	var existing: Dictionary = records.get(chart_id, {})
	var attempts := int(existing.get("attempts", 0)) + 1
	var previous_full_combo := bool(existing.get("full_combo", false))
	var previous_best_accuracy := float(existing.get("best_accuracy", -1.0))
	var previous_best_score := int(existing.get("best_score", -1))
	var better := (
		not existing.has("best_accuracy")
		or (full_combo and not previous_full_combo)
		or (full_combo == previous_full_combo and accuracy > previous_best_accuracy + 0.0001)
		or (
			is_equal_approx(accuracy, previous_best_accuracy)
			and score > previous_best_score
		)
	)
	var best_accuracy := maxf(previous_best_accuracy, accuracy)
	var best_score := maxi(previous_best_score, score)
	var record := {
		"chart_id": chart_id,
		"track_key": track_key,
		"source_sha256": source_sha,
		"title": String(chart.get("title", "Untitled Track")),
		"artist": String(chart.get("artist", "Unknown Artist")),
		"difficulty": difficulty,
		"difficulty_set": 2,
		"speed": String(generation.get("speed", "mid")),
		"seed": used_seed,
		"chart_focus": String(generation.get("chart_focus", "AUTO")),
		"best_score": best_score if better else previous_best_score,
		"best_accuracy": best_accuracy if better else previous_best_accuracy,
		"max_combo": maxi(int(existing.get("max_combo", 0)), max_combo),
		"full_combo": previous_full_combo or full_combo,
		"cleared": bool(existing.get("cleared", false)) or bool(session.get("finished")),
		"attempts": attempts,
		"last_accuracy": accuracy,
		"last_score": score,
		"last_rank": String(session.call("rank")),
		"updated_unix": int(Time.get_unix_time_from_system()),
	}
	records[chart_id] = record
	data["records"] = records
	var saved := _save_data(data, path)
	return {
		"ok": saved,
		"record": record,
		"full_combo": full_combo,
		"accuracy": accuracy,
	}


static func progress_for(
	track_key: String,
	difficulty: String,
	path: String = RESULTS_PATH
) -> Dictionary:
	var data := load_data(path)
	var records: Dictionary = data["records"]
	var diff := Settings.normalize_difficulty(difficulty)
	var per_seed := {}
	for seed_value in Settings.CHART_SEEDS:
		per_seed[seed_value] = {}
	for record_v: Variant in records.values():
		if typeof(record_v) != TYPE_DICTIONARY:
			continue
		var record: Dictionary = record_v
		# Keep historical records on disk, outside the merged Low leaderboard.
		if diff == "low" and int(record.get("difficulty_set", 1)) < 2:
			continue
		if String(record.get("difficulty", "")) != diff:
			continue
		var record_track := String(record.get("track_key", ""))
		if record_track != track_key and String(record.get("source_sha256", "")).is_empty():
			continue
		if record_track != track_key:
			# Callers may pass the track path; match title fallback only when the
			# path is not available (handled by caller-provided key).
			continue
		var seed_value := int(record.get("seed", Settings.DEFAULT_CHART_SEED))
		if seed_value not in Settings.CHART_SEEDS:
			seed_value = Settings.normalize_chart_seed(seed_value)
		var existing: Dictionary = per_seed.get(seed_value, {})
		if existing.is_empty() or _record_is_better(record, existing):
			per_seed[seed_value] = record
	var mastered := 0
	for seed_value in Settings.CHART_SEEDS:
		var rec: Dictionary = per_seed.get(seed_value, {})
		if bool(rec.get("full_combo", false)):
			mastered += 1
	return {
		"records": per_seed,
		"mastery": mastered,
		"total": Settings.CHART_SEEDS.size(),
	}


static func load_data(path: String = RESULTS_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"version": STORE_VERSION, "records": {}}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"version": STORE_VERSION, "records": {}}
	var raw: Dictionary = parsed
	var records: Variant = raw.get("records", {})
	return {
		"version": STORE_VERSION,
		"records": records if typeof(records) == TYPE_DICTIONARY else {},
	}


static func _save_data(data: Dictionary, path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(data, "  "))
	file.close()
	return true


static func _record_is_better(candidate: Dictionary, current: Dictionary) -> bool:
	var cand_fc := bool(candidate.get("full_combo", false))
	var cur_fc := bool(current.get("full_combo", false))
	if cand_fc != cur_fc:
		return cand_fc
	var cand_acc := float(candidate.get("best_accuracy", 0.0))
	var cur_acc := float(current.get("best_accuracy", 0.0))
	if not is_equal_approx(cand_acc, cur_acc):
		return cand_acc > cur_acc
	return int(candidate.get("best_score", 0)) > int(current.get("best_score", 0))


static func _fallback_chart_id(chart: Dictionary, seed_value: int) -> String:
	var generation: Dictionary = chart.get("generation", {})
	var canonical := "%s|%s|%s|%d|%s" % [
		String(chart.get("audio", chart.get("title", "track"))),
		String(generation.get("difficulty", "low")),
		String(generation.get("speed", "mid")),
		seed_value,
		String(chart.get("chart_hash", "")),
	]
	return canonical.sha256_text().substr(0, 24)
