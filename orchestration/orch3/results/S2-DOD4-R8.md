# S2 · DoD-4 + R8 — реальная цена прогона в ¥ и подсказка о пиковом тарифе

**Задача:** ORCH3, сессия 2 (TEZO, Flutter). Одна правка — два связанных прод-среза:
1. **DoD-4** — в техническом отчёте генерации видно **реальную цену прогона в ¥**
   (по фактическому `usage`), cache-hit и время;
2. **R8** — до старта генерации видно предупреждение, что сейчас **пиковый тариф
   DeepSeek (цена ×2)**, и локальное время начала дешёвого тарифа.

Коммитов нет (общее дерево ORCH3). Полный `flutter test` не запускался.

---

## 1. Файлы и строки

### Домен: прайс и расписание

| Файл | Что |
|---|---|
| `lib/domain/generation/deepseek_pricing.dart` **новый** | `TokenPriceCny` (:27), `enum DeepSeekTariff` (:67) с `isPeak`, `DeepSeekPriceTable` (:83), `kDeepSeekFlashPriceTable` (:105), `kDeepSeekV4ProPriceTable` (:119), `isDeepSeekAccount` (:130), `deepSeekPriceTableFor` (:140), `DeepSeekPricing` (:153) с `tariffAt` (:173) и `nextOffPeakStart` (:194), `DeepSeekCostEstimate` (:222), `estimateCostCny` (:285) |
| `lib/domain/generation/generation_report.dart` | nullable-поля `costCny` (:420), `promptTokens` (:423), `cacheHitTokens` (:426), `cacheMissTokens` (:429), производная `cacheHitPercent` (:433). Существующие поля/семантика не менялись |

### Production-путь (P-путь)

| Файл | Что |
|---|---|
| `lib/api/generation/cards_part_generator.dart:245` | `addUsage` теперь складывает и `cacheHitTokens`/`cacheMissTokens` (раньше они **терялись** при агрегации — цена была бы всегда `null`). Неизвестное слагаемое по-прежнему даёт `null`, а не 0 |
| `lib/api/generation/cards_batch_engine.dart:481` | то же для накопителя `CardsBatchRun.usage` (консистентность агрегаторов) |
| `lib/api/generation/generation_p_path.dart:1969-1982` | при сборке отчёта: `tokensByStage` → `estimateCostCny` (тариф по `startedAt`, прайс модели аккаунта); цена берётся только при подтверждённом прайсе, счётчики токенов — всегда |
| `lib/api/generation/generation_p_path.dart:2012-2015` | `costCny`/`promptTokens`/`cacheHitTokens`/`cacheMissTokens` в `GenerationReport` |

### UI

| Файл | Что |
|---|---|
| `lib/ui/generation/generation_preview_screen.dart:1902-1914` | строка технического отчёта (`key = generation-preview-report-cost`): цена ¥ с 4 знаками, cache-hit %, время прогона; только при `showTechnical && report.costCny != null` |
| `lib/ui/generation/generation_preview_screen.dart:1973` | формат времени прогона `0:03` / `1:02:03` (не зависит от локали) |
| `lib/ui/generation/generation_peak_tariff_hint.dart` **новый** | `GenerationPeakTariffHint` (:23): в пик — баннер с `key = generation-peak-tariff`; в off-peak/выходные — `SizedBox.shrink()` (ключа нет) |
| `lib/ui/generation/generation_screen.dart:1444-1458` | вставка подсказки в нижнюю панель **над кнопкой «Сгенерировать»**: только до старта, только при DeepSeek-аккаунте, только когда запуск возможен |
| `lib/ui/state/app_providers.dart:195` | `clockProvider` (`Provider<Clock>` → `SystemClock`): единственный источник «сейчас» для подсказки; `DateTime.now()` в новом UI-коде нет, таймеров нет |
| `lib/l10n/app_ru.arb:1158` | `generationPeakTariffHint` — «Сейчас пиковый тариф {provider}: цена ×2. Дешевле — с {time} по местному времени.» |
| `lib/l10n/app_ru.arb:1575` | `generationReportCost` — «Цена прогона: ¥{cost}; кэш промпта: {cache} %; время: {duration}» |
| `lib/l10n/app_ru.arb:1590` | `generationReportCacheUnknown` — «нет данных» (вход 0 токенов: 0 из 0 — не доля) |
| `lib/l10n/app_localizations*.dart` | перегенерированы `fvm flutter gen-l10n` |

