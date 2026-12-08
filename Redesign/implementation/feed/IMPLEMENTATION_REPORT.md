# REDESIGN-10 — отчёт о реализации Feed C+ / Visual Feed

**Статус:** реализовано и проверено 2026-12-04. Задача закрыта в рамках
«Ленты»; Classic, Practical, Session Completion, Generation, Import, DB и
модели карточек не менялись. FSRS в ленте отсутствует.

Источники: `Redesign/screens/feed/DESIGN_REVIEW.md`,
`Redesign/screens/feed/FEED_IMPLEMENTATION_PLAN.md`, Stitch
`projects/5894572234049879537`, утверждённые Q1–Q6.

---

## 1. Что сделано

«Лента» переведена на утверждённый **C+ / Visual Feed**:

- тёплый фон `#F8F7F2`, белые постеры, мятный ответ, `#315DEB` как primary,
  Manrope для крупной типографики и Inter для служебного текста;
- карточка-постер с крупным вопросом, декором 01/«?», вертикальной рейкой и
  круглым аффордансом;
- крупный медиа-слот, `BoxFit.contain`, отдельная кнопка зума;
- обе стороны строятся заранее; переворот 320 мс без пустого кадра и без
  зеркального просвета;
- собственные skeleton/error/empty/end/time-up;
- адаптивность 360/390/430/1280 и 100/130/150 %.

Отдельный тёмный макет не делался: тема использует производные feed-токены.

---

## 2. Утверждённые решения

### Q1 — тап и изображение

- Тап по любой части карточки, включая изображение, переключает ответ.
- Для зума — отдельная кнопка 44 × 44 с `zoom_out_map` в углу медиа-слота.
  Она не переворачивает карточку и не листает ленту.
- Круглая кнопка глаза/стрелки — вторичный аффорданс; основной жест — тап по
  карточке.

### Q2 — вертикальная рейка и навигация

- `FeedProgressRail`: ≤ 12 групп, зоны 44 × 44, активная точка primary,
  пройденные — мята. Клик по зоне переходит к карточке.
- Сохранены `PageView` + `PageScrollPhysics`, свайп вверх = следующая,
  вниз = предыдущая, колесо/тачпад, клавиатура, desktop-стрелки.
- Счётчик `01 / 09` информационный; он не заменяет навигацию.
- Мелкое движение не листает; fling/быстрые свайпы обрабатываются PageView.
- ADR-044 (вложенный вертикальный скролл запрещён) сохранён.

### Q3 — узкий экран и крупный кегль

- При ширине < 360 px или `textScale > 115 %` декоративный индекс и водяной «?»
  скрываются целиком; рейка и действия остаются.
- Текст не клампится; на 150 % допускаются переносы. Длинный текст уходит в
  лист «Читать целиком», а не во вложенный скролл.
- Подсказка внизу на 130–150 % занимает до трёх строк и не обрезается
  многоточием.

### Q4 — подсказка свайпа

- Показывается только на первой карточке и только при `total > 1`.
- Скрывается после **успешной смены страницы пользовательским drag**, а не
  после любого касания: мелкий неудачный drag её не убирает.
- На остальных карточках подсказки нет.

### Q5 — тень и переворот

- Тень — на внешней `DecoratedBox`-оболочке, вне вращаемого содержимого; она
  не исчезает и не пересчитывается каждый кадр.
- Обе стороны заранее лежат в `RepaintBoundary`.
- 320 мс, `AppMotion.standard`; reduced motion — мгновенно.
- Реализован **мягкий 3D-crossfade**: стороны наклоняются навстречу до
  `±0.28π` (не доходят до ребра 90°), прозрачность перетекает в интервале
  44–56 %. В середине обе стороны видны одновременно — это требуемый crossfade,
  а не пустой кадр и не зеркальный просвет. Внешняя геометрия постоянна.

### Q6 — загрузка/ошибка/пусто

- `FeedSkeleton` повторяет C+ геометрию: шапка, карточка, медиа-зона, строки
  текста, круглая кнопка. Это не generic `ReviewLoadingView`.
