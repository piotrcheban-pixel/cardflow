# PROMPT_UPGRADE_DECISIONS — миграция промптов Claude Opus (пост-ORCH3)

**Дата:** 2026-12-11, 20:00–20:47 Europe/Moscow (две фазы)
**Контекст:** владелец передал версии промптов от Claude Opus: `intent-router-v2`,
`critic-v4`, `image-stage-v2`, `gen-ru-v14` и новый
`PromptRulePrecedenceBuilder` (с блоком `[HARD CONSTRAINT · НАПОМИНАНИЕ]`).
Задача — заменять **строго по одному**, с офлайн- и live-проверками; при
ухудшении — откат и запись причины. Вторая фаза — `PromptRulePrecedenceBuilder`
Claude **v2** (сессия 6, примеры ХОРОШО/ПЛОХО и капс-напоминание).

**Итог:** три промпта приняты. Первая версия билдера отклонена и откачена
(D-PROMPT-04); **вторая версия (`claude_v2`) принята** — S6 дал **10/10**
принятых (D-PROMPT-05). Живой расход — **≈¥0.299** за обе фазы
(ledger ¥0.2955 + микропробы ≈¥0.004), бюджеты ¥0.5 и ¥0.15 не превышены.

## D-PROMPT-01 · `intent-router-v2` — принят

**Замена.** `lib/api/prompts/intent_router_prompt.dart`: версия
`intent-router-v1` → `intent-router-v2`; дословная копия —
`docs/prompts/intent-router-v2.txt` (SHA-256 совпадает с файлом владельца,
байт-в-байт). `v1` сохранён. В `http_intent_resolver.dart` строка ошибки
теперь берёт версию из константы, а не хардкодит `v1`.

**Офлайн.** 36 тестов роутера (промпт, HTTP-резолвер, локальные правила
`IntentRouter`, интеграционный `generation_scope_flow_test`) — зелёные.
Добавлены проверки структуры v2: три шага области, защита от инструкций
внутри `<units>`/`<wishes>`, тема всего материала = `all`.

**Live (S1, биология, N=10).** `pv2_s1`: accepted **10/10**, 3 вызова,
**¥0.031724**, hit 91.9 %, wall 29.8 с. Роутер ответил
`{"status":"all","selectedUnitIds":[],"explanation":"Пожелание задаёт
тематический акцент, но не сужает область документа."}` — то есть
неограничивающее пожелание не сузило материал.

**A/B v1↔v2 (только роутер, реальный DeepSeek, ≈¥0.002).**
- «20 карточек по работе 5»: v1 и v2 вернули `resolved` с одним и тем же
  набором `unit:w5_theory` + `unit:w5_questions`.
- «Сделай карточки по пятой работе»: v1 и v2 вернули `resolved` `unit:w5`.

**Вывод.** Ухудшения нет; v2 структурно строже (явная неоднозначность,
защита от prompt-injection в данных) — **оставлен**.

## D-PROMPT-02 · `critic-v4` — принят

**Замена.** `lib/api/prompts/critic_prompt.dart`: `critic-v3` → `critic-v4`;
дословная копия — `docs/prompts/critic-v4.txt` (SHA-256 совпадает).
`v1`–`v3` сохранены. Комментарии адаптера/домена обновлены на `v4`.

**Офлайн.** 63 теста критика (промпт, HTTP, стадия приёмки, round-loop,
окна цитирования, P-путь) — зелёные. Добавлены проверки блока
«КАК ЧИТАТЬ КАРТОЧКУ»: cloze-разметка `{{c1::…}}` — не «ответ в вопросе»,
LaTeX — оформление; порядок проверок
`notEducational → notFromSource → wrongAnswer → tooVague → duplicate`;
пустой `<unit>` — проверка по общепринятым знаниям без `notFromSource`.

