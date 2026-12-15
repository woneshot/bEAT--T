# Repository Guidelines

`bEAT-!T` is an early-stage anime-styled rhythm game built with Godot 4.7, Forward+ rendering, and Jolt Physics. The current vertical slice is a procedural prototype harness with a generated metronome chart.

## Project Structure & Module Organization

- `project.godot` — main scene, display, rendering, and physics settings.
- `scenes/main/`, `scripts/` — main scene, visual harness, and gameplay logic.
- `assets/charts/`, `assets/audio/` — prototype chart and generated click track.
- `concepts/ai-arts-prework-concepts/` — visual references and `.import` metadata.
- `icon.svg` — application icon.
- `.godot/` — generated cache; never edit or commit it.

Keep gameplay rules and timing logic separate from rendering. Local licensed music belongs in the ignored `assets/audio/local/` directory.

## Art Direction & Concept References

The current concepts define a bold anime/Y2K "gyaru" rhythm-game look: hot pink and magenta lighting, leopard print, gold jewelry, hearts, recording-studio equipment, photo cards, and a curved note lane with score and combo overlays. Use them to guide UI and asset work while keeping notes and timing information readable. Treat these files as references unless a scene explicitly imports them as production assets. Preserve `.import` sidecars with imported sources.

## Development Commands

Use Godot 4.7.x (`godot` below stands for the executable path):

```sh
godot --editor --path .
godot --headless --path . --import
godot --path .
godot --headless --path . --script res://tests/run_tests.gd
```

- `--editor`: edit scenes and project settings.
- `--headless --import`: refresh imported assets after changing source images.
- `--path .`: run the main scene after one is configured.
- `--script`: runs the dependency-free headless test suite.

No build or export profile is configured yet.

## Coding Style & Naming Conventions

Use UTF-8 and LF endings as set in `.editorconfig` and `.gitattributes`. In GDScript, indent with tabs; use `snake_case` for files, variables, and functions, `PascalCase` for classes and nodes, and `SCREAMING_SNAKE_CASE` for constants. Name signals in the past tense, such as `beat_hit`. Keep gameplay scripts small and attach them to focused scenes.

## Testing Guidelines

The dependency-free runner lives in `tests/run_tests.gd` and covers grid geometry, chart validation, timing windows, hold/drag behavior, and scoring. Run it before every commit. Manually verify input, audio sync, pause/restart, and layout after visual changes.

## Commit & Pull Request Guidelines

No commit convention exists in the empty repository history. Use short imperative subjects such as `Add title screen scene`. Pull requests should summarize the change, list manual test results, and include screenshots or a short clip for visual, UI, or timing changes. Link related issues.
