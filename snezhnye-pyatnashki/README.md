# Снежные пятнашки ❄️

**Зимние пиксельные догонялки в одном HTML-файле.** Ноль зависимостей, ноль сборки — просто открой файл в браузере и бегай по снежному двору.

[English version below](#-snow-tag--english)

---

## Об игре

Классические пятнашки (народная игра «салки») в зимнем дворе. В начале ты — водящий: догони одного из трёх ребят, и водить станет он. Продержись **5 минут** — победа. Потеряешь все три варежки — игра окончена.

### Правила

- **Пятнашка.** Водящий догоняет и осаливает кого-то — осаленный становится новым водящим.
- **Варежки = жизни.** Когда осаливают тебя, ты теряешь варежку и снова идёшь водить. Три потери — конец игры.
- **Снежки.** Пока ты не водишь, пробел шлёт снежок в водящего: попадание замораживает его и приносит очко. Но снежки есть и у ботов — попадание в тебя замораживает тебя и отнимает очко.
- **Хитрость.** Боты осаливают друг друга и замораживают друг друга — такие «салки мимо тебя» тоже дают тебе очко.
- **Очки.** Осалил +1 · попал снежком +1 · бот осалил бота +1 · попал в тебя снежком −1 (не ниже нуля). Рекорд сохраняется в браузере.

### Особенности

- 🧊 **Живой двор:** в сугробах вязнешь и еле бежишь, на льду скользишь и не оставляешь следов, ёлки и снеговики — препятствия. 6 ёлок и 3 снеговика расставляются заново каждую партию.
- 🤖 **Боты с ИИ:** выбирают цель взвешенно-случайно, убегают, объезжают препятствия, кидаются снежками и раззадориваются: чем выше твой счёт, тем быстрее они бегут.
- 🎨 **Всё нарисовано кодом:** спрайты-пиксель-арт (320×180), собственный шрифт 4×5 с кириллицей, падающий снег, следы, снежные облачка от попаданий, порядок отрисовки по глубине.
- 🔊 **Звук синтезируется WebAudio** — ни одного аудиофайла: мелодии в духе старых игровых приставок, свист снежка, треск «заморозки».
- 🌐 **Интерфейс RU / EN** переключается прямо в меню; скорость игры — 0.5X / 1X / 2X.
- 📱 **Работает на телефоне:** на тач-устройствах под полем автоматически появляется экранный джойстик и кнопка броска ❄.

### Управление

| Клавиша | Действие |
|---|---|
| Стрелки / WASD | Бег |
| Пробел | Снежок в водящего (когда сам не водишь) |
| Enter | Старт / рестарт |
| P | Пауза |
| M | Звук вкл/выкл |
| R | Заново |

> Если клавиши не реагируют — кликни по игровому полю (нужен фокус). Звук включается после первого нажатия/клика — так требуют браузеры. При русской раскладке клавиатуры `Ф`, `В`, `Ц`, `Ы`, `З`, `Ь`, `К` тоже работают.

## Как запустить

**Способ 1 — самый простой:** дважды кликни `game.html`. Игра откроется в любом современном браузере (Chrome, Firefox, Edge, Safari) — ей не нужен ни сервер, ни интернет.

**Способ 2 — через локальный сервер** (если так привычнее):

```bash
# Python
python -m http.server 8000
# → открыть http://localhost:8000/game.html

# или Node.js
npx serve .
# → открыть http://localhost:3000/game.html
```

**На телефоне/планшете:** скопируй `game.html` на устройство и открой в браузере (или положи на любой статический хостинг — GitHub Pages, itch.io и т. п.). Управление — экранными кнопками.

## Структура проекта

```
snezhnye-pyatnashki/
├── game.html    # вся игра: разметка, стили, графика, звук, логика — в одном файле
├── README.md    # этот файл
└── LICENSE.txt  # GNU AGPL v3
```

## Технологии

- Чистый JavaScript (без диалектов и сборщиков), Canvas 2D, WebAudio API, localStorage.
- Никаких библиотек, фреймворков, внешних картинок и звуков. Открывается прямо с `file://`.

## Лицензия

[GNU AGPL v3](LICENSE.txt). Сами пятнашки — старинная народная игра, она никому не принадлежит.

© 2026 Serg2DFX

---

# Snow Tag ❄️ (English)

**Winter pixel-art catch game in a single HTML file.** Zero dependencies, zero build step — just open the file in a browser and run around a snowy yard.

## About the game

Classic tag in a winter yard. You start as the chaser: catch one of the three kids and they take over. Survive **5 minutes** to win. Lose all three mittens and it's game over.

### Rules

- **Tag.** The chaser catches someone — the caught becomes the new chaser.
- **Mittens = lives.** When you get tagged you lose a mitten and must chase again. Three losses — game over.
- **Snowballs.** While you are NOT the chaser, Space throws a snowball at them: a hit freezes the target and scores a point. Bots throw too — a hit on you freezes you and costs a point.
- **Opportunity.** Bots tag and freeze each other — these "tags that passed you by" earn you a point as well.
- **Scoring.** Tag +1 · snowball hit +1 · bot tags bot +1 · getting hit −1 (never below zero). Best score is saved in the browser.

### Features

- 🧊 **Living yard:** snowdrifts slow you down, ice makes you slide (and leaves no footprints), trees and snowmen block the way. 6 trees and 3 snowmen are re-placed every round.
- 🤖 **AI bots:** weighted-random target choice, fleeing, obstacle avoidance, snowball fights — and they speed up as your score grows.
- 🎨 **Everything drawn by code:** pixel-art sprites (320×180), a custom 4×5 bitmap font, falling snow, footprints, hit "poofs", 2.5D depth sorting.
- 🔊 **Sound synthesized with WebAudio** — not a single audio file: chiptune jingles, snowball whistles, freeze zaps.
- 🌐 **RU / EN UI** switchable right in the menu; game speed — 0.5X / 1X / 2X.
- 📱 **Works on phones:** on touch devices an on-screen d-pad and a throw ❄ button appear automatically.

### Controls

| Key | Action |
|---|---|
| Arrows / WASD | Run |
| Space | Throw a snowball at the chaser (when not chasing) |
| Enter | Start / restart |
| P | Pause |
| M | Sound on/off |
| R | Restart |

> If keys don't respond, click the game field (it needs focus). Audio starts after your first key press or click — browser requirement.

## How to run

**Easiest way:** double-click `game.html`. It opens in any modern browser (Chrome, Firefox, Edge, Safari) — no server, no internet needed.

**Or serve it locally:**

```bash
python -m http.server 8000   # → http://localhost:8000/game.html
# or
npx serve .                  # → http://localhost:3000/game.html
```

**On a phone/tablet:** copy `game.html` to the device and open it in a browser, or host it on any static hosting (GitHub Pages, itch.io, etc.). Use the on-screen buttons.

## Project structure

```
snezhnye-pyatnashki/
├── game.html    # the whole game: markup, styles, art, sound, logic — one file
├── README.md    # this file
└── LICENSE.txt  # GNU AGPL v3
```

## Tech

- Vanilla JavaScript, Canvas 2D, WebAudio API, localStorage. No libraries, no assets, no build. Runs straight from `file://`.

## License

[GNU AGPL v3](LICENSE.txt). Tag is a folk game — public domain.

© 2026 Serg2DFX
