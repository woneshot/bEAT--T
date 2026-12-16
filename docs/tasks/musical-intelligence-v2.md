# bEAT-!T — Musical Intelligence & Adaptive Mapping Engine V2

Рабочая спецификация мастер-задачи. Это не лог: живые логи только в `docs/codex-handoff.md` и `docs/dev-log.md`.

## Инварианты

- [x] Две игровые клавиши F/J, ввод без привязки к раскладке.
- [x] Active Scan, 3-секундный отсчёт, пауза/рестарт, существующие окна оценки и 2K-механики не ломаются.
- [x] Формат `2k_active_scan` v2 остаётся совместимым; изменения только обратно-совместимые или с миграцией.
- [x] Локальная правка `project.godot` не коммитится и не откатывается.
- [x] Все результаты детерминированы; аудиоанализ переиспользуется между сложностями и сидами.

## Целевой pipeline

`Audio → Native/Advanced Analysis → Musical Event Graph → Adaptive Tempo Map → Structure & Motifs → Section Mapping Plan → Adaptive Focus → Unified Skeleton → Difficulty Mapping → Seeded Interpretation → Two-Key Grammar → Pattern Generation → Ergonomics → Musical QA → Cache/Versioning → Gameplay`.

## Phase 0 — Audit & Baseline

- [x] Прочитать AGENTS.md, Project Intelligence, handoff/dev-log, фактический код.
- [x] Зафиксировать воспроизводимый baseline генератора v7 (JSON + команды).
- [x] Определить метрики и проблемные места на 5 библиотечных треках, Snake Eyes и синтетике.
- [x] Создать тестовый музыкальный корпус (стабильный BPM, rubato, accelerando, swing/triplets, drumless, ambient, polyrhythm).

## Phase 1 — Research & Experiments

- [x] MIR: beat/downbeat/local tempo/rubato, HPSS, chroma, onset, role classification.
- [x] Source separation / transcription / melody: Demucs, Open-Unmix, Basic Pitch, MELODIA, современные альтернативы.
- [x] Генераторы карт: StepChart, Music2Chart, NoteSight, Dance Dance Convolution, TaikoNation, Beat Saber auto-mappers, StepMania/osu/Clone Hero/YARG.
- [x] Сравнить Native (Godot) и Advanced (offline sidecar) по качеству, скорости, размеру, лицензиям.
- [x] Зафиксировать выбранное направление и отклонённые альтернативы.

## Phase 2 — Musical Representation

- [x] `Musical Event Graph`: роли `KICK/SNARE/HI_HAT/CYMBAL/DRUM/PERCUSSION_ACCENT/BASS/MELODY/LEAD/VOCAL/HARMONY/PAD/RIFF/ENSEMBLE_ACCENT/MUSICAL_PULSE/DYNAMIC_TRANSITION/UNKNOWN`.
- [x] Для событий: id, time, duration, onset, spectral/timbral features, pitch/pitch class/register, source, role, salience, confidence, section, phrase, motif, metric position, links, repeatability, mapping reason.
- [x] HPSS, multi-resolution onsets, chroma/HPCP, spectral centroid/bandwidth/contrast, pitch tracking, adaptive thresholds.
- [x] Native analyzer остаётся быстрым и не требует Python/GPU.
- [x] Advanced analyzer опционален, совместим по schema, имеет fallback, кэш и версионирование.

## Phase 3 — Timing Intelligence

- [x] Локальная карта темпа (не один глобальный BPM): участки, confidence.
- [x] Высокая уверенность → локальная метрическая сетка.
- [x] Средняя → мягкое квантование без ухудшения совпадения с музыкой.
- [x] Низкая → onset-anchored mapping.
- [x] Swing/triplets/12-я сетка; обнаружение свинга.
- [x] Интеграция с `scan.passes`/`ScanTimeline` без визуальных скачков и рассинхрона.

## Phase 4 — Musical Interpretation

- [x] Сегментация: INTRO/VERSE/A/B/CHORUS/BREAKDOWN/DROP/BRIDGE/SOLO/OUTRO/TRANSITION (без навязывания поп-структуры).
- [x] Self-similarity/novelty/recurrence/chroma/rhythm fingerprints/change-point detection.
- [x] Adaptive focus: DRUMS/BASS/MELODY/LEAD/VOCALS/HARMONY/RIFF/ENSEMBLE/PULSE/AMBIENT/HYBRID.
- [x] Гистерезис, минимальная длительность фокуса, штраф за переключения, контекст фраз.
- [x] Section Mapping Plan для каждой секции.
- [x] Unified Musical Skeleton (общий для сложностей и сидов).

