# S2-R456 · План R4 (лишние вызовы) · R5 (дешёвый критик) · R6 (добор/запас)

**Роль:** Auditor (read-only) · **id:** S2-R456 · **Дата:** 2026-12-10 · **Статус:** `done`
**Ветка:** `main` @ `fbbae9c0`. Код, тесты, `pubspec`, `tool/` не изменялись: только чтение + запись этого
файла. `flutter analyze/test` не запускались (запрет брифа).

**Все ¥ — ОЦЕНКА (offline), тариф DeepSeek `deepseek-flash` off-peak: вход miss 1,00 ¥/1M, вход hit 0,02 ¥/1M,
выход 4,00 ¥/1M; пик = ×2.** `¥ = in·1e-6 + out·4e-6`. Источники цифр — фактические строки
`orchestration/orch3/bench/*.jsonl` (прогоны A3.1), `COST_BASELINE.md`, `results/A3.1.md`, live-профиль
`orchestration/genopt/runs/baseline_now/fixture5/raw/*_generation.json` (S0-подобный профиль, N=30).
Live-кэш подтверждён: `runs/smoke2/bio/summary.json` → `cache_hit_pct = 69,83 %`.

---

## 0. Якоря (все Δ ниже считаются от них)

| Прогон | calls (cards+critic) | in / out, ток. | ¥ off-peak | cards ¥ | critic ¥ (доля) |
|---|---:|---|---:|---:|---:|
| **S1/50** `S1-…-a31base-…T120656Z` | 5 (3+2) | 117 018 / 20 688 | **0,199770** | 0,148576 | **0,051194 (25,6 %)** |
| **S0/50** `S0-…-a31s0base-…T120848Z` | 70 (38+32) | 549 934 / 13 533 | **0,604066** | 0,502463 | **0,101603 (16,8 %)** |
| **S2/50** `S2-…-a31s2base-…T120834Z` | 125 (83+42) | 1 107 186 / 23 081 | **1,199510** | 1,072537 | **0,126973 (10,6 %)** |

**Структура волн (по порядку `call_type` в jsonl, установлено фактически):**

| Прогон | W1 | W2 | W3 | W4 |
|---|---|---|---|---|
| S1/50 | 3 cards + 2 critic | — | — | — |
| S0/50 | 30 cards + 26 critic | 7 + 6 | 1 + 0 | — |
| S2/50 | 40 cards + 21 critic | 26 + 14 | 12 + 7 | **5 + 0** |

**Цена одного добавочного вызова:** S1-класс ¥0,0294 (25 656 in + 924 out), S0-класс ¥0,0132 (12 104 in),
S2-класс ¥0,0132 (11 955 in). Критик: системный промпт `critic-v2` = 1 736 ток. в каждом вызове; в S1 текст
юнита даёт **13 004 ток./вызов** (`in = 13 004 + 281·N`), в S0/S2 — 1 900–4 600 in/вызов. Выход критика —
**≈56 ток./карточку** (60/115/170 на 1/2/3 карточки).

**Live-профиль S0 (N=50):** см. §0.1 — пришёл во время работы и частично опроверг оценки (кэш, доля
классификатора, самовыключение критика, 1,28·N запроса на 50 карточек).

---

## 0.1 · LIVE-ФАКТ: базовая линия `baseline_now/fixture5` (пришла во время работы)

`orchestration/genopt/runs/baseline_now/fixture5/summary.json` (N=50, `images_enabled: true`, off-peak,
`tariff=off_peak`, старт 13:03:43Z, 217,9 с). **Это заменило оценки, а не подтвердило их** — и по-разному для
каждого рычага:

| Стадия | calls | in (hit/miss) | out (из них reasoning) | ¥ CNY | доля |
|---|---:|---|---:|---:|---:|
| generation | 39 | 383 951 (374 906 / 9 045) | 62 759 (51 066) | **0,26758** | 87,8 % |
| image_classifier | 2 | 6 692 (1 792 / 4 900) | 6 875 (1 668) | **0,03244** | **10,6 %** |
| critic | 2 | 3 638 (3 328 / 310) | 1 105 (993) | 0,00480 | 1,6 % |
| **Итого** | **43** | 394 281 | 70 739 | **0,304812** | 100 % |

Факты, которые меняют план:
1. **Кэш работает и почти всё закрывает:** `cache_hit_pct = 96,38 %` (вход). Цена вызова в live — это почти
   целиком **выход/рассуждение**: 62 759 out → ¥0,2510 из ¥0,2676 у generation. Один добавочный
   generation-вызов ≈ **¥0,0069**, а не ¥0,0132 (bench).
2. **Классификатор картинок — 10,6 % ¥, и дорог он ВЫХОДОМ:** 2 вызова: `in 4 634 / out 5 790` (40 карточек) и
   `in 2 058 / out 1 085` (10 карточек); `out` = 5 790 за 40 карточек ⇒ **~145 ток./карточку** (item + reasoning).
   Вход дешёвый: 6 692 всего, из них 1 792 hit. Батч-склейка экономит **¥0,0019**, компактный выход — **¥0,005**.
3. **Критик в live почти выключен сам:** `critic_unreliable: true`, `critic_rejected: 0`, 2 вызова, ¥0,0048
   (1,6 %). Circuit breaker сработал (2-й проход тоже > 40 % не-ok) — семантический фильтр на этом профиле
   ничего не отфильтровал. Bench-доля 16,8 % (S0) — свойство скриптового «доброго» транспорта.
4. **Запрошено 64 карточки на 50 = 1,28·N**, `rounds = 3`, **4 вызова с `finish_reason=length`** (из них 2 —
   с пустым `content`, 3 — повторены с `max_tokens: 32768`), у одного юнита **6 вызовов** (`6e2ef62f…`, план 3,
   произведено 6, принято 3). Бюджет 1.35·N = 67 (целые) — **не режет**; потолок 3 волн совпал с фактом.

Отсюда правило: **bench-Δ входных рычагов в live уменьшаются в 2–4 раза** (bench платит вход без кэша и
короткий выход без reasoning), а Δ *доли* стадий меняется: критик дешевле, классификатор дороже. Зато live
обнаружил класс расходов, которого bench не воспроизводит вовсе, — **обрывы по лимиту вывода из-за reasoning**
(R4.b-0, −10,1 %). Обе цифры ниже приведены раздельно там, где расхождение существенно.

---

## 1. R4 · лишние вызовы

### R4.a · Классификатор картинок: один компактный батч на прогон

**Где вызывается.** `GenerationPPathRunner._runImageStage` (`generation_p_path.dart:1844-1870`) →
`ImageStage.run` (`lib/domain/generation/images/image_stage.dart:57`):
1. `hasImages` → `alreadyHasImage`, не классифицируется (`:88-98`);
2. `card.imageStrategy != null` → стратегии не переспрашиваются (`:99-110`);
3. остальное режется батчами `policy.classifyBatchSize = 40` (`:114-121`, `image_stage_models.dart:311-321`)
   и идёт параллельно `classifyConcurrency = 2` (`:167-174`);
