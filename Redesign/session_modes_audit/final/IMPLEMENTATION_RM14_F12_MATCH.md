# IMPLEMENTATION_RM14_F12_MATCH — производительность «Подбора пар»

**Срез:** `main` @ `c00a46bfd1d04c0acf02c38fde4c18b153545098` (`c00a46b`),
рабочее дерево с изменениями REDESIGN-04…30, CF-39/CF-40, SM-001…SM-013 и
RM-01…RM-11. **Дата:** 2026-12-06, Europe/Moscow.
**Пакет:** BATCHING_AUDIT «Пакет 3 — RM-14 / F-12 + Match-часть RM-16
(TG-10/TG-11)».
**Статус:** **RM-14 / F-12 закрыт** — узкое место подтверждено измерениями,
лишняя работа устранена, поведение и игровая механика сохранены.
**RM-16 целиком не закрыт:** закрыта только Match-часть TG-10/TG-11, остальные
пробелы RM-16 остаются на отдельную работу (Пакет 4). Коммиты, `git add`,
push, reset/clean/stash не выполнялись; HEAD не менялся.

---

## 1. Точный контракт RM-14 / F-12

### 1.1. Исходная находка (`FINAL_INTEGRATION_AUDIT.md`, таблица F-находок)

> **F-12 | INFO |** Match: `_ticker` 100 мс перестраивает экран, включая
> `fitFontSize` (до ~8 `TextPainter` на текст) | `match_screen.dart:363-420` |
> Потенциальный jank на 150 % + OpenDyslexic; измерить/кэшировать (RM-14)

### 1.2. Задача remediation plan (`FINAL_REMEDIATION_PLAN.md` §3)

> **RM-14 — Производительность Match (F-12, P3)**
>
> - **Файлы:** `lib/ui/study/match_screen.dart:363-420`.
> - **Что:** `_ticker` 100 мс перестраивает экран, включая `fitFontSize` (до ~8
>   `TextPainter.layout` на текст). На 150 % + OpenDyslexic возможен jank.
> - **Приёмка:** после профилирования — кэш `tileFontSize` по (texts,
>   constraints, textScale) или уменьшение частоты перестройки; без
>   измеренного риска оптимизация не обязательна.

Уточнения `BATCHING_AUDIT_RM12_RM16.md` §2.3, принятые как часть контракта:

- ожидаемое поведение — «таймер обновляет только отображение времени, не
  пересчитывая дорогую раскладку плиток каждый тик; либо измерено, что jank
  отсутствует, и это зафиксировано»;
- формулировка «до ~8 `TextPainter.layout` на текст» — неточна: вызовов
  раскладки до 7 **на один вызов** `fitFontSize` (14 → 10,5 шагом 0,5), а
  `fitFontSize` вызывается **один раз на rebuild** `_buildGame`, не на текст;
- критерии закрытия: измерение (методика + числа) и по итогу кэш
  `tileFontSize` по (texts, constraints, textScale) **или уменьшение частоты
  перестройки**; размеры плиток не меняются (`match_grid_test`); игровая
  механика, таймер, рекорд и отсутствие FSRS не затронуты (ADR-033);
- продуктовых решений не требуется.

### 1.3. Приоритет и связанные пробелы покрытия

- **F-12:** серьёзность **INFO**, приоритет **P3** (технический долг).
- **RM-14:** чистo техническая задача; продуктовой семантики нет.
- **RM-16 / Match-часть:** `TEST_COVERAGE_REVIEW.md` §3.2:
  - **TG-10** — «1536×1152 не покрыт ни одним тестом (completion/constructor/
    Feed/Study/Match)», P2;
  - **TG-11** — «320×720 для Study-режимов, конструктора, Match — не покрыт
    (классика/лента/тренировка покрыты)», P2.
  Batching-аудит: к RM-14 прикрепляются именно Match-точки TG-10 (1536×1152) и
  TG-11 (320×720); остальные режимы — Пакет 4.
- Критерий приёмки TG-точек в пакете: на 320×720 @100/130/150 и 1536×1152 нет
  overflow, плитки hit-testable, таймер отображается; отдельный статус TG.

### 1.4. Контракт: требование → факт до → доказательство → после

| Требование | Факт до RM-14 | Доказательство (измерение) | После |
|---|---|---|---|
| Тик обновляет только отображение времени | `setState` экрана на каждом тике, перестройка всей сцены | 394 перестроенных элемента на тик (10 тиков, счётчик `debugOnRebuildDirtyWidget`) | 5 элементов: `ValueListenableBuilder`, `_MatchStat`, `Icon`, `Flexible`, `Text` |
| Плитки не пересобираются на тике | пересобирались 10 видимых плиток: `_ShakeTile`, `AnimatedContainer`, `CardText`, `InlineLatexText` | `_ShakeTile=10, CardText=10, InlineLatexText=10` на тик | `_ShakeTile=0, CardText=0, InlineLatexText=0` |
| `fitFontSize` не пересчитывается на тике | 1 вызов на тик → до 7 `TextPainter.layout` | `GridView` внутри `LayoutBuilder` пересоздавался 1 раз/тик (1:1 с `fitFontSize`), кегль 10,5 → 7 layout | 0 вызовов, 0 `TextPainter.layout` |
| Размеры и переносы плиток не меняются | 10,5 px, ≤ 2 строк, слово «Определение» целое | геометрия и строки совпадают до/после тика | без изменений (RED-тест «150 % + OpenDyslexic: кегль и переносы те же после тиков») |
| Игровая механика не меняется | 6 пар / 12 плиток, `Stopwatch` + 100 мс, рекорд `saveIfBetter`, без FSRS | 32 теста CF-17 + 14 тестов SM-012/RM-10 зелёные | без изменений |
| Итоговый экран не «замерзает» | время на завершении фиксировано `Stopwatch` | тесты «на завершении время не тикает», «время… замирает на завершении» | без изменений |
| Кэш (если появится) обязан инвалидироваться по resize/TextScaler | кэша нет | guard-тест «окно и TextScaler пересчитывают геометрию» | кэш **не добавлялся** (обоснование — §7) |

