# PRACTICE_IMPLEMENTATION_REPORT — CF-16 (Wave 3, этап Practice)

**Дата:** 2026-12-04 (MSK). **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`.
**Статус:** Practice переведена на Classic-сцену/док/шапку. Движок,
порты, журнал и семантика тренировки не менялись. Classic B+ визуально не
изменился (pixel-parity сцены — 0 отличий).
**Ветка/коммиты:** коммитов нет; незакоммиченные изменения предыдущих
редизайнов сохранены.

---

## 1. Что изменено

| Файл | Изменение | Тип |
|---|---|---|
| `lib/ui/review/classic/classic_study_app_bar.dart` | аддитивные `infoMessage`/`infoTooltip`/`onInfo`; иконка `review-info` только при передаче; Classic не передаёт | изменение (обратная совместимость) |
| `lib/ui/review/classic/classic_control_dock.dart` | аддитивный `revealKey`; default `review-reveal` | изменение (обратная совместимость) |
| `lib/ui/review/classic/classic_study_scene.dart` | **новый**: сцена Classic (карточка + док + notice), извлечена из `ReviewSessionScreen` | новый |
| `lib/ui/review/review_session_screen.dart` | использует `ClassicStudyScene`; разметка/поведение те же | рефакторинг без изменения вида |
| `lib/ui/review/practice_session_screen.dart` | Classic-шапка (счётчик/сегменты/info), `ClassicStudyScene`, `ClassicStudyCard` + `ClassicControlDock`; прогресс позиции `rated+1 / total`; per-card scroll; оценки после переворота | изменение представления |
| `test/widget/review/practice_redesign_test.dart` | **новый** RED→GREEN контракт CF-16 (8 тестов) | новый |
| `tool/audit17/classic_parity_test.dart` | **новый** audit-only parity-рендер Classic | audit |

Не изменялись: `PracticeSessionEngine`, `PracticeRepository`,
`review_logs`, `cards.state/fsrs_json/due`, маршрут, завершение, пустое/
ошибочное состояния, haptics, undo, клавиши, FSRS.
Существующий `practice_session_screen_test.dart` **не менялся** и прошёл
без правок.

---

## 2. Сохранение механики

- До раскрытия ответа `review-rating-*` в дереве нет; после — четыре
  оценки в `ClassicControlDock`; `practice.ratings`/`practice.modes`
  пишутся как раньше (`mode='practice'`).
- Undo возвращает карточку раскрытой и снова показывает оценки.
- Ошибка записи: ARB-сообщение, карточка остаётся.
- Пусто/ошибка загрузки/завершение — прежние компоненты
  (`ReviewCompletionEmptyView`, `ReviewLoadErrorView`,
  `SessionCompletionView`).
- Клавиатура: `handleReviewSessionKey` с per-card `ScrollController`;
  пробел/1–4/undo работают.
- Haptics: reveal/rating/completion — прежние вызовы.
- «i» открывает прежний лист `practiceSubtitle`; «Почему?» — при наличии
  `sourceExcerpt`; undo — условно.
- Ключи сохранены: `practice-card`, `practice-reveal`,
  `review-rating-*`, `review-close`, `review-undo`, `review-why`,
  `review-info`, `review-counter`, `review-progress-segments`.

---

## 3. Classic pixel-parity (Q2)

Сцена извлечена без изменения разметки. Сравнение реальных Flutter-рендеров:

- «до»: `Redesign/audit/final/screenshots/classic/classic_390x844_question.png`
  и `…_answer.png` (REDESIGN-14, HEAD `c00a46b`, тот же harness/фикстура,
  DPR 2);
- «после»: `evidence/classic-after/classic_390x844_{question,answer}.png`
  (`tool/audit17/classic_parity_test.dart`);
- полное изображение: 1202 изменённых пикселя (0,0913 %), bbox
  `(605, 46)–(744, 69)` — только зона шапки из-за CF-02 Wave 1;
- **ниже шапки (y ≥ 150): 0 изменённых пикселей, max delta = 0**.

Доказательство: `evidence/classic-parity.txt`.
Правило Q1 (аддитивные опции) подтверждено: Classic не передаёт info/
revealKey; его тесты (202 review) зелёные.

---

## 4. Проверки

```text
# RED (этап 0)
fvm flutter test test/widget/review/practice_redesign_test.dart
  3 passed, 5 failed (ожидаемо: нет Classic-сцены/дока/шапки/500/сегментов)