4. решения → `imageStrategy` карточки (`:183-185`) и черновик v2.

**Сколько раз.** `ceil(N_без_картинки / 40)` на прогон (50 карточек → **2 вызова**; в историческом live P9 —
3 вызова / 26 655 in, `ORCH3_FINAL_REPORT.md:33`). На карточку и на часть квоты классификатор **не**
вызывается — но «один батч на прогон» сейчас не гарантирован: 40 — это порция, а не «всё».

**Правки (A1 — без изменения поведения, A6 не нужен):**
1. `image_stage_models.dart:308-334` — в `ImageStagePolicy` добавить
   `this.classifySingleBatch = true` (bool) и `this.classifyMaxCardsPerRequest = 60` (int, защита вывода).
2. `image_stage.dart:114` — размер батча:
   ```dart
   final int batchSize = policy.classifySingleBatch
       ? math.min(policy.classifyMaxCardsPerRequest, math.max(1, toClassify.length))
       : math.max(1, policy.classifyBatchSize);
   ```
   `classifyConcurrency` при `classifySingleBatch` фактически 1 (батч один) — поведение воркеров не менять.
   Так 50 карточек = **1 вызов**, 61 = 2 по 60, 120 = 2.
3. `image_stage.dart:124-165` — при `classifySingleBatch` и падении единственного батча **не** помечать все
   карточки `classifierUnavailable`: одна повторная попытка двумя половинами (25+25) перед пометкой (иначе
   одиночный батч повышает цену отказа с 1/3 до 100 % карточек).
4. `lib/api/prompts/image_stage_prompt.dart:94-112` — компактный вход: `_limit(card.front, 400)`,
   `_limit(card.back, 600)` (новые `kImageClassifyFrontLimit/BackLimit`), атрибут `tags=""` не писать при
   пустых тегах. **Текст системного промпта в этом шаге не меняется** → байтовый тест
   `docs/prompts/image-stage-v1.txt` остаётся зелёным (смену промпта делает только п. 6, со своей версией).
5. **`imageStrategy` сохраняется**: решение по-прежнему проходит через `decisions[index]` →
   `updated[index].copyWith(imageStrategy: ...)` (`:183-185`) и `:308`; при `none` — `noImageNeeded`.
6. **Компактный выход (A1b, −¥0,0050):** поле `reason` (русское предложение на карточку) **никем не
   читается** — `ImageStrategyDecision.reason` заполняется (`http_image_strategy_classifier.dart:241-245`) и
   не используется ни в `image_stage.dart`, ни в отчёте (`ImageStageEntry.reason` — это `ImageStageReason`,
   другой тип). Убрать `reason` из `imageStageResponseSchema` (`image_stage_prompt.dart:50-91`, из `required`
   и `properties`) и из текста промпта (правило 7 и пример в «ОТВЕТ»); версия промпта → **`image-stage-v2`**,
   дословная копия `docs/prompts/image-stage-v2.txt` (v1-файл и `imageStagePromptVersion` v1 сохранить),
   `_decisionOf` — `reason` больше не требуется. Экономия — ≈20–25 ток./карточку выхода, решений не меняет.

**Правки (A2 — детерминированная классификация, только после A6).** Новый чистый файл
`lib/domain/generation/images/image_strategy_heuristic.dart`:
```dart
ImageStrategy? deterministicImageStrategy({
  required String front, required String back,
  required String? cardType, required List<String> tags,
}) {
  if (cardType == 'cloze') return ImageStrategy.none;                 // пропуск — само упражнение
  if (detectCardTrivia(front: front, back: back).isTrivia) {          // ADR-061
    return ImageStrategy.none;                                        // служебный вопрос
  }
  if (front.trim().length + back.trim().length < 40) {                // нечего искать
    return ImageStrategy.none;
  }
  return null;                                                        // решает модель
}
```
Включается флагом `ImageStagePolicy.deterministicPrefilter = false` (default **false**); в `image_stage.dart`
шаг 1: если функция вернула не `null` — `ImageStrategyDecision.none(...)` без запроса, entry `noImageNeeded`.
`concrete/abstract` детерминированно **не** выставляются: `query` на английском 3–7 слов детерминированно
не построить без деградации (это и есть работа модели).

**Δ (live S0/50, `baseline_now/fixture5`, images on — факт, не оценка):**

| Вариант | Δcalls | in | out | ¥ | Δ¥ off-peak |
|---|---:|---:|---:|---:|---:|
| Сейчас (2 батча: 40 + 10) | — | 6 692 | 6 875 (reasoning 1 668) | **0,03244** | — |
| **A1a: склейка в 1 батч** | **−1** | 5 796 | 6 394 | 0,03049 | **−0,0019** |
| **A1b: компактный выход** (убрать `reason` из схемы и промпта) | 0 | — | 5 144 | 0,02549 | **−0,0050** |
| **A2 (A6): детерм. `none` ~40 % карточек** | 0 | −~1 500 | −2 083 | 0,01605 | **−0,0098** |
| **A1+A2 итого** | −1 | | | | **0,03244 → ~0,0160 (−51 %)** |

Главное следствие LIVE-факта: **рычаг R4.a — выход, а не вход.** Вход классификатора почти целиком в кэше
(1 792 hit из 6 692), а item+reasoning — 145 ток./карточку. Поэтому «один батч» сам по себе даёт только
−¥0,0019, а компактный ответ (`reason` — русское предложение на карточку, `fallback_query` не нужен при
`none`) — −¥0,0050 без потери решений. Bench-оценка «−¥0,0215» **опровергнута** живым прогоном: она считала
вход по miss-тарифу (26 655 in из исторического профиля без кэша).

Оговорка: цифры A2 — гипотеза о доле `none` (40 %); после включения измерить по
`quality/*/cards.json → image_strategy`. Для bench S1/S0/S2 классификатора нет вовсе
(`bench.dart:327` — `imageStage: null`), поэтому в bench-таблицах R4.a отсутствует.

### R4.b · Обрыв ответа: повтор берёт только недостающее

**Факты.** `card_generation_service.dart:248-274`: при `truncated` сначала `salvageCards` — спасённые полные
карточки проходят схему; `truncated` **бросается только если спасать нечего** (`:265-268`).
`cards_part_generator.dart:110-157`: повтор делается **тем же `limit`** (весь запрос части), новых карточек
в повторе нет (payloads сбрасываются на каждой итерации, `:119`).
`unit_cards_generator.dart:206-233`: `remaining -= produced < part ? produced : part` — **следующая часть
просит ровно дефицит**; при `shortfall_reason != null` цикл останавливается (`:233`), остаток закрывает P4.

