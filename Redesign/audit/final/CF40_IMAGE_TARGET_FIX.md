# CF-40 — Адресация операций замены и удаления изображений карточек

**Дата:** 2026-12-06 · **Статус:** **fixed** · **Приоритет:** P2
**Ветка:** `main` · **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(до и после работы не менялся) · коммитов и push нет.
**Найдено в:** REDESIGN-30 (P2, предпросмотр сгенерированных карточек).
**Область.** Предпросмотр сгенерированных карточек
(`lib/ui/generation/generation_preview_screen.dart`): действия «Заменить» и
«Удалить» изображения. FSRS, `review_logs`, очереди обучения, генерация
карточек, маршруты Study, дизайн-система и CF-39 (`sourceAnchorText`) не
затрагивались. Схема БД, `pubspec.yaml`/`pubspec.lock` и Flutter SDK не
менялись. Массового рефакторинга image pipeline нет — исправлена только
адресация цели в одном экране.

---

## 1. Корневая причина

**Файл:** `lib/ui/generation/generation_preview_screen.dart` (состояние до
исправления).

Цепочка вызова до CF-40:

| Шаг | Код (до исправления) | Что происходило |
|---|---|---|
| Кнопка «Удалить» у изображения | `onPressed: () => onRemoveImage(question, imageIndex)` (строка 1423) | передавался индекс **изображения** |
| Кнопка «Заменить» у изображения | `onPressed: () => onReplaceImage(question, imageIndex)` (строка 1431) | передавался индекс **изображения** |
| Проводка карточки | `onRemoveImage: (bool question, int imageIndex) => _removeImage(question: question, index: imageIndex)` (строки 613–616) | аргумент назван `imageIndex`, но уходит в параметр `index` |
| Обработчик | `_removeImage({required bool question, required int index})` → `_cards[index]` (строка 276) | `index` трактуется как индекс **карточки** |
| Обработчик | `_replaceImage({required bool question, required int index})` → `_cards[index]` (строки 323–335) | то же |

Иными словами, один и тот же `int` был одновременно «индексом изображения» на
уровне `_PreviewSide` и «индексом карточки» на уровне состояния. Сигнатуры
`onRemoveImage`/`onReplaceImage` не несли идентичность карточки, поэтому
потерять её было неизбежно.

**Почему выбиралась карточка 0.**
`_cards[index]` при `index = imageIndex`. Для любого действия у первого
изображения стороны (`imageIndex == 0`) операция читала и изменяла
`_cards[0]` — первую карточку списка. Кнопка «Добавить к вопросу/ответу» и
иконка «Заменить изображение» в шапке карточки вообще передавали константу
`(true, 0)` / `(false, 0)` (строки 1181, 1239, 1246, 1381), то есть
**всегда адресовали карточку 0**.

**Почему дефект проявлялся только при N > 0.**
У карточки 0 индекс карточки и индекс её первого изображения совпадают (0 и
0), поэтому операция случайно попадала в цель. При N > 0 совпадения нет:
действие у карточки 1 с изображением 0 правило карточку 0. При
`imageIndex == N` дефект снова маскировался (например, второе изображение
карточки 1 попадало в карточку 1 по индексу, но это было совпадением, а не
адресацией). При `imageIndex >= _cards.length` старый `_removeImage` падал бы
с `RangeError` — тот же корень.

**Доказательство (RED).** В regression-тесте три карточки A/B/C с
изображениями `IMAGE_A`/`IMAGE_B`/`IMAGE_C`. Замена изображения 0 у карточки
1 дала payload импорта:

```text
card 0 front="Вопрос A" question=[IMAGE_B_NEW.png]
card 1 front="Вопрос B" question=[IMAGE_B]
card 2 front="Вопрос C" question=[IMAGE_C]
```

Удаление изображения 0 у карточки 1:

```text
card 0 front="Вопрос A" question=[]
card 1 front="Вопрос B" question=[IMAGE_B]
card 2 front="Вопрос C" question=[IMAGE_C]
```

(полные логи — `evidence/RED_widget.log`, скриншоты — §7).

---

## 2. Контракт адресации (что должно быть)

Операция получает **стабильную идентичность карточки** и **идентичность
изображения**, а не позицию в списке:

1. карточка — `_EditableCard.id`, присваивается один раз и переживает
   перестройку списка (`_rebuildCards`);
