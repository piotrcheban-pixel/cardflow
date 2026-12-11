# S3-UI-B123-review · независимое ревью среза B1/B2/B3

**Роль:** Reviewer · **id:** S3-UI-B123-review · **Дата:** 2026-12-10 22:0x MSK
**HEAD:** `fbbae9c0` (main) + незакоммиченное общее дерево параллельных срезов.
**Вердикт:** `approve-with-minor` — блокеров и дефектов-регрессий не найдено; B1
исправляет обрезку, B2 убирает оба названных хардкода и не трогает светлую тему, B3
детерминирован и статичен. Все замечания — minor/nit: остаточные границы <3:1 в
тёмной теме, пробелы в доказательности отчёта и неточные числа.
**Режим:** только чтение; изменён ровно один файл — этот отчёт.
`flutter test`/`flutter analyze` не запускал (live-стенд). Контраст считал сам
(WCAG 2.1, формула из `app_contrast.dart`), PNG смотрел глазами, тесты читал построчно.

---

## 1. Что подтверждено по коду (не по отчёту)

### B1 — счётчик ленты

| Факт | Доказательство |
|---|---|
| Жёсткой строки 44 px больше нет в текстовой стороне | `feed_theme.dart:375-378` (`faceHeaderHeight` = `max(44, ceil(TextPainter)+1)` при `reserveIndex`), `feed_card_view.dart:486-491` |
| Высота считается по фактическому глифу в текущем `TextScaler` | `feed_theme.dart:358-368` — `TextPainter` c `MediaQuery.textScalerOf`, `maxLines:1`; 100 % → 73, 130 % → 95, 150 % → 109 (пересчёт: 62·1,16·scale) |
| Индекс — отдельный виджет, ключ сохранён | `feed_index_badge.dart:15-50`; `SizedBox(height: indexLineHeight)`, `Align(centerRight)`, `TextAlign.right`, `overflow: visible`, `ValueKey('feed-card-index')` (:26) |
| Резерв — по экранному условию, а не по факту `_overflow` | `feed_card_view.dart:403-410`: `reserveIndex = FeedTheme.showsIndex(context)`; `showIndex` добавляет `!isAnswer && position>0`; медиа-раскладки вызывают `_faceHeader(context, showIndex: false)` с `reserveIndex: false` → 44 px (`:548`, `:634`) |
| Tabular figures | `feed_theme.dart:342-350` + `AppTypography.tabularFigures` (`app_typography.dart:41-44`) |
| Других потребителей `FeedTheme.index`/`feed-card-index` нет | grep по `lib`+`test`: только `feed_index_badge.dart:45`, тесты `feed_index_badge_test.dart`, `feed_adaptive_test.dart:102` |
| Обрезки/overflow нет даже на минимальной высоте карточки | Статический расчёт: стейдж ленты ≥240 px (`feed_session_screen.dart:362-377`); фикс. хром текстовой стороны = padding 24 + header 73…84 + gap 20 + футер 54…76 + низ 16 = 187…220 → текст всегда ≥20 px, отрицательного Expanded нет. Тест `feed_index_badge_test.dart:88-94` проверяет `RenderParagraph.height ≈ TextPainter.height` (red-фаза была 62 vs 44), `:181-232` — изолированный бейдж 1…1000 при 100/130/150 % |
| Без права «Читать целиком» высота шапки не скачет | Там же: высота не зависит от `_overflow`, только от ширины/масштаба |

Замечание по существу: при 130–150 % индекса в карточке **нет** (`showsIndex` требует
`textScale <= 1.15`, `feed_theme.dart:147-148`), поэтому «обрезки на 130/150 %» в продукте
не существует — срез это честно пишет телом отчёта, но см. `issues[4]`.

### B2 — тёмная тема и хардкоды