**Live (только критик, ≈¥0.001).** Батч: две нормальные cloze-карточки
(числовое скольжение и формула через `\frac`), одна нормальная basic и один
служебный вопрос. Результат: отклонён **только** служебный
(`c3 → notEducational`); обе cloze и basic приняты. Это ровно критерий
владельца «перестал браковать нормальные cloze».

**Вывод.** **Оставлен.**

## D-PROMPT-03 · `image-stage-v2` — принят

**Замена.** `lib/api/prompts/image_stage_prompt.dart`: `image-stage-v1` →
`image-stage-v2`; дословная копия — `docs/prompts/image-stage-v2.txt`
(SHA-256 совпадает). `v1` сохранён. Строка ошибки классификатора берёт
версию из константы.

**Офлайн.** 32 теста стадии изображений (промпт, HTTP-классификатор, стадия,
конкурентность, storage) — зелёные. Добавлена проверка правила анатомии:
«Для анатомии, медицины и болезней выбирай diagram или illustration,
а не photo».

**Live (только классификатор, ≈¥0.001).** Три карточки:
двуглавая мышца, митохондрия, гастрит. Все решения — **`kind=diagram`**:
`biceps brachii muscle anatomy diagram`,
`mitochondria structure cross-section diagram`,
`gastritis stomach mucosa diagram`. Ни одного `photo`.

**Вывод.** **Оставлен.**

## D-PROMPT-04 · `PromptRulePrecedenceBuilder` Claude (первая версия) — **ОТКЛОНЁН, ОТКАЧЕН**

**Что проверялось.** S6 «только формулы»: N=10, материал
`orchestration/genopt/materials/photosynthesis.txt`, off-peak. Критерий
владельца: модель перестала игнорировать запрет на числа в `back`.

### Факт 1. Блок НАПОМИНАНИЕ в production не доставлялся

`UicePreflight` собирает `<rules>` вызовом
`promptBuilder.build(..., includeBaseTemplate: false)`, а версия Claude делала
`return` **до** блока напоминания. В первом live-прогоне `pv2_s6`
в `<rules>` не было `[HARD CONSTRAINT · НАПОМИНАНИЕ]` (проверено по сырому
запросу `raw/002_generation.json`). Это дефект интеграции: «напоминание в
конце» в текущей архитектуре не попадало в промпт.

Для честной проверки early-return временно исправлен: напоминание
добавляется и при `includeBaseTemplate=false`. После этого в `<rules>`
появился блок с теми же hard-правилами — прогон `pv2_s6b` подтвердил
наличие `НАПОМИНАНИЕ`, `РАЗРЕШЕНО ТОЛЬКО: формулы` и `ФОРМУЛЫ`.

### Факт 2. Даже с напоминанием числа не исчезли

| Прогон | Пожелание | Напоминание в `<rules>` | accepted | produced | gate-отказов | ¥ |
|---|---|---|---|---|---|---|
| `pv2_s6` | «Только формулы и определения» | **нет** (early-return) | 0/10 | 11 | 9 | 0.110351 |
| `pv2_s6b` | «Только формулы» | **да** | 0/10 | 12 | 10 | 0.075323 |

В `pv2_s6b` модели всё равно вернули числовые `back`, например:
`H2O → O2 (E0 = +0,82 В)`, `НАДФ+ (E0 = −0,32 В)`,
`E0 = −0,7 В`, `C6H12O6`, `4O˙H⟶OA2+2HA2O`,
`6 CO2, 12 НАДФН и 18 АТФ`. Все 10 карточек после приёмки отброшены
`ContentTypeGate` с `violated=formulas` («карточка не прошла ни один
разрешённый детектор содержимого», `content-type-gate-v2`). Итог — **0/10
принятых**.

### Факт 3. Хуже исторического baseline старого билдера

Для сравнения (не same-day A/B): исторический S6 на старом билдере
`critic-v3`/v13 в ORCH3 D-046 — **15/20 accepted**, content-Judge
10/15 = 0.667, ¥0.4419. Новый билдер дал **0/10** — принятие ухудшилось,
а запрет чисел не сработал.