---

## 2. Исходный код и подтверждённая причина проблемы

### 2.1. Последовательность обновления Match до RM-14

```
Timer.periodic(100 мс)                              match_screen.dart:142-145
  └─ setState(() => _elapsedMs = _stopwatch.elapsedMilliseconds)
       └─ _MatchScreenState.build                       :333-364
            └─ _buildBody → _buildGame                  :369-463
                 ├─ visible = [...]                     (пересборка списка)
                 ├─ _MatchStats(timer: _formatDuration(_elapsedMs), […]):389-400
                 │     ├─ _MatchStat (4 плашки)
                 └─ LayoutBuilder                       :403
                      ├─ columns/tileHeight/padding/tileWidth  (:405-419)
                      ├─ MatchGridMetrics.fitFontSize(…) :424-431
                      │     └─ longestWord + TextPainter.layout × до 7
                      ├─ _scheduleClamp()               :435 (post-frame callback)
                      └─ GridView.builder(itemBuilder: _buildTile …) :436-456
                            └─ _ShakeTile → AnimatedContainer → InkWell →
                               CardText → InlineLatexText × 10 видимых
```

`_elapsedMs` читался **только** двумя местами: подпись таймера в `_MatchStats`
(`:391`) и итоговый экран (`:586`). Ни игровое состояние `MatchGame`, ни
рекорд, ни выбранные/найденные пары от времени не зависят.

### 2.2. Как `_ticker` связан с `setState`

`_startTimer` (первый тап по плитке) создаёт `Timer.periodic(100 мс)`, колбэк
которого безусловно вызывает `setState` экрана. `setState` помечает
`_MatchScreenState` грязным → `build` собирает **новый** экземпляр всего
поддерева (`PopScope` → `Scaffold` → `StudyScene` → …). Элементы, чьи `Widget`
не `const`, получают новый экземпляр и перестраиваются. Отсюда 394
перестроенных элемента на тик — ровно та же работа, что и при тапе
(измерено: кадр тапа и кадр тика дают одинаковые 394/394).

### 2.3. `fitFontSize`: где, сколько раз, сколько `TextPainter`

- Вызывается ровно в одном месте — в builder'е `LayoutBuilder` сетки
  (`match_screen.dart:424`), безусловно, один раз на каждый прогон builder'а.
- `LayoutBuilder` перестраивает builder при обновлении своего `Widget` от
  родителя — то есть на каждом rebuild `_buildGame` (подтверждено: экземпляр
  `GridView`, создаваемый в том же builder'е сразу после `fitFontSize`,
  менялся 11 раз за 10 тиков — 1 начальный + 10 тиковых). Соответствие 1:1
  позволяет считать вызовы `fitFontSize` без правок production-кода.
- Внутри — цикл `14 → 10,5` шагом 0,5, на каждом шаге **один**
  `TextPainter(...)..layout()`; при результате 10,5 — 7 раскладок
  (`match_grid.dart:115-143`). В сценарии 360×800 @150 % + OpenDyslexic слово
  «Определение» не влезает и кегль опускается до минимума 10,5 → **7**
  `TextPainter.layout` на вызов.
- Прочие `TextPainter`: обычная текстовая раскладка `RenderParagraph`
  (кешируется в рендер-объекте и не повторяется, если текст/ограничения/
  `TextScaler` не менялись) — на тике пересоздавалась именно потому, что
  пересобирались `CardText`/`InlineLatexText`.

### 2.4. Какие части UI действительно зависят от тика

