# bEAT-!T — Agent Handoff

> Единая точка входа для агента, который продолжает работу над проектом.
> Сначала прочитай этот файл целиком, затем последние 1–2 записи `docs/dev-log.md`.
>
> **Система логов — ровно два файла:**
> - `docs/codex-handoff.md` (этот файл) — живое состояние, инварианты, решения, следующий шаг;
> - `docs/dev-log.md` — полная хронология этапов, исследований и проверок.
>
> Новые лог-файлы не создавать. Полная история хранится только в `docs/dev-log.md`.

> **Для визуальных задач** сначала открой [актуальную основу](metalchrome/README.md). Разделы CURRENT STATE и ACTIVE WORK ниже содержат более ранний технический срез. Состояние рабочей копии сверяй с Git и свежими записями.

## 0. QUICK START

1. Проверь состояние: `git -c safe.directory="C:/Users/woneshot/Documents/BEat!t" status --short`.
2. Прочитай ниже `CURRENT STATE`, `ACTIVE WORK / NEXT ACTION` и `INVARIANTS`.
3. Нужный исторический контекст ищи через `rg '^## ' docs/dev-log.md`.
4. После изменений прогони:
   ```sh
   godot --headless --path . --import
   godot --headless --path . --script res://tests/run_tests.gd
   godot --headless --path . --script res://tests/run_app_flow.gd
   godot --headless --path . --script res://tests/run_v2_tests.gd
   ```
5. Обнови оба лога по `LOGGING PROTOCOL` и закоммить их вместе со своим этапом.

## 2026-12-20 — Этап 6 · HandPlanner

[Замеры](benchmarks/stage6.md). Грамматика 11, окна 6–16, ширина 8, края фиксированы. 1541 проверка и 1560 карт r6a/e6a. Порог 145/170 мс игровой. Далее §17–19. Нужен общий музыкальный план и отдельный проход сканера, сохранить длинные холды с явными настройками.

## 2026-12-20 — Этап 5 · аранжировка

[Результат](benchmarks/stage5.md). Версии 6/10. Arrangement оценивает пять слоёв, восстанавливает опоры. 5835/7657, 1468 + 8 проверок. Владелец запросил семь локальных треков без публикации. Папка assets/audio/local/validation, источники в sources.json. Снимки s2, dev4 и exp4 в %TEMP%/beat-stage2. Результат r5c и e5c. Регги, хип-хоп и ноктюрн из exp4 не использовать для настройки. Дальше поиск рук, затем разделение скорости и сложности.

## 2026-12-20 — Этап 4, память фраз

[Результат](benchmarks/stage4.md). Владелец возобновил работу и разрешил этапы без пауз. Грамматика 8 и UI уже в Git. PhraseMemory и PerformanceMemory, версии 5/9. 39/39 повторов, 1404 карты без ошибок, 405 адаптаций. Следом §12–13, 5463/7657 совпадений. Снимки s2, результат r4b. Ручной приёмки нет.

## 2026-12-19 — Пауза после этапа 3, далее этап 4

Владелец разрешил последующие этапы без промежуточного ожидания, затем попросил остановиться до завтра. [Этап 3](benchmarks/stage3.md) после 116364d. MusicIntelligence 4, BeatTracker, устранены обрывы последнего прохода. 784/784 доли, 1 404 карты на повторе, 96 новых проверок. При возобновлении сверить %TEMP%/beat-stage2/s3.txt и s3/results, затем §10–11 и этап 4. Входы tools/replay_stage.py в %TEMP%/beat-stage2/s2, образец rc3. В Git грамматика 7, рабочая 8, генератор и main коммитить частично. Ручной приёмки нет.

## 2026-12-19 — Musical Performance Engine, этап 2

Владелец разрешил продолжать этапы 3–12 без пауз на согласование. Ручной оценки ещё нет. [Этап 2](benchmarks/stage2.md). AttackDetector, Native и MusicIntelligence 3. При 20 мс 933/944 размеченных атак, два ложных совпадения. На 16 файлах +275 совпадений между детекторами, но −206 ориентиров в Extra/Extra 101. Проверки 681 + 119 + 129 + 104 + 278 и Python 8. Далее этап 3. Снимки анализа в %TEMP%/beat-stage2/s2, при изменении детектора переснять. Частные правки владельца с грамматикой 8 оставить вне коммита.

## 2026-12-19 — Musical Performance Engine, этап 1 на ревью

Владелец разрешил перейти от этапа 0 к этапу 1. [Результаты, проверки и плейтест](benchmarks/stage1.md). MP3/OGG при 44,1 кГц, PulseClock, TapTiming, версии тайминга 1. В Git грамматика 7, замеры рабочей копии с локальной 8 и attack_map. На 1 404 картах 0 ошибок. Совпали 156/156 пар между устройствами. На музыке 0/10 405 искажённых четвёрок по порогу 10 мс, сменились 192/624 ID, руки сохранены. Проверки 681 + 119 + 129 + 104 и 8 Python. Коррекция периода сработала только на тестовых сигналах. Скорость меняет времена в 379/432 сравнениях. Дождаться отзыва на Snake Eyes и Еву и подтверждения владельца до этапа 2.

