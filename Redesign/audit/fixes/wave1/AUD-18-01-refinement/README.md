# AUD-18-01 Refinement — REDESIGN-22

**Статус:** **done** (R1, R2, R3 исправлены; изоляция SnackBar проверена).
Ветка `main`, HEAD `c00a46bfd1d04c0acf02c38fde4c18b153545098`
**не менялся**; коммитов и push нет. Накопленное незакоммиченное дерево
REDESIGN-04…21 сохранено, артефакты REDESIGN-21 не переписаны.

Полный прогон — **4188 passed + 4 skipped (live)**, exit 0 (было 4155 + 4;
+33 новых теста). `fvm flutter analyze --no-pub` — **No issues found!**;
`fvm dart format --set-exit-if-changed lib test tool/audit22` — 0 changed.

## R1 — Undo

**Восстановлено.** Сообщение архивации снова несёт действие «Отменить»:

- `AppMessageRelay` хранит **типизированное** сообщение
  (`AppMessageAction` → `UndoDeckArchiveAction(deckId)`); в relay нет
  `BuildContext`, ссылок на экран, callback-ов или произвольных UI-объектов.
- `SessionNotice` показывает кнопку `session-notice-action` только у
  сообщения с действием; `SessionNoticeMixin.runSessionNoticeAction`
  выполняет `DeckRepository.unarchiveDeck(deckId)` — ту же операцию, что и
  снекбар до REDESIGN-21, через актуальный сервис приложения.
- Срок жизни — прежние **8 секунд** (relay хранит `duration`; таймер notice
  получает остаток от момента показа снекбара). Повторное нажатие во время
  операции игнорируется; после успеха показывается `archiveRestoredMessage`,
  действие исчезает. Крестик закрывает сообщение вместе с действием.
- Снекбар-действие после успеха забывает сообщение
  (`AppMessageRelay.forget(token)`), поэтому уже выполненная отмена не
  «догоняет» пользователя в следующей сессии. Просроченное/потреблённое
  сообщение не воспроизводится.

Проверено: успешная отмена, 8-секундное окно, истечение, закрытие крестиком,
переход в другую сессию, повторный запуск, отсутствие действия вне сессии,
320×720×150 % и Study-режимы Typing/Test/TrueFalse/Match.

## R2 — Card overlap

**Пересечения нет** (реальные Flutter-рендеры и bounds):

- `ClassicStudyScene` (Classic и Practice): notice — отдельный **in-flow**
  элемент `Column` между карточкой и доком. Доступная высота карточки
  пересчитывается после раскладки notice; `SessionNotice` ограничен 40 %
  высоты сцены и 4–6 строками с внутренней прокруткой.
- `FeedSessionScreen`: notice — отдельный `Column`-слот **под** PageView над
  SafeArea; ширина выровнена по колонке карточки. PageView получает остаток
  высоты, поэтому карточка/рейка не перекрываются; после закрытия слот
  исчезает без пустого места.
- Механика flip, Feed-свайпа, размеры карточек без сообщения не менялись.

Геометрия `evidence/geometry-before.tsv` → `geometry-after.tsv`:

| Сценарий | Было | Стало |
|---|---|---|
| Classic 390×844 | cardOverlap **true** | false |
| Classic 320×720@150 | cardOverlap **true** | false |
| Practice 390×844 / 320×150 | cardOverlap **true** | false |
| Feed 390×844 / 320×150 | cardOverlap **true**, dockOverlap **true** | false / false |
| пустые Classic/Practice/Feed | notice не рисовался | notice в листе, без пересечений |

## R3 — Empty state

Выбран вариант **A** (показывать в empty state) — он соответствует
существующему lifecycle `SessionNoticeMixin` и не требует второго механизма:

- `ReviewCompletionEmptyView` получил собственный `notice`-слот в нижнем
  листе (in-flow, перед действиями); Classic/Practice/Feed передают туда
  `buildSessionNotice()`.
- Сообщение потребляется один раз; при возврате и повторном запуске пустой
  сессии оно не показывается. `ReviewCompletionEmptyView` без `notice`
  выглядит и ведёт себя как раньше.
- Проверены: сообщение → пустая сессия, сообщение → сессия с карточками,
  пустая сессия → возврат, повторный запуск, 320×720@150 %.

## SnackBar isolation

