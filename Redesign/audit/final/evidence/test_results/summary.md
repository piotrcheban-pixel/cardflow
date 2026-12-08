# Продуктовые проверки на HEAD c00a46b (2026-12-04, сессия аудита)

| Проверка | Команда | Результат | Лог |
|---|---|---|---|
| Полный тестовый прогон (без golden/live) | fvm flutter test --no-pub --exclude-tags golden,live | 3803 passed + 1 skipped, exit 0 | full_test.log |
| Анализатор | fvm flutter analyze --no-pub | No issues found! (112.7 s) | analyze.log |
| Формат (без записи) | fvm dart format --output=none --set-exit-if-changed lib test integration_test | 0 changed (887 files) | format_check.log |
| Golden | — | не запускались (тег golden исключён по политике проекта) | — |
| Live | — | не запускались (нужен CARDFLOW_LIVE_TESTS=1 и ключ) | — |
| Покрытие | — | не перепроверялось; последняя запись 90,6 % (REDESIGN-04) | — |

Полный лог содержит одно предупреждение `tap() ... outside the bounds
800×600` в `study_modes_test.dart` — оно зафиксировано как доказательство
CF-18 (CTA результатов ниже сгиба) и сохранено в evidence/logs/.
