# S2-R3 · План: компактный выход + отключение reasoning + калибровка `max_tokens`

Статус: **read-only исследование завершено**, код не менялся. Артефакт — план для исполнителя:
все точки правки даны `file:line`, все цифры — из двух **живых** прогонов, не из офлайн-стенда.

Дата: 2026-12-10 · HEAD `fbbae9c0` (main) · исполнителю разрешено менять `lib/`, `test/`, `docs/prompts/`,
`pubspec` НЕ нужен.

---

## 0. Методика: откуда цифры и насколько им верить

### 0.1 Источники

| Источник | Что это | Файлы |
|---|---|---|
| **L-A = live smoke2/bio** | живой DeepSeek, 5 карточек, 1 юнит, `images_enabled=false`, 3 вызова | `orchestration/genopt/runs/smoke2/bio/{summary.json,calls.jsonl,raw/001_generation.json,raw/002_generation.json}` |
| **L-B = live baseline_now/fixture5** | живой DeepSeek, **50 карточек, 30 юнитов**, `images_enabled=true`, **43 вызова** (39 generation + 2 critic + 2 image_classifier) | `orchestration/genopt/runs/baseline_now/fixture5/{summary.json,calls.jsonl,raw/}` |
| offline C4 | прежний разбор выхода по офлайн-стенду (358 ток./карт., скелет 72,8) | `orchestration/orch3/results/C4.md` |

`baseline_now/bio` (S1/S2 N=30) на момент анализа **ещё не было** (`summary.json` отсутствует, `raw/` пуст) —
план опирается на L-A/L-B. Формулы §1–§2 от профиля не зависят, поэтому пересчёт под S1/S2 — это
повтор §8.1 на новых файлах (5 минут, без переоткрытия кода).

### 0.2 Точность

