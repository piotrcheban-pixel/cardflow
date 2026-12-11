# S3 · GEN-A3 — дешёвый критик (окно текста, rejected-only, пропуск детерминированных)

**Статус:** GREEN (целевые тесты), `flutter analyze --no-pub` — 0 issues, `dart format` — 0 изменений.
**Ветка:** `main @ fbbae9c0`, общее дерево ORCH3; **коммитов нет**, полный `flutter test`
не запускался (запрещено заданием). Live-стенд не трогался.

Цель среза — снизить цену семантического критика P6, **не ухудшая фильтр**: тот же
набор отказов, что ловил критик, продолжает работать, а платить за него теперь
приходится меньше за счёт трёх рычагов (A3.1–A3.3) и компактных лимитов (A3.4).

---

## 1. Что сделано

### 1.1. Окно текста вместо всего `unitText` (A3.1)

Новый чистый хелпер — `lib/domain/generation/acceptance/critic_window.dart`:

| Точка | Строки |
|---|---|
| `kCriticWindowRadius = 300` | 23 |
| `kCriticWindowQuoteLimit = 1200` — предел цитаты для окна | 30 |
| `criticTextWindows(unitText, cards, {radius})` — окна, слияние, порядок | 68–126 |
| `buildCriticWindowText(...)` — текст окон с `<fragment cards="c0 c3">` | 134–166 |
| `_locateExcerpt` — поиск цитаты в исходном тексте | 172–208 |

Правило: окно `[начало цитаты − 300, конец цитаты + 300]` в **исходном** тексте
юнита (границы обрезаются), пересекающиеся/соприкасающиеся окна объединяются,
порядок — по тексту, id карточек — в порядке входа. Цитата ищется:
1) прямым вхождением после свёртки регистра/`ё→е` (длина сохраняется — смещения
годятся для исходной строки); 2) словами цитаты через `\s+` (другие пробелы и
переносы); 3) самым длинным словом (≥ 4) — последний шанс. Ненайденная цитата
окна не даёт. Если не найдено **ни одной** (в production недостижимо: provenance
не пускает такие карточки), отдаётся ограниченный фрагмент начала текста
(`2×radius`) с id всех карточек — критик не остаётся без материала.
Цитата длиннее 1 200 символов обрезается для поиска окна: `source_excerpt` в
схеме A8.4 не ограничен, иначе один длинный ответ модели вернул бы всю
экономию (окно ≤ 1 200 + 2×300 символов).

Сборка запроса — `lib/domain/generation/acceptance/critic_stage.dart:745`:
`CriticBatchRequest.unitText` теперь содержит только окна **этой порции**
(первый проход, перепроверка, починка — один и тот же `_call`). В перепроверку
уходят окна только перепроверяемых карточек: чужие id в `<fragment>` не
попадают (тест `critic_stage_test.dart:563-628`).

### 1.2. Компактный rejected-only ответ и промпт `critic-v3` (A3.2)

| | `critic-v2` | `critic-v3` |
|---|---|---|
| Файл docs | `docs/prompts/critic-v2.txt` | `docs/prompts/critic-v3.txt` (новый) |
| Символов (Dart string) | 4 340 | **3 434** (−20,9 %) |
| Байт UTF-8 | 7 159 | **5 839** (−1 320 Б) |
| Версия | `cardCriticPromptVersion = 'critic-v2'` | `'critic-v3'` |

Промпт — `lib/api/prompts/critic_prompt.dart:21,36`; схема —
`cardCriticResponseSchema` (`:97`): корень-объект `{"rejected":[{"id","reason"}]}`,
`reason` — enum из пяти кодов, `additionalProperties: false`. Корень остаётся
объектом (как и раньше) ради strict-schema лестницы ADR-021; само тело ответа —
массив только отклонённых карточек.

Сопоставление кодов с доменными критериями (`CriticReason`):

