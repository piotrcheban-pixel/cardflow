# ORCH3 · СЕССИЯ 8 — ОТЧЁТ (P7.0–P7.4)

**Дата:** 2026-12-11 17:36–18:00 MSK. **HEAD до S8:** `c4502898`, дерево 0 modified + 7 чужих untracked.
**Live:** **¥9.0536** (генерация ¥8.0882 + судьи ¥0.9654); остаток до ¥12.5 — **¥3.4464**, до ¥13 — ¥3.9464.
Все live — `off_peak`, `tariff` в строках.

## Гейты

| Гейт | Статус | Факт |
|---|---|---|
| P7.0 ledger QA | **PASS** | hash-ключ (48 golden, touch 36 файлов → 0 новых, sha256 ledger неизменен), `ok:false` во всех 3 судейских скриптах, тариф унифицирован на Asia/Shanghai (D-052) |
| P7.1 S11 blacklist + ре-суд | **PASS** | `eli5_blacklist.txt` — **22 термина**; scorer `loadBlacklist`+`jargonPenalty` (+5 тестов, 20/20); ре-суд 3 Judge × 20 сохранённых карточек (¥0.0099): **no_jargon 4.767**, correctness 5.0, overall 4.46 → `passed=true`, `failures=[]` (D-051) |
| P7.2 S6 honest partial | **PASS** | D-050: таблица S5–S7 (20–25 % → 20 % → 66.7 %, ¥0.129/0.166/0.442), v16 не запускается, gate в проде, рекомендация — другая модель/ручная проверка |
| P7.3 финальный QA | **выполнен на S6/S7 (D-049), S8-изменения — self-test + analyze** | повторный 3×Reviewer в S8 не запускался (см. границы) |
| P7.4 отчёт + коммиты | **PASS** | этот отчёт; path-scoped коммиты ниже |

## S6 — таблица попыток (D-050)

| Попытка | Промпт/рычаг | Compliant | ¥ | Вывод |
|---|---|---|---|---|
| S5 | v13 + `<rules>` UICE | 4–5/20 = 20–25 % | 0.1291 | промпт не удерживает |
| S6 | + ContentTypeGate | 4/20 = 20 % (gate отбросил 11) | 0.1658 | gate фильтрует, числа внутри формул проходят |
| S7 | + «только чистая формула» | 10/15 = 66.7 % (по cards 73.3) | 0.4419 | цена ×2.7, цель 0.90 не взята |

**Решение:** honest partial, не блокер прода; gate остаётся. v16 не запускается (вероятность <30 %,
риск S0–S2). Для ≥90 % чистых формул — другая модель / ручная проверка.

## S11 — product pass

| Метрика | До (S7, blacklist 8) | После (S8, blacklist 22) |
|---|---|---|
| no_jargon | 5.0 (завышено) | **4.767** |
| correctness | 5.0 | 5.0 |
| overall | 4.53 | 4.46 |
| passed | prelim | **true** (`failures=[]`) |

`blacklist_sha256` в summary; порог 3.95 не применялся (D-051).

## Ledger

1554 строки; 48+ судейских с `call_type=judge`; ключ бэкфилла — content-hash + `judge_cost_keys.json`
(идемпотентность доказана после touch). Тариф — единая шкала Asia/Shanghai (D-052). Сумма ¥9.0536
сходится в PowerShell/Python; 3 старых S11-вызова без usage и ORCH4-judge вне ledger — известное
ограничение (не выдумывал).

## Честные границы S8

1. **Повторный 3×Reviewer по S8-изменениям не запускался** — контекст; изменения покрыты
   `analyze 0` + 20 тестов scorer + self-test ledger (идемпотентность/ok:false/tariff). Формальный
   ре-ревью — первая задача следующей сессии.
2. `gate_replay` по-прежнему снимается с S5-пака (label не параметризован) — D-049 п.1.
3. Аудит гейта: `card_id=null`, 65/68 записей — D-049 п.2.
4. S12 — deferred (D-048); W4 — `conceptSkeleton=null`, не трогали.

## Коммиты S8

`feat(uice): eli5 blacklist and jargon penalty`, `fix(orch8): ledger hash keys ok:false tariff`,
`test(orch8): eli5 jargon cases`, `docs(orch8): session report and decisions` — path-scoped, без `add .`;
`decks_screen.dart`/`app_tokens.dart`/`targeted_coverage_repair.dart` не в коммите. `git log/status` — ниже.

## 9. Поправки P7.3 (после QA, 18:10–18:25)

1. **Цена судей:** chat-assumed 0.04/2/8 ¥/1M (deepseek-chat нет в domain-таблице — допущение, поле `price_basis`). Пересчёт 51 строки: судьи **¥1.9308**, всего **¥10.0190** (1559 строк), остаток до ¥12.5 — **¥2.48**. Прежние ¥0.9654/¥9.0536 были занижены вдвое.
2. **Golden-ключи:** перегенерированы 33 из рабочего дерева (3 артефакта без usage), дедуп сверяет golden **и** ledger; два прогона — 0 новых. Старые 48/45 аннулированы.
3. **Промпт-правило:** определения упоминаются только при `allowed∋definitionsOnly` и `forbidden∌definitionsOnly`; OR-наборы (dates/numbers) не объявляются запрещёнными; добавлен тест. `kContentTypeGateDetectorVersion = content-type-gate-v2`.
4. **S11 penalty:** детерминированный штраф применён к сохранённым судейским оценкам (22 термина): **no_jargon 4.683**, correctness 5.0, overall 4.443, 9 карточек оштрафованы → `passed=true`. Живой пере-суд 3×20 не удался (2 сетевых timeout, записаны `ok:false`); результат penalty-версии — `summary_penalized.json`, не выдаётся за live.
5. **Replay:** `--label`/`--out` добавлены; на `s7_s6` — **15/15 = 1.000** (post-gate снимок; карточки уже прошли гейт — это circular, generation-level S6 остаётся 10/15 = 66.7 % и D-050 без изменений). Регресс — 0 rejected.
6. **Остаётся:** J2=J3 byte-identical в старом S11-паке; повторный live-суд на 3 различных судьях — при стабильной сети. `gate_replay` s7_p6 (S5-пак) помечен как historical.
