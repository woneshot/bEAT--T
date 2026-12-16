# bEAT-!T — Agent Handoff

> Единая точка входа для агента, который продолжает работу над проектом.
> Сначала прочитай этот файл целиком, затем последние 1–2 записи `docs/dev-log.md`.
>
> **Система логов — ровно два файла:**
> - `docs/codex-handoff.md` (этот файл) — живое состояние, инварианты, решения, следующий шаг;
> - `docs/dev-log.md` — полная хронология этапов, исследований и проверок.
>
> Новые лог-файлы не создавать. Полная история хранится только в `docs/dev-log.md`.

## 0. QUICK START

1. Проверь состояние: `git -c safe.directory="C:/Users/woneshot/Documents/BEat!t" status --short`.
2. Прочитай ниже `CURRENT STATE`, `ACTIVE WORK / NEXT ACTION` и `INVARIANTS`.
3. Нужный исторический контекст ищи через `rg '^## ' docs/dev-log.md`.
4. После изменений прогони:
   ```sh
   godot --headless --path . --import
   godot --headless --path . --script res://tests/run_tests.gd
   godot --headless --path . --script res://tests/run_app_flow.gd
   ```
5. Обнови оба файла по `LOGGING PROTOCOL` и закоммить их вместе со своим этапом.

## 1. CURRENT STATE

**Обновлено:** 2026-12-16. Идёт мастер-задача **Musical Intelligence & Adaptive Mapping Engine V2**; Phase 0 (baseline + корпус) завершён, Phase 1–10 в работе.

**Продукт:** Godot 4.7.2, Forward+, Jolt Physics, 2-key Active Scan (F — левая половина, J — правая), автогенерация карт из MP3/WAV/OGG.

- **Геймплей:** раскладко-независимый ввод F/J, 3-секундный отсчёт, пауза/продолжение/рестарт, механики Tap / Chord / Hold / Roll / Transfer / Independent Hold / Release, интро-пауза без сложных паттернов.
- **Анализ и генератор:** пятиполосный анализатор (`kick/bass/melody/snare/air`), BPM/phase/confidence, расчёт карты в фоновом `Thread` с кэшами анализов и карт, `music_rhythm_phrases_v7`, детерминированный seed.
- **Длительности удержаний:** обычный hold 25% прохода, independent 50%, возможны полноэкранные hold, редкие hold на 2–3 экрана; transfer обычно 25%+25%, иногда 50%+50% (весь проход). Многопроходный hold рисуется по сегментам с `HOLD xN`.
- **Окна оценки:** тап/голова `45/90/140 мс`; отпускание hold `110/190/280 мс`, передержка дольше окна даёт итог не выше Good. Цель отпускания золотая, с сужающимся кольцом и пульсом в окне.
- **Ролл:** механика удержания `F+J` (`hold_both`), визуально две параллельные hold-капсулы с аккордовой связкой и общим курсором; legacy-режим `alternate` сохранён.
- **Сцены/UI:** `scenes/ui/parallax_backdrop.tscn` — многослойный `Parallax2D`-фон; `scenes/ui/hub.tscn` + `hub_theme.tres` + `scripts/ui/hub.gd` — HUB `PLAY / LIBRARY / SETTINGS` на реальных `Control`, `Button`, `ItemList`, `ProgressBar`. Меню больше не рисуется через `_draw()`.
- **Что ещё рисуется в `_draw()`:** игровое поле, ноты, HUD, пауза, отсчёт и экран результата в `scripts/main.gd` — следующие кандидаты на перенос в сцены.
- **Библиотека:** 5 встроенных треков Kevin MacLeod (CC BY 4.0), локальный Snake Eyes (ignored, не коммитится), fallback Monkeys, опциональная загрузка пользовательских файлов.
- **Исследованный разрыв:** классика/джаз ломаются из-за смешения спектральных полос с музыкальными ролями и фиксированной 16-й сетки; детали и цифры — в `docs/dev-log.md`, запись «исследование: почему классика…».