| Факт | Доказательство |
|---|---|
| Оба заявленных хардкода убраны | `math_formula_view.dart:84,99-102` — `colorScheme.surface` + `withValues(alpha:)` при `BlendMode.dstIn` (RGB не участвует, меняется только альфа → поведение маски эквивалентно); `deck_study_summary.dart:243-249` — `onSurface` вместо `0xFF000000` (цвет — только носитель стиля для `TextPainter`) |
| В `lib/ui` вне `app_tokens.dart` хардкодов не осталось | мой grep: ни одного `Color(0x…)` и ни одного `Colors.white/black/grey/red/blue/green/...` вне `theme/app_tokens.dart` |
| Тёмные токены и заявленные контрасты | пересчитал WCAG: `#5D6C83` на `#161C26` = **3,21**, на `#0A0D13` = **3,65**; `#3F4B5C` на `#161C26` = **1,93**, на `#0A0D13` = **2,20**; `#4FC7A1` на `#3F4B5C` = **4,22**; светлый `#CDD2DA` на белом = **1,52** — все числа отчёта (`S3-UI-B123.md:64-66`) совпали до сотых |
| Светлая тема не изменилась | `app_tokens.dart:250-251` (`_isDark ? darkCardBoundary : scheme.outlineVariant`); `app_surfaces.dart:65`; `deck_showcase_card.dart:115`; `AppPanel` светлый = прежний `outlineVariant`; тест `contrast_test.dart:273-284` фиксирует роль, `theme_roles_test.dart:172-265` пинит светлую схему hex-ами |
| Guard-тесты не ослаблены | `git diff --numstat`: `contrast_test` 252+/5−, `decks_contrast_test` 88+/2−; удалённые строки заменены расширенными циклами (`contrast_test.dart:229-249` — outline на двух поверхностях; добавлены 6 ступеней поверхностей, семантика, третичный текст, cardBoundary). Порогов ниже 4,5/3/1,8 не появилось |
| Новые пины | `contrast_test.dart:257-285,331-369`; `decks_contrast_test.dart:132-141`; `theme_roles_test.dart:48` (файл untracked, создан параллельным срезом — отчёт это указывает, §6) |

### B3 — обложки и ауры

| Факт | Доказательство |
|---|---|
| Детерминизм без `Random`/времени/размера | `deck_cover_art.dart:32-74`: собственный FNV-1a 31 бит, `pattern = seed % 3`, `spacing = 14 + seed%5·4`, `tilt = ((seed>>3)%7−3)·0,02`, `phase = ((seed>>7)%100)/100·2π`; `String.hashCode` не используется; `==`/`hashCode` от (seed, pattern) |
| Нет тяжёлых/анимационных эффектов | `paint` — обычные линии + `ui.Gradient.linear` с stops (`:171-180, 213-222, 254-257`), `clipRect` (`:161-162`); виджет в `RepaintBoundary > ExcludeSemantics > IgnorePointer` (`:106-123`); `shouldRepaint` — только spec/цвета/яркость/opacity (`:269-275`); ни `AnimationController`, ни `Timer` |
| Аура статична | `app_aura.dart:16-77`: два `RadialGradient`, alpha light 0,12/0,08, dark 0,20/0,12, `IgnorePointer`+`ExcludeSemantics`, собственного размера нет (`StackFit.expand`) |
| Встроено в 4 места, раскладка не меняется | `decks_screen.dart:124` (`Positioned.fill` под `AppPageScaffold`), `deck_showcase_card.dart:131-137` (`Positioned` 168×96, `Material(clipBehavior: antiAlias)` :109), `deck_screen.dart:254` и `:1017` (обложка в `Positioned(-16,-16,148×84)`, клип — `AppPanel` → `Material(Clip.antiAlias)`), `feed_chrome.dart:108` (`strength: 0.7` в `SizedBox(height: 56)`) |
| Контракты | ru_strings: в новых виджетах нет текстовых литералов; architecture: только `material_ui`, `dart:ui` разрешён guard-ом; no_webview: `pubspec.lock` не менялся; no `// ignore:` в диффе; domain не тронут |
| Тесты | `deck_cover_art_test.dart` — 15 тестов (детерминизм, shouldRepaint, тема, 3 узора, 0/1 колода, disableAnimations: `hasRunningAnimations == false` и `transientCallbackCount == 0`, аура, 3 интеграции, AA) |

---

## 2. Расхождения с доказательствами отчёта

