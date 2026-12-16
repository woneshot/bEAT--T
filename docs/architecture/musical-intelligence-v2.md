# bEAT-!T — Musical Intelligence & Adaptive Mapping Engine V2

Дата: 2026-12-16. Документ фиксирует реализованную архитектуру, исследования,
метрики и известные ограничения. Живые логи остаются ровно в двух файлах:
`docs/codex-handoff.md` и `docs/dev-log.md`.

## 1. Инварианты

- Игровых клавиш по-прежнему две: F (левая половина) и J (правая), с
  раскладко-независимым вводом.
- Active Scan, 3-секундный отсчёт, пауза/рестарт, окна судейства и механики
  Tap / Chord / Hold / Roll / Transfer / Independent Hold не изменены.
- Формат `2k_active_scan` v2 обратно совместим. `scan.passes` остаётся явным
  массивом contiguous-границ; новые поля (`timing_mode`, `timing_confidence`,
  `grid_divisions`, `swing_ratio`, `variable_tempo_supported`) необязательны.
- Все результаты детерминированы по входному аудио, версиям, опциям и seed.
  Аудиоанализ и музыкальная интерпретация выполняются один раз и переиспользуются
  для всех сложностей и сидов.

## 2. Pipeline

```text
Audio
  -> Native AudioAnalyzer (GDScript, всегда доступен)
     или optional AdvancedAnalyzerBridge -> tools/advanced_audio_analyzer.py
  -> MusicIntelligence.prepare()
       Musical Event Graph (роли, salience, confidence, pitch/chroma)
       -> Adaptive Tempo Map / Timing Confidence
       -> Bars + Structure (SSM/novelty) + Phrases
       -> Motif Discovery
       -> Adaptive Musical Focus (Viterbi + hysteresis)
       -> Section Mapping Plan
       -> Unified Musical Skeleton (5 tiers)
  -> BeatmapGenerator V2
       Difficulty mapping -> seeded interpretation -> two-key grammar
       -> motif/pattern memory -> ergonomics -> Loader.validate()
  -> chart_id / chart_hash / generation metadata
  -> caches -> Active Scan gameplay -> per-seed ResultStore -> HUB progress
```

## 3. Модули

| Компонент | Файл | Ответственность |
|---|---|---|
| Native analysis | `scripts/audio/audio_analyzer.gd` | 5 частотных полос, multi-band flux, peak picking, HPSS-proxy, spectral shape, pitch/chroma, BPM/phase, версия и SHA-256 |
| Musical representation | `scripts/audio/music_intelligence.gd` | Event Graph, роли с confidence, adaptive tempo map, секции/фразы, мотивы, focus plan, skeleton |
| Optional advanced backend | `scripts/audio/advanced_analyzer_bridge.gd`, `tools/advanced_audio_analyzer.py` | локальный Python/NumPy/SciPy sidecar, общая схема, версия/кэш, fallback |
| Chart engine | `scripts/gameplay/beatmap_generator.gd` | grid/soft/onset mapping, две клавиши, holds/chords/rolls/transfers, seeds, motif memory, chart identity |
| Format | `scripts/gameplay/chart_loader.gd`, `scan_timeline.gd` | валидация v2, сохранение provenance/scan metadata, явные проходы |
| Seeds & settings | `scripts/gameplay/game_settings.gd` | `SEED 01/02/03` (101/202/303), сохранение выбора, версии |
| Results | `scripts/gameplay/result_store.gd` | `user://beat_results_v2.json`, результаты по `chart_id`, прогресс/FC по сидам |
| HUB | `scenes/ui/hub.tscn`, `scripts/ui/hub.gd`, `scripts/main.gd` | кнопки сидов, `CHART FOCUS`, лучший результат/FC, mastery, F3-диагностика |
| QA / dev tools | `tools/*`, `tests/run_v2_tests.gd` | benchmark, сравнение карт, аудио-клики, инспекция Event Graph/карт, advanced audit |

## 4. Native Analyzer

Native-анализ остаётся обязательным и самодостаточным (без Python/GPU):