**Вывод.** Требование «повтор запрашивает только недостающее, а не весь юнит» **выполнено** по конструкции:
(а) salvage исключает повтор; (б) при повторе спасённых карточек нет (иначе исключения не было бы), поэтому
`limit` == дефицит; (в) юнит никогда не перезапрашивается целиком — только `remaining`. Ослаблять нечего,
нужен **тест-замок** (п. «Тесты», T5). Реальный дефект рядом другой:

**R4.b-0 · Причина обрывов: лимит вывода ниже потребности в reasoning (LIVE, главный пункт).**
В `baseline_now/fixture5` **4 из 39** generation-вызовов закончились `finish_reason=length`, и **3 из них**
повторились с `max_tokens: 32768`:

| i | max_tokens | finish | out (reasoning) | content | ¥ CNY |
|---:|---:|---|---:|---:|---:|
| 7 | 4 148 | length | 4 148 (3 568) | 1 883 | 0,01705 |
| 12 | 2 748 | length | 2 748 (2 748) | **0** | 0,01170 |
| **16** | **32 768** | stop | 807 (545) | 828 | 0,00369 |
| 30 | 3 448 | length | 3 448 (3 427) | 87 | 0,01412 |
| **32** | **32 768** | stop | 4 664 (4 302) | 1 382 | 0,01898 |
| 39 | 3 448 | length | 3 448 (3 448) | **0** | 0,01443 |
| **40** | **32 768** | stop | 1 931 (1 486) | 1 548 | 0,00811 |

Итого 7 вызовов = **¥0,08808 = 28,9 % прогона**. Причина не «два лишних вызова на обрыв», а **лимит вывода
ниже потребности модели в рассуждении**: `maxOutputTokensFor(limit) = limit·700 + 2 048`
(`cards_part_generator.dart:160-167`) даёт 2 748 на карточку, а reasoning одного ответа — 545…4 302 ток.
Правка, которая лечит причину (и это **самый крупный** пункт R4 в live):
```dart
// cards_part_generator.dart:22 — 2048 недостаточно: reasoning занимает больше.
const int kRoundOutputReserveTokens = 4096;   // было 2048
```
(если у аккаунта есть `maxOutputTokens`, `maxOutputTokensFor` и так клампит — потолок не пробивается).
**Δ:** **−2…3 вызова из 39, −¥0,021…0,0308 (−7…−10 % прогона)**. Нижняя граница — i=12/i=39 (при cap 2 748 /
3 448 модель отдала 0 контента; сколько ей нужно — неизвестно, reasoning недетерминирован), верхняя — i=32
(потребил 4 302 reasoning при cap 3 448; 4 096 + 700 = 4 796 его покрывает). Ретроспективно: `max_tokens`
только *разрешает* вывод, цена платится по факту — рост резерва бесплатен, когда модель не рассуждает.
**Пересечение с R6.2:** пустые ответы (content = 0) — это и есть обрезанные вызовы; правки R4.b-0 и R6.2
бьют в один и тот же симптом, **считать выгоду один раз**. R4.b-0 лечит причину (модели хватило места),
R6.2 — страховка на случай, когда ответ пуст по другой причине.

**Дефект (R4.b-1).** `cards_part_generator.dart:150-155`: повтор ставит `maxOutputTokens = kRoundRetryOutputTokens
= 32768` **в обход** `maxOutputTokensFor(...)` (кламп по `account.maxOutputTokens`, `:160-167`). У аккаунта с
лимитом 8 192 запрос `max_tokens: 32768` → `badRequest` → лестница ADR-021 (`card_generation_service.dart:347-375`)
тратит **ещё 2 вызова** и падает — это наблюдаемые «+2 вызова обрыв JSON». Правка:
```dart
final int retryLimit = math.min(
  kRoundRetryOutputTokens,
  account.maxOutputTokens ?? kRoundRetryOutputTokens,
);
if (retryLimit <= maxOutputTokens) rethrow;   // запаса нет — повтор гарантированно бесполезен
maxOutputTokens = retryLimit;
```
**Δ:** −2 вызова на каждый эпизод обрыва (S1-класс −¥0,0588, S0/S2-класс −¥0,0264); на «счастливом» профиле 0.

**Дефект (R4.b-2, наблюдаемость).** Успешный повтор (2 вызова, первый `truncated`) не виден в отчёте:
`UnitReply.truncatedChunks += result.truncated ? 1 : 0` (`unit_cards_generator.dart:221`) — при успешном
повторе `result.truncated == false`. Правка: `CardsPartResult.retryCalls` (новое поле) и
`truncatedChunks += (result.truncated || result.retryCalls > 0) ? 1 : 0`. Промт, схема, приёмка не меняются.

### R4.c · IntentResolver при пустых/пробельных пожеланиях

**Факт: уже сделано, менять нечего.** Точка — `generation_p_path.dart:1593-1604`:
```dart
final String wishes = request.wishes?.trim() ?? '';
if (wishes.isEmpty) {            // «   » тоже сюда: trim
  _audit('router', 'IntentResolver не вызывался: пожелания пустые; …');
  return _SelectedMaterial(units: allUnits, documents: request.documents);
}
```
Плюс три независимых предохранителя: `_runWithoutTextMaterial` не поднимает роутер вообще (`:865-870`,
строка «роутер не нужен»); `HttpIntentResolver.resolve` при `units.isEmpty` отвечает `all` без запроса
(`http_intent_resolver.dart:100-106`); `intentResolverFor == null` → сразу regex-fallback (`:1606-1614`).
Других точек вызова `IntentResolver.resolve` в `lib/` нет (grep по `resolve(wishes:` — только здесь).
**Δcalls = 0.** Работа — только тест-замок (T7), чтобы регрессия «роутер на пустых пожеланиях» падала.

---

## 2. R5 · дешёвый критик

**Точка вызова.** `CriticStage` — batch-стадия конвейера (`generation_p_path.dart:559-577`,
`round_loop.dart:1037-1152`), получает **только карточки, прошедшие per-card стадии** — порядок уже верный
(`pipeline.dart:199-221`: `batchStages` вызываются после `evaluate()` по каждой карточке). Ничего не
переупорядочиваем; ставим тест-замок (T9).

### R5.0 · LIVE-факт: критик на реальной модели выключается сам

