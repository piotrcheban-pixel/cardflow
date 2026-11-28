# Итоги итерации «Фикс BottomSheet и Экран Архива» (2026-11-28)

**Задача:** owner-note — приложение стабильно, но в меню выбора режима сверху
висит серая полоска (drag handle), а архивные колоды можно только архивировать,
посмотреть архив нельзя. Нужны: аккуратная ручка листа, экран «Архив» с
восстановлением и удалением навсегда, пункт в боковой панели и мобильном меню,
локализация, тесты, analyze/format/тесты, push + CI, Windows-релиз и живая
проверка. Решения — `docs/decisions/ADR-058-archive-screen-and-compact-sheet-handle.md`;
ограничения — L246, L247.

## 1. Факты старта

| Факт | Значение |
|---|---|
| Ветка / HEAD | `main`, `af581c0` (док 1.0.3+4), дерево без изменений в `lib/`/`test/` |
| Baseline | 3322 passed + 21 skipped, покрытие 90,9 %, `schemaVersion = 3` |
| Версия | `1.0.3+4`, `appVersion = '1.0.3'` |
| Данные владельца | `%APPDATA%\ru.example\cardflow\cardflow\cardflow.sqlite`: 14 колод, 1 архивная (`archived_at = 1795097591343`), 392 карточки, 448 повторений, 163 медиа, `integrity_check = ok` |

## 2. Диагностика (факты, не гипотезы)

1. **Полоска — двойная и с 48 px полосой.** `showAppDetentSheet` не передавал
   `showDragHandle`, поэтому `showModalBottomSheet` брал
   `BottomSheetThemeData.showDragHandle = true` (`lib/ui/theme/app_theme.dart`).
   По исходнику Flutter (`packages/flutter/lib/src/material/bottom_sheet.dart`,
   3.47.9) при `showDragHandle = true` лист получает стандартную ручку **и**
   `Padding(top: kMinInteractiveDimension)` — 48 px над содержимым. Внутри этой
   полосы `showAppDetentSheet` рисовал **вторую** ручку 32×4 px
   (`app-detent-sheet-handle`), а заголовок «Выберите режим» начинался ниже 48 px.
2. **Архив недоступен из UI.** `archiveDeck`/`unarchiveDeck` существуют,
   `DeckQuery.includeArchived` уже умеет отдавать архивные колоды (ADR-007),
   но ни одного экрана/маршрута/пункта меню к ним не было: после 8-секундного
   undo-снекбара архивная колода исчезала из интерфейса навсегда.
3. **Данные владельца уже содержат архивную колоду** «Тест карточек с
   картинками» (15 карточек, `archived_at` 19.11.2026) — она стала живой
   фикстурой проверки, БД не подменялась.

## 3. Что сделано

### 3.1 Ручка листа (шаг 1)

- `AppSheetHandle` (`lib/ui/components/app_dialogs.dart`): 24×3 px,
  `onSurfaceVariant` 20 % непрозрачности, 6 px сверху и 2 px снизу; ключ
  `app-sheet-handle`.
- `showAppSheet` и `showAppDetentSheet` открывают лист с
  `showDragHandle: false` и ставят `AppSheetHandle` над содержимым; заголовок
  идёт сразу под ручкой. Свайп вниз сохранён (`DraggableScrollableSheet` /
  `enableDrag`).
- В `BottomSheetThemeData` `showDragHandle: false`; меню «+ Добавить
  провайдера» (`generation_settings_screen.dart`) переведено с собственного
  `showModalBottomSheet` на общий `showAppSheet` — иначе у него осталась бы
  стандартная полоска.
- Тест `app_sheet_test.dart`: ровно одна ручка, её верх ≤ 8 px от кромки,
  ширина ≤ 28, высота ≤ 4, заголовок начинается ≤ 36 px от кромки и не
  перекрывает ручку; отдельная проверка для `showAppSheet`.

### 3.2 Экран «Архив» (шаг 2)