## Phase 5 — Gameplay Mapping

- [x] Two-key grammar: мелодия по регистру/контуру, барабаны по тембру, бас/гармония, holds/chords/rolls/transfers.
- [x] Motif recognition & pattern memory: похожие мотивы → узнаваемые паттерны; вариации по музыке.
- [x] Progressive difficulty LOW/MID/HIGH/EXTRA из общего скелета.
- [x] Ergonomic optimization и ограничения playability.
- [x] Candidate generation (beam/local/weighted) с музыкальными критериями.

## Phase 6 — Seed System

- [x] Три пользовательских сида SEED 01/02/03, внутренне поддержать произвольное число.
- [x] Общий анализ/скелет; сиды выбирают между валидными интерпретациями.
- [x] Meaningful Seed Diversity: не только зеркало F↔J.
- [x] Seed Difficulty Parity и сохранение качества на всех сидах.
- [x] Консистентность мотивов внутри сида и между сложностями.
- [x] Детерминированность по track fingerprint + seed + difficulty + focus + версии анализа/генератора/грамматики/формата.
- [x] Раздельные кэши: audio, event graph, skeleton, chart; инвалидация по версиям.
- [x] Стабильный chart_id / chart_hash.
- [x] Раздельные результаты игрока по сидам, Full Combo, лучший результат.
- [x] UI выбора сидов в HUB и отображение прогресса.

## Phase 7 — Advanced Audio Analysis

- [x] Исследовать и выбрать реально интегрируемый offline-стек (source separation, melody extraction, transcription, beat/downbeat).
- [x] Совместимая схема с Native; fallback на Native.
- [x] CPU fallback, GPU при наличии, кэширование, отмена, диагностика ошибок, лицензии.

## Phase 8 — QA & Developer Tools

- [x] Метрики: Musical Alignment, Onset Alignment, Focus Consistency, Ghost Note Ratio, Motif Consistency, Phrase Integrity, Dynamic Correlation, Difficulty Progression, Ergonomics, Timing Integrity, Seed Diversity/Parity/Musical Quality, Determinism, Drumless Performance, Performance.
- [x] Benchmark v7 vs V2 на одинаковых условиях.
- [x] Синтетические тесты с известной структурой.
- [x] Debug: события/роли/уверенность/темп/секции/фокус/происхождение нот/сравнение карт.
- [x] Аудиопроверка: F/J клики, прослушивание/экспорт.
- [x] Регрессионные тесты; отдельный анализ худших случаев.

## Phase 9 — Refinement

- [x] Несколько циклов улучшения по метрикам и плейтестам.
- [x] Исправление регрессий, оптимизация анализа/генерации/памяти.
- [x] Проверка субъективной музыкальности и предсказуемости.

## Phase 10 — Final Integration

- [x] Интеграция с HUB, кэшем, результатами, сидами.
- [x] Совместимость существующих тестов/аудита/формата.
- [x] Финальный отчёт с ограничениями и следующими шагами.

## Definition of Done (кратко)

Работающая интеграция: глубокий анализ, Event Graph, адаптивный темп/onset-anchored, структура/фокус/скелет, мотивы, 3 сида, прогрессивные сложности, кэши/идентификаторы/результаты, QA/бенчмарк, диагностика и аудиопроверка. При объективных ограничениях — честно задокументировать их, не прятать за заглушками.


## Фактические ограничения реализации (2026-12-16)

- Native-анализатор является быстрым акустическим классификатором, а не source
  separation: роли инструментов вероятностные, `VOCAL` намеренно неуверенный.
- Advanced Analyzer реализован как локальный optional Python/NumPy/SciPy
  sidecar с общей схемой, версионированным кэшем и fallback; тяжёлые neural
  модели (Beat This!, HTDemucs, Basic Pitch, MELODIA) исследованы и оставлены
  provider slot, но не бандлятся в обязательный runtime.
- Локальная карта темпа сегментная; переменный темп синхронизируется через
  contiguous `scan.passes`, поэтому визуальная скорость линии может немного
  меняться между проходами.
- Слепые человеческие плейтесты и ручная визуальная проверка нового SeedRow в
  оконном 1920×1080 ещё не проводились. Ghost/onset метрики benchmark
  self-referential и не выдаются за доказательство человеческого качества.
- Подробности, цифры и следующие направления:
  `docs/architecture/musical-intelligence-v2.md`.
