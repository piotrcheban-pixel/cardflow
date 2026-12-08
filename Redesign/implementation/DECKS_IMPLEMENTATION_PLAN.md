# DECKS_IMPLEMENTATION_PLAN — главная страница «Мои колоды» (REDESIGN-03)

**Статус:** REDESIGN-04 — реализация утверждённого плана (решения Q1–Q7, см. §0a).
Исходная версия документа — этап подготовки REDESIGN-03 (код тогда не менялся).
**Дата:** 2026-12-03. **Ветка:** `main`.
**Эталон:** Google Stitch, проект `5894572234049879537`,
экран `aad0b34e0f424a8eb39a2153a0c96091` (1 колода), состояния
`bdaa84f5228d4f7aa1c46c6c7747d8d5` (5 колод), `7ffb67af82d145059c02586a6b55b154` (пусто).
**Спецификация:** [`FINAL_DESIGN.md`](../screens/decks/FINAL_DESIGN.md).
**Ревью эталона:** [`DESIGN_REVIEW.md`](../screens/decks/DESIGN_REVIEW.md) §9.

> **STOP GATE.** Настоящий документ — только подготовка. Реализация начинается после
> отдельного утверждения плана. Код приложения в этой итерации не меняется.
>
> **REDESIGN-04 (2026-12-03): план утверждён с решениями Q1–Q7.** Утверждённые решения и их
> приоритет над исходными формулировками — раздел **0a**. Реализация ведётся этапами A–F.

---

## 0a. Утверждённые решения REDESIGN-04 (приоритетны)

При расхождении с разделами 1–11 ниже действуют эти решения.

| # | Решение | Как реализуется |
|---|---|---|
| Q1 | Локальные токены палитры главной | новые функции `AppColors.deck*` (light+dark); глобальные `lightSurface`/`lightPrimary` **не меняются** |
| Q2 | Сохранить семантику действий | «Учить» — когда доступна сессия (`dueCards > 0 \|\| newCards > 0`), открывает лист режимов; «Просмотр» — когда колода полностью изучена или пуста, открывает экран колоды. **Disabled-кнопки нет**, поведение прежнее |
| Q3 | Основная кнопка пустого состояния — «Создать колоду» | в пустом состоянии: «Создать колоду» (primary) + «Сгенерировать карточки» + «Импорт» + плашка ИИ; кнопка «Новая колода» в шапке **скрывается только на пустой базе** (first launch), чтобы не дублировать действие |
| Q4 | Локальная настраиваемая рамка App Bar | `AppTopHeader` получает опцию рамки (по умолчанию — как сейчас); для главной (`currentIndex == 0`) рамка отключена |
| Q5 | Минимум 12sp для содержательных подписей | caps-подписи и бейджи — 12px (не 11); проверка 130 %/150 % обязательна; 11px не переносим |
| Q6 | Удалять `decksSearchVisibleProvider` только после проверки ссылок | ссылки проверены: экран + оболочка (3 места); после перевода оболочки на `decksSearchFocusProvider.request()` провайдер удаляется; механизм фокуса сохраняется |
| Q7 | Локальные семантические типографические токены | новые методы `AppTypography.deck*`; глобальный `TextTheme` не переписывается; M3E-проекция, шрифт дислексии, Manrope/Inter в стандартной теме сохраняются |

**Дополнительные требования задания:**

1. «Учить» — единственная filled-кнопка в повторяющейся карточке (локальное исключение из
   правила «одна filled на экран»); «Просмотр» — outlined.
2. В шапку и панель статистики **не добавляются** новые крупные filled CTA.
3. **Все четыре KPI сохраняются**: рядом с «Всего карточек / К повторению / Изучено»
   компактно показывается «Колод». На телефоне (и при крупном кегле) панель
   перестраивается в 2 × 2 без потери значений; на широком экране — одна строка из четырёх.
4. Архивная карточка (`AppDeckCardTile`) не меняется; витрина — отдельный компонент
   `DeckShowcaseCard`.
5. Отчёт: `Redesign/implementation/IMPLEMENTATION_REPORT.md`; скриншоты — в
   `Redesign/implementation/screenshots/`; обновляются этот план, `journal/STATE.md`
   и журнал редизайна.
6. Три неудачные попытки одной проблемы — остановка и фиксация причины, без обходов.

---


## 0. Резюме для утверждения

1. **Аудит.** Экран «Мои колоды» реализован полностью (`lib/ui/decks/decks_screen.dart`,
   1 476 строк) и использует общие компоненты дизайн-системы v3. Функционально он **шире**
   эталона: 4 KPI-плитки, скрываемое поле поиска, сортировка и переключатель вида в тулбаре,
   чип статуса и «N карточек» в карточке колоды, надзаголовок. Эталон требует другой
   композиции при **той же** функциональности.
2. **Главные зазоры:** нет Manrope, нет тёплого фона/мятных/«тихих» токенов, нет типографической
   шкалы 11/12/13/14/15, нет оформления карточки «витриной», поиск и импорт спрятаны.
   Все они закрываются **расширением существующих** `app_tokens.dart` / `app_typography.dart`
   и переработкой представления экрана; новой архитектуры не требуется.
3. **Объём:** 13 обязательных файлов `lib/`/`assets/`/`pubspec`/`docs` (2 новых компонента
   экрана, 1 расширение общего каркаса + шрифт и его лицензия + ADR), 5 обязательных
   обновлений тестов, 4 новых теста, 1 новый скриншот-харнесс. Другие экраны не затрагиваются.
4. **Сохраняется без изменений:** маршрут `/`, провайдеры запроса/сортировки/вида/сводок,
   `deck_actions.dart`, `deck_modes_sheet.dart`, `showDeckContextMenu`, свайп-архивация с undo,
   импорт/экспорт ZIP, создание/переименование/удаление, запуск обучения, баннер
   «провайдер не настроен», состояния загрузки/ошибки/пустого списка. БД, FSRS, генерация —
   вне области работ.
5. **Требуют утверждения 7 решений** (Q1–Q7, §11): область действия палитры, семантика
   «Учить» для выученной колоды, кнопка «Создать» в пустом состоянии, оформление app bar,
   кегль 11 px для caps-подписей, удаление ставшего мёртвым `decksSearchVisibleProvider`,
   способ ввода типографических токенов (без переписывания глобального `TextTheme`).
6. **Гейты реализации** (по образцу итерации 1.0.9): `analyze` — 0 issues; полный прогон
   `flutter test --exclude-tags golden,live` — зелёный; `dart format` — 0 changed; покрытие ≥ 80 %;
   скриншоты Flutter (360/390/430, 1/5/0 колод, 130 %/150 %) приложены к отчёту.

---

## 1. Результаты технического аудита

### 1.1 Что реально изучено

| Артефакт | Что взято |
|---|---|
| `AGENTS.md` | правила слоёв, запрет framework-Material, l10n-only, FVM, golden-политика, TDD/гейты |
| `SPEC.md` A4.1–A4.6, A6.2, A8.1–A8.5 | палитра/типографика/доступность, экран «Колоды», пайплайн генерации (не меняется) |
| `journal/STATE.md` (1.0.9, шапка + хвост REDESIGN-02) | фактическое состояние, baseline-гейты, история редизайнов |
| `Redesign/screens/decks/FINAL_DESIGN.md`, `DESIGN_REVIEW.md` §9 | эталон, палитра, шкала, размеры, состояния, адаптив, список доработок |
| `Redesign/screens/decks/final_*.png`, `adaptive_*.png` | фактическая композиция (визуальная проверка в этой итерации) |
| `lib/ui/decks/*`, `lib/ui/state/decks_ui_providers.dart` | текущая реализация экрана, карточки, действий, листа режимов, архива |
| `lib/ui/components/*`, `lib/ui/shell/*`, `lib/ui/theme/*` | общая дизайн-система и оболочка |
| `lib/l10n/app_ru.arb` | существующие строки и места для новых |
| `test/widget/decks/*`, `test/widget/navigation/exit_paths_test.dart`, `test/guards/*` | контракт поведения и ключей |
| `tool/screenshots/audit2_test.dart`, `tool/screenshots/screens_test.dart`, `tool/screenshots/goldens/*` | готовый механизм реальных скриншотов Flutter |
| `docs/dependencies.md`, `pubspec.yaml`, `assets/fonts/` | шрифтовая политика (Inter/OpenDyslexic), отсутствие Manrope |
| `.github/workflows/ci.yml` | гейты CI: format+analyze, тесты без `golden,live`, покрытие ≥ 80 в `tool/coverage_check.dart` |

### 1.2 Проверенные факты среды (в этой итерации)

- Flutter закреплён FVM `3.47.9` (`.fvmrc`), `fvm` доступен.
- Baseline по журналу 1.0.9: `3693 passed + 1 skipped`, `analyze` — 0 issues, покрытие 90,2 %.
  В этой итерации baseline не перепрогонялся (код не менялся).
- **Manrope отсутствует** в репозитории (`assets/fonts/`: `Inter-Variable.ttf` 876 576 Б,
  `OpenDyslexic-Regular/Bold.otf`, лицензии; Manrope нет) и в системе.
- Источник Manrope **доступен**: `HEAD https://raw.githubusercontent.com/google/fonts/main/ofl/manrope/Manrope%5Bwght%5D.ttf`
  → `200`, `Content-Length: 164 700`; `ofl/manrope/OFL.txt` → `200`. Лицензия SIL OFL 1.1.
- Golden-скриншотов в `test/` **нет**; весь скриншот-механизм живёт в `tool/screenshots/`
  (не входит в CI, тег `golden`) и уже содержит кейсы `decks_390`, `decks_grid_1280`,
  `decks_list_1280` (`tool/screenshots/goldens/`). Его можно расширить под REDESIGN-03.
- `AppFilterChip` в `lib/` используется **только** `decks_screen.dart` (фактическая проверка
  по всем импортам) → его рестайл под эталон не затрагивает другие экраны.
- `AppDeckCardTile` общий с экраном «Архив» (`lib/ui/decks/archive_screen.dart:237`) —
  менять его глобально нельзя в рамках этой задачи.
- `AppStatTile` после редизайна остаётся нужен экрану статистики
  (`lib/ui/statistics/statistics_screen.dart:155,167,188,200`) — компонент сохраняется.
- Проекция `M3ETheme` (`M3EResolvedTheme`) сохраняет `fontFamily` и стили переданного
  `TextTheme` (проверено по исходникам пакета `material_3_expressive-1.2.0`), поэтому
  определение шрифта дислексии через `Theme.of(context).textTheme.*.fontFamily` работает
  и в тестовой обвязке.

### 1.3 Реальная структура экрана (код, не отчёты)