- 5 полос: `kick <=140`, `bass 140–320`, `melody 320–1800`, `snare 1800–5500`,
  `air >5500` Гц; нормализованные attack/energy curve.
- HPSS-proxy: сравнение атаки с предшествующим сглаженным RMS; pitch confidence
  снижает percussive-долю для явно тональных атак.
- Спектральные признаки события: centroid, bandwidth, flatness, contrast.
- Pitch/chroma: Hann-windowed Goertzel bank по MIDI 36..83, адаптивное
  decimation до ~12 кГц и диапазон кандидатов по bass/melody evidence; chroma 12 bin.
- Peak picking с адаптивным порогом и minimum separation 60 мс; high-band peaks
  добавляются как secondary только при отсутствии nearby primary peak.
- BPM: autocorrelation + harmonic comb + prior против half-time/4:3 алиасов;
  refinement по 16-й сетке; `beat_zero_sec`.
- Артефакт содержит `analysis_version=2`, `source_sha256`,
  `hpss_available`, `pitch_available`, события и кривые.

Оптимизация: pitch-окно сокращено до ~45 мс, high-rate потоки децимируются,
Goertzel считается только по диапазону, релевантному bass/melody evidence.
Это вернуло время реальных треков к уровню baseline (3.4–7.3 с на трек).

## 5. Musical Event Graph

Каждое событие содержит:

- `id`, `time_sec`, `duration_sec`, `frame`, `onset_strength`, `energy`,
- band ratios/strengths (`kick`, `bass`, `melody`, `snare`, `air`),
  `dominant_band`, `sound_type`, `strong_bands`,
- `harmonic_strength`, `percussive_strength`, `percussive_ratio`,
  `spectral_centroid/bandwidth/flatness/contrast`,
- `pitch`, `pitch_class`, `register`, `pitch_confidence`, `chroma`,
- `role`, `role_confidence`, `role_scores` (top-4 распределение),
  `source`, `mapping_reason`, `salience`,
- `timing_mode`, `grid_position_sec`, `quantization_error_sec`,
  `metric_position`, `beat_position`, `beat_fraction`,
- `bar_index`, `section_id`, `phrase_id`, `motif_id`, `repeatability`,
  `linked_event_ids`, `skeleton_salience`, `skeleton_tier`, `anchor_id`.

Роли: `KICK`, `SNARE`, `HI_HAT`, `CYMBAL`, `DRUM`, `PERCUSSION_ACCENT`, `BASS`,
`MELODY`, `LEAD`, `VOCAL`, `HARMONY`, `PAD`, `RIFF`, `ENSEMBLE_ACCENT`,
`MUSICAL_PULSE`, `DYNAMIC_TRANSITION`, `UNKNOWN`.

Классификация вероятностная: учитываются dominance полосы, форма спектра,
percussive/harmonic evidence, pitch/register и повторяемость. `VOCAL` намеренно
не выбирается без сильных доказательств (частотная полоса не доказывает вокал).
`RIFF` присваивается повторяющимся низко-средним гармоническим атакам после
motif analysis.

## 6. Adaptive Tempo Map и Timing Confidence

- Выбор сетки: straight 16th (`4` слота/долю), ternary/swing (`3`), реже
  triplet-fine (`6`). Более плотная сетка выбирается только при значимой
  тернарной доле атак и заметно меньшей ошибке квантования.
- Для устойчивых треков сохраняется одна глобальная сетка `beat_zero_sec`;
  steady fixtures и real tracks не получают ложный variable tempo.
- Variable/rubato: короткие окна (4–16 с), локальная оценка BPM по grid
  alignment (2/8-сетка) + IOI period score; FP/FN-защита через global strong
  alignment и spread/improvement.
- Каждый сегмент получает `bpm`, `beat_zero_sec`, `confidence`, `mode`:
  - `grid` — высокая уверенность, локальная метрическая сетка;
  - `soft` — мягкое квантование (snap только при ошибке <=20 мс, иначе
    onset сохраняется);
  - `onset_anchored` — низкая уверенность/ambient, нота ставится по реальной
    музыкальной атаке.