| Код `critic-v3` | Доменная причина | Критерий |
|---|---|---|
| `notEducational` | `notEducational` | служебный вопрос о документе/организации (drop) |
| `duplicate` | `duplicate` | тот же факт, что другая карточка порции |
| `wrongAnswer` | `notGrounded` | ответ неверен/не подтверждён материалом |
| `tooVague` | `unclear` | вопрос расплывчат, ответ нельзя проверить |
| `notFromSource` | `irrelevant` | вопрос не о материале юнита |

Правила служебного вопроса (номер работы, страница, объём, оформление,
преподаватель, баллы, срок, защита — «нельзя “спасти” правкой») и правило
`ДУБЛЬ`/`переформулировка` сохранены в промпте дословно по смыслу; добавлено
«решай в пользу отклонения», если материал не подтверждает карточку — фильтр
не ослаблен.

Парсер — `lib/api/generation/http_card_critic.dart:201-241` (маппинг кодов — `:247-266`):
- карточка без item в `rejected` — **принята** (успешные в ответ не входят);
- неизвестный id и повторный id игнорируются (чужой item не отклоняет карточку);
- отсутствие `rejected`, невалидный JSON/схема, неизвестный `reason` —
  `GenerationException(invalidResponse)` → `CriticStage` делает **fail-open**
  (порция принимается, критик отключается; карточки не теряются).

Домен (`critic_stage.dart`) не требует item на каждую карточку: отсутствие =
`ok` (`_itemFor`, `:773`); во втором проходе отсутствие = «восстановлена»
(`_verdictFor` получает ok-default только для перепроверенных id). Это прямо
покрыто тестом `critic_stage_test.dart:461-` («второй проход не вернул
карточку — она восстановлена»).

### 1.3. Пропуск детерминированно подтверждённых карточек (A3.3)

`CriticStage._canSkip` (`critic_stage.dart:463-492`); включается
`CriticSettings.skipDeterministicallyConfirmed` (по умолчанию `true`, `:250`;
`false` — абляция). Пропуск, только если **все** условия выполнены:

1. не активен `force` (раунд починки — вердикт окончательный);
2. `source_excerpt` дословно найден в тексте **своего** юнита тем же
   `excerptMatchesUnit` из `provenance_stage.dart`, и нормализованная длина
   цитаты ≥ 40 (`kSourceExcerptMinLiteralLength`) — то же правило, что у
   provenance;
3. `answerInFrontOverlap(front, back) < 0.35` (`kCriticSkipAnswerInFrontOverlap`);
4. расстояние почти-дубля больше `kNearDuplicateHammingThreshold + 2 = 5` —
   и до карточек прошлых порций (`NearDuplicateIndex.nearestDistance`,
   `near_duplicate.dart:102`), и до карточек текущей порции (по заранее
   посчитанным хешам, без сравнения с собой);
5. `front`/`back` не пусты.

Пропущенная карточка принимается без LLM-вызова (детерминированные стадии её
уже пропустили); в индекс почти-дублей она попадает, чтобы следующая похожая
карточка уже не пропускалась. `reset()` очищает и память, и счётчик.

Почему фильтр не ослаблен: служебные вопросы, «ответ в вопросе», почти-дубли и
провенанс — это **per-card/batch стадии до критика** (`trivia_stage`,
`answer_in_front_stage`, `NearDuplicateCardStage`, `SourceProvenanceStage`);
пропуск возможен только для карточки, которая их уже прошла, и только когда
цитата подтверждена дословно. Остальные карточки идут к критику как раньше.

### 1.4. Метрика `skippedByDeterministic`

| Точка | Файл:строка |
|---|---|
| геттер `CriticStage.skippedByDeterministic` | `critic_stage.dart:356` |
| `GenerationRoundResult.criticSkipped` | `round_result.dart:106,216` |
| проброс P4 → результат | `round_loop.dart:1473` |
| `GenerationReport.criticSkipped` | `generation_report.dart:180,502` |
| заполнение отчёта P-пути | `generation_p_path.dart:2044` |
| debug-диагностика `CRITIC … пропущено=N` | `generation_diagnostics.dart:316-322` |
| audit-строка `[critic] вне критика (детерминированные): N` | `generation_p_path.dart:663,1329` |