| Файл | Строк | Роль |
|---|---:|---|
| `lib/ui/decks/decks_screen.dart` | 1 476 | экран целиком: заголовок `AppPageHeader`, `_MetricsStrip`/`_MetricsLine`, `_DecksToolbar` (поиск, сортировка, вид, фильтр, overflow), `_DeckCollection` (сетка/список), `_DeckRow`, `_ArchiveSwipeBackground`, `_DecksLoading`, `_MetricValue`, `_FirstLaunchEmptyState`, `_FilterCounts`, `_sortDecks`, обработчики `_archiveDeck`, `_startStudy`, `_showContextMenu` |
| `lib/ui/decks/deck_card_tile.dart` | 369 | `AppDeckCardTile` (общая с архивом) + `AppDeckMonogram` + `deckGridColumns()` |
| `lib/ui/decks/deck_actions.dart` | 407 | `createDeckManually`, `renameDeck`, `deleteDeckWithConfirmation`, `showArchivedUndoSnackbar`, `exportDeckZip`, `importDeckZip`, `showDeckContextMenu`, диалог имени и предпросмотр импорта |
| `lib/ui/decks/deck_modes_sheet.dart` | 393 | лист 8 режимов обучения + `DeckModeAvailability` |
| `lib/ui/state/decks_ui_providers.dart` | 271 | запрос, видимость поиска/фильтров, фокус, сводки, сортировка, вид, архивные |
| `lib/ui/shell/app_shell.dart` | 242 | оболочка: `AppTopHeader`, Drawer/реека/сайдбар, «Найти колоду» |
| `lib/ui/shell/app_top_header.dart` | 96 | app bar 56 px: бургер, глобальное «+» |
| `lib/ui/components/app_filter_chip.dart` | 203 | единый чип фильтра (только экран «Колоды») |
| `lib/ui/components/app_surfaces.dart` | 954 | `AppPanel`, `AppStatTile`, `AppStatusChip`, `AppIconBadge`, `AppProgressBar`, `AppEmptyState`, `AppErrorState`, `AppSkeleton` |
| `lib/ui/components/app_layout.dart` | 227 | `AppPageScaffold`, `AppPageHeader`, `AppContentWidth` |
| `lib/ui/components/app_dialogs.dart` | 414 | `showAppSheet`, `showAppDetentSheet`, `AppSheetHeader`, `AppSheetHandle`, `AppDialog` |
| `lib/ui/theme/app_tokens.dart` | 796 | палитра v3, радиусы, отступы, размеры, тени, длительности |
| `lib/ui/theme/app_typography.dart` | 130 | шкала Inter, `caption/overline/numeric/kpi` |
| `lib/ui/theme/app_theme.dart` | 533 | тема, роли кнопок/чипов/листов, шрифт дислексии |
| `lib/l10n/app_ru.arb` | 4 470 | единственный источник пользовательских строк |

### 1.4 Данные и провайдеры экрана

```
DeckQuery ──► deckSummariesProvider (stream, autoDispose) ──► список карточек
                   ▲                                          │
decksQueryProvider ┘ (search + DeckFilter)                    ├─ _sortDecks(DecksSort)
decksSortProvider ────────────────────────────────────────────┤
decksViewModeProvider ────────────────────────────────────────┤
allDeckSummariesProvider (все активные, без фильтра) ─────────┴─► KPI/подзаголовок/_FilterCounts
providerAccountsProvider ──► active.isConfigured ──► PrimaryProviderBanner
```

`DeckSummary` — `deck`, `totalCards`, `newCards`, `inProgressCards`, `dueCards`.
Карточка эталона требует: «К повторению» = `dueCards`; «В процессе» = `totalCards − newCards`
(по `FINAL_DESIGN.md` §12, включая просроченные); «Новых» = `newCards`;
прогресс = `(totalCards − newCards) / totalCards`. **Схема БД и репозиторий не меняются.**

### 1.5 Контрактные ключи и тесты, которые их фиксируют

Тесты — исполняемый контракт. Эти ключи обязаны сохраниться:

| Ключ | Где используется в тестах |
|---|---|
| `decks-new-deck` | `decks_screen_test`, `create_deck_dialog_test`, `exit_paths_test` |
| `decks-search-field`, tooltip `decksSearchClearTooltip` | `decks_screen_test`, `decks_audit_test`, `deck_search_action_test` (tooltip `decksSearchTooltip` удаляется вместе с иконкой поиска — Q6) |
| tooltip `decksFilterTooltip` | `decks_screen_test` («иконка фильтра скрывает/показывает чипы») |
| `decks-filter-{all,withNewCards,inProgress,due}` | `decks_screen_test` |
| `decks-kpi-total`, `decks-kpi-due`, `decks-kpi-studied`, `decks-kpi-decks` | `decks_screen_test` (все четыре сохраняются — доп. требование REDESIGN-04) |
| `decks-controls-menu` | `decks_audit_test` |
| `decks-sort-{due,progress,cards,name}`, `decks-view-{grid,list}` | `decks_audit_test`, `tool/screenshots/audit2_test.dart` |
| `decks-import` | `import_export_test` |
| `deck-card-{id}` (Dismissible), `deck-tile-{id}`, `deck-menu-{id}`, `deck-study-{id}` | `decks_screen_test`, `exit_paths_test`, `archive_screen_test` (последний — через `AppDeckCardTile`) |
| `decks-empty-generate`, `decks-empty-import`, `decks-welcome-ai-setup`, `decks-reset-filters` | `decks_audit_test`, `decks_mobile_empty_state_test` |
| `decks-empty-create` | `decks_screen_test`, `create_deck_dialog_test`, `decks_mobile_empty_state_test` — **ключ сохраняется** (Q3: основная кнопка пустого состояния); шапка на пустой базе кнопку не показывает |

### 1.6 Соответствие эталону и зазоры (по элементам)

| Элемент `FINAL_DESIGN` | Сейчас в коде | Зазор |
|---|---|---|
| H1 24/30 Manrope + «Новая колода» в одной строке | `AppPageHeader`: `displayMedium` 30/38 Inter, действия **под** заголовком (при `< 900`) | перекомпоновка шапки, Manrope, размер 24 |
| 3 метрики в строке | 4 KPI-плитки (`_MetricsStrip`) или строка `_MetricsLine` | убрать «Колод», новая типографика, разделители |
| Поиск всегда видим | на `< 900` поле скрыто за иконкой (`decksSearchVisibleProvider`) | убрать переключатель, поле 44 с иконкой фильтра |
| Чипы `#F1F4FE`/`#315DEB`, 34 px, бейдж 18 | `AppFilterChip`: 36 px, `surfaceContainerLow`, border, labelLarge 15 | рестайл (единственный потребитель — этот экран) |
| Строка «КОЛОДЫ» + «По срочности ⌄» | нет; сортировка — popup в тулбаре, вид — сегмент | новая строка, меню сортировки в один тап |
| Карточка «витрина» (3 счётчика, мятная полоса, «Учить» 100 %) | `AppDeckCardTile`: чип статуса, «N карточек», «Изучено %», outlined «Учить/Просмотр», нейтральная монограмма, border+shadow | новая карточка; общая карточка остаётся для архива |
| «⋯» страницы → лист (сортировка/вид/импорт) | три отдельных элемента тулбара + overflow popup | новый нижний лист |
| Пустое: круг 72, два действия, плашка ИИ | `_FirstLaunchEmptyState`: `AppEmptyState` с тремя кнопками (включая дубль «Создать») и плашкой | новая композиция |
| App bar прозрачный/без рамки на тёплом фоне | `AppTopHeader`: белый фон + нижняя рамка | визуальное расхождение (Q4) |
| Палитра `#F8F7F2/#FFFFFF/#315DEB/#E7F7F0/#0C7057/#0F8A6B/#ECEBE6/#252A35/#646B78` | v3: `#F6F7F9/#FFFFFF/#1E4FD8/...`, вторичный `#4A5260` | нужны новые токены (Q1) |
| Manrope (заголовки/цифры), Inter (текст) | только Inter (+OpenDyslexic) | подключение Manrope |

### 1.7 Конфликты и расхождения (требуют явного решения)

| # | Конфликт | Что делать |
|---|---|---|
| C1 | `FINAL_DESIGN.md` §«Что учесть» предлагает заменить глобальный `lightSurface` на `#F8F7F2` | глобальная смена фона затронет все экраны → **Q1** |
| C2 | Primary эталона `#315DEB`, в теме `#1E4FD8` | локальный токен страницы либо глобальная смена → **Q1** |
| C3 | Шкала эталона: caps 11 px; ранее в коде зафиксировано «кеглей меньше 13 нет» | **Q5**: 11 px только для caps-подписей (решение эталона) |
| C4 | Эталон: «Учить» filled-primary; ранее ADR-аудит V5-4: «единственная filled — Новая колода» | для этого экрана эталон старше правила → отступление фиксируется в ADR |
| C5 | Эталон: «Учить» и для колоды без due (0/64/0 на макете); код показывает «Просмотр» | **Q2** |
| C6 | Эталон: у пустой колоды «Учить» disabled + сообщение; код показывает «Просмотр» | часть Q2 |
| C7 | Эталон: в пустом состоянии нет «Создать», путь — кнопка шапки | **Q3** |
| C8 | Эталон: app bar без рамки/на тёплом фоне; сейчас общая белая панель | **Q4** |
| C9 | Эталон убирает надзаголовок «Интервальное повторение» | уже скрыт на телефоне; на широком — тоже убрать на этом экране |
| C10 | Тёмная тема не проектировалась | производные dark-токены + guard контраста |
| C11 | Stitch даёт только 390 px; 360/430 — локальный стенд | правила адаптива в §7 + скриншоты |
| C12 | `decksSearchVisibleProvider` станет мёртвым состоянием | **Q6** |

### 1.8 Чего в проекте нет

`Manrope`; мятные/тёплые токены и их dark-пара; типографические токены 11/12/13/14/15/18/19/24
для Manrope; 34-пиксельный чип; скриншот-кейсы для 360/430/130 %/150 %/листа действий.

### 1.9 Что уже соответствует и не требует работ

Маршрут `/` (`app_router.dart`), оболочка (Drawer 640–1024 рейка, ≥1024 сайдбар),
`AppTopHeader` (56 px, бургер, «+»), обработчики `createDeckManually`/`renameDeck`/
`deleteDeckWithConfirmation`/`importDeckZip`/`exportDeckZip`/`showArchivedUndoSnackbar`,
`showDeckContextMenu`, `showDeckModesSheet`, `_startStudy`, `_archiveDeck`, `_sortDecks`,
`_FilterCounts`, `deckGridColumns`, `PrimaryProviderBanner`, `AppErrorState`, `AppSkeleton`,
`showAppSheet`/`AppSheetHandle`, `AppProgressBar`, `AppDialog`, `AppDeckMonogram`,
`AppEmptyState` (для «ничего не найдено»), `AppSizes.minTouchTarget` = 44.

---

