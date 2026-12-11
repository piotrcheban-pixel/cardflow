# S2-R1 · Внедрение `gen-ru-v14` в ПРОД-путь (Impl)

**Роль:** Implementer · **id:** S2-R1 · **Дата:** 2026-12-10 16:4x MSK · **Статус:** `done`
**База:** `main @ fbbae9c0`, общее дерево, **коммитов не делалось**.
**Источник текста (не изменён):** `orchestration/orch3/results/gen-ru-v14-draft.txt`.
**План:** `orchestration/orch3/results/S2-R1-plan.md` (§2–§4, §6).

---

## 1. Артефакты и байты (проверено независимо)

| Артефакт | Байты | Символы | Строк (`\n`) | sha256 | BOM / CR |
|---|---:|---:|---:|---|---|
| `gen-ru-v14-draft.txt` | **22 585** | 13 740 | 115 (116 элементов `split('\n')`, последний пустой) | `3fa00a1fbc63949b2c58f212aeaa86b5af344dcc9e069fdf914abe831e93a7cf` | нет / нет (LF) |
| `docs/prompts/gen-ru-v14.txt` | **22 585** | 13 740 | 115 | `3fa00a1f…93a7cf` (совпадает) | нет / нет |
| Константа `systemPromptGenRuV14` (runtime-строка, срез первого `\n` после `r'''`) | **22 585** | 13 740 | 115 | `3fa00a1f…93a7cf` (совпадает) | — |

Команды проверки: `Copy-Item` (побайтовое копирование), `System.IO.File::ReadAllBytes`,
`Get-FileHash -Algorithm SHA256`, `SequenceEqual` (draft ↔ docs = `True`), извлечение среза
`r'''…'''` из `system_prompt.dart` и хеш его UTF-8 байтов (22585, sha выше). Завершающий `\n`
есть у всех трёх; `CR` = 0; первые байты draft — `D0 A0 D0` («Р» в UTF-8), не `EF BB BF`.

**Проверенные свойства v14:** непустой, начинается с `РОЛЬ\n`, статичен (нет `${`, нет дат
`\d{4}-\d{2}-\d{2}`, времени `\d{2}:\d{2}`, UUID), проходит guard-регэксп
`prompt_prefix_stability_test.dart:133-135`.

---

## 2. Токены: до / после (TokenEstimator, 2,5 симв./ток.)

| Метрика | v13 | **v14** | Δ |
|---|---:|---:|---:|
| Символы (runtime) | 27 926 | **13 740** | −14 186 (−50,8 %) |
| Байты UTF-8 | 45 543 | **22 585** | −22 958 (−50,4 %) |
| **Токены (оценка)** | **11 171** | **5 496** | **−5 675 (−50,8 %)** |
| Cap S2-R1 | — | 6 500 | запас **1 004 ток.** (15,4 %) |

Значения зафиксированы тестами: `estimate(systemPromptGenRuV13) == 11171`,
`estimate(systemPrompt) <= 6500`, `>= 4000`, `before - after >= 5000`
(`prompt_test.dart`, группа `gen-ru-v14`).

---

## 3. Точки переключения ПРОД-дефолтов (5/5)

| Файл:строка | Было | Стало |
|---|---|---|
| `lib/api/prompts/system_prompt.dart:26` | `systemPromptVersion = 'gen-ru-v13'` | `'gen-ru-v14'` |
| `lib/api/prompts/system_prompt.dart:595` | — | новый `const systemPromptGenRuV14 = r'''…''';` (13 740 симв., дословно draft) |
| `lib/api/prompts/system_prompt.dart:714` | `systemPrompt = systemPromptGenRuV13` | `systemPrompt = systemPromptGenRuV14` |
| `lib/api/generation/card_generation_service.dart:54` | `systemPrompt = systemPromptGenRuV13` | `systemPromptGenRuV14` |
| `lib/api/generation/generation_plan_builder.dart:189` | `systemPrompt = systemPromptGenRuV13` | `systemPromptGenRuV14` |
| `lib/api/generation/generation_plan_builder.dart:280` | `systemPrompt = systemPromptGenRuV13` | `systemPromptGenRuV14` |
| `lib/api/generation/generation_request_estimator.dart:78` | `systemPrompt = systemPromptGenRuV13` | `systemPromptGenRuV14` |