`baseline_now/fixture5`: `critic_unreliable: true`, `critic_rejected: 0`, 2 вызова критика (¥0,00480, 1,6 %),
`completion 1 105` из них `reasoning 993`. Два вызова = первый проход + перепроверка одной порции
(`critic_stage.dart:429-498`); breaker (`:479-488`) сработал, значит доля `≠ ok` превысила 40 % **и** в
перепроверке — решения не применены, карточки приняты, `GenerationReport.criticUnreliable = true` ушёл в
отчёт. То есть **в live-профиле S0 критик уже не фильтрует** и стоит почти ноль; bench-доля 16,8 % (S0) —
свойство скриптового «доброго» транспорта (`cost_bench/scripted_transport.dart:415-438` отвечает `ok` на всё).

Следствия для плана (обязательны, иначе R5 оптимизирует неработающую стадию):
1. Прежде чем сокращать критика, надо понять, что именно он отвергает на live: 2 вызова + breaker — это либо
   «карточки действительно плохие» (тогда breaker **прячет** полезный сигнал — R5 не про экономию, а про
   калибровку порога `nonOkShareThreshold = 0,4`), либо «модель-критик калибрует строже промпта». Материал для
   разбора уже есть: `orchestration/genopt/runs/baseline_now/fixture5/raw/033_critic.json`.
2. Экономить на критике в этом профиле **нечего** (¥0,0048): выгода compact-выхода — ¥0,002, риск-режима —
   ¥0,0048. R5 остаётся ценным на профилях, где критик реально работает (bench S1/S0/S2), и как страховка
   от обрыва/перепроверок. **Приоритет R5 после R4 — третий, а не второй** (в live-профиле R4 даёт ×10 больше).
3. Отключать критика (в т.ч. risk-режимом) в таком профиле нечего: он уже не работает; сначала — порог и
   формат, потом экономия.

### R5.1 · Компактный ответ: только отклонённые

**Правки:**
1. `lib/api/prompts/critic_prompt.dart` — версия `critic-v2` → **`critic-v3`** (`:18`), дословная копия
   `docs/prompts/critic-v3.txt` (v2-файл сохранить), тест байтов обновить. Правки текста только в блоках
   «ОТВЕТ» и п.11: «Возвращай item **только** для карточек с `verdict != "ok"`. Если все карточки годны —
   `{"items":[]}`. Для каждой отклонённой — ровно один item; лишних id нет.» Схема `:107-159`: `items`
   остаётся, но контракт «ровно один item на карточку» снимается → это меняет `required`/`minItems` только
   в тестах, набор полей item **не** сужаем (оценки 1..5 — вход правила verdict, режет их модель сама).
2. `lib/api/generation/http_card_critic.dart:_parse` (`:188-240`): контракт меняется с «ровно один item на
   карточку» на «подмножество». Проверки остаются: каждый полученный id обязан быть во входе, дубль id —
   ошибка, число вне 1..5 — ошибка, пустой список `items` — валиден. Достраивать `ok` **здесь не нужно** —
   адаптер отдаёт ровно полученные items, а «отсутствует = ok» применяет `CriticStage` (п. 3), у которого
   есть `inputs` и порядок.
3. `lib/domain/generation/acceptance/critic_stage.dart:429-498`: `nonOk` считать как `firstById.length`
   (получено отклонённых), `suspicious = firstById.length / inputs.length > threshold`; перепроверка —
   только полученные non-ok; отсутствующие = принятые. Circuit breaker (доля > 40 % на втором проходе) — без
   изменений. `repairEnabled: false` в проде (fix → drop) — без изменений.

**Δ (bench, критик работает полностью):** S1 −2 647 out (−¥0,0106), S2 −2 865 out (−¥0,0115),
S0 −2 765 out (−¥0,0111); **Δcalls = 0**. **Δ (live S0):** критик уже выключен breaker-ом → 1 105 out →
≈−500 out = **−¥0,0020**, вызова не меняются. Дополнительно снимается риск обрыва вывода критика
(`http_card_critic.dart:131-136` → `truncated`): ответ из 50 карточек больше не нужно укладывать в лимит.

### R5.2 · Батч: 40 → 50 (и почему 20 — регресс)

Измерено (S1, `in = 13 004 + 281·N`): 40+10 = **40 050 in** (факт, ¥0,0512) ↔ 50 = 27 054 in
(**−12 996 in = −¥0,0130**). **Батч 20** для S1 = 3 вызова = 53 062 in (**+13 004 in = +¥0,0130**). Для S0/S2
батч не значит ничего: в юните 1–3 карточки, вызов и так один. Поэтому:
- `CriticSettings.maxCardsPerBatch` default **40 → 50** (`critic_stage.dart:216`), т.е. путь `plannedCards ≤ 50`
  = 1 вызов; для > 50 — порции по 50.
- «Батч 20» из брифа реализуется **только в risk-режиме** (R5.4): там батч — это отобранные подозрительные
  карточки (обычно 0–5), т.е. 20 остаётся верхней границей, а не нормой. Так требование брифа исполняется без
  регресса ¥0,013 на прогон.
- **Live S0:** батч не влияет вовсе — в юните 1–3 карточки (`unit_coverage` в `baseline_now/fixture5`), критик
  вызывается по юниту; Δ = 0.

### R5.3 · Кэшируемый префикс — проверить и не ломать

Порядок блоков уже кэш-дружелюбный: `<unit>` → `<coverage>` → `<mode>` → `<cards>`
(`critic_prompt.dart:162-198`), системный промпт — константа. Префикс `system + <unit>…</unit>` побайтово
одинаков между порциями одного юнита (текст берётся из одного `_unitText`, `round_loop.dart:1070-1078`).
**Эффект при работающем кэше** (hit 0,02 вместо miss 1,00): системный промпт 1 736 ток./вызов × 2/42/32 вызова
= **−¥0,0034 / −0,0715 / −0,0544**, плюс текст юнита S1 (−¥0,0250). Часть этого уже реализуется провайдером
(live smoke2: hit 69,83 %), поэтому это **не новая экономия**, а требование не сломать порядок и измерять:
- не вставлять изменяемый текст перед `</unit>`; `<mode>` оставить после `<coverage>`;
- в live-стенде показывать `stages.critic.cache_hit` (поле уже пишется `RecordingTransport`).
Тест-замок: T10.

### R5.4 · Risk-режим (только после A6; default — `always`)