## 2026-12-19 — Musical Performance Engine, этап 0 на ревью

Владелец поручил начать по [§38](mapping-engine.md). [Отчёт и порядок воспроизведения](benchmarks/stage0.md), данные в benchmarks/stage0/. Активный код сохранён. Замеры поверх 0051cf5 включают локальную грамматику 8 с attack_map, в HEAD игры грамматика 7. Не коммитить чужие правки. 1 404 карты, 0 пересечений, повторные хеши совпали. Между Dummy 44,1 и WASAPI 48 кГц различаются 156/156. При смене скорости изменяются времена в 379/432 сравнениях. На ровных 250 мс медианная ошибка интервала без атак 0,116 мс, с атаками 8,391. Тесты 681 + 119 + 129 и 6 тестов измерителя. Приёмки владельца ещё нет. Не начинать этап 1 до подтверждения. Далее сверка частот анализа и защита ровных серий без изменения оценки.

## 2026-12-19 — Игровое окно в окружении BeatDesk

После первого прототипа владелец уточнил приоритет реалистичной ОС нулевых без болтов и декоративной аппаратуры. [Окно](metalchrome/gameplay/hit.png) и [развёрнутый вид](metalchrome/gameplay/max.png) ждут оценки. LiveStage и beatdesk_surface.gd отвечают за рамку, рабочий стол, панель задач и управление окном. Сворачивание ставит на паузу, восстановление оставляет паузу, закрытие требует подтверждения. Художественный шейдер только на фоне поля. Остальные ярлыки не запускают приложения. Вход и результат прежние. Forward+ 1280×720, мышь и автоплей, 681 + 119 + 129. Далее ручной тест владельца.

## 2026-12-19 — Игровое окно Metalchrome, первый прототип

Владелец утвердил направление v6, попросил передать ручной тест ему. [Кадр из Godot](metalchrome/gameplay/hit.png). LiveStage — Liquid Alloy и статическая рамка, StageSkin — HUD, линия, ноты и отклик. Голубой вниз, мятный вверх. F2 отключает движение обоев. Правила, генерация и координаты сохранены. Godot 4.7.2 Forward+, автоплей и пауза, проверки 681 + 119 + 123. Далее оценка владельцем F/J, разворотов и удержаний. Остальные экраны вне этапа.

## 2026-12-19 — Главный концепт и разработка генератора

Владелец назначил [GCD v0.1](game-concept.md) главным концептом и утвердил [обязательный промпт движка](mapping-engine.md). Эталон битмапов — Cytus II в собственной интерпретации F/J. Приоритет импорта — MP3 и OGG. Проверять стартовый сдвиг отдельно от ошибки BPM. Правила закреплены в AGENTS.md. Сверены текст вложения и разделы 0–39. Код не менялся. При запросе на разработку начать с аудита по §38 и остановиться на ревью этапа 0.

## 2026-12-19 — Владелец принял BeatDesk v6 как рабочую основу

**Визуал.** [Metalchrome v6](metalchrome/README.md) — ПК нулевых и футуризм эпохи Freestyler. Владелец ожидает дальнейшие итерации. Для возобновления старого чата есть [выжимка](metalchrome/chat.md), [эталонный экран](metalchrome/desktop-v6.png) и [правила работы с интерфейсом](metalchrome/ui.md). Указания про обязательный gyaru и ожидание оценки v6 устарели.

**Границы.** Одобрено направление. Это отдельный веб-макет. Код Godot, сюжет и режимы этим решением не менялись. Ссылки и эталоны сверены с v6. Продолжать по текущей задаче владельца, сохраняя отдельные этапы для внедрения.

## 2026-12-19 — BeatDesk v6, рабочий стол и обои

Владелец запросил более правдоподобную ОС нулевых, другие значки и несколько обоев. Documents/BeatDesk-v6/BeatDesk.html и BeatDesk-v6.zip. Добавлены контекстное меню, рамка и перенос ярлыков, размер окон, свойства экрана, 4 фона, импорт перетаскиванием и фоновый плеер. Превью в docs/metalchrome/desk-v6.png. Chrome — смена фона с перезапуском, два WAV, пауза при потере фокуса, DEMO после перезагрузки. Сетка своих файлов по-прежнему условная. Далее оценка владельца, в Godot не переносили.

## 2026-12-19 — Утверждено направление Metalchrome, BeatDesk v5