## 2. Текущая архитектура экрана

### 2.1 Композиция (сейчас)

```
Scaffold
└ AppPageScaffold
  ├ header: AppPageHeader(title, subtitle, overline, actions)
  │   └ на <900: заголовок, затем Wrap действий под ним
  └ slivers:
    ├ PrimaryProviderBanner (если провайдер сломан)
    ├ _MetricsStrip (≥720 и высота ≥820) | _MetricsLine (иначе)
    ├ _DecksToolbar
    │   ├ строка: [иконка поиска | поле поиска] [сортировка] [вид] [фильтр] [⋯, <420]
    │   └ Wrap чипов (если decksFiltersVisibleProvider)
    └ summaries.when(
        loading: _DecksLoading,
        error:   AppErrorState(retry),
        data:    empty → _FirstLaunchEmptyState | «ничего не найдено» + сброс,
                 иначе → _DeckCollection
                          ├ grid: Wrap + Dismissible + AppDeckCardTile
                          └ list: Column + Dismissible + _DeckRow
      )
```

### 2.2 Целевая композиция (REDESIGN-03)

```
Scaffold (фон: deckCanvas)
└ AppPageScaffold (horizontalPadding: 20, bottomPadding: 16 + viewPadding.bottom)
  ├ header: _DecksHeader
  │   ├ Row: H1 «Мои колоды» (24/30 Manrope, 1 строка, ellipsis)  [Новая колода 44]
  │   └ subtitle «N колод в работе» (12/16 Inter, secondary)
  └ slivers:
    ├ PrimaryProviderBanner (без изменений; сохраняется)
    ├ _DeckMetrics (3 метрики + разделители; скрыта на первом запуске)
    ├ _DeckSearchRow (поле 44 + [фильтр 44] + «⋯» 44)
    ├ _DeckFilterRow (Wrap чипов; видимость через decksFiltersVisibleProvider)
    ├ _DeckListHeader («КОЛОДЫ» + «По срочности ⌄», только при непустом списке)
    └ summaries.when(
        loading: _DecksLoading (плоские панели),
        error:   AppErrorState (без изменений),
        data:    empty → _DecksEmptyState (первый запуск)
                        | _NoResultsState («ничего не найдено», AppEmptyState),
                 иначе → _DeckCollection (grid: DeckShowcaseCard; list: компактная строка)
      )
```

### 2.3 Поток данных и события (не меняется)

- Поиск: `TextField(onChanged) → decksQueryProvider.setSearch`; очистка — `clearSearch`.
- Фокус из оболочки: `decksSearchFocusProvider` (токен) → `FocusNode.requestFocus` после кадра.
- Чипы: `setFilter(DeckFilter)` → `deckSummariesProvider` переподписывается.
- Сортировка: `decksSortProvider` → локальная `_sortDecks`; в запрос не входит.
- Вид: `decksViewModeProvider`.
- Карточка: тап → `context.push('/decks/{id}')`; «Учить» → `_startStudy` → чтение карточек →
  `showDeckModesSheet` → маршрут режима; «⋯» → `showDeckContextMenu`; свайп → `_archiveDeck`
  → `showArchivedUndoSnackbar`.
- «⋯» страницы (новый лист): сортировка/вид через провайдеры, импорт → `importDeckZip`.

### 2.4 Состояния (матрица переходов)

| Состояние | Условие | Что видно сейчас | Что должно быть |
|---|---|---|---|
| Загрузка | `summaries.isLoading` | шапка+метрики(0)+тулбар+скелетон | шапка + поиск + скелетон (метрики/чипы/заголовок списка скрыты до данных) |
| Ошибка | `summaries.hasError` | `AppErrorState` + «Повторить» → `invalidate` | без изменений |
| Первый запуск | всё пусто, фильтр `all`, поиск пуст | приветствие + 3 действия | эталонное пустое (круг, 2 действия, плашка ИИ) |
| Пусто по фильтру/поиску | есть колоды, выборка пуста | `AppEmptyState(search_off)` + сброс | без изменений |
| Есть колоды | непустая выборка | тулбар + плитки | эталонная композиция |
| Провайдер не настроен | `active != null && !isConfigured` | баннер сверху | без изменений |
| Пустая колода | `totalCards == 0` | чип «В колоде пока нет карточек» + «Просмотр» | сообщение + disabled «Учить» (Q2) |
| Выученная колода | `due == 0 && new == 0 && total > 0` | «Просмотр» | «Учить» открывает лист режимов (Q2) |

### 2.5 Адаптивные условия (сейчас → цель)

| Условие | Сейчас | Цель |
|---|---|---|
| `< 900` | действия шапки под заголовком | заголовок и кнопка в одной строке на всех ширинах экрана «Колоды» |
| `< 720` | узкая шапка (кнопки-иконки), надзаголовок скрыт | не нужен: один вариант шапки + fallback «+»-иконки при крупном кегле |
| `< 820` по высоте | компактная строка метрик | метрики всегда в одну строку (и так компактны) |
| `< 560` по высоте | метрики скрыты, чипы в popup | метрики скрыты; чипы остаются (фильтр в поле) |
| `< 420` | сортировка и вид в overflow | этих элементов в строке больше нет; поиск получает ширину |
| `< 520` | сортировка/вид только иконками | не актуально |
| `deckGridColumns` | 1 колонка < 600 | без изменений |
| `textScaler` | ад-хок пороги (260 px) | единое правило: крупный кегль → иконка «+», подписи счётчиков в 2 строки |

---

## 3. Список файлов

### 3.1 Обязательные — изменить

| Файл | Действие | Назначение |
|---|---|---|
| `lib/ui/decks/decks_screen.dart` | переработать представление | новая шапка, метрики, поиск/чипы, строка списка, сборка; обработчики и провайдеры остаются |
| `lib/ui/decks/deck_showcase_card.dart` | **создать** | карточка-витрина: монограмма, 2 строки имени, «Обновлена», 3 счётчика, прогресс, «Учить»; свайп оборачивается снаружи |
| `lib/ui/decks/decks_actions_sheet.dart` | **создать** | нижний лист «⋯»: сортировка (4), вид (2), импорт ZIP |
| `lib/ui/components/app_filter_chip.dart` | переработать | эталонный чип 34/13/11, tinted unselected, фокус-кольцо (единственный потребитель — экран «Колоды») |
| `lib/ui/components/app_layout.dart` | расширить | опциональный `horizontalPadding` у `AppPageScaffold` (по умолчанию — текущие 16/24) для полей 20 px |
| `lib/ui/theme/app_tokens.dart` | расширить | палитра экрана (light+dark), `AppRadii.monogram`, `AppSizes.deckCardPadding`, высота чипа, цвета disabled/pressed |
| `lib/ui/theme/app_typography.dart` | расширить | типографические токены эталона (Manrope/Inter, 11…24), fallback дислексии, учёт `AppAdaptive` |
| `lib/ui/shell/app_top_header.dart` | расширить | локальная настройка нижней рамки (Q4), по умолчанию — текущее поведение |
| `lib/ui/shell/app_shell.dart` | изменить | для главной: без рамки App Bar; поиск из оболочки → `decksSearchFocusProvider.request()` (Q4/Q6) |
| `lib/l10n/app_ru.arb` | расширить | 10 новых строк (§4.19); удалить мёртвые (§4.20) |
| `pubspec.yaml` | добавить семейство | `Manrope` (один переменный файл) |
| `assets/fonts/Manrope-Variable.ttf` | **создать** | шрифт заголовков/цифр |
| `assets/fonts/OFL-Manrope.txt` | **создать** | лицензия SIL OFL 1.1 |
| `docs/dependencies.md` | дополнить | запись о Manrope (источник, лицензия, версия, размер, назначение) |
| `docs/decisions/ADR-077-decks-redesign.md` | **создать** | решение: локальная палитра экрана, Manrope, 11 px caps, отступление V5-4, поведение «Учить» (по Q1–Q5) |
| `test/widget/decks/decks_screen_test.dart` | обновить | контракт нового представления без ослабления поведения |
| `test/widget/decks/decks_audit_test.dart` | обновить | D17/D18 + A1 v2 (меню «⋯» → лист) |
| `test/widget/decks/decks_mobile_empty_state_test.dart` | обновить | новая композиция пустого состояния, те же геометрические инварианты |
| `test/widget/decks/create_deck_dialog_test.dart` | обновить | путь «создать» в пустой базе — только кнопка шапки |
| `test/widget/decks/import_export_test.dart` | обновить | импорт открывается из листа «⋯» |
| `test/widget/decks/decks_redesign_test.dart` | **создать** | структура, токены, состояния, поведение |
| `test/widget/decks/decks_adaptive_test.dart` | **создать** | 360/390/430 × кегль 130/150 × длинное имя × большие числа |
| `test/widget/decks/decks_actions_sheet_test.dart` | **создать** | лист: сортировка/вид/импорт, выбранные пункты |
| `test/guards/decks_contrast_test.dart` | **создать** | контраст новых пар light/dark + фиксация значений токенов |
| `tool/screenshots/decks_redesign_test.dart` | **создать** | реальные скриншоты Flutter по матрице §8 (тег `golden`, вне CI) |

### 3.2 Желательные — изменить (небольшие расширения, не влияют на другие экраны по умолчанию)

| Файл | Действие | Зачем |
|---|---|---|
| `lib/ui/components/app_surfaces.dart` | опциональные `iconColor`/`iconBackground` у `AppEmptyState` | «ничего не найдено» — мятный круг как у эталона (иначе остаётся primary) |
| `lib/ui/decks/deck_card_tile.dart` | опциональный `tone` у `AppDeckMonogram` (по умолчанию нейтральный) | мятная монограмма только на витрине; архив не меняется |
| `lib/ui/shell/app_top_header.dart` + `app_shell.dart` | опциональный `flat` (фон `surface`, без нижней рамки) только для ветки 0 | визуальное соответствие app bar эталона (Q4) |
| `lib/ui/state/decks_ui_providers.dart` + `app_shell.dart` | удалить `decksSearchVisibleProvider`/`DecksSearchVisibilityNotifier` | состояние поиска всегда видимо (Q6); shell вызывает `decksSearchFocusProvider.request()` |
| `AGENTS.md` | строка о Manrope на главной | процесс/архитектурное соглашение (после ADR-077) |

### 3.3 Необязательные

| Файл | Зачем |
|---|---|
| `Redesign/implementation/DECKS_VISUAL_QA.md` | отчёт сравнения скриншотов Flutter ↔ Stitch (после реализации) |
| `journal/redesign-4/` (или `journal/redesign-3/`) | журнал итерации реализации: red/green/full-логи |
| `lib/ui/decks/decks_list_row.dart` | вынести строку списка из экрана (если файл станет > ~900 строк) |
| `tool/screenshots/goldens/*` | PNG-эталоны новых кейсов (локально, не в CI) |