2. сторона — `question: bool`;
3. изображение — сам объект `GeneratedCardImage` (у модели нет отдельного id,
   но объект immutable и стабилен до замены);
4. `image == null` — единственный признак операции «добавить в конец стороны».

Индекс изображения больше не передаётся между виджетами и не используется для
поиска цели; позиция вычисляется после `await` по идентичности объекта.
Устаревшая цель (карточки/изображения больше нет) — безопасная отмена без
изменения данных и без fallback на карточку 0.

---

## 3. Исправление

### 3.1. Стабильный id карточки

`_EditableCard` получил `final int id`; экран ведёт монотонный
`_nextCardId`, присваивая id в `_rebuildCards`. Повтор упавших фрагментов
(`_rebuildCards(merge: true)`) переиспользует объекты и их id, даже если
порядок карточек в результате изменился.

### 3.2. Типизированные callback-и

Вместо двух `int` введены типы с именованными параметрами:

```dart
typedef _RemoveCardImage = void Function({
  required int cardId,
  required bool question,
  required GeneratedCardImage image,
});

typedef _ReplaceCardImage = void Function({
  required int cardId,
  required bool question,
  GeneratedCardImage? image, // null — добавить
});
```

Такой тип не позволяет передать индекс изображения на место карточки: у
`cardId` и `image` разные типы, а позиция вообще не участвует в контракте.

### 3.3. Обработчики

```dart
void _removeImage({
  required int cardId,
  required bool question,
  required GeneratedCardImage image,
}) {
  final _EditableCard? card = _cardById(cardId);
  if (card == null) return;                     // цель исчезла — отмена
  final List<GeneratedCardImage> current = question
      ? card.questionImages
      : card.answerImages;
  final int imageIndex = current.indexWhere(
    (GeneratedCardImage candidate) => identical(candidate, image),
  );
  if (imageIndex < 0) return;                   // изображения уже нет — отмена
  setState(() { /* removeAt(imageIndex) у найденной карточки */ });
}
```

`_replaceImage` после всех `await` (пикер + чтение файла проверки сигнатуры)
находит карточку по `cardId`, изображение — по `identical`:

- `image == null` → добавление в конец стороны целевой карточки;
- `image` найдено → замена ровно этого объекта (позиция вычисляется заново);
- `image` не найдено → отмена; **не** дописывание в конец (старый
  эвристический `index < length` удалён);
- карточка не найдена → отмена.

`card == null` / `imageIndex < 0` — тихая безопасная отмена: соседние
карточки, позиции и данные не меняются. Это соответствует требованию «при
устаревшем идентификаторе отменить операцию»; отдельного пользовательского
сообщения не вводится (нет подходящей строки ARB, а операция уже не
выполняется).

### 3.4. UI-проводка

- `_PreviewSide` передаёт `cardId` (стабильный) и `images[imageIndex]`
  (объект) — `cardIndex` остался только в `ValueKey` для тестов/скриншотов.
- Иконка «Заменить изображение» в шапке карточки:
  `image: card.questionImages.isEmpty ? null : card.questionImages.first`.
- «Добавить к вопросу/ответу»: `image: null` (явное добавление).
- `_PreviewCardTile.onRemoveImage/onReplaceImage` — типы
  `_RemoveCardImage`/`_ReplaceCardImage`; проводка в `_buildCardGroups` —
  прямая ссылка на методы (`onRemoveImage: _removeImage`).

### 3.5. Изменённые production-файлы

| Область | Фактический файл | Причина изменения |
|---|---|---|
| UI меню изображения | `lib/ui/generation/generation_preview_screen.dart` | target identity: `cardId` + объект изображения |
| Callback | там же (`_PreviewSide`/`_PreviewCardTile`) | передача целевой карточки и изображения |
| State/controller | там же (`_removeImage`/`_replaceImage`, `_EditableCard`) | локальное изменение найденной карточки, `id` |
| Repository/persistence | не менялись | импорт уже адресует `GeneratedCard` из `toCard()`; формат хранения не менялся |
| Tests | `test/widget/generation/cf40_image_target_test.dart` (new), `test/integration/cf40_image_target_persistence_test.dart` (new), `test/helpers/generation_fakes.dart` (`hint` в фикстуре) | regression coverage |

Схема БД, `media_json`, `pubspec`, FSRS, `review_logs`, очереди, Study-маршруты
и CF-39 не менялись.

---

