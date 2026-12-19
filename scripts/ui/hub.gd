extends Control

## Editable control hub. All layout and widgets live in hub.tscn; this script
## binds buttons to signals and renders the state supplied by main.gd.

const GameSettings = preload("res://scripts/gameplay/game_settings.gd")
const OPTION_ROW_LABELS := ["TRACK", "DIFFICULTY", "SCAN SPEED"]

signal calculate_requested
signal play_requested
signal load_track_requested
signal track_previous_requested
signal track_next_requested
signal track_selected(index: int)
signal difficulty_selected(value: String)
signal speed_selected(value: String)
signal seed_selected(seed_value: int)
signal offset_changed(delta_ms: float)
signal parallax_toggle_requested
signal fullscreen_toggle_requested

@onready var autoplay: CheckBox = %AutoplayCheck
@onready var record_video: CheckBox = %RecordCheck
@onready var recordings_button: Button = %OpenRecordings
@onready var _nav_play_button: Button = %NavPlayButton
@onready var _nav_library_button: Button = %NavLibraryButton
@onready var _nav_settings_button: Button = %NavSettingsButton
@onready var _play_page: Control = %PlayPage
@onready var _library_page: Control = %LibraryPage
@onready var _settings_page: Control = %SettingsPage
@onready var _status_label: Label = %StatusLabel
@onready var _track_position_label: Label = %TrackPositionLabel
@onready var _track_title_label: Label = %TrackTitleLabel
@onready var _track_artist_label: Label = %TrackArtistLabel
@onready var _track_genre_label: Label = %TrackGenreLabel
@onready var _prev_track_button: Button = %PrevTrackButton
@onready var _next_track_button: Button = %NextTrackButton
@onready var _load_track_button: Button = %LoadTrackButton
@onready var _difficulty_low_button: Button = %DifficultyLowButton
@onready var _difficulty_mid_button: Button = %DifficultyMidButton
@onready var _difficulty_high_button: Button = %DifficultyHighButton
@onready var _difficulty_extra_button: Button = %DifficultyExtraButton
@onready var _speed_slow_button: Button = %SpeedSlowButton
@onready var _speed_mid_button: Button = %SpeedMidButton
@onready var _speed_fast_button: Button = %SpeedFastButton
@onready var _speed_extra_button: Button = %SpeedExtraButton
@onready var _seed_01_button: Button = %Seed01Button
@onready var _seed_02_button: Button = %Seed02Button
@onready var _seed_03_button: Button = %Seed03Button
@onready var _offset_minus_button: Button = %OffsetMinusButton
@onready var _offset_value_label: Label = %OffsetValueLabel
@onready var _offset_plus_button: Button = %OffsetPlusButton
@onready var _focus_hint_label: Label = %FocusHintLabel
@onready var _chart_status_label: Label = %ChartStatusLabel
@onready var _chart_hint_label: Label = %ChartHintLabel
@onready var _chart_stats_label: Label = %ChartStatsLabel
@onready var _chart_meta_label: Label = %ChartMetaLabel
@onready var _chart_focus_label: Label = %ChartFocusLabel
@onready var _seed_progress_label: Label = %SeedProgressLabel
@onready var _error_label: Label = %ErrorLabel
@onready var _calculate_button: Button = %CalculateButton
@onready var _play_button: Button = %PlayButton
@onready var _track_count_label: Label = %TrackCountLabel
@onready var _track_list: ItemList = %TrackList
@onready var _use_track_button: Button = %UseTrackButton
@onready var _browse_track_button: Button = %BrowseTrackButton
@onready var _library_current_label: Label = %LibraryCurrentLabel
@onready var _library_info_label: Label = %LibraryInfoLabel
@onready var _settings_offset_minus_button: Button = %SettingsOffsetMinusButton
@onready var _settings_offset_value_label: Label = %SettingsOffsetValueLabel
@onready var _settings_offset_plus_button: Button = %SettingsOffsetPlusButton
@onready var _parallax_toggle_button: Button = %ParallaxToggleButton
@onready var _fullscreen_button: Button = %FullscreenButton
@onready var _footer_hint_label: Label = %FooterHintLabel
@onready var _parallax_status_label: Label = %ParallaxStatusLabel
@onready var _calc_overlay: Control = %CalcOverlay
@onready var _calc_track_label: Label = %CalcTrackLabel
@onready var _calc_progress: ProgressBar = %CalcProgress
@onready var _calc_time_label: Label = %CalcTimeLabel