- `lib/ui/decks/archive_screen.dart` — `Scaffold` + `AppBar` (выход виден
  всегда) + `AppPageScaffold`: заголовок «Архив колод», счётчик
  `archiveSubtitleDecks`, состояния loading (скелетоны карточек) / error
  («Повторить») / empty (объяснение и «К колодам») / data.
- `archivedDeckSummariesProvider` (`decks_ui_providers.dart`) берёт
  существующий `watchSummaries(query: DeckQuery(includeArchived: true))`,
  отбирает `Deck.isArchived` и сортирует по `archived_at` (свежие выше).
  Схема БД, `DeckQuery` и репозиторий не менялись.
- Карточка колоды вынесена в `lib/ui/decks/deck_card_tile.dart`
  (`AppDeckCardTile`, `AppDeckMonogram`, `deckGridColumns`) и используется
  **обоими** экранами. Архивная карточка: чип «В архиве», дата «Архивирована
  {дата}», кнопка «Восстановить»; «Учить» у неё нет.
- Меню (`⋮` и тап по карточке — один лист): «Восстановить»
  (`unarchiveDeck`, снекбар `archiveRestoredMessage`) и «Удалить навсегда»
  (общий `deleteDeckWithConfirmation`, снекбар `archiveDeletedMessage`).
- Маршрут `/archive` (`AppRoutes.archivePath`, name `archive`) — верхнего
  уровня, как `/generate` и `/constructor`.
- Попутно: `Wrap` сетки не сжимается и не центрируется, если колод меньше
  строки — карточка выровнена по левому краю с заголовком (тест в
  `archive_screen_test.dart`); порог переноса подвала карточки масштабируется
  с кеглем — на 390 px при 150 % подпись «Восстановить» давала overflow 9,2 px
  (тест на узком экране).

### 3.3 Навигация и локализация (шаг 3)

- Пункт «Архив» (`Icons.archive_outlined/archive`) — в постоянной боковой
  панели, мобильном `Drawer` и рейке 640–1024 px (`app_sidebar.dart`).
- ARB (`app_ru.arb`): `navArchive`, `archiveTitle`, `archiveSubtitleDecks`
  (ICU plural), `archiveBackTooltip`, `archiveErrorTitle`, `archiveEmptyTitle`,
  `archiveEmptyMessage`, `archiveEmptyAction`, `archiveRestoreAction`,
  `archiveDeleteForeverAction`, `archiveRestoredMessage`,
  `archiveDeletedMessage`, `deckArchivedChip`, `deckArchivedOn`; сгенерированы
  `app_localizations*.dart`. Литералов в виджетах нет — guards зелёные.

## 4. TDD и гейты

| Фаза | Лог | Результат |
|---|---|---|
| Красная (ручка) | `red-sheet.txt` | assertion-level: `Found 0 widgets with key 'app-sheet-handle'` |
| Зелёная (ручка) | `green-sheet.txt`, `green-sheet-related.txt` | 20 + 32 теста зелёные |
| Красная (архив) | `red-archive.txt`, `red-shell-archive.txt` | compile-level (новые `ArchiveScreen`/ARB) |
| Зелёная (архив) | `green-archive*.txt`, `green-decks-all.txt` | 10 архивных, 91 колоды/оболочки зелёные |
| Router | `green-router-unit.txt` | 18 верхнеуровневых маршрутов, имя `archive` |
| `analyze --no-pub lib test tool` | `analyze-final.txt` | **No issues found!** |
| `dart format --set-exit-if-changed lib test tool` | `format-final.txt` | **0 changed** (758 файлов) |
| Полный прогон | `green-full.txt` | **3336 passed + 21 skipped, exit 0** (+14 к baseline) |
| Покрытие | `coverage-final.txt` | **90,9 % (27770/30544)**, порог 80 % пройден |
| Версия | `green-version.txt` | `1.0.4+5`, `appVersion = '1.0.4'` |

Первый полный прогон до правки контракта маршрутизатора упал ровно на
`test/unit/ui/app_router_test.dart` (ожидалось 17 верхнеуровневых маршрутов,
стало 18); тест обновлён (`4985192`), финальный прогон зелёный. После
выравнивания сетки колод (`d6e7f58`) полный прогон и покрытие перемерены на
финальном коде — числа выше.

