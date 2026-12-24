# bEAT-!T

**EN.** A Godot 4.7 rhythm-game prototype built around the two-key (`F` / `J`) Active Scan, deterministic local beatmap generation from WAV, MP3 and OGG audio, and the early-2000s X-Pression desktop shell that hosts local artist orders.

**RU.** Прототип ритм-игры на Godot 4.7: две клавиши (`F` / `J`), двунаправленная сканирующая линия, локальная генерация битмапов из WAV/MP3/OGG и оболочка X-Pression с локальными заказами.

## Что реализовано

- **X-Pression** — рабочий стол в духе начала 2000-х: почта, Проводник, DAW, два локальных заказа, результаты, ответы и отправка работы;
- механика **2-KEY Active Scan** с двумя половинами поля;
- автоматический локальный анализ аудио и детерминированная генерация последовательности нот;
- настраиваемые сложность, скорость и seed, а также тестовые сцены и инструменты для проверки генератора;
- визуальные направления **BeatDesk v6 · Metalchrome** и восстановленная зелёная XP-тема.

Активная игра берёт музыку только из игнорируемой Git папки `assets/audio/local/` (MP3/WAV/OGG); fallback на встроенный каталог отсутствует.

## Запуск

Нужен **Godot 4.7**.

```bash
godot --path . --editor
godot --path .
```

`F5` запускает X-Pression. При первом входе задаются псевдоним, яркость и громкость. `F11` переключает полноэкранный режим. Сцена `scenes/main/main.tscn` (`F6`) остаётся отдельным тестовым входом для выбора локального трека и настройки карт.

## Проверка

```bash
godot --headless --path . --import
godot --headless --path . --script res://tests/run_tests.gd
godot --headless --path . --script res://tests/run_app_flow.gd
godot --headless --path . --script res://tests/run_v2_tests.gd
godot --headless --path . --script res://tests/run_desktop.gd
godot --headless --path . --script res://tests/run_order.gd
godot --headless --path . --script res://tests/run_story.gd
```

## Документация

- [Концепция игры](docs/game-concept.md)
- [Архитектура](docs/architecture/)
- [Движок маппинга](docs/mapping-engine.md)
- [Визуальная основа Metalchrome](docs/metalchrome/README.md)
- [Подробное описание проекта](docs/project-details.md)
- [Журнал разработки](docs/dev-log.md)