**Grep-проверка:** в `lib/` осталось ровно одно упоминание
`systemPromptGenRuV13` — его определение (`system_prompt.dart:585`); прод-дефолтов v13 нет.
В `test/` `systemPromptGenRuV13` встречается только в регрессионной группе v13
(байтовое равенство `docs/prompts/gen-ru-v13.txt` и `startsWith(v12)`) и в метрике
сжатия — это ожидаемо. `docs/prompts/gen-ru-v13.txt` не изменён (`git status` чист).

**Не тронуто (осознанно):** константа `systemPromptGenRuV13` и все v5–v13-блоки/копии,
строка `String get promptVersion => 'gen-ru-v13'` в ~12 тестовых фейках (подписи фейковых
ответов/строк БД, не production-текст), `test/unit/data/db/migrations/schema_migration_v4_test.dart:98`.

---

## 4. TDD: RED → GREEN

### 4.1 RED (`.dsh-orch3-s2-R1-red.log`, EXIT_CODE=1)

Сначала добавлены тесты группы `системный промпт gen-ru-v14` в `prompt_test.dart`
(только на существующих символах: `systemPrompt`, `systemPromptVersion` + файл-артефакт),
затем создана `docs/prompts/gen-ru-v14.txt`, затем прогон до правок кода.
**10 падений, все — assertion-level** (не ошибки компиляции):

```
00:00 +0  -1: системный промпт gen-ru-v5 v5 сохранён… [E]
  Expected: 'gen-ru-v14'
    Actual: 'gen-ru-v13'
00:00 +43 -2: … gen-ru-v14  версия production — gen-ru-v14 [E]
  Expected: 'gen-ru-v14'   Actual: 'gen-ru-v13'
00:00 +43 -3: … gen-ru-v14  константа и docs/prompts/gen-ru-v14.txt совпадают байт в байт [E]
  Expected: … ll). Твоя задача — п …   Actual: … ll). Твоя единственн …
  Differ at offset 102
00:00 +44 -4: … gen-ru-v14  объём: ≤ 6 500 и ≥ 4 000 токенов … [E]
  Expected: a value less than or equal to <6500>
    Actual: <11171>
00:00 +45 -5: … gen-ru-v14  JSON-контракт A8.4: 11 ключей карточки и 3 ключа корня [E]
  нет ключа корня shortfall_reason
00:00 +45 -6: … gen-ru-v14  правила 1–13 на месте (контракт качества Q2) [E]  (для v13 текста)
00:00 +46 -7: … gen-ru-v14  изображения сторон, image-объект и LaTeX-контракт сохранены [E]
  потерян фрагмент: Один id нельзя ставить в обе коллекции
00:00 +46 -8: … gen-ru-v14  отменённые фрагменты v13 (D1–D12) не остались [E]
  в v14 остался отменённый фрагмент: "image_id"
00:00 +46 -9: … gen-ru-v14  сжатие: v14 короче v13 и экономит ≥ 5 000 токенов [E]
00:00 +46 -10: … gen-ru-v14  production-оценщик запроса берёт v14 [E]
  Expected: <22585-символьный текст v14>  Actual: <27926-символьный текст v13>
00:00 +46 -10: Some tests failed.
```

Примечание: проверки самого файла-артефакта (22 585 байт / LF / без BOM), `startsWith('РОЛЬ\n')`
и «сохранённая семантика v13» на RED **прошли** — v13-текст тоже начинается с `РОЛЬ` и содержит
эти фрагменты, а копия в `docs` уже создана. Это ожидаемо и не ослабляет RED: все целевые
поведения (версия, байты, cap токенов, ключи, отменённые фрагменты, переключение) падали.

### 4.2 GREEN (`.dsh-orch3-s2-R1-green.log`, EXIT_CODE=0)

