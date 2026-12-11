# ORCH3_STATE — активное состояние

## Сессия 9 (ФИНАЛ) — 2026-12-11 18:49–19:10 — ORCH3 закрыт (D-053)

**Бюджет:** ledger **¥10.0535** (остаток до ¥12.5 — ¥2.45); фактический ≈**¥10.72 ± 0.1**
(**Known ledger gaps:** ORCH4-judge ≈¥0.66 отдельным ledger; 3 старых S11-вызова без usage до P7.0).
**P8.1:** ping 200; 3 судьи с разными порядками/prompt (3 различных выхода): **no_jargon 3.55**,
correctness 5.0, overall 4.203 → **FAIL**, D-051 отозван; порог не снижен; перенос в новую сессию.
**P8.2:** `quality/s9_p8/generation_quality.json` — по summary: produced 83, rejected 68 (**81.93 %**),
kept 15; post-gate **11/15 = 73.33 %** по cards (`authority=cards-violation`); pre-gate/lost_compliant = null.
**P8.3 Known ledger gaps:** ledger ¥10.0535; вне ledger — ORCH4-judge ≈¥0.66, 3 старых S11 без usage,
2 timeout-попытки (ok:false, usage 0, расход провайдера неизвестен); факт ≈**¥10.72 ± 0.1**.
**P8.4:** 3×Reviewer + Auditor — **request_changes**; исправлено: коммиты S9 добавлены (`ef0f0c92`,
`7aa1575e`), числа quality уточнены, D-051 отозван на месте, `summary_penalized` помечен `revoked`,
known gaps и перенос обновлены.
**Перенос в новую сессию:** S11 (усилить ELI5-правило, live ≈¥0.15), S12 (код+фикстуры, ≈¥1.5–1.8),
W4 mitigation, S6 v16 — по отдельному мандату.
Отчёт: `ORCH3_FINAL_REPORT_S9.md`; closure: D-053. S12/W4/v16 — в новую сессию.


## Сессия 8 · P7 (2026-12-11 17:36–18:00) — S11 product pass, S6 honest partial

**Бюджет:** ¥9.0536 из ¥12.5; остаток ¥3.4464 (до ¥13 — ¥3.9464). Live S8: ¥0.0224 (ре-суд S11).
**P7.0 PASS:** hash-ключ бэкфилла (golden 48, touch → 0 дублей), `ok:false` попытки, тариф Asia/Shanghai (D-052).
**P7.1 PASS:** blacklist **22 термина**, scorer +5 тестов (20/20); ре-суд S11: **no_jargon 4.767**,
correctness 5.0, overall 4.46, passed=true (D-051; preliminary снят).
**P7.2 PASS:** D-050 — S6 honest partial (S5 20–25 % → S6 20 % → S7 66.7 %; ¥0.129/0.166/0.442),
v16 не запускается, gate в проде.
**P7.3 QA — request_changes (не закрыт):** A: цены судей для `deepseek-chat` берутся из flash-таблицы; golden-ключи 48/45, устарели у S11 (hash до ре-суда); дедуп только по golden. B: правило «ФОРМУЛЫ» разрешает определения, а прод-роутер даёт `allowed={formulas}` → противоречие промпта и гейта; `kContentTypeGateDetectorVersion` не обновлён. C: отчёт ¥0.0099 vs ledger ¥0.02245 (1554 vs 1557 строк); D-047 не обновлён на product pass. D: J2=J3 byte-identical (2 различных мнения), `gate_replay` label `s5_p4_s6`.
**Следующий раунд — фикс blocker/major (П5) и повторный QA.**




## Сессия 7 · P6 (2026-12-11 17:04–17:35) — S11 pass (prelim), S6 fail