var _tracks: Array = []
var _tracks_signature := ""
var _track_index := -1
var _last_track_index := -2
var _selected_library_index := -1
var _loaded_track_path := ""
var _option_row := 1
var _is_analyzing := false
var _parallax_enabled := true
var _offset_ms := 0.0
var _calc_anim := 0.0


func _ready() -> void:
	_connect_signals()
	_calc_overlay.visible = false
	set_page("play")
	set_process(false)


func _connect_signals() -> void:
	_nav_play_button.pressed.connect(set_page.bind("play"))
	_nav_library_button.pressed.connect(set_page.bind("library"))
	_nav_settings_button.pressed.connect(set_page.bind("settings"))
	_prev_track_button.pressed.connect(_on_previous_track_pressed)
	_next_track_button.pressed.connect(_on_next_track_pressed)
	_load_track_button.pressed.connect(_on_load_track_pressed)
	_browse_track_button.pressed.connect(_on_load_track_pressed)
	_difficulty_low_button.pressed.connect(_on_difficulty_pressed.bind("low"))
	_difficulty_mid_button.pressed.connect(_on_difficulty_pressed.bind("mid"))
	_difficulty_high_button.pressed.connect(_on_difficulty_pressed.bind("high"))
	_difficulty_extra_button.pressed.connect(_on_difficulty_pressed.bind("extra"))
	_speed_slow_button.pressed.connect(_on_speed_pressed.bind("slow"))
	_speed_mid_button.pressed.connect(_on_speed_pressed.bind("mid"))
	_speed_fast_button.pressed.connect(_on_speed_pressed.bind("fast"))
	_speed_extra_button.pressed.connect(_on_speed_pressed.bind("extra"))
	_seed_01_button.pressed.connect(_on_seed_pressed.bind(101))
	_seed_02_button.pressed.connect(_on_seed_pressed.bind(202))
	_seed_03_button.pressed.connect(_on_seed_pressed.bind(303))
	_offset_minus_button.pressed.connect(_on_offset_pressed.bind(-GameSettings.AUDIO_OFFSET_STEP_MS))
	_offset_plus_button.pressed.connect(_on_offset_pressed.bind(GameSettings.AUDIO_OFFSET_STEP_MS))
	_settings_offset_minus_button.pressed.connect(_on_offset_pressed.bind(-GameSettings.AUDIO_OFFSET_STEP_MS))
	_settings_offset_plus_button.pressed.connect(_on_offset_pressed.bind(GameSettings.AUDIO_OFFSET_STEP_MS))
	_calculate_button.pressed.connect(_on_calculate_pressed)
	_play_button.pressed.connect(_on_play_pressed)
	_track_list.item_selected.connect(_on_library_item_selected)
	_track_list.item_activated.connect(_on_library_item_activated)
	_use_track_button.pressed.connect(_on_use_track_pressed)
	_parallax_toggle_button.pressed.connect(_on_parallax_pressed)
	_fullscreen_button.pressed.connect(_on_fullscreen_pressed)


func set_page(page: String) -> void:
	if page not in ["play", "library", "settings"]:
		page = "play"
	_play_page.visible = page == "play"
	_library_page.visible = page == "library"
	_settings_page.visible = page == "settings"
	_nav_play_button.set_pressed_no_signal(page == "play")
	_nav_library_button.set_pressed_no_signal(page == "library")
	_nav_settings_button.set_pressed_no_signal(page == "settings")
	if page == "library":
		_refresh_library_info()