```
fvm flutter test test/unit/api/generation/prompt_test.dart \
  test/guards/prompt_prefix_stability_test.dart \
  test/unit/api/generation/card_generation_service_test.dart \
  test/unit/api/generation/generation_plan_builder_test.dart \
  test/integration/generation_flow_test.dart \
  test/unit/api/generation/generation_request_estimator_test.dart \
  test/unit/api/generation/generation_payload_bytes_test.dart \
  test/unit/api/providers/provider_adapters_test.dart \
  test/unit/api/providers/openai_compatible_adapter_test.dart \
  test/unit/api/providers/provider_endpoint_test.dart \
  test/unit/api/providers/openai_compatible_endpoint_test.dart

00:02 +226: All tests passed!
EXIT_CODE=0
```

`fvm dart format` изменённых: 11 файлов, изменён только `prompt_test.dart` (форматирование),
0 ошибок. Повторный GREEN после форматирования — тот же результат (226/226).

### 4.3 Analyze (`.dsh-orch3-s2-R1-analyze.log`, EXIT_CODE=0)

```
fvm flutter analyze --no-pub
Analyzing CardFlow...
No issues found! (ran in 6.8s)
```

---

## 5. Изменённые файлы

**Прод (4):**
- `lib/api/prompts/system_prompt.dart` — литерал v14 (115 строк + doc), версия, алиас, доки.
- `lib/api/generation/card_generation_service.dart` — дефолт `systemPrompt`.
- `lib/api/generation/generation_plan_builder.dart` — дефолты `build` и `buildPromptOnly`.
- `lib/api/generation/generation_request_estimator.dart` — дефолт оценщика.

**Тесты (7):**
- `test/unit/api/generation/prompt_test.dart` — новая группа `gen-ru-v14` (12 тестов:
  версия/алиас, байты константы ↔ docs, BOM/LF/размер, cap токенов, статичность,
  11+3 ключа, правила 1–13, семантика v13, изображения/LaTeX, отсутствие D1–D12,
  сжатие, дефолт `GenerationRequestEstimator`); версия production в v5-группе → v14;
  v13-группа оставлена чистой регрессией константы v13 (см. §6).
- `test/guards/prompt_prefix_stability_test.dart:131` — `systemPrompt == systemPromptGenRuV14`.
- `test/unit/api/generation/card_generation_service_test.dart` — дефолт v14, фрагменты
  `ЦЕЛЬ И ПОКРЫТИЕ`, `shortfall_reason`, `<coverage>`, `question_image_ids`, `"side"`,
  `image обязателен`.
- `test/unit/api/generation/generation_plan_builder_test.dart:232` — бюджет по v14.
- `test/integration/generation_flow_test.dart:145` — распознавание generation-запроса по v14.
- `test/live/generation_bench_live_test.dart:197` — `stageOf` распознаёт `generation` по v14.
- `test/unit/api/generation/generation_payload_bytes_test.dart:299` — фрагмент тела
  `ЦЕЛЬ И ПОКРЫТИЕ` (был v13-only `ПЛАНИРОВАНИЕ ВЫДАЧИ`; иначе тест регрессировал бы).

**Артефакт:** `docs/prompts/gen-ru-v14.txt` (новая побайтовая копия).

---

## 6. Отклонения от брифа и почему

1. **`startsWith(v13)` невыполнимо для v14.** В брифе среди проверок указано «startsWith(v13)»,
   но v14 — не дописывание к v13: обе версии начинаются с `РОЛЬ\nТы — эксперт-методист…`, при этом
   на offset 102 уже расходятся (`Твоя задача` против `Твоя единственная задача`). Авторитет —
   единственный источник текста (`gen-ru-v14-draft.txt`), который менять нельзя; поэтому вместо
   `startsWith(v13)` реализовано: побайтовое равенство `systemPromptGenRuV14 == docs/gen-ru-v14.txt`
   (+ тот же sha256, что у draft), `startsWith('РОЛЬ\n')`, и сравнение длины/токенов `v14 < v13`.
   Это не ошибка draft, а несоответствие формулировки брифа артефакту; контент v14 не правился.