`CriticSettings.mode ∈ {always, risk}` (новое поле), default `always` — **production не теряет семантический
фильтр** до вердикта A6. В `risk` критик получает только «серую зону» детерминированных стадий; новый чистый
файл `lib/domain/generation/acceptance/critic_risk.dart`:
```dart
// Переиспользуем готовое: answerInFrontOverlap (answer_in_front.dart:33),
// NearDuplicateIndex (near_duplicate.dart:66) + kNearDuplicateHammingThreshold=3.
// В NearDuplicateIndex добавить АДДИТИВНЫЙ метод (поведение не меняется):
//   int? nearestDistance(String front) => …min(hammingDistance64(simHash64(front), h));
/// Гипотеза для A6: «на грани дубля» — на 2 бита выше порога, дальше — уже разные.
const int kCriticNearDupGrayZone = kNearDuplicateHammingThreshold + 2; // 5

bool needsCritic(AcceptanceCard card, {required NearDuplicateIndex accepted}) {
  final double overlap = answerInFrontOverlap(front: card.front, back: card.back);
  if (overlap >= 0.35 && overlap < kAnswerInFrontOverlapThreshold) return true; // граница порога 0,6
  final int? distance = accepted.nearestDistance(card.front);
  if (distance != null && distance <= kCriticNearDupGrayZone) return true;
  final Object? excerpt = card.payload['source_excerpt'];
  if (excerpt is String && excerpt.trim().length < 80) return true; // цитата почти отсутствует
  return false;
}
```
`risk`-фильтр ставится первым шагом `CriticStage.evaluateBatch` (до нарезки на порции). Индекс принятых
`front`-ов уже существует и живёт на прогон: `NearDuplicateCardStage.index` (`near_duplicate_stage.dart:37`),
стадия стоит в `batchStages` **перед** критиком (`generation_p_path.dart:575`) и помнит каждый дошедший
вопрос — её и передать в `CriticStage` (новый необязательный параметр конструктора).
Реализация — внутри `CriticStage.evaluateBatch` (`:327-345`): при `mode == risk` отфильтровать вход до батча,
не попавшим вернуть `CardVerdict.accepted()`; порции — по `maxCardsPerBatch` (20 в risk достаточно: обычно
0–5 подозрительных). `_processReply` и `pipeline.dart` не меняются.

**Δ при включении (верхняя граница = «критик выключен», A3.1):** S1 −2 вызова/−¥0,0512, S0 −32/−¥0,1016,
S2 −42/−¥0,1270. Ожидаемая нижняя граница — 0,07…0,25 от этого (карточки серой зоны всё же ходят в критик).
**Блокер:** без A6 (3×Judge, live) выключать нельзя — критик единственный семантический drop-фильтр при
`repairEnabled: false`.

---

## 3. R6 · добор и запас

**Формулы сейчас** (`round_loop.dart`):
- `maxRoundsFor(N) = clamp(ceil(N/15) + 2, 4, 12)` (`:347-351`);
- `topUpPerRoundCapFor(N) = max(20, ceil(0.8·N))` (`:426-428`) → 40 при N=50;
- `requestNextFor(remaining, rate, N, cap) = max(remaining, min(ceil(remaining / clamp(rate, .3, 1)), cap))`
  (`:435-453`);
- первая волна просит ровно `remaining` (`:543-545`); добор распределяется по остаткам
  `distributeByWeights(requestTotal, remainingByUnit)` (`:797-806`);
- `redistribute` — **структурный нуль** (`A3.1`), `top_up = 20` **дороже** на 3,7 % (`A3.1`).

### R6.1 · Добор только по дефициту + общий бюджет 1.35·N + ≤3 волн

1. `RoundLimits` (`:247-278`) получает `this.requestBudgetShare = 1.35` и метод
   ```dart
   /// Общий бюджет запрошенных карточек на прогон: `max(N, ceil(share·N))`.
   int requestBudgetFor(int plannedCards) =>
       math.max(plannedCards, (plannedCards * requestBudgetShare).ceil());
   ```
   (`maxRounds` по умолчанию остаётся `null` — формула). В `_execute` (`:543-554`) перед волной:
   ```dart
   final int budgetLeft = roundLimits.requestBudgetFor(quotas.plannedCards) - state.requestedTotal;
   if (budgetLeft <= 0) { stop = RoundStopReason.requestBudget; break; }
   requestTotal = math.min(requestTotal, budgetLeft);
   ```
2. `RoundStopReason.requestBudget` (новое значение, `round_result.dart:8-25`);
   `generation_p_path.dart:2018-2028` → `ReplenishStopReason.maxPasses`; `_shortfallOf` (`:2046`) →
   `ShortfallKind.roundsExhausted` (новых ARB не нужно).
3. **Прод:** `app_providers.dart:542-569` передаёт `roundLimits: const RoundLimits(maxRounds: 3)` — жёсткий
   потолок волн (сейчас формула даёт 5 при N=50, 12 — потолок). Формулу `maxRoundsFor` не трогаем: она
   остаётся для вызовов без инъекции, `const RoundLimits()` побайтово = прежнее поведение стенда.

**Δ:** S2 (bench) — снять W4 (**−5 вызовов, −¥0,066**), принято 44 → 42…43 (A3.1: `max_rounds=2` даёт 36/50,
значит W3+W4 = 20 вызовов за +8 карточек; W4 — 5 вызовов). S0 (bench) — запрошено за прогон ≈58…60 карточек
(50 в W1 + 7 в W2 + 1 в W3) ≤ 67,5, бюджет **не** режет; при `maxRounds=3` Δ≈0. S1 — одна волна, Δ=0.
**Live S0 (факт `baseline_now/fixture5`):** запрошено 64 на 50 = **1,28·N** ≤ 67 (1.35·N) — бюджет **не режет**,
волн уже 3 — потолок не срабатывает, **Δ¥ = 0**. То есть R6.1 — это **потолок на плохой профиль**, а не
экономия на хорошем; в live он покупает только предсказуемость (S2-bench: −¥0,066).

### R6.2 · Пустой ответ без `shortfall_reason` — не повторять бесконечно

`round_loop.dart:1363-1393` (`_updateStreaks`): серия `fewFacts` растёт только при `fewFacts == true`;
ответ `cards: []` **без** `shortfall_reason` не считается исчерпанием — юнит перезапрашивается каждую волну
до `maxRounds`. **Live-подтверждение (`baseline_now/fixture5`):** 39 generation-вызовов на 30 юнитов, **4
пустых ответа**, один юнит (`6e2ef62f3e10c5ec`, план 3) получил **6 вызовов** и отдал 6 карточек, из которых
принято 3. Это и есть «лишние вызовы»: ≈3 из 39 (7,7 %), цена ≈ **¥0,021** в live (по ¥0,0069/вызов).

Правка: в `_RunState` — `final Map<String, int> emptyStreak`; в `_updateStreaks`:
```dart
if (cards == 0 && !fewFacts) {
  final int s = (state.emptyStreak[unitId] ?? 0) + 1;
  state.emptyStreak[unitId] = s;
  if (s >= roundLimits.maxEmptyRepliesPerUnit) exhausted.add(unitId);  // 2 по умолчанию
} else if (cards > 0) {
  state.emptyStreak[unitId] = 0;
}
```
`RoundLimits.maxEmptyRepliesPerUnit = 2` (новое поле). Политика согласована с существующей
«одна пустая волна допускается, вторая — стоп» (`:586-600`), но **по юниту**, а не по прогону: остальные
юниты продолжают работу.
**Δ (live S0):** −2…−3 вызова из 39 (**−¥0,014…0,021**, live-цена вызова ¥0,0069); в bench не упражняется
(скриптовый транспорт не отдаёт пустых ответов), проверяется unit-тестом T12 и live-профилем.