* Токены выхода привязаны к **факту** `usage`: `visible = completion_tokens − completion_tokens_details.reasoning_tokens`
  (проверено на L-A call#1: `2507 − 1443 = 1064`, и те же `1064` ток. приходятся на `3588` симв. ответа).
* Разложение по ключам — двухклассовая модель токенизации, откалиброванная на L-A call#1
  **точно** (ASCII ÷ 4,0, не-ASCII ÷ 2,806): call#1 — ошибка 0 %, call#2 — **+2,2 %**. Все Δ ниже
  имеют погрешность ≤ ±3 %; выводы, где разница меньше, помечены «в пределах шума».
* Цены: **out ¥4/1M, in-miss ¥1/1M, in-hit ¥0,02/1M** (off-peak). Выведены точно (до 1e-8)
  из трёх строк `orch3/live_cost.jsonl` по `cache_hit`/`cache_miss`/`completion`; сходятся с
  `cost_cny` в `baseline_now/fixture5/summary.json` (¥0,30481152).

### 0.3 Два профиля стоимости (это главное расхождение с прежними оценками)

| Профиль | Вызовов | Карточек/вызов | out (visible) | out (reasoning) | in | ¥off-peak | ¥/карт. |
|---|---|---|---|---|---|---|---|
| **L-A** (1 юнит, 5 карт.) | 3 | 2,5 | 1 487 | 3 012 (**67 %** выхода) | 41 060 | **0,0313** | 0,00626 |
| **L-B** (30 юнитов, 50 карт.) | 43 | **1,46** | 11 693 | **51 066 (81,4 % выхода)** | 394 281 | **0,3048** | 0,00610 |

Оба профиля дают **одну и ту же ¥/карточку (0,0063 / 0,0061)** при разной структуре:
у L-A дороже вход (11 тыс. промпта на 2,5 карточки), у L-B — рассуждение (1309 reasoning-токенов **на вызов**,
а не на карточку). L-B — это S0-профиль (много юнитов с квотой 1–3), и именно он ближе к продакшену.

### 0.4 Стоимость по стадиям (L-B, `calls.jsonl` → по ценам §0.2)

| Стадия | Вызовы | ¥ | доля | из них reasoning |
|---|---|---|---|---|
| generation | 39 | **0,2676** | 87,8 % | **0,2043 (76 %** стадии) |
| image_classifier | 2 | 0,0324 | 10,6 % | 0,0067 (21 %) |
| critic | 2 | 0,0048 | 1,6 % | 0,0040 (83 %) |
| **Итого** | 43 | **0,3048** | 100 % | **0,2150 = 70,5 % прогона** |

Доли прогона: **output 92,8 %**, input 7,2 %. Внутри output: **reasoning 70,5 %**, ответ 22,3 %.
Вывод, который определяет весь план: **рассуждение — не «накладные расходы на выход», а 70 % счёта**,
и оно оплачивается по цене ответа (¥4/1M).

---

## 1. Состав выхода: из чего 205–209 токенов карточки (L-A + L-B)

### 1.1 Факт по сырым ответам (L-A, 7 карточек, оба generation-ответа)

Модель возвращает **все 11 ключей**, как требует strict-схема. Разложение на карточку (значение + имя ключа):

| ключ | ток./карт. | симв./карт. | доля | ¥/карт. | всегда пусто? |
|---|---:|---:|---:|---:|---|
| `source_excerpt` | **55,8** | 171,0 | **27,0 %** | 0,000223 | нет (7/7 заполнено) |
| `image` (obj 4 ключа) | **33,9** | 135,6 | 16,4 % | 0,000136 | нет (7/7 заполнено) |
| `front` | **29,9** | 90,6 | 14,5 % | 0,000120 | нет |
| `back` | **27,1** | 83,1 | 13,1 % | 0,000108 | нет |
| `hint` | 19,2 | 59,0 | 9,3 % | 0,000077 | **нет — 7/7 заполнено** |
| `tags` | 11,9 | 37,9 | 5,7 % | 0,000047 | нет (ровно 2) |
| `source_file` | **8,5** | 34,0 | 4,1 % | 0,000034 | нет, но **дубль**: 7/7 = `photosynthesis.txt` |
| `question_image_ids` | 5,8 | 23,0 | 2,8 % | 0,000023 | **да — 7/7 `[]`** |
| `answer_image_ids` | 5,3 | 21,0 | 2,5 % | 0,000021 | **да — 7/7 `[]`** |
| `card_type` | 4,8 | 19,0 | 2,3 % | 0,000019 | нет (`basic`) |
| `section_id` | **4,3** | 17,0 | 2,1 % | 0,000017 | **да — 7/7 `null`** |
| корень (`source_exhausted`/`shortfall_reason`) | 2,1 | 14,6 | 1,0 % | 0,000008 | `false`/`null` |
| **итого** | **206,2** | 703,1 | 100 % | **0,000825** |
| *не входит: фигурные скобки и запятые карточки* | *3,0* | *—* | *1,5 %* | *0,000012* |

Длины значений (L-A, факт): `front` 52–126 симв. (µ 80,6), `back` 39–116 (µ 74,1),
`hint` 42–62 (µ 50,0), `source_excerpt` 68–227 (µ **152,0**), `tags` 2 шт. всегда,
`section_id` = `null` 7/7, `question_image_ids`+`answer_image_ids` = `[]` 7/7,
`source_file` = 18 симв. всегда (имя файла юнита).

### 1.2 Скелет JSON

**Имена ключей + кавычки + двоеточия + запятые = 72,3 ток./карт. (35,0 % выхода, ¥0,000289/карт.).**
Совпадение с прежней офлайн-оценкой C4 (72,8) при другом методе — цифра устойчива.

Внутри скелета спрятано то, что можно убрать без потери смысла:
`section_id` + `question_image_ids` + `answer_image_ids` + `source_file` = **23,8 ток./карт. (11,5 %)**
и это ровно то, что либо всегда пусто, либо дублирует данные приложения.

### 1.3 Поправка к C4/COST_PLAN (важно, иначе план посчитают по неверной базе)

| Прежнее утверждение (C4, офлайн) | Факт live (L-A + L-B) |
|---|---|
| «всегда пустые 5 полей, включая `hint`» | `hint` **заполнен 7/7** (µ 50 симв.). «Всегда пусто» = **3** поля (`section_id`, `question_image_ids`, `answer_image_ids`); `source_file` — не пусто, но **дубль юнита** (`generation_p_path.dart:777` проставляет имя файла сам) |
| `source_excerpt` 138,4 ток./карт. (38,7 %) | **55,8 ток./карт.**; live-цитата короче (µ 152 симв., 3 из 7 > 160) |
| `front` 143,2 ток./карт. | **29,9** — у офлайн-стенда `front` подменялся цитатой материала (`scripted_transport.dart:363-384`) |
| 358 ток./карт. на cards-вызов | **209,2** (L-A), **205** (L-B) — офлайн-стенд завышал выход карточки в 1,7× |
| `image` не анализировался | **33,9 ток./карт. (16,4 %)** и в текущем пути **не потребляется** — см. §2.4 |

### 1.4 `image`: 16,4 % выхода без потребителя (проверено)

* `GeneratedCard.imageQuery` читается **только** в `lib/domain/generation/images/image_stage.dart:103-105`,
  и только в ветке `preset != null` (`:99-106`).
* `GeneratedCard.imageStrategy` присваивается **только самой стадией изображений**
  (`image_stage.dart:184`, `:308`) и декодером JSON (`generated_card_json.dart:114`).
  В свежем прогоне карточка приходит из модели с `imageStrategy == null` ⇒ ветка `preset`
  **не исполняется никогда**, модель всегда уходит в классификатор `image-stage-v1`
  (`image_stage.dart:112-174`), который строит свой `query` из `front/back/tags`.
* Найденная картинка **всегда** вешается на вопрос (`image_stage.dart:309-311`), т.е.
  `image.side` тоже не потребляется.
* Итог: `image` = 33,9 ток./карт. (¥0,000136/карт., **¥0,0068/50**) платятся за 4 поля, из которых
  производственного потребителя нет ни у одного. Это **не** повод удалять молча (ADR-042/061, продуктовая
  семантика) — это кандидат §2.4 с отдельным качественным решением.

---

## 2. Экономия сжатия (Δ¥ на 50 карточек, L-A база, off-peak)

Формула: `Δ¥/50 = Δток./карт. × 4e-6 × 50`. База — 209,2 ток./карт. (L-A; L-B даёт 205 на карточку, разница в шуме).

| Вариант | Что | ток./карт. | Δ | Δ¥/50 | риск |
|---|---|---:|---:|---:|---|
| **V0** | как есть (11 ключей) | 209,2 | — | — | — |
| **V1** | короткие имена + выброшены `section_id`/`*_image_ids`/`source_file` (профиль без каталога картинок) | 162,3 | **−46,9 (−22,4 %)** | **−0,0094** | L |
| **V6** | универсальный: короткие имена, `qi`/`ai` остаются, `i={q,k,s}` (без `fallback_query`) | 166,3 | −42,9 (−20,5 %) | −0,0086 | L |
| **V6x** | V6 + `source_excerpt` ≤ 160 | 160,2 | **−49,0 (−23,4 %)** | **−0,0098** | L |
| **V6x80** | V6 + `source_excerpt` ≤ 80 | 141,3 | −67,9 (−32,4 %) | −0,0136 | M |
| **V7** | V6x80 без объекта `image` | 121,1 | −88,1 (−42,1 %) | −0,0176 | M–H (§2.4) |
| **V8** | V6 + `x≤80`, без `image`/`qi`/`ai` (минимальный профиль) | 117,1 | −92,1 (−44,0 %) | −0,0184 | M–H |

### 2.1 Рекомендация: **V6x** (короткие имена + 3 пустых поля + `source_file` + `x≤160`)

Почему именно так:

* **Короткие имена** (`f`,`b`,`ct`,`t`,`h`,`x`,`qi`,`ai`,`i`) дают 20,5 % — самый чистый кусок:
  меняются только имена, парсер мапит их обратно (§5.1), качество не затрагивается.
* **`source_file` выбрасывается без потери**: имя файла приложение уже знает — `generation_p_path.dart:777`
  (`sourceFile: document.fileName`). Потребителей у модельного значения нет: `grep sourceFile` в
  `lib/data/generation/` — 0 совпадений, в UI — только `copyWith` (`generation_preview_screen.dart:145`).
* **`section_id` выбрасывается по факту правила**: промпт v13 прямо требует «оставь null»
  (`system_prompt.dart:577-578`), модель 7/7 так и делает. Поле в схеме есть, а значения не будет никогда.
* **`x ≤ 160` — это НЕ экономия, а гигиена**: µ = 152, 3 из 7 превышают 160, выигрыш всего 6,1 ток./карт.
  Вводить надо ради предсказуемости, а не ради ¥. Снижение до ≤ 80 (как в COST_PLAN L5) даёт ещё
  18,9 ток./карт. (**−¥0,0038/50**, итого −32,4 % от visible), но бьёт по «Почему?» (цитата показывается
  пользователю) — **решение за A6/продуктом**, по умолчанию не включать.

### 2.2 Чего сжатие НЕ даёт (чтобы не строить ожиданий)

На профиле L-B видимый ответ — только **15,4 % прогона** (¥0,0468 из ¥0,3048). V6x (−23,4 % от visible)
даёт **−¥0,0109 = −3,6 % прогона**. Это в 4 раза меньше, чем ожидалось по COST_PLAN (−14,6 %, офлайн-база
с 5 «пустыми» полями и `front`, подменённым цитатой).

**Но после отключения reasoning (§3) доля visible в прогоне становится ≈ 57 %**, и тот же V6x даёт уже
**−¥0,0137 = −12,8 %** нового прогона. Порядок шагов важен: сжатие применяется **вторым**.

### 2.3 source_excerpt — обязателен, выбросить нельзя (проверено)

`lib/domain/generation/acceptance/provenance_stage.dart:51-57`: цитата, отсутствующая или пустая,
**отклоняет карточку** (`CardReasonCode.excerptNotInUnit`). Т.е. `x` остаётся **required** и непустым.
Промпт v13 задаёт 15–400 симв. (`system_prompt.dart:102`, `:238`), v14 должен переопределить на 15–160.

### 2.4 Объект `image`: отдельное продуктовое решение (не в этом шаге)

Удаление `image` из схемы = −33,9 ток./карт. (−16,4 %, −¥0,0068/50). Технически потребителей нет (§1.4),
но: (а) это противоречит ADR-042/061 (изображения — обязательная часть качества); (б) удаление поля
убирает и смысл правил 1–3 блока v10 (`system_prompt.dart:433-437`) — их тоже надо убирать, иначе модель
будет тратить рассуждение на невозможное действие. **Рекомендация: не в S2-R3.** Сначала A6 проверяет,
что классификатор `image-stage-v1` без модельного `query` даёт не хуже 8/50 карточек с картинкой
(в L-B `with_images=8`). Если да — отдельная задача «v15 без `image`» с Δ −¥0,0068/50.

---

## 3. Reasoning: отключение (главный рычаг, −70,5 %)

### 3.1 Официальная документация (проверено по DeepSeek, не по блогам)

* **Thinking Mode — https://api-docs.deepseek.com/guides/thinking_mode/** (тянул `.md`, 2026-12-10).
* Контроль режима в **OpenAI Chat Completions формате** (наш протокол `openaiCompletions`):

| Что | Поле запроса | Значения |
|---|---|---|
| Вкл/выкл | `{"thinking": {"type": "enabled" \| "disabled"}}` | выключение — `"disabled"` |
| Глубина | `{"reasoning_effort": "low" \| "high" \| "max"}` | по умолчанию **high** |

* Дословно из документации: **«Thinking mode is enabled by default, with the default effort being `high`»**;
  в Messages API-разделе: «**If neither is set, thinking is enabled by default for `deepseek-flash` and
  `deepseek-v4-pro`**». Т.е. текущее поведение (модель думает) — это **дефолт API**, а не наш выбор.
* Там же: «Thinking mode **does not support** `temperature`, `presence_penalty`, `frequency_penalty`…
  setting these parameters will not trigger an error but will also have no effect». Следствие:
  `temperature` в наших запросах (`openai_compatible_adapter.dart:78`) сейчас **мёртвый параметр** —
  его можно не передавать (роутер/критик просят `0` — они получают 0 пользы, но и не ломаются).
* `usage.completion_tokens_details.reasoning_tokens` (факт usage) подтверждает: 81,4 % выхода в L-B — рассуждение.
* Модель `deepseek-flash` — актуальная модель каталога (`lib/domain/generation/provider_preset.dart:132-140`),
  а не legacy-алиас; параметр `thinking` применим именно к ней.

### 3.2 Что отправляет адаптер сейчас: **ничего**

* `grep -n "thinking|reasoning_effort" lib/api/providers/` → **0 вхождений**.
* Тело запроса (`openai_compatible_adapter.dart:76-102`) = `model`, `temperature?`, `messages`, `max_tokens`,
  `response_format` — **только**. Подтверждено живыми `raw/*.json`
  (`request` содержит ровно `model`, `messages`, `max_tokens`; `response_format` вырезан стендом
  `test/live/generation_bench_live_test.dart:288-289`).
* `reasoning_content` ответа адаптер **не читает** (`_parseUsage`, `:167-185`), т.е. приложение даже не
  видит, что заплатило за рассуждение (в `TokenUsage` нет поля `reasoningTokens`).

### 3.3 Минимальная правка: куда именно прокинуть флаг

Решение: **enum на аккаунте + named-параметр интерфейса адаптера**. Правка — 6 файлов `lib/` + 1 тест-хелпер.

**Шаг 3.3.1 — домен.** Новый файл `lib/domain/generation/reasoning_mode.dart`:

```dart
enum ReasoningMode {
  providerDefault, // не передавать поле — поведение API по умолчанию (сегодня так)
  disabled;        // {"thinking": {"type": "disabled"}}
}
```
JSON-имя: `disabled` / отсутствие = `providerDefault`.

**Шаг 3.3.2 — `ProviderAccount`** (`lib/domain/generation/provider_account.dart`):
* поле `final ReasoningMode reasoning;` в конструктор (`:30-49`), значение по умолчанию
  `ReasoningMode.providerDefault` — **старые записи читаются без миграции**;
* `toJson` (`:259-279`): `'reasoning': reasoning == ReasoningMode.disabled ? 'disabled' : null`;
* `fromJson` (`:286-338`): `reasoning: json['reasoning'] == 'disabled' ? disabled : providerDefault`;
* `copyWith` (`:152-194`), `withConfiguredCapabilities` (`:200-226`), `withAutomaticCapabilities` (`:234-253`),
  `==`/`hashCode` (`:340-383`) — поле добавить во все (иначе `copyWith` потеряет флаг, как уже было с
  `visionConfigured`, `:180-183`).

**Шаг 3.3.3 — каталог.** `lib/domain/generation/provider_preset.dart`: `ProviderPresetModel` получает
`reasoningMode` (по умолчанию `providerDefault`); у `deepseek-flash` (`:133-140`) и `deepseek-v4-pro`
(`:141-147`) поставить `disabled` **только после A6-гейта** (§3.6), до него — `providerDefault`.

**Шаг 3.3.4 — интерфейс адаптера.** `lib/api/providers/generation_provider_adapter.dart:96-108`:
добавить `ReasoningMode reasoning = ReasoningMode.providerDefault,` в `buildRequest`.
Dart требует объявить параметр во **всех** реализациях (даже если игнорируют):
`openai_adapter.dart`, `gemini_adapter.dart`, `anthropic_adapter.dart` — принять и проигнорировать;
`openai_compatible_adapter.dart` — реализовать:

```dart
if (reasoning == ReasoningMode.disabled) {
  body['thinking'] = <String, Object?>{'type': 'disabled'};
}
```
(Ставить **до** `response_format`, порядок ключей тела не важен, но так проще диффить.)

**Шаг 3.3.5 — вызывающие.** Передать `account.reasoning` в `buildRequest` (точные строки вызова):
`lib/api/generation/card_generation_service.dart:393` (генерация — главный потребитель),
`lib/api/generation/http_card_critic.dart:114` (критик: 83 % его цены — reasoning),
`lib/api/generation/http_image_strategy_classifier.dart:108` (классификатор: ¥0,0067/прогон),
`lib/api/generation/http_intent_resolver.dart:142` (роутер; в L-B не вызывался),
`lib/api/generation/cards_batch_port.dart:112` (v3-путь, схема `gen-cards-v3` — там reasoning тоже
запрещать безопасно, но не обязательно в этом шаге).
Остальные два вызова (`api_key_verifier.dart:80`, `http_knowledge_map_caller.dart:134`) менять не нужно:
параметр имеет значение по умолчанию, поведение сохраняется.

**Шаг 3.3.6 — наблюдаемость (иначе не доказать эффект).**
`lib/domain/generation/generation_result.dart:9-40` — в `TokenUsage` добавить
`final int? reasoningTokens;` (nullable, в `==`/`hashCode`/`toString`).
`openai_compatible_adapter.dart:_parseUsage` (`:167-185`) читать
`usage['completion_tokens_details']['reasoning_tokens']` с fallback на `usage['reasoning_tokens']`.
То же — `openai_adapter.dart` (свой `_parseUsage`).

### 3.4 Как измерить отключение **до** правки кода (стенд уже умеет)

`test/live/generation_bench_live_test.dart:202-230` — `TEZO_BENCH_PATCH` (JSON `{стадия: {ключ: значение}}`,
`"*"` — все стадии, `null` — удалить ключ). Правки `lib/` не нужны:

```powershell
$env:TEZO_BENCH_PATCH = '{"generation":{"thinking":{"type":"disabled"}}}'   # только генерация
# или все стадии сразу:
$env:TEZO_BENCH_PATCH = '{"*":{"thinking":{"type":"disabled"}}}'
orchestration\orch3\tools\run_live.ps1 -Label s2r3_thinking_off -Scenarios fixture5 -N 50 -Tag r3
```
Проверка эффекта — по тем же файлам, что пишет стенд (`calls.jsonl`, поля `thinking`, `reasoning_tokens`,
`completion_tokens`, `finish_reason`) и `summary.json` (`cost_cny`, `completion_tokens`).

**Важно:** если API вернёт `400`, лестница совместимости (`card_generation_service.dart:347-376`) его
**не спасёт** — она умеет снимать только `response_format`/`max_tokens`, а `thinking` останется во всех
трёх попытках. Это и будет ответ «поле не поддержано» (негативный результат — рычаг закрывается).
Если эксперимент проходит, лестницу надо дополнить 4-й ступенью «без `thinking`» (§3.5).

### 3.5 Риски по reasoning

| Риск | Оценка | Мера |
|---|---|---|
| **Качество карточек падает** (меньше связей, больше «списанных» формулировок) | **основной**; A6 закрыт (B-1), живой оценки качества нет | Гейт: после реализации прогнать `fixture5` тем же стендом и сравнить `accepted`, `rejected_cards`, `critic_rejected`, A6-карточки в `orch3/quality/.../cards.json`. Порог отказа: `accepted` < 50 или `rejected` +50 % |
| Видимый ответ вырастает (модель без плана пишет больше) | низкий: экономия исчезает только если **total output** вырастет с 62 759 до >62 759 ток., т.е. visible должен вырасти в **5,4×** | Смотреть `completion_tokens` в том же прогоне |
| `thinking` не поддержан → 400 | средний (проверяется одним прогоном) | 4-я ступень лестницы: попытка без `thinking` (флаг `sendThinking`), больше 4 запросов не делать |
| `thinking` ломает strict-схему | низкий (документация не запрещает; поля независимы) | `finish_reason`/валидность JSON в том же прогоне: `rejected_cards` не растёт |
| Флаг попадёт в Gemini/Anthropic/OpenAI | средний, если не гейтить | `thinking` пишет **только** `OpenAiCompatibleAdapter`; остальные принимают параметр и игнорируют |
| Мёртвый переключатель в UI | — | UI-тумблер в этом шаге **не делать**: значение задаёт каталог пресета; ручная настройка — отдельная задача (правило «нет мёртвых кнопок») |

### 3.6 Ожидаемый эффект (L-B, off-peak)

* Убирается **¥0,2150/прогон** (70,5 %) — при неизменном visible. С поправкой на рост visible +25 %:
  ≈ **−¥0,203 (−67 %)**, прогон ¥0,3048 → **≈ ¥0,102** (¥0,0020/карт.). Без поправки (visible не растёт):
  → ¥0,090 (−70,5 %). Рабочий диапазон: **¥0,090…0,102**, т.е. −65…−70 %.
* Побочно исчезает класс обрывов: `max_tokens 2748` при reasoning 2748 (см. §4.1) — при выключенном
  reasoning запас становится 3–13× вместо 1,0×.
* Критерий приёмки: `reasoning_tokens = 0` во всех стадиях, `completion_tokens` ≤ 62 759
  (иначе рычаг не окупается), `accepted = 50`.

---

## 4. `max_tokens`: не «запас 1,66», а 10,3 % обрывов

### 4.1 Факт (L-B, 39 generation-вызовов)

| Что | Значение |
|---|---|
| Формула сейчас | `max_tokens = min(max(1,N)·700 + 2048, account.maxOutputTokens)` — `cards_part_generator.dart:160-167`, константы `:22` (2048), `:28` (700) |
| Запрошено / потрачено | **213 332 / 62 759** = ×3,40 — но 98 304 из запрошенного это три ретрая по 32 768; **без ретраев: 115 028 / 55 357 = ×2,08** (не 1,66) |
| Распределение `N` | N=1 ×17, N=2 ×15, N=3 ×4, ретрай ×3 (`max_tokens` 32 768) |
| `completion` на первый вызов | min 591, p50 1 421, p90 2 748, **max 4 148**, µ 1 538 |
| `reasoning` на первый вызов | min 328, p50 1 052, p90 2 748, **max 3 568**, µ 1 243 |
| **`finish_reason: length`** | **4 из 39 (10,3 %)** — все 4 упёрлись ровно в `max_tokens` |

Разбор обрывов:

| max_tokens | completion | reasoning | content | что вышло |
|---:|---:|---:|---:|---|
| 2 748 (N=1) | 2 748 | 2 748 | **0 симв.** | пустой `content` → `truncated` → ретрай |
| 3 448 (N=2) | 3 448 | 3 427 | 87 симв. | почти пусто → ретрай |
| 3 448 (N=2) | 3 448 | 3 448 | **0 симв.** | пустой → ретрай |
| 4 148 (N=3) | 4 148 | 3 568 | 1 883 симв. | `salvageCards` спас ~4 карточки |

**Цена обрывов: 13 792 ток. в 4 запросах (¥0,0552) + 7 402 ток. в 3 ретраях по 32 768 (¥0,0296)
= ¥0,0848 = 27,8 % прогона.** Причина: `700·N + 2048` покрывает **ответ**, но не покрывает
**рассуждение**, которое от `N` не зависит (µ 1 243 на вызов, хвост 3 568). Для N=1 «запас» = 2 748/2 748 = 1,0.

### 4.2 Предлагаемая формула

```
max_tokens = clamp(
    ceil(N × tpcAnswer × 1.2) + 512 + reasoningFloor,
    1024,
    account.maxOutputTokens ?? kRoundRetryOutputTokens )
```
где
* `tpcAnswer` — измеренный видимый ответ на карточку: **250** (209 ×1,2, L-A) → после сжатия V6x **192** (160×1,2);
* `512` — резерв вместо 2048 (корень JSON 15–59 симв. + запас на разброс длин карточек);
* `reasoningFloor` = **4 500** при `reasoning != disabled` (p99 наблюдаемого 3 568 на первой попытке,
  4 302 — на ретрае; 4 500 = 3 568 ×1,26), **0** при `disabled`;
* `clamp` — не ниже 1024 (защита от `N=1, tpc=192`) и не выше лимита аккаунта.

Значения по `N` (сравнение с текущими; `tpcAnswer` = 250 до сжатия и 192 после V6x):

| N | сейчас | thinking **выкл** (tpc 250) | thinking **выкл** (после V6x, tpc 192) | thinking **вкл** (tpc 250, floor 4 500) |
|---:|---:|---:|---:|---:|
| 1 | 2 748 | 812 → **1 024**¹ | 743 → **1 024**¹ | **5 312** |
| 2 | 3 448 | 1 112 | 973 → **1 024**¹ | 5 612 |
| 3 | 4 148 | 1 412 | 1 203 | 5 912 |
| 5 | 5 548 | 2 012 | 1 664 | 6 512 |
| 25 | 19 548 | **8 012** | **6 272** | 12 512 |

¹ нижняя граница `clamp` 1 024 для крошечных запросов (ниже неё резерв не имеет смысла).

Читается так: при **выключенном** reasoning формула даёт в 2,7–3,1 раза меньше (резервировать нечего);
при **включённом** — наоборот, на 1 800–2 600 больше на малых `N`, и именно эти токены убирают
наблюдаемые 10,3 % обрывов (`max_tokens` не тарифицируется — платим только за фактический вывод,
поэтому «более щедрый лимит» здесь **бесплатен**).

### 4.3 Где менять (точки, по порядку)

1. `lib/api/generation/cards_part_generator.dart:22` — `kRoundOutputReserveTokens` 2048 → **512**.
2. `lib/api/generation/cards_part_generator.dart:28` — `kRoundDefaultOutputTokensPerCard` 700 → **250**
   (это видимый ответ без reasoning; поле уже параметр класса `outputTokensPerCard`, `:84,103`).
3. `lib/api/generation/cards_part_generator.dart:26-28` (рядом) — новая константа
   `kRoundReasoningFloorTokens = 4500` с комментарием «p99 измеренного reasoning на вызов (L-B)».
4. `lib/api/generation/cards_part_generator.dart:160-167` — новая формула (см. §4.2), с `ceil`, `clamp`
   и `account.reasoning` (поле из §3.3.2; если шаг §3 не сделан — считать `reasoningFloor = 4500` всегда,
   это уже убирает 27,8 % прогона).
5. `lib/api/generation/cards_part_generator.dart:149-155` — ретрай: вместо `maxOutputTokens = kRoundRetryOutputTokens`
   (32768, в 16× больше плана для N=2) — **эскалация**: `min(max(cur * 2, 2048), account.maxOutputTokens ?? cur * 2)`,
   но не больше `kRoundRetryOutputTokens`. Иначе один ретрай стоит ¥0,13.
6. `lib/domain/generation/generation_planning_config.dart:17,28` — согласовать план с исполнителем:
   `tokensPerCard` 300 → **250**, `reasoningReserveTokens` 2048 → **4500**
   (применяется только при `limits.isReasoningModel.value == true`, `generation_chunk_planner.dart:204-207` —
   у `deepseek-flash` в каталоге `is_reasoning_model` не задан, поэтому резерв сейчас **0**, т.е. план
   недооценивает выход; после v14/`reasoning: disabled` это станет верно).
7. **Калибровка «×1.2» — не вводить новую сущность.** В проекте уже есть `TokenCalibration`
   (`lib/domain/generation/token_calibration.dart`, EMA c весом 0,3, порог 2 замера), но её
   **никто не записывает** в P-пути: `record()` вызывают только `drift_token_calibration_store.dart:67`,
   а читает лишь экран (`lib/ui/generation/generation_screen.dart:384-399`). Поэтому `tokensPerCard`
   навсегда 300. Минимальная правка: в `unit_cards_generator.dart` после успешной части вызывать
   `record(observedTokensPerCard: (visible+reasoning)/producedCards)` (порт уже есть, DI — через
   `Ref`/параметр раннера) **или** (дешевле) оставить константы §4.3.1–4 и записать в
   `docs/analysis/` таблицу замеров. Первый вариант правильнее, но тянет `app_providers` — решать исполнителю.

### 4.4 Как не сломать обрыв/спасение

* **Семантика не меняется:** `truncated` по-прежнему приходит из адаптера (`finish_reason: length`,
  `openai_compatible_adapter.dart:129`), `CardsJsonExtractor.salvageCards`
  (`cards_json_extractor.dart:87-125`) спасает закрытые карточки, `CardGenerationService:250-274` их
  принимает, пустой `content` → `GenerationException(truncated)` → ретрай.
  Правка §4.3 меняет **только число** `max_tokens` и правило эскалации.
* **Инвариант, который надо закрепить тестом:** `max_tokens ≥ 1024` и `≥ reasoningFloor` при включённом
  reasoning (иначе повторяется класс 4 обрывов).
* **Не опускать `tpcAnswer` ниже 200 до сжатия V6x:** живой максимум одного ответа — 4 148 ток. на 3 карточки
  (1 383/карт. вместе с reasoning); после V6x максимум видимого ≈ 160×1,4.
* **Ретрай не должен превышать лимит аккаунта** (сейчас превышает: `:154` пишет 32 768 мимо
  `account.maxOutputTokens`, хотя `:164-166` его уважает). Это же зафиксировано в C4-F6.

### 4.5 Тесты на `max_tokens` (новый файл)

`test/unit/api/generation/cards_part_generator_max_tokens_test.dart` (сейчас файла нет):

1. таблица `maxOutputTokensFor(N, tpc=250, reasoning=disabled)`: N=1→1 024 (clamp), 2→1 112, 5→2 012, 25→8 012;
2. `tpc=192` (после V6x): N=1→1 024, 3→1 203, 25→6 272;
3. `reasoning=providerDefault` → +4 500: N=1→5 312, N=25→12 512;
4. `account.maxOutputTokens = 8192` → результат не больше 8192 (и для N=25);
5. `account.maxOutputTokens = null` → не больше `kRoundRetryOutputTokens`;
6. обрыв: фейк-транспорт с `finish_reason: length` и пустым `content` → **ровно 1 повтор**, новый лимит
   ≤ 2× первого и ≤ лимита аккаунта (сейчас 32 768);
7. обрыв с непустым `content` → повтора нет, `truncated: true`, `salvagedCards > 0`.

---

## 5. Компактный формат v14: таблица ключей, схема, совместимость

### 5.1 Таблица «старый ключ → новый ключ → где парсится → обязательность»

| старый (v13) | новый (v14) | где парсится сейчас | обязательность в v14 |
|---|---|---|---|
| `front` | **`f`** | `card_content_validator.dart:167` → `:188` (`normalizeLatexDelimiters`) | required, непустой (`:196`) |
| `back` | **`b`** | `:168` → `:191` | required; `""` только для cloze |
| `card_type` | **`ct`** | `:169` → `:173-184` (`CardType.fromWire`, `occlusion` → basic) | required, enum 4 значений |
| `tags` | **`t`** | `:211-223` (нормализация, ≤3, обрезка `#`) | required, массив 0–3 |
| `hint` | **`h`** | `:239` → `:260` (`repairLatexControlCharacters`) | **required, null допустим** (strict-схема не умеет «нет ключа») |
| `source_excerpt` | **`x`** | `:226-237` (`_collapseSpaces`, сверка с материалом) + `provenance_stage.dart:51-57` | **required и непустой** — иначе P4 отклоняет |
| `source_file` | **— удаляется** | `:240` → `:265` | — (имя файла проставляет `generation_p_path.dart:777`) |
| `section_id` | **— удаляется** | `:252` → `:255-257` | — (промпт v13 требует null, `system_prompt.dart:577-578`) |
| `question_image_ids` | **`qi`** | `:242` → `_knownIds` (`:306-330`) | required, `[]` если каталога `<images>` нет |
| `answer_image_ids` | **`ai`** | `:243` → `_knownIds` | required, `[]` |
| `image` (объект) | **`i`** = `{q,k,s}` | `:245` → `_imageSelectionOf` (`:295-380`) | required, `null` допустим |
| `image.query` | `i.q` | `_imageSelectionOf` | required, если `i != null` |
| `image.fallback_query` | **— удаляется** | `_imageSelectionOf` → `imageFallbackQuery` | — (единственный потребитель — неисполняемая ветка `image_stage.dart:104`, §1.4) |
| `image.kind` | `i.k` | `imageKind` | required (`photo\|diagram\|illustration`) |
| `image.side` | `i.s` | `imageSide` | required (`question\|answer\|none`); потребителя нет, но поле дешёвое и семантически нужное ADR-042 |
| корень `source_exhausted` | **не трогаем** | `card_generation_service.dart:293-295` | required (`false`) — 2,1 ток./карт., экономия в шуме |
| корень `shortfall_reason` | **не трогаем** | `card_response_schema.dart:99` → `ShortfallReason.fromWire` | required, null допустим |

Итог: **9 ключей карточки** (`f,b,ct,t,h,x,qi,ai,i`) вместо 11; ток./карт. 160,2 (−23,4 %).

### 5.2 Что нужно поменять в схеме и промпте

1. **Новая каноническая схема рядом со старой** — `lib/api/generation/card_json_schema.dart`:
   `canonicalCardsResponseSchemaV14()` (новая функция, как `cardsResponseSchemaV3()` `:200-225`).
   Старую `canonicalCardsResponseSchema` (`:44-117`) **не трогать** — её используют тесты, v3-путь и A8.4.
   Все 9 свойств в `required`, `additionalProperties: false`, `i` — `["object","null"]` с 3 обязательными
   полями (strict этого требует).
2. **Проекции** — `lib/api/generation/provider_schema.dart:47-52`: `openAiStrictCardSchema(canonicalSchema:)`
   уже принимает схему параметром, новых функций не нужно; для Gemini/Anthropic v14 проецируется тем же
   `projectCardSchema`.
3. **Переключатель формата на сервисе** — `lib/api/generation/card_generation_service.dart:46-63`:
   добавить параметр `Map<String, Object?>? cardWireSchema` (или enum `CardWireFormat.v13|v14`)
   и передать в `_postAndParse` → `adapter.buildRequest(responseSchema: ...)` (`:393-403`, теперь `null`).
   Это **единственная** точка, где wire-формат выбирается; v3-путь (`cards_batch_port.dart:121`)
   продолжает передавать свою замороженную схему.
4. **Промпт `gen-ru-v14`** — `lib/api/prompts/system_prompt.dart`:
   новый блок `compactCardsGenRuV14` (по образцу v9/v10: «Схема карточки из предыдущих правил заменяется
   этой…»), константа `systemPromptGenRuV14 = '$systemPromptGenRuV13\n$compactCardsGenRuV14'`,
   `systemPromptVersion = 'gen-ru-v14'` (`:26`), `systemPrompt` (`:589`) → v14.
   Блок обязан: (а) перечислить 9 ключей и их смысл; (б) отменить правило 13 (`section_id`) и требование
   одиннадцати ключей из v9/v10 (`:374`, `:431`, `:462`); (в) отменить `fallback_query` (`:392`, `:454`);
   (г) задать `source_excerpt` **15–160** симв. (перекрывает 15–400 из `:102`, `:238`);
   (д) содержать **один** компактный пример карточки (не три, как `:459` — экономия промпта и меньше шума;
   примеры v9/v10 остаются в префиксе, их переопределяет этот блок).
   Дословная копия — **новый файл `docs/prompts/gen-ru-v14.txt`** (тест сверяет байты).
5. **Префикс не ломать:** v14 = v13 + блок, поэтому `prompt_test.dart:446`
   (`startsWith(systemPromptGenRuV12)`) продолжает работать, а кэш-префикс 96,4 % (L-B) сохраняется.

### 5.3 Обратная совместимость (обязательные условия)

1. **Терпимая локальная схема принимает оба формата.** `localCardItemSchema()` (`card_json_schema.dart:136-180`)
   должна содержать **объединение** старого и нового наборов ключей (`front`+`f`, `back`+`b`, …) и
   `required: []` вместо `['front','back','card_type']` (`:177`) — иначе новая форма не пройдёт по
   обязательным старым ключам. Обязательность не теряется: её проверяет `_tryValidateCard`
   (`card_content_validator.dart:167-172`) — карточка без `f/front`, `b/back`, `ct/card_type` отклоняется
   как структурно непригодная. `additionalProperties: false` **сохранить** (иначе `splitValid` начнёт
   принимать мусорные ключи, `card_response_schema.dart:86-94`).
2. **Парсер читает новое, с фолбэком на старое.** В `card_content_validator.dart:167-169,239-245,252`
   ввести хелпер `_wire(raw, 'f', 'front')` → `raw['f'] ?? raw['front']` (и так для всех). Один хелпер
   на 9 ключей, никаких ветвлений по «версии ответа»; старые ответы продолжают разбираться.
3. **Старые ответы/прогоны/тесты не ломаются:** ~12 файлов тестов строят payload 11 ключами
   (`content_validator_test.dart:39`, `quality_eval_test.dart:55`, `generation_truncation_task04_test.dart:69`,
   `card_generation_images_test.dart:35`, `image_side_selection_test.dart:15`, `cards_batch_port_test.dart:154,305`
   и др.) — они проходят через объединённую терпимую схему и старый хелпер-фолбэк.
4. **`gen-cards-v3` заморожен** (ADR-056, `card_json_schema.dart:200-225`, `localCardV3ItemSchema:241-256`,
   `cards_batch_port.dart:269-331`) — **не трогать**: его ответы идут старыми ключами, и это нормально.
5. **Сохранённые прогоны** (`generated_card_json.dart` v2) — другая сериализация, не зависит от wire-ключей.
6. **Смешанный ответ** (модель прислала `f` и `front`) — валидно, приоритет у нового ключа; закрепить тестом.

### 5.4 Тесты v14 (новые и правки)

**Новые:**
* `test/unit/api/generation/cards_json_compact_test.dart`: 9 ключей → `GeneratedCard` со всеми полями;
  старый набор → тот же результат; смешанный → приоритет нового; `x` пустой → карточка отклоняется
  (как сейчас `:52-57` в provenance); `i = null` → `imageQuery == null`, `x` ≤ 160 не обрезается парсером
  (обрезка — только промптом, иначе ломается сверка с материалом).
* `test/unit/api/generation/card_schema_v14_test.dart`: `canonicalCardsResponseSchemaV14()` — 9 свойств,
  все в `required`, `additionalProperties: false` на всех объектах, `i` — union с null, 3 поля внутри `i`;
  проекции Gemini (`nullable: true`, `propertyOrdering`) и Anthropic (`anyOf`).

**Правки:**
* `test/unit/api/generation/card_schema_test.dart` — канон A8.4 остаётся 11-ключевым (не менять!), добавить
  кейс «v14 не конфликтует с A8.4»;
* `test/unit/api/generation/prompt_test.dart:432-520` — v14: `systemPromptVersion == 'gen-ru-v14'`,
  байтовое равенство `docs/prompts/gen-ru-v14.txt`, `startsWith(systemPromptGenRuV13)`, наличие 9 ключей
  и отсутствие `fallback_query`/`section_id` в блоке v14;
* `test/guards/prompt_prefix_stability_test.dart:131` — `systemPromptGenRuV13` → v14;
* `test/integration/generation_flow_test.dart:145` — ожидаемый system-промпт → v14;
* `test/live/generation_bench_live_test.dart:197` — `stageOf` сравнивает с `systemPromptGenRuV13`;
  иначе стадия генерации перестанет распознаваться и стенд запишет `other` (сломает все живые замеры);
* `test/helpers/generation_fakes.dart:263-290` — `FakeProviderAdapter.buildRequest` обязан принять
  `reasoning` (иначе компиляция тестов падает на интерфейсе §3.3.4);
* `test/unit/api/providers/openai_compatible_adapter_test.dart` — `thinking` в теле при `disabled`,
  отсутствие поля при `providerDefault`, `reasoning_tokens` из `usage`;
* `test/unit/api/generation/card_generation_service_test.dart:122,140` — дефолтный промпт v14.

---

## 6. Порядок выполнения (каждый шаг — отдельный зелёный коммит)

| # | Шаг | Файлы | Ожидаемый Δ (L-B, off-peak) | DoD (измеримо) |
|---|---|---|---|---|
| **R3-0** | **Измерение без правок:** `TEZO_BENCH_PATCH='{"*":{"thinking":{"type":"disabled"}}}'`, прогон `fixture5` N=50 | `test/live/...`, env | — (данные) | `calls.jsonl` всех стадий: `thinking != null`, `reasoning_tokens == 0`; `summary.cost_cny` записан |
| **R3-1** | Отключение reasoning: enum + аккаунт + адаптер + вызовы + `reasoningTokens` (§3.3) | 6 файлов `lib/` + фейк | **−¥0,198…0,215 = −65…−70 %**, прогон → **¥0,090…0,102** | `reasoning_tokens == 0`; `completion_tokens ≤ 62 759`; `accepted == 50`; `rejected_cards` не растёт |
| **R3-2** | `max_tokens`: формула §4.2 + эскалация ретрая + согласование плана | `cards_part_generator.dart`, `generation_planning_config.dart` | **до R3-1: −¥0,0848 (−27,8 %)**, т.к. убирает 4 обрыва и 3 ретрая по 32 768. **После R3-1: ≈0 ¥** (обрывов уже нет), остаётся защита от ретрая-на-32-768 (до ¥0,13 за инцидент) | тесты §4.5; в live `finish_reason: length` = 0, `max_tokens ≤ 1 300` при N=1 и thinking off |
| **R3-3** | Промпт v14 + компактная схема + переключение на сервисе + хелпер парсера (§5) | `system_prompt.dart`, `card_json_schema.dart`, `card_generation_service.dart`, `card_content_validator.dart`, `provider_schema.dart`, `docs/prompts/gen-ru-v14.txt` | **−23,4 % visible**: −¥0,0109 сегодня (−3,6 % прогона), **−¥0,0137 после R3-1 (−12,8 %** нового прогона) | `visible tok/карт.` ≤ 165 (было 209); `accepted == 50`; `rejected_cards` не растёт; `salvagedCards == 0` |
| **R3-4** | (опция, после A6) `x ≤ 80`, удаление `image` | промпт + схема | −¥0,0038 (x≤80) / −¥0,0068 (без `image`) на 50 | только при подтверждённом качестве |

Итог при порядке **R3-0 → R3-1 → R3-2 → R3-3**: **¥0,3048 → ≈ ¥0,079…0,088 на 50 карточек (−71…−74 %)**,
¥/карт. 0,0061 → **0,0016…0,0018**. Вилка — от роста видимого ответа: 0 % → ¥0,079, +25 % → ¥0,088,
+50 % → ¥0,100 (всё ещё −67 %). Если R3-2 делать **до** R3-1 (порядок тоже допустим) — итог тот же,
но R3-2 сразу приносит −¥0,0848 и снижает риск регрессии по `truncated`.
Офлайн-повтор в bench (S1/S0/S2 по 50) обязателен: `tool/orch3/cost_bench` для S1/S0/S2 — те же формулы,
но выход скриптовый, поэтому цифра будет занижена (см. §1.3); **решение принимают живые прогоны**.

---

## 7. Риски и «чего не делать»

1. **Не менять канон A8.4 на месте.** `canonicalCardsResponseSchema` (`card_json_schema.dart:44-117`) —
   публичный контракт SPEC A8.4/`docs/api-schema.md`; v14 — **отдельная** схема + переключатель на сервисе.
   Иначе сломаются `card_schema_test`, `knowledge_map`-тесты и v3-путь.
2. **Не удалять `source_excerpt`** — `provenance_stage.dart:52-57` отклоняет карточку без цитаты.
3. **Не удалять `image` в S2-R3** — продуктовое решение (ADR-042/061), качество непроверено (A6 закрыт).
4. **Не включать `reasoning: disabled` по умолчанию до A6-гейта.** Изменение качества не измерено;
   порядок — «измерить (R3-0) → реализовать флаг (R3-1) → гейт качества → пресет каталога».
5. **Не трогать `kRoundMaxCardsPerRequest` (25)** — это L10/Q1, другой рычаг; после сжатия появится
   соблазн увеличить, но число вызовов — предмет Q1 (§COST_PLAN).
6. **Не полагаться на офлайн-`output_tokens`** (оценка по 2,5 симв./ток., `scripted_transport.dart:141`)
   для приёмки: он завышал выход карточки в 1,7× и «пустоту» `hint`.
7. **`temperature` мёртв в thinking-режиме** (документация §3.1) — не «исправлять» его, а не передавать;
   роутер/критик всё равно получают 0 эффекта.
8. **Повтор после обрыва — самая дорогая операция в прогоне** (§4.1): любое уменьшение `max_tokens`
   без `reasoningFloor` увеличит её частоту. Сначала правая часть формулы, потом левая.

---

## 8. Приложение: воспроизведение замеров

### 8.1 Пересчёт состава выхода (любой новый прогон)

```powershell
# 1) файлы: <run>/calls.jsonl + <run>/raw/*_generation.json
# 2) скрипт (тот, которым получены таблицы §1): python inline, питон — C:\Python314\python.exe
#    - visible = completion_tokens - completion_tokens_details.reasoning_tokens
#    - токены по ключам: ASCII/4.0 + non-ASCII/2.806 (калибровка на L-A call#1, ошибка ≤2,2 %)
#    - цена: out*4e-6 + miss*1e-6 + hit*0.02e-6
```

### 8.2 Живой A/B отключения reasoning (без правок кода)

```powershell
$env:TEZO_BENCH_PATCH = '{"*":{"thinking":{"type":"disabled"}}}'
orchestration\orch3\tools\run_live.ps1 -Label s2r3_thoff -Scenarios fixture5 -N 50 -Tag r3thoff
# после — сравнить с orchestration/genopt/runs/baseline_now/fixture5/summary.json
```

### 8.3 Офлайн-стенд (для регрессии поведения, не для ¥)

```powershell
fvm flutter test --no-pub test/orch3/cost_bench_smoke_test.dart --dart-define=CB_SCENARIO=S1 --dart-define=CB_CARDS=50
```