Владелец одобрил ПК нулевых с футуризмом клипов эпохи Freestyler. Слабая пиксельная фактура только ради погружения. Ориентир в docs/metalchrome/README.md. Веб-сборка Documents/BeatDesk3/lib/BeatDesk-v5.zip. Плеер, чат, панель задач, полноэкранный режим, переход в DAW. Проверено в Chrome на 390/1280/1366, Dissonance пройден до записи DEMO и повторного открытия после перезагрузки. Тестовый плеер показывает условную волну. В Godot не переносили. Далее согласовать первый этап интеграции.

## 2026-12-19 — BeatDesk v4, Y2K Chrome

Владелец счёл v3 мультяшной и запросил лёгкий Metalheart. В Documents/BeatDesk3/lib/BeatDesk-v4.zip отдельно собран ПК-интерфейс с металлическими дугами и светлой DAW. Chrome — проверены окна, прослушивание, пауза, старт и компоновка 390/1280/1366. Полное прохождение не проверялось. Далее оценка владельца, в Godot не переносили.

## 2026-12-19 — Веб-прототип BeatDesk v3

Владельцу ближе характер первой версии без пиксельной графики, копирования macOS и обилия фиолетового. Вне Godot собран Documents/BeatDesk3/lib/BeatDesk-v3.zip с автономным HTML и исходниками. В Chrome проверены окна, прослушивание, пауза, старт и ширины 390/1280/1366. Хранение локальное, полный трек не проверялся. Далее визуальная оценка владельца, перенос в игру не согласован.

## 2026-12-19 — Уточнение брифа для Arena

Владелец снял привязку к прежнему визуальному стилю и попросил не дописывать концепт за него. В docs/arena-brief.md оставлены факты о прототипе, два режима, интерфейс компьютера, три окна и открытый вопрос о рабочем столе. Проверен текст, код не менялся. Далее обсуждение с владельцем в Arena.

## 2026-12-18 — Два одновременных обычных HOLD

Владелец уточнил, что нужны обычные холды слева и справа без текста и общей полосы. В грамматике 7 генератор ставит две ноты с общими границами и раздельной оценкой. Старые roll-карты тоже рисуются обычными холдами. Счётчик в меню показывает число пар. Проверки Godot 671 + 119 + 127. Beautiful Lies VIP, 218.47 с, захвачены начало и конец. При раннем отпускании справа получены Perfect слева и Miss справа. Комфорт руками ещё не оценён. Далее проверка музыкальных акцентов.

## 2026-12-18 — Двухручное удержание с отпусканием

Владелец уточнил, что HOLD F+J требует отпускания в ритм. Теперь у режима hold_both общая дорожка с поперечной целью. Обе клавиши можно подготовить заранее, последняя оценка учитывает худшее отпускание. У LOCK гладкая золотая линия без ромбов. Проверки 666 + 119 + 127 и кадры из двух треков. Далее усиление анализа.

## 2026-12-18 — Автоплей и запись

В меню две независимые галочки. Autoplay воспроизводит события по аудиочасам без записи рекордов. Видео пишется с музыкой в user://Recordings через внешний FFmpeg, 720p30, V открывает готовый файл на результате. Импорт и 660 + 119 + 127 проверок, восемь карт на миллион, MP4 с паузой и результатом проверен через ffprobe и кадры. Для экспорта потребуется доступный ffmpeg и физический аудиофайл. Далее двухручное удержание.

## 2026-12-18 — Дорожка LOCK на поле

По просьбе владельца вернул линию LOCK. Золотая цепочка показывает оставшийся путь через разворот. Курсор следует за сканированием, прогресс на F/J сохранён. Проверены кадры из Snake Eyes и Beautiful Lies VIP, тесты 660 + 119 + 124. Далее автоплей и видеозапись.

## 2026-12-18 — Фигуры из игровых нот на двух проходах

Без фоновых контуров. На Extra/Extra одиночные проходы максимум по 5 и 4 ноты, поэтому chain_layout может объединять два соседних прохода до 1.35 с при минимум трёх ударах на руку. Seed 101, Snake Eyes и Beautiful Lies VIP дали 29 и 14 таких раскладок. При окне 0.9 с целиком рисунок виден не всегда. На всех восьми картах точный автоввод дал миллион, обычные удержания не пересекали разворот. Проверки 660 + 119 + 124, записаны два ролика по 5 с. Далее ручная оценка читаемости и координации.

## 2026-12-18 — Рисунок по музыкальным секциям

Верхние пары high/extra × fast/extra используют готовую musical_structure в обоих режимах генерации. В затишьях меньше аккордов и двоек, в пиках плотные ответы, при повторении возвращается исходная тема с вариацией. Свободная рука на пустом LOCK может получить реальные акценты. Анализатор не менялся. 659 + 119 + 124 теста и миллион на восьми картах с точным автопрохождением. На Extra/Extra нет шести нот за проход, требуется проверка формы на соседних проходах.

