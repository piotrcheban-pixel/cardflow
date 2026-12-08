# CF19_IMPLEMENTATION_REPORT — CF-19 · навигационная рейка 640–1024

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(`main`), без новых коммитов и push.
**Статус:** CF-19 — **fixed**; визуальная приёмка подготовлена (реальные
Flutter-рендеры «до/после»).
**План:** `WAVE3_IMPLEMENTATION_PLAN.md` §7 / §11 (этап 8), Q7;
регистр: `ISSUES_REGISTER.md` (CF-19). Следующий этап — CF-20.

---

## 1. Контрольная точка

- Baseline перед этапом: HEAD `c00a46b`, `git status` — 372 строки
  (незакоммиченные изменения Practice/Test/Typing/Match/True/False и прошлых
  редизайнов сохранены), `git diff --stat` — 63 файла, +7103/−4748.
- Полный прогон baseline: **4048 passed + 1 skipped**, exit 0
  (`evidence/cf19-cf20/baseline-full-test.log`).
- Снимок «до»: `evidence/cf19-cf20/before/cf19/**` (13 PNG) — на 800×600
  семь безымянных иконок и поиск, подписи только по hover.
- `reset`/`clean`/`checkout` с потерей изменений/`stash` не использовались,
  коммиты не создавались, массовое форматирование не выполнялось.

---

## 2. RED → GREEN

### RED

Новый контракт: `test/widget/navigation/rail_labels_test.dart` — 18 тестов.
На старом коде: **15 failed / 3 passed**, exit 1
(`evidence/cf19-cf20/red-cf19-cf20.log`, вместе с CF-20 — 20 failed / 6 passed).
Падения — assertion-level, по ожидаемым контрактам:

- нет кнопки раскрытия (`shell-rail-toggle`: Found 0 widgets);
- нет раскрытого состояния: ширина остаётся 72, подписей нет, нет
  переключения подсказок «Развернуть/Свернуть»;
- `focusNode` у пунктов `null` — клавиатурная активация невозможна;
- семантика пункта пустая (`Expected: contains 'Статистика' / Actual: ''`);
- hover не раскрывает рейку, но и постоянных подписей нет;
- перекрытие контента не проверяемо (раскрытия нет).

3 зелёных до изменений — защита существующего поведения: иконки/порядок
пунктов, границы адаптивности (640/800/1024/1280), телефонный `Drawer`.

### GREEN

- Новый контракт — **18/18 passed** (`evidence/cf19-cf20/green-cf19-attempt2.log`).
  Первый прогон после реализации — 16/18: две ошибки были в самом тесте
  (неверное сопоставление индекса пункта и типа экрана; проверка подписи
  ловила Tooltip-оверлей). Тест исправлен, production-код не менялся.
- Старые navigation/shell-тесты — **45/45 passed**
  (`green-cf19-old-nav.log`): `shell_test`, `exit_paths_test`,
  `route_not_found_test`, `settings_nav_test`, `decks_adaptive_test`.
- Полный прогон — см. §5.

---

## 3. Что изменено

### 3.1. `lib/ui/shell/app_sidebar.dart` — `AppNavRail`

- `StatelessWidget` → `StatefulWidget` с локальным `_expanded` (default
  **false** — компоновка главной на 800×600 не меняется; Q7).
- Ширина: свёрнутая — прежние 72 px, раскрытая — **208 px** (до 264 с
  адаптивным множителем `AppAdaptive`); переход — `AnimatedContainer` с
  токеном `AppMotion` (reduced motion — ноль).
- Явная кнопка `shell-rail-toggle` (chevron влево/вправо) с подсказками
  «Развернуть навигацию»/«Свернуть навигацию»; цель — стандартные 48 px.
- Раскрытые пункты — иконка + постоянная подпись (`bodyMedium`, 1–2 строки,
  без ellipsis на 100–150 %); свёрнутые — прежние иконки 44×44 с Tooltip
  (hover/долгое нажатие остаются дополнением).
- Доступность: `Semantics(container, button, selected, label)` (подпись
  читается и без текста; видимый текст исключён из семантики, чтобы не
  дублировать), явные `FocusNode` у кнопки и пунктов → активация Enter/Space
  с клавиатуры.
- Раскрытие **не перекрывает контент**: рейка — элемент `Row`, контент в
  `Expanded` занимает остаток ширины; перекрытий/оверлеев нет.
- Пункты, маршруты (`/`, `/archive`, `/generate`, `/constructor`,
  `/diagnostics`, ветки 1 и 2), порядок и иконки не менялись; ключи
  `shell-rail-*` сохранены; добавлен `shell-rail-toggle`.

### 3.2. `lib/ui/theme/app_tokens.dart`

`AppSizes.navRailExpandedWidth = 208`, `navRailExpandedMaxWidth = 264`
(адаптивный предел) — вместо магических чисел в виджете.

### 3.3. Локализация

`lib/l10n/app_ru.arb`: +`shellExpandNavTooltip` («Развернуть навигацию»),
+`shellCollapseNavTooltip` («Свернуть навигацию»); `fvm flutter gen-l10n`
обновил `app_localizations.dart` / `app_localizations_ru.dart`.

### 3.4. Тесты

`test/widget/navigation/rail_labels_test.dart` (новый, 18):
компактное состояние 640/800/1000; семь подписей при раскрытии; сворачивание;
touch/mouse/keyboard; отсутствие зависимости от hover; семантика (button,
selected, label); маршруты всех семи пунктов; отсутствие перекрытия контента
на 640 и 800; границы 640/800/1024/1280 и телефон; масштабы 100/130/150 %
(подписи не обрезаны, нет overflow), 640×800 150 %.

