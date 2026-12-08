# CF-40 — артефакты «до/после» и данные

Сценарии: замена изображения вопроса карточки 1, удаление изображения вопроса
карточки 1, замена изображения ответа карточки 1. В каждом — три карточки
(A/B/C) с контрастными PNG; целевая — **B** (индекс 1).

| Путь | Что внутри |
|---|---|
| `before/<scenario>/after_action.png` | реальный Flutter-рендер дефекта (действие у B меняет A) |
| `after/<scenario>/after_action.png` | рендер после исправления (меняется B) |
| `<phase>/<scenario>/payload.txt` | какие изображения ушли в `GenerationCardStore` по карточкам |
| `contact_sheet_*.png` | before | after рядом |

`before` снят тем же harness (`tool/cf40/shots_test.dart`) после временного
локального восстановления старой проводки в
`lib/ui/generation/generation_preview_screen.dart`; после съёмки файл
восстановлен из снимка, SHA-256 до/после совпал
(`34CFDE4E…A2AAB48`), regression-набор прогнан заново — GREEN.

## Evidence

- `evidence/RED_widget.log` — RED-прогон (14 failed / 5 passed; 19 сценариев).
- `evidence/GREEN_widget.log` — GREEN widget-набор (20 passed).
- `evidence/GREEN_persistence.log` — Drift + MediaStore + переоткрытие БД (3).
- `evidence/TARGETED_generation_cards.log` — связанные generation/cards (292).
- `evidence/FULL_TEST_final.log` — полный прогон (4358 passed + 4 skipped).
- `evidence/ANALYZE.txt`, `evidence/FORMAT.txt`, `evidence/GIT_STATE.txt`,
  `evidence/GIT_STATUS_FULL.txt`.

Подробности — `Redesign/audit/final/CF40_IMAGE_TARGET_FIX.md`.
