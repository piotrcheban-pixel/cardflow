# CF-22 · evidence

Итог этапа CF-22 (короткое содержимое Classic) — реальные Flutter-рендеры и
измерения «до/после».

| Файл | Что |
|---|---|
| `before/`, `after/` | 20 + 20 PNG, DPR 2 (телефоны) / 1 (десктоп) |
| `shots-before.log`, `shots-after.log` | `GEO|…` строки harness-а + статус прогона |
| `geometry-before-after.tsv` | сводка: сцена, область, содержимое, зазор сверху/снизу, прокрутка |
| `parity-hashes.tsv` | сценарии, которые не должны меняться: `expected` / `bytes` |
| `red.log`, `green.log` | RED (7 failed / 5 passed) и GREEN (12/12) нового контракта |
| `baseline-classic-practice-tests.log` | baseline до правок — 55/55 |
| `regression-targeted.log` | review/cards/study/feed — 512/512 |
| `full-test.txt` | полный прогон — 4092 passed + 1 skipped |
| `analyze.txt`, `format-check.txt` | analyze 0; format 922 файла, 0 changed |
| `git-head*.txt`, `git-status-*.txt` | контрольная точка (без коммитов/stash/reset) |

Ключевые числа (реальные рендеры, 390×844): зазор сверху короткого вопроса
**182.0 → 32.0 px**, ответ **150.0 → 32.0 px**; длинный вопрос/ответ, карточка
с изображением и Practice — **байт-в-байт** «до/после» (8/8 стабильных
сценариев). Отчёт — `../../CF22_IMPLEMENTATION_REPORT.md`.