### 3.4 Вне области работы (не трогать)

`lib/ui/decks/deck_screen.dart`, `archive_screen.dart`, `deck_actions.dart`,
`deck_modes_sheet.dart`, `lib/ui/router/*`, `lib/domain/*`, `lib/data/*`, `lib/api/*`,
`lib/ui/statistics/*`, `lib/ui/settings/*`, `lib/ui/generation/*`, `lib/ui/session/*`,
`lib/ui/study/*`, `lib/ui/theme/app_theme.dart` (кроме, при Q1-B, палитры — см. решение),
`.github/workflows/ci.yml`, `test/guards/{architecture,ru_strings,contrast_test}` (кроме
дополнения пар — выносим в отдельный файл), `SPEC.md`.

---

## 4. План изменений по компонентам

Легенда: **С** — сохранить, **П** — переработать, **И** — переиспользовать без изменений,
**Н** — новый компонент.

### 4.1 Каркас страницы — П (расширение)

`AppPageScaffold` получает `horizontalPadding` (по умолчанию `null` → текущие 16/24).
Экран передаёт `horizontalPadding: 20` (margin.page), `bottomPadding: 16 + MediaQuery.viewPaddingOf(context).bottom`
(эталон: safe-area + 16). Верхний отступ оставляем 24 (эталон 18) — расхождение 6 px
фиксируется в визуальном QA; менять глобальный каркас не нужно.

### 4.2 Шапка страницы — Н (`_DecksHeader`, приватный)

| Элемент | Спецификация |
|---|---|
| H1 | 24/30 Manrope 700, ls −0.015em, 1 строка, `ellipsis`; `Flexible` |
| Подзаголовок | `decksSubtitleDecks(N)` 12/16 Inter 400, `deckTextSecondary`, отступ 4 сверху |
| Кнопка | «Новая колода» 44 px, padding-x 14, radius 12, фон `deckPrimary`, текст `button.md` 14/18 600 white, иконка `add` 20; при `textScaler > 1.2` или ширине < 360 — только иконка 44×44 с tooltip `decksNewDeck`; **на пустой базе кнопка скрыта** (Q3) |
| Раскладка | `Row(crossAxisAlignment: start)`: `Expanded(titleBlock)` + gap 12 + кнопка (`shrink-0`) |
| Надзаголовок | `decksOverline` не показывается (эталон) |

Ключ `decks-new-deck` сохраняется на кнопке в обоих вариантах.
`AppPageHeader` **не меняется** (используется другими экранами); шапка собирается в
header-слоте `AppPageScaffold`.

### 4.3 Метрики — П (`_DeckMetrics`)

| Элемент | Спецификация |
|---|---|
| Числа | Σ`totalCards`, Σ`dueCards`, Σ(`totalCards − newCards`), число колод; `NumberFormat.decimalPattern('ru')` |
| Стиль числа | 18/22 Manrope 700, `deckTextPrimary`, tabular figures |
| Подписи | caps **12/16** Inter 600, ls 0.04em, `deckTextSecondary`: `decksMetricTotal` («ВСЕГО КАРТОЧЕК»), `deckCounterDue` («К ПОВТОРЕНИЮ»), `decksMetricStudied` («ИЗУЧЕНО»), `decksMetricDecks` («КОЛОД») |
| Разделители | 1 × 28 px, `deckRowDivider`, между четырьмя колонками |
| Раскладка | телефон (< 600) и `textScaler ≥ 1.3` — сетка 2 × 2; широкий экран — `Row` из 4 `Expanded`; подпись переносится без ellipsis |
| Скрытие | первый запуск и фильтрованный пустой результат (как сейчас); при высоте < 560 — скрыть (как сейчас); до загрузки данных (`!summaries.hasValue`) — скрыть, чтобы не мигать нулями |
| Ключи | `decks-kpi-total`, `decks-kpi-due`, `decks-kpi-studied`, `decks-kpi-decks` — все сохраняются |

`AppStatTile` не используется на этом экране (остаётся для статистики).

### 4.4 Поиск и фильтр — П (`_DeckSearchRow`)

- Поле всегда видимо: высота 44, фон `deckSurface`, radius 12, border: нет в покое,
  1.5 px `deckPrimary` в фокусе; лупа 20 (`deckTextSecondary` → `deckPrimary` в фокусе);
  placeholder и текст 14/18 (`text.field`); левый паддинг 12, правый 4.
- Внутри поля справа — кнопка фильтра 44×44 (`Icons.tune`, tooltip `decksFilterTooltip`),
  переключает `decksFiltersVisibleProvider` (сохраняется).
- Кнопка очистки 40×40 (`decksSearchClearTooltip`) при непустом запросе.
- Справа от поля — «⋯» 44×44 (`Icons.more_horiz`, tooltip `decksActionsTooltip`,
  ключ `decks-controls-menu`), открывает лист действий.
- На `< 360` поле сжимается (`Expanded`), кнопки остаются 44.

Сохраняются: `decks-search-field`, `decksSearchClearTooltip`, `enterText` фильтрует сразу,
фокус из оболочки — через `decksSearchFocusProvider`. Иконка-переключатель поиска и
`decksSearchTooltip` удаляются (поле видно всегда); `decksFilterTooltip` остаётся на
кнопке фильтра внутри поля.

### 4.5 Чипы фильтра — П (`AppFilterChip`)

| Параметр | Сейчас | Эталон |
|---|---|---|
| Высота | 36 | 34 (зона 44 через padding 5) |
| Подпись | `labelLarge` 15/20 | 13/18, 600 |
| Бейдж | 14.5/высота ~16, фон onPrimary 18 % / surfaceContainerHighest | 18×18 min-width, radius 999, фон `deckSurface`, текст 11/14 700 |
| Selected | `primary` + onPrimary | `deckPrimary` + white; бейдж: белый фон, `deckPrimary` текст |
| Unselected | `surfaceContainerLow` + onSurfaceVariant + border outlineVariant | `deckPrimaryTint` + `deckTextPrimary`, без рамки; бейдж: белый, `deckTextSecondary` |
| Pressed | InkWell splash | `deckPrimaryTintPressed` |
| Focus | InkWell | кольцо 2 px `deckPrimary` + отступ 2 (в `Stack`, не сдвигает вёрстку) |

Ключи `decks-filter-*` и `count`-контракт сохраняются; `_FilterCounts` не меняется
(счётчики — число колод по категории).

### 4.6 Строка списка — П (`_DeckListHeader` + сортировка)

- «КОЛОДЫ»: 11/14 Inter 700, ls 0.06em, uppercase, `deckTextSecondary` (`decksListTitle`).
- Справа «По срочности ⌄»: 13/18 Inter 600 `deckPrimary` + `expand_more` 16; высота 44;
  `PopupMenuButton<DecksSort>` (ключ `decks-sort-header`, пункты
  `decks-sort-header-{due,progress,cards,name}`), текущий помечен.
- Строка видна только при непустом списке; отступы 16 сверху / 10 снизу.

### 4.7 Карточка-витрина — Н (`DeckShowcaseCard`)

Файл `lib/ui/decks/deck_showcase_card.dart`, публичный виджет, без провайдеров
(все данные и колбэки приходят снаружи). Архивная карточка (`AppDeckCardTile`) не меняется.

| Часть | Спецификация |
|---|---|
| Поверхность | `Material(color: deckSurface, radius 20)`, без рамки и тени; нажатие — оверлей `deckCardPressed` |
| Паддинг | 18 (`AppSizes.deckCardPadding`) |
| Верх | `Row(start)`: монограмма 48×48 (radius 14, фон `deckMintSurface`, буква 20/24 Manrope 700 `deckMintText`) → gap 12 → `Expanded(Column: имя, «Обновлена …»)`, → «⋯» 44 (`deck-menu-{id}`, tooltip `deckMoreActions`) |
| Имя | 19/24 Manrope 700 `deckTextPrimary`, `maxLines: 2`, ellipsis |
| Дата | `deckUpdated(formatRelativeDate(updatedAt))`, 12/16 Inter `deckTextSecondary`, maxLines 1, ellipsis |
| Счётчики | `Row` из 3 `Expanded` + 2 разделителя 1×28 `deckDivider`; число 18/22 Manrope 700: due — `deckPrimary` при > 0, иначе `deckTextPrimary`; «в процессе» = `total − new`; «новых» = `new`; подпись caps 11/14 600 `deckTextSecondary`, `maxLines: 2` (без ellipsis) |
| Прогресс-строка | `deckStudiedOfTotal` 13/18 `deckTextSecondary` слева; `decksProgressPercent` 15/20 Manrope 700 справа (`deckTextPrimary`; 100 % → `deckMintText`) |
| Полоса | `AppProgressBar(value: progress, height: 6, color: deckMintFill, trackColor: deckTrack)`, semantics `decksProgressLabel` |
| Кнопка | full-width × 48, radius 12; **если `dueCards > 0 || newCards > 0`** — filled `deckPrimary`, иконка `play_arrow` + `deckStudyAction` 15/20 600 white, открывает лист режимов; **иначе** («Просмотр», в т.ч. пустая колода) — outlined `deckPrimary` с рамкой 1.5 px, иконка `visibility_outlined` + `deckReviewAction`, открывает экран колоды (Q2). Disabled-состояния нет |
| Пустая колода | над кнопкой строка `deckCardsEmpty` 13/18 `deckTextSecondary`; кнопка — «Просмотр» (Q2), свайп/меню/тап по карточке сохранены |
| Действия | тап по карточке → `onOpen`; «Учить» → `onStudy` (лист режимов); «⋯» → `onMenu`; свайп — снаружи (`Dismissible` с ключом `deck-card-{id}`) |
| Ключи | корень `deck-tile-{id}`, кнопки `deck-study-{id}`, `deck-menu-{id}` — сохраняются |

Вёрстка устойчива к крупному кеглю: верхняя строка `Flexible`, счётчики в `Expanded`,
подписи переносятся, кнопка `FittedBox` не нужен (текст короткий).

### 4.8 Режим «список» — П (минимально)

Компактная строка (`_DeckRow`): имя 16/22 600, дата 12/16, мини-прогресс 4 px,
«Учить» 44 (outlined, primary) + «⋯» 44. Структура сохраняется, меняются только токены
(цвета/типографика/радиус). Эталон не покрывает список; отклонение фиксируется.

### 4.9 Свайп-архивация — И

`Dismissible(direction: endToStart, background: _ArchiveSwipeBackground)` и ключ
`deck-card-{id}` сохраняются; фон — `deckPrimaryTint` с иконкой `archive_outlined`
(`deckTextSecondary`) вместо `errorContainer` (эталон: подложка «Архивировать» светлая).
Поведение и undo-снекбар не меняются.

### 4.10 Нижний лист «⋯» — Н (`decks_actions_sheet.dart`)

