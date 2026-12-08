# REDESIGN-16 · Wave 2 — исправление P2 (CF-04…CF-21)

**Дата:** 2026-12-04 (MSK).
**HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`, ветка `main`.
**Режим:** только P2 из `FIX_PRIORITY_PLAN.md` (Wave 2) и остатки Wave 1,
перечисленные в задании. Wave 3, Practice/Study-переработка, полный редизайн,
цветовая система, массовая чистка ARB — не начинались. Коммитов и push нет;
`git reset`, `git clean` и массовый откат не выполнялись.

---

## 1. Итог

| # | Дефект | Причина | Исправление | Тест (новых) |
|---|---|---|---|---|
| 1 | `CF-04` | `GoRouter` без `errorBuilder` → английская «Page Not Found» и сырой `GoException` | `RouteNotFoundScreen` на русском (Friendly Premium), кнопка «На главную» | `route_not_found_test.dart` (5) |
| 2 | `CF-05` | Ряд чипов в одну строку с горизонтальным скроллом; на 390 видно 2,5 из 5, на 150 % — 1,5; аффорданса нет | На <600 px и при кегле ≥130 % — компактное меню (активный раздел + все 5 полными названиями); на широком — чипы с подсказками прокрутки и минимальным автоподведением | `settings_nav_test.dart` (5) |
| 3 | `CF-06` | `Row` с `Expanded`-заголовком и нефлексибельными числами: заголовку оставалось ~80 px | `Wrap`: заголовок, счётчик и процент переносятся целыми блоками | `deck_progress_test.dart` (5) |
| 4 | `CF-08` | `Row` с `Expanded`-заголовком и счётчиком, съедавшим половину строки; `maxLines: 2` + ellipsis | `GenerationSectionLabel` на `Wrap`: заголовок без ellipsis, счётчик — рядом или ниже | `generation_section_label_test.dart` (5) |
| 5 | `CF-09` | Бейдж типа в `Expanded` сжимался | Исправлено в Wave 1 (`wrapLabel` + отдельная строка `Wrap`); Wave 2 закрепил тестом и скриншотом | `generation_preview_header_test.dart` (кейс CF-09) |
| 6 | `CF-10` | AppBar режет title; `Expanded`-подпись «Изображение 1» сжимается в 0; баннер авто-изображений переполняется | Короткий title на телефоне; строка изображения — `Wrap`; баннер — `LayoutBuilder` (кнопка под текстом при узком экране/крупном кегле) | `generation_preview_header_test.dart` (5) |
| 7 | `CF-11` | 2 узкие KPI-колонки при 150 %: слова рвутся, плитки разной высоты | Одна колонка на телефоне при кегле ≥130 %; ряды на `IntrinsicHeight` выравнивают высоты | `statistics_kpi_layout_test.dart` (5) |
| 8 | `CF-12` | художник рисует подпись месяца по `column*step`, не зная видимой зоны прокрутки | Подпись сдвигается внутрь видимой зоны/скрывается, если вне её; учтён `reverse` и `maxScrollExtent` | `statistics_charts_test.dart` (+5), golden | 
| 9 | `CF-13` | Дата и кнопка «Восстановить» делили строку при пороге 260 px; дата `maxLines: 1` + ellipsis | Порог 360 px с учётом кегля; дата переносится, не сокращается | `archive_date_test.dart` (4) |
| 10 | `CF-14` | Условие `_isLong` = `text.length > 160`, независимо от фактического переполнения | Показ ссылки только при `_overflow` (реальная прокрутка `FeedTextBlock`) | `feed_read_full_test.dart` (5) |
| 11 | `CF-15` | ARB обещал «прогноз интервала», убранный ADR-045 | «…вопрос, ответ и четыре оценки» | `deck_modes_sheet_text_test.dart` (1) |
| 12 | `CF-18` | Действия в конце прокручиваемого итога уходили под сгиб 800×600 | `AppActionBar` снизу, итог — `Expanded` + прокрутка | `study_results_cta_test.dart` (2) |
| 13 | `CF-21` | По аудиту панель перекрывала контент | **Не воспроизведено:** `Scaffold.bottomNavigationBar` уже исключает тело; добавлен регрессионный тест, код не менялся | `generation_bottom_panel_test.dart` (2) |

Всего добавлено **49 регрессионных тестов** (3825 → 3874 passed). Продуктовых
правок — 15 файлов (из них 2 новых: экран 404 и заголовок секции). Изменения
REDESIGN-04…15 в рабочем дереве сохранены.

---

## 2. Защита рабочего дерева

1. **HEAD зафиксирован:** `c00a46bfd1d04c0acf02c38fde4c18b153545098` —
   `evidence/git-head.txt`, `evidence/git-head-final.txt`.
2. **`git status --short` до начала:** 56 отслеживаемых модификаций
   (`AGENTS.md`, `docs/`, `journal/`, `pubspec.yaml`, `lib/`, `test/`,
   `review_*`) + неотслеживаемые результаты REDESIGN-04…14. Снимок:
   `evidence/git-status-before.txt`, полный diff —
   `evidence/worktree-before.diff`, список untracked — `evidence/untracked-before.txt`.
3. **Сохранение состояния:** копия `worktree.diff` (466 КБ), `status`, `HEAD`,
   `git ls-files --others`. Никаких reset/clean/stash; правки накладывались
   поверх существующего дерева.
4. **Файлы Wave 2** (точный список): `lib/l10n/app_ru.arb` (+2 сгенерированных
   `app_localizations*.dart`), `lib/ui/router/app_router.dart` +
   `route_not_found_screen.dart` (новый), `lib/ui/settings/settings_screen.dart`,
   `lib/ui/decks/deck_screen.dart`, `lib/ui/decks/deck_card_tile.dart`,
   `lib/ui/statistics/statistics_screen.dart`,
   `lib/ui/statistics/statistics_charts.dart`,
   `lib/ui/generation/generation_section_label.dart` (новый),
   `lib/ui/generation/generation_screen.dart`,
   `lib/ui/generation/generation_preview_screen.dart`,
   `lib/ui/review/feed/feed_card_view.dart`,
   `lib/ui/study/study_session_chrome.dart`; тесты и audit-харнесс.
5. **Не тронуто:** FSRS, `review_logs`, схема БД, маршруты (кроме
   `errorBuilder`), движки сессий, Practice, Study-режимы целиком, генерация
   данных, `ClassicStudyCard`, док оценок, анимация переворота. Практика/Study
   не переводились на другие каркасы (это Wave 3).

---

## 3. Дефекты: причина → правка → тесты → скриншоты

### CF-04 — русская страница неизвестного маршрута

**Причина.** `createAppRouter` не задавал `errorBuilder`; GoRouter показывал
свой английский экран «Page Not Found», текст `GoException: no routes for
location: …` и кнопку `Home`.

**Правка.** Новый `RouteNotFoundScreen` (`lib/ui/router/route_not_found_screen.dart`):
`AppEmptyState` в `Scaffold`/`SafeArea`, иконка, заголовок ARB
`routeNotFoundTitle` («Страница не найдена»), пояснение
`routeNotFoundMessage` (что случилось и что делать), кнопка
`routeNotFoundHomeAction` («На главную») → `context.go('/')`. Сам маршрут и
исключение не выводятся. `errorBuilder` подключён в `createAppRouter`, поэтому
покрыты и top-level, и вложенные неизвестные адреса.

**Тесты.** `test/widget/navigation/route_not_found_test.dart` (5): неизвестный
top-level, неизвестный вложенный, переход на главную, действующие маршруты
(`/`, `/settings`, `/statistics`), 360×800/150 %. Красная фаза: 4 из 5 падали
(`Found 0 widgets with type "RouteNotFoundScreen"`).

**Скриншоты.** `CF-04/before/unknown_route_390x844.png` (аудит),
`CF-04/after/unknown_route_390x844.png`, `…_360x800_text150.png`.

### CF-05 — навигация настроек

**Причина.** Ряд `ChoiceChip` в одну строку с горизонтальным скроллом без
явного аффорданса: на 390 px видны 2,5 из 5 разделов, на 150 % — 1,5; край
чипа обрезан, «Доступность», «ИИ и модели», «О приложении» вне экрана.

**Правка.** Адаптивная навигация в `settings_screen.dart`:
* **< 600 px или системный кегль ≥ 130 %** — компактное меню `MenuAnchor`:
  кнопка показывает активный раздел (иконка + полное название + шеврон), по
  нажатию открываются все пять разделов с полными названиями и иконками.
  Высота закреплённой панели не изменилась; подписи не сокращаются и не
  уменьшаются.
* **Широкий экран** — прежний ряд чипов; если он не помещается, у края
  появляется затухание + кнопка-стрелка с подсказкой (`settingsNavPrevious`/
  `settingsNavNext`), а активная вкладка минимально подводится в видимую зону
  (не дёргает ряд, если вкладка уже видна).

Состояние выбранного раздела сохранено (тот же `_activeSection`, scroll-spy,
`_scrollTo`); D22-тест обновлён: убран лишний `ensureVisible` для чипа в
pinned-заголовке — он прокручивал страницу до низа из-за вложенного
горизонтального viewport, после чего ряд законно уезжал к последнему разделу.

**Тесты.** `settings_nav_test.dart` (5): меню и полные названия, выбор
раздела + активная подпись, слежение за прокруткой, 360×800/150 %, широкий
экран — чипы. Красная фаза (компактное меню отключено): 4 падения
`Found 0 widgets with key 'settings-nav-menu'` — `evidence/red-cf05.txt`.

**Скриншоты.** `CF-05/before/settings_390x844_text100.png`,
`…_text150.png`; `CF-05/after/settings_390x844_text100.png`, `…_menu.png`,
`settings_360x800_text150.png`, `…_menu.png`.

### CF-06 — блок «Прогресс изучения»

**Причина.** `Row(Expanded(title), Text(counts), Text(percent))`: при 150 %
две правые величины занимали почти всю строку, заголовку оставалось ~80 px —
«Прогресс изучения» ломался на «Прогр / есс из / учени / я».

**Правка.** Заголовок, «36 из 48 изучено» и «75 %» — независимые элементы
`Wrap` с `crossAxisAlignment: center`; при нехватке ширины переносятся целыми
блоками. Ширина и высота панели не фиксируются, кегль не уменьшается.

**Тесты.** `deck_progress_test.dart` (5): 390/150, 360/150, 430/130, 390/100,
нулевые значения. Красная фаза: `RenderFlex overflowed by 98 pixels` и высота
заголовка 560 px вместо ≤71 px.

**Скриншоты.** `CF-06/before/deck_390x844_text150.png`;
`CF-06/after/deck_390x844_text150.png`, `deck_360x800_text150.png`.

### CF-08 — заголовок «1. Загрузка исходных материалов»

**Причина.** `Row(Expanded(Text(maxLines: 2, ellipsis)), Text(«Прикреплено
файлов: N»))`: счётчик занимал половину строки, заголовку не хватало двух
строк → ellipsis.

**Правка.** `_GenSectionLabel` вынесен в публичный
`GenerationSectionLabel` (`lib/ui/generation/generation_section_label.dart`) и
переведён на `Wrap`: заголовок без `maxLines`/ellipsis переносится по словам,
счётчик встаёт рядом (широкий экран) или под ним (телефон/крупный кегль).
Форма генерации и её структура не менялись.

**Тесты.** `generation_section_label_test.dart` (5): 390 с файлом, 360/150,
390/130, 430/150, 1280 (счётчик в строке). Красная фаза: `didExceedMaxLines
== true` во всех четырёх узких кейсах.

**Скриншоты.** `CF-08/before/generation_390x844_document.png`;
`CF-08/after/generation_390x844_document.png`,
`generation_360x800_text150_document.png`.

### CF-09 / CF-10 — предпросмотр карточек

**CF-09.** Бейдж типа карточки уже исправлен в Wave 1 (intrinsic-чип в
отдельной строке метаданных, `AppStatusChip.wrapLabel`). Wave 2 добавил
отдельный регрессионный кейс на 390×844 и скриншот: «Обычная» читается
целиком.

**CF-10 — причины и правки:**
1. **Заголовок AppBar** режется (`TextOverflow.ellipsis` внутри AppBar).
   На экранах уже 600 px — короткая форма ARB `generationPreviewTitleShort`
   («Предпросмотр»), на широком — полная «Предпросмотр карточек».
2. **Строка «Изображение 1 + Удалить + Заменить»** была `Row` с
   `Expanded`-подписью: при 150 % на 360 px подпись сжималась в 0 px и текст
   шёл по одному символу в столбик. Теперь `Wrap`: подпись сохраняет
   intrinsic-ширину, кнопки переносятся.
3. **Баннер «Изображения подобраны автоматически»** — `Row` с `Expanded`-
   текстом и `TextButton`, переполнение 237 px на 360/150. Теперь
   `LayoutBuilder`: при ширине <480 или кегле ≥130 % кнопка «Убрать все
   изображения» уходит под пояснение, текст получает всю ширину.

**Тесты.** `generation_preview_header_test.dart` (5): короткий/полный заголовок,
бейдж CF-09, «Изображение 1» 360/150, баннер 360/150. Красная фаза: отсутствие
короткого title, ширина подписи 0,0 px, `RenderFlex overflowed by 237/131 px`.

**Скриншоты.** `CF-09/before/preview_390x844_text100_type.png` (Wave 1 before),
`CF-09/after/…`; `CF-10/before/preview_390x844_text100_header.png`,
`preview_360x800_text150_image.png`; `CF-10/after/preview_390x844_text100_header.png`,
`preview_360x800_text150_image.png`, `preview_360x800_text150_auto_images.png`.

### CF-11 — KPI статистики при 150 %

**Причина.** На телефоне всегда 2 колонки; иконка-бейдж справа оставляла
подписи ~110 px, и слова длиннее («ПОВТОРЕНИЙ», «ТЕКУЩАЯ») рвались по буквам;
плитки в ряду имели разную высоту.

**Правка.** В `statistics_screen.dart`: при ширине <560 и кегле ≥130 % KPI
строятся в **одну** колонку; на остальных — 2/4 колонки. Плитки собираются
`Row`/`Expanded` внутри `IntrinsicHeight`, поэтому высоты в ряду равны.

**Тесты.** `statistics_kpi_layout_test.dart` (5): 390/150, 360/150, 430/130
(одна колонка, подпись шире самого длинного слова), 390/100 (2 колонки, высоты
равны), 800/600/150. Красная фаза: ширина плитки 171/156/191 px вместо >300.

**Скриншоты.** `CF-11/before/statistics_390x844_text150.png`;
`CF-11/after/statistics_390x844_text150.png`, `statistics_360x800_text150.png`.

### CF-12 — подписи месяцев heatmap

**Причина.** `_HeatmapPainter` рисовал подпись в `column * step`, не зная,
какая часть карты видна. На 390 карта прокручивается (`reverse: true`), левый
край видимой зоны произвольно режет подпись — видно «нг» вместо «янв»/«сен».

**Правка.** `StatisticsHeatmap.clampMonthLabelX` (чистая функция): подпись
целиком вне видимой зоны — не рисуется; частично видимая — сдвигается внутрь
зоны; внутри — остаётся на своей колонке; последняя подпись не выходит за
правый край карты. Состояние прокрутки передаётся художнику через
`ValueNotifier<double>`; при отсутствии размеров (`hasContentDimensions` =
false) берётся полная карта — первый кадр без null-check.

**Тесты.** `test/unit/ui/statistics_charts_test.dart` (+5): сдвиг слева/справа,
скрытие вне зоны, неподвижность внутри, правый край. Красная фаза:
`Expected <120> Actual <100.0>`, `Expected <370> Actual <390.0>`,
`Expected null Actual <60.0>`.

**Скриншоты.** `CF-12/before/statistics_heatmap_390x844.png`;
`CF-12/after/statistics_heatmap_390x844.png` — подписи «авг», «окт», «дек»
целиком.

### CF-13 — дата архивации

**Причина.** Дата и широкая кнопка «Восстановить» делили строку, пока
`inner.maxWidth >= 260`; на 390/100 этого порога не хватало — дате оставалось
~100 px, `maxLines: 1` + ellipsis давали «Архивирована 3…».

**Правка.** В `deck_card_tile.dart`: порог переноса кнопки под дату — 360 px с
учётом системного кегля (`textScaler.scale(360)`); дата больше не
`maxLines: 1` — переносится по словам и показывается целиком.

**Тесты.** `archive_date_test.dart` (4): 390/100, 390/130, 390/150, 360/150.
Красная фаза: `didExceedMaxLines == true` во всех четырёх.

**Скриншоты.** `CF-13/before/archive_390x844.png`;
`CF-13/after/archive_390x844_text100.png`, `…_text150.png`.

### CF-14 — «Читать целиком»

**Причина.** `_isLong` = длина текста >160 символов; ссылка появлялась даже
когда текст полностью помещался, а лист открывал его же.

**Правка.** Условие — только фактическое переполнение `FeedTextBlock`
(`_overflow`, вычисляется по `maxScrollExtent`). Удалён `_isLong` и три
`if (_isLong || _overflow)` (обычная, широкая media и media-раскладки).
Прокрутка/жесты ленты не менялись; если текст скрыт, ссылка обязательна.

**Тесты.** `feed_read_full_test.dart` (5): короткий текст; длинный (>160), но
помещающийся в 1500×1100; не помещающийся (ссылка + лист); 130/150 % на
большой/малой карточке; изменение размера окна. Красная фаза: ссылка найдена
для помещающегося текста (3 падения).

**Скриншоты.** `CF-14/before/feed_390x844_answer.png` (ссылка при помещающемся
тексте); `CF-14/after/feed_answer_fits_390x844.png` (ссылки нет),
`feed_answer_overflow_390x844.png` (ссылка есть).

### CF-15 — описание Classic в листе режимов

**Причина.** ARB `reviewModeClassicSubtitle` обещал «прогноз интервала»,
удалённый в Classic B+ (ADR-045).

**Правка.** Строка → «По расписанию FSRS: вопрос, ответ и четыре оценки»;
сгенерированные локализации обновлены. Лист режимов не менялся.

**Тесты.** `deck_modes_sheet_text_test.dart` (1): лист открывается, подпись
содержит «четыре оценки» и не содержит «прогноз». Красная фаза (старая ARB):
`Expected: contains 'четыре оценки' / Actual: '… прогноз интервала'` —
`evidence/red-cf15.txt`.

**Скриншоты.** `CF-15/before/deck_modes_390x844.png`; `CF-15/after/…`.

### CF-18 — CTA итогов Study

**Причина.** `StudyResultsView` — `Center → SingleChildScrollView → AppPanel`,
действия в конце контента; на 800×600 «Повторить ошибки» уходила под кромку
(y = 631).

**Правка.** `StudyResultsView` стал `Column`: сверху `Expanded` с
прокручиваемым итогом (ширина и центрирование сохранены), снизу — закреплённый
`AppActionBar` с «Повторить ошибки» и «Готово». Список ошибок остался
прокручиваемым (ключ `study-mistakes-list`), действия не двигаются. Четыре
режима не менялись — они возвращают тот же `StudyResultsView`.

**Тесты.** `study_results_cta_test.dart` (2): 800×600 — обе кнопки в границах
и нажимаются; 360/800/150 — список ошибок прокручивается, действия на месте.
Красная фаза: низ кнопки 631 px > 600.

**Скриншоты.** `CF-18/before/test_800x600_results.png`;
`CF-18/after/study_results_800x600.png`, `study_results_360x800_text150.png`.

### CF-21 — панель генерации (не воспроизведено)

`GenerationScreen` использует `Scaffold.bottomNavigationBar`: тело
раскладывается выше панели, `extendBody` не включён. Тест
`generation_bottom_panel_test.dart` (2) проверяет 390×800 и 390/800/150:
последний блок формы и поле «Сколько карточек» заканчиваются выше панели;
overflow нет. Тест зелёный на исходном коде — правка не потребовалась.
Подробно: `evidence/not-reproduced-cf21.md`.

**Скриншоты.** `CF-21/before/generation_390x844_initial.png` (аудит: поле у
сгиба); `CF-21/after/generation_390x800_bottom.png` (контент над панелью).

---

## 4. Изменённые файлы

| Файл | Дефект | Что изменено |
|---|---|---|
| `lib/ui/router/route_not_found_screen.dart` | CF-04 | новый экран 404 |
| `lib/ui/router/app_router.dart` | CF-04 | `errorBuilder` |
| `lib/l10n/app_ru.arb` + 2 generated | CF-04, CF-05, CF-10, CF-15 | новые строки, короткий title, текст Classic |
| `lib/ui/settings/settings_screen.dart` | CF-05 | компактное меню + подсказки прокрутки чипов + автоподведение |
| `lib/ui/decks/deck_screen.dart` | CF-06 | `Wrap` для блока прогресса |
| `lib/ui/decks/deck_card_tile.dart` | CF-13 | порог 360 px, дата без ellipsis |
| `lib/ui/statistics/statistics_screen.dart` | CF-11 | 1 колонка при 130–150 % + `IntrinsicHeight`-ряды |
| `lib/ui/statistics/statistics_charts.dart` | CF-12 | clamping подписей месяцев по видимой зоне |
| `lib/ui/generation/generation_section_label.dart` | CF-08 | новый публичный заголовок на `Wrap` |
| `lib/ui/generation/generation_screen.dart` | CF-08 | использует `GenerationSectionLabel` |
| `lib/ui/generation/generation_preview_screen.dart` | CF-10 | короткий title, `Wrap` изображений, адаптивный баннер |
| `lib/ui/review/feed/feed_card_view.dart` | CF-14 | только `_overflow`, удалён `_isLong` |
| `lib/ui/study/study_session_chrome.dart` | CF-18 | `AppActionBar` + прокручиваемый итог |
| `test/widget/settings/provider_audit_test.dart` | CF-05 | убран лишний `ensureVisible` (D22) |
| 11 новых тестовых файлов + `test/unit/ui/statistics_charts_test.dart` | — | 49 регрессий |
| `tool/audit16/shots_wave2_test.dart`, `tool/audit16/contact_sheet.py` | — | audit-only харнесс |

Новых зависимостей, миграций БД, маршрутов (кроме `errorBuilder`), изменений
FSRS/`review_logs`/движков нет. `dart format` применён только к изменённым
файлам и audit-харнессу; массового форматирования не было.

---

## 5. Проверки

```text
fvm flutter test --no-pub --exclude-tags golden,live
  3874 passed + 1 skipped, exit 0        # базовая линия 3825 + 1; +49