1. **Базовая линия B2 — не HEAD.** «Было `#262E3A`» (`S3-UI-B123.md:64-65`) не выводится из
   `HEAD@app_tokens.dart`: там `darkOutlineVariant #2E3644`, `deckTrack #2A2D33`,
   `deckRowDivider #2A3140`; `#161C26` и `#0A0D13` — тоже значения параллельного ADR-095.
   Сами «после-числа» я подтвердил (они зависят только от финальных токенов), но «1,25» — это
   промежуточное состояние чужого незакоммиченного среза. Отчёт предупреждает о параллельных
   правках (§6), однако именно эти числа нельзя воспроизвести из `main`. Дополнительно:
   `docs/decisions/` содержит ADR только до **093**, ADR-094/095 в дереве нет, а код на них
   ссылается (`app_tokens.dart:97,214,226`, `app_surfaces.dart:872`).
2. **«Заливка прогресса к треку осталась 4,22»** (`:65`) — неточно: в HEAD пара была 6,58
   (`#4FC7A1` на `#2A2D33`), 4,22 — это значение *после* смены и филла, и трека. Смысл
   (≥3:1) верный, формулировка «осталась» — нет.
3. **AA-числа B3 не совпали:** `12,67:1` (dark) / `≈10:1` (light) (`:123`) — по текущим
   токенам получается `deckTextPrimary` на 20 %/12 % акцента поверх холста = **11,9** /
   **12,2**. Порог 4,5 держится, но числа не воспроизводятся.
4. **B1 и 130/150 %.** В карточке при 130/150 % индекс скрыт (Q3), поэтому «после при 150 %»
   в `orch3_visual_shots_test.dart:155-175` — это изолированный компонент вне карточки, тогда
   как в продукте номера там нет (тест `feed_index_badge_test.dart:137-149` это и утверждает).
   Тело отчёта оговаривает Q3 (`:33`), но строка таблицы скриншотов (`:167`) читается как
   «в карточке при 150 % номер виден».
5. **«Под текстом узор не рисуется (он в углу)»** (`:96`) верно для карточки 400 px из
   скриншота, но не для минимальной ширины карточки 360
   (`deck_library_layout.dart:9`): `Positioned(168×96)` в правом верхнем углу перекрывает
   область названия/счётчиков, и узор оказывается под текстом (контраст при alpha ≤0,18
   остаётся AA, но утверждение не проверено ни тестом, ни снимком на ширине телефона).
6. **`math_formula_fade_test` «тёмная тема: маска строится и не падает»**
   (`test/widget/cards/math_formula_fade_test.dart:235-262`) использует `ThemeData.dark()`
   (не `AppTheme.dark()`) и проверяет только отсутствие исключения; ни альфа-стопы шейдера, ни
   `colorScheme.surface` приложения не проверяются. Эквивалентность маски верна по семантике
   `dstIn`, но именно этот тест её не доказывает (отчёт `:59` формулирует сильнее).
7. **«0 колод»** (`S3-UI-B123.md:119`) — в тесте `deck_cover_art_test.dart:188-193` вместо
   пустого экрана «Мои колоды» пумпится `SizedBox.shrink()`; проверка вакуумна.
8. **Мелочи file:line:** `app_aura.dart` — 78 строк (в отчёте «1–88»), `deck_cover_art.dart` —
   276 (в отчёте «1–260»), `feed_index_badge.dart` — 51 («1–52»); `FeedIndexBadge` doc обещает
   кламп `1..9999` (`feed_index_badge.dart:19`), в `label` (:23) клампа нет.
9. **Инвентаризация «ровно два хардкода»** (`:49-52`) зависит от параллельных срезов: в HEAD их
   было больше (в `feed_chrome.dart:292` — `#F1F4FE`, в `session_completion_theme.dart:62-90` —
   10 значений). В финальном дереве оба места уже без литералов, но в отчёте эти правки
   не перечислены/не атрибутированы (в `feed_chrome.dart` остался и не описанный рефактор шапки).

---

## 3. Issues