## 2. ACTIVE WORK / NEXT ACTION

**Цель:** мастер-задача `docs/tasks/musical-intelligence-v2.md` — полноценная система музыкальной интерпретации и генерации карт V2 с сохранением 2-key Active Scan.

**Статус фаз:**
- `[x] Phase 0` — аудит, baseline v7 (`docs/benchmarks/baseline_v7.json`, 13 треков / 156 карт), синтетический корпус `assets/audio/fixtures/intelligence/`.
- `[~] Phase 1` — исследование open-source (2 субагента + web), выбор native/advanced архитектуры.
- `[ ] Phase 2–10` — Event Graph, Adaptive Tempo Map, Structure/Focus/Skeleton, Grammar/Motifs/Difficulty, Seed System, Advanced Analyzer, QA/DevTools, Refinement, Final Integration.

**Грязные файлы (не коммитить как чужие):** `project.godot` (локальная правка владельца), `AGENTS.md`, `.ai/`. Наши файлы этапа перечислены в `git status`; коммитить только явные пути.

**Точная следующая команда / действие:** продолжить Phase 1–2 — реализовать Musical Event Graph и обогатить Native Analyzer (HPSS-признаки, chroma/pitch, роли, timing confidence), затем перестроить timing/structure/skeleton и генератор.

> **Если работа прервана на середине — замени этот раздел на:**
> - `[x] Сделано и проверено:` …
> - `[~] В процессе (НЕ проверено):` …
> - `[ ] Осталось:` …
> - `Грязные файлы / не коммитить:` …
> - `Точная следующая команда / действие:` …

## 3. INVARIANTS

- **Управление:** только две игровые клавиши F/J; ввод не зависит от раскладки (действия + physical key + кириллический fallback). Мышь в геймплее не участвует.
- **Тайминг:** 3-секундный отсчёт; пауза замораживает часы; тап/голова 45/90/140 мс; отпускание hold 110/190/280 мс; ранний срыв дальше окна — Miss; передержка — не выше Good.
- **Механики:** Roll — одновременное удержание F+J; Transfer — отпустить исходную и удерживать целевую; Independent Hold разрешает тапы другой рукой; Chord — две ноты F+J.
- **Карты:** формат `2k_active_scan` v2, валидация `ChartLoader`; генерация детерминирована seed; `scan.passes` — явные границы проходов; переменный темп пока не поддерживается.
- **Архитектура:** правила/тайминг отделены от рендера; UI и фон — редактируемые сцены/узлы, не процедульные `_draw()`-меню/фон; игровое поле и HUD пока остаются в `main.gd`.
- **Git/workspace:** `git -c safe.directory="C:/Users/woneshot/Documents/BEat!t"`; локальную правку `project.godot` не коммитить и не откатывать; посторонние `AGENTS.md`/`.ai` не включать в коммиты.
- **Логи:** только эти два файла; факты, цифры, пути и проверки; без пересказа чата.

## 4. ARCHITECTURE MAP

| Область | Ключевые файлы |
|---|---|
| Точка входа/оркестрация | `scenes/main/main.tscn`, `scripts/main.gd` (состояние, ввод, расчёт, игровой рендер, HUD/оверлеи) |
| HUB | `scenes/ui/hub.tscn`, `scenes/ui/hub_theme.tres`, `scripts/ui/hub.gd` |
| Фон | `scenes/ui/parallax_backdrop.tscn`, `scripts/ui/parallax_backdrop.gd`, `scenes/ui/components/*` |
| Настройки/тюнинг | `scripts/gameplay/game_settings.gd` (сложности, скорости, `PATTERN_OPTIONS`, окна, размеры hold, параллакс, пути) |
| Правила/сессия | `scripts/gameplay/game_rules.gd`, `game_session.gd` (оценки, hold, roll, transfer, release) |
| Таймлайн/формат | `scripts/gameplay/scan_timeline.gd`, `chart_loader.gd` (проходы, валидация v2) |
| Генератор | `scripts/gameplay/beatmap_generator.gd` (`music_rhythm_phrases_v7`) |
| Аудио | `scripts/audio/audio_analyzer.gd`, `track_pipeline.gd`, `track_library.gd` |
| Библиотека | `assets/audio/library/catalog.json`, `CREDITS.md` (5 CC BY 4.0 треков) |
| Проверки | `tests/run_tests.gd`, `tests/run_app_flow.gd`, `tools/audit_music_library.gd` |