## 2026-12-18 — Только игровые ноты, компактный LOCK и меню

Владелец отклонил фоновые контуры фигур, старый LOCK и предупреждения разворота. Отрисовка геометрии и предупреждений удалена. Узор формируется координатами реальных нот, для сердца нужно от трёх на руку. LOCK теперь золотая нота, остаток на площадке F/J. В меню ослаблены рамки, добавлена пластинка. Проверены кадры и 657 + 119 + 124 теста. Узнаваемость фигур требует ручной оценки.

## 2026-12-18 — Тренировка из паузы

T в паузе открывает диапазон A/B, график ранних и поздних попаданий и ошибки F/J. Backspace повторяет последние 10 с. Скорость 50–100% меняет и высоту звука. Тренировка не пишет рекорды, пропускает неполные удержания и роллы. Проверены 657 + 119 + 124 теста, в том числе перемотка, цикл, выход и восстановление скорости. Далее развитие по секциям имеющегося анализа.

## 2026-12-18 — Геометрия двуручных серий

В chain_layout.gd проходы от трёх нот обеих рук получают форму сердца, ступеней, волны или арок. Между фигурами минимум один чистый проход. Координата X учитывает соседей, время и рука сохранены. На Snake Eyes Extra/Extra видно сердце с аккордом около 01:13. Проверки 657 + 119 + 117. В плотных местах ноты могут сдвигаться от контура ради читаемости. Далее тренировка.

## 2026-12-18 — Раздельные HOLD и LOCK

HOLD с переменной длиной от 20% прохода (минимум 160 мс при наличии места), бликами и исчезающей пройденной частью. Переход через разворот обозначен ромбом LOCK и боковым таймером. Держать до автоматического завершения, ранний отпуск даёт Miss. Парные transfer оставлены со своей разметкой. Проверены 654 + 119 + 117 тестов и кадры обоих треков. На отдельных длинных LOCK пока пустует вторая рука. Далее рисунки.

## 2026-12-18 — Читаемость и локальная библиотека

Владелец одобрил все этапы подряд с отдельными проверками и коммитами. Предпросмотр 1.50/1.25/1.05/0.90 с, ослаблены дальние ноты, связи аккордов под головками и подсказка разворота за 180 мс. Генерация исключает удары до 3 с. Меню проверяет audio/local каждые 2 с, восстанавливает выбор. Для неизвестных тегов используется имя файла. На пяти локальных треках и фикстурах прошли 652 + 119 + 117 проверок. Далее HOLD и LOCK.

## 2026-12-18 — Верхние режимы 2K и All Perfect

Владелец попросил остаться на F/J и сделать рисунки сложнее. В beatmap_generator.gd грамматика 2 добавляет двойки на high/extra × fast/extra, интервалы 170/145 мс. GameSettings задаёт ±98/126/140 мс на всех сложностях. GameSession предпочитает первый доступный Perfect, million_score() используется в UI и ResultStore. В main.gd общий монотонный отсчёт. Владелец отклонил внешние деления, нужны именно вложенные зоны. В stage_skin.gd теперь светлый центр, насыщенное кольцо и белый край (70/20/10 радиуса), подсветка по времени.

Импорт и 631 + 119 + 116 проверок прошли. На seed 101 все восемь карт Snake Eyes и Beautiful Lies VIP прошли на миллион при точном автовводе. Нужен отзыв владельца о двойках и читаемости на реальном экране.

## 2026-12-18 — Слоистая сцена и bEAT!T

Владелец допустил будущий режим 4К, хочет выразительные двуручные фразы
уровня Extra / Extra на Snake Eyes и Beautiful Lies VIP. Этот этап визуальный.
Логотип исправлен по присланному PNG. В игре LiveStage (studio, performer,
chrome_console), портреты на 8 долей с переходом 0,38 с. F2 фиксирует декор.
Картинки через imagegen, исходники assets/stage/, логика F/J не менялась.
Godot 4.7.2 — 617 + 119 + 116 проверок, Forward+ и локальные клипы с автогеймплеем.
Дальше после оценки экрана — уникальные ритмические фразы. На Seed 01 в
Extra / Extra сейчас до 131 и 81 строго чередующихся одиночных тапов подряд.
Ручное ощущение и синхронизацию при реальном вводе ещё проверить.

## 2026-12-18 — Раннее удержание и цвета направлений