### R6.3 · Запас s = 0…0,25 в первой волне (детерминированный, default **0**)

**Формула** (`round_loop.dart:789-795`, `_initialAllocation`):
```
reserve_i = floor(s · quota_i)                       при quota_i >= 4
            и ceil((quota_i + reserve_i)/25) == ceil(quota_i/25)   // не добавляет часть/вызов
            0 иначе
s = clamp(rejectShare_prevWave, 0, 0.25)              // 0 в первой волне прогона
request_i = quota_i + reserve_i
```
Ключевое: запас **не должен** пересекать границу части `kRoundMaxCardsPerRequest = 25`
(`cards_part_generator.dart:37`) — иначе он покупает не страховку, а лишний вызов. Проверка на якорях:
S1 (quota 50) → `ceil(55/25)=3 > 2` → reserve = 0; S2/S0 (quota 1) → `< 4` → 0. То есть **на S0/S1/S2 запас
по построению выключен** — это и есть причина default 0: измеренной выгоды в трёх профилях нет.
Где он платит: юнит с quota 40 и reject-rate 10 % → reserve 4, частей столько же, ожидаемо −1 волна
(¥0,013…0,029) против цены запаса при удаче `r × 358 out × 4e-6` ≈ ¥0,0057 за 4 карточки.
Правило включения: `s > 0` только если `P(дефицит)·(цена волны) > r·358·4e-6`; до замера — 0.

### R6.4 · Детерминированный отбор лучших (только при s > 0)

Когда юнит вернул больше, чем осталось в журнале (`cards.length > remaining`), сейчас берутся первые
(порядок ответа модели). При `s > 0` добавить новый чистый файл
`lib/domain/generation/acceptance/card_keep_score.dart`:
```dart
// cardFrontHash уже есть: coverage/coverage_state.dart:26 — новых хелперов не нужно.
double cardKeepScore(AcceptanceCard card, {required Set<String> acceptedFrontHashes}) {
  final double overlap = answerInFrontOverlap(front: card.front, back: card.back);
  final String excerpt = (card.payload['source_excerpt'] as String? ?? '').trim();
  var score = 0.0;
  if (overlap < 0.30) score += 2; else if (overlap < 0.45) score += 1; // ответ не в вопросе
  if (excerpt.length >= 40 && excerpt.length <= 400) score += 1.5;     // проверяемая цитата (A8.4)
  if (!excerpt.contains(card.front.trim())) score += 0.5;              // цитата ≠ вопрос
  if (card.front.trim().length >= 40 && card.front.trim().length <= 240) score += 1;
  if (card.back.trim().length <= 200) score += 1;
  if (!acceptedFrontHashes.contains(cardFrontHash(card.front))) score += 1; // не дубль принятого
  return score;
}
```
Порядок: `score` desc, затем исходный индекс asc (стабильно, детерминированно). Точка — `_processReply`
(`round_loop.dart:1084-1140`) перед циклом принятия, **только** при `reserveShare > 0`; при `s == 0`
порядок прежний (первый-лучший). Иначе меняется состав колоды на сошедшемся профиле — это A6-риск без выгоды.

### R6.5 · Метрика цели «вторая волна ≤ 20 % юнитов»

Сейчас в отчёте этого нет. Добавить в `GenerationRoundResult` (`round_result.dart:74-233`)
`topUpUnits` / `unitsRequested` и заполнять из `state.topUpAttempts` (`round_loop.dart:1006-1010`):
`topUpUnits = topUpAttempts.values.where((v) => v > 0).length`. Вывести в `GenerationReport` рядом с
`passes`/`requests` (`generation_p_path.dart:1887-1958`) и в bench-summary строках `run_result`. Без этой
метрики «≤ 20 % юнитов» нечем проверить, и R6 останется набором догадок.

---

## 4. Сводка ожидаемых Δ (off-peak, на прогон)

**Bench (скриптовый транспорт, кэш = 0, без reasoning):**

| № | Правка | Δcalls S1/S0/S2 | Δ¥ S1 / S0 / S2 | A6? |
|---|---|---|---|---|
| R4.a-1 | 1 батч классификатора + компактный вход/выход | −1 (прод; в bench стадии нет) | см. live-таблицу ниже *(1)* | нет |
| R4.a-2 | детерм. `none`-префильтр | 0 | −0,0098 (live) | **да** |
| R4.b-0 | резерв вывода 2 048 → 4 096 (reasoning) | −2…3 (live S0) | −0,021…0,0308 (live) | нет |
| R4.b-1 | кламп лимита повтора при обрыве | −2 в эпизоде (только аккаунты с лимитом) | −0,0588 / −0,0264 / −0,0264 | нет |
| R4.c | роутер на пустых пожеланиях | 0 (уже) | 0 | — |
| R5.1 | компактный ответ критика | 0 | −0,0106 / −0,0111 / −0,0115 (live: −0,0020) | нет |
| R5.2 | батч 50 | −1 / 0 / 0 | −0,0130 / 0 / 0 (live: 0) | нет |
| R5.3 | кэш-префикс | 0 | 0 новых (не ломать) | — |
| R5.4 | risk-режим критика | −2 / −32 / −42 | −0,0512 / −0,1016 / −0,1270 (верхняя граница; live: −0,0048) | **да** |
| R6.1 | бюджет 1.35·N + ≤3 волн | 0 / 0 / **−5** | 0 / 0 / **−0,066** (live: 0, 1,28·N) | нет *(2)* |
| R6.2 | пустой ответ → исчерпание юнита | −2…−3 (live S0) | −0,014…0,021 (live) | нет |
| R6.3 | запас s>0 | 0 (default 0) | +0,0057 за 4 карточки, −1 волна при удаче | **да** |
| R6.4 | keep-score | 0 | 0 (live: меняет состав при produced > quota) | **да** |

**LIVE S0/50 (`baseline_now/fixture5`, ¥0,304812 на прогон, факт):**

| № | Правка | Δcalls | Δ¥ | доля прогона |
|---|---|---:|---:|---:|
| R4.b-0 | резерв вывода под reasoning | **−2…3** | **−0,021…0,0308** | −7…−10 % |
| R4.a-1 | 1 батч + компактный вход/выход | **−1** | −0,0069 | −2,3 % |
| R4.a-2 (A6) | детерм. `none`-префильтр | 0 | −0,0098 | −3,2 % |
| R5.1 | компактный ответ критика | 0 | −0,0020 | −0,7 % |
| R6.2 | пустой ответ → исчерпание | −1 (остаток после R4.b-0) | −0,0069 | −2,3 % |
| R6.1 | бюджет/волны | 0 | 0 | 0 |
| **Σ без A6** | | **−4…5 из 43** | **−0,0368…0,0466** | **−12,1…15,3 % → ¥0,258…0,268** |
| **Σ с A6** | | −4…5 | −0,0466…0,0564 | −15,3…18,5 % → ¥0,248…0,258 |

