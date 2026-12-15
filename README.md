# bEAT-!T

Prototype rhythm-game harness in Godot 4.7. Notes appear at centers of a
16 x 9 grid inside the central 75% of a 1920 x 1080 logical playfield.

## Run

Open `project.godot` in Godot 4.7 or run:

```sh
godot --path . --editor
godot --path .
```

The current `prototype.json` chart uses a generated 120 BPM click track and
exercises all core note types.

## Controls

- `Space`: pink heart taps and holds; no cursor aiming is required.
- `Mouse + LMB`: aim and tap or hold gold notes inside the hit radius.
- `Mouse + LMB` held: trace gold drag chains through their star nodes.
- `Esc` / `P`: pause; `R`: restart; `Q`: return to the menu.

## Tests

```sh
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
```

The prototype chart notifies only the structure and mechanics. Licensed music
goes into the ignored `assets/audio/local/` directory on each developer's
machine and is never committed.