Владелец отметил, что на новом экране играть приятнее. Попросил изменить
палитру, разрешить предварительное удержание и обсудить двуручные узоры.
scripts/gameplay/game_session.gd запоминает начало непрерывного зажатия.
Заранее зажатый Hold (включая Independent и Transfer) получает Perfect
на пересечении, отпускание до него отменяет подготовку. Запоздалое нажатие
и хвост оцениваются прежними окнами. Tap, Chord и Roll требуют нажатий.
scripts/main.gd и scripts/ui/stage_skin.gd — мятный вверх, малиновый вниз,
огранка и сердце готовности, учёт F/J с отсчёта. Правила обновлены в README.
Проверка Godot 4.7.2 Mono --headless --path . --import и --script res://tests/
run_tests.gd 617, run_app_flow.gd 106, run_v2_tests.gd 119. Временная карта
Hand Swap в Forward+ с автоподачей ввода — 28/28 Perfect, 8 секунд, 120 BPM.
Демо со звуком собрано отдельно. Генератор не менялся. Нужен ручной тест
отпусканий и оценка двуручных фраз до включения узоров в генератор.

## 2026-12-18 — Первый игровой экран Gyaru / Y2K

Владелец одобрил пробу без нейросетевых иллюстраций. Итоговый вид ещё на оценке.
scripts/ui/stage_skin.gd и scripts/main.gd — новый HUD, отсчёт, винил,
комбо, направления тапов и эффекты. F2 переключает декоративное движение.
Оформление assets/stage/ воспроизводится через tools/draw_stage.py
(resvg-py 0.5.0 нужен только при перерисовке). Меню оставлено прежним.
Внутри 1200×700 ход сканера 596 px (Y 218…814), общая проекция для
линии, голов, hold, roll и расчёта перекрытий. Время и очки не менялись.
Godot 4.7.2 Mono --headless --path . --import, затем --script res://tests/
run_tests.gd 598, run_v2_tests.gd 119, run_app_flow.gd 104. В Forward+ D3D12
проверены кадры отсчёта и Snake Eyes High/Fast с автоподачей ввода,
записано 240 кадров без звука (8 с). Нужен ручной плейтест с музыкой
для проверки плотности у разворотов и отвлечения от боковых элементов.

## 2026-12-18 — Читаемость плотных карт и обратная связь

Владелец сообщил о перекрытиях и частых Good. В scripts/main.gd при старте
кэшируем X в своей половине с целевым зазором между центрами 92 px.
Good/Hit с ненулевым отклонением показывают EARLY/LATE в мс. Окна, очки,
карты и рекорды прежние (300 Perfect + 200 Good = 88%, B).
Godot 4.7.2 Mono --headless --path . --script res://tests/<runner>.gd —
run_tests 598, run_v2_tests 119, run_app_flow 100 (+5 проверок).
Временный замер в run_app_flow на Snake Eyes, 475 голов без roll,
разница времени до 1,5 с и расстояние <88 px — 111 пар до, 0 после.
Это оценка при полном размере, без эффектов и хвостов. При насыщении
зазор не гарантирован. Далее ручной тест на высокой сложности, оценка
смещения по слуху и удобства чтения. Владелец пока не оценивал изменения.

## 2026-12-18 — Аудит перед демо Steam

На main V2 уже в 644c1f7. Код игры не менялся. Godot 4.7.2 Mono,
--headless --path . --script res://tests/<runner>.gd — run_tests 598,
run_v2_tests 119, run_app_flow 95 с локальным Snake Eyes. Чистый git clone
644c1f7 с отдельным APPDATA после --headless --path . --import прошёл
run_app_flow (92). Первый трек каталога — Voxel Revolution.
Профиля экспорта нет. Рекомендация для обсуждения — проверить Windows-сборку
с catalog.json и исходными MP3 (FileAccess), без assets/audio/local/,
затем первый запуск и синхронность на слух с новыми игроками.
Экспорт и ручной плейтест не проводились. Направление пока не согласовано.

## 1. CURRENT STATE

**Визуальная база на 19.12.2026** — [BeatDesk v6](metalchrome/README.md), отдельный веб-прототип. Ниже приведены технические данные на дату соответствующей записи.

**Обновлено:** 2026-12-16. Мастер-задача **Musical Intelligence & Adaptive
Mapping Engine V2** реализована и интегрирована. Код, тесты, benchmark и
документация готовы к коммиту/пушу; тяжёлые neural-модели и человеческие
плейтесты остаются следующими направлениями, а не скрытыми заглушками.

**Продукт:** Godot 4.7.2, Forward+, Jolt Physics, 2-key Active Scan (F — левая
половина, J — правая), автогенерация карт из MP3/WAV/OGG.

- **Геймплей:** F/J без привязки к раскладке, 3-секундный отсчёт,
  пауза/restart/меню, окна 45/90/140 мс, release hold 110/190/280 мс,
  Tap / Chord / Hold / Roll (`hold_both`) / Transfer / Independent Hold.
- **Аудио:** обязательный Native GDScript analyzer: 5 полос, multi-band flux,
  HPSS-proxy, spectral shape, Goertzel pitch/chroma, BPM/phase;
  `analysis_version=2` + `source_sha256`. Optional advanced:
  `BEAT_ADVANCED_ANALYZER=1` -> `tools/advanced_audio_analyzer.py`
  (Python/NumPy/SciPy/soundfile), SHA-кэш и автоматический fallback.