Латиницы в ARB нет: имя провайдера в подсказку подставляется **из данных аккаунта**
(`ProviderAccount.label`), а не литералом. Guard `test/guards/ru_strings_test.dart`
(`DeepSeek` не в allow-list) остаётся зелёным.

---

## 2. Как считается цена

```
costCny = (cacheHit × price.hit + cacheMiss × price.miss + completion × price.out) / 1_000_000
```

Цены официальные (¥ за 1M токенов; `orchestration/orch3/baseline/pricing_notes.md`):

| модель | категория | off-peak | peak |
|---|---|---|---|
| `deepseek-flash` | input cache hit / miss / output | 0.02 / 1.00 / 4.00 | 0.04 / 2.00 / 8.00 |
| `deepseek-v4-pro` | input cache hit / miss / output | 0.15 / 4.50 / 13.50 | 0.30 / 9.00 / 27.00 |

- **Пик:** Beijing (UTC+8), Mon–Fri **09:00–12:00** и **14:00–18:00**; границы
  полуинтервальные (`09:00` — пик, `12:00` — уже off-peak), выходные — off-peak.
  Момент переводится в Beijing через `instant.toUtc() + 8h`, поэтому часовой пояс
  пользователя на решение не влияет.
- **Тариф прогона** — на момент `startedAt` (у отчёта нет отметок времени отдельных
  запросов). Прогон, пересекающий границу окна, считается по тарифу старта — известное
  ограничение, отмечено в doc-комментарии.
- **hit/miss раздельно.** Split берётся из `TokenUsage.cacheHitTokens`/`cacheMissTokens`;
  недостающая половина выводится из `promptTokens`, только если результат неотрицателен.
  Нет split — цена `null` (не 0): «неизвестно» и «бесплатно» — разные ответы.
- **reasoning** входит в `completionTokens` и оплачивается по цене ответа — отдельно
  не суммируется (иначе двойной счёт).
- **Известные нулевые токены** дают честный `¥0`; **пустой/частичный `usage`** — `null`.
- **Чужие провайдеры:** цена не считается (прайса DeepSeek для них нет), но
  cache-hit/токены в отчёте остаются фактами. Прайс применяется только к аккаунтам
  DeepSeek (`presetId == deepseek` или адрес каталога) с подтверждённой моделью
  (`deepseek-flash`, `deepseek-v4-pro`); legacy-имена `deepseek-chat`/`deepseek-reasoner`
  цены не получают — официальной таблицы для них в сверенных источниках нет.
- **Время прогона** — `GenerationReport.duration` (не менялось), формат `м:сс`.
- **cache-hit %** — `hit / (hit + miss) × 100`, округление до целого.

---

## 3. R8: когда подсказка видна

Условия одновременно: `!_generating`, `canGenerate` (есть материал/тема),
аккаунт — DeepSeek, `tariffAt(now).isPeak`. В off-peak и на выходных подсказки нет
(пустая плашка не остаётся). Время — `nextOffPeakStart(now)` в **локальном** поясе,
`HH:mm`; в пик это 12:00 или 18:00 Beijing. Повторного расчёта по таймеру нет
(AGENTS: постоянных анимаций/таймеров нет) — подсказка обновится на следующем
rebuild; экран, открытый через границу окна, может показывать устаревшее состояние
до следующей перерисовки.

---

## 4. Тесты

Добавлены/расширены (все зелёные на текущем дереве):

| Тест | Что проверяет |
|---|---|
| `test/unit/domain/generation/deepseek_pricing_test.dart` (22) | границы 08:59/09:00/11:59/12:00/13:59/14:00/17:59/18:00 Beijing, выходные, локальное представление; `nextOffPeakStart` (12:00/18:00, пятница, off-peak → «сейчас»); цена off/peak flash, сумма по этапам, вывод miss/hit из prompt, v4-pro, неизвестный split/output/пустой список, нулевые токены, gating по аккаунту/модели/адресу |
| `test/unit/domain/generation/generation_report_cost_test.dart` (5) | по умолчанию `costCny == null`; `cacheHitPercent` 75/40/33 %, 0/0 → `null`; счётчики без цены |
| `test/integration/generation_p_path_timing_test.dart:70` (2 всего) | P-путь: `report.costCny` равен пересчёту из фактического `tokensByStage` (off-peak flash), cache-hit/miss/prompt доехали из `usage` |
| `test/widget/generation/generation_preview_report_test.dart:393,421,442` (11 всего) | техническая строка `¥0.0123 · 75 % · 0:03`; скрыта в пользовательском виде; нет цены — нет строки |
| `test/widget/generation/generation_peak_tariff_hint_test.dart` (5) | фейковые часы (`clockProvider`): пик → баннер и локальное время (оба окна), off-peak → нет, суббота → нет, OpenAI-аккаунт в пик → нет |
| `test/guards/ru_strings_test.dart`, `test/guards/architecture_test.dart` | нет латиницы вне allow-list, нет `Text('…')` в `lib/ui`, домен без Flutter |

