# Repository Guidelines

## Главный концепт и обязательный порядок разработки движка

**[Game Concept Document v0.1](docs/game-concept.md) — главный актуальный концепт bEAT-!T.** Перед планированием и изменениями прочитай его, включая раздел 27 о работе с Codex. При расхождениях со старыми концептами и историческими записями руководствуйся этим документом и последующими решениями владельца. Различай утверждённые решения, открытые вопросы и текущее состояние прототипа. Основной ритм-геймплей меняй только по согласованию.

**При разработке движка генерации битмапов строго следуй [обязательному промпту Musical Performance Engine](docs/mapping-engine.md).** Прочитай его целиком до работы над аудиоанализом для маппинга, таймингом, генерацией, распределением рук, сложностью и проверкой карт. Генерация локальная, без нейросетей. Начни с этапа 0 по разделу 38, сохрани исходные замеры до изменения генератора. При продолжении сверяйся с последним принятым этапом. После каждого крупного этапа представь результаты и дождись подтверждения владельца. Экспериментальные методы и пороги проверяй согласно промпту.

- **Cytus II — эталон качества битмапов для владельца.** Передавай музыкальность, развитие фраз, акценты и читаемость в собственной реализации двухкнопочного Active Scan на F/J. Не копируй чужие карты.
- **Большинство внешних треков ожидается в MP3 и OGG.** Обязательно проверяй оба формата, сохраняя WAV. Различай задержку в начале MP3, намеренную тишину, ошибку фазы и накопительный дрейф из-за неточного автоопределения BPM. Сверяй анализ с воспроизведением и исключай двойную компенсацию.

`bEAT-!T` is an early-stage PC rhythm game built with Godot 4.7, Forward+ rendering, and Jolt Physics. The current vertical slice implements keyboard-only 2-key Active Scan (F — left half, J — right half) with Tap, Chord, and Hold notes and automatically generates playable 2-key charts from WAV, MP3, and OGG tracks.

## Project Structure & Module Organization

- `project.godot` — main scene, display, rendering, and physics settings.
- `scenes/main/`, `scripts/` — main scene, visual harness, and gameplay logic.
- `assets/charts/`, `assets/audio/` — regression chart/fixtures, a licensed real MP3 fallback, and ignored local tracks such as Snake Eyes.
- `scripts/audio/` — automatic WAV/MP3/OGG decoding, analysis, and the audio-to-chart pipeline.
- `scripts/gameplay/beatmap_generator.gd` — deterministic event-to-4K generation with high-band accents, chords, and sustained-audio holds.
- `docs/dev-log.md` — dated record of completed work, verification, and open issues.
- `docs/codex-handoff.md` — compact model-facing log for continuing the project in Codex Desktop.
- `concepts/ai-arts-prework-concepts/` — historical artwork and `.import` metadata.
- `icon.svg` — application icon.
- `.godot/` — generated cache; never edit or commit it.

Keep gameplay rules and timing logic separate from rendering. Local licensed music belongs in the ignored `assets/audio/local/` directory.

## Art Direction & Concept References

The owner accepted **BeatDesk v6 / Metalchrome** as the evolving visual baseline on 2026-12-19. Before UI, art or concept work, including when resuming an older thread, read [the current direction](docs/metalchrome/README.md) and view [the desktop at native scale](docs/metalchrome/desktop-v6.png). See [the UI guide](docs/metalchrome/ui.md) for examples and interaction checks. [The short brief](docs/metalchrome/chat.md) is portable across chats.

Aim for a personal early-2000s PC with period music-video futurism. Keep compact system windows, dimensional icons, silver hardware and legible timing. Reserve subtle pixel texture for device displays. Older gyaru references are historical. Screenshots show a separate web prototype. The visual decision leaves layout, story, mode rules and any Godot migration open. Preserve `.import` sidecars with imported sources.

## Development Commands

Use Godot 4.7.x (`godot` below stands for the executable path):

```sh
godot --editor --path .
godot --headless --path . --import
godot --path .
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --path . --script res://tests/run_app_flow.gd
```

- `--editor`: edit scenes and project settings.
- `--headless --import`: refresh imported assets after changing source images.
- `--path .`: run the current prototype main scene.
- `--script`: runs the dependency-free headless test suite.

No build or export profile is configured yet.

## Coding Style & Naming Conventions

Use UTF-8 and LF endings as set in `.editorconfig` and `.gitattributes`. In GDScript, indent with tabs; use `snake_case` for files, variables, and functions, `PascalCase` for classes and nodes, and `SCREAMING_SNAKE_CASE` for constants. Name signals in the past tense, such as `beat_hit`. Keep gameplay scripts small and attach them to focused scenes.

## Testing Guidelines

The dependency-free runners live in `tests/run_tests.gd` (core, holds, global approach timing, audio analysis, generator constraints) and `tests/run_app_flow.gd` (default track startup, MP3 playback clock, pause/resume, load-and-autostart, menu transition). Run both before commits to the active game path. Manually verify finger comfort, hold feel, real audio output, audio sync, pause/restart, and layout after gameplay changes.