### 1.5. Лимиты критика (A3.4)

- `temperature: 0` — было и осталось (`http_card_critic.dart:129`; тест).
- `reasoning: ReasoningMode.disabled` — из A2, не менялось (guard-тест зелёный).
- `maxOutputTokens`: **8192 → 2000** (`http_card_critic.dart:51`). Ответ —
  `{"rejected":[]}` ≈ 6 токенов, 40 отклонённых ≈ 400 токенов; 2000 — запас,
  `max_tokens` не тарифицируется, но старый лимит был под многословные вердикты
  и рассуждение, которых больше нет.

---

## 2. Ожидаемое Δ¥/токенов (offline-замер S1/50)

### 2.1. Факт «до» (A2.1/A2.4, S1/50, `gen-ru-v13`, critic-v2)

Критик — 2 вызова (40 + 10 карточек), полный `unitText` в каждом:

| Вызов | вход | выход | ¥ |
|---|---:|---:|---:|
| 40 карточек | 24 236 | 2 225 | 0,033136 |
| 10 карточек | 15 814 | 561 | 0,018058 |
| **итого критик** | **40 050** | **2 786** | **0,051194** |

Доля критика в прогоне — **25,63 %** от ¥0,199770 (A2.1); без критика
¥0,148576 (−25,6 %).

### 2.2. A/B на текущем дереве (A1+A2+A3), S1/50, `a3s1c50*`

Оба прогона: `accepted=50/50`, `rounds=1`, `critic_rejected=0`; вызовы
генерации идентичны (22 442 + 23 119 + 23 649 = 69 210 входных токенов) — A3
не меняет генерацию, только критика.

| Метрика | skip ON (прод) | skip OFF (A/B) | Δ |
|---|---:|---:|---:|
| вызовов модели | **3** (`cards`) | 5 (`cards` 3 + `critic` 2) | **−2** |
| токенов входа | 69 210 | 97 800 | **−28 590 (−29,2 %)** |
| токенов выхода | 17 902 | 17 914 | −12 |
| ¥ (off-peak) | **0,140818** | 0,169456 | **−0,028638 (−16,9 %)** |
| `critic_skipped` | 50 | 0 | +50 |

Критик в этом же дереве, но **без пропуска** (тот же формат v3, окна, лимиты):
20 479 in / 6 out / ¥0,020503 (40 карточек) + 8 111 / 6 / ¥0,008135 (10) =
**28 590 / 12 / ¥0,028638**.

| Сравнение | вход | выход | ¥ |
|---|---:|---:|---:|
| critic-v2, полный юнит, items | 40 050 | 2 786 | 0,051194 |
| critic-v3, окна, rejected-only | 28 590 | 12 | 0,028638 |
| Δ формата (без пропуска) | **−11 460 (−28,6 %)** | **−2 774 (−99,6 %)** | **−0,022556 (−44,1 %)** |
| Δ с пропуском 100 % (профиль S1) | −40 050 | −2 786 | **−0,051194 (−100 %)** |

По вызовам: 40-карточный батч подешевел на 15,5 % по входу (окна 40 карточек
покрывают значительную часть юнита), 10-карточный — на 48,7 % (главный эффект
окна); выход сократился почти до нуля из-за rejected-only. Промпт короче на
906 симв. (−~360 ток.) на каждый вызов.

### 2.3. Что ждать в live

Экономия = формат (−44 % цены критика) + доля пропущенных карточек S×остаток.
На 50-карточном прогоне A2.1 (¥0,19977, критик ¥0,051194):

| Доля пропущенных S | цена критика | Δ к run |
|---|---:|---:|
| 0 % | 0,028638 | **−0,022556 (−11,3 %)** |
| 50 % | ≈0,014319 | −0,036875 (−18,5 %) |
| 100 % | 0 | **−0,051194 (−25,6 %)** |