## 5. DECISIONS

- **D-001 — Две клавиши F/J навсегда.** Никаких дополнительных игровых клавиш; раскладка не должна влиять на ввод. Причина: выбранная механика 2-key Active Scan.
- **D-002 — Детерминированная валидируемая генерация.** Один seed + анализ + опции дают одинаковую карту; формат v2 проверяется загрузчиком. Переменный темп пока вне рамок.
- **D-003 — Ролл = удержание аккорда.** Механика `hold_both`; визуал — две параллельные hold-капсулы, аккордовая линия на голове и общий курсор. Лестница/россыпь шариков отвергнуты; `alternate` оставлен только как обратимый legacy-переключатель.
- **D-004 — Отпускание hold добрее к Perfect.** Отдельные окна 110/190/280 мс; позднее удержание ограничивает итог Good; золотая цель и сужающееся кольцо показывают момент отпускания.
- **D-005 — Длины hold/transfer по долям прохода.** По умолчанию 25% (independent 50%); допускаются полные hold и редкие 2–3-экранные, transfer 25%+25% или 50%+50%. Выбор длинный/короткий детерминирован (не от seed), `hold_busy_until` исключает пересечение hold.
- **D-006 — UI и фон только сценами.** Процедурные меню/фон удалены; HUB и `Parallax2D`-фон редактируются в Godot. Игровое поле/HUD/оверлеи ещё предстоит перенести из `main.gd`.
- **D-007 — Производительность важна.** Меню не перерисовывается каждый кадр ради параллакса; кэши сессии/анализов/карт; `PARALLAX_MENU_FPS = 20`.
- **D-008 — Проблема классики/джаза признана архитектурной.** Пяти полос и фиксированной 16-й сетки недостаточно: `Hall of the Mountain King` — confidence 0.154, 44.9% атак в 25 мс, 31/311 нот без атаки в 90 мс, 242/566 событий ошибочно `kick`. Нужны роли инструментов, timing confidence/onset-anchored, section mapping plan и объяснимые ноты. Решение о native/deep-варианте ещё не принято.

## 6. VERIFICATION BASELINE

Последний полный прогон (после этапа 23 / HUB):

```sh
godot --headless --path . --import
# OK, без ошибок
godot --headless --path . --script res://tests/run_tests.gd
# ALL TESTS PASSED (598 checks)
godot --headless --path . --script res://tests/run_app_flow.gd
# APP FLOW PASSED (95 checks)
godot --headless --path . --script res://tools/audit_music_library.gd
# 45/45 комбинаций без ошибок (последний прогон на этапе 22, генератор с тех пор не менялся)
```

Визуально проверены 1920×1080: HUB `PLAY / LIBRARY / SETTINGS`, оверлей расчёта, `LEVEL READY`, длинный 3-экранный hold (`HOLD x3/x2`), цель отпускания.

Ограничения: экспортного профиля нет; переменный темп не поддержан; классика/джаз требуют нового маппинга.

## 7. RECENT HANDOFFS

> Держать здесь не больше 4 последних записей; подробности и старые этапы — в `docs/dev-log.md`.