### Почему версия Claude не подошла DeepSeek/TEZO

1. **Архитектурное несовпадение.** Билдер предполагает сборку полного
   промпта с базовым шаблоном (`includeBaseTemplate=true`); production UICE
   собирает `<rules>` отдельно (`false`) и вставляет его перед `<task>`.
   Блок «в конце» в версии Claude — мёртвый код для production, пока
   меняется проводка.
2. **Поведение DeepSeek не изменилось.** Даже с доставленным напоминанием
   модель продолжала выдавать числовые потенциалы и стехиометрию; запрет
   «числа/даты/единицы/процедуры в back» не пересилил базовую эвристику
   покрытия фактов.
3. **Строгий «back — только формула или закон» сузил выход до химических
   уравнений**, которые детектор `formulas` гейта не распознаёт как формулу.
   Отсюда 0/10 accepted: не «стало чище», а «стало нечего принять».

**Решение.** `lib/core/generation/prompt_rule_precedence_builder.dart`
восстановлен из `HEAD` (байт-в-байт); связанные тесты
(`coverage_and_prompt_test.dart`, `generation_orchestrator_test.dart`,
`uice_preflight_test.dart`) тоже восстановлены из `HEAD`. Копия
Claude-версии сохранена как артефакт:
`build/prompt_rule_precedence_builder.claude.dart`.

**Оставлено из этой же версии:** ничего; промпты `intent-router-v2`,
`critic-v4`, `image-stage-v2` независимы и приняты (D-PROMPT-01…03).

## D-PROMPT-05 · `PromptRulePrecedenceBuilder` Claude **v2** (сессия 6) — принят

**Замена.** Версия владельца сохранена байт-в-байт как
`build/prompt_rule_precedence_builder.claude_v2.dart` (SHA-256
`DBDB9E14…`) и установлена в
`lib/core/generation/prompt_rule_precedence_builder.dart`. Точная
production-копия — `build/prompt_rule_precedence_builder.claude_v2.installed.dart`.

**Интеграционные правки (не меняют текст правил):**
1. Напоминание вынесено из-под `if (!includeBaseTemplate) return`: production
   UICE собирает `<rules>` с `includeBaseTemplate=false`, иначе блок «в конце»
   снова не дошёл бы до модели. Теперь он входит в `<rules>` после
   `[PEDAGOGICAL STYLE]`.
2. В шапке `TEZO (v14)` заменено на `production` (фактическая база — `gen-ru-v13`).
3. `${_detailIndent}` → `$_detailIndent` — требование анализатора, вывод
   промпта не меняется.

**Что изменено в v2 (по описанию владельца):**
- `[HARD CONSTRAINT]` для формул дан через примеры ХОРОШО/ПЛОХО:
  `$F = ma$`, `$E_k = \frac{mv^2}{2}$`, уравнение Нернста; ПЛОХО —
  `$F = 5\ \text{Н}$`, `$E^0 = +0{,}82\ \text{В}$`, химическая реакция
  с коэффициентами.
- Явно разрешены структурные цифры (`^2`, `_0`, `1/2`), запрещены единицы
  (В, А, Н, Дж, К, моль) и реакции со стрелками.
- Напоминание — короткие строки капсом, формульное правило последним.
- В formula mode стиль меняет только front/hint; back — одна чистая формула
  без слов, чисел и единиц (в т.ч. при ELI5).

**Офлайн.** Ровно **60 тестов** (4 новых: примеры ХОРОШО/ПЛОХО и структурные
цифры; ELI5 в formula mode не добавляет пояснения в back; напоминание
доставляется в `<rules>`; cloze + формулы не получает правило чистого back) —
зелёные. `fvm flutter analyze --no-pub` — **No issues found**.