func render_state(state: Dictionary) -> void:
	_tracks = state.get("tracks", [])
	_sync_track_list()
	_track_index = int(state.get("track_index", -1))
	if _track_index != _last_track_index:
		_last_track_index = _track_index
		_selected_library_index = _track_index
		if _track_index < 0:
			_track_list.deselect_all()
	if _selected_library_index >= 0 and _selected_library_index < _track_list.item_count:
		var selected_items := _track_list.get_selected_items()
		if selected_items.is_empty() or selected_items[0] != _selected_library_index:
			_track_list.select(_selected_library_index)
	_loaded_track_path = String(state.get("loaded_track_path", ""))
	_option_row = clampi(int(state.get("option_row", 1)), 0, OPTION_ROW_LABELS.size() - 1)
	_is_analyzing = bool(state.get("is_analyzing", false))
	_parallax_enabled = bool(state.get("parallax_enabled", true))
	_offset_ms = float(state.get("offset_ms", 0.0))
	var difficulty := String(state.get("difficulty", "mid"))
	var speed := String(state.get("speed", "mid"))
	var selected_seed := GameSettings.normalize_chart_seed(int(state.get("seed", GameSettings.DEFAULT_CHART_SEED)))
	var allowed_speeds: Array = state.get("allowed_speeds", GameSettings.allowed_speeds(difficulty))
	var has_chart := bool(state.get("has_chart", false))
	var chart: Dictionary = state.get("chart", {})
	var title := String(state.get("track_title", ""))
	if title.is_empty():
		title = String(chart.get("title", "No track selected"))
	var artist := String(state.get("track_artist", ""))
	var genre := String(state.get("track_genre", ""))

	_track_title_label.text = title.to_upper()
	_track_artist_label.text = artist if not artist.is_empty() else "Unknown artist"
	_track_genre_label.text = genre.to_upper() if not genre.is_empty() else "NO GENRE"
	if _track_index >= 0 and not _tracks.is_empty():
		_track_position_label.text = "TRACK %d / %d" % [_track_index + 1, _tracks.size()]
	else:
		_track_position_label.text = "CUSTOM FILE" if not _loaded_track_path.is_empty() else "NO TRACK"

	_prev_track_button.disabled = _is_analyzing or _tracks.size() <= 1
	_next_track_button.disabled = _is_analyzing or _tracks.size() <= 1
	_load_track_button.disabled = _is_analyzing
	_browse_track_button.disabled = _is_analyzing

	var difficulty_buttons := {
		"low": _difficulty_low_button,
		"mid": _difficulty_mid_button,
		"high": _difficulty_high_button,
		"extra": _difficulty_extra_button,
	}
	for value_v: Variant in difficulty_buttons.keys():
		var button: Button = difficulty_buttons[value_v]
		button.set_pressed_no_signal(String(value_v) == difficulty)
		button.disabled = _is_analyzing
	var speed_buttons := {
		"slow": _speed_slow_button,
		"mid": _speed_mid_button,
		"fast": _speed_fast_button,
		"extra": _speed_extra_button,
	}
	for value_v: Variant in speed_buttons.keys():
		var button: Button = speed_buttons[value_v]
		button.set_pressed_no_signal(String(value_v) == speed)
		button.disabled = _is_analyzing or not allowed_speeds.has(String(value_v))
	var seed_buttons := {
		101: _seed_01_button,
		202: _seed_02_button,
		303: _seed_03_button,
	}
	var seed_progress: Dictionary = state.get("seed_progress", {})
	for seed_v: Variant in seed_buttons.keys():
		var button: Button = seed_buttons[seed_v]
		var seed_value := int(seed_v)
		button.set_pressed_no_signal(seed_value == selected_seed)
		button.disabled = _is_analyzing
		button.text = _seed_button_text(seed_value, seed_progress)

	var offset_text := "%+d ms" % int(round(_offset_ms))
	_offset_value_label.text = offset_text
	_settings_offset_value_label.text = offset_text
	_offset_minus_button.disabled = _is_analyzing
	_offset_plus_button.disabled = _is_analyzing
	_settings_offset_minus_button.disabled = _is_analyzing
	_settings_offset_plus_button.disabled = _is_analyzing
	_focus_hint_label.text = "TAB   /   %s      ←   →" % OPTION_ROW_LABELS[_option_row]

	var status_text := "SETUP"
	var status_color := Color("#ffcedd")
	if _is_analyzing:
		status_text = "CALCULATING"
		status_color = Color("#9be9cf")
	elif _loaded_track_path.is_empty():
		status_text = "NO TRACK"
		status_color = Color("#ff667d")
	elif has_chart:
		status_text = "LEVEL READY"
		status_color = Color("#9be9cf")
	_status_label.text = status_text
	_status_label.add_theme_color_override("font_color", status_color)

	if has_chart:
		var stats: Dictionary = chart.get("stats", {})
		var generation: Dictionary = chart.get("generation", {})
		var scan: Dictionary = chart.get("scan", {})
		_chart_status_label.text = "LEVEL READY"
		_chart_status_label.add_theme_color_override("font_color", Color("#9be9cf"))
		_chart_hint_label.text = "Chart is prepared and cached for this track, difficulty and speed."
		_chart_stats_label.text = "%.1f BPM   /   %d NOTES   /   %d HOLDS   /   %d CHORDS   /   %d PASSES   /   %.0f SEC" % [
			float(scan.get("bpm", 0.0)),
			int(stats.get("note_count", 0)),
			int(stats.get("hold_count", 0)),
			int(stats.get("chord_count", 0)),
			int(stats.get("pass_count", 0)),
			float(chart.get("duration_sec", 0.0)),
		]
		var duration := maxf(float(chart.get("duration_sec", 0.1)), 0.1)
		var source_format := String(generation.get("source_format", String(chart.get("audio", "")).get_extension())).to_upper()
		var density_class := String(generation.get("density_class", "standard")).to_upper()
		var auto := "AUTO+" if generation.get("rhythm", {}).get("matches", 0) > 0 else "AUTO"
		_chart_meta_label.text = "%s %s   /   %s DENSITY   /   %.2f NOTES/SEC   /   %d DUAL HOLDS   /   %d TRANSFERS" % [
			auto, source_format,
			density_class,
			float(stats.get("note_count", 0)) / duration,
			int(generation.get("dual_hold_count", generation.get("roll_run_count", 0))),
			int(generation.get("transfer_pair_count", 0)),
		]
		_chart_focus_label.text = "CHART FOCUS: %s   /   %s   /   %s" % [
			String(generation.get("chart_focus", "AUTO")),
			String(generation.get("timing_mode", "grid")).to_upper(),
			GameSettings.chart_seed_label(selected_seed),
		]
		_seed_progress_label.text = _format_seed_progress(seed_progress, selected_seed)
		_chart_focus_label.visible = true
		_seed_progress_label.visible = true
		_chart_stats_label.visible = true
		_chart_meta_label.visible = true
	else:
		_chart_status_label.text = "BUILD YOUR CHART"
		_chart_status_label.add_theme_color_override("font_color", Color("#ffcedd"))
		_chart_hint_label.text = "Choose a track, difficulty and speed, then press CALCULATE (C)."
		_chart_stats_label.text = ""
		_chart_meta_label.text = ""
		_chart_focus_label.text = "CHART FOCUS: AUTO   /   %s" % GameSettings.chart_seed_label(selected_seed)
		_seed_progress_label.text = _format_seed_progress(seed_progress, selected_seed)
		_chart_focus_label.visible = true
		_seed_progress_label.visible = true
		_chart_stats_label.visible = false
		_chart_meta_label.visible = false

	var error_text := String(state.get("error_message", ""))
	_error_label.text = ("ERROR: " + error_text) if not error_text.is_empty() else ""
	_error_label.visible = not error_text.is_empty()

	var calc_enabled := bool(state.get("calc_enabled", false))
	_calculate_button.disabled = not calc_enabled
	if _is_analyzing:
		_calculate_button.text = "CALCULATING..."
	elif has_chart:
		_calculate_button.text = "RECALCULATE  [C]"
	else:
		_calculate_button.text = "CALCULATE  [C]"
	var play_ready := bool(state.get("play_ready", false))
	_play_button.disabled = not play_ready

	_parallax_toggle_button.set_pressed_no_signal(_parallax_enabled)
	_parallax_toggle_button.text = "PARALLAX: ON" if _parallax_enabled else "PARALLAX: OFF"
	_parallax_status_label.text = "PARALLAX: ON" if _parallax_enabled else "PARALLAX: OFF"
	_footer_hint_label.text = "C  CALCULATE   /   ENTER  PLAY   /   TAB + LEFT/RIGHT  OPTIONS   /   S  SEED   /   O  LOAD TRACK   /   [ / ]  OFFSET   /   F2  PARALLAX   /   F11  WINDOW"

	var calc_elapsed := float(state.get("calc_elapsed_sec", 0.0))
	_calc_track_label.text = title.to_upper()
	_calc_time_label.text = "%.1f s" % calc_elapsed
	_calc_overlay.visible = _is_analyzing
	set_process(_is_analyzing)
	if not _is_analyzing:
		_calc_progress.value = 0.0
	_refresh_library_info()