*(1)* bench-версия «−¥0,0215» **опровергнута** живым прогоном (вход в кэше): live-Δ −0,0069 (A1) и −0,0098
(A2). Все bench-цифры R4.a относятся к историческому профилю без кэша.
*(2)* бюджет режет **недостачу**, а не качество: принятых может стать меньше (S2 44 → 42…43). В live S0
запрошено 1,28·N ≤ 1,35·N — бюджет не срабатывает; это потолок на плохой профиль.

**Вне рамок R4/R5/R6, но больше всех вместе взятых:** reasoning = **51 066 из 70 739** токенов выхода
generation (76 %), это **¥0,204 из ¥0,3048** (67 % прогона). Ни один из рычагов R4–R6 не трогает эту строку;
кандидаты — `reasoning_effort`/`thinking` в адаптере (recording transport уже пишет эти поля), либо
не-reasoning модель, либо сжатие задания. Решение — за Architect/владельцем, здесь только цифра.

**Bench-итог «безопасного пакета» (R4.b-1, R5.1, R5.2, R6.1):** S1 5→4 вызова, ¥0,199770 → **0,1762**;
S0 70→70, ¥0,604066 → **0,5929**; S2 125→120, ¥1,199510 → **1,1220**.
**Bench с A6 (risk-режим + префильтр):** S1 → **0,125**, S0 → **0,491**, S2 → **0,995**
(off-peak; пик ×2).

---

## 5. Список тестов (что именно доказывает каждый)

| # | Файл | Тест | Доказывает |
|---|---|---|---|
| T1 | `test/unit/domain/generation/images/image_stage_classifier_concurrency_test.dart` | «50 карточек → 1 вызов классификатора; 61 → 2 по 60; сбой единственного батча → 1 повтор половинами» | R4.a-1 и защита от 100 % `classifierUnavailable` |
| T2 | `test/unit/api/generation/http_image_strategy_classifier_test.dart` | «50 решений по ключам 0..49», «front/back обрезаны до 400/600» | сквозная разметка решений + компактный вход |
| T3 | `test/unit/api/generation/image_stage_prompt_test.dart` | «длинный front обрезан до 400», «пустые tags → нет атрибута»; **байтовый тест docs не меняется** | входной формат, промпт не тронут |
| T4 | `test/unit/domain/generation/images/image_strategy_heuristic_test.dart` (новый) | trivia→`none`, cloze→`none`, короткая карточка→`none`, обычная→`null`; `imageStrategy` записан как `none` | R4.a-2 (включая «как сохраняется imageStrategy») |
| T5 | `test/unit/api/generation/cards_part_retry_clamp_test.dart` (новый) | аккаунт 8 192 → повтор с 8 192 (не 32 768) и **один** вызов; запаса нет → 0 повторов; salvage ≥1 → 0 повторов; «повтор просит ровно `limit − salvaged`» | R4.b (кламп + «только недостающее» как замок) |
| T6 | `test/unit/api/generation/cards_batch_part_clamp_test.dart` (расширить; W1.4 не сделан) | тот же кламп на уровне части/партии | R4.b-1 регрессия |
| T7 | `test/integration/generation_p_path_intent_test.dart` | `wishes = '   '` → 0 `intent`-вызовов, все юниты в плане; `wishes = null` → 0 | R4.c |
| T8 | `test/unit/domain/generation/acceptance/critic_stage_test.dart` | 50 карточек → 1 вызов (батч 50); «items: [] → все приняты»; «отсутствующий id = ok»; non-ok доля считается по полученным; risk-фильтр пропускает только серую зону | R5.1/R5.2/R5.4 |
| T9 | `test/unit/domain/generation/acceptance/round_loop_critic_test.dart` | критик вызывается **после** отказов детерминированных стадий (счётчики `rejectedByReason` заполнены до) | R5 «только после детерминированных» |
| T10 | `test/unit/api/generation/critic_prompt_test.dart` | байты `docs/prompts/critic-v3.txt`; `<unit>`-блок двух порций одного юнита идентичен до байта, `<mode>` — после `</coverage>` | R5.3 |
| T11 | `test/unit/api/generation/http_card_critic_test.dart` | `{"items":[]}` → 0 items без ошибки; неизвестный id → `invalidResponse`; дубль id → ошибка | R5.1 парсер |
| T12 | `test/unit/domain/generation/acceptance/round_loop_test.dart` | `maxRounds: 3` → не более 3 волн; бюджет `1.35·N` → стоп `requestBudget`; `requestTotal ≤ budget`; 2 пустых ответа юнита → `exhausted`, другие юниты продолжают; `reserveForQuota` не пересекает границу 25 | R6.1/R6.2/R6.3 |
| T13 | `test/unit/domain/generation/acceptance/round_loop_exact_quantity_test.dart` | `Σ accepted == N` сохраняется; запас/keep-score не принимает сверх квоты | GH-02 не ослаблен |
| T14 | `test/unit/domain/generation/acceptance/card_keep_score_test.dart` (новый) | порядок детерминирован и стабилен (tie-break по индексу), дубль принятого — ниже | R6.4 |
| T15 | `test/orch3/cost_bench_smoke_test.dart` + `bench/summary.csv` | новые эталонные S1/S0/S2 после смены дефолтов; `_expectLibUnchanged` требует **re-seal** `baseline/hashes_start.csv` (наследованный блокер: 7 файлов W1.3 уже изменены) | стенд-инвариант |
| T16 | `test/live/generation_bench_live_test.dart` | `TEZO_BENCH_CRITIC_MODE=always|risk`, `TEZO_BENCH_RESERVE`, `TEZO_BENCH_CLASSIFY=single|chunks`; в summary — `stages.critic.cache_hit`, `topUpUnits` | live-проверка Δ и кэша |
| T17 | `test/unit/api/generation/cards_part_output_reserve_test.dart` (новый) | `maxOutputTokensFor(1) = 700 + kRoundOutputReserveTokens(=4 096)`; резерв не пробивает `account.maxOutputTokens`; трёхкарточная часть → 2 100 + 4 096 | R4.b-0 (причина обрывов) |
| T18 | `test/orch3/cost_bench_smoke_test.dart` → новый прогон после R4.b-0 | `max_tokens` в jsonl для части из 1–3 карточек ≥ 4 796, обрывов `finish_reason=length` меньше; `calls` не растёт | R4.b-0 на стенде (регресс-замок) |