Offline-профиль S1 даёт S=100 % (скриптовая модель цитирует дословно) — это
**верхняя** граница; live-доля зависит от того, насколько модель цитирует
материал дословно (длина ≥ 40, без пересказа). Точный live-замер — A6/A3.1 с
живым ключом (сейчас live-стенд занят).

---

## 3. Тесты: RED → GREEN

### 3.1. RED

- **RED-1** (первый прогон нового `critic_window_test.dart` до реализации):
  компиляция — `Method not found: 'buildCriticWindowText'`,
  `'CriticWindowRequest' isn't a type` (вывод в сессии; отдельного файла нет).
- **RED-2** — `.dsh-orch3-s3-A3-red2.log`, `+6 −13`, assertion-level:
  - `Expected: 'critic-v3' / Actual: 'critic-v2'`;
  - `Expected: contains '{"rejected":[]}' / Actual: 'РОЛЬ\n'`;
  - `Expected: ['rejected'] / Actual: ['items']`;
  - `No named parameter with the name 'skipDeterministicallyConfirmed'`;
  - `The getter 'skippedByDeterministic' isn't defined`, `'criticSkipped' isn't
    defined` (метрика отсутствовала).

### 3.2. GREEN

| Лог | Что | Результат |
|---|---|---|
| `.dsh-orch3-s3-A3-green2.log` | critic_stage, prompt, http critic, diagnostics, near_dup, p_path critic | **+61 All tests passed!** |
| `.dsh-orch3-s3-A3-green3.log` | оба каталога `acceptance`, prompt/http critic, diagnostics, near_dup, reasoning guard | **+188** |
| `.dsh-orch3-s3-A3-green4.log` | все `test/integration/generation_p_path_*` | **+25 ~4** (4 bench-кейса skip без `TEZO_BENCH`) |
| `.dsh-orch3-s3-A3-green6.log` | generation_report×3, round_loop/round_loop_critic/resume/quality_gates | **+64** |
| `.dsh-orch3-s3-A3-green-final.log` | финальный целевой прогон (18 файлов) | **+233 ~4 All tests passed!** |
| `.dsh-orch3-s3-A3-analyze-final.log` | `fvm flutter analyze --no-pub` | **No issues found!** |

Формат: `fvm dart format --output=none --set-exit-if-changed` по 20 изменённым
файлам — 0 изменений (exit 0).

Новые/обновлённые тесты:

- `test/unit/domain/generation/acceptance/critic_window_test.dart` (новый):
  границы ±300, обрезка начала/конца, слияние пересечений, порядок, предел
  длины цитаты (окно не раздувается), далёкие
  окна без чужих цитат, пробелы/переносы/регистр, ненайденная цитата, заглушка,
  формат `<fragment cards="…">`, пустой вход.
- `critic_stage_test.dart`: группы «компактный ответ (rejected-only)» (нет
  item → принята; пустой rejected; второй проход не вернул → восстановлена;
  невалидный ответ → fail-open), «окно текста» (окно вместо unitText, во втором
  проходе только свои id), «пропуск детерминированных» (полный пропуск,
  answer-in-front ≥0,35, короткая цитата, почти-дубль, выключенная настройка,
  force, reset).
- `http_card_critic_test.dart`: rejected-only, пустой rejected, неизвестный id,
  дубль id, все пять кодов, невалидный JSON/нет `rejected`/неизвестный reason →
  `invalidResponse`, `temperature 0` + `thinking.disabled` + `max_tokens 2000`.
- `critic_prompt_test.dart`: байтовое равенство `docs/prompts/critic-v3.txt`,
  сохранность v1/v2, служебные категории, правило дубля, компактный ответ,
  rejected-only схема, сообщение с окнами.
- `generation_p_path_critic_test.dart`: S1-профиль на фейковом транспорте —
  `accepted=50/50`, `criticRejected=0`, критик не вызывался,
  `report.criticSkipped=50`; контроль с выключенным пропуском — тот же accepted,
  критик вызывался, `criticSkipped=0`.