| # | Sev | `file:line` | Проблема / что сделать |
|---:|---|---|---|
| 1 | **minor** (контраст dark, follow-up) | `lib/ui/study/multiple_choice_screen.dart:634`, `lib/ui/cards/card_form_screen.dart:1123,1183,1198`, `lib/ui/decks/deck_modes_sheet.dart:355`, `lib/ui/theme/app_theme.dart:147,397`; `lib/ui/theme/app_tokens.dart:219` | Функциональные границы интерактивных контролов всё ещё `outlineVariant` = **1,93:1** в dark (нейтральная рамка варианта ответа, кнопка «добавить изображение», иконка 36×36, зона медиа, плитки режимов, popup-menu, cardTheme) — ниже WCAG 1.4.11 (3:1), хотя B2-критерий заявлен «границы ≥3:1 в dark». Новый guard это не ловит: `test/guards/contrast_test.dart:229-249` проверяет только `outline`/`controlBorder`, а комментарий `:230-232` утверждает, что «границы полей/кнопок» покрыты; `:331-368` намеренно фиксирует для `outlineVariant` порог 1,8 как «декоративный». Плюс `darkCardBoundary #5D6C83` даёт ≥3:1 только к `surfaceContainerLowest` (3,21/3,65), а к ступеням Low…Highest — 2,89…2,03, тогда как тест `:257-272` проверяет лишь холст и карточку. Не регресс (было хуже), но критерий закрыт не полностью. **Fix:** для контролов брать `AppColors.controlBorder`/`cardBoundary` (или явно записать исключение в known limitations и поправить комментарий guard-теста + проверять cardBoundary на `surfaceContainerLow/High`). |
| 2 | minor (guard-дыра) | `test/guards/contrast_test.dart:374-399` | Регексп хардкод-гварда ловит только `Color(0x…)` и 8 имён `Colors.*`; `Color.fromRGBO(255,255,255,α)` — ровно та конструкция, которой был написан удалённый хардкод `math_formula_view.dart:93,96`, — и `Color.fromARGB`, `Colors.amber/teal/indigo/…` пройдут. Также сканируются комментарии/строки целиком. **Fix:** добавить `Color\.from(?:RGBO|ARGB)|Colors\.[A-Za-z]+` (с белым списком `Colors.transparent`) или проверять AST-подобно. |
| 3 | minor (доки) | `lib/ui/components/app_surfaces.dart:9,45` | После смены дефолта комментарии устарели: «по умолчанию `outlineVariant`» / «`outlineVariant`, деликатная тень…» — фактический дефолт `AppColors.cardBoundary(scheme)`. **Fix:** обновить doc (код верный). |
| 4 | minor (доказательность) | `orchestration/orch3/results/S3-UI-B123.md:64-65,123`; `docs/decisions/` | Числа «было #262E3A / 1,25» и AA 12,67/≈10 не воспроизводятся из HEAD/текущих токенов (§2.1, §2.3); ADR-094/095, на которые ссылается код, в `docs/decisions` отсутствуют. **Fix:** пересчитать «до» от ближайшей коммитованной базы или явно подписать «база — параллельный ADR-095», заменить AA-числа на 11,9/12,2; до мержа дописать ADR-095 в docs. |
| 5 | minor (B1, доказательство 130/150 %) | `orchestration/orch3/results/S3-UI-B123.md:167`; `test/widget/review/orch3_visual_shots_test.dart:155-175` | Скриншот «150 %» показывает `FeedIndexBadge` в изоляции — в карточке при 150 % номер скрыт по Q3, т.е. in-card-кейса 130/150 % не существует. **Fix:** подписать снимок «компонент, не карточка» или добавить снимок карточки при 115 % (максимум, где номер ещё виден). |
| 6 | minor (B3, узкие карточки) | `lib/ui/decks/deck_showcase_card.dart:131-137`; `lib/ui/decks/deck_library_layout.dart:9`; `test/widget/decks/deck_cover_art_test.dart:297-324` | Обложка 168×96 при минимальной ширине карточки 360 (и тем более при 150 % текстового кегля) ложится под название и счётчики — утверждение «под текстом узора нет» и AA-страховка на этом кейсе не проверены (снимок/тест — только 400 и 1280 px). **Fix:** прогон/снимок на 360 px (и textScale 1.3–1.5): проверить, что узор не мешает тексту, либо уменьшать обложку от ширины карточки. |
| 7 | minor (B3, тесты) | `test/widget/decks/deck_cover_art_test.dart:188-193,372-390` | «0 колод» не проверяет пустой экран (пумпится `SizedBox.shrink()`); AA-тест считает только `deckTextPrimary`, тогда как шапка/подписи используют `deckTextSecondary` — худший случай light 4,54:1 у самой границы (проверять его хотя бы на максимуме ауры). **Fix:** пумпить `decksRoutes()` с пустым репозиторием; добавить в AA-тест `deckTextSecondary`. |
| 8 | nit | `lib/ui/review/feed/feed_index_badge.dart:19,23`; `orchestration/orch3/results/S3-UI-B123.md:94-96,114`; `test/widget/review/orch3_visual_shots_test.dart:59` | Doc обещает кламп `1..9999`, клампа нет (`label` отдаст `-1`/`10000`); line-range отчёта по новым файлам смещён; в golden-харнессе зашит пользовательский путь `C:/Users/piotr/fvm/versions/3.47.9/...`. Также в `feed_chrome.dart` (файл среза) кроме ауры лежит неописанный рефактор шапки и удаление `#F1F4FE` — атрибуция между срезами не прозрачна. |