## Result Logging

Whenever a feature, fix, research pass, or playtest produces a concrete result, append a dated entry to `docs/dev-log.md` before ending the turn. Record completed work, verification evidence, unresolved problems, and the next step. Commit the log update with the related result. Maintaining this log may be delegated without extra approval to a low-cost subagent such as DeepSeek low when available.

## Codex Desktop Handoff Log

`docs/codex-handoff.md` is a compact log for the GPT model that continues work on this project in Codex Desktop. Update it whenever a significant stage, mechanic, or other substantial piece of work is finished, and whenever the owner explicitly approves a result or direction (for example, confirms a mechanic is good). Do not add an entry for small routine fixes.

The logging subagent maintains this file alongside `docs/dev-log.md`; low-cost subagents such as DeepSeek low may write it without extra approval. Keep each entry short and structured so the model can absorb it fast, newest first:

- date and stage or mechanic;
- what the owner approved;
- current state: what works, key files, parameters, decisions, and constraints;
- verification evidence;
- open issues and the next step.

The full human-readable history stays in `docs/dev-log.md`; the handoff log carries only what the next model needs to continue safely. Read the newest entry before planning changes, and commit both logs with the related result.

## Intermediate Progress Updates

The user wants to understand the work while it is happening, not only receive a final report. Send a concise commentary update in plain Russian before each major stage and after each meaningful verification. Explain what is being changed, why it matters to gameplay, what was verified, and any discrepancy or uncertainty that could let the user correct the direction. Avoid updates that only list tool calls or file names.

## Staged Delivery

For large reworks, deliver in short vertical stages rather than changing the whole game in one uninterrupted pass. Define the stage boundary in plain Russian, implement only that stage, verify it, update the log, and stop for owner review before starting the next stage. Keep unfinished later-stage modules out of the active game path and out of that stage's commit.

## Commit & Pull Request Guidelines

Use short imperative commit subjects such as `Add title screen scene`. Pull requests should summarize the change, list manual test results, and include screenshots or a short clip for visual, UI, or timing changes. Link related issues.

<!-- t3:project-intelligence:agents:begin -->
## Project Intelligence

Before making changes, read `.ai/START_HERE.md`, `.ai/PROJECT_STATE.md`, `.ai/ARCHITECTURE.md`, and `.ai/HANDOFF.md`.
Check `.ai/ACTIVE_WORK.json` for in-flight work and `.ai/BLOCKERS.json` for active blockers. Record durable architectural decisions in `.ai/DECISIONS.jsonl` instead of keeping them only in chat.
<!-- t3:project-intelligence:agents:end -->

<!-- t3:project-memory:begin -->
## Project memory
- Last updated: 2026-12-24

### What this project is
- bEAT-!T is a Godot 4.7.2 rhythm game (Forward+, Jolt Physics). The main entry is the X-Pression desktop in `scenes/system/computer.tscn`; it hosts a local artist-order vertical slice around keyboard-only 2-key Active Scan (F left, J right).
- Audio analysis and chart generation are local and deterministic for WAV/MP3/OGG. `docs/game-concept.md` sets the long-term direction; player-owned projects, DEMO creation, publishing, releases, career time and audience reaction are not implemented.

### Architecture and entry points
- Shell: `scripts/system/computer.gd` handles splash, first-run setup, brightness/volume and desktop startup. `desktop.gd` wires apps; `window_manager.gd` owns single-instance windows, focus and geometry normalization; `app_window.gd` owns window chrome; `shortcuts.gd`, `taskbar.gd` and `system_icons.gd` own desktop controls.
- Saved state lives in `scripts/system/profile.gd` at `user://x_pression.cfg`: nickname, brightness, volume, shortcut cells, `mail/read`, `library/projects`, `mail/delivered` and `library/slot_tracks`. Later fields are optional for backward compatibility.
- `scripts/audio/track_library.gd` supplies the active game only with root MP3/WAV/OGG files from ignored `assets/audio/local/` (`snake_eyes.mp3` first, then deterministic filename order). There is no runtime fallback to `assets/audio/library/` or `assets/audio/real_test/`. Tests may point `TrackLibrary.local_dir` at committed fixtures.
- `scripts/apps/artist_orders.gd` and `artist_project.gd` own local orders, downloads, delivery and mail state. Stable slot IDs `loopster` and `voxel_revolution` bind once through `Profile.slot_tracks` to local track IDs, yielding 0/1/2 orders for 0/1/2+ files; a missing bound file hides only that slot and never rebinds to another track.
- Apps: `mail.gd` renders local webmail and attachments; `browser.gd` hosts mail/replies; `explorer.gd` lists downloaded projects; `studio.gd` opens a project in the DAW and handles play/delivery; `studio_player.gd` embeds gameplay. Both `studio_player.gd` and `scripts/main.gd` use shared `scripts/gameplay/performance.gd`.
- Shared gameplay: `chart_controller.gd` runs analysis/generation in a worker, caches charts and owns `ScreenState`; `performance.gd` owns countdown, clock, F/J input, pause, practice, scoring and results; `game_session.gd`/`game_rules.gd` own session rules; `result_store.gd` writes `user://beat_results_v2.json`.
- During a DAW game session, the window auto-maximizes, `Toolbar`/`Divider`/`Library`/`Rank` hide and `Field` uses the full area; exit restores the prior size and panels only when maximization was automatic. Visual scan code is in `scenes/ui/active_scan.tscn`, `scripts/ui/scan/` and `scripts/ui/stage_skin.gd`; `scenes/main/main.tscn` (F6) remains the standalone hub/test entry.