- Swing/triplets не преобразуются в прямую 16-ю сетку.
- В generator для variable tempo строятся contiguous adaptive `scan.passes`;
  `ScanTimeline` уже работает с явными границами проходов. Абсолютное время
  события отделено от визуального движения линии; направление меняется только
  на границе прохода.

## 7. Structure, Focus и Skeleton

- **Structure**: bar descriptors (energy, density, percussive/harmonic,
  sustained, pitch, 12-bin chroma), cosine self-similarity matrix, checkerboard
  novelty, change-point boundaries с минимальной длиной секции. Секции получают
  функциональные метки (`intro/quiet/groove/peak/breakdown/ambient/transition/outro`)
  и кластерные `A/B/C`, без навязывания pop-шаблона.
- **Phrases**: 4-барные (или дробные для коротких секций) фрагменты.
- **Motifs**: bar fingerprint = слоты + role-layer + chroma; похожие бары
  кластеризуются (similarity >=0.72, separation >=1 бар) в повторяющиеся мотивы.
- **Adaptive Focus**: наблюдения по ролям/salience/плотности/ритмической
  ясности/длительности; Viterbi по фразам с transition penalty (сильнее внутри
  секции), min-duration штрафом и section boundary discount. Гистерезис не даёт
  переключать интерпретацию на каждый громкий инструмент.
- **Unified Skeleton**: каждый anchor получает `skeleton_salience` и tier
  0..4 (essential/core/support/detail/ornament); все сложности и сиды строятся
  из одного skeleton. В chart metadata сохраняются `section_plan`,
  `skeleton_summary`, `chart_focus`.

## 8. Two-Key Musical Grammar, Motifs и Seeds

- **Preview/difficulty**: grid-треки используют 16/ternary сетку и tier/focus
  evidence; soft/onset и drumless идут через event-anchored mapping с
  сохранением фраз и пауз. Roll/chord/hold создаются только из музыкальных
  условий; roll-цепочки проверяются на pass-boundary и guard; hold/chord
  проходят существующие ratio/cooldown ограничения.
- **Lane semantics**: мелодия/лид — регистр и направление контура; kick/bass —
  низкая сторона; snare/hats — высокая; акценты — call/response; при конфликте
  музыкального и эргономического выбора побеждает физически выполнимый вариант.
- **Motif memory**: слоты и lane-выбор повторяющегося мотива запоминаются
  внутри seed; повторные бары получают узнаваемый рисунок, а вариации
  привязаны к изменениям музыки.
- **Seeds**: пользовательские 101/202/303 отображаются как `SEED 01/02/03`.
  - `melodic_arc` — мелодия/бас, сильные доли, более длинные sustain;
  - `groove_pulse` — kick/snare/hats, offbeat groove, базовые hold;
  - `ensemble_weave` — riff/ensemble/harmony, акценты фраз, расширенные holds.
  Внутренне поддерживается любое целое seed; профиль выводится детерминированно.
  Сиды меняют выбранные музыкальные события, аккордовые доли, длительности
  holds и lane-рисунок, сохраняя плотность в пределах нескольких процентов.
- **Identity**: `chart_hash` считается по каноническому payload нот,
  `chart_id = sha256(source_sha256|analysis_version|generator_version|grammar_version|difficulty|seed|speed|chart_focus|chart_hash)`.
  Одинаковые входы дают одинаковый `chart_id` и notes.
- **Caches**: `_analysis_cache` хранит подготовленный analysis (`MusicIntelligence.prepare`),
  `_event_graph_cache` и `_skeleton_cache` — раздельные ссылки; chart cache
  версионирован (seed/versions в ключе). Смена seed/сложности не перезапускает
  анализ.
- **Results**: `ResultStore` пишет `user://beat_results_v2.json` по `chart_id`;
  HUB агрегирует лучший результат по track+difficulty+seed, показывает
  `SEED 01/02/03`, `FULL COMBO`, точность и `FULL COMBO MASTERY: N/3`.

## 9. Исследование open-source и выбор технологий

### MIR / audio

