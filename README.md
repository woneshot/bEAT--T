# bEAT-!T

**EN.** A Godot 4 rhythm-game prototype with a two-key **Active Scan** mechanic and automatic beatmap generation from WAV, MP3 and OGG audio.

**RU.** Прототип ритм-игры на Godot 4: две клавиши (`F` / `J`), двунаправленная сканирующая линия и генерация битмапа из выбранного трека.

## Что реализовано

- механика **2-KEY Active Scan** с двумя половинами поля;
- автоматический анализ аудио и генерация последовательности нот;
- настраиваемые параметры сложности и отображения;
- тестовые сцены и инструменты для проверки генератора;
- веб-макет интерфейса **BeatDesk v6 · Metalchrome**.

## Запуск

Нужен **Godot 4.7**.

```bash
godot --path . --editor
godot --path .
```

При обычном запуске игра открывается на весь экран; `F11` переключает полноэкранный режим. Без выбранного файла используется локальный трек из `assets/audio/local/`, если он присутствует.

## Документация

- [Концепция игры](docs/game-concept.md)
- [Архитектура](docs/architecture/)
- [Движок маппинга](docs/mapping-engine.md)
- [Визуальная основа Metalchrome](docs/metalchrome/README.md)
- [Подробное описание проекта](docs/project-details.md)