### 2026-12-16 — Phase 0 V2: baseline и музыкальный корпус
- **Сделано:** `docs/tasks/musical-intelligence-v2.md`, `tools/benchmark_musical_engine.gd`, `tools/generate_musical_corpus.py`, 7 синтетических WAV в `assets/audio/fixtures/intelligence/`, `docs/benchmarks/baseline_v7.json` (13 треков × 12 карт = 156).
- **Baseline v7:** ghost 9.2%, onset<50ms 87.1%; Hall of the Mountain King ghost 10.4% / onset<50ms 77.0%; Ambient Pad ghost 59.3% / onset<50ms 18.6%; `pattern_diff` между сидами 0.000 (сиды меняют почти только зеркало F/J).
- **Следующий шаг:** Phase 1–2 (Event Graph, роли, timing confidence).

### 2026-12-16 — инфраструктура: двухфайловая система логов
- **Сделано:** `codex-handoff.md` превращён в короткую живую сводку (состояние, активная работа, инварианты, архитектура, решения, baseline, протокол); `dev-log.md` остаётся полной хронологией. Старые дублирующие handoff-записи убраны из handoff и доступны в `dev-log.md`.
- **Проверка:** docs-only; проверено наличие обязательных секций и ссылок.
- **Следующий шаг:** ждём идеи владельца по genre-aware маппингу.

### 2026-12-16 — исследование: маппинг классики и неоднородных жанров (`d3be157`)
- **Диагноз:** `Hall of the Mountain King` — confidence 0.154, 44.9% атак в 25 мс, 31/311 нот без атаки в 90 мс, 242/566 событий ошибочно `kick`; `Hard Boiled` — confidence 0.392, 306 `kick`/167 `hat`/10 `melody`, свинг не поддержан.
- **Изучено:** madmom, Essentia (AGPLv3), Basic Pitch, Demucs, librosa/BeatMapSynthesizer, Beat Saber BSMG mapping guide.
- **Предложение:** Musical Event Graph, timing confidence/onset-anchored, section mapping plan, грамматика F/J, слои от одного скелета, QA-метрики. Код не менялся.

### 2026-12-16 — этап 23: HUB-сцена (`33bdf2e`)
- **Сделано:** `scenes/ui/hub.tscn`, `hub_theme.tres`, `scripts/ui/hub.gd`; вкладки `PLAY / LIBRARY / SETTINGS`, `ItemList`, `ProgressBar`, `CalcOverlay`; `main.tscn` инстанцирует HUB; `_draw_menu` и menu-hit-rect удалены.
- **Проверка:** `run_tests` 598, `run_app_flow` 95; визуально проверены все вкладки, calc overlay и ready.

## 8. LOGGING PROTOCOL

**Во время сложной работы:**
- сразу обновляй `ACTIVE WORK / NEXT ACTION`: что сделано, что в процессе (непроверено), что осталось, какие файлы грязные, какая следующая команда;
- не оставляй «недоописанное» состояние: если сессия оборвётся, следующий агент должен продолжить с точной команды.

**Когда этап завершён:**
1. Добавь новую запись в начало `docs/dev-log.md` по шаблону из его шапки.
2. Обнови в этом файле: `CURRENT STATE`, `ACTIVE WORK / NEXT ACTION`, `VERIFICATION BASELINE`, при необходимости `DECISIONS` и `ARCHITECTURE MAP`.
3. Добавь краткую запись в `RECENT HANDOFFS` и удали самую старую, если записей стало больше 4 (подробности уже в `dev-log.md`).
4. Закоммить оба файла вместе с кодом этапа и запушь.

**Для исследования:**
- в `dev-log.md`: вопрос, цифры/замеры, источники, выводы, отвергнутые варианты, следующий шаг;
- в `codex-handoff.md`: только итог и влияние на следующее решение.

**Бюджет:** `codex-handoff.md` — до ~220 строк; `dev-log.md` — без ограничения, но каждая запись должна быть фактологической и самодостаточной. Больше двух лог-файлов не создавать.