| Решение | Лицензия / размер | Рассмотрено | Решение |
|---|---|---|---|
| Native GDScript | проект | 5-band, HPSS-proxy, Goertzel pitch/chroma, SSM | **обязательный backend** (0 внешних зависимостей, CPU, детерминизм) |
| Python NumPy/SciPy/soundfile | BSD-3; libsndfile LGPL-2.1 (динамически) | STFT, HPSS, chroma, spectral shape, peaks, tempo | **опциональный local sidecar**; проверен на WAV/MP3, кэш по SHA-256, fallback |
| librosa | ISC | DP/PLP beat tracking, CQT/chroma, tempogram | идеи учтены, не обязателен (тянет Python + зависимости) |
| Beat This! | MIT (код/веса, ~8/78 МБ) | neural beat/downbeat | лучший кандидат для будущего neural layer; не бандлится в обязательный runtime |
| madmom | BSD-код, веса CC BY-NC-SA | neural beat/downbeat | отклонён как обязательный: NC-лицензия весов |
| Essentia | AGPLv3 + NC-модели | HPCP, TempoCNN, Melodia | идеи учтены; отклонён как обязательный из-за AGPL/NC |
| aubio | GPL-3.0 | onset/pitch | отклонён как встраиваемая зависимость |
| HTDemucs / Open-Unmix | Demucs MIT (веса неоднозначны), UMX-HQ MIT ~142 МБ | source separation | сильный будущий offline pack, но большой и не обязателен для игры; встроен provider slot |
| Basic Pitch | Apache-2.0, маленькая ONNX/TFLite | polyphonic transcription | лучший кандидат для отдельного melody/transcription pack; не обязателен |
| MELODIA / pYIN / CREPE | research/разные | predominant melody | идеи учтены; Native Goertzel + chroma дают быстрый fallback |

Вывод: тяжёлые neural-модели не должны быть обязательными для запуска игры.
Реализованы самодостаточный Native и совместимый optional Python sidecar;
будущие Beat This!/Demucs/Basic Pitch подключаются через тот же
`AdvancedAnalyzerBridge` и версионированный artifact.

### Генераторы ритм-карт

- **StepChart**: 48-позиционная swing/triplet сетка, важность 48-слотовой
  модели, seed audit (единый seed давал 87% одинаковых стартов), anchor
  retention ~85–92%, stamina/rest budgets. Взяты принципы сетки, seed
  иерархии и сдержанных повторов; не копировался код.
- **Music2Chart**: interval fingerprints, fuzzy motif similarity (~0.70),
  chord fusion, evaluation harness. Взяты идеи motif memory и QA; fret/HOPO
  механики не применимы к 2-key Active Scan.
- **NoteSight**: beat/phase, holds по sustained segments, repeated-section
  reuse, peak-density caps. Взяты holds/focus и ограничение плотности.
- **Dance Dance Convolution / TaikoNation**: neural sequence models требуют
  больших парных датасетов и домена; обучение с нуля отклонено в пользу
  объяснимого musical skeleton + candidate scoring.
- **osu!/StepMania/Clone Hero/YARG/BSMG**: изучены ranking criteria, rest/peak
  правила, читаемость и эргономика; числовые пороги других игр не копировались
  без калибровки под 2 клавиши и Active Scan.
- **Human-likeness classifier/GAN critic** отклонён как основной objective:
  может награждать generic/случайные паттерны; оставлены явные музыкальные
  и эргономические метрики.

## 10. Benchmark: baseline v7 vs V2

Условия: 13 треков (5 библиотечных + Snake Eyes + 7 синтетических),
4 сложности × 3 сида × MID-скорость = 156 карт. `docs/benchmarks/baseline_v7.json`
и `docs/benchmarks/v2_final.json`.