Команды (FVM):

```
fvm dart format <изменённые файлы>                  → 0 изменений после первой правки
fvm flutter gen-l10n                                → ok
fvm flutter analyze --no-pub                        → No issues found!
fvm flutter test test/unit/domain/generation/deepseek_pricing_test.dart \
  test/unit/domain/generation/generation_report_cost_test.dart      → All tests passed! (27)
fvm flutter test test/integration/generation_p_path_timing_test.dart → All tests passed! (2)
fvm flutter test test/widget/generation/generation_preview_report_test.dart → (11)
fvm flutter test test/widget/generation/generation_peak_tariff_hint_test.dart → (5)
fvm flutter test test/guards/ru_strings_test.dart test/guards/architecture_test.dart → (18)
fvm flutter test <6 экранов генерации: screen/bottom-panel/redesign30/order_batches/
  resume_banner/entry>                               → All tests passed! (69)
fvm flutter test <report/units/quality/outcome/metrics/summary/replenish/
  cards_part_max_tokens>                            → All tests passed! (55)
fvm flutter test <p_path/path_injection/path_wiring/path_pack> → 10 passed, 4 skipped (TEZO_BENCH)
```

`test/live`, `tool/orch3`, `test/integration/generation_p_path_injection_test.dart`
(стенд) не изменялись. Полный `flutter test` не запускался по требованию брифа.

---

## 5. Риски и ограничения

1. **Граница тарифного окна.** Цена считается по тарифу на `startedAt`; прогон,
   пересекающий 12:00/18:00 Beijing, будет посчитан целиком по стартовому тарифу.
   Разбиения по запросам в отчёте нет — точнее можно только с отметками времени
   каждого запроса.
2. **Праздники КНР не моделируются.** Расписание знает только Mon–Fri; в праздничные
   дни расчёт покажет пиковый тариф, хотя провайдер возьмёт off-peak (официальный
   календарь в приложение не заводился — сознательно).
3. **Не вся стоимость счёта.** `GenerationReport.tokensByStage` в P-пути агрегирует
   расход **запросов карточек**; расход критика (P6) и LLM-классификатора изображений
   (P8.1) в отчёт не попадает (так было и до среза). Показанная цена = price(tokens
   карточек), а не полный счёт аккаунта. Для полной цены нужен отдельный срез
   агрегации по всем HTTP-вызовам.
4. **`null` вместо нуля.** Если провайдер не сообщил cache-hit/miss (или модель —
   legacy-имя без подтверждённого прайса), строка цены не показывается вовсе. Это
   осознанно: «¥0.0000» вводил бы в заблуждение.
5. **Только технический вид.** Строка цены видна при `showTechnical` (debug/profile,
   `generationTechnicalUiProvider`); в release её нет по ADR-090. DoD-4 проверяется
   в debug-сборке/на стенде.
6. **Чужие провайдеры.** Для OpenAI/Gemini/… ¥-прайс DeepSeek не подставляется:
   `costCny == null`, cache-токены при этом остаются фактами отчёта.
7. **Подсказка без таймера.** Баннер пересчитывается только на rebuild; если экран
   оставить открытым через 12:00/18:00, он может показать устаревшее «сейчас пик» до
   следующего взаимодействия (AGENTS запрещает постоянные таймеры).
8. **D-005 изменён осознанно.** В `lib/` появились цены (¥/1M) — иначе DoD-4
   невыполним; UI-настроек цен нет, прайс доменный и только для DeepSeek-моделей.
   Для `deepseek-v4-pro` таблица тоже добавлена (тот же источник), но production
   по умолчанию использует `deepseek-flash`.
9. **Агрегатор cache-токенов.** `CardsPartGenerator.addUsage`/`CardsBatchEngine._addUsage`
   теперь складывают cache поля; если часть вызовов их не сообщила — сумма `null`
   (не «частичная цена»), и строка цены скрывается. Это честнее, но означает, что
   один ответ без `usage` обнуляет цену всего прогона.
10. **Проверка на живом стенде** (DeepSeek API) в этом срезе не выполнялась: ключа
    в сессии нет, live-тесты по правилам репозитория пропускаются. Цена сверена
    арифметикой с `pricing_notes.md` и P-путь-тестом на фактическом `usage`.
