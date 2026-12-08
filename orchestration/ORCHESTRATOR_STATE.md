# ORCHESTRATOR_STATE — TEZO (активное состояние)

**Обновлено:** 2026-12-08 01:0x Europe/Moscow (сессия оркестратора, старт 2026-12-07 22:09)
**Ветка:** `main` · **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098` (2026-12-03)
**Рабочее дерево:** 855 изменённых tracked, 4228 untracked, 1 deleted, 0 staged. Всё — данные владельца, неприкосновенны. Коммитов/push нет и не будет без отдельного разрешения.

## 1. Базовая проверка (фактически выполнена в этой сессии)

| Проверка | Команда | Результат |
|---|---|---|
| Анализатор | `fvm flutter analyze --no-pub` | **0 issues** (171.8 s), лог `.dsh-orch-baseline-analyze.log` |
| Полный тест | `fvm flutter test --no-pub --exclude-tags golden,live` | **4890 passed, 1 skipped, 0 failed** (exit 0), лог `.dsh-orch-baseline-test.log` |

Полный список изменённых файлов — `orchestration/git-baseline-2026-12-07.txt`.

## 2. Достоверная картина блокеров (P0-аудит, только чтение кода)

Подробные отчёты с `file:line`:
`orchestration/audit/GH-01_AUDIT.md`, `GH-02_AUDIT.md`, `GH-03_AUDIT.md`, `GH-04_AUDIT.md`.

- **GH-01 Feed UI — подтверждён.** `showFeedReader` не знает сторону: лист всегда рисует вопрос подписью и ответ `revealed: true` (`feed_reader_sheet.dart:52-81`), оба колбэка одинаковы (`feed/card_card_view.dart:181,197`). Медиа-раскладка: фото 74 % высоты + независимый минимум панели 130 px → текст вопроса 2 строки (77 px), с кнопкой — 1 строка (33 px), поверх градиент 64 px (`feed_card_view.dart:424-447,568,771-791`; `feed_theme.dart:154-165`). При H<330 панель накрывает фото. Рейка поверх карточки при ширине ≥600.
- **GH-02 Exact Quantity — подтверждён.** Заказ не ведётся как долг: `maxRounds = 2` (`round_loop.dart:280`), добор второй волны ≤ 80 % (`:352-374`, тест фиксирует 40 при остатке 50), «сухой» юнит с частичной выдачей не перераспределяет квоту (`:1244-1288`), причины подменяются на `exhaustedMaterial` (`generation_p_path.dart:1454-1461`), `GenerationRunResult` не несёт `plan` → диалог недобора недостижим (`generation_run.dart:463`). Отчёт `GH-02_AUDIT.md`.
- **GH-03 Exact Extraction — подтверждён.** Намерения «извлечь дословно» нет: роутер выбирает только юниты (`intent_resolver.dart`), production-промпт `gen-ru-v13` Правилом 12 запрещает копировать вопрос (`system_prompt.dart:574-576`), вопросы и ответы — разные юниты, сопоставления нет. Отчёт `GH-03_AUDIT.md`, предложен режим Extraction без изменения основного промпта.
- **GH-04 Multimodal / Cross-Document — подтверждён.** Изображения извлекаются парсерами, но в P-путь не попадают: экран не поднимает `ParsedDocument.images` в `request.documentImages` (`generation_screen.dart:602-614`), у генератора нет канала (`unit_cards_generator.dart:54-63`), приёмка отбрасывает `image_id` (`generation_p_path.dart:1358-1361`), кросс-документный источник изображений отсутствует (контракт роутера — только `selectedUnitIds`). Отчёт `GH-04_AUDIT.md`.

## 3. Текущий этап

**Все четыре GH реализованы, ревью пройдено дважды.** Раунд 1 (3 ревьюера) нашёл блокер GH-02 (перераспределение квоты → `quotaDone > quotaTarget` в P7) и блокеры GH-04 (prompt-only без каталога, каталог не по юниту, orphan-картинки, scope extraction). Раунд 2: блокеров нет, остаточные majors закрыты: `noProgress` отдельной причиной, секционные координаты исходного документа, resume-каталог, безномерное сопоставление только при равном числе, intent без «собери», P7-тест fewFacts, 44-px цель, nav/рейка, parity.

**Итог:** REG-01 — **4962 passed / 1 skipped** (reg21), analyze 0, format 0. Финальный независимый аудит (3 ревьюера) нашёл majors G3-1/G4-1/G4-2 — исправлены; H1–H4 усилены; Gate 7 остаётся PARTIAL (повторной проверки нет). UI-extraction и UI-изображение DOCX (байты + CardImageView) проверены widget-тестом с production P-путём runner-уровня (без router/critic/plan-store). AND-01 — финальный release APK 109 184 313 B пересобран после правок аудита 06:55 и проверен на API 37 (запуск, колода/карточка); матрица API 24–37 пройдена ранее. AND-02 (scripted) — Generation Harness прогнан на Android против локального OpenAI-совместимого сервера: 50→ровно 50 за 5 HTTP-запросов, extraction 2 пары без модели, `image_id`→байты, кросс-документ A+B→байты. UI-путь: экран → «50 из 50» → импорт → колода 50 карточек. Release APK проверен на Android API 24–37 (14 уровней): запуск, данные, Feed, restart. Реальная модель, физическое устройство не проверено; UI extraction и изображение DOCX покрыты widget-тестами. Найден и исправлен новый релиз-блокер RM-21-класса (`path_provider_android` JNI, ADR-085). REL-01: `TEZO_RELEASE_CANDIDATE_REPORT.md`, статус **NOT READY FOR RELEASE** (Gate 2/5 partial, Gate 7 partial). Дополнительный блокер публикации: APK подписан debug-ключом (L307); экран настройки провайдера покрыт widget-тестами (16 тестов).

## 4. Известные ограничения этой среды

- Android-устройство в сессии недоступно; release build и запуск — по факту доступности эмулятора/adb. Если недоступно — честный статус `NOT READY` по Gate 5, без выдумывания.
- iOS/macOS/Linux не собираются на Windows (L295/L296).
- Полный прогон тестов ~27 мин; планировать пакетно.