| Метрика | v7 | V2 |
|---|---:|---:|
| Ghost-note ratio (эвристика по событиям анализатора) | 9.20% | **0.41%** |
| Onset within 50 ms (эвристика) | 87.09% | **99.41%** |
| Avg notes per chart | 206.7 | 213.9 |
| Avg generation time | 12.0 мс | 16.9 мс |
| Determinism (повторная генерация) | — | **13/13 треков** |
| Focus consistency | — | **0.830** |
| Phrase integrity | — | **0.977** |
| Motif consistency (где мотивы есть) | — | **0.650** |
| Dynamic correlation (средняя) | — | 0.526 |
| Seed timing diff (same track/difficulty) | ~0 | **6.45%** |
| Seed pattern diff | 0.000 | **13.71%** |
| Seed non-mirror diff (timing+pattern) | ~0 | **20.15%** |
| Seed NPS spread (parity) | — | 0–2.7% по трекам |

Ключевые проблемные треки:

| Трек | Ghost v7 -> V2 | Onset<50ms v7 -> V2 | Focus V2 | Motif V2 |
|---|---:|---:|---:|---:|
| Hall of the Mountain King (classical) | 10.4% -> 0.4% | 77.0% -> 99.6% | 0.85 | 0.69 |
| Snake Eyes (DnB, local) | 9.0% -> 1.1% | 84.4% -> 98.9% | 0.78 | 0.70 |
| Ambient Pad | 59.3% -> 0.0% | 18.6% -> 100.0% | 0.86 | — |
| Drumless Melody | 19.5% -> 0.0% | 80.5% -> 100.0% | 1.00 | 0.59 |
| Rubato Expressivo | 13.5% -> 0.0% | 86.5% -> 100.0% | 0.97 | — |
| Swing Triplets | 0.0% -> 0.0% | 100% -> 100% | 0.70 | 0.39 |
| Variable Tempo Study | 0.0% -> 0.0% | 96.4% -> 100.0% | 0.79 | 0.84 |
| Voxel Revolution | 3.7% -> 2.4% | 96.2% -> 97.5% | 0.79 | 0.62 |
| Metalmania | 1.3% -> 0.6% | 98.2% -> 99.2% | 0.67 | 0.70 |

Важно: ghost/onset метрики **эвристические и self-referential** — они
сравнивают ноты с событиями того же анализатора. Это полезный regression
индикатор, но не объективное доказательство человеческого качества карты.
Нужны независимые аннотации и слепые плейтесты.

## 11. Производительность

Замеры из `v2_final.json` (headless Godot 4.7.2, CPU, один прогон):

- Native analysis: в среднем **264 мс** на синтетическом 12–16 с WAV и
  **4.7 с** на реальном треке (3.4–7.3 с; включая декодирование/Goertzel).
- `MusicIntelligence.prepare`: **1–10 мс** на WAV, **62–747 мс** на реальных
  треках (локальный tempo map дороже всего; выполняется один раз).
- Генерация карты: **0.5–2.8 мс** на синтетике, **16–57 мс** на реальных
  треках; среднее 16.9 мс.
- Advanced Python sidecar (проверено на Voxel MP3): ~2.0 с на 130 с трека
  после прогрева Python; кэш по source SHA + версии скрипта делает повтор
  мгновенным. Требует NumPy/SciPy/soundfile, поэтому опционален.
- Размер зависимостей: Native — 0; advanced — установленные пользователем
  NumPy/SciPy/soundfile; neural-модели не бандлятся.

## 12. Диагностика и QA tools

```sh
# Baseline/V2 benchmark
godot --headless --path . --script res://tools/benchmark_musical_engine.gd -- \
  --output=res://docs/benchmarks/v2_final.json --label=v2_final

# Event Graph / structure / focus / skeleton
godot --headless --path . --script res://tools/audit_intelligence.gd
godot --headless --path . --script res://tools/inspect_track_intelligence.gd -- \
  --track=res://assets/audio/library/hall_of_the_mountain_king.mp3

# Одна карта + provenance
godot --headless --path . --script res://tools/inspect_chart.gd -- \
  --track=res://assets/audio/fixtures/intelligence/ambient_pad.wav \
  --difficulty=extra --seed=202 --notes=12

# Сравнение двух карт/сложностей/сидов
godot --headless --path . --script res://tools/compare_charts.gd -- \
  --track=res://assets/audio/fixtures/intelligence/drumless_melody.wav \
  --difficulty-a=low --difficulty-b=extra --seed-a=101 --seed-b=202

# Optional advanced backend + fallback audit
$env:BEAT_ADVANCED_ANALYZER="1"
godot --headless --path . --script res://tools/audit_advanced_backend.gd

# Аудиопроверка кликами F/J (экспорт WAV)
python tools/export_chart_clicks.py chart.json click_mix.wav
python tools/export_chart_clicks.py chart.json clicks_only.wav --clicks-only
```