**Порядок внедрения (порядок изменён по LIVE-факту: сначала то, что даёт −10 %, потом остальное):**
1. **R4.b-0** (резерв вывода 2 048 → 4 096) + T17/T18 — крупнейший измеренный эффект (−2…3 вызова, −7…10 %);
2. R4.b-1 + R4.a-1 (кламп повтора, 1 батч и компактный вход/выход классификатора) + T1–T6;
3. R4.c-замок (T7) и R5.3-замок (T10) — без изменений `lib/`, только тесты;
4. **R5.0-разбор breaker-а** (почему live > 40 % не-ok) → затем R5.1 + R5.2 (compact `critic-v3`, батч 50) + T8/T11;
5. R6.1 + R6.2 + R6.5 (бюджет/волны/метрика) + T12/T13;
6. **после A6:** R6.3/R6.4 (запас + keep-score), R4.a-2 (префильтр), R5.4 (risk-режим) + T4/T14.

---

## 6. Риски

| # | Риск | Уровень | Что делать |
|---|---|---|---|
| R0 | **Главный риск плана:** bench и live расходятся по структуре цены (bench — вход без кэша, live — выход/reasoning, hit 96,4 %). Приоритеты, посчитанные по bench, смещены: R4.b-0 (¥0,031) важнее R5 (¥0,002) в 15 раз | H | любая правка принимается только по live-прогону `TEZO_BENCH_*`; bench — только как регресс-замок формы вызовов |
| R1 | «Один батч» классификатора повышает цену отказа: сбой → 100 % карточек без стратегии (сейчас 1/3) | M | повтор половинами (R4.a-1 п.3) + тест T1; сбой не блокирует импорт (уже так) |
| R2 | Детерминированный префильтр `none` убирает картинки у части карточек | M (A6) | default off; включать только после A6 по доле `with_images`; метрика `ImageStageReport.none/withImage` |
| R3 | Compact-выход критика: модель может «промолчать» о плохой карточке | M | 2-й проход только по полученным; circuit breaker сохранён; A/B accepted/`critic_rejected` на live; откат — `critic-v2` в одну строку |
| R3b | **Критик уже самовыключен в live** (`critic_unreliable: true`): оптимизация «дешёвого критика» ничего не даёт, а breaker прячет сигнал «карточки плохие» | H (качество) | до R5.1 разобрать `raw/033_critic.json`: либо `nonOkShareThreshold` 0,4 неверен, либо карточки действительно плохие (тогда это вход в R1). Не отключать breaker, не поднимать порог вслепую |
| R4 | Батч 50 при `max_tokens` 8 192 и рассуждении → пустой `content`/обрыв (уже случалось: `app_providers.dart:533-536`) | M | `maxOutputTokens` критика 8 192 хватает на 50 не-ok вердиктов (≈1 750 out); fail-open сохраняется; тест T8 «обрыв → все приняты» |
| R4b | **`image-stage-v2` (компактный выход) меняет промпт** ⇒ инвалидация кэша классификатора (1 171 ток.) + новая копия в `docs/prompts/` | L | одна строка версии; байтовый тест обновляется вместе с копией; откат — вернуть `image-stage-v1` |
| R5 | Бюджет 1.35·N обрезает добор и превращает скрытые повторы в видимую недостачу | **M (было H)** — в live S0 запрошено 1,28·N, бюджет не срабатывает | R6.2 в том же шаге; недостачу показывать как `ShortfallKind.roundsExhausted` (не прятать); замер после R4.b-0 (меньше обрывов → меньше запросов) |
| R6 | Потолок 3 волн: S2 44 → 42…43 принятых | M | решение осознанное (¥0,066 vs 1–2 карточки); подтвердить A6/A7; в отчёте — недостача, не экономия; в live S0 волн уже 3 |
| R7 | Запас s>0 меняет состав колоды (отбор «лучших» вместо первых) | H (A6) | default 0; правило «не пересекать часть 25»; при s=0 порядок не меняется (тест T14) |
| R8 | Risk-режим критика = потеря единственного семантического фильтра | H (A6) | default `always`; включение — только по A6 (3×Judge) + live-базовой линии; откат флагом |
| R9 | `_expectLibUnchanged` в bench-smoke падает на любом изменении `lib/` (манифест запечатан до W1.3) | M (процесс) | re-seal `orchestration/orch3/baseline/hashes_start.csv` отдельным шагом и записать в журнал; это не ослабление проверки |
| R10 | Все bench-¥ — ОЦЕНКА offline; кэш-хит и `reasoning_tokens` в bench не воспроизводятся | M | bench — форма вызовов; деньги — только live (`cache_hit_pct` 96,4 % в S0-профиле); пик = ×2 к каждой ¥ |
| R11 | R4.b-0 (резерв 4 096) увеличивает `max_tokens` запроса; при `account.maxOutputTokens` 8 192 и 25 карточках (`25·700 + 4 096 = 21 596`) клампится — часть карточек снова упрётся | M | кламп уже есть (`:164-166`); для 8 192-аккаунтов делить часть меньше 25 (`kRoundMaxCardsPerRequest` через `budgetCardsPerRequestCap`) — отдельный срез, не мешать с R4.b-0 |

---

## 7. Что нельзя доказать без live/A6 (честно)

1. Долю карточек, которые детерминированный префильтр отправит в `none` (оценка «~40 %» — гипотеза, не замер);
   после A6 — измерить по `quality/*/cards.json` (`image_strategy`).
2. Выгоду risk-режима: верхняя граница = «критик выключен» (A3.1), реальная доля «серой зоны» неизвестна.
3. Выгоду запаса s: в трёх профилях он по построению 0; нужен профиль «много юнитов с quota ≥ 4».
4. Что потолок 3 волн не ухудшит качество S2: принятых станет меньше — это видно в отчёте, но «лучше/хуже»
   решает только A6/A7.
5. Кэш-эффект критика: в bench `cache_hit = 0`; фактический hit виден только в
   `orchestration/genopt/runs/*/summary.json → stages.critic.cache_hit` (в live S0: 3 328 из 3 638 — 91,5 %).
6. **Управляемость reasoning:** 51 066 reasoning-токенов = ¥0,204 (67 % прогона) — это больше, чем R4+R5+R6
   вместе; можно ли их ограничить (`reasoning_effort`/`thinking`/не-reasoning модель), из дерева не видно:
   адаптер поля не отправляет (в `calls.jsonl` `reasoning_effort`/`thinking` пусты), проверяется только live.
7. Что `reason` в ответе классификатора действительно стоит ~20–25 ток./карточку на *другой* модели: в live
   S0 он приходится на 5 790 out/40 карточек вместе с reasoning — разделить их без A/B-прогона нельзя.