`showAppSheet<DecksSheetSelection>` + `AppSheetHeader(title: decksActionsTitle, icon: Icons.tune)`
+ `AppSheetHandle` (обёртка уже даёт ручку).

| Секция | Пункты | Ключи |
|---|---|---|
| Сортировка (`decksSortTooltip` caps) | 4 `ListTile` c `trailing: check`/`selected` | `decks-sort-{due,progress,cards,name}` |
| Вид (`decksViewTitle` caps) | «Сетка» / «Список» | `decks-view-{grid,list}` |
| — | `ListTile(leading: file_download, title: decksImportZipAction)` | `decks-import` |

Выбор закрывает лист и применяет провайдер/импорт. Пункты не «мёртвые»: каждый вызывает
существующую функцию. Лист не должен терять клавиатурный фокус/семантику (ListTile + selected).

### 4.11 Пустое состояние — Н (`_DecksEmptyState`)

| Элемент | Спецификация |
|---|---|
| Отступ сверху | 32 от шапки |
| Круг | 72×72, `deckMintSurface`, иконка `style_outlined` 32 `deckMintText` |
| Заголовок | `decksEmptyTitle` («Пока нет колод») 24/30 Manrope 700, центр |
| Сообщение | `decksEmptyMessage`, 14/20 Inter, `deckTextSecondary`, maxWidth 300, центр |
| Действие 1 | **«Создать колоду»** (`decksCreateDeckAction`): filled 48, radius 12, `deckPrimary`, белый текст 15/20 600, иконка `add`; ключ `decks-empty-create` (Q3) |
| Действие 2 | «Сгенерировать карточки» (`decksCreateGenerate`): outlined 48, radius 12, рамка 1.5 `deckPrimary`, текст 15/20 600, иконка `auto_awesome_outlined`; ключ `decks-empty-generate` |
| Действие 3 | «Импорт» (`decksImportButton`): TextButton 44, иконка `file_download_outlined`; ключ `decks-empty-import` |
| Плашка ИИ | фон `deckPrimaryTint`, radius 12, паддинг 12: `decksWelcomeAiNote` 13/18 `deckTextSecondary` + «Настроить ИИ» (TextButton, 14/18 600, `deckPrimary`, ключ `decks-welcome-ai-setup`), на мобильном — под текстом (сохраняем текущее правило и тест) |
| Шапка | кнопка «Новая колода» **не показывается** при первом запуске (Q3): единственный СТА — «Создать колоду» в пустом состоянии |

### 4.12 «Ничего не найдено» — И (+ опционально)

`AppEmptyState(hero: true, icon: search_off)` с `decksNoResultsForQuery`/`decksNoResults`,
`decksFilterEmptyHint`, кнопкой сброса (`decks-reset-filters`). Допустимое улучшение —
мятный круг (`iconColor: deckMintText`, `iconBackground: deckMintSurface`) через
опциональные параметры; без них поведение и вид остаются текущими.

### 4.13 Загрузка — П (косметически)

`_DecksLoading`: те же скелетоны, но карточка-заготовка собирается локально —
белая поверхность radius 20, паддинг 18, без рамки/тени (как витрина);
высота заготовки ≈ высота витрины. Число заготовок: 1 (телефон), 2–3 (шире).

### 4.14 Ошибка — И

`AppErrorState(message: decksErrorTitle, retry: retry, onRetry: invalidate)` без изменений.

### 4.15 Баннер провайдера — И

`PrimaryProviderBanner` без изменений, позиция — сразу под шапкой (как сейчас),
над метриками; на первом запуске тоже показывается (существующее поведение F7).

### 4.16 Переключатель вида — И (перенос)

`DecksViewMode {grid, list}`, `deckGridColumns` — без изменений; управление переносится в
лист «⋯». Старый сегментный контрол удаляется; `audit2_test.dart` (tool) обновляется:
перед скриншотом списка нужно открыть лист.

### 4.17 Сортировка — И (перенос + дубль)

`DecksSort` + `_sortDecks` без изменений; два входа: строка «По срочности ⌄» (один тап)
и секция листа. Порядок сортировок и подписи (`decksSortDue/Progress/Cards/Name`) сохраняются.

### 4.18 Импорт — И (перенос)

`importDeckZip(context, ref)` без изменений; вызывается из листа. Пункт «Импорт» в шапке
на широком экране удаляется (эталон: импорт — редкое действие в «⋯»); ключ `decks-import`
живёт на пункте листа. **Расхождение:** на десктопе импорт теперь в два действия вместо
одного — эталон сознательно переносит импорт в меню.

### 4.19 Строки ARB — Н (11 ключей)

| Ключ | Значение | Где |
|---|---|---|
| `decksListTitle` | «Колоды» | заголовок списка |
| `decksActionsTitle` | «Действия» | заголовок листа |
| `decksActionsTooltip` | «Действия со списком» | tooltip «⋯» |
| `decksViewTitle` | «Вид» | секция листа |
| `decksImportZipAction` | «Импорт ZIP» | пункт листа |
| `decksCreateDeckAction` | «Создать колоду» | основная кнопка пустого состояния (Q3) |
| `deckCounterDue` | «К повторению» | подпись счётчика и метрики |
| `deckCounterInProgress` | «В процессе» | подпись счётчика |
| `deckCounterNew` | «Новых» | подпись счётчика |
| `deckStudiedOfTotal` | «Изучено {studied} из {total}» | прогресс-строка (int, int) |
| `decksProgressPercent` | «{percent}%» | процент (int) |

Все — русские; `ZIP` входит в allow-list `test/guards/ru_strings_test.dart`.
`{studied}/{total}/{percent}` — именованные подстановки gen-l10n (без ICU-плюрализации).

### 4.20 Строки ARB — удаляемые/переиспользуемые после редизайна

Удалить как мёртвые (после правки тестов): `decksOverline`, `decksMetricDecksLabel`,
`decksFilterMenuItem`, `decksWelcomeTitle`, `decksSearchTooltip`.
`decksMetricDecks` («Колод») остаётся — 4-я метрика (Q2/доп. требования).
Переиспользуются: `decksTitle`, `decksSubtitleDecks`, `decksSearchHint`,
`decksSearchClearTooltip`, `decksFilterTooltip`, `decksFilterAll/New/InProgress/Due`,
`decksSortTooltip`, `decksSortDue/Progress/Cards/Name`, `decksViewGrid/List`,
`decksMetricTotal/Studied`, `decksEmptyTitle`, `decksEmptyMessage`, `decksCreateGenerate`,
`decksImportButton`, `decksWelcomeAiNote`, `decksWelcomeAiAction`, `decksNoResults*`,
`decksSearchResetAction`, `decksFilterEmptyHint`, `decksErrorTitle`, `decksNewDeck`,
`deckStudyAction`, `deckMoreActions`, `deckUpdated`, строки относительных дат
(`formatRelativeDate`), `decksProgressLabel`, `deckCardsEmpty`, `deckRename/Export/ActionArchive/delete`,
`undo`, `retry`, `genericError`.