`SessionNoticeMixin` больше **не вызывает** `clearSnackBars`/
`removeCurrentSnackBar` безусловно:

- если сообщения нет — `ScaffoldMessenger` не трогается вообще;
- если сообщение есть — снимается только текущий снекбар, и лишь когда relay
  знает, что он ещё виден (data-only флаг `snackBarVisible`; после
  автоскрытия — false). Очередь посторонних SnackBar не очищается;
- `AppMessageRelay` не хранит контроллеры/колбэки снекбаров.

Проверены: обычный SnackBar вне сессии, очередь из двух чужих SnackBar,
adoption сообщения при чужом SnackBar в очереди, сообщение с undo; повторный
переход. Глобальный `ScaffoldMessenger` не отключался, обычные уведомления
вне сессий работают как раньше.

## Изменённые production-файлы

- `lib/ui/components/app_message_relay.dart` — типизированные
  `AppMessage`/`AppMessageAction`/`UndoDeckArchiveAction`, data-only флаг
  видимости снекбара;
- `lib/ui/review/session_notice.dart` — in-flow notice, кнопка действия,
  `runSessionNoticeAction`, изоляция SnackBar;
- `lib/ui/review/classic/classic_study_scene.dart` — notice-слот и пересчёт
  высоты карточки;
- `lib/ui/review/feed_session_screen.dart` — notice-слот под сценой;
- `lib/ui/review/completion/review_completion_empty_view.dart` — слот notice
  в пустом состоянии;
- `lib/ui/review/review_session_screen.dart`,
  `lib/ui/review/practice_session_screen.dart` — empty-state и action;
- `lib/ui/decks/deck_actions.dart`, `lib/ui/app.dart` — typed undo, привязка
  видимости снекбара без UI-объектов в relay;
- `lib/ui/study/{typing,multiple_choice,true_false,match}_screen.dart` —
  общий `buildSessionNotice` (действие доступно и в Study-сессиях).

## Тесты

Новые:

- `test/unit/ui/app_message_relay_test.dart` — +5 (всего 15): typed action,
  срок жизни, `forget`, флаг видимости, чужие токены;
- `test/widget/review/session_undo_action_test.dart` — 8;
- `test/widget/review/session_notice_card_overlap_test.dart` — 10;
- `test/widget/review/session_notice_empty_state_test.dart` — 6;
- `test/widget/review/session_snackbar_isolation_test.dart` — 4.

Изменён существующий `test/widget/review/session_message_dock_test.dart`
(добавлен кадр settle после adoption; контракты не ослаблены).

RED-фаза: 23 failed / 2 passed, сохранённые bounds
`cardOverlap=true`; GREEN: 33/33 новых, 627/627 в
`test/widget/decks + review + study`, полный прогон — 4188 + 4 skipped.

## Реальные рендеры и evidence

`Redesign/audit/fixes/wave1/AUD-18-01-refinement/`:

- `screenshots/before/` — 9 PNG (перекрытие карточки/рейки, пустые без
  notice), `screenshots/after/` — 11 PNG (включая undo 390×844 и
  320×720@150);
- `contact_sheet_before_after.png`;
- `evidence/geometry-before.tsv`, `geometry-after.tsv`;
- `evidence/red-tests.log`, `red-renders.log`, `green-targeted-final.log`,
  `green-decks-review-study-final.log`, `green-renders-final.log`,
  `full-test.log`, `analyze-final.log`, `format-final.log`;
- `evidence/git-branch.txt`, `git-head-before.txt`,
  `git-status-before.txt`.

Harness — `tool/audit22/` (тег `golden`, вне CI).

## Ограничения

- 320×720×150 %: длинный текст сообщения виден до 4–6 строк, остальное —
  внутренняя прокрутка; карточка при этом сжимается и прокручивает своё
  содержимое (иначе сообщение перекрывало бы вопрос).
- Если посторонний SnackBar оказался **текущим**, а сообщение relay ещё в
  очереди, публичный `ScaffoldMessenger` не позволяет удалить только
  сообщение из очереди: снимается текущий. Очередь при этом не очищается.
- Не проверялись реальные устройства, тёмная тема, OpenDyslexic и нативные
  клавиатуры (только `FakeViewPadding`).
- AUD-18-03/04/05, CF-07 и completion/KPI не трогались. STOP GATE.