## 4. Тестовые данные: Replace/Delete

Три карточки, у каждой изображение вопроса; цвет отличается. Операция — у
**карточки 1** (средняя). Payload — то, что реально уходит в
`GenerationCardStore.importGeneratedCards` из production-цепочки.

### 4.1. Замена изображения карточки 1

| Карточка | До | После (fixed) | После (дефект, before) |
|---|---|---|---|
| 0 — «Вопрос A» | `IMAGE_A` (красный) | `IMAGE_A` | **`IMAGE_B_NEW` (жёлтый)** |
| 1 — «Вопрос B» | `IMAGE_B` (зелёный) | **`IMAGE_B_NEW`** | `IMAGE_B` |
| 2 — «Вопрос C» | `IMAGE_C` (синий) | `IMAGE_C` | `IMAGE_C` |

Текст front/back, hint, tags и sourceExcerpt всех трёх карточек в payload
совпадает с исходным (проверяется в тестах).

### 4.2. Удаление изображения карточки 1

| Карточка | До | После (fixed) | После (дефект, before) |
|---|---|---|---|
| 0 — «Вопрос A» | `IMAGE_A` | `IMAGE_A` | **нет изображения** |
| 1 — «Вопрос B» | `IMAGE_B` | **нет изображения** | `IMAGE_B` |
| 2 — «Вопрос C» | `IMAGE_C` | `IMAGE_C` | `IMAGE_C` |

Ответное изображение карточки 1 (`ANSWER_B`) при удалении вопроса остаётся;
соседние карточки не меняются.

### 4.3. Ответное изображение карточки 1

| Карточка | До | После (fixed) | После (дефект, before) |
|---|---|---|---|
| 0 | `ANSWER_A` | `ANSWER_A` | **`ANSWER_B_NEW`** |
| 1 | `ANSWER_B` | **`ANSWER_B_NEW`** | `ANSWER_B` |
| 2 | `ANSWER_C` | `ANSWER_C` | `ANSWER_C` |

Вопросные изображения при этом не меняются ни у одной карточки.

### 4.4. Повторное чтение (persistence)

`DriftGenerationCardStore` пишет реальные `cards`/`media` + файлы
`MediaStore`; чтение — production-путями `DriftCardRepository.cardsByDeck` и
`DriftCardMediaRepository.readMedia`.

**Удаление:** в БД три карточки; у A и C по одному вопросному media-id, у B
вопросных нет, ответный остался; строк `media` = 3, файлов = 3; байты A и C
побайтно равны исходным PNG. **Замена:** у A и C media-id/байты не изменились,
у B вопросное изображение — новые 74 байта (жёлтый PNG), ответное — прежние
байты; строк/файлов = 4. **Перезапуск:** файловая БД закрывается, открывается
заново (`openAppDatabase`), карточки читаются повторно — A/B/C сохраняют
изображения и текст, удалённое у B не «воскресает», файлы доступны.

---

## 5. RED → GREEN

### RED (до исправления)

Команда: `fvm flutter test --no-pub test/widget/generation/cf40_image_target_test.dart`
Результат: **14 failed / 5 passed** (5 проходят на старом коде, потому что
карточка 0 совпадает по индексам — это и есть маскировка дефекта).
Ключевые падения:

```text
CF-40 RED A: замена изображения карточки 1 меняет только карточку 1
  Expected: ['IMAGE_A']
    Actual: ['IMAGE_B_NEW.png']

CF-40 RED B: удаление изображения карточки 1 не трогает карточку 0
  Expected: ['IMAGE_A']
    Actual: []

CF-40 async: две замены завершаются в обратном порядке
  Expected: ['IMAGE_A'] — Actual: ['CARD1.png']

CF-40: добавление изображения к пустой стороне карточки 1
  Expected: empty — Actual: [IMAGE_B_NEW.png] у карточки 0
```

Полный лог: `Redesign/audit/final/cf40/evidence/RED_widget.log`.

### GREEN (после исправления)

Тот же набор: **20 passed** (19 сценариев RED-прогона + отдельный сценарий
«сбой сохранения / повторная попытка»; `evidence/GREEN_widget.log`).
Persistence-набор: **3 passed**.
Целевые наборы `test/widget/generation` + `test/widget/cards` + persistence:
**292 passed**.

---

## 6. Регрессионная матрица