Проверка после правки: `grep` неиспользуемых ключей и `fvm flutter analyze` (мёртвые
getter'ы gen-l10n не ломают анализ, но чистка обязательна по правилу «нет мёртвых заглушек»).

### 4.21 Централизация стилей — куда что переезжает

| Слой | Где живёт | Что |
|---|---|---|
| Цвета | `AppColors` (функции от `ColorScheme`/`Brightness`) | 16 семантических ролей палитры эталона (light+dark) |
| Радиусы | `AppRadii` | `monogram = 14` (12/20/999 уже есть) |
| Размеры | `AppSizes` | `deckCardPadding = 18`; `AppFilterChip.height = 34`; остальные — существующие (`minTouchTarget`, `buttonHeight`, `buttonHeightLarge`, `progressHeight`, `headerHeight`) |
| Отступы | `AppSpacing` (композиция) | 10 = `xs + 2`, 14 = `sm + 2`, 18 = `md + 2` (идиома проекта; см. `decks_screen.dart:710` и др.) |
| Типографика | `AppTypography` (функции от `BuildContext`) | 13 токенов эталона (§6.2) |
| Чип | `AppFilterChip` | один компонент для экрана |
| Лист | `showAppSheet`/`AppSheetHeader` | без новых стилей |
| Карточка | `DeckShowcaseCard` (экран) | только токены, без сырых значений |

Правило: в новых файлах экрана нет литеральных `Color(...)` и числовых кеглей — только
токены; отступы допускаются как композиция `AppSpacing` (как в существующем коде).

---

## 5. План сохранения функциональности

| # | Функция | Сейчас (код) | После | Подтверждение |
|---|---|---|---|---|
| 1 | Создание колоды | `createDeckManually` из шапки и пустого состояния | из шапки (дубль в пустом убирается, Q3) | `decks_screen_test` «создание», `create_deck_dialog_test` |
| 2 | Поиск | поле по иконке на `< 900`, `setSearch` | поле всегда видимо, тот же `setSearch`/`clearSearch` | `decks_screen_test` «поиск…», `deck_search_action_test` (фокус из оболочки) |
| 3 | Фильтры | 4 чипа, `_FilterCounts` | те же чипы/счётчики, рестайл | `decks_screen_test` «чипы фильтра» |
| 4 | Сортировка | popup в тулбаре | строка «По срочности ⌄» + секция листа | `decks_audit_test` (лист), новый тест порядка |
| 5 | Импорт | кнопка/пункт overflow | пункт листа «⋯» | `import_export_test` (обновляется шаг открытия) |
| 6 | Сетка / список | сегмент в тулбаре | секция листа | `decks_audit_test` (лист), новый тест вида |
| 7 | Запуск обучения | «Учить» → `_startStudy` → лист режимов | без изменений; кнопка full-width, для пустой disabled (Q2) | `deck_screen_test` (лист режимов), новый тест карточки |
| 8 | Доп. действия | «⋯» карточки → `showDeckContextMenu` | без изменений | `decks_screen_test` «контекстное меню» |
| 9 | Свайп-архивация + undo | `Dismissible` + `showArchivedUndoSnackbar` | без изменений (светлая подложка) | `decks_screen_test` «свайп», `exit_paths_test` |
| 10 | Баннер провайдера | `PrimaryProviderBanner` | без изменений | новый тест (брокен-провайдер) |
| 11 | Прогресс и статистика карточки | чип статуса + «Изучено %» + полоса | 3 счётчика + «Изучено N из M» + % + полоса (те же данные) | новый тест карточки |
| 12 | Загрузка / ошибка / пусто / фильтр-пусто | `_DecksLoading`, `AppErrorState`, `_FirstLaunchEmptyState`, `AppEmptyState` | загрузка — скелетон без нулевых метрик; ошибка и «ничего не найдено» без изменений; первое пустое — новая композиция | `decks_screen_test`, `decks_audit_test`, `decks_mobile_empty_state_test` |
| 13 | Переименование / экспорт / удаление | `deck_actions.dart` | без изменений | `decks_screen_test` «контекстное меню» |
| 14 | Деление карточек по состоянию | `total/new/inProgress/due` | «в процессе» = `total − new` (эталон) | тест счётчиков с точными числами |

**Инварианты (не менять):** схема БД, `DriftDeckRepository`, `DeckQuery`, `DeckSummary`,
`DeckFilter`, `DecksSort`, `DecksViewMode`, маршруты, лист режимов, FSRS/сессии/генерация,
`ApiKeyStore`, локализация только `ru`, никаких сетевых вызовов на экране.

**Единственные осознанные изменения поведения (обоснованы эталоном, требуют Q2/Q3):**
disabled «Учить» у колоды без карточек; «Учить» вместо «Просмотра» у выученной колоды;
импорт/сортировка/вид — в листе «⋯» (доступность сохраняется, путь на одно нажатие длиннее
для импорта и вида, но короче для сортировки: она теперь видна).

---

## 6. План работы с типографикой

### 6.1 Manrope

1. Скачать один раз `Manrope[wght].ttf` (Google Fonts, SIL OFL 1.1; проверено:
   `200`, 164 700 Б) в `assets/fonts/Manrope-Variable.ttf`, лицензию — в
   `assets/fonts/OFL-Manrope.txt`.
2. `pubspec.yaml`: семейство `Manrope`, один файл (переменная ось `wght` 200–800;
   Flutter проецирует `FontWeight` в ось — как у Inter, ADR-035/038).
   Без pub-зависимостей, без сетевых загрузок в runtime.
3. `docs/dependencies.md`: источник, версия (по дате коммита в google/fonts), лицензия,
   размер, назначение («заголовки и цифры главной страницы»), политика (ассет в репозитории).
4. Проверка кириллицы: скриншот-тест с «Мои колоды», «Электротехника», «К истории»,
   «Ёжики»; визуальная проверка глифов `Ё`, `й`, `ж`. По каталогу Google Fonts кириллица
   заявлена, но фактическая проверка обязательна: если глифов нет или они «проваливаются» —
   fallback `Inter` 700 с `letterSpacing −0.02em` (R1), решение фиксируется в ADR.
5. Проверка веса: Manrope 700 против 800 (макет жирный); выбрать ближайший по визуалу,
   записать в ADR.

### 6.2 Токены (новые, `AppTypography`)

Все размеры умножаются на `AppAdaptive.factorForContext(context)` (как тема). Пользовательский
`TextScaler` действует поверх. Семейство заголовков/цифр: `Manrope`, кроме режима
дислексии — тогда `OpenDyslexic` (см. 6.4). Текстовые — `Inter`.

| Токен | Семейство | Размер / интерлиньяж | Вес | Трекинг | Применение |
|---|---|---|---|---|---|
| `screenTitle` | display | 24 / 30 | 700 | −0.015em | H1 |
| `deckTitle` | display | 19 / 24 | 700 | 0 | имя колоды |
| `metric` | display | 18 / 22 | 700 | 0 | числа счётчиков/метрик |
| `metricSmall` | display | 15 / 20 | 700 | 0 | процент |
| `labelCaps` | Inter | 12 / 16 | 600 | 0.04em | подписи счётчиков и метрик (Q5) |
| `labelSection` | Inter | 12 / 16 | 700 | 0.06em | «КОЛОДЫ» |
| `bodySm` | Inter | 12 / 16 | 400 | 0 | подзаголовок, «Обновлена…» |
| `bodyMd` | Inter | 13 / 18 | 400 | 0 | «Изучено…», «По срочности» |
| `bodyLg` | Inter | 14 / 20 | 400 | 0 | сообщение пустого состояния |
| `fieldText` | Inter | 14 / 18 | 400 | 0 | поле поиска |
| `buttonLg` | Inter | 15 / 20 | 600 | 0 | «Учить», «Сгенерировать» |
| `buttonMd` | Inter | 14 / 18 | 600 | 0 | «Новая колода», «Импорт» |
| `chipLabel` | Inter | 13 / 18 | 600 | 0 | чипы |
| `badgeLabel` | Inter | 12 / 14 | 700 | 0 | бейдж-счётчик |

Uppercase задаётся в виджете: `Text(label.toUpperCase(), style: labelCaps)` (в ARB строка
хранится в обычном регистре, чтобы её можно было переиспользовать в других контекстах).

### 6.3 Inter — как используется существующая типографика

- Базовый `TextTheme` (Inter) **не меняется**: тело, диалоги, листы, списки других экранов
  остаются как есть. Новые токены читают `Theme.of(context).textTheme` для fallback-цвета и
  семейства, но задают собственные размеры.
- Для цвета подписей используем не `onSurfaceVariant` (v3 `#4A5260`), а `deckTextSecondary`
  (`#646B78`) — только на этом экране.
- `AppTypography.caption/overline/numeric` остаются для остальных экранов;
  на новом экране не используются (кроме, возможно, `tabularFigures`).

### 6.4 Дислексия

`AppTheme._build` в конце делает `textTheme.apply(fontFamily: OpenDyslexic)`. Токены
определяют семейство так: если `Theme.of(context).textTheme.bodyMedium?.fontFamily ==
AppTypography.dyslexiaFontFamily`, display-токены берут `OpenDyslexic`, иначе `Manrope`.
Тест: `AppTheme.light(dyslexiaFont: true)` + экран в `M3ETheme` (как в `appBuilderWith`)
→ `screenTitle.fontFamily == 'OpenDyslexic'`. Inter-токены не меняются (они и так читают
тему). Это сохраняет правило ADR-019: переключатель не ломает иерархию.

### 6.5 Кегль содержательных подписей

Решение **Q5**: Stitch использует 11 px для caps-подписей — механически не переносим.
Минимум для содержательных подписей — **12 px** (`labelCaps`, `labelSection`, `badgeLabel`),
основной и второстепенный текст — 12–14 px и выше. Ограничения:
- подписи не мельче 12 px; эллипсис на подписях не применяется (перенос строк);
- контраст ≥ 4,5 : 1 (`deckTextSecondary` на `deckCanvas`/`deckSurface` — 5,00/5,36);
- масштаб 130 % и 150 % — обязательные тесты (`decks_adaptive_test`), карточка растёт,
  переносы подписей допускаются;
- при системном масштабе < 100 % подпись не опускается ниже 10,8 px — фиксируется в ADR,
  визуально проверяется вручную (вне обязательной матрицы).

---

## 7. План адаптивности

### 7.1 Правила

| Диапазон / условие | Правило |
|---|---|
| Любая ширина экрана «Колоды» | поля страницы 20; контент — одна колонка ≤ 600 |
| ≥ 600 | `deckGridColumns`: 2 (600–899), 3 (900–1699), 4 (1700–2199), 5 (≥ 2200) — без изменений; витрина растягивается на колонку |
| Шапка | H1 `Flexible` (1 строка, ellipsis) + кнопка `shrink-0`; `textScaler > 1.2` → кнопка-иконка «+» 44 с tooltip |
| Метрики | 3 `Expanded`; разделители 1×28; подписи `maxLines: 2` |
| Поиск | поле `Expanded` (минимум ~160 px), фильтр 44 внутри, «⋯» 44 снаружи |
| Чипы | `Wrap`, gap 8/8; 4 чипа на 360/390/430 всегда в 2 строки (ожидаемо) |
| Карточка | 100 % ширины; верх `Row` с `Flexible`; счётчики 3 `Expanded`; подписи переносятся |
| Низ | `bottomPadding = 16 + viewPadding.bottom`; список не заходит под системную панель |
| Высота < 560 | метрики скрываются (как сейчас); чипы не прячутся |
| Первый запуск / фильтр-пусто | метрики и строка списка скрыты |
| Тёмная тема | производные dark-токены; проверка контраста и скриншот |
| `MediaQuery.disableAnimations` | новых анимаций нет; свайп/лист используют системные |

### 7.2 Ожидаемое поведение по размерам (для тестов)

| Размер | Контент | Ключевые проверки |
|---|---|---|
| 360 × 800 | 320 | нет overflow; H1 + кнопка в строке (при 100 %); подпись «К ПОВТОРЕНИЮ» в 2 строки; 1 карточка на экран |
| 390 × 844 | 350 | эталон; всё в 1 строку, кроме чипов (2 строки) |
| 430 × 932 | 390 | те же правила; чипы по-прежнему 2 строки; 2 карточки видны |
| 390 × 844 @150 % | 350 | кнопка-иконка; H1 ellipsis; счётчики в 2 строки; «Учить» целиком |
| 1280 × 800 | — | smoke: 3 колонки, нет overflow (десктоп вне задачи) |

---

## 8. План тестирования

### 8.1 Матрица (обязательная)

| # | Состояние | Размер | Кегль | Что проверяем | Скриншот |
|---|---|---|---|---|---|
| 1 | 1 колода | 390×844 | 100 % | эталонная композиция, «Изучено 4 из 32», 13 %, мятная полоса | `decks_final_1deck_390` |
| 2 | 1 колода | 360×800 | 100 % | нет overflow, переносы подписей | `decks_360x800` |
| 3 | 1 колода | 430×932 | 100 % | нет overflow, 2 карточки | `decks_430x932` |
| 4 | 5 колод | 390×1666 (полный контент) | 100 % | плотность, повторяемость, прокрутка | `decks_final_5decks_390_full` |
| 5 | 6 колод | 360×800 | 100 % | прокрутка до низа, нижний отступ | `decks_6decks_360` |
| 6 | Пусто | 390×844 | 100 % | круг 72, 2 действия, плашка ИИ | `decks_final_empty_390` |
| 7 | Пусто | 360×800 | 100 % | геометрия блока ИИ (тест) | — |
| 8 | 1 колода | 390×844 | 130 % | нет overflow; переносы счётчиков | `decks_text130_390` |
| 9 | 1 колода | 390×844 | 150 % | кнопка-иконка, H1 ellipsis, карточка выросла | `decks_text150_390` |
| 10 | 1 колода | 360×800 | 150 % | самый тесный кейс | `decks_text150_360` |
| 11 | Длинное имя (2 строки + …) | 390×844 | 100 % | высота карточки не растёт выше 2 строк | `decks_long_name` |
| 12 | Большие числа (12 345 / 6 000 / 999) | 390×844 | 100 % | нет overflow, разряды | `decks_big_numbers` |
| 13 | Открыт лист «⋯» | 390×844 | 100 % | сортировка/вид/импорт, галочки | `decks_actions_sheet` |
| 14 | Поиск «Исп» | 390×844 | 100 % | фильтрация, кнопка очистки | `decks_search` |
| 15 | Фильтр «Срок наступил» (пусто) | 390×844 | 100 % | пустое с «Сбросить поиск» | `decks_filter_empty` |
| 16 | Сетка / список | 390×844 | 100 % | переключение через лист | `decks_list_mode` |
| 17 | Свайп-архивация + undo | 390×844 | 100 % | архивирование и возврат; снекбар с «Отменить» | `decks_swipe_snackbar` |
| 18 | Баннер провайдера | 390×844 | 100 % | баннер над метриками, без overflow | `decks_provider_banner` |
| 19 | Загрузка | 390×844 | 100 % | скелетон без «0»-метрик; поиск видим | `decks_loading` |
| 20 | Ошибка | 390×844 | 100 % | `AppErrorState` + «Повторить» | `decks_error` |
| 21 | Тёмная тема | 390×844 | 100 % | читаемость, контраст | `decks_dark_390` |
| 22 | Десктоп-smoke | 1280×800 | 100 % | 3 колонки, нет overflow | `decks_desktop_1280` |

Скриншоты — **реальные Flutter-рендеры** (goldens через `expectLater(matchesGoldenFile)`),
а не HTML-стенд. Шрифты: Inter и Manrope из `assets/fonts`, MaterialIcons — из
`build/windows/.../flutter_assets` (как в `tool/screenshots/audit2_test.dart`) либо из кэша FVM.
Эталон Stitch: PNG 780×1768 (логически 390×884 при dpr 2) — для пиксельного сравнения
рендерим отдельный кадр `390×884@2x`; для матрицы — заявленные 360×800/390×844/430×932.

### 8.2 Тестовые файлы

**Обновить (без ослабления):**

| Файл | Что меняется | Что обязано остаться |
|---|---|---|
| `decks_screen_test.dart` | поиск без тапа по иконке; `decks-empty-create` → `decks-new-deck`; вместо `deckCardCount`/`deckDueCount` — счётчики (метки + числа); KPI без `decks-kpi-decks`; пустое — `decksEmptyTitle`/`decksEmptyMessage` | все сценарии: loading/error/empty/success, поиск, чипы, фильтр-иконка, свайп, создание, меню, удаление, навигация |
| `decks_audit_test.dart` | D17 без тапа поиска; A1 v2: «⋯» → лист → `decks-sort-due`/`decks-view-list` | D17 (сброс), D18 (`deckCardsEmpty`), отсутствие overflow на 260×562 |
| `decks_mobile_empty_state_test.dart` | заголовок `decksEmptyTitle`; ключи без `decks-empty-create`; блок ИИ — новый контейнер | кнопка ИИ под текстом на 360/390, ширина текста ≥ 220/240, левый край ≤ 37, отсутствие overflow на 150 % |
| `create_deck_dialog_test.dart` | пустая база: тап `decks-new-deck` | диалог открывается/закрывается, экран не выпадает, имя создаётся |
| `import_export_test.dart` | `startImport`: открыть «⋯» → `decks-import` | отмена/предпросмотр/успех/ошибки импорта |

**Добавить:**

| Файл | Проверки |
|---|---|
| `decks_redesign_test.dart` | шапка (H1+кнопка+подзаголовок), 3 метрики без `decks-kpi-decks`, поиск всегда видим, чипы, карточка (счётчики 4/9/3 для total 12/new 3/due 4, «Изучено 9 из 12», 75 %, значение прогресса, full-width «Учить»), акцент due, пустая колода (сообщение + disabled), выученная колода (Q2), лист «⋯», строка сортировки, баннер, фильтр-пусто, навигация |
| `decks_adaptive_test.dart` | 360/390/430 × 1/6 колод; 130/150 % на 360/390; длинное имя (maxLines 2 + ellipsis); большие числа; нижний отступ; отсутствие `RenderFlex` overflow; десктоп-smoke 1280 |
| `decks_actions_sheet_test.dart` | открытие/закрытие, отметки текущих sort/view, применение сортировки и вида, вызов импорта (`FakeFileGateway`), доступность (tooltip/selected) |
| `test/guards/decks_contrast_test.dart` | пары light/dark ≥ 4,5 (текст) / ≥ 3 (графика), фиксация hex-значений токенов и Manrope-токенов (кегль/семейство/вес) |

### 8.3 Guard-тесты

- `test/guards/contrast_test.dart` не меняем; новые пары — в отдельном
  `decks_contrast_test.dart` (подключить туда же хелпер `contrastRatio`).
- `ru_strings_test`, `architecture_test`, `no_secrets_test` обязаны остаться зелёными
  (новые файлы: `material_ui`-импорт, без framework Material, без литералов в `Text`).
- Проверка отсутствия мёртвого состояния: после Q6 — тест `grep`-типа не нужен,
  достаточно анализатора (неиспользуемые приватные члены ловятся `unused_element`).

### 8.4 Команды (обязательный прогон реализации)

```bash
fvm flutter pub get
fvm flutter gen-l10n
fvm flutter build windows --debug                     # для MaterialIcons в харнессе
fvm dart format lib test tool integration_test
fvm flutter analyze                                   # 0 issues
fvm flutter test --no-pub --exclude-tags golden,live  # полный прогон
fvm dart run tool/coverage_check.dart --min=80        # покрытие
fvm flutter test tool/screenshots/decks_redesign_test.dart --no-pub --update-goldens
```

Сравнение скриншотов: визуально с `Redesign/screens/decks/final_*.png` и
`adaptive_*.png`; расхождения — списком в `DECKS_VISUAL_QA.md` (обязательный артефакт
реализации), с указанием «принято/исправлено».

---

## 9. Риски

| # | Риск | Вер. | Влияние | Смягчение |
|---|---|---|---|---|
| R1 | Manrope: лицензия/размер APK/кириллица/вес | низк. | среднее | лицензия в репозитории, скриншот-проверка «Ё/ж/й», +165 КБ (~0,16 % APK), fallback Inter 700 |
| R2 | Локальная палитра расходится с глобальной (синий/фон) | средн. | среднее | Q1: scoped-токены + комментарий в `app_tokens`; глобальная унификация — отдельная задача |
| R3 | 11 px подписи vs прежнее правило 13 px | средн. | средн. | Q5 + контраст-тест + скриншоты 130/150 %; основной текст не мельче 13 |
| R4 | Старые тесты фиксируют прежнее представление | выс. | средн. | таблица обновлений §8.2: меняем **представление**, сохраняем поведенческие assert'ы; запрет удалять тесты без замены |
| R5 | Общие компоненты (`AppPageScaffold`, `AppFilterChip`, `AppDeckMonogram`) | низк. | высок. | параметры только с дефолтом = текущее поведение; `AppFilterChip` — единственный потребитель; `archive_screen_test` и тесты статистики/настроек остаются зелёными |
| R6 | «Учить»/«Просмотр» и пустая колода (Q2) | средн. | средн. | решение владельца; один `if`; тест на оба состояния |
| R7 | Импорт/вид требуют лишнего шага | низк. | низкое | эталонное решение; клавиатурно/скринридером доступно; тест листа |
| R8 | Тёмная тема не проектировалась | средн. | средн. | производные dark-токены + контраст-тест + скриншот; при желании — отдельный дизайн позже |
| R9 | Скриншоты локальны (Windows), golden вне CI | выс. | низкое | харнесс в `tool/`, фиксированные размеры/шрифты, команда в §8.4; артефакты PNG прикладываются к отчёту |
| R10 | Overflow при 130–150 % (счётчики/шапка) | средн. | высок. | `Flexible`/`Wrap`/2 строки подписей, тесты на 360/390 × 130/150, иконка-«+» |
| R11 | Проекция M3E ломает семейство/дислексию | низк. | средн. | проверено по исходникам M3E; тест токенов внутри `appBuilderWith`; без `ThemeExtension` |
| R12 | Длинные имена/большие числа | средн. | средн. | `maxLines: 2` + ellipsis, `NumberFormat`, тесты |
| R13 | Смешение двух карточек колоды (витрина + архивная) | средн. | низкое | общая монограмма/прогресс; архив не меняется; конвергенция — отдельной задачей |
| R14 | Scope creep (глобальная палитра/оболочка) | средн. | средн. | §3.4 «вне области», Q1/Q4 решаются отдельно |

---

## 10. Критерии приёмки

**Функциональность (без регрессий):**

1. Все пункты §5 подтверждены тестами: создание, поиск, фильтры, сортировка, импорт,
   сетка/список, запуск обучения (лист 8 режимов), меню карточки (4 действия),
   свайп-архивация + undo, баннер провайдера, три состояния загрузки/ошибки/пустоты,
   фильтр-пусто.
2. Нет изменений в `lib/domain`, `lib/data`, `lib/api`, схеме БД, FSRS, генерации,
   маршрутах; `git diff --stat` не выходит за список §3.
3. Ключи из §1.5 сохранены; осознанно изменены только `decks-empty-create` (Q3),
   `decks-kpi-decks` и `decksSearchTooltip` (Q6/удаление дублей).

**Визуал:**

4. Скриншоты 390×844 (1 колода), 5 колод, пусто совпадают с эталоном по композиции,
   иерархии, палитре и размерам; расхождения перечислены и обоснованы в `DECKS_VISUAL_QA.md`.
5. Токены палитры совпадают с `FINAL_DESIGN` §3 (hex), проверено тестом значений;
   контраст всех текстовых пар ≥ 4,5 : 1 (light+dark), полосы ≥ 3 : 1.
6. Типографика: H1 24/30 Manrope 700; имя колоды 19/24; числа 18/22; caps 11/14;
   «Изучено N из M» 13/18; «Учить» 15/20; чипы 13/18; Manrope фактически применяется
   (тест семейства + скриншот кириллицы).
7. Геометрия: поля 20, карточка radius 20/padding 18, монограмма 48/radius 14,
   «Учить» 100 % × 48, полоса 6, чип 34, зоны нажатия ≥ 44.
8. Тёмная тема функционально читаема (скриншот), без «белых пятен».

**Адаптивность и доступность:**

9. Матрица §8.1 (22 кейса) пройдена; на 360/390/430 при 100/130/150 % нет
   `RenderFlex overflow` и горизонтального скролла.
10. Длинное имя — максимум 2 строки с «…»; большие числа не ломают счётчики.
11. Нижняя карточка не обрезается системной панелью (`safe-area + 16`).
12. Все интерактивные элементы ≥ 44×44, есть tooltip/semantics; подписи счётчиков
    читаются скринридером (число + подпись одним смысловым блоком).

**Качество и процесс:**

13. `fvm flutter analyze` — 0 issues; `dart format` — 0 changed.
14. `fvm flutter test --exclude-tags golden,live` — зелёный, без ослабленных тестов;
    покрытие ≥ 80 %.
15. Guard-тесты зелёные; добавлен `decks_contrast_test.dart`.
16. `pubspec.yaml` — только семейство `Manrope` (без новых pub-зависимостей);
    `docs/dependencies.md` и ADR-077 обновлены.
17. Скриншоты Flutter приложены к отчёту (пути), команда воспроизводима.
18. Обновлены `Redesign/journal/STATE.md` и (после реализации) журнал итерации.

---

## 11. Открытые решения (требуют утверждения до реализации)

| # | Вопрос | Варианты | Рекомендация |
|---|---|---|---|
| Q1 | Палитра: менять глобальные `lightSurface`/`lightPrimary` или ввести локальные токены страницы? | A) scoped-токены экрана (фон/синий/мята/secondary только здесь); B) глобально `#F8F7F2`/`#315DEB` | **УТВЕРЖДЕНО: A** (REDESIGN-04) |
| Q2 | «Учить» для колоды без due / без карточек | A) всегда «Учить»; B) сохранить «Просмотр» для выученной | **УТВЕРЖДЕНО: B** — «Учить» при доступной сессии, иначе «Просмотр» (без disabled) |
| Q3 | Убрать дубль «Создать» из пустого состояния? | A) убрать; B) оставить третью кнопку | **УТВЕРЖДЕНО: обратное A** — «Создать колоду» остаётся основной, кнопка шапки скрывается только на пустой базе |
| Q4 | App bar на главной: | A) опциональная рамка; B) оставить белый с рамкой | **УТВЕРЖДЕНО: A** — опция рамки, на главной без нижней рамки |
| Q5 | Caps-подписи 11 px | A) 11 px; B) 12 px | **УТВЕРЖДЕНО: B** — минимум 12 px для содержательных подписей |
| Q6 | `decksSearchVisibleProvider` | A) удалить после проверки; B) оставить | **УТВЕРЖДЕНО: A** — ссылки проверены, фокус через `decksSearchFocusProvider` сохраняется |
| Q7 | Типографические токены | A) локальные токены; B) переписать `TextTheme` | **УТВЕРЖДЕНО: A** — M3E, дислексия, Manrope/Inter сохраняются |