- `FeedErrorView` — C+ карточка с «Повторить» и закрытием.
- `FeedEmptyView` — C+ карточка с «Назад».
- `FeedEndCard`/`FeedTimeUpCard` сохраняют действия и не показывают оценки.

---

## 3. Файлы

Новые/изменённые файлы этой задачи:

```
lib/ui/review/feed/feed_theme.dart
lib/ui/review/feed/feed_media_slot.dart
lib/ui/review/feed/feed_card_view.dart
lib/ui/review/feed/feed_progress_rail.dart
lib/ui/review/feed/feed_chrome.dart
lib/ui/review/feed/feed_reader_sheet.dart
lib/ui/review/feed_session_screen.dart
lib/ui/review/feed_card_view.dart          # реэкспорт для совместимости
lib/l10n/app_ru.arb                        # feedWatermarkMark, feedUnknownPosition,
                                           # feedFirstSwipeHint и др.
test/widget/review/feed_card_view_test.dart
test/widget/review/feed_flip_test.dart
test/widget/review/feed_session_screen_test.dart
test/widget/review/feed_progress_rail_test.dart
test/widget/review/feed_image_slot_test.dart
test/widget/review/feed_adaptive_test.dart
test/widget/review/card_image_parity_test.dart
test/widget/review/feed_entry_test.dart
test/widget/review/card_animation_performance_test.dart
tool/screenshots/feed_redesign_test.dart
docs/decisions/ADR-078-feed-redesign.md
```

`feed_progress_bar.dart` не удалён: остаётся legacy-компонентом и покрыт
старым тестом; экран использует новую рейку.

---

## 4. Геометрия и адаптивность

- Высота сцены считается в `LayoutBuilder` из доступной высоты после
  `SafeArea` и шапки 56 px, а не из `MediaQuery.size.height`.
- На телефоне карточка стоит слева: левое поле 12/14 px, правый жёлоб 48 px под
  рейку. Ширина: `window − левое поле − 48`.
- На десктопе ширина ≤ 920 px, карточка центрируется.
- При ширине карточки ≥ 760 px медиа-раскладка становится двухколоночной:
  изображение ~55 % ширины, текст справа. Это исправляет «тонущее» маленькое
  фото в широкой карточке.
- На телефоне — постер: изображение сверху, лист текста снизу.
- `SafeArea`, resize во время переворота, 360/390/430/1280 и 130/150 %
  проверены.

---

## 5. Изображения

- Медиа-слот: 52–74 % высоты сцены, `BoxFit.contain`, фактические пропорции,
  без обрезки.
- Одно изображение — крупный слот; несколько — сетка 2 × 2.
- Вертикальные, горизонтальные и несколько изображений покрыты тестами.
- Отдельно поддержаны изображения вопроса и ответа; обе стороны строятся
  заранее, поэтому картинка ответа не «доезжает» после переворота.
- Ошибка изображения не ломает карточку: есть повтор.
- Паритет с **`ClassicStudyCard` B+**: на 390 × 844 фото в ленте 492 px против
  ~400 px в классике (≈123 %), ширина 328 против ~267. Старый тест с
  `ReviewCardView` заменён.
- Кнопка зума 44 × 44; на нескольких изображениях открывает первое (галереи
  нет, как в Classic).

---

## 6. Проверки

Команды и сохранённые результаты:

| Проверка | Результат | Лог |
|---|---|---|
| `fvm flutter test --no-pub --exclude-tags golden,live` | **3785 passed, 1 skipped, exit 0** | `test-results/full-test.log` |
| `fvm flutter analyze --no-pub` | **No issues found!** | `test-results/analyze.log` |
| `fvm dart format --set-exit-if-changed lib test tool` | **0 changed** | `test-results/format.log` |
| `fvm flutter build windows --debug` | **cardflow.exe** | `test-results/build-windows-debug.log` |

Ключевые тестовые группы:

- `feed_card_view_test` — вопрос/ответ, тап, изображение + зум, подсказка,
  длинный текст, cloze;
- `feed_flip_test` — 320 мс, обе стороны, crossfade-середина без пустого кадра,
  тень, reduced motion, стабильная геометрия;