### Commands and verification
- Refresh imports: `godot --headless --path . --import`.
- Core and X-Pression checks:
  ```sh
  godot --headless --path . --script res://tests/run_tests.gd
  godot --headless --path . --script res://tests/run_app_flow.gd
  godot --headless --path . --script res://tests/run_v2_tests.gd
  godot --headless --path . --script res://tests/run_desktop.gd
  godot --headless --path . --script res://tests/run_order.gd
  godot --headless --path . --script res://tests/run_story.gd
  ```
- Full-chart order smoke test: `godot --headless --path . --script res://tests/run_order.gd -- --full`.
- Latest verification after merging `origin/main` (2026-12-24): `run_tests` 683, `run_desktop` 76, `run_order` 44, `run_story` 59, `run_app_flow` 148, `run_v2_tests` 127 — 1137 checks, 0 failures. `run_order` reports the 976.0x569.3 field at 1280x720; the earlier Forward+ capture verified the non-overlapping HUD.

### Conventions and invariants
- Before gameplay, mapping or generator work, read `docs/game-concept.md` and `docs/mapping-engine.md`. Generator stages 0-10 are complete (grammar 22; Low/High/Extra; Mid/Fast/Extra), currently paused; further generator work requires owner request and preserved baseline measurements.
- Keep gameplay rules and timing separate from rendering. OS/app work must reuse `chart_controller.gd` and `performance.gd`; resizing scales only the Active Scan presentation.
- Keep X-Pression state separate: `ArtistOrders` owns mail/replies, `library/projects` owns downloads, `mail/delivered` is one-time delivery, `ResultStore` holds scores, and `library/slot_tracks` holds slot-to-track bindings. Do not duplicate state in scenes or fold delivery into score records.
- Delivery needs a cleared Low result, saves atomically, and repeats never resend mail. Order mail, attachments and replies stay local. Pause offers a choice before opening another project; focus loss or leaving DAW pauses game; app windows are single-instance.
- Keep active menu/orders free of bundled/fallback music. Preserve old profile loading, stable slot IDs, missing-file behavior and standalone `scenes/main/main.tscn`.
- Owner approved keeping the restored green Xbox-era XP theme for the current shell. The two orders, Саша, texts and current skin are prototype content; no career rules, deadlines or rewards without owner confirmation.

### Current state and next steps
- `main` contains the X-Pression vertical slice and has been merged with `origin/main`'s README update (`7f34539`, `13a93c6`, `bb5eaf0`). Completed work covers X-Pression shell and early-2000s app layouts, local tracks, DAW gameplay field, two playable orders, result/reply/next-order flow, stable slots and shared performance.
- Concept art is archived in `concepts/os-concepts/` and `docs/metalchrome/liquid-chrome-pod-1920x1080.{html,png}`. `README.md` is the concise overview; `docs/project-details.md` holds the detailed project description.
- The older T3 worktree `t3/enhance-agent-chat-performance` still contains uncommitted pre-XP-blue-theme UI prototypes and benchmark screenshots. Treat it as historical work and do not discard it without owner confirmation.
- Manual playtest with real audio remains open (sync, F/J comfort, pacing, HUD and temporary texts). Ask the owner before expanding orders or career systems; player projects/DEMO, publishing and audience reaction remain unspecified. Generator remains paused.

### Useful references
- Current handoff and history: top entries of `docs/codex-handoff.md` and `docs/dev-log.md`; `README.md` is the concise overview and `docs/project-details.md` describes the runnable flow.
- Visual baseline: `docs/metalchrome/README.md`, `docs/metalchrome/desktop-v6.png`, `docs/metalchrome/ui.md` and `docs/metalchrome/chat.md`.
- Product rules and next system boundaries: `docs/game-concept.md` sections 05-10, 24, 26-27.
- Mapping rules and musical pipeline: `docs/mapping-engine.md`, `docs/architecture/musical-intelligence-v2.md`, `docs/benchmarks/stage10.md`.
- `.ai/PROJECT_STATE.md` and other generated `.ai` snapshots are stale (2026-12-16); verify live state with Git and the handoff log.
<!-- t3:project-memory:end -->