| Часть | Зависит от `_elapsedMs`? |
|---|---|
| Плашка «Время» в `_MatchStats` | **да** |
| Плашки «Пары», «Ходов», «Лучшее» | нет |
| Плитки, выбор, ошибка, встряхивание | нет |
| Прогресс/ходы (`MatchGame.moves`, `matched`) | нет |
| Экран завершения (время/рекорд) | да, но он статичен после завершения (тик отменён) |
| `_scheduleClamp`, `ScrollController` | нет (но вызывались из builder'а сетки) |
| `Stopwatch`, `Timer.periodic(100 мс)`, `MatchBestStore` | нет |

### 2.5. Существующие оптимизации (до RM-14)

- `_clampScheduled` — не более одного post-frame клампа на кадр.
- `AppTypography.tabularFigures` в подписи плашки — цифры фиксированной ширины.
- `CardText`/`InlineLatexText` не кэшируют разметку; кэша `tileFontSize` нет.
- `_ShakeTile` — `AnimatedBuilder` с готовым `child` (анимация не пересобирает
  плитку), но это не спасало от родительского `setState`.

### 2.6. Карта реализации и план

| Компонент | Текущая работа | Частота вызова | Измеренный эффект | План |
|---|---|---|---|---|
| `_ticker` (`Timer.periodic(100 мс)`) | `setState` всего `State` → перестройка 394 элементов | 10/с | кадр тика: ≈7,2 мс в `flutter_test`, `build` p90 1734 µs в profile | **заменить на `ValueNotifier`** |
| `_MatchStats` (весь `Wrap`, 4 плашки) | перестройка 4 `_MatchStat` | 10/с | входит в 394 (`_MatchStats=1`, `_MatchStat=4`, `Text=4`) | **слушать only-time listenable одной плашкой** |
| `MatchGridMetrics.fitFontSize` | `longestWord` + до 7 `TextPainter.layout` | 10/с | 60–78 µs/вызов (≈1 % кадра); 10 вызовов/с | **не вызывать на тике** (следствие изоляции) |
| `GridView.builder` + `visible` список | пересоздание делегата и `itemBuilder` | 10/с | `GridView=1`/тик | не перестраивать |
| `_ShakeTile`/`AnimatedContainer`/`CardText`/`InlineLatexText` (10 видимых) | перестройка | 10/с | основная часть 394 | не перестраивать |
| `_scheduleClamp()` | post-frame callback + чтение позиции | 10/с | по одному callback на тик | исчезает вместе с rebuild сетки |
| `_select` / `_restart` / завершение | `setState` (реальные изменения) | по событию | 394–395 элементов на тап — норма | **оставить** |
| `_elapsedMs` | простое поле `int` | — | — | заменено на `ValueNotifier<int>` |

### 2.7. Какие тесты покрывали таймер, rebuild и геометрию до RM-14

| Область | Существующие тесты | Что покрыто / чего не было |
|---|---|---|
| Таймер | `match_session_contract_test.dart`, группа «SM-012 · таймер» (3): «rebuild не пересоздаёт часы», «возврат из фона пересчитывает реальное время», «тики без реального времени не накручивают секундомер»; `match_mode_redesign_test.dart`: «тик отменяется при уничтожении/завершении/выходе», «время идёт с первого тапа и замирает на завершении», «на завершении время не тикает» | семантика времени покрыта **поведенчески**; стоимости работы тика не проверялось |
| Rebuild | `match_session_contract_test.dart`: «результат сохраняется один раз; rebuild не пишет снова» (rebuild через resize) | проверяется **отсутствие побочных записей**, а не объём работы; счётчика перестроений не было |
| Геометрия и кегль | `test/unit/ui/match_grid_test.dart` (10): колонки, высота 128…170, аспект, `paddingFor`, `longestWord`, `fitFontSize` на Inter/OpenDyslexic; `match_mode_redesign_test.dart` (32): 360/390/430/800/1280, две колонки, строки и целые слова, `takeException`, скролл/кламп; `study_mode_latex_test.dart`: формула в плитке не обрезается | геометрия покрыта хорошо; комбинаций 320 и 1536 **не было** (TG-11/TG-10) |
| Профиль | — | «сколько раз пересчитывается плитка за тик» и профильного теста не было (подтверждено BATCHING_AUDIT §2.3) |

Пробел покрытия (отсутствие счётчика работы на тик) закрыт RED-тестами §5;
пробел адаптивности (320/1536) — тестами §9.

---

## 3. Profiling baseline: методика

### 3.1. Среда и режимы

| Что | Значение |
|---|---|
| ОС / устройство | Windows 11 (сборка 26300.9974), Windows desktop, GPU-композиция |
| Flutter / Dart | Flutter 3.47.9 (stable, FVM), Dart 3.13.7 |
| Режим A (счётчики) | `fvm flutter test` — debug/JIT, `AutomatedTestWidgetsFlutterBinding`, детерминированный fake-async |
| Режим B (кадры) | `fvm flutter drive --profile -d windows` — AOT profile, реальные `FrameTiming` движка |
| Шрифты | Inter/Manrope/OpenDyslexic загружены из `assets/fonts` (реальные метрики, не тестовый шрифт 1 em) |

### 3.2. Сценарий

Match («Подбор пар»), 6 пар, тексты «Понятие N» / «Определение N» (самое
длинное слово — «Определение»), 12 плиток, **360 × 800 @150 % + OpenDyslexic** —
худший случай из аудита. Таймер запускается первым тапом по плитке, дальше
идут только тики по 100 мс.

### 3.3. Инструменты и повторения

- **Счётчики перестроений**: публичный debug-хук Flutter
  `debugOnRebuildDirtyWidget` (`package:flutter/src/widgets/debug.dart`,
  экспортируется `widgets.dart`) — сообщает о каждом грязном виджете,
  построенном в кадре. Production-код не менялся; в release вызов отсутствует
  вместе с `assert`. 10 тиков на замер, отдельно кадр тапа и пустой кадр.
- **Счётчики «вызовов измерения текста»**: экземпляр `GridView`, создаваемый в
  том же `LayoutBuilder` сразу после `fitFontSize` (1:1); число
  `TextPainter.layout` выводится из измеренного результирующего кегля по
  детерминированному циклу `fitFontSize` (14 → 10,5 шагом 0,5) и перепроверено
  микробенчмарком функции.
- **Стоимость `fitFontSize`**: микробенчмарк 5000 вызовов в тех же условиях.
- **Wall-clock кадра** (`flutter_test`): 5 серий по 300 кадров, отдельно
  «пустой» кадр и кадр с тиком; медиана/среднее/разброс.
- **Реальные кадры** (profile): `addTimingsCallback`, окно простоя 3 с и окно
  идущего таймера 4 с, `buildDuration`/`rasterDuration` по фазам кадра.

### 3.4. Ограничения методики

- Полноценный CPU-sampling (DevTools CPU profiler) и timeline с raster-тредом
  на мобильном устройстве недоступны: в окружении нет Android/iOS-устройства,
  а Windows desktop не воспроизводит мобильный GPU. Поэтому:
  - `flutter_test`-числа — debug/JIT, они не равны release; они валидны как
    **сравнение до/после** и как счётчики работы;
  - реальные `FrameTiming` сняты в **profile**-режиме на Windows desktop —
    это AOT и настоящие кадры, но не мобильный экран.
- Абсолютный порог «jank» не задавался: требования проекта такого порога не
  содержат. Вывод о риске делается по соотношению работы тика и бюджета кадра.

---

## 4. Результаты ДО оптимизации

Сценарий: 360×800 @150 % + OpenDyslexic, 12 плиток, 10 тиков.

### 4.1. Работа на тик (`flutter_test`, счётчики)

| Метрика | Значение |
|---|---|
| Перестроенных элементов на тик | **394** (среднее по 10 тикам; кадр тапа — те же 394) |
| Из них: `GridView` (→ `fitFontSize`) | **1** |
| `_ShakeTile` | 10 |
| `AnimatedContainer` / `CardText` / `InlineLatexText` | 10 / 10 / 10 |
| `_MatchStats` / `_MatchStat` | 1 / 4 |
| `Text` / `DefaultTextStyle` / `Builder` | 15 / 15 / 14 |
| Топ перестроений (по типам) | `Text=15, DefaultTextStyle=15, Builder=14, Material=13, NotificationListener<LayoutChangedNotification>=13, AnimatedDefaultTextStyle=13, RawGestureDetector=12, Actions=12, _ActionsScope=12, _ShapeBorderPaint=12, DefaultSelectionStyle=12, KeyedSubtree=11` |
| Вызовов `fitFontSize` на тик | **1** |
| `TextPainter.layout` на тик | **7** (кегль 10,5 — минимум) |
| Перестроений на пустом кадре (контроль) | 0 |

### 4.2. Стоимость кадра, `flutter_test` (5 × 300 кадров)

| Метрика, µs/кадр | Пустой кадр | Кадр тика | Δ |
|---|---|---|---|
| mean | 32,4 | **7246,7** | **7214,2** |
| median | 32,5 | 6560,1 | — |
| min…max по сериям | 27,5…38,1 | 5468,1…11003,0 | — |

Стоимость одного вызова `fitFontSize` (микробенчмарк, 5000 итераций):
mean **71,1 µs**, median **60,0 µs**. То есть `fitFontSize` — только ≈1 % кадра
тика; остальное — перестройка 394 элементов и повторная раскладка/перерисовка
12 плиток. **Гипотеза аудита о `fitFontSize` как главном узком месте
подтвердилась лишь частично**; подтверждённая причина — полный rebuild экрана
на каждом тике (что и является механизмом F-12).

### 4.3. Реальные кадры, profile/AOT, Windows desktop

| Метрика, µs | Простой (3 с) | Тик идёт (4 с) |
|---|---|---|
| кадров | 136 | 186 |
| `build` p50 / p90 / p99 / max | 146 / 170 / 232 / 360 | 155 / **1734** / **2209** / **2677** |
| `raster` p50 / p99 / max | 1204 / 1999 / 3805 | 1212 / **4195** / 7602 |

На кадрах тика `build`-фаза вырастает в ≈10–12 раз и на p90/p99 занимает
≈1,7–2,2 мс — это реальная измеримая цена обновления одного числа, а не
«теоретический jank». На 60 Гц тик приходит в каждом 6-м кадре, то есть
лишние 1,7–2,2 мс появлялись на каждом 6-м кадре постоянно.

---

## 5. RED: тесты до оптимизации

Файл `test/widget/study/match_ticker_isolation_test.dart` (новый). Типы тестов
разделены явно.

| Тест | Тип | Что проверяет | До оптимизации |
|---|---|---|---|
| `тик обновляет время, но не трогает плитки и статистику` | **RED** (счётчик перестроений) | за 5 тиков: `GridView=0`, `_ShakeTile=0`, `CardText=0`, `InlineLatexText=0`, `_MatchStats=0`; время обновилось | **FAIL**: `Expected: <0> Actual: <5>` (пять тиков — пять пересборок сетки) |
| `10 тиков создают одно представление сетки (кегль один раз)` | **RED** (счётчик `fitFontSize`) | за 10 тиков представление сетки создано 1 раз → `fitFontSize` вызван 0 раз; кегль не изменился | **FAIL**: `Expected: <1> Actual: <11>` |
| `150 % + OpenDyslexic: кегль и переносы те же после тиков` | **RED** (счётчик) + characterization (геометрия/переносы) | в худшем сценарии `fitFontSize` делает >1 `TextPainter.layout`, но на тике `GridView=0`, геометрия, кегль и строки неизменны | **FAIL**: `Expected: <0> Actual: <5>` (геометрическая часть не дошла до проверки) |
| `окно и TextScaler пересчитывают геометрию заново` | **guard инвалидации** (зелёный до/после) | смена `TextScaler` 100 %↔150 % меняет кегль 14↔10,5; окно 800×600 даёт 4 колонки и колонку 768; resize не сбрасывает часы; тик после resize обновляет время | PASS |

Точные выводы RED (`fvm flutter test --no-pub
test/widget/study/match_ticker_isolation_test.dart`, exit code 1):

```
Expected: <0>  Actual: <5>     // сетка пересоздавалась на каждом тике — вместе с ней fitFontSize
Expected: <1>  Actual: <11>    // за 10 тиков представление сетки создано 11 раз
Expected: <0>  Actual: <5>     // 150 % + OpenDyslexic: тик пересчитывал кегль
00:01 +1 -3: Some tests failed.
```

RED подтверждён **без правок production-кода** и без искусственного падения:
тесты падают на реальном дефекте (`setState` всего экрана), а не на
несуществующем API.

Дополнительно (вне RED): `test/widget/study/match_adaptive_test.dart` (TG-10/
TG-11, 6 тестов) был **зелёным на исходном коде** — на 320×720 и 1536×1152
реального overflow/недоступности плиток нет. Это characterization-тесты
покрытия, а не RED; они закрывают пробелы TG и поймают будущую регрессию
адаптивности.

---

## 6. GREEN: минимальная оптимизация

Один production-файл: `lib/ui/study/match_screen.dart`.

1. **Часто меняющееся состояние отделено от сцены.** `int _elapsedMs` заменён
   на `final ValueNotifier<int> _elapsed`. Тик теперь делает
   `_elapsed.value = _stopwatch.elapsedMilliseconds` и **не** вызывает
   `setState`.
2. **Блок статистики не перестраивается на тике.** `_MatchStats` принимает
   `ValueNotifier<int> elapsed`; подпись «Время» собирается
   `ValueListenableBuilder<int>`, который перестраивает только `_MatchStat` с
   ключом `match-timer`. Пары/ходы/лучшее приходят строками и перестраиваются
   только по реальным событиям (тап, новый рекорд, resize).
3. **Следствие: `fitFontSize` не вызывается на тике.** Сетка (и её
   `LayoutBuilder`, и `_scheduleClamp`) живёт вне затронутого поддерева, поэтому
   ни кегль, ни геометрия плиток тиком не пересчитываются.
4. **Кэш не добавлялся.** Один вызов `fitFontSize` на реальное изменение (тап,
   resize, `TextScaler`) стоит 60–78 µs (≈0,4–0,5 % кадра) — кэш дал бы
   неразличимый выигрыш и добавил риск устаревшей геометрии. Это ровно вариант
   «ограничить область `setState`» из предпочтительного порядка задачи.
5. **Форматирование вынесено на верхний уровень**
   (`_formatMatchDuration(AppLocalizations, int)`): подпись таймера собирает
   `ValueListenableBuilder` на своём `context`; завершение и «Лучшее»
   по-прежнему используют `_formatValue`.

Контракт SM-012 (`IMPLEMENTATION_07_MATCH.md` §6) уже был сформулирован как
«**отображение** обновляет `Timer.periodic(100 мс)`, читая
`stopwatch.elapsedMilliseconds`»; RM-14 приводит реализацию в точное
соответствие с этой формулировкой — интервал и семантика времени те же, но
перестраивается только отображение.

### Что осталось неизменным

- `Stopwatch` + `Timer.periodic(100 мс)` — интервал обновления отображения
  времени, семантика «время с первого тапа», остановка на завершении/выходе.
  Тик по-прежнему 10 раз в секунду обновляет **отображение** времени.
- Правила Match: 6 пар, 12 плиток, идентичность пары (`cardId` + сторона),
  `MatchGame.build`/`select`/`clearMismatch`, seed.
- Рекорд `MatchBestStore.saveIfBetter`, «Ещё раз», «Готово», haptics,
  встряхивание несовпавшей пары, анимация выбора.
- Ключи (`match-timer`, `match-progress`, `match-moves`, `match-best`,
  `match-grid`, `match-tile-*`, `match-completed*`, `match-restart`,
  `match-done`), семантика (`Semantics(button, selected, label)`), ARB-строки.
- RM-10: `_reloadGame` по-прежнему показывает `ReviewLoadErrorView` при ошибке,
  «Повторить» вызывает `_load`.
- Ничего не пишется в FSRS/`review_logs`; `_elapsed` не влияет на игру.

---

## 7. Кэш и его инвалидация

Кэш **не добавлен** — по измерениям он не нужен (§4.2, §6 п. 4). Поэтому
инвалидация обсуждается как контракт на будущее и как защита тестом:

| Фактор, влияющий на `fitFontSize` | Учитывается сейчас | Защита |
|---|---|---|
| тексты плиток (включая найденные пары → `visible`) | да, аргумент `texts` | rebuild по тапу; RED-тест «10 тиков — одно представление» |
| ширина плитки (columns, `contentWidth`, `gap`) | да, `maxWidth` | guard-тест: 800×600 → 4 колонки, колонка 768 |
| размер/начертание шрифта (`AppTypography.deckButtonMd`) | да, `style` | тесты `match_grid_test` (Inter/OpenDyslexic) |
| `TextScaler` | да, `textScaler` | guard-тест: 100 %↔150 % меняет кегль 14↔10,5 и обратно |
| локаль (формат единиц/запятая) | да, форматирование на `context` | `l10n.matchTimeSeconds/DurationSeconds`; ARB-guard |
| тема / шрифт дислексии | да, через `AppTypography`/`Theme` | тест «150 % + OpenDyslexic» |
| состояние игры (matched/selected) | да, через `visible` | rebuild по тапу |

Тест «окно и TextScaler пересчитывают геометрию заново» упал бы, если бы
появился кэш без ключа по `constraints`/`TextScaler` (кегль «залип» бы на 10,5
после возврата на 100 %).

---

## 8. Результаты ПОСЛЕ оптимизации

### 8.1. Работа на тик (`flutter_test`, те же условия)

| Метрика | До | После |
|---|---|---|
| Перестроенных элементов на тик | 394 | **5** (`ValueListenableBuilder`, `_MatchStat`, `Icon`, `Flexible`, `Text`) |
| `GridView` (→ `fitFontSize`) | 1 | **0** |
| `_ShakeTile` / `CardText` / `InlineLatexText` | 10 / 10 / 10 | **0 / 0 / 0** |
| `_MatchStats` | 1 | **0** |
| `Text` | 15 | **1** |
| Вызовов `fitFontSize` | 1 | **0** |
| `TextPainter.layout` (`fitFontSize`) | 7 | **0** |
| Переложено render-объектов на тик | (входило в полный rebuild сетки) | **9**: `RenderFlex=2`, `RenderPositionedBox`, `_RenderLayoutBuilder`, `RenderConstrainedBox`, `RenderWrap`, `RenderDecoratedBox`, `RenderPadding`, `RenderParagraph` |
| Кадр тапа (реальное изменение) | 394 | 395 (не изменился) |
| Пустой кадр | 0 | 0 |

Важно: `_RenderLayoutBuilder` (сетка) в списке есть, но его **builder не
перезапускается** (`GridView=0`), поэтому `fitFontSize` не вызывается; сам
слой сетки не перекладывается (в списке нет `RenderSliverGrid`).

### 8.2. `flutter_test` wall-clock (5 × 300 кадров)

| µs/кадр | До | После |
|---|---|---|
| пустой кадр (mean) | 32,4 | 29,5 |
| кадр тика (mean) | **7246,7** | **1906,5** |
| кадр тика (median) | 6560,1 | 1747,6 |
| Δ (тик − пустой) | 7214,2 | 1877,0 |

Остаток ~1,9 мс — это раскладка 9 render-объектов и перерисовка изменённого
текста в debug-JIT тестовой VM (в profile это ~0,1–0,5 мс, см. ниже); работы
`fitFontSize`/плиток в нём больше нет.

### 8.3. Реальные кадры, profile/AOT, Windows desktop

| Метрика, µs | До: тик идёт | После: тик идёт | Δ |
|---|---|---|---|
| кадров | 186 | 192 | — |
| `build` p50 | 155 | 141 | −9 % |
| `build` p90 | **1734** | **522** | **−70 %** |
| `build` p99 | **2209** | **718** | **−68 %** |
| `build` max | 2677 | 1308 | −51 % |
| `raster` p50 | 1212 | 1070 | −12 % |
| `raster` p99 | **4195** | **2997** | −29 % |
| кадр простоя `build` p90 (контроль) | 170 | 147 | — |

`build` p50 кадра тика вернулся к уровню простоя (141 vs 147 µs): в
большинстве кадров тика нет, а когда он есть, стоимость упала в 3,3 раза по
p90. Остаточный подъём p90/p99 — обновление одного текста и перерисовка сцены;
перестройки игрового поля и подбора кегля в нём нет.

---

## 9. TG-10 / TG-11: какая Match-часть закрыта

Новый файл `test/widget/study/match_adaptive_test.dart`, 6 тестов. Match-часть
закрыта полностью для указанных размеров; остальные режимы **не** трогались.

### TG-11 — 320×720 (Match)

| Тест | Исходный пробел | Почему существующие не покрывают | Регресс, который предотвращает |
|---|---|---|---|
| `320×720 100 %: нет overflow, таймер, тап` | TG-11: Match не покрыт на 320 | `match_mode_redesign_test` начинает с 360; 320 — самый узкий поддерживаемый размер | overflow/обрезка на узком экране |
| `320×720 130 %` … | то же | масштаб 130 % не сочетался с 320 ни в одном Match-тесте | посимвольный разрыв/overflow при 130 % |
| `320×720 150 %` … | то же | 150 % проверялся только на 360/390 | кегль, переносы и hit-test зоны на 138 px плитке |
| `150 %: завершение игры без overflow, «Ещё раз» доступна` | TG-11 + terminal-состояние Match на 320 | завершение проверялось на 390/800/1280, не на 320 | overflow панели итогов/недоступная кнопка |

Что именно проверяется на каждом: `expectNoFlutterError` (нет RenderFlex/
горизонтального overflow), 2 колонки, ширина сетки ≤ окна, таймер
(`match-timer`, `0,0 с`), первая плитка целиком в окне и hit-testable (по лицу
плитки — см. примечание ниже), кегль в 10,5…14, строки текста — целые слова,
≤ 2 строк, тап выбирает плитку (цвет mint) и запускает `Stopwatch`; на
завершении — время, доступные «Ещё раз»/«Готово».

### TG-10 — 1536×1152 (Match)

| Тест | Исходный пробел | Почему существующие не покрывают | Регресс |
|---|---|---|---|
| `1536×1152: нет overflow, колонка 880, таймер, тап` | TG-10: 1536 нет ни в одном тесте | максимум в Match-тестах — 1280×800 | overflow/недоступные плитки на большом окне |
| `1536×1152: завершение игры, время и рекорд видны` | TG-10 + terminal на широком экране | завершение проверялось до 1280 | отсутствие рекорда/кнопок на широком экране |

Проверяется: `expectNoFlutterError`, колонка Study 880, 4–6 колонок, все 12
плиток построены, плитка ≤ 170 и ≥ 140, таймер, hit-test, тап запускает часы,
на завершении — время `0,0 с`, текст рекорда, доступные кнопки, `saves == 1`,
FSRS пуст.

### Что НЕ закрыто

- **TG-10 и TG-11 в целом не закрыты**: completion/constructor/Feed/Study —
  другие режимы, их покрытие остаётся за Пакетом 4 (RM-16). В отчёте и плане
  статус TG не меняется на «закрыт».
- Golden-тестов (TG-14) нет и не добавлялось (осознанно, Linux CI).

Примечание про hit-test: внешний render-объект плитки — `RenderTransform`
анимации встряхивания; Flutter **намеренно** не добавляет `RenderTransform` в
`HitTestResult.path` (`RenderTransform.hitTest` только проксирует детей),
поэтому `expectHitTestable` на `match-tile-N` всегда ложноотрицателен. Тесты
проверяют `match-tile-face-N` (реально получающий событие слой) и **дополняют**
это фактическим тапом, который выбирает плитку.

---

## 10. Регрессия SM-012 и RM-10

| Набор | Тестов | Результат |
|---|---|---|
| `test/widget/study/match_session_contract_test.dart` (SM-012 + RM-10) | 14 | **14/14 passed** |
| `test/widget/study/match_mode_redesign_test.dart` (CF-17) | 32 | **32/32 passed** |
| `test/unit/ui/match_grid_test.dart` (чистая геометрия) | 10 | **10/10 passed** |
| `test/widget/study/match_ticker_isolation_test.dart` (RM-14) | 4 | **4/4 passed** |
| `test/widget/study/match_adaptive_test.dart` (TG-10/11) | 6 | **6/6 passed** |
| `test/integration/match_session_flow_test.dart` | 3 | **3/3 passed** |
| Match/Study-соседи: `match_game_test`, `match_game_pairs_test`, `match_and_true_false_test`, `study_modes_test`, `study_mode_latex_test`, `study_frame_test`, `study_action_dock_test` | 88 | **88/88 passed** (в одном прогоне с `match_session_flow_test` — 91 passed) |

Отдельно подтверждено (без ослабления существующих тестов):

- **SM-012:** suspended не появляется на поле и в листе режимов; одинаковый
  текст не засчитывает чужую пару (идентичность — `cardId`); результат
  сохраняется один раз, rebuild не пишет повторно; таймер не пересоздаётся;
  «Ещё раз» создаёт независимую игру. Все тесты зелёные, ключи/тексты ARB не
  менялись.
- **RM-10 / F-05:** `_reloadGame` при ошибке показывает `ReviewLoadErrorView`,
  «Повторить» перечитывает колоду, рекорд не дублируется, необработанной
  async-ошибки нет.

---

## 11. Полный офлайн-прогон

Команда: `fvm flutter test --no-pub --exclude-tags golden,live`.

| Прогон | Результат | Exit code |
|---|---|---|
| Полный офлайн-suite | **4816 passed + 1 skipped, 0 failed** (9 мин 18 с) | **0** |
| Повторный финальный прогон (после `dart format` и последней правки теста) | **4816 passed + 1 skipped, 0 failed** (8 мин 16 с) — те же числа | **0** |
| База RM-11 (до RM-14) | 4806 passed + 1 skipped | 0 |
| Дельта | **+10** = 4 (RM-14 isolation) + 6 (TG-10/TG-11); ровно новые тесты | — |

Существующие 4806 тестов не ослаблялись и не переписывались. Целевые наборы
пакета перед полным прогоном:

| Набор | Результат |
|---|---|
| Match: `match_session_contract_test`, `match_mode_redesign_test`, `match_grid_test`, `match_ticker_isolation_test`, `match_adaptive_test`, `match_session_flow_test` | **69 passed**, exit 0 |
| Match/Study-соседи (8 файлов, включая `match_game_test`, `match_game_pairs_test`, `study_mode_latex_test`) | **91 passed**, exit 0 |
| Повторный целевой Match-набор после `dart format` | **69 passed**, exit 0 |

Во время полного прогона `lib/`, `test/`, `integration_test/` не изменялись.
Профилирование выполнялось **до** него и отдельно: временные измерения
(§3–§4, §8) не смешиваются с числами unit/widget-тестов.

## 12. Analyzer и форматирование

| Команда | Результат | Exit code |
|---|---|---|
| `fvm flutter analyze --no-pub` (первый полный прогон) | **No issues found!** (67,0 с) | **0** |
| `fvm flutter analyze --no-pub` (повтор после форматирования) | **No issues found!** (8,4 с) | **0** |
| `fvm flutter analyze --no-pub` (финальный, после последней правки теста) | **No issues found!** (6,3 с) | **0** |
| `fvm dart format` по 7 изменённым Dart-файлам | «Formatted 7 files (4 changed)»: `match_harness.dart`, `match_ticker_isolation_test.dart`, `match_adaptive_test.dart`, `measure_match_ticker_test.dart`; без изменений — `match_screen.dart`, `rm14_ticker_profile_test.dart`, `test_driver/integration_test.dart` | 0 |

`// ignore:` не добавлялись, анализ не ослаблялся.

## 13. Изменённые файлы

**Production (1 файл):**

- `lib/ui/study/match_screen.dart` — `_elapsedMs` → `ValueNotifier<int>`
  `_elapsed`; тик без `setState`; `_MatchStats` слушает `ValueListenableBuilder`;
  `_formatMatchDuration` вынесен на верхний уровень; чтение `_elapsed.value` на
  завершении; `dispose` освобождает notifier; doc-комментарий RM-14.

**Тесты (3 файла):**

- `test/widget/study/match_ticker_isolation_test.dart` — новый, 4 теста
  (3 RED + 1 guard инвалидации).
- `test/widget/study/match_adaptive_test.dart` — новый, 6 тестов (TG-10/TG-11,
  Match).
- `test/helpers/match_harness.dart` — новый общий harness экрана Match для двух
  новых файлов (экран, шрифты, `builtTileIndices`, `gridColumns`,
  `tileFontSize`, `fitLayoutsForSize`, `textLines`, `textLineCount`).

**Измерение (3 Dart-файла вне `test/` — `flutter test` их не подхватывает — + 2 лога):**

- `tool/rm14/measure_match_ticker_test.dart` — воспроизводимое измерение работы
  тика (счётчики перестроений/раскладок/`fitFontSize`, wall-clock, микробенчмарк).
- `test_driver/integration_test.dart` — стандартный driver для `flutter drive`.
- `integration_test/rm14_ticker_profile_test.dart` — реальные `FrameTiming`
  (profile, Windows desktop).
- `tool/rm14/profile_before.log`, `tool/rm14/profile_after.log` — сокращённые
  строки замеров (доказательство §4.3/§8.3).

**Документы:** этот отчёт, `FINAL_REMEDIATION_PLAN.md` (RM-14 → закрыт, ссылка;
RM-16 не закрыт), `journal/STATE.md`.

Не менялись: `SPEC.md`, `AGENTS.md`, ADR (ADR-033/ADR-032 не правились),
`lib/ui/study/match_grid.dart`, `MatchGame`, `MatchBestStore`, ARB, схема БД.

---

## 14. Git-состояние до и после

| Метрика | До RM-14 | После RM-14 |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b` | `main` / `c00a46b` (**не менялся**) |
| Porcelain entries | 520 | **526** |
| Из них modified | 122 | 122 (те же файлы; `match_screen.dart` уже был M) |
| Staged | **0** | **0** (`git diff --cached` пуст) |
| Untracked | 398 | **404** |
| Удалено/revert | — | 0 |
| `git diff --stat` | 122 files, 19558(+), 5775(−) | 122 files, **19678(+)**, **5793(−)** |

Дельта +6 untracked — ровно новые артефакты пакета:
`test/helpers/match_harness.dart`, `test/widget/study/match_ticker_isolation_test.dart`,
`test/widget/study/match_adaptive_test.dart`, `tool/rm14/` (measure + 2 log),
`test_driver/`, `integration_test/rm14_ticker_profile_test.dart`.
Документы (`Redesign/session_modes_audit/final/`, `journal/STATE.md`) лежат в
уже существующих untracked/modified путях и счётчик не меняют.

`git diff` по `lib/ui/study/match_screen.dart` показывает **598(+)/264(−)** —
это diff против `c00a46b`, то есть он включает более ранние hunks
REDESIGN-17 (CF-17) и RM-10. Собственный вклад RM-14 разложен точно:
`match_screen.dart` **+52/−18** (чистый прирост 34 строки, 837 → 871) и
`journal/STATE.md` **+68** (запись RM-14) — итого ровно +120/−18 к базе.
Документы `Redesign/session_modes_audit/final/` лежат в untracked-каталоге и
в `git diff` не входят. Чужие hunks не переписывались. Запрещённые операции
(reset, clean, stash, массовый checkout/revert, `git add .`, commit/push) не
выполнялись.

---

## 15. Нерешённые вопросы и ограничения

1. **Jank как пользовательское явление не воспроизводился.** Измерена лишняя
   работа (394 перестройки/тик, 7 `TextPainter.layout`/тик, +1,7–2,2 мс `build`
   p90/p99 в profile), но видимых пропусков кадров на Windows desktop не
   наблюдалось. F-12 остаётся INFO: исправлена подтверждённая причина
   избыточной работы, а не доказанный jank.
2. **Полного mobile-профиля нет.** Реальные `FrameTiming` сняты на Windows
   desktop в profile-режиме; мобильный GPU/DPR и thermal-поведение не
   измерялись. Счётчики работы от платформы не зависят, поэтому вывод о
   причине платформенно-нейтрален.
3. **Остаточная стоимость кадра тика** (~0,1–0,5 мс в profile, 9 render-
   объектов) — это раскладка/перерисовка одной текстовой плашки в живой сцене.
   Её можно было бы уменьшить, изолировав блок статистики в отдельный слой
   (`RepaintBoundary`/overlay), но это структурное изменение вне контракта
   F-12; измеренного риска не осталось.
4. **Кэш `tileFontSize` не введён.** Причина — измерения (§4.2): одна
   раскладка на реальное изменение стоит 60–78 µs и происходит только по
   событиям. Если появится сценарий с частой сменой ограничений (например,
   анимируемая ширина), ключ обязан включать тексты, `maxWidth`, `TextStyle`,
   `TextScaler`, локаль и семейство шрифта темы; guard-тест на это уже есть.
5. **TG-10/TG-11 закрыты только для Match.** Остальные режимы — Пакет 4;
   RM-16 не закрыт.
6. **`expectHitTestable` и `RenderTransform`.** В общем helper'е
   `adaptive_harness` проверка по внешнему виджету плитки даёт ложноотрицательный
   результат; в новых тестах используется лицо плитки + фактический тап.
   `adaptive_harness` не менялся (его поведение корректно для других экранов).
