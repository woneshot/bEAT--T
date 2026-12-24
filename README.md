<div align="center">
  <img src="docs/metalchrome/gameplay/play.png" alt="bEAT-!T gameplay" width="720">
  <h1>bEAT-!T</h1>
  <p><strong>Rhythm-game prototype with 2-key Active Scan gameplay and automatic beatmap generation</strong><br/>
  <em>Прототип ритм-игры с механикой 2-KEY Active Scan и автоматической генерацией карт</em></p>
  <p>
    <img src="https://img.shields.io/badge/Godot-4.7-478CBF?logo=godotengine&logoColor=white" alt="Godot 4.7">
    <img src="https://img.shields.io/badge/GDScript-3.x-355570" alt="GDScript">
    <img src="https://img.shields.io/badge/Genre-Rhythm%20Game-D946EF" alt="Rhythm game">
    <img src="https://img.shields.io/badge/Audio-WAV%20%7C%20MP3%20%7C%20OGG-22C55E" alt="Audio formats">
  </p>
</div>

## Overview · Обзор

**bEAT-!T** is a Godot 4.7 rhythm-game prototype built around the **2-KEY Active Scan** mechanic: two halves of the playfield, `F` and `J`, and a scanning line that moves down and back up. It generates beatmaps automatically from WAV, MP3 and OGG tracks.

**bEAT-!T** — прототип ритм-игры на Godot 4.7 с механикой **2-KEY Active Scan**: две половины поля, клавиши `F` и `J` и сканирующая линия, которая проходит сверху вниз и обратно вверх. Карты автоматически строятся из треков WAV, MP3 и OGG.

## Highlights · Что внутри

- **Active Scan gameplay** — taps, chords, holds, independent holds, rolls and transfers  
  *Геймплей Active Scan — тапы, аккорды, удержания, независимые hold, роллы и transfer*
- **Automatic charting** — tempo, downbeat, band analysis and an event graph build the level from audio  
  *Автогенерация карт — темп, даунбит, анализ полос и граф событий строят уровень из аудио*
- **Difficulty and speed** — `LOW / MID / HIGH / EXTRA` and `SLOW / MID / FAST / EXTRA`  
  *Сложность и скорость — `LOW / MID / HIGH / EXTRA` и `SLOW / MID / FAST / EXTRA`*
- **Three seeds** — different musical interpretations with cached maps and persistent scores  
  *Три сида — разные музыкальные интерпретации, кэш карт и сохранение рекордов*
- **BeatDesk v6 · Metalchrome** — retro-futuristic visual direction and HUB interface  
  *BeatDesk v6 · Metalchrome — ретро-футуристический визуальный стиль и HUB-интерфейс*
- **Automated tests** — headless scripts for gameplay rules, charts and app flow  
  *Автотесты — headless-скрипты для правил, карт и сценариев приложения*

## Controls · Управление

- `F` / `J` — left / right lane · левая / правая половина
- `Esc` or `P` — pause · пауза; `R` — restart · рестарт; `Q` — back to menu · в меню
- `F11` — fullscreen / windowed · полноэкранный / оконный режим

## Run · Запуск

Requires **Godot 4.7**. Open `project.godot` or run:

```bash
godot --path .
```

Headless checks:

```bash
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --path . --script res://tests/run_app_flow.gd
```

## Docs · Документация

- [Full Russian documentation / Полное описание на русском](README.ru.md)
- [Visual direction / Визуальное направление](docs/metalchrome/README.md)
- [Musical Intelligence V2](docs/architecture/musical-intelligence-v2.md)
- [Audio credits and licenses / Лицензии аудио](assets/audio/library/CREDITS.md)