Покрытие новых файлов: `archive_screen.dart` 98,3 % (116/118),
`deck_card_tile.dart` 100 % (134/134), `app_dialogs.dart` 99,1 % (106/107),
`app_sidebar.dart` 93,8 % (195/208).

## 5. Живая проверка Windows-релиза 1.0.4+5

- Сборка: `fvm flutter build windows --release` → `cardflow.exe`,
  `FileVersion 1.0.4+5` (`build-windows-final.txt`). Пакет запуска —
  `C:\Temp\cardflow-verify-1.0.4` **вне каталога проекта** (L244: запуск из
  каталога проекта даёт Low integrity и отказ записи в `%APPDATA%`).
- Клиент 1920×1080 физических при DPI 144 (логические 1280×720) — реальный
  масштаб 150 %.
- Скриншоты (`screens/`):
  - `decks-before.png` — «13 колод в работе», архивной колоды в списке нет,
    пункт «Архив» в панели;
  - `modes-sheet.png` + `modes-sheet-handle-zoom.png` — лист «Выберите режим»
    с **одной** компактной ручкой у кромки, заголовок сразу под ней, серой
    48 px полосы нет;
  - `archive-list.png` — «Архив колод», «1 колода в архиве», карточка
    «Тест карточек с картинками» (чип «В архиве», 15 карточек, «Архивирована
    19.11.2026», «Восстановить»), выровнена по левому краю;
  - `archive-menu.png` — меню карточки: «Восстановить» и красное «Удалить
    навсегда»;
  - `archive-restored-empty.png` — после восстановления: «0 колод в архиве»,
    пустое состояние и снекбар «Колода восстановлена»;
  - `decks-restored.png` — «14 колод в работе», 392 карточки; поиск по имени
    находит восстановленную колоду («Новые: 15», «Обновлена Сегодня»).
- Логи приложения: `work/verify-archive/live_stdout.txt` пуст,
  `live_stderr.txt` — только строка Impeller; ошибок нет.
- **Данные владельца восстановлены из бэкапа**: `cardflow.sqlite` совпадает
  с копией до проверки по SHA-256
  (`3005876E…9C0CE`), 14 колод, 1 архивная (`archived_at = 1795097591343`),
  392 карточки, 448 повторений, 163 медиа, `integrity_check = ok`.

## 6. Push и CI

- Push `af581c0..d0b4e9a` → run
  [`46185423178`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46185423178)
  (`d0b4e9a`) — **9/9 job success**: `format + analyze`, `test` на
  ubuntu/windows/macos, `build` linux/macos/windows/android/ios (23:15–23:38).
- Док-коммит `9399222` («CI 9/9 и ссылка на прогон 1.0.4+5») → run 115:
  **8/9**, упала только сборка Android (шаг «Сборка Android (release,
  debug-подпись)», ~2 мин; код Android в этом коммите не менялся — тот же
  `d0b4e9a`, где сборка прошла).
- Повторный прогон `533221d` → run
  [`46189882933`](https://github.com/piotrcheban-pixel/cardflow/actions/runs/46189882933) —
  **9/9 job success**, включая Android: сбой run 115 был инфраструктурным
  (тот же Android-код собрался на повторе). Логи упавшего job'а без токена
  GitHub недоступны — причина по шагу и времени, поэтому вывод «инфраструктура»
  подтверждён повтором, а не текстом ошибки.
- Артефакт CI Android — `cardflow-android-release-apk`; Windows-пакет для
  владельца собран локально (CI Windows-артефакт — exe-сборка, не installer).

## 6. Ограничения итерации

- L246: архивная колода не открывается — карточка даёт сводку и меню, просмотра
  карточек архивной колоды нет.
- L247: в архиве нет поиска/фильтров/пагинации; провайдер фильтрует все сводки
  в памяти.
- БД/`format_version` не менялись; ARB обновлён через `flutter gen-l10n`.
