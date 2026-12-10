# S4-DOD4 — техотчёт цены/кэша/времени (Сессия 4)

Формат Сессий 2–3: только фактические `usage` DeepSeek (off-peak), раздельно hit/miss/out.
Стадия изображений в R0 и two-phase **отключена** для чистоты текстового сравнения; baseline Сессии 2 включал изображения.

## R0 (v13, reasoning providerDefault, images off)

| Сценарий | ¥ | ¥/карт. (requested) | Вызовов | Wall, с | 1-я карточка, с | hit % | cache hit / miss / out |
|---|---:|---:|---:|---:|---:|---:|---:|
| S0 work5 (50) | 0.2296 | 0.004592 | 35 | 95.0 | 59.5 | 86.0 | см. summary |
| S1 bio (30) | 0.1639 | 0.005463 | 7 | 122.0 | 106.1 | 84.8 | см. summary |
| S2 lab (30) | 0.2427 | 0.008090 | 72 | 106.3 | 53.3 | 94.5 | см. summary |

## Two-phase final (v13, reasoning off база + repair ×4, `<already_created>`, images off)

| Сценарий | ¥ | ¥/карт. | Вызовов | Repair target/accepted | Wall, с | 1-я карточка, с | hit % |
|---|---:|---:|---:|---:|---:|---:|---:|
| S0 work5 (50) | 0.1163 | 0.002326 | 38 | 4 / 2 | 62.1 | 15.3 | 86.7 |
| S1 bio (30) | 0.0723 | 0.002410 | 12 | 4 / 3 | 50.7 | 21.9 | 88.3 |
| S2 lab (30) | 0.0932 | 0.003107 | 47 | 4 / 2 | 51.3 | 22.4 | 97.3 |

**Тариф:** off-peak; peak = ×2 по правилу DeepSeek (пн–пт 09–12/14–18 Beijing).
**Границы:** цена Judge ≈¥0.66 — оценка (deepseek-chat, usage из out.json), не биллинг-факт; `live_cost.jsonl` содержит только генерационные вызовы; Judge-usage — `live_cost_judges.json`.
**Кэш:** hit% из `usage.prompt_cache_hit_tokens / prompt_tokens`; R0 S0 86 %, two-phase 86.7 % — стабильность промпт-префикса не сломана `<rules>` (в этих прогонах он пуст).