### 3.5. Аудит-инструменты

- `tool/audit17/shots_cf19_cf20_test.dart` — рендеры оболочки: collapsed
  640/800/1000/1024/1280, expanded 640/800/1000 × 100/130/150 %, панель
  1024/1280.
- `tool/audit17/contact_sheet.py` — листы `contact_sheet_cf19_rail.png`,
  `contact_sheet_cf19_scale.png`.

---

## 4. Файлы этапа

**Production:** `lib/ui/shell/app_sidebar.dart`,
`lib/ui/theme/app_tokens.dart`, `lib/l10n/app_ru.arb`,
`lib/l10n/app_localizations.dart` (сгенерировано),
`lib/l10n/app_localizations_ru.dart` (сгенерировано).

**Тесты:** `test/widget/navigation/rail_labels_test.dart` (новый).

**Аудит/документы:** `tool/audit17/shots_cf19_cf20_test.dart` (новый),
`tool/audit17/contact_sheet.py`,
`Redesign/audit/fixes/wave3/screenshots/cf19/**` (13 PNG),
`Redesign/audit/fixes/wave3/evidence/cf19-cf20/**`,
`contact_sheet_cf19_rail.png`, `contact_sheet_cf19_scale.png`, этот отчёт,
`ISSUES_REGISTER.md`, `FIX_PRIORITY_PLAN.md`, `README.md`,
`WAVE3_IMPLEMENTATION_PLAN.md`, `journal/STATE.md`.

`app_shell.dart` менять не понадобилось (архитектура оболочки прежняя);
`AppSidebar`/`Drawer` не трогались.

---

## 5. Проверки

| Проверка | Результат |
|---|---|
| Новые CF-19-тесты | **18/18 passed** |
| Старые navigation/shell | **45/45 passed** |
| Маршруты | все 7 пунктов открывают свои разделы (`/`, `/archive`, `/generate`, `/constructor`, `/diagnostics`, `/statistics`, `/settings`), Esc возвращает |
| Overflow | `tester.takeException()` пуст на 640/800/1000/1024/1280 × 100/130/150 % при раскрытой рейке |
| Полный `fvm flutter test --no-pub --exclude-tags golden,live` | **4074 passed + 1 skipped**, exit 0 (`evidence/cf19-cf20/full-test.log`) |
| `fvm flutter analyze --no-pub` | **No issues found!** (`evidence/cf19-cf20/analyze.txt`) |
| Формат изменённых Dart-файлов | `dart format --set-exit-if-changed` — 0 changed (`evidence/cf19-cf20/format-check.txt`) |
| Classic pixel-parity | SHA-256 рендеров совпал → **0** изменённых пикселей (`evidence/cf19-cf20/classic-parity.txt`) |
| Скриншот-прогон | 8/8 групп, 33 PNG (cf19 13 + cf20 20), без новых `SHOOT EXCEPTION` |

Разница с baseline: **+26** — ровно новые тесты CF-19 (18) и CF-20 (8);
регрессий навигации нет.

---

## 6. Визуальная проверка (реальные Flutter-рендеры)

- `screenshots/cf19/rail_collapsed/` — 640×600, 800×600, 1000×700,
  1024×768, 1280×800: компактная рейка 72 px; главная не изменилась
  (единственное отличие — chevron раскрытия); 1024/1280 — прежняя панель.
- `screenshots/cf19/rail_expanded/` — 640×600, 800×600, 1000×700 при
  100 %, 800×600 при 130/150 %, 640×600 при 150 %: рейка 208 px, подписи
  «Колоды / Архив / ИИ-генерация / Конструктор / Диагностика / Статистика /
  Настройки» постоянные, контент сдвинут вправо, без перекрытия; на 150 %
  «ИИ-генерация» аккуратно переносится на две строки, остальное — в одну.
- «До»: `evidence/cf19-cf20/before/cf19/**` — те же ширины без подписей.
- Контактные листы: `contact_sheet_cf19_rail.png` (свёрнутая/раскрытая/
  границы), `contact_sheet_cf19_scale.png` (100/130/150 %).

---

## 7. Известные ограничения

1. При раскрытой рейке `AppSizes.pageWidth` по-прежнему считает доступную
   ширину от компактных 72 px: колонка страницы ограничивается родителем
   (`Expanded`), поэтому overflow нет, но предельная ширина контента не
   пересчитывается. Отдельного состояния навигации в токенах нет осознанно —
   иначе одна рейка тянула бы глобальную архитектуру.
2. Раскрытие не персистится между запусками и не запоминается в настройках
   (в плане не требовалось); внутри сессии состояние сохраняется.
3. `IconButton` поиска в раскрытой рейке остаётся иконкой с подсказкой —
   это действие, не раздел; подписи требовались для семи пунктов.
4. На 640 px при 150 % раскрытая рейка (208 px) оставляет контенту ~432 px:
   подписи читаются, контент переходит в одну колонку (см. PNG) — ожидаемое
   поведение узкого окна.
5. Golden-аудит не входит в CI (тег `golden`); приёмка — по PNG/контактным
   листам.

---

## 8. Статус

**CF-19 — fixed.** Навигационная рейка 640–1023: компактная по умолчанию,
раскрывается явной кнопкой до подписей всех семи пунктов, управляется
мышью/касанием/клавиатурой, не перекрывает контент; маршруты, порядок,
иконки и семантика сохранены; 640/800/1024/1280 и 100/130/150 % проверены
тестами и рендерами. Далее — CF-20 (этот же STOP GATE).