**Бюджет:** ¥9.0312 из ¥12.5 (hard cap ¥13); остаток ¥3.4688. S7-прирост ¥0.5632.
**P6.0** `db128eee` (2 теста). **P6.1** definitionsOnly = «или» в allowed: replay strict=union **0.55**,
регресс 0 rejected (D-045). **P6.2/P6.5** правила в `<rules>`: ELI5-жаргон и «чистая формула».
**P6.4 live:** S11 no_jargon 5.0 / overall 4.53 → pass по порогу, но QA: 5.0 завышен (D-047) → preliminary;
S6 content-Judge 10/15 = 0.667 (по cards 0.733), ¥0.4419 → **fail** (D-046).
**QA:** gate approve; ELI5/ledger request_changes (D-049). Отчёт — `ORCH3_FINAL_REPORT_S7.md`.
S12 — deferred (D-048); W4 не трогали.


## Сессия 6 · P5 (2026-12-11 15:44) — старт

**Стоп-линия S6: ¥12.5, hard cap ¥13.** Стартовый баланс (оценка до P5.3): генерация **¥7.2453**,
судейские (оценка) **≈¥0.92**, итого **≈¥9.37**; остаток ≈**¥3.13**. Live — только off-peak. W4/S12 не трогаем.

### P5.1 — ContentTypeGate: реализовано, критерий S6 **не достигнут (product gap)**

* `lib/core/intent/content_type_gate.dart` — 9 детекторов, семантика allowed/forbidden/definitionsOnly,
  `FilterResult`; 97 unit-тестов зелёные.
* Интеграция: `ContentTypeGateStage` → `CardReasonCode.contentTypeForbidden` (+ARB), условная вставка
  в `extraStages` `generation_p_path.dart:667` по `priorParsedIntent.constraints`, аудит-порт +
  JSONL-sink, `tool/orch3/s6_gate_replay.dart`. analyze 0, 910 тестов зелёные.
* **Реплей S6** (`quality/s5_p4_s6/gate_replay.json`): strict definitionsOnly → **kept 2/20 = 0.10**;
  router-{formulas} → 9/20 = 0.45; объединение → 11/20 = 0.55. **Цель ≥0.90 недостижима** на снимке:
  гейт только отбрасывает, а генерация по `<rules>` даёт 45–55 % compliant. S0–S2 регресс: 0 rejected,
  `regression_ok=true`.
* **Вывод:** ContentTypeGate закрывает «дыру приёмки» (нефильтрованные карточки больше не проходят),
  но S6 требует не фильтра, а генерации ≥90 % compliant — это промпт/квоты, следующая сессия либо
  решение о допустимом недоборе (≤10 % reject как цель невыполнима при текущей модели).

### P5.3 — единый ledger судей и runId: сделано (offline, live не запускался)

* `orchestration/orch3/judge_ledger.py` — общая запись строки судьи в `live_cost.jsonl`
  (`call_type: "judge"`, `agent_role: "Judge"`, `stage: "judge"`, `run_id = label|scenario|judge`,
  тариф по Берлину: peak пн–пт 02–05 и 07–11, иначе off_peak; hit 0.2 / miss 2.0 / out 8.0 ¥/1M
  off-peak, peak ×2). Вызывается после каждого успешного вызова из `orch5/pair_judge.py` и
  `orch3/s5_p4_content_judge.py`.