fvm flutter analyze --no-pub
  No issues found! (exit 0)
fvm dart format --set-exit-if-changed lib test integration_test
  0 changed (903 files), exit 0
  (+ tool/audit16: 904 files, 0 changed)
fvm flutter build windows --release --no-pub
  Built build\windows\x64\runner\Release\cardflow.exe (54,5 s)
```

Логи: `evidence/test-full.txt`, `evidence/analyze.txt`,
`evidence/format-check.txt`, `evidence/build-windows.txt`.
Golden/audit-харнесс `tool/audit16/shots_wave2_test.dart` — **14/14 кейсов**,
25 PNG «после»; «до» — реальные рендеры аудита REDESIGN-14/Wave 1 (15 PNG).
Контактные листы — `Redesign/audit/fixes/wave2/<CF>/contact_sheet.png` и общий
`Redesign/audit/fixes/wave2/contact_sheet.png`; манифест —
`evidence/screenshots_manifest.tsv`.

---

## 6. Скриншоты

```text
Redesign/audit/fixes/wave2/
├── contact_sheet.png                  # 13 ключевых пар «до/после»
├── CF-04/ … CF-21/                    # before/ (аудит) + after/ (Wave 2)
│   └── contact_sheet.png              # лист по дефекту
└── evidence/                          # HEAD, status, diff, логи, red-phase,
                                       # not-reproduced, манифест PNG