- `generation_diagnostics_test.dart`: `пропущено=3` в строке критика.
- `near_duplicate_test.dart`: `nearestDistance` (пусто → 64, тот же → 0, чужая
  тема > порог+2).
- `test/orch3/cost_bench_smoke_test.dart`: сводка `critic_skipped` /
  `critic_skip_deterministic`, ожидание «критик может не вызываться», метка
  v3; `tool/orch3/cost_bench/*` — rejected-only ответ скриптовой модели,
  флаг `CB_SKIP_CRITIC=0` для A/B.

---

## 4. Риски и ограничения

1. **Доля пропущенных в live неизвестна.** Offline S1 — 50/50 (скриптовая
   модель цитирует дословно). Если live-цитаты пересказаны/короче 40 символов,
   пропуск не срабатывает, и остаётся только экономия формата (−44 % цены
   критика, ≈−11 % прогона). Верхняя граница (−25,6 %) и нижняя (−11,3 %) —
   в §2.3; нужен live-замер A6/A3.1.
2. **Пропуск может принять карточку, которую критик отклонил бы:**
   `wrongAnswer`/`notFromSource` при дословной цитате, смысловой дубль с
   расстоянием SimHash > 5. Это цена требования брифа; защита — строгие
   детерминированные условия (дословная цитата ≥ 40, answer-in-front < 0,35,
   distance > 5) и то, что служебные вопросы/ответ-в-вопросе/почти-дубли/
   провенанс отсекаются **до** критика. Рекомендуется слепой A6: качество
   принятых skip-карточек против карточек, прошедших критика.
3. **Окно помогает не всегда.** Батч на 40 карточек, цитирующих разные места,
   покрывает большую часть юнита: вход 40-карточного вызова упал лишь на 15,5 %
   (24 236 → 20 479). Экономия входа растёт с числом батчей/малым числом
   карточек в батче (10 карточек: −48,7 %); экономия выхода (rejected-only) —
   устойчивая и не зависит от числа карточек.
4. **Пять кодов вместо восьми — сжатие смысла.** `wrongAnswer→notGrounded`,
   `tooVague→unclear`, `notFromSource→irrelevant`; `answerInQuestion` из wire
   больше не приходит (эту роль выполняет детерминированная стадия
   answer-in-front). В `rejectedByReason` всё равно пишется `critic_rejected`,
   так что на проводку/отчёт это не влияет, только на формулировку промпта.
5. **Корень ответа — объект `{"rejected":…}`,** а не голый массив из брифа:
   strict-schema лестница ADR-021 ожидает объект; массив — поле `rejected`.
   Парсер понимает только новый формат; старый ответ модели = fail-open
   (критик отключается, карточки остаются).
6. **Bench-режим требует пере-базы.** `cost_bench_smoke_test` в bench-режиме
   падает на guard `_expectLibUnchanged` (baseline-хеши сняты до правок A1/A2/A3
   — в общем дереве это ожидаемо; сам прогон завершился и записал артефакты).
   `generation_p_path_injection_test` (W1.3, bench-кейсы) жёстко ждёт
   `calls=5`, `cost=0.182745`, `tokens_in=99993` — числа уже были неверны после
   A1/A2 (gen-ru-v15) и теперь дополнительно меняются (`critic` 2 → 0 вызовов,
   `¥0.140818` на текущем дереве). Файл W1.3 не трогал: пере-база — A3.1.
7. **Память почти-дублей у критика живёт в отрезке.** После `resume`/`reset`
   она пуста; восстановленные карточки снимка не участвуют в проверке
   distance > 5 (их фронты есть только у `NearDuplicateCardStage`, порог 3).
   Skip-риск для похожих карточек после resume чуть выше — ограничение
   зафиксировано.
8. **Промпт v3 не проверен живой моделью.** Смена формата ответа и пяти кодов
   может изменить долю отказов; нужен live-прогон (сейчас стенд занят) и A6.

