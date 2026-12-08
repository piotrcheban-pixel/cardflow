# AUD-18-01 — Session Notice над нижним доком (REDESIGN-21, Wave 1.2)

**Статус:** **fixed**. Ветка `main`, HEAD
`c00a46bfd1d04c0acf02c38fde4c18b153545098` не менялся; коммитов/push нет;
накопленное дерево REDESIGN-04…20 сохранено. Полный прогон —
**4155 passed + 4 skipped (live)**, exit 0 (было 4123 + 4; +32 новых
теста); `analyze` — **No issues found!**; `dart format` — 0 changed.

**Дефект REDESIGN-18.** На 390 × 844 плавающий снекбар приложения занимал
`(0,774)–(390,844)`, кнопка «Показать ответ» — `(20,780)–(370,832)`;
сообщение полностью перекрывало главное действие сессии, и тап терялся.
Причина: снекбар живёт в корневом `ScaffoldMessenger` и переезжает через
маршрут, а нижний док — обычный ребёнок `body` (`ClassicStudyScene`,
`StudyScene`), который `Scaffold` не учитывает при позиционировании
floating-снекбара.

## Архитектура фикса

1. `lib/ui/components/app_message_relay.dart` — `AppMessageRelay`:
   одно активное сообщение (`текст + момент + длительность`), без
   `BuildContext`, без таймеров. `remember` вызывают `showAppMessage`,
   `showArchivedUndoSnackbar` и уведомления старта; `takeActive` один раз
   забирает сообщение, очищает relay и не возвращает просроченное.
2. `SessionNoticeMixin` (уже есть в Classic/Practice/Feed) при первом
   `didChangeDependencies` забирает активное сообщение, синхронно вызывает
   `clearSnackBars` (очистка очереди) и кадром позже —
   `removeCurrentSnackBar` (`setState` мессенджера во время build запрещён,
   проверено probe-тестом). Сообщение попадает в существующий
   `SessionNotice`; повторного adoption нет.
3. `StudyScene` получил слот `notice` в колонке **над доком** (in-flow, не
   overlay). Высота notice ограничена 40 % высоты сцены, чтобы сообщение +
   док не вытеснили содержимое при открытой клавиатуре.
4. `SessionNotice`: `Semantics(container, liveRegion)` как у SnackBar; текст
   без `maxLines`/`ellipsis`, с ограниченной высотой (до 6 строк) и
   внутренней прокруткой — длинное сообщение не уходит за экран.
5. Typing/MultipleChoice/TrueFalse переведены с `showAppMessage` на
   `showSessionNotice`; Match получил миксин и слот в игровой сцене.

Classic/Practice/Feed автоматически получили adoption через общий миксин;
их layout (overlay notice) не менялся. Completion и Feed layout не
трогались.

## Изменённые production-файлы

- `lib/ui/components/app_message_relay.dart` (новый);
- `lib/ui/review/session_notice.dart`;
- `lib/ui/review/study_frame/study_scene.dart`;
- `lib/ui/decks/deck_actions.dart`;
- `lib/ui/app.dart`;
- `lib/ui/study/typing_screen.dart`;
- `lib/ui/study/multiple_choice_screen.dart`;
- `lib/ui/study/true_false_screen.dart`;
- `lib/ui/study/match_screen.dart`.

## Тесты

- `test/unit/ui/app_message_relay_test.dart` — 10 тестов (получение,
  потребление, просрочка, границы, несколько сообщений, reset, пустой текст,
  повторный запуск).
- `test/widget/review/session_message_dock_test.dart` — 22 теста:
  S1 Classic 390×844 (RED-координаты сохранены в
  `evidence/red-widget-contract.log`), матрица 320/360/390/430/800/1280,
  длинный текст 320×150 (без ellipsis, внутренняя прокрутка, верх на экране),
  два сообщения подряд, отсутствие устаревшего сообщения во второй сессии,
  desktop-ограничение шириной карточки, resize, Semantics live region,
  Test/Typing/TrueFalse/Match, ошибки сохранения/undo → notice, ручное и
  автоматическое скрытие без смещения дока, Typing с клавиатурой и
  длинное сообщение + клавиатура 320×720@150 без overflow, Practice,
  снекбар вне сессии не изменился.
- Evidence-обвязка: `tool/audit19/session_notice_probe_test.dart`
  (тег `golden`, вне CI) — 8 сценариев «до/после» + геометрия TSV.

## Доказательства

- `screenshots/before/` — 8 реальных Flutter-рендеров до фикса
  (снекбар перекрывает док; `snackbar_overlap=true` во всех сценариях);
- `screenshots/after/` — те же 8 сценариев после фикса
  (`snackbar=нет`, notice не пересекает док);
- `evidence/geometry-before.tsv`, `evidence/geometry-after.tsv`;
- `evidence/red-widget-contract.log` — RED с координатами
  `snackbar=(0,774)-(390,844)`, `reveal=(20,780)-(370,832)`, `overlap=true`;
- `evidence/green-widget-contract.log` (22/22), `evidence/unit-relay.log`
  (10/10), `evidence/analyze.log`, `evidence/format.log`,
  `evidence/full-test.log` (4155 + 4 skipped, exit 0),
  `evidence/before-probe.log`, `evidence/after-probe.log`;
- `contact_sheet_before_after.png` — 8 сценариев «до/после» рядом.

## Ограничения

- Снекбар с action «Отменить» (архивация) переносится только текстом:
  action принадлежит экрану колод, восстановление доступно в «Архиве».
- Обычный снекбар вне сессии сохраняет прежнее поведение; relay влияет
  только на сообщения, показанные в пределах их времени жизни.
- Длинное сообщение в notice ограничено 6 строками с внутренней прокруткой:
  на 320×150 176-символьный текст не помещается целиком, но не усечён
  ellipsis, полностью доступен прокруткой и screen reader.
- Classic/Practice/Feed по-прежнему показывают notice overlay-слоем над
  доком (так было до задачи); на 320×150 длинное сообщение может закрыть
  часть карточки, но не док.
- Пустое состояние сессии (0 карточек) adoption выполняет, но notice не
  рендерится — сообщение расходуется; отдельный сценарий не входил в задачу.
- Не проверялись: реальные устройства, тёмная тема, OpenDyslexic/высокий
  контраст для нового состояния, iOS/Android клавиатуры (только
  `FakeViewPadding`).
- Feed adoption появился автоматически через общий миксин (в аудите он не
  входил в AUD-18-01); его layout не менялся.