В игре F3 включает developer diagnostics overlay: chart/hash/seed/focus/
timing/analyzer, распределение ролей и provenance следующих 6 групп.

## 13. Тестирование

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd        # 598 checks
godot --headless --path . --script res://tests/run_app_flow.gd     # 95 checks
godot --headless --path . --script res://tests/run_v2_tests.gd     # 119 checks
godot --headless --path . --script res://tools/audit_music_library.gd
```

Проверено:

- 598 старых проверок формата, судейства, механик, генератора, скорости/сложностей;
- 95 app-flow проверок HUB, кэшей, MP3/clock/pause/seed UI;
- 119 V2-проверок Event Graph, tempo modes, swing/triplet, variable tempo,
  ambient/onset, provenance, JSON roundtrip, seed determinism/diversity/parity,
  progressive anchor retention, ResultStore, Hub seed buttons, advanced fallback;
- 45 комбинаций `audit_music_library` (3 сложности × 3 скорости × 5 треков)
  на layout/roll/transfer ошибки;
- benchmark 156 карт v7 vs V2;
- advanced bridge на WAV и Voxel MP3, первый запуск + cache hit;
- click exporter: 14-note rubato chart -> 16 s stereo WAV без ошибок.

Не проводилось: слепые человеческие плейтесты, ручная визуальная проверка HUB
в оконном 1920×1080 после добавления SeedRow, реальное GPU-ускорение advanced
sidecar, нейросетевые stem/transcription модели.

## 14. Ограничения

1. Native classifier — акустическая эвристика, не источниковая сепарация:
   в плотном металле/оркестре возможны ошибки kick/bass/riff и неуверенный
   `VOCAL`; confidence отражает согласованность признаков, а не истину.
2. Локальная карта темпа дискретна (сегменты, а не непрерывная кривая);
   переменный темп синхронизируется на границах pass, поэтому скорость линии
   может немного отличаться между проходами.
3. Motif consistency ~0.65: повторы узнаваемы, но не идеально копируются,
   особенно при смене фактуры/инструментов.
4. Dynamic correlation на синтетике с постоянной плотностью может быть
   отрицательной/нулевой (например, Polyrhythm -0.48): это свойство фикстуры
   и метрики, а не обязательно ошибка карты.
5. Advanced neural stack (Beat This!/Demucs/Basic Pitch) не входит в комплект:
   реализован рабочий локальный SciPy sidecar и provider slot, но не заявлено
   человеческое/нейросетевое качество.
6. Нет экспортного профиля сборки; ручной плейтест и калибровка весов
   эргономики по реальным игрокам — следующий обязательный шаг.

## 15. Следующие направления

- Добавить независимый ground truth для синтетики (onset/beat/motif JSON) и
  небольшой набор размеченных human bEAT-карт; пересчитать precision/recall
  без self-referential событий.
- Подключить optional provider pack: Beat This! (beat/downbeat) + HTDemucs
  (stems) + Basic Pitch (notes) с проверкой лицензий весов и GPU/CPU fallback.
- Улучшить локальный tempo tracker до beat-level continuous path и проверить
  rubato/accelerando на более длинных реальных записях.
- Провести слепые плейтесты LOW/MID/HIGH/EXTRA × 3 seed, собрать hit deltas по
  типам макро-паттернов и откалибровать ergonomic weights.
- Расширить motif clustering на транспозицию/изменение длительностей и
  добавить multi-objective beam search по фразам с diversity buckets.
- Оптимизировать rare heavy `prepare` (локальный tempo search) и добавить
  фоновую отмену advanced-задачи.
