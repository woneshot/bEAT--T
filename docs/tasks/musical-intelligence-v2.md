# bEAT-!T — Musical Intelligence & Adaptive Mapping Engine V2

Рабочая спецификация мастер-задачи. Это не лог: живые логи только в `docs/codex-handoff.md` и `docs/dev-log.md`.

## Инварианты

- [ ] Две игровые клавиши F/J, ввод без привязки к раскладке.
- [ ] Active Scan, 3-секундный отсчёт, пауза/рестарт, существующие окна оценки и 2K-механики не ломаются.
- [ ] Формат `2k_active_scan` v2 остаётся совместимым; изменения только обратно-совместимые или с миграцией.
- [ ] Локальная правка `project.godot` не коммитится и не откатывается.
- [ ] Все результаты детерминированы; аудиоанализ переиспользуется между сложностями и сидами.

## Целевой pipeline

`Audio → Native/Advanced Analysis → Musical Event Graph → Adaptive Tempo Map → Structure & Motifs → Section Mapping Plan → Adaptive Focus → Unified Skeleton → Difficulty Mapping → Seeded Interpretation → Two-Key Grammar → Pattern Generation → Ergonomics → Musical QA → Cache/Versioning → Gameplay`.

## Phase 0 — Audit & Baseline

- [ ] Прочитать AGENTS.md, Project Intelligence, handoff/dev-log, фактический код.
- [ ] Зафиксировать воспроизводимый baseline генератора v7 (JSON + команды).
- [ ] Определить метрики и проблемные места на 5 библиотечных треках, Snake Eyes и синтетике.
- [ ] Создать тестовый музыкальный корпус (стабильный BPM, rubato, accelerando, swing/triplets, drumless, ambient, polyrhythm).

## Phase 1 — Research & Experiments

- [ ] MIR: beat/downbeat/local tempo/rubato, HPSS, chroma, onset, role classification.
- [ ] Source separation / transcription / melody: Demucs, Open-Unmix, Basic Pitch, MELODIA, современные альтернативы.
- [ ] Генераторы карт: StepChart, Music2Chart, NoteSight, Dance Dance Convolution, TaikoNation, Beat Saber auto-mappers, StepMania/osu/Clone Hero/YARG.
- [ ] Сравнить Native (Godot) и Advanced (offline sidecar) по качеству, скорости, размеру, лицензиям.
- [ ] Зафиксировать выбранное направление и отклонённые альтернативы.

## Phase 2 — Musical Representation

- [ ] `Musical Event Graph`: роли `KICK/SNARE/HI_HAT/CYMBAL/DRUM/PERCUSSION_ACCENT/BASS/MELODY/LEAD/VOCAL/HARMONY/PAD/RIFF/ENSEMBLE_ACCENT/MUSICAL_PULSE/DYNAMIC_TRANSITION/UNKNOWN`.
- [ ] Для событий: id, time, duration, onset, spectral/timbral features, pitch/pitch class/register, source, role, salience, confidence, section, phrase, motif, metric position, links, repeatability, mapping reason.
- [ ] HPSS, multi-resolution onsets, chroma/HPCP, spectral centroid/bandwidth/contrast, pitch tracking, adaptive thresholds.
- [ ] Native analyzer остаётся быстрым и не требует Python/GPU.
- [ ] Advanced analyzer опционален, совместим по schema, имеет fallback, кэш и версионирование.

## Phase 3 — Timing Intelligence

- [ ] Локальная карта темпа (не один глобальный BPM): участки, confidence.
- [ ] Высокая уверенность → локальная метрическая сетка.
- [ ] Средняя → мягкое квантование без ухудшения совпадения с музыкой.
- [ ] Низкая → onset-anchored mapping.
- [ ] Swing/triplets/12-я сетка; обнаружение свинга.
- [ ] Интеграция с `scan.passes`/`ScanTimeline` без визуальных скачков и рассинхрона.

## Phase 4 — Musical Interpretation