- **Musical Intelligence:** `scripts/audio/music_intelligence.gd` ->
  Musical Event Graph (роли/confidence/salience/source/mapping_reason),
  Adaptive Tempo Map (straight/swing/triplet + local segments + grid/soft/
  onset_anchored), Structure (SSM/novelty), Phrases, Motifs, Adaptive Focus
  (Viterbi + hysteresis), Section Mapping Plan, Unified Skeleton (tiers 0..4).
- **Generator V2:** `music_intelligence_chart_v2`; two-key musical grammar,
  focus/role-aware выбор, motif slot/lane memory, progressive difficulty от
  общего skeleton, seeded interpretation 101/202/303, `chart_id`/`chart_hash`,
  provenance каждой ноты; формат `2k_active_scan` v2 сохранён.
- **HUB / Seeds / Results:** `SEED 01/02/03` (кнопки + клавиша S), `CHART FOCUS`,
  `timing mode`, лучший результат/FC/mastery; отдельные результаты в
  `user://beat_results_v2.json` по `chart_id`; analysis/event/skeleton/chart
  caches; F3 developer overlay.
- **Dev tools:** `tools/inspect_chart.gd`, `compare_charts.gd`,
  `inspect_track_intelligence.gd`, `audit_intelligence.gd`,
  `audit_advanced_backend.gd`, `export_chart_clicks.py`,
  `benchmark_musical_engine.gd`.

## 2. ACTIVE WORK / NEXT ACTION

**Срез по Musical Intelligence V2 от 16.12.2026.** Задача V2 завершена. Для неё были запланированы верификация и расширение. Сверяй текущую задачу с последним запросом владельца.

**Статус фаз:**
- `[x]` Phase 0 — baseline v7, синтетический корпус (7 WAV), benchmark.
- `[x]` Phase 1 — MIR/генераторы/лицензии исследованы, выбраны Native + optional SciPy sidecar.
- `[x]` Phase 2 — Musical Event Graph, роли/confidence, HPSS/pitch/chroma, advanced bridge.
- `[x]` Phase 3 — adaptive tempo map, grid/soft/onset, swing/triplet, local segments, adaptive passes.
- `[x]` Phase 4 — structure/SSM/novelty, phrases, motifs, Viterbi focus, section plan, skeleton.
- `[x]` Phase 5 — two-key grammar, motif memory, progressive difficulty, ergonomics/guards.
- `[x]` Phase 6 — 3 seeds, profiles, parity/determinism, caches, chart identity, results, HUB UI.
- `[x]` Phase 7 — optional Python/NumPy/SciPy sidecar + cache/fallback; neural providers documented as next.
- `[x]` Phase 8 — QA metrics, benchmark v2, diagnostics overlay/tools, click exporter, tests.
- `[x]` Phase 9 — refinement: fixed variable-tempo alignment (100%), roll guard sanitize, pitch performance 2-3x.
- `[x]` Phase 10 — game/HUB/loader/cache integration, final tests/audit/benchmark.

**Грязные файлы (не коммитить как чужие):** `project.godot`, `AGENTS.md`, `.ai/`.
Проверять `git status --short` перед коммитом; индексировать только файлы V2.

**Точная следующая команда / действие:** закоммитить и запушить итоговый V2
этап; затем (по желанию владельца) провести слепой плейтест 3 seeds ×
difficulties и добавить независимый ground truth/neural provider pack.

## 3. INVARIANTS

- **Управление:** только F/J, независимо от раскладки (actions + physical key +
  Cyrillic unicode fallback). Мышь в геймплее не участвует.
- **Тайминг:** 3-секундный отсчёт; пауза замораживает часы; тап/голова
  45/90/140 мс; release hold 110/190/280 мс; ранний срыв дальше окна — Miss,
  передержка — не выше Good.
- **Механики:** Roll — F+J hold (`hold_both`); Transfer — release source +
  press target в той же точке; Independent Hold — вторая рука продолжает
  тапать; Chord — F+J. `alternate` roll остался legacy.
- **Карты:** `2k_active_scan` v2, `ChartLoader.validate`; `scan.passes` —
  contiguous явные границы; `variable_tempo_supported` теперь может быть true,
  но старые v2-карты без этого поля валидны.
- **Детерминизм:** одинаковый audio + versions + options + seed -> одинаковые
  notes/chart_id; анализ один раз, генерация ~16 мс; смена seed не
  перезапускает анализ.
- **Метрики:** ghost/onset — эвристические self-referential; не заявлять
  человеческое качество без плейтеста.
- **Git/workspace:** `git -c safe.directory="C:/Users/woneshot/Documents/BEat!t"`;
  не трогать/не коммитить `project.godot`, `AGENTS.md`, `.ai/`.