# GREEN (Practice)
fvm flutter test test/widget/review/practice_redesign_test.dart \
  test/widget/review/practice_session_screen_test.dart
  15 passed (8 новых + 7 существующих)

fvm flutter test test/widget/review --no-pub
  202 passed

fvm flutter test test/integration/review_session_flow_test.dart --no-pub
  3 passed

fvm flutter test --exclude-tags golden,live
  3882 passed + 1 skipped, exit 0 (05:58)
  (baseline 3874 + 1; +8 новых Practice-тестов)

fvm flutter analyze --no-pub
  No issues found!

fvm dart format --set-exit-if-changed <7 файлов>
  0 changed
```

Логи: `evidence/stage0-red.log`, `evidence/stage0-baseline-test.log`,
`evidence/practice-full-test.log` (перенести/сохранить), `evidence/classic-parity.txt`.

---

## 5. Скриншоты «до/после»

| Что | «До» | «После» |
|---|---|---|
| Practice вопрос/ответ/прогресс/завершение | `evidence/before/practice/contact_sheet.png`, `contact_sheet_scale.png`, `audit14_390x844_question.png`, `…_answer.png` | `screenshots/practice/question|answer|progress|completion/` (65 PNG) |
| Мастер-лист | `evidence/before/practice/contact_sheet.png` | `contact_sheet.png` |
| Масштабы | `evidence/before/practice/contact_sheet_scale.png` | `contact_sheet_scale.png` |
| Десктоп | `evidence/before/practice/contact_sheet_desktop.png` | `contact_sheet_desktop.png` |
| Classic parity | `Redesign/audit/final/screenshots/classic/…` | `evidence/classic-after/…` |

Матрица after: 360/390/430 × 100/130/150 %, 800×600, 1280×800; Practice
вопрос/ответ/прогресс/завершение/длинные слова/изображение/формулы/пусто/
ошибка.

---

## 6. Известные ограничения

1. **CF-22 не входит в этот этап:** короткий вопрос внутри карточки 500
   остаётся оптически центрированным (как Classic B+ до CF-22). Practice
   наследует это поведение; отдельный гейт CF-22 — позже.
2. **CF-07 не исправлен:** на 130–150 % длинные слова по-прежнему рвутся
   по символам; переносы — отдельный spike/ADR.
3. **Изображения:** audit-golden показывает placeholder (асинхронное
   декодирование); слот проверяется виджет-тестами/устройством, не по PNG.
4. **Loading skeleton** Practice остаётся `ReviewLoadingView` (старая
   геометрия), а не Classic-скелетон; визуальный разрыв только в загрузке.
5. **Пусто/завершение** — утверждённые C-компоненты; «печать успеха» в
   пустом состоянии — P3 `CF-23`, не входит в Wave 3.
6. **ARB `practiceRatedLabel`** больше не используется Practice (прогресс —
   позиция); строка не удалялась (нет массовой чистки ARB).
7. **`SessionProgressStrip`/`ReviewCardView`/`ReviewToolbar`** больше не
   используются Practice, но оставлены для Study/legacy до их миграции.
8. Полный прогон 3882 + 1 skipped; golden в CI (QA-03) по-прежнему нет;
   сборка `build windows` в этом этапе не запускалась (будет в финале волны).

---

## 7. Следующий шаг

CF-17, режим **Test**: RED-тесты общего каркаса (`StudyScene`,
`StudyActionDock`, `StudyFeedbackPanel`) + Test; затем минимальная
реализация, GREEN, analyze, визуальная проверка. Порядок утверждён:
Test → Typing → Match → True/False.