- `feed_session_screen_test` — шапка/рейка, подсказка только после успешного
  свайпа, swipe up/down/small/fling/rapid, тап, изображение, клавиатура,
  колесо, рейка, края, конец, loading/error/empty, resize, resize во время
  переворота, тап во время загрузки;
- `feed_progress_rail_test` — 44 px зоны, ≤ 12 групп, `onSeek`, без анимации;
- `feed_image_slot_test` — 52–74 %, contain, 2 × 2, ошибка/повтор;
- `feed_adaptive_test` — 360/390/430/1280, 130/150 %, safe area, декор Q3;
- `card_image_parity_test` — паритет с `ClassicStudyCard`, а не с legacy;
- `card_animation_performance_test` — `RepaintBoundary`, стабильность
  `CardContentView`, постоянная тень ленты;
- `test/integration/feed_session_flow_test.dart` — свайп не пишет
  `review_logs`, не меняет `due`/`fsrs_json`.

Полный набор включает и прежние 3761 тест; добавлено 24 новых/обновлённых
feed-проверки. Guard `ru_strings` проходит: пользовательские строки вынесены в
ARB, включая декоративный «?» и неизвестную позицию.

---

## 7. Скриншоты

20 состояний + контактный лист:

`Redesign/implementation/feed/screenshots/`

![Контактный лист C+](screenshots/contact_sheet.png)

- `390x844_question.png`
- `390x844_answer.png`
- `390x844_image_question.png`
- `390x844_image_answer.png`
- `390x844_image_landscape.png`
- `390x844_image_multiple.png`
- `390x844_long_text.png`
- `390x844_formula.png`
- `390x844_cloze.png`
- `390x844_transition.png`
- `390x844_flip_mid.png`
- `390x844_end.png`
- `390x844_loading.png`
- `390x844_error.png`
- `390x844_empty.png`
- `360x800_question.png`
- `360x800_text150_question.png`
- `430x932_image_question.png`
- `1280x800_image.png`
- `1280x800_question.png`
- `contact_sheet.png`

Харнесс: `tool/screenshots/feed_redesign_test.dart` (golden-тег, не CI):
`fvm flutter test tool/screenshots/feed_redesign_test.dart --no-pub
--update-goldens`.

---

## 8. Инварианты

- Свайп/рейка/колесо/клавиатура — только навигация. `review_logs`, `due`,
  `fsrs_json` не меняются, FSRS не применяется.
- Очередь: все не-suspended карточки, `createdAt` ASC + `id`; план конструктора
  `prebuilt` не фильтруется.
- Ответ показывает только ответ; изображения вопроса на обороте не
  дублируются.
- Длинный текст не прокручивается внутри `PageView`; используется лист.
- Classic Mode, Practice, Session Completion, Generation, Import, DB, Card
  models, общая навигация не менялись.

---

## 9. Ограничения и риски

1. **150 % и русские слова.** Flutter переносит длинные слова по символам;
   clamp и hyphenation в проекте отсутствуют. Это не обрезка и не перекрытие,
   но выглядит как разрыв слова («митохонд / рия?»).
2. **Переворот — мягкий crossfade, не полный оборот 180°.** Полный 3D-оборот
   проходит через ребро 90°, где карточка становится линией, а вторая сторона
   просвечивает зеркально. Это противоречит Q5 («нет пустых кадров»,
   «правильная ориентация»). Поэтому стороны наклоняются до ±0.28π и
   перетекают crossfade-ом; в середине обе стороны видны одновременно.
3. **Кнопка зума при нескольких изображениях** открывает первое; галереи нет.
4. **Тёмная тема** — производные токены, отдельного макета нет.
5. В рабочем дереве были незакоммиченные изменения предыдущих редизайнов; они
   не относятся к этой задаче и не приписываются ей.
6. Golden-харнесс запускается вручную с `--update-goldens`; в CI он не входит
   (тег `golden`).

---

## 10. Итог

C+ / Visual Feed реализован в существующем проекте без массового рефакторинга
и без изменений бизнес-логики. Все обязательные состояния и проверки
выполнены; полный тест-набор, анализатор, форматирование и сборка Windows
зелёные. Следующий экран (Session Completion) в этой задаче не начинался и
требует отдельного согласования.