- **Логи:** ровно два файла; факты, цифры, пути, проверки; без пересказа чата.

## 4. ARCHITECTURE MAP

| Область | Ключевые файлы |
|---|---|
| Точка входа/оркестрация | `scenes/main/main.tscn`, `scripts/main.gd` (состояние, ввод, кэши, worker, HUD/overlay, F3) |
| HUB | `scenes/ui/hub.tscn`, `hub_theme.tres`, `scripts/ui/hub.gd` (Play/Library/Settings, SeedRow, focus/progress) |
| Фон | `scenes/ui/parallax_backdrop.tscn`, `scripts/ui/parallax_backdrop.gd` |
| Настройки | `scripts/gameplay/game_settings.gd` (окна, сложности, скорости, `CHART_SEEDS`, `PATTERN_OPTIONS`) |
| Правила/сессия | `scripts/gameplay/game_rules.gd`, `game_session.gd` |
| Формат/таймлайн | `scripts/gameplay/chart_loader.gd`, `scan_timeline.gd` |
| Аудио | `scripts/audio/audio_analyzer.gd`, `advanced_analyzer_bridge.gd`, `track_pipeline.gd`, `track_library.gd` |
| Музыкальный интеллект | `scripts/audio/music_intelligence.gd` |
| Генератор V2 | `scripts/gameplay/beatmap_generator.gd` |
| Результаты | `scripts/gameplay/result_store.gd` |
| Проверки | `tests/run_tests.gd`, `run_app_flow.gd`, `run_v2_tests.gd`, `tools/audit_music_library.gd` |
| Benchmark/docs | `tools/benchmark_musical_engine.gd`, `docs/benchmarks/*.json`, `docs/architecture/musical-intelligence-v2.md`, `docs/tasks/musical-intelligence-v2.md` |

## 5. DECISIONS

- **D-001 — Две клавиши F/J навсегда.** 2-key Active Scan — фундамент игры.
- **D-002 — Детерминированная валидируемая генерация.** Seed + analysis +
  options + versions дают один результат; chart v2 проверяется загрузчиком.
- **D-003 — Roll = удержание аккорда (`hold_both`).** Legacy `alternate` сохранён.
- **D-004 — Отпускание hold добрее к Perfect (110/190/280 мс).** Поздняя
  передержка ограничивает итог Good.
- **D-005 — Длины hold/transfer в долях прохода.** Обычный 25%, independent
  50%, полные и редкие 2–3-экранные; transfer 25%+25% или 50%+50%; guard и
  `lane_busy_until` исключают пересечения. Seed-профили 101/202/303 меняют
  длительности музыкально обоснованно, сохраняя допустимые границы.
- **D-006 — UI/фон сценами.** HUB/Parallax — реальные узлы; игровое поле/HUD
  пока в `_draw()` `main.gd`.
- **D-007 — Производительность важна.** Меню не перерисовывается каждый кадр;
  кэши analysis/event/skeleton/chart; `PARALLAX_MENU_FPS=20`; pitch Goertzel
  децимируется.
- **D-008 — Причина проблемы классики/джаза архитектурная.** Нужны роли,
  timing confidence, structure/focus/skeleton и объяснимые ноты, а не только
  коэффициенты старой эвристики.
- **D-009 — Native обязателен, advanced опционален.** `BEAT_ADVANCED_ANALYZER=1`
  запускает локальный SciPy sidecar; ошибка/отсутствие Python -> Native
  fallback; neural-модели не входят в обязательный runtime.
- **D-010 — Роли вероятностные.** `VOCAL` не выбирается без сильных
  доказательств; `role_scores/source/mapping_reason` объясняют выбор.
- **D-011 — Единое время разделено с визуалом.** Timing confidence выбирает
  grid/soft/onset; переменный темп использует локальные сегменты и явные
  contiguous `scan.passes`; линия не прыгает и судейство не меняется.
- **D-012 — Один skeleton для всех сложностей и сидов.** Focus Viterbi с
  hysteresis, tier 0..4, motif memory для узнаваемых повторов, прогрессивная
  детализация без спама.
- **D-013 — Seed = музыкальная интерпретация.** 101 melodic_arc, 202
  groove_pulse, 303 ensemble_weave; меняют события/аккордовые доли/holds/lane,
  сохраняя плотность и детерминизм.
- **D-014 — Идентичность и результаты.** `chart_id`/`chart_hash` версионированы;
  `ResultStore` хранит результаты раздельно по `chart_id` и показывает mastery
  по трём сидам в HUB.
- **D-015 — Диагностика встроена.** F3 overlay, CLI inspect/compare/audit,
  benchmark v2, click WAV exporter; всё developer-only/по запросу.

## 6. VERIFICATION BASELINE

Последний полный прогон после V2-интеграции:

```sh
godot --headless --path . --import
# OK без ошибок
godot --headless --path . --script res://tests/run_tests.gd
# ALL TESTS PASSED (598 checks)
godot --headless --path . --script res://tests/run_app_flow.gd
# APP FLOW PASSED (95 checks)
godot --headless --path . --script res://tests/run_v2_tests.gd
# V2 TESTS PASSED (119 checks)
godot --headless --path . --script res://tools/audit_music_library.gd
# 45/45 комбинаций difficulty×speed без roll/transfer/layout ошибок
godot --headless --path . --script res://tools/benchmark_musical_engine.gd --   --output=res://docs/benchmarks/v2_final.json --label=v2_final
# 156 карт: ghost 0.41%, onset<50ms 99.41%, determinism 13/13
```

Метрики v7 -> v2: ghost **9.20% -> 0.41%**, onset<50ms **87.09% -> 99.41%**,
focus consistency **0.830**, phrase integrity **0.977**, motif **0.650**,
seed non-mirror diff **20.15%** (timing 6.45%, pattern 13.71%), seed NPS
spread 0–2.7%. Классика Hall: ghost 10.4% -> 0.4%, onset<50 77.0% -> 99.6%;
Snake Eyes: 9.0% -> 1.1% / 84.4% -> 98.9%; Ambient: 59.3% -> 0%, 18.6% -> 100%;
Rubato: 13.5% -> 0%, 86.5% -> 100%; Variable Tempo: 100% onset<50.

Performance: Native analysis avg ~264 мс synthetic / ~4.7 с real track;
prepare 1–10 мс synthetic / 62–747 мс real; generation avg 16.9 мс.
Advanced sidecar Voxel MP3 ~2.0 с first run, cache hit repeat.

Ограничения: роли — акустические эвристики; локальный tempo map сегментный;
motif consistency ~0.65; dynamic correlation синтетики может быть низкой;
neural providers не бандлятся; ручной плейтест/визуальная проверка SeedRow
ещё не проводились. Подробно: `docs/architecture/musical-intelligence-v2.md`.

## 7. RECENT HANDOFFS

> Держать здесь не больше 4 последних записей; подробности и старые этапы —
> в `docs/dev-log.md`.

### 2026-12-16 — Musical Intelligence V2: финальная интеграция
- **Сделано:** Event Graph + adaptive tempo + structure/focus/skeleton + two-key
  grammar + motif memory + 3 seeds + HUB seed UI/results + caches/chart_id +
  optional SciPy sidecar + F3/CLI diagnostics + benchmark/QA.
- **Проверка:** 598 + 95 + 119 tests PASS, 45/45 audit, 13/13 determinism;
  ghost 9.20% -> 0.41%, onset<50 87.09% -> 99.41%, seed non-mirror 20.15%.
- **Ограничения:** neural models/provider pack и человеческий плейтест впереди.
- **Следующий шаг:** финальный commit+push; затем blind playtest/ground truth.

### 2026-12-16 — Phase 0 V2: baseline и музыкальный корпус
- **Сделано:** `docs/tasks/musical-intelligence-v2.md`, 7 synthetic WAV,
  benchmark tool, `docs/benchmarks/baseline_v7.json` (156 карт).
- **Baseline:** ghost 9.2%, onset<50 87.1%, seed pattern_diff 0.000.
- **Следующий шаг:** исследование и V2 pipeline (выполнено выше).

### 2026-12-16 — инфраструктура: два лог-файла и handoff
- **Сделано:** только `docs/codex-handoff.md` + `docs/dev-log.md`; шаблон
  записей и единая точка входа для агентов.

### 2026-12-16 — исследование: классика и неоднородные жанры
- **Диагноз:** фиксированная 16-сетка и полосы без ролей ломают классику/джаз;
  `Hall` confidence 0.154, 77% onset<50; `Hard Boiled` без swing.
- **Решение:** Musical Event Graph, timing confidence/onset anchored, section
  plan, two-key grammar, skeleton → реализовано в V2.

## 8. LOGGING PROTOCOL

- Во время сложной работы сразу обновляй `ACTIVE WORK / NEXT ACTION`: что
  сделано/проверено, что в процессе (непроверено), что осталось, грязные файлы,
  следующая команда.
- После завершённого этапа: новая запись в начало `docs/dev-log.md` по шаблону
  из его шапки; обнови `CURRENT STATE`, `ACTIVE WORK`, `VERIFICATION BASELINE`,
  `DECISIONS`/`ARCHITECTURE MAP` здесь; добавь краткую запись в
  `RECENT HANDOFFS` (максимум 4) и закоммить оба лога с кодом.
- Бюджет: `codex-handoff.md` до ~220 строк; `dev-log.md` без ограничения, но
  каждая запись фактологическая. Больше двух лог-файлов не создавать.