* `tool/orch3/backfill_judge_costs.dart` — исторический бэкфилл `quality/ab/s5_w4_*` и `s5_p4_*`
  (24 артефакта, 12 + 12): **24 новые строки**, все `off_peak`; дедуп по `run_id+judge`, повторный
  прогон — **0 новых**. Источник `ts`: `judge_ledger.json`, у `s5_p4_s6|s11/bio` — время
  `judge-*.out.json` (ledger'а нет, usage — из `judge-summary.json`).
* `generation_runner.dart:run()` выдаёт jobId **один раз** и передаёт его в `uicePreflight.evaluate(...,
  runId:)` и в `path.run(runId:)`; стенд пишет `audit_run_ids`/`audit_run_id_ok` и падает, если в
  `intent_audit.jsonl` снова `run_id=adhoc` (offline-проводка — `generation_p_path_wiring_test.dart`).
  Прод-дефолт `UicePreflight()`/`NullIntentAuditSink` не менялся.
* **Фактический расход: генерация ¥7.2453 + судейские ¥1.2534 (включая ранее неучтённые S5) = ¥8.4987;
  остаток до ¥12.5 — ¥4.00.**

### P5.2 · ELI5-рубрика (16:10) — **PASS (инструмент), S11 fail**
`tool/orch3/eval/{eli5_rubric.md,eli5_scorer.dart,eli5_recompute.dart}`, 15 тестов, analyze 0.
Пере-счёт S11 из S5: mean 3.908, correctness 4.78, no_jargon **3.067** → `passed_partial=false`.

### P5.3 · Единый ledger + runId (16:15) — **PASS**
`judge_ledger.py` + правки `pair_judge.py`/`s5_p4_content_judge.py`; бэкфилл 24 исторических строк
(идемпотентно). **Судьи ¥1.2534, всего ¥8.4987** (генерация 7.2453) — прежняя оценка ¥9.37 был двойной
счёт. `runId` в `UicePreflight.evaluate` = jobId раннера, тест wiring зелёный, `audit_run_id_ok=true`.

### P5.4 · Live S6/S11 (16:20–16:32, off-peak) — **S6 fail, S11 fail**
* S6: accepted 20/20, calls 7, ¥0.165752, wall 741.1 с; gate отбросил **11** (аудит); детектор 20/20
  formula-like (100 %), но **content-Judge 4/20 = 20 %** — карточки смешивают формулу с числами.
* S11: 20/20, ¥0.132549; ELI5-v2 Judge: 5.0 / 3.467 / 3.617 / 3.15 / 3.467 → **passed=false**.
* Бюджет: генерация ¥7.5436 + судьи ≈¥1.33 = **≈¥8.87**; остаток до ¥12.5 ≈**¥3.63**.

**Вывод:** гейт работает (11 отказов, S0–S2 регресс 0), но S6 «≥90 % формул/определений» не достигнут:
гейт отбрасывает, а не повышает чистоту; S11 не проходит ELI5-порог. Отчёт и коммиты — следующий раунд.

**Финал S6 (17:00):** коммиты `04a2132e…c6d8035d` + `fix(orch6)`; QA закрыт — цена судей исправлена
(¥0.9244), итого **¥8.468**, остаток ¥4.03; S11 пере-суд: overall 4.17, **fail только no_jargon 3.983**;
S6 - fail (Judge 20 %). Отчёт — `ORCH3_FINAL_REPORT_S6.md`.

## Сессия 5 · P4 (2026-12-11 13:32) — старт по «go» владельца

**Стоп-линия S5 P4: ¥12.5, hard cap: ¥13.** Накоплено **≈¥8.98**, остаток до ¥12.5 — **¥3.52**.
Live — только off-peak (с 13:00 МСК). P4.2 — эконом-вариант: S6/S7/S11 по 20, S8/S9/S10 по 1;
S0/S1/S2 повторно не снимаются. Если остаток < ¥0.5 — новых live не запускать.

Порядок: **P4.0** (¥0: `TEZO_BENCH_EXPECT_FAILURE`, `intent_audit.jsonl`, S8-bench) → **P4.1** (UI Ц5, ¥0)
→ **P4.2** (live off-peak) → **P4.3** (S12 deferred).

### Gate P4.0 — **PASS** (2026-12-11 14:10)

| Критерий | Факт | Итог |
|---|---|---|
| RED был красным, GREEN зелёный | live `s5_p4_s9`: `expectedFailureMissing`, 10/10 карточек, ¥0.0317 → после S9-правила `s5_p4_s9b`: `outcome=ok`, 0/10, ¥0 | **PASS** |
| `intent_audit.jsonl` ≥1 запись: source, llm_called=false, confidence, reasonCode | **6 записей**: source=rules, llm_called=false, confidence 0.97, tokens=0, ¥0.0; reasonCode `zeroCountFullCoverageConflict` / `outOfDomainIntent` / null | **PASS** |
| S8-bench: 0 LLM подтверждено логом | `s5_p4_s8b`: accepted 3/10 (3 пары фикстуры), **calls=0**, ¥0.000000 | **PASS** |
| S12 deferred с причиной | D-042 | **PASS** |

Попутно закрыт продуктовый дефект S9 (`statedConceptCount`: «ровно N» + «покрой все M», N<M → конфликт)
и дефект стенда (`cache_hit_pct` int при 0 вызовов). Live-расход P4.0: ¥0.0317 (единственный прогон S9
до фикса); остальные прогоны — ¥0.

### Gate P4.1 — **PARTIAL** (реализовано, но 2 major от Review B — D-043)

Сделано: сервис+лист+строка-вход (path A, `_generate()` не тронут), 43 ARB, extraction-предпросмотр,
16 PNG (light/dark × 1.0/1.5), Visual-Review после фикса — **approve**; `analyze` 0, 11 целевых +
208 widget/guards зелёные. **Не закрыто:** чекбоксы исключения пар — мёртвый контрол (не влияют на запуск);
превью не повторяет preflight-bypass при пустом тексте → ложный отказ и заблокированная кнопка.
Плюс minors: N из поля количества, дубль семантики, подписи переключателей, контраст пары 2.55:1.

### Gate P4.2 — **PARTIAL** (D-044)

| Критерий | Факт | Итог |
|---|---|---|
| S6 формулы/определения ≥90 % | 20–25 % compliant (11/20 с числами) | **FAIL** (нет ContentTypeGate после приёмки) |
| S7 cloze | 20/20 `{{c1::…}}`, back пуст | **PASS** |
| S8 extraction 0 LLM | accepted 3/3, calls=0 | **PASS** (requested=10→3 — фикс) |
| S9 конфликт, 0 LLM | 0/10, calls=0, reasonCode верный | **PASS** |
| S10 вне-домен, 0 LLM | calls=0, `outOfDomainIntent` | **PASS** |
| S11 ELI5 | descriptive: 3.9/3.07/4.78/3.88; порога нет | descriptive |
| intent_audit ≥6 | 9 строк / 6 sha, rules, llm_called=false | **PASS** с оговоркой run_id=adhoc |

Live-генерация P4: ¥0.2742 (21 строка, все off_peak); судейские 6 вызовов (≈¥0.06–0.1) — вне
`live_cost.jsonl`. Накопленно **≈¥9.3 из ¥12.5**.

**Финальный статус (15:25):** Gate P4.1 — **PASS** после двух циклов правок (note правдив, N только чипом,
мёртвые чекбоксы убраны, `notApplicable` сохранён; Code-review B approve, Visual approve; 21 целевых +
194 widget; 16 PNG пересняты). Gate P4.2 — **partial**: S7/S8/S9/S10 pass, S6 **FAIL** (25 %),
S11 descriptive. Полный тест **5490/10/0**, `analyze` 0; format — 5 чужих файлов из ORCH4/5.
Итог: `ORCH3_FINAL_REPORT_S5.md`. Накопленно ≈¥9.31 из ¥12.5.
**Добор 15:30:** A6-v2 для S6/S11 против gold S1 — **оба fail** (S6 losses 5>4, G9; S11 losses 4=N fragile,
но G2 correctness −0.42 и G9). Итоговый live ≈**¥9.37**; остаток до ¥12.5 — ¥3.13.

---

## Сессия 5 — W4 «план → наливка» (2026-12-11 утро) — Gate P2: **FAIL** по 2 из 4 критериев

### ТАБЛО (live, off-peak; peak = ×2)

| Шаг | S0 ¥ off/peak | S1 ¥/карт. | S2 вызовов | S2 ¥/карт. | S0 wall, с | 1-я карт., с | hit % S0 | A6-v2 (G1) |
|---|---|---|---|---|---|---|---|---|
| baseline_s4 (`s4_r0`) | 0.2296 / 0.4592 | 0.005463 | 72 | 0.008668 | 95.0 | 59.5 | 86.0 | эталон |
| **+W4 (LIVE 2026-12-11, off_peak)** | **0.1040** (0.1140/0.0940) / 0.2080 | **0.001593** | 92 | **0.005410** | 56.5 / 42.4 | 21.7 / 22.3 | 91.1 / 86.5 | **pass_fragile** (S0), pass (S1), pass (S2) |
| W4, S1 (`s5_w4_s1`) | — | 0.001593 | 8 | — | 30.7 | 28.1 | 83.5 | pass |
| W4, S2 (`s5_w4_s2`) | — | — | 92 | 0.005410 | 61.2 | 33.9 | 89.8 | pass (28/30 accepted) |
| **прод-финал** | **B: 0.2296** | **0.005463** | 72 | 0.008668 | 95.0 | 59.5 | 86.0 | baseline (W4 выключен) |

**Почему fail:** ¥/карточка −54.7 % (S0) и −70.8 % (S1) — цель достигнута, но **S2 −37.6 %**;
1-я карточка 21.7–33.9 с при цели ≤20 с; S2 accepted 28/30. A6-v2 пройден (S0 — на границе N_A/A=1,
оба прогона разные потери → шум), но по правилу «все четыре критерия» Gate P2 не может быть PASS.
**Решение (D-037):** `conceptSkeleton = null`, `targetedCoverageRepair.enabled = false` — оба шва
выключены и задокументированы; прод-дефолт B не менялся.

**Закрыто в S5:** P0 — контракт UICE (approve, D-038); P1a–P1c — W4 реализован (ядро+проводка+стенд,
`TEZO_BENCH_SKELETON=1`), ревью approve (8 замечаний → условия включения). Live-расход S5: генерация
¥0.52, Judge ≈¥0.88; накопленно ≈¥7.85 из ¥13.

**Не начато (P4):** S6–S12 eval-сценарии, UI Ц5 «Что я понял», W5.1–W5.3.

---

## Сессия 4 — сверка директивы (2026-12-11 07:15) — GATE: RECALL-OUT (директива устарела)

- **Запуск по расписанию 07:00 МСК** (off-peak). Директива «С4» исполнена ранее как **ORCH4**
  (5 коммитов) и переопределена **ORCH5** (9 коммитов). HEAD `3b2c219d`, 16 коммитов после `fbbae9c0`.
- **Дерево:** 122 dirty — **все untracked**, modified = 0. Правка владельца в `decks_screen.dart`
  уже в коммите `e085affe`, значение alpha **1,2 % сохранено** (`app_tokens.dart:518`).
- **Расход:** генерация ¥6.4508 + Judge ¥1.1970 = **≈¥7.65**; до стоп-линии ¥11 — остаток **¥3.35**.
- **Закрыто:** UICE-ядро+preflight+direct extraction (§Ц1–Ц3), проверки (§Ц6). Two-phase — код есть,
  `enabled=false` (A6 fail, D-029).
- **Открыто:** A6(G1) двухфазным стеком; UI «Что я понял» (Ц5); S6–S12 как eval; W5.1–W5.3; W4.
- **Решение:** вариант A (two-phase как есть) отклонён приоритетом «качество > цена»; прод — B;
  следующий рычаг — **C = W4 «план → наливка»** (`orch5/W3-DECISION.md` §6).
- Полная сверка: `S4-RECALL.md`. Live в этой сессии: ¥0.00.

---

## Сессия 3 (2026-12-10, вечер) — кратко
- **UI B1–B3 в проде:** счётчик ленты (FeedIndexBadge, TextPainter-высота, tabular figures), dark-хардкоды убраны + контраст границ/карточек, генеративные обложки колод и ауры шапок. Тесты/скриншоты: `results/S3-UI-B123.md`, `test/widget/review/screenshots/`.
- **Генерация A1+A2+A3 (эксперимент):** live S0 ¥0.1348 (−50.5 %), S1 ¥0.0532 (−69.7 %), S2 ¥0.0688 (−72.8 %); accepted 50/50, 30/30, 29/30. **A6 fail:** G1 по 2 концепта в каждом сценарии (S0-06/08, S1-01/12, S2-03/09); S2 coverage +10.5 п.п., S1 −5 п.п., дубли S1 7→0.
- **Прод-дефолт:** v13 + reasoning включён + hybridReasoning=false + includeAlreadyCreated=false + unitPacking=null; A3 critic-v3 (окно+фолбэк, rejected-only) с skip=false; R3-2, DoD-4/R8, UI B1–B3.
- **Итог:** экономия ≥50 % достигнута, но гейт A6 не пройден → по правилу качества дефолты не включены. Отчёт: `SESSION3_FINAL_REPORT.md`.
- Live-расход дня ≈ ¥3.99 из ¥13; analyze 0; 208 целевых тестов (`.dsh-orch3-s3-P6-*`); коммитов нет.

---

# ORCH3_STATE — состояние (сессия 2, финал)

**Обновлено:** 2026-12-10 20:20 Europe/Moscow
**Проект:** TEZO (Flutter 3.47.9 / Dart 3.13.7 через fvm), `C:\Users\piotr\OneDrive\Desktop\CardFlow`
**Ветка:** `main`, HEAD `fbbae9c0`. Коммитов нет. Live-расход: **¥2.613 из ¥13** (361 вызов в `live_cost.jsonl`), все прогоны off-peak.
**Ключ:** найден в **User-окружении** (`DEEPSEEK_API_KEY`, present), передаётся только дочерним процессам. B-1 закрыт.

## 0. ТАБЛО (live, off-peak; peak = ×2)

| Шаг | S0 ¥ off / peak | S1 ¥/карт. | S2 вызовов | S2 ¥/карт. | S0 время, с | 1-я карточка, с | hit % (S0) | A6 |
|---|---|---|---|---|---|---|---|---|
| baseline (LIVE 10.12) | 0.2725 / 0.5450 | 0.005851 | **55** | 0.009035 | 204.4 | 98.2 | 93.0 | эталон |
| эксперимент R1+R2+R3-1 (LIVE) | **0.0939 / 0.1878** | **0.002206** | **9** | **0.002163** | **120.9** | **17.7** | 64.8¹ | **FAIL** |
| **прод-финал (после отката, LIVE)** | ≈ 0.27 (S0 не перемерялся) | 0.1577 (S1, −10.2 %) | **51** (−7.3 %) | 0.0083 (−11.4 %) | S1 171 / S2 150 | S1 154.9 / S2 58.8 | 95–97 | baseline-эталон |
| Цель обязательная | ≤0.15 / ≤0.30 | −50 % | ≤20 | −50 % | −40 % | −50 % | — | пройден |
| Цель | ≤0.10 / ≤0.20 | −65 % | ≤12 | −65 % | −60 % | — | — | охват +10 п.п., win ≥60 % |

¹ 44.2 % — первый прогон после смены промпта (кэш остыл), 85.4 % — второй; средневзвешенно 64.8 %.

**Экспериментальный стек (измерен, НЕ включён):** S0 0.0939 (−65.5 %), S1 0.002206/карт (−62.3 %), S2 9 вызовов (−83.6 %) и 0.002163/карт (−76.1 %), S0 wall 120.9 с (−40.8 %), 1-я карточка 17.7 с (−82 %).
**Прод-финал:** R3-1 (reasoning off), R1 (gen-ru-v14) и R2 (упаковка) **сняты с прод-дефолта** по правилу «рычаг, проваливший A6, удаляется»; включены только качественно-нейтральные R3-2 (`max_tokens`) и DoD-4/R8 (цена ¥ / подсказка о тарифе). Контрольный live на финальном дереве (label `prod_final`): S1 ¥0.1577 (−10.2 %), 5 вызовов; S2 ¥0.2243 (−11.4 %), 51 вызов, 27/30; скорость в пределах разброса (S1 171 с/154.9 с — единичный прогон с включённым reasoning).

## 1. A6 — гейт качества (3 слепых Judge × 3 сценария, протокол `results/S2-A6-protocol.md`)

| Сценарий | Coverage B→C | Δ п.п. | Win | G1 (потеря концептов) | Дубли | Trivia | Вердикт |
|---|---|---|---|---|---|---|---|
| S0 | 25 % → 25 % | 0 | 0.80 | 0 | 3 vs 1 (+2 = порог) | **7 vs 2** | rework (G6) |
| S1 | 55 % → 55 % | 0 | 0.66 | **3** (S1-01 определение, S1-12 цикл Кальвина, S1-15 C4) | **7 vs 2** | 0 | fail_regression |
| S2 | 47.4 % → 52.6 % | +5.3 | 0.59 | **3** (S2-03/05/09) | 0 | **6 vs 2** | fail_regression |

Промежуточные итерации промпта (v14.0 → v14.1 breadth → v14.2 selection → v14.3 dedup): S1 coverage −25 → −25 → +5 → 0 п.п.; G1 сократился с 7 до 3 концептов, но порог не пройден. Отдельные изоляции: reasoning off на v13 (S0) — coverage −5 п.п., G1 1 концепт; v14 + thinking ON (S1) — coverage −25 п.п. → **деградация вызвана прежде всего сжатием промпта**, а не только reasoning.
Артефакты: `quality/ab/{final,s2_r1r2b,s2_v142,isolate_thinkoff,isolate_s1_thinkon}/S2-A6-*.json`, `quality/ab/aggregate.py`.

## 2. Судьба рычагов

| Рычаг | Статус | Доказательство |
|---|---|---|
| **R3-1** reasoning off | **снят с прод-дефолта** (код сохранён как шов) | A6 S0/S1/S2 fail; изоляция S0 −5 п.п. |
| **R3-2** max_tokens/ретрай | **включён по умолчанию** | 10,3 % обрывов → формула с floor 4500 при reasoning on, кламп по лимиту аккаунта; тесты 27 + live |
| **R1** gen-ru-v14 | **снят с прод-дефолта** (v14/docs/тесты сохранены) | A6 S1 coverage −25 п.п.; промпт переработан 3 раза, порог не пройден |
| **R2** упаковка юнитов | **снят с прод-дефолта** (`unitPacking: null`), код жив | offline S2 125→51 (критик 41), live 55→11; A6 S2 guards fail |
| **DoD-4** цена ¥/cache/время в отчёте | **включено** | `deepseek_pricing.dart`, строка «Цена запросов карточек: ¥…; кэш…; время…» в technical-отчёте; 27 тестов |
| **R8** подсказка о тарифе | **включено** | баннер в пик до старта, `clockProvider`, 2 строки ARB, 5 widget-тестов |
| R3-3 компактный выход | **не сделан** (план §5 `S2-R3-plan.md`) | приоритет отдан гейту A6 |
| R4/R5/R6 | **не сделаны** (планы `S2-R4-R6-plan.md`) | главный эффект R4-b (резерв вывода) поглощён R3-2 |
| R7 скорость | **не сделан** как код; фактическое ускорение дал R2 (−80 % wall) | план `S2-R7-R8-plan.md` |

## 3. Почему сессия не закрыла DoD

Обязательные колонки стоимости/скорости **достигнуты** экспериментальным стеком (S0 −65.5 %, S1 −62.3 %, S2 −83.6 % вызовов, S2 −76 % ¥/карт, 1-я карточка −82 %). Колонка **«гейт A6»** — не достигнута: реальные карточки теряют 3–7 ключевых концептов и дают на 4–5 trivia/дублей больше baseline. По правилу брифа качество нельзя приносить в жертву цене, поэтому дефолты возвращены к baseline. Граница «без потери качества» — **baseline + R3-2**: стоимость не снижена; следующий шаг — A6-управляемая доработка промпта/риск-режима (не откат).

## 4. Изменённые артефакты (ключевое)

`lib/`: `reasoning_mode.dart` (новый), `deepseek_pricing.dart` (новый), `generation_peak_tariff_hint.dart` (новый), `unit_pack.dart` (новый), `packed_unit_cards_generator.dart` (новый), `system_prompt.dart` (v14-артефакт, прод v13), `provider_account.dart`, `provider_preset.dart`, `generation_result.dart`, `generation_planning_config.dart`, `generation_report.dart`, `cards_part_generator.dart`, `card_generation_service.dart`, `generation_p_path.dart`, `generation_prompt.dart`, `generation_request.dart`, `provenance_stage.dart`, `unit_cards_generator.dart`, адаптеры/HTTP-стадии, `generation_preview_screen.dart`, `generation_screen.dart`, `app_providers.dart`, l10n (3).
`test/`: 8 новых файлов + правки дефолтных проверок (полный список — `S2-REVERT.md`, `S2-R312.md`, `S2-R1-impl.md`, `S2-R2-impl.md`, `S2-DOD4-R8.md`).
`docs/`: `prompts/gen-ru-v14.txt` (новый), `generation-planning.md`.
`tool/orch3/cost_bench/*`: `CB_PACK*`, `unit_ids/pack_size` в стенде.
Оркестрация: `tools/run_live.ps1` (новый), `live_cost.jsonl`, `quality/**`, `results/S2-*.md`, `results/*-review.md`.

## 5. Блокеры/риски

| # | Что | Статус |
|---|---|---|
| B-10 | S0 с пожеланием «Только Работа №5» live **нестабилен**: router иногда отвечает `wishesAmbiguous` (2 из 3 попыток), хотя один раз нашёл 8 из 37 юнитов | открыт (продуктовый, вне рычагов) |
| B-11 | A6: 3 Judge одной модели, разброс baseline coverage 50–60 %, dup 1–4; нужен 4-й Judge/человеческий эталон при пограничных вердиктах | открыт |
| B-12 | DoD-4: цена считается только по запросам карточек (`tokensByStage`), критик/классификатор изображений не входят (≈1,6–10 % live-счёта); ярлык честно назван «Цена запросов карточек» | известное ограничение |
| B-13 | Прод-дефолт v13 разбросан по 4 точкам + алиас; тесты держат | закрыт тестами |

## 6. Журнал сессии 2

| Время | Событие |
|---|---|
| 15:57 | ключ найден (User env), live 200 OK; P-путь смоук 5/5 ¥0.031 |
| 16:00–16:15 | R0 live-baseline: S0 0.2402/0.3048, S1 0.1755, S2 0.2530 (55 вызовов) |
| 16:19 | R3-0: thinking off patch → reasoning=0, S0 0.1111, 1-я карточка 29.1 с |
| 16:20–17:09 | внедрены R3-1, R3-2, R1, R2 (TDD, 1831 + 333 теста, analyze 0) |
| 17:10–17:14 | контроль: S0 0.1124/14, S1 0.0872/13, S2 0.0783/11 |
| 17:20–19:55 | A6 (3×Judge × 4 итерации), изоляции reasoning/prompt, 3 переработки v14, DoD-4/R8 |
| 19:24–19:30 | финальные live: S0 0.1057/0.0820, S1 0.0662, S2 0.0649 |
| 20:05 | A6-финал: guards fail → откат R1/R3-1/R2 на baseline-дефолты, R3-2/DoD-4/R8 остаются |