- [ ] Сегментация: INTRO/VERSE/A/B/CHORUS/BREAKDOWN/DROP/BRIDGE/SOLO/OUTRO/TRANSITION (без навязывания поп-структуры).
- [ ] Self-similarity/novelty/recurrence/chroma/rhythm fingerprints/change-point detection.
- [ ] Adaptive focus: DRUMS/BASS/MELODY/LEAD/VOCALS/HARMONY/RIFF/ENSEMBLE/PULSE/AMBIENT/HYBRID.
- [ ] Гистерезис, минимальная длительность фокуса, штраф за переключения, контекст фраз.
- [ ] Section Mapping Plan для каждой секции.
- [ ] Unified Musical Skeleton (общий для сложностей и сидов).

## Phase 5 — Gameplay Mapping

- [ ] Two-key grammar: мелодия по регистру/контуру, барабаны по тембру, бас/гармония, holds/chords/rolls/transfers.
- [ ] Motif recognition & pattern memory: похожие мотивы → узнаваемые паттерны; вариации по музыке.
- [ ] Progressive difficulty LOW/MID/HIGH/EXTRA из общего скелета.
- [ ] Ergonomic optimization и ограничения playability.
- [ ] Candidate generation (beam/local/weighted) с музыкальными критериями.

## Phase 6 — Seed System

- [ ] Три пользовательских сида SEED 01/02/03, внутренне поддержать произвольное число.
- [ ] Общий анализ/скелет; сиды выбирают между валидными интерпретациями.
- [ ] Meaningful Seed Diversity: не только зеркало F↔J.
- [ ] Seed Difficulty Parity и сохранение качества на всех сидах.
- [ ] Консистентность мотивов внутри сида и между сложностями.
- [ ] Детерминированность по track fingerprint + seed + difficulty + focus + версии анализа/генератора/грамматики/формата.
- [ ] Раздельные кэши: audio, event graph, skeleton, chart; инвалидация по версиям.
- [ ] Стабильный chart_id / chart_hash.
- [ ] Раздельные результаты игрока по сидам, Full Combo, лучший результат.
- [ ] UI выбора сидов в HUB и отображение прогресса.

## Phase 7 — Advanced Audio Analysis

- [ ] Исследовать и выбрать реально интегрируемый offline-стек (source separation, melody extraction, transcription, beat/downbeat).
- [ ] Совместимая схема с Native; fallback на Native.
- [ ] CPU fallback, GPU при наличии, кэширование, отмена, диагностика ошибок, лицензии.

## Phase 8 — QA & Developer Tools

- [ ] Метрики: Musical Alignment, Onset Alignment, Focus Consistency, Ghost Note Ratio, Motif Consistency, Phrase Integrity, Dynamic Correlation, Difficulty Progression, Ergonomics, Timing Integrity, Seed Diversity/Parity/Musical Quality, Determinism, Drumless Performance, Performance.
- [ ] Benchmark v7 vs V2 на одинаковых условиях.
- [ ] Синтетические тесты с известной структурой.
- [ ] Debug: события/роли/уверенность/темп/секции/фокус/происхождение нот/сравнение карт.
- [ ] Аудиопроверка: F/J клики, прослушивание/экспорт.
- [ ] Регрессионные тесты; отдельный анализ худших случаев.

## Phase 9 — Refinement

- [ ] Несколько циклов улучшения по метрикам и плейтестам.
- [ ] Исправление регрессий, оптимизация анализа/генерации/памяти.
- [ ] Проверка субъективной музыкальности и предсказуемости.

## Phase 10 — Final Integration

- [ ] Интеграция с HUB, кэшем, результатами, сидами.
- [ ] Совместимость существующих тестов/аудита/формата.
- [ ] Финальный отчёт с ограничениями и следующими шагами.

## Definition of Done (кратко)

Работающая интеграция: глубокий анализ, Event Graph, адаптивный темп/onset-anchored, структура/фокус/скелет, мотивы, 3 сида, прогрессивные сложности, кэши/идентификаторы/результаты, QA/бенчмарк, диагностика и аудиопроверка. При объективных ограничениях — честно задокументировать их, не прятать за заглушками.