| Сценарий | Replace | Delete | Покрытие |
|---|---|---|---|
| Карточка 0 | ✅ | ✅ | `cf40_image_target_test` |
| Карточка 1 (N > 0) | ✅ | ✅ | RED A/RED B, persistence |
| Карточка 2 / последняя | ✅ | ✅ | `cf40_image_target_test` |
| Вопросное изображение | ✅ | ✅ | все сценарии |
| Ответное изображение | ✅ | ✅ | отдельные тесты + скриншот |
| Отмена выбора файла | ✅ | — (удаление без диалога) | тест «отмена не меняет» |
| Ошибка чтения файла | ✅ | — | тест «ошибка не меняет» |
| Ошибка сохранения (импорт) | ✅ | ✅ | тест повторного импорта после сбоя |
| Повторная загрузка/БД | ✅ | ✅ | persistence-набор |
| Список из 1 карточки | ✅ | ✅ | тест |
| Список из 5 карточек | — | ✅ | тест (операция у карточки 3) |
| Длинный список (12) | ✅ | — | тест (у предпоследней) |
| Перестройка списка (повтор) | ✅ | — | async-тест B/A/C |
| Две операции в обратном порядке | ✅ | — | async-тест |
| Устаревшее изображение | ✅ | — | тест отмены |

Удаление в предпросмотре — без диалога подтверждения (действует сразу), поэтому
сценарий «отмена подтверждения удаления» сводится к отсутствию операции:
состояние не меняется, пока пользователь не нажал «Удалить». Фильтрации карточек
в предпросмотре нет; список перестраивается только повтором упавших фрагментов —
этот путь покрыт async-тестом.

---

## 7. Скриншоты «до/после»

Реальные Flutter-рендеры того же production-экрана на 1000×1700 (шрифты
приложения), изображения — валидные PNG разных цветов.

- `Redesign/audit/final/cf40/before/replace_question_card1/after_action.png`
  — **дефект:** жёлтая новая картинка появилась у «Вопрос A», у «Вопрос B»
  осталась зелёная;
- `.../after/replace_question_card1/after_action.png` — исправлено: у A
  красная, у B жёлтая;
- `.../before/delete_question_card1/after_action.png` — **дефект:** карточка A
  без изображения, B зелёная;
- `.../after/delete_question_card1/after_action.png` — исправлено: A красная,
  B без изображения;
- `replace_answer_card1` — то же для ответной стороны;
- контактные листы: `cf40/contact_sheet_replace_question.png`,
  `contact_sheet_delete_question.png`, `contact_sheet_replace_answer.png`.

Payload каждого сценария — `cf40/<phase>/<scenario>/payload.txt` (данные
импорта по карточкам).

Скриншоты «before» сняты тем же harness после временного восстановления старой
проводки (локальный откат только этого файла, SHA-256 fixed-снимка до/после
совпал: `34CFDE4E…A2AAB48`); production-код в репозитории — исправленный.
После восстановления regression-набор прогнан заново — GREEN.

---

## 8. Асинхронные операции

| Сценарий | Поведение после фикса |
|---|---|
| Две замены (карточки 1 и 2), завершение в обратном порядке | каждая применяется к своей карточке и своему изображению (по `cardId` + объекту) |
| Пока открыт пикер, список перестроен повтором (B/A/C) | замена попадает в B (id), а не в текущий элемент `[1]` |
| Пока открыт пикер, целевое изображение удалено | замена отменяется; в конец стороны не дописывается |
| Карточка исчезла из списка (перестройка без неё) | операция отменяется, соседние не меняются |
| Повторное/двойное нажатие | после первой замены исходный объект исчезает; вторая операция отменяется (не перезаписывает чужое) |
| Ошибка чтения файла | сообщение об ошибке, состояние не меняется |
| Отмена пикера | состояние не меняется |
| Сбой импорта | состояние карточек сохраняется, повторный импорт проходит |

---

## 9. Тестирование (сводка)

| Проверка | Результат |
|---|---|
| Новый widget-набор CF-40 | **20 passed** (RED-ядро: 14 failed / 5 passed на 19 сценариях) |
| Новый persistence-набор (Drift + MediaStore + перезапуск) | **3 passed** |
| `test/widget/generation` + `test/widget/cards` + persistence | **292 passed** |
| Полный `fvm flutter test --no-pub` | **4358 passed + 4 skipped, 0 failed**, exit 0 |
| `fvm flutter analyze --no-pub` | **No issues found!** |
| Форматирование изменённых Dart-файлов | `dart format`: 0 changed (после форматирования) |