---

## 5. Файлы (наши правки; номера строк — текущие)

**Новые:**
- `lib/domain/generation/acceptance/critic_window.dart` (23, 30, 68–126, 134–166, 172–208);
- `docs/prompts/critic-v3.txt` (3 434 симв. / 5 839 Б, UTF-8 без BOM, LF);
- `test/unit/domain/generation/acceptance/critic_window_test.dart`.

**Критик:**
- `lib/domain/generation/acceptance/critic_stage.dart` (50, 53, 250, 287, 356, 383–451, 463–492, 736–778);
- `lib/api/prompts/critic_prompt.dart` (21, 36–94, 97–124, 127);
- `lib/api/generation/http_card_critic.dart` (51, 129, 201–241, 247–266);
- `lib/domain/generation/near_duplicate.dart` (102).

**Метрика:**
- `lib/domain/generation/acceptance/round_result.dart` (106, 216);
- `lib/domain/generation/acceptance/round_loop.dart` (1473 — одна строка проброса);
- `lib/domain/generation/generation_report.dart` (180, 502);
- `lib/api/generation/generation_diagnostics.dart` (316–322);
- `lib/api/generation/generation_p_path.dart` (663, 1329, 2044).

**Стенд/тесты:**
- `tool/orch3/cost_bench/scripted_transport.dart` (`_criticReply` — rejected-only;
  заодно убран разбор старых items);
- `tool/orch3/cost_bench/bench.dart` (метка v3, `critic_skipped`,
  `critic_skip_deterministic`, `CB_SKIP_CRITIC`);
- `test/orch3/cost_bench_smoke_test.dart` (skip-aware проверки, проброс флага);
- `test/unit/domain/generation/acceptance/critic_stage_test.dart`;
- `test/unit/api/generation/critic_prompt_test.dart`;
- `test/unit/api/generation/http_card_critic_test.dart`;
- `test/unit/api/generation/generation_diagnostics_test.dart`;
- `test/unit/domain/generation/near_duplicate_test.dart`;
- `test/integration/generation_p_path_critic_test.dart`.

**Не тронуто:** промпт `gen-ru-v15`, схема A8.4 и парсер карточек, UI/l10n,
упаковка юнитов; `round_loop.dart` — только одна строка проброса метрики.

---

## 6. Проверки (команды и логи)

| Проверка | Команда | Результат |
|---|---|---|
| Формат | `fvm dart format --output=none --set-exit-if-changed <20 файлов>` | 0 изменений, exit 0 |
| Анализатор | `fvm flutter analyze --no-pub` | **No issues found!** (`.dsh-orch3-s3-A3-analyze-final.log`) |
| Целевые тесты | `fvm flutter test --no-pub <18 файлов из §3.2>` | **+233 ~4 All tests passed!** (`.dsh-orch3-s3-A3-green-final.log`) |
| RED | `fvm flutter test --no-pub <6 файлов>` | `+6 −13` (`.dsh-orch3-s3-A3-red2.log`) |
| Offline A/B S1/50 (skip ON) | `fvm flutter test test/orch3/cost_bench_smoke_test.dart --no-pub --dart-define=TEZO_BENCH=1 --dart-define=CB_SCENARIO=S1 --dart-define=CB_CARDS=50 --dart-define=CB_TAG=a3s1c50` | прогон завершён, guard `_expectLibUnchanged` упал (дерево изменено A1/A2/A3); артефакты `orchestration/orch3/bench/S1-offline-c50-s11-a3s1c50-20261210T183906Z.{json,jsonl}` |
| Offline A/B S1/50 (skip OFF) | то же + `--dart-define=CB_SKIP_CRITIC=0 --dart-define=CB_TAG=a3s1c50noskip2` | то же; артефакты `…a3s1c50noskip2-20261210T184030Z.{json,jsonl}` |

Полный `flutter test` не запускался по указанию задания. Live-вызовы не
делались.