---

## 4. Ограничения ревью

- `fvm flutter test` / `fvm flutter analyze` не запускал по заданию (live-стенд). GREEN-числа
  отчёта (`+19`, `+152`, `+1379`, `+5`) не воспроизводил; проверял их непротиворечивость
  (4+15=19 тестов в двух новых файлах; 5 `testWidgets` в golden-файле; guard-наборы статически
  проходят по значениям токенов — я пересчитал все пары из `contrast_test.dart`).
- Вывод «нет layout-регрессий B1» — из статического расчёта минимального стейджа (240 px) и
  новых тестов; полный набор виджет-тестов не исполнялся.
- Дерево общее с параллельными срезами (ADR-091/092/095 и др.): часть диффов в тех же файлах
  (`app_tokens.dart`, `deck_study_summary.dart`, `decks_screen.dart`, `feed_chrome.dart`,
  `app_surfaces.dart`) не принадлежит этому срезу; я оценивал только заявленные хунки и их
  взаимодействие с соседними правками. ADR-094/095 в `docs/decisions` отсутствуют — провенанс
  финальной тёмной палитры документально не подтверждён в репозитории.
- Golden-PNG сняты на Windows с локальными шрифтами; в CI они исключены тегом `golden`
  (`.github/workflows/ci.yml:196`), поэтому как CI-доказательство не годятся — только приёмка.

---

## 5. Evidence (сводка)

- `lib/ui/review/feed/feed_theme.dart:342-350,358-368,375-378`
- `lib/ui/review/feed/feed_index_badge.dart:15-50` (`:26` — сохранённый ключ)
- `lib/ui/review/feed/feed_card_view.dart:207,403-410,486-491,500,548,634`
- `lib/ui/review/feed_session_screen.dart:362-377` (минимальная высота сцены 240)
- `test/widget/review/feed_index_badge_test.dart:88-94,110-134,137-149,181-232`
- `lib/ui/cards/content/math_formula_view.dart:84,99-102`; `lib/ui/decks/deck_study_summary.dart:243-249`
- `lib/ui/theme/app_tokens.dart:219,226,250-251,565-566,572-573,578-579`
- `lib/ui/components/app_surfaces.dart:45,65`; `lib/ui/decks/deck_showcase_card.dart:109,115,131-137`
- `test/guards/contrast_test.dart:229-249,257-285,331-369,374-399`
- `test/guards/decks_contrast_test.dart:132-141`; `test/guards/theme_roles_test.dart:48` (untracked)
- `lib/ui/decks/deck_cover_art.dart:32-74,106-123,156-191,269-275`
- `lib/ui/components/app_aura.dart:16-77`; `lib/ui/decks/decks_screen.dart:124`;
  `lib/ui/decks/deck_screen.dart:254,1017`; `lib/ui/review/feed/feed_chrome.dart:108`
- `test/widget/decks/deck_cover_art_test.dart:25-64,127-164,166-186,188-216,218-251,253-295,297-370,372-390`
- `test/widget/review/orch3_visual_shots_test.dart:12,35,59,120-175` + `test/widget/review/screenshots/*.png` (9 файлов, просмотрены)
- Собственный пересчёт WCAG: 3,21 / 3,65 / 1,93 / 2,20 / 4,22 / 1,52; AA ауры 11,9 (dark) / 12,2 (light)