Полный прогон обязателен (CF-40 — P2, целостность содержимого карточек).

---

## 10. Git

- Ветка: `main`; HEAD: `c00a46bfd1d04c0acf02c38fde4c18b153545098` — до и
  после работы не менялся.
- Коммитов, push, `reset`, `clean`, `stash`, destructive checkout нет.
- На старте рабочая копия уже содержала незакоммиченные изменения
  REDESIGN-04…30 и CF-39 (76 tracked-файлов в статусе `M`, 364 untracked-записи;
  полный `git status` зафиксирован в сессии). Все они сохранены; ни одна
  pre-existing правка не откатана и не переформатирована.
- CF-40 добавил:
  - изменён `test/helpers/generation_fakes.dart` — опциональный `hint` в
    тестовой фикстуре (production-модель не менялась);
  - правка production — внутри уже изменённого
    `lib/ui/generation/generation_preview_screen.dart` (CF-40 hunks локальны:
    адресация изображений);
  - новые: `test/widget/generation/cf40_image_target_test.dart`,
    `test/integration/cf40_image_target_persistence_test.dart`,
    `tool/cf40/shots_test.dart`, `Redesign/audit/final/cf40/**`,
    `Redesign/audit/final/CF40_IMAGE_TARGET_FIX.md`;
  - обновлены документы: `journal/STATE.md` (уже M на старте),
    `Redesign/journal/STATE.md`, `Redesign/audit/final/ISSUES_REGISTER.md`,
    `Redesign/audit/final/integration/REGRESSIONS.md`.
- После работы: **77** tracked `M` (76 прежних + `generation_fakes.dart`),
  **367** untracked-записей (364 прежних + три новых top-level: два теста и
  `tool/cf40/`). Артефакты `Redesign/audit/final/cf40/` находятся внутри уже
  untracked-дерева `Redesign/`.
- Полный `git status --short` после работы (444 строки) —
  `Redesign/audit/final/cf40/evidence/GIT_STATUS_FULL.txt`.

---

## 11. Ограничения и остаточные риски

1. Системный пикер в production модален, поэтому две замены «одновременно» —
   тестовый сценарий (scripted gateway); он проверяет именно identity-guard, а
   не реальную возможность открыть два пикера.
2. Перестройка списка в production возможна только повтором упавших
   фрагментов; отдельного перетаскивания/фильтра карточек в предпросмотре нет.
   Перестройка в async-тесте воспроизводится production-методом
   `_rebuildCards(merge: true)` после `retryFailed`.
3. Удаление изображения в предпросмотре без диалога подтверждения (как и до
   CF-40) — отмены «подтверждения удаления» не существует; отмена операции
   проверена для выбора файла и для устаревшей цели.
4. У `GeneratedCardImage` нет стабильного id в модели, поэтому идентичность
   изображения — `identical` объекта в списке карточки. Это соответствует
   текущей модели (объект immutable, заменяется целиком) и не требует миграции
   БД; при появлении редактирования объектов в модели понадобится явный id.
5. Скриншоты — реальные Flutter-рендеры в тестовом окружении, не на физических
   устройствах; цвета намеренно контрастные (8×8 PNG) для доказательства
   адресации.
6. «Перезапуск» проверен переоткрытием файловой БД в тесте, не перезапуском
   процесса приложения.
7. Live-API не затрагивались; сетевые сценарии генерации не прогонялись.

---

## 12. Артефакты

- Отчёт: этот файл.
- RED/GREEN: `Redesign/audit/final/cf40/evidence/` —
  `RED_widget.log`, `GREEN_widget.log`, `GREEN_persistence.log`,
  `TARGETED_generation_cards.log`, `FULL_TEST_final.log`, `ANALYZE.txt`,
  `FORMAT.txt`, `GIT_STATE.txt`, `GIT_STATUS_FULL.txt`.
- PNG до/после и payload: `Redesign/audit/final/cf40/{before,after}/…`.
- Контактные листы: `Redesign/audit/final/cf40/contact_sheet_*.png`.
- Harness (вне CI): `tool/cf40/shots_test.dart`.
- Реестры: `ISSUES_REGISTER.md` (CF-40 → fixed), `REGRESSIONS.md`;
  журналы: `journal/STATE.md`, `Redesign/journal/STATE.md`.