func set_calculation_elapsed(seconds: float) -> void:
	_calc_time_label.text = "%.1f s" % seconds


func _process(delta: float) -> void:
	if not _calc_overlay.visible:
		return
	_calc_anim += delta
	_calc_progress.value = 50.0 + 42.0 * sin(_calc_anim * 3.4)


func _sync_track_list() -> void:
	var signature_parts: Array[String] = []
	for track_v: Variant in _tracks:
		var track: Dictionary = track_v
		signature_parts.append(String(track.get("path", "")))
	var signature := "|".join(signature_parts)
	if signature == _tracks_signature:
		return
	_tracks_signature = signature
	_track_list.clear()
	for track_v: Variant in _tracks:
		var track: Dictionary = track_v
		var path := String(track.get("path", ""))
		var title := String(track.get("title", path.get_file()))
		var artist := String(track.get("artist", "Unknown artist"))
		var genre := String(track.get("genre", "Unknown"))
		_track_list.add_item("%s   /   %s   /   %s" % [title, artist, genre])
	_track_count_label.text = "%d TRACKS IN LIBRARY" % _tracks.size()


func _refresh_library_info() -> void:
	if _track_index >= 0 and _track_index < _tracks.size() and _selected_library_index < 0:
		_selected_library_index = _track_index
	if _selected_library_index >= 0 and _selected_library_index < _tracks.size():
		if _track_list.item_count > _selected_library_index and _track_list.get_selected_items().is_empty():
			_track_list.select(_selected_library_index)
		var track: Dictionary = _tracks[_selected_library_index]
		var title := String(track.get("title", "Untitled"))
		var artist := String(track.get("artist", "Unknown artist"))
		var genre := String(track.get("genre", "Unknown"))
		var bpm_hint := int(track.get("bpm_hint", 0))
		var length_hint := String(track.get("length_hint", ""))
		var license := String(track.get("license", ""))
		var details: Array[String] = [
			title,
			artist,
			genre,
		]
		if bpm_hint > 0:
			details.append("%d BPM" % bpm_hint)
		if not length_hint.is_empty():
			details.append(length_hint)
		if not license.is_empty():
			details.append(license)
		_library_info_label.text = "   /   ".join(details)
		_use_track_button.disabled = _is_analyzing
	else:
		_library_info_label.text = "Select a bundled track, or use LOAD FILE... to choose MP3 / WAV / OGG."
		_use_track_button.disabled = true
	if _track_index >= 0 and _track_index < _tracks.size():
		_library_current_label.text = "CURRENT: %d/%d   %s" % [
			_track_index + 1,
			_tracks.size(),
			String((_tracks[_track_index] as Dictionary).get("title", "")).to_upper(),
		]
	elif not _loaded_track_path.is_empty():
		_library_current_label.text = "CURRENT: CUSTOM FILE   %s" % _loaded_track_path.get_file().to_upper()
	else:
		_library_current_label.text = "CURRENT: NONE"


