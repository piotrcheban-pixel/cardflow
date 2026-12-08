# ORCHESTRATOR_TASK_BOARD — TEZO

Легенда статусов: `todo` · `doing` · `verify` · `done` · `blocked`.
Каждая задача закрывается только при наличии фактически выполненной проверки.

| ID | Приоритет | Задача | Зависит от | Затронутые файлы (план) | DoD | Статус |
|---|---|---|---|---|---|---|
| P0-AUDIT | P0 | P0-аудит GH-01…GH-04 по коду, доказательства `file:line` | — | `orchestration/audit/GH-0*_AUDIT.md` | 4 отчёта + карта блокеров | **done** |
| GH-01 | P0 | Feed: лист «Читать целиком» показывает только текущую сторону; изображение не перекрывает вопрос; независимые состояния; рейка вне карточки | P0-AUDIT | `lib/ui/review/feed/feed_card_view.dart`, `feed_reader_sheet.dart`, `feed_theme.dart`, `feed_session_screen.dart`, `test/widget/review/feed_*` | RED падал (5), GREEN 14, feed-регрессия 81 passed, analyze 0 | **done** |
| GH-02 | P0 | Exact Quantity: долг как долг, добор до нуля, честная причина недобора, диалог недобора оживлён | GH-01 | `round_loop.dart`, `generation_p_path.dart`, `generation_run.dart`, `generation_ledger.dart`, `generation_preview_screen.dart`, тесты | «50 → ровно 50» (4 волны), honest roundsExhausted, 1533 gen-теста + 335 integration/widget зелёные | **done** |
| GH-04 | P0 | Multimodal: documentImages в P-путь (каталог + image-части), разрешение `image_id`, кросс-документный источник изображений | GH-02 | `generation_p_path.dart`, `unit_cards_generator.dart`, `cards_part_generator.dart`, `unit_document_images.dart`, тесты | DOCX/PDF схема → каталог → `image_id` → байты; секционная привязка; orphan-картинки; prompt-only/scan; resume-каталог; 6+6 тестов | **done** |
| GH-03 | P0 | Exact Extraction: детерминированное извлечение Q&A, сопоставление, дословность, provenance | GH-04 | `lib/domain/generation/extraction/*`, точка входа в `generation_p_path.dart`, ARB | «вопросы в начале/ответы в конце» → дословные пары; scope по работе; 0 LLM-вызовов; 16 unit + 5 integration | **done** |
| REG-01 | P0 | Полная регрессия после GH-01…GH-04 | GH-01…04 | — | analyze 0, **4956 passed / 1 skipped**, format 0 | **done** |
| AND-01 | P0 | Android release build + runtime-проверка | REG-01 | — | APK 109 184 313 B (06:55), запуск/данные/лента/лист; Generation Harness на runner-уровне (scripted) — 50/50, extraction 0 вызовов, image_id→байты, cross-doc→байты; UI prompt-only 50→импорт 50; UI extraction — widget (0 вызовов) и DOCX image — widget (байты + CardImageView); API 24–37 (14 уровней) — запуск/данные/edge-to-edge/Feed; реальная модель, физическое устройство — нет | **partial** |
| REV-01 | P0 | Независимый аудит реализации | REG-01 | — | 3 раунда; финальный нашёл majors G3-1/G4-1/G4-2 — исправлены; остались minors; отчёты в `orchestration/review/` | **done** |
| AND-02 | P0 | Live-генерация на Android с реальной моделью | AND-01 | — | нужен ключ/бюджет владельца; scripted-прогон уже зелёный | todo |
| REL-01 | P0 | `TEZO_RELEASE_CANDIDATE_REPORT.md` + статус гейтов | все | корень | Отчёт создан; статус **NOT READY** (Gate 2/5 partial) | **done** |
| REL-02 | P0 | Release keystore + подпись APK | REL-01 | android | Нужен keystore владельца; текущий APK debug-signed (L307) | todo |

## Незакрытые риски

- Изменения в `generation_p_path.dart` затрагивают GH-02/GH-04/GH-03 — выполнять последовательно, не параллельно.
- `card_image_parity_test` фиксирует «фото ленты ≥110 % классики»; GH-01 меняет приоритет читаемости вопроса. Тест должен быть заменён инвариантом «фото ≥ N px И вопросу ≥ M строк» с сохранением покрытия.
- Android runtime может быть недоступен в среде — тогда Gate 5 = blocked, итог `NOT READY`.