```

«После» снято реальным Flutter-рендером (`--update-goldens`, DPR 2 на
телефонах, 1 на 800×600/1280) с реальными шрифтами Inter/Manrope/MaterialIcons/
KaTeX; кейсы — 360/390/430 при 100/130/150 %, 800×600, 1280×800.

---

## 7. Оставшиеся ограничения и непроверенные сценарии

1. **CF-05, компактное меню:** подписи разделов фиксированы и при 150 %
   помещаются в кнопку; при гипотетическом переводе на другой язык/очень
   длинном названии кнопка может потребовать многоточия (сейчас его нет — в
   русском не возникает).
2. **CF-12:** подпись, частично видимая на краю, сдвигается к краю (до ~30 px
   от своей колонки); при быстрой прокрутке подписи «догоняют» кадр. Это
   сознательный компромисс: полная буква важнее пиксельной точности.
3. **CF-14:** `FeedTextBlock` определяет переполнение после кадра; на первом
   кадре ссылка может появиться/исчезнуть на один кадр (как и раньше с fade).
4. **CF-11:** при 130–150 % KPI-плитка удержания без данных показывает
   длинную фразу крупным кеглем (существующее поведение D6, не входило в
   CF-11); в одну колонку она читается, но занимает много высоты.
5. **CF-18:** на 360/150 список ошибок прокручивается внутри итога; на очень
   низких окнах (<420 px) видна только часть списка — действия закреплены.
6. **Не проверено на устройстве:** safe-area/вырез, клавиатура (в рендерах не
   эмулировалась), landscape-ориентация; системный нелинейный text scaling
   Android отличается от тестового `TextScaler.linear`. **1536×1152** для
   изменённых экранов отдельно не перерендеривался (в матрице аудита он был
   только у главной); 1280×800 проверен для заголовка предпросмотра, меню
   настроек и формы генерации, 800×600 — для итогов и предпросмотра.
7. **Golden в CI** (QA-03) по-прежнему нет: скриншоты снимаются audit-харнессом
   вручную.
8. **CF-09** закрыт ещё в Wave 1; отдельного продуктового изменения в Wave 2
   нет — только регрессия и скриншот.

---

## 8. Что не входило в Wave 2

- `CF-07` (hyphenation ru) — требует пакета/ADR; `CF-16` (Practice на
  Classic-каркасе), `CF-17` (единый каркас Study), `CF-19` (rail 640–1024),
  `CF-20` (нулевые блоки изображений в предпросмотре), `CF-22` (пустота сцены
  Classic) и P3 `CF-23…CF-38` — Wave 3/4.
- Полный редизайн Practice/Study, общая переработка навигации, глобальная
  замена компонентов, цветовая система, массовая чистка ARB.
- Генерация и FSRS не менялись, кроме конкретных дефектов (CF-08/CF-10 — только
  вёрстка; CF-14 — только условие показа ссылки).

## 9. Следующее действие

Остановка по STOP GATE. Wave 3 не начинать. Следующая итерация — `CF-16`/
`CF-17` (каркас Practice/Study) и `CF-19`/`CF-20`/`CF-22` по
`FIX_PRIORITY_PLAN.md`, затем P3-пакеты.