func _on_previous_track_pressed() -> void:
	track_previous_requested.emit()


func _on_next_track_pressed() -> void:
	track_next_requested.emit()


func _on_load_track_pressed() -> void:
	load_track_requested.emit()


func _on_difficulty_pressed(value: String) -> void:
	difficulty_selected.emit(value)


func _on_speed_pressed(value: String) -> void:
	speed_selected.emit(value)


func _on_seed_pressed(seed_value: int) -> void:
	seed_selected.emit(seed_value)


func _seed_button_text(seed_value: int, progress: Dictionary) -> String:
	var label := GameSettings.chart_seed_label(seed_value)
	var records: Dictionary = progress.get("records", {})
	var record: Variant = records.get(seed_value, records.get(str(seed_value), {}))
	if typeof(record) != TYPE_DICTIONARY or (record as Dictionary).is_empty():
		return label
	var rec: Dictionary = record
	if bool(rec.get("full_combo", false)):
		return label + "  FC"
	if bool(rec.get("cleared", false)):
		return label + "  %.0f%%" % float(rec.get("best_accuracy", 0.0))
	return label


func _format_seed_progress(progress: Dictionary, selected_seed: int) -> String:
	var records: Dictionary = progress.get("records", {})
	var lines: Array[String] = []
	for seed_value in GameSettings.CHART_SEEDS:
		var record: Variant = records.get(seed_value, records.get(str(seed_value), {}))
		var status := "NOT CLEARED"
		if typeof(record) == TYPE_DICTIONARY and not (record as Dictionary).is_empty():
			var rec: Dictionary = record
			if bool(rec.get("full_combo", false)):
				status = "FULL COMBO"
			elif bool(rec.get("cleared", false)):
				status = "%.2f%%" % float(rec.get("best_accuracy", 0.0))
		var marker := ">" if seed_value == selected_seed else " "
		lines.append("%s %s — %s" % [marker, GameSettings.chart_seed_label(seed_value), status])
	var mastery := int(progress.get("mastery", 0))
	var total := int(progress.get("total", GameSettings.CHART_SEEDS.size()))
	lines.append("FULL COMBO MASTERY: %d/%d" % [mastery, total])
	return "\n".join(lines)


func _on_offset_pressed(delta_ms: float) -> void:
	offset_changed.emit(delta_ms)


func _on_calculate_pressed() -> void:
	calculate_requested.emit()


func _on_play_pressed() -> void:
	play_requested.emit()


func _on_library_item_selected(index: int) -> void:
	_selected_library_index = index
	_refresh_library_info()


func _on_library_item_activated(index: int) -> void:
	if index < 0 or index >= _tracks.size():
		return
	_selected_library_index = index
	track_selected.emit(index)
	set_page("play")


func _on_use_track_pressed() -> void:
	if _selected_library_index < 0 or _selected_library_index >= _tracks.size():
		return
	track_selected.emit(_selected_library_index)
	set_page("play")


func _on_parallax_pressed() -> void:
	parallax_toggle_requested.emit()


func _on_fullscreen_pressed() -> void:
	fullscreen_toggle_requested.emit()