**Live S6** (`pv3_s6`, `bio`, N=10, пожелание «Только формулы», off-peak):
accepted **10/10**, rejected 0, gate-отказов 0, produced 10,
answer-in-front 0, calls 4, **¥0.078085**, wall 78 с, first card 27.6 с,
hit 95 %. `back` — чистые формулы со структурными индексами:
`$CO_2$`, `$H_2$`, `$O_2$`, `$H_2O$`, `$H^+$`, `$C_6H_{12}O_6$`; единиц
и справочных значений нет. В `<rules>` реального запроса есть и примеры,
и капс-напоминание (`build/pv3_s6_rules.txt`).

**Остаточное наблюдение.** Четыре формульных факта повторяются разными
вопросами (`CO2`, `H2O`, `O2`, `C6H12O6` — по два раза):
`duplicates_removed=0`, отдельного вызова стадии `critic` в `calls.jsonl`
нет, поэтому дедупликация на этом прогоне не сработала. Это не блокер
критерия владельца (accepted > 0, лучше 10), но остаточный риск качества S6;
в этой задаче другие стадии не трогались.

**Решение.** **Оставить в production.**

## Бюджет live-проверок

| Проверка | ¥ |
|---|---|
| S1 `pv2_s1` (10 карточек, 3 вызова) | 0.031724 |
| S6 `pv2_s6` (0/10, напоминание не доставлено) | 0.110351 |
| S6 `pv2_s6b` (0/10, напоминание доставлено) | 0.075323 |
| S6 `pv3_s6` (**10/10**, builder v2) | 0.078085 |
| Микропробы: router A/B, critic cloze, image anatomy | ≈0.004 |
| **Итого за обе фазы** | **≈0.299** |

Бюджеты владельца: ¥0.5 на первую фазу и ~¥0.15 на вторую — не превышены
(ledger второй фазы — ¥0.078085).

## Артефакты

- `orchestration/genopt/runs/pv2_s1/bio/` — S1: `summary.json`, `cards.json`,
  `calls.jsonl`, `raw/000_router.json`, `audit.log`.
- `orchestration/genopt/runs/pv2_s6/bio/`, `.../pv2_s6b/bio/` — S6-прогоны,
  сырые ответы и `summary.json` с `content_type_gate_audit_records`.
- `build/pv2_s6b_raw_report.txt`, `build/s6_raw_report.txt` — разбор `cards`
  из сырых ответов (числа в `back`).
- `orchestration/genopt/runs/pv3_s6/bio/` — успешный S6: `summary.json`,
  `cards.json`, `calls.jsonl`, `raw/001_generation.json`.
- `build/pv3_s6_rules.txt` — реальный `<rules>` с примерами и напоминанием.
- `orchestration/prompts/prompt_rule_precedence_builder.claude_v2.dart` —
  версия владельца байт-в-байт (SHA-256 `DBDB9E14…`);
  `...claude_v2.installed.dart` — production-копия с интеграционными
  правками; дубли — в `build/`.
- `build/prompt_rule_precedence_builder.claude.dart` — отклонённая первая
  версия.
- Тесты промптов: `test/unit/api/generation/{intent_router, critic,
  image_stage}_prompt_test.dart`.

## Регрессия

- Офлайн-набор билдера: **60 тестов** (`coverage_and_prompt_test`,
  `generation_orchestrator_test`, `uice_preflight_test`,
  `uice_end_to_end_test`) — зелёные.
- Первая фаза после отката: 162 целевых теста — зелёные; полный набор —
  **5638 passed, 10 skipped, 0 failed** (`.dsh-prompt-upgrade-full-test2.log`).
- `fvm flutter analyze --no-pub` — **No issues found**.
- Полный набор после builder v2: **5642 passed, 10 skipped, 0 failed**
  (exit 0, 8:02); лог — `.dsh-prompt-upgrade-builder-v2-full.log`.