2. **v13-группа `prompt_test`** сохранена как регрессия самой константы v13 (байты, `startsWith(v12)`);
   production-проверки (`systemPromptVersion`, `systemPrompt`) перенесены в новую v14-группу.
   Из v10/v11-групп удалены только ставшие ложными `expect(systemPrompt, startsWith(v10/v11))` —
   их байтовые проверки констант остались, покрытие не ослаблено.
3. **`generation_payload_bytes_test.dart:299`** не входил в обязательный список брифа, но проверял
   production-тело на v13-only заголовок; обновлён (иначе полный прогон покраснел бы).
4. **`test/tmp/cost_model_test.dart:13`** (`sysChars = 27929`, «gen-ru-v13») не трогал: это временный
   аудит-калькулятор, не production-промпт (план §1/§5.5). Остаётся устаревшей константой tmp-теста.

---

## 7. Что НЕ тронуто

Схема A8.4 (`card_json_schema.dart`, `card_response_schema.dart`), парсеры, `round_loop`,
`cards_part_generator`, reasoning-срез R3-1, UI/l10n, `tool/orch3` (кроме `test/live` `stageOf`),
`docs/prompts/gen-ru-v13.txt` и более ранние копии, константы v5–v13. Прод-код v13 не удалён.

---

## 8. Риски

1. **Качество не проверено** (A6 `blocked B-1`): сжатие −50,8 % по объёму, но поведение модели —
   только live (S0/N=10 и S1/N=50 против baseline). Офлайн-стенд подтверждает лишь контракт/схему/байты.
2. **Экономия складывается с кэшем не линейно:** при `cache_hit_pct ≈ 69,8 %` (smoke2) реальный Δ¥
   меньше оценки «при hit = 0» (план §5.4).
3. **Оценка токенов 2,5 симв./ток.** — приложение; у токенизатора провайдера возможен ±5–10 %,
   поэтому cap 6 500 трактуется как оценка приложения (5 496 — с запасом 1 004).
4. **Нумерация правил сдвинута** (v13 7→9, 8→7, 9→8): ADR-061/062/AGENTS.md всё ещё говорят
   «Правило 8/9» в старой нумерации — документационный долг отдельной задачи (план §5.1.3).
5. **Комментарии/доки** в `lib/` (`generation_p_path.dart:224`, `payload_card_caller.dart:9`,
   `unit_cards_generator.dart:15`, `app_providers.dart:543`) и `AGENTS.md` по-прежнему упоминают
   `gen-ru-v13` как production-версию — код уже шлёт v14; правка комментариев вне рамок R1
   (не UI/l10n, но и не точка переключения).
6. **`localCardItemSchema` с `additionalProperties: false`**: любой новый ключ в ответе модели —
   потеря карточки; v14 новых ключей не вводит (проверено: 11 ключей + 3 корня).
7. **tmp-модель `cost_model_test.dart`** считает по v13 (27929) — только аудит, не production.

---

## 9. Воспроизведение

```powershell
fvm flutter test test/unit/api/generation/prompt_test.dart test/guards/prompt_prefix_stability_test.dart `
  test/unit/api/generation/card_generation_service_test.dart `
  test/unit/api/generation/generation_plan_builder_test.dart `
  test/integration/generation_flow_test.dart `
  test/unit/api/generation/generation_request_estimator_test.dart `
  test/unit/api/generation/generation_payload_bytes_test.dart `
  test/unit/api/providers/provider_adapters_test.dart `
  test/unit/api/providers/openai_compatible_adapter_test.dart `
  test/unit/api/providers/provider_endpoint_test.dart `
  test/unit/api/providers/openai_compatible_endpoint_test.dart
fvm flutter analyze --no-pub
```

Логи в корне рабочего дерева: `.dsh-orch3-s2-R1-red.log`, `.dsh-orch3-s2-R1-green.log`,
`.dsh-orch3-s2-R1-analyze.log`.