После утверждения Q1–Q7 план становится контрактом реализации; любые отклонения — через
ADR-077 и обновление этого документа.

---

## 12. Реализация REDESIGN-04 — статус и факты

**Статус:** реализовано (2026-12-03). Этапы A–F пройдены; ниже — что фактически сделано
и чем реализация отличается от предварительного плана.

### 12.1 Этапы

| Этап | Содержание | Результат |
|---|---|---|
| A | локальные токены палитры и типографики, Manrope, guard-тесты | `app_tokens`, `app_typography`, шрифт + OFL, `decks_contrast_test` |
| B | шапка и метрики | `_DecksHeader`, `_DeckMetrics` (4 KPI, 2 × 2 на телефоне), опции App Bar |
| C | поиск, фильтр, лист действий | постоянно видимый поиск, фильтр внутри поля, `decks_actions_sheet` |
| D | карточка и список | `DeckShowcaseCard`, компактная строка, свайп-подложка |
| E | пустое состояние | круг 72, «Создать колоду», генерация, импорт, плашка ИИ |
| F | адаптивность, скриншоты, документы | тесты 360/390/430 и 130/150 %, 19 PNG, отчёт |

### 12.2 Фактическая проверка

- `fvm flutter test --no-pub --exclude-tags golden,live` — **3724 passed + 1 skipped**.
- `fvm flutter analyze --no-pub` — **No issues found!**
- `fvm dart format lib test tool integration_test` — применён (11 файлов).
- `fvm flutter build windows --debug` — `build/windows/x64/runner/Debug/cardflow.exe`.
- Скриншоты: `Redesign/implementation/screenshots/` (19 реальных рендеров Flutter,
  см. `IMPLEMENTATION_REPORT.md`).

### 12.3 Отличия реализации от плана (осознанные)

1. **KPI 2 × 2 на телефоне.** 4 колонки на 360–390 px рвут «К ПОВТОРЕНИЮ» посреди слова;
   на телефоне панель перестроена в 2 × 2 (все четыре значения), на широком экране —
   одна строка из четырёх.
2. **Крупный кегль в карточке.** При `textScaler ≥ 1.3` счётчики идут вертикально,
   «⋯» переезжает из верхней строки в строку прогресса — имя колоды получает всю ширину
   и длинные слова не рвутся.
3. **App Bar.** Кроме рамки (Q4) шапка главной получила фон тёплого полотна
   (`backgroundColor`), иначе белая полоса читалась отдельным блоком; остальные экраны
   используют прежний фон/рамку.
4. **Пустое состояние.** Иконка — `layers_outlined` (ближе к макету), плашка ИИ — без
   декоративной иконки (как в макете); текст и действие сохранены.
5. **Дата.** Добавлен `formatRelativeDateInline` («Обновлена сегодня» — строчная),
   `formatRelativeDate` для самостоятельных подписей не менялся.
6. **Чипы.** Те же компоненты, но 34 px, 13/18, белый бейдж; «Срок наступил» больше не
   красный (в макете нейтральный) — параметр `danger` удалён из `AppFilterChip`
   (единственный потребитель — этот экран).
7. **Мёртвые строки ARB не удалялись** в этой итерации (кроме неиспользуемого
   `decksSearchVisibleProvider`); чистка — отдельным шагом, чтобы не смешивать
   с редизайном (см. «Ограничения»).
8. **Golden-тесты** не добавлены в CI (как и раньше): скриншоты генерируются локально
   в `tool/` и прикладываются к отчёту.

### 12.4 Файлы (фактически)

`lib/ui/decks/decks_screen.dart` (переписан), новые `deck_showcase_card.dart`,
`decks_actions_sheet.dart`; `app_filter_chip.dart`, `app_layout.dart`,
`shell/app_top_header.dart`, `shell/app_shell.dart`, `state/decks_ui_providers.dart`,
`theme/app_tokens.dart`, `theme/app_typography.dart`, `theme/app_theme.dart`,
`format/app_dates.dart`, `decks/deck_card_tile.dart`, `l10n/app_ru.arb`,
`l10n/app_localizations*.dart` (генерация), `pubspec.yaml`, `docs/dependencies.md`,
`docs/decisions/ADR-077-decks-redesign.md`, `assets/fonts/Manrope-Variable.ttf`,
`assets/fonts/OFL-Manrope.txt`, 5 обновлённых и 4 новых теста, скриншот-харнесс.
Другие экраны, домен, данные, API, маршруты и БД не изменялись.

---


## Приложение A. Карта токенов (light / dark)

| Роль | Light | Dark | Назначение |
|---|---|---|---|
| `deckCanvas` | `#F8F7F2` | `#0B0E13` | фон страницы |
| `deckSurface` | `#FFFFFF` | `#151A22` | карточка, поле поиска |
| `deckPrimary` | `#315DEB` | `#7FA5FF` | кнопки, акценты, selected |
| `deckOnPrimary` | `#FFFFFF` | `#06143A` | текст на primary |
| `deckPrimaryTint` | `#F1F4FE` | `#1B2438` | невыбранные чипы, плашка ИИ |
| `deckPrimaryTintPressed` | `#E4E9FD` | `#24304A` | нажатие чипа |
| `deckPrimaryDisabled` | `#C7D3F8` | `#2C3A5E` | disabled primary |
| `deckMintSurface` | `#E7F7F0` | `#123A31` | монограмма, круг пустого |
| `deckMintText` | `#0C7057` | `#7FE3C4` | буква, иконка, 100 % |
| `deckMintFill` | `#0F8A6B` | `#5CD3BC` | заливка прогресса |
| `deckTrack` | `#ECEBE6` | `#222833` | трек прогресса |
| `deckCardDivider` | `#F0EFEA` | `#222833` | разделитель счётчиков |
| `deckRowDivider` | `#E4E5EB` | `#2A3140` | разделитель метрик |
| `deckTextPrimary` | `#252A35` | `#E7EAF0` | заголовки, числа |
| `deckTextSecondary` | `#646B78` | `#B9C0CC` | подписи, дата |
| `deckCardPressed` | `#FAFAF8` | `#1B2028` | нажатие карточки |

Проверенные отношения (WCAG 2.1): `#252A35/#F8F7F2` 13,40; `#646B78/#F8F7F2` 5,00;
`#646B78/#FFFFFF` 5,36; `#646B78/#F1F4FE` 4,88; `#315DEB/#FFFFFF` 5,39;
`#315DEB/#F1F4FE` 4,91; `#0C7057/#E7F7F0` 5,46; `#0C7057/#FFFFFF` 6,05;
`#0F8A6B/#ECEBE6` 3,61 (графика).
Dark: `#E7EAF0/#151A22` 14,49; `#E7EAF0/#1B2438` 12,85; `#B9C0CC/#151A22` 9,54;
`#B9C0CC/#0B0E13` 10,56; `#7FE3C4/#123A31` 8,17; `#5CD3BC/#222833` 8,10;
`#06143A/#7FA5FF` 7,47; `#7FA5FF/#0B0E13` 8,03.
Замечание: белый текст на disabled `#C7D3F8` даёт 1,49 : 1 — это допустимо для disabled
(WCAG 1.4.3 применяется к активным контролам), но кнопка в этом состоянии должна иметь
`Semantics(enabled: false)` и не быть интерактивной.

## Приложение B. Новые строки ARB (точные значения)

```json
"decksListTitle": "Колоды",
"decksActionsTitle": "Действия",
"decksActionsTooltip": "Действия со списком",
"decksViewTitle": "Вид",
"decksImportZipAction": "Импорт ZIP",
"deckCounterDue": "К повторению",
"deckCounterInProgress": "В процессе",
"deckCounterNew": "Новых",
"deckStudiedOfTotal": "Изучено {studied} из {total}",
"decksProgressPercent": "{percent}%"
```

Метаданные `@…`: `placeholders` типов `int` для `deckStudiedOfTotal` и `decksProgressPercent`.

## Приложение C. Порядок работ (следующая итерация)

1. **Red:** `test/guards/decks_contrast_test.dart` + тест токенов/типографики (падают).
2. **Green:** токены палитры, `AppTypography`-токены, Manrope (asset/pubspec/docs), ADR-077.
   Гейты: analyze/test/format.
3. **Red/Green:** `AppFilterChip` под эталон + тест чипа.
4. **Red/Green:** `DeckShowcaseCard` (счётчики, прогресс, «Учить», пустая колода) + тесты.
5. **Red/Green:** композиция экрана (шапка, метрики, поиск/чипы, строка списка, сборка,
   состояния) + обновление существующих тестов.
6. **Red/Green:** лист «⋯», пустое состояние, удаление `decksSearchVisibleProvider` (Q6),
   обновление тестов импорта/создания.
7. **Verify:** полный прогон, покрытие, `decks_adaptive_test`, скриншот-харнесс,
   `DECKS_VISUAL_QA.md`, `journal/STATE.md`, коммиты по шагам.
