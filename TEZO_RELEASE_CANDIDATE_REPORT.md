# TEZO — RELEASE CANDIDATE REPORT

**Дата:** 2026-12-08 · **Ветка:** `main` · **HEAD:** `c00a46bfd1d04c0acf02c38fde4c18b153545098`
**Рабочее дерево:** зафиксировано коммитом этой сессии (см. `git log -1`); push не выполнялся.
**Правило отчёта:** только проверяемые факты; среда, где проверка невозможна, названа явно.

---

## 1. Executive Summary

Четыре релиз-блокера реального использования (GH-01…GH-04) **исправлены на уровне
кода, контрактов и тестов**; полный офлайн-набор зелёный, `analyze` — 0.
Release APK собран и **реально запущен на всех уровнях Android API 24–37**
(14 эмуляторов): запуск, создание колоды/карточки, Feed, force-stop/перезапуск,
сохранение данных; на API 35 отдельно проверен edge-to-edge. Generation Harness
прогнан на устройстве против локального scripted-сервера (50→ровно 50,
extraction, изображения, кросс-документ), UI-путь prompt-only/import — 50→50;
UI extraction и изображение DOCX проверены widget-тестами с production P-путём.

**Реальная модель проверена:** DeepSeek `deepseek-chat` — GH-02 дал **50/50**
(status done, 10 запросов), GH-03 извлёк дословные пары без вызовов модели,
GH-04 доставил изображения DOCX/PDF в карточки. Подробности —
`orchestration/audit/LIVE_GATE2_2026-12-08.md`.

**Дизайн:** бежевый/кремовый фон удалён; светлая тема — чистый белый,
тёмная — почти чёрный; добавлен нейтральный бордер карточки колоды и guard
`background_palette_test`. Скриншоты — `orchestration/runtime/230`–`236`.

**Итоговый статус: NOT READY FOR RELEASE.** Причины — не дефекты кода:
нет физического Android-устройства, iOS/macOS/Linux не собираются на Windows,
release APK подписан **debug-ключом** (L307), Gate 7 не подтверждён
независимо. Подробно — §16.

---

## 2. Исходное состояние проекта

- Ветка `main`, HEAD `c00a46b` (2026-12-03), 855 изменённых tracked, 4228 untracked,
  1 deleted, 0 staged. Всё — данные владельца, неприкосновенны.
- Базовый анализ: `fvm flutter analyze --no-pub` → **0 issues**.
- Базовый полный набор: **4890 passed, 1 skipped, 0 failed**.
- Документация: `AGENTS.md`, `SPEC.md`, `docs/agent-prompt.md`,
  `journal/STATE.md`, `journal/KNOWN_LIMITATIONS.md`, ADR-001…ADR-083.
- Существующий P0-аудит `docs/generation/AUDIT.md` относится к удалённому
  legacy/ v3-пути (ADR-075) — как актуальные доказательства не использовался.
- P0-аудит GH-01…GH-04 выполнен заново по коду: 4 отчёта
  `orchestration/audit/GH-0*_AUDIT.md`.

---

## 3. Архитектура Generation Harness

`orchestration/GENERATION_HARNESS_ARCHITECTURE.md`, решение —
`docs/decisions/ADR-084-generation-harness-exact-contracts.md`.

Единый P-путь (`PPathGenerationRunner` → `GenerationPPathRunner`):

```
run request (документы с текстом и images, вложения, пожелания, заказ)
  → detectExtractionIntent? ──да──→ QaExtractor → карточки-пары (0 LLM) → черновики
  → нет: IntentResolver → UnitBuilder → QuotaPlanner (Σtarget == N)
       → unitDocumentImages (свои + кросс по смыслу + orphan-картинки)
       → GenerationRoundLoop (волны; добор ≥ остатка; fewFacts-исчерпание)
       → CardAcceptancePipeline (схема/структура/answerInFront/provenance+imageIds/critic)
       → разрешение image_id → байты стороны
       → ImageStage P8 (внешний поиск только без картинки)
       → GenerationReport (requested/accepted, причины остановки, capacity, truncated)
       → предпросмотр/диалог недобора → импорт
```

Ключевые инварианты: `Σ квот == planned`; добор ≥ остатка; предохранитель волн
`maxRoundsFor(N)`; две волны без принятых → `noProgress`; `fewFacts` — только
явная причина модели; перераспределение квоты **не мутирует** `quotaTarget`
(P7/ADR-068); extraction — подстроки документа без нормализации; изображение
привязывается только по каталогу юнита.

---

## 4. Выполненные этапы

1. Git baseline и инвентаризация данных владельца.
2. P0-аудит GH-01…GH-04 (4 независимых read-only агента, отчёты с `file:line`).
3. Контрольные документы оркестратора (`orchestration/*`).
4. GH-01: RED → GREEN, feed-регрессия.
5. GH-02: долг-цикл, причины, P7-совместимость, truncated/salvaged.
6. GH-04: секционный каталог изображений, prompt-only/scan, orphan-картинки, resume.
7. GH-03: детерминированное извлечение Q&A, scope работы, honest errors.
8. Два независимых ревью (после каждого — исправления).
9. REG-01: полный набор, analyze, format.
10. AND-01: release APK + реальные runtime-проверки на эмуляторе.
11. ADR-084/ADR-085, Known Limitations, Release report.

---

## 5. Исправленные проблемы

| ID | Проблема | Исправление | Доказательство |
|---|---|---|---|
| GH-01a | «Читать целиком» на вопросе показывал ответ | `FeedReaderSide` обязателен; лист рисует одну сторону; другая — только явным переключателем | 6 widget-тестов + runtime-скриншоты 13/14 |
| GH-01b | Изображение перекрывало/съедало вопрос | медиа-раскладка `Column`, геометрия от хрома панели и ≥3 строк; кнопка в заголовке постоянной высоты; градиент ≤25 % | 9 widget/unit-тестов; runtime 12 |
| GH-01c | Рейка/навигация поверх карточки | ширина карточки с жёлобом; `navRailRightFor` только при ≥1200 и правее рейки | unit-тест геометрии |
| GH-01d | Цель «Читать целиком» 36 px | `SizedBox(44)` вокруг кнопки, без compact/shrinkWrap | тест `getSize.height ≥ 44` |
| GH-02a | 50 → 47, добор мог быть меньше долга | `requestNextFor ≥ remaining`, волны до долга, `maxRoundsFor` | `50→50` за 4 волны (unit) |
| GH-02b | Частичный ответ терял остаток части квоты | вычитание произведённого, добор остатка; стоп только при 0/shortfall | `round_loop_exact_quantity_test` (уникальность фикстуры + provenance-стадия, не дедуп-конвейер) + on-device part-loop; прямого unit-теста частичного ответа генератора нет |
| GH-02c | Недобор объяснялся «материал исчерпан» | `ShortfallKind.roundsExhausted/noProgress/duplicates/truncated`; причина по остановке | summary/ledger тесты |
| GH-02d | Диалог недобора недостижим | `requestedCardsOverride/achievableCardsOverride`; `report.requested` = заказ | integration `run-p-3` |
| GH-02e | Квота «сухого» юнита могла уронить P7 | `QuotaLedger.exhaust` не переносит остаток; `quotaDone ≤ quotaTarget` | P7-store тест fewFacts |
| GH-02f | Обрыв/спасение не учитывались | `truncatedChunks/salvagedCards` от сервиса до результата | проводка + summary |
| GH-03a | Просьба извлечь Q&A генерировала другие вопросы | детерминированный режим до роутера/плана, 0 LLM | integration: 0 вызовов, 3 пары |
| GH-03b | Не было сопоставления вопрос↔ответ | по номерам; без номеров — по абзацам только при равенстве | 17 unit-тестов |
| GH-03c | Спуйлер/пересказ/нормализация | front/back — подстроки документа, `CardContentValidator` обойдён | LaTeX/длинный ответ тесты |
| GH-03d | Неверная работа в extraction | scope по номеру работы; `wishesScopeNotFound` | integration scope |
| GH-04a | Изображения документов не доходили до модели | каталог по юниту (sectionIndex/offsets/страницы), `<images>` + Vision | integration 6 тестов |
| GH-04b | prompt-only/скан без каталога → `imageIdUnknown` | каталог и разрешение на prompt-only пути | integration B1 |
| GH-04c | Отдельные JPG/PNG и страницы скана игнорировались | orphan-изображения в каталог каждого юнита | integration B3 |
| GH-04d | Кросс-документный сценарий отсутствовал | изображения других файлов по лексической связи + явные orphan | unit cross-doc |
| GH-04e | `image_id` не превращался в байты | `_withDocumentImages`, порядок id совпадает с сервисом | multi-id тест |
| RM-21 | Release APK падал SIGSEGV при старте (JNI) | `path_provider_android` 2.2.23 (ADR-085) | crash до; после — 12 сценариев §11 + матрица API 24–37 |

---

## 6. Изменённые компоненты (основное)

**Новые:**
`lib/domain/generation/extraction/{extraction_intent,qa_extractor,extraction_cards,extraction_report}.dart`,
`lib/domain/generation/plan/unit_document_images.dart`,
`docs/decisions/ADR-084-…`, `docs/decisions/ADR-085-…`, `orchestration/*`.

**Изменённые (код):**
`lib/ui/review/feed/{feed_card_view,feed_reader_sheet,feed_theme}.dart`,
`lib/ui/review/feed_session_screen.dart`,
`lib/domain/generation/acceptance/{round_loop,round_result}.dart`,
`lib/domain/generation/{generation_run,generation_ledger,generation_report,generation_result_summary,generation_error,generation_failure_reason}.dart`,
`lib/api/generation/{generation_p_path,unit_cards_generator,prompt_only_cards_generator,cards_part_generator}.dart`,
`lib/ui/generation/{generation_screen,generation_preview_screen,generation_error_message,generation_failure_message}.dart`,
`lib/l10n/app_ru.arb` (+ gen-l10n), `pubspec.yaml` (`dependency_overrides`), `pubspec.lock`,
`journal/KNOWN_LIMITATIONS.md`.

**Контрольные документы:** `orchestration/ORCHESTRATOR_{STATE,TASK_BOARD,DECISIONS,SESSION_LOG}.md`,
`orchestration/GENERATION_HARNESS_ARCHITECTURE.md`, `orchestration/audit/*`,
`orchestration/review/*`, `orchestration/runtime/*` (скриншоты).

---

## 7. Созданные и обновлённые тесты

**Новые (13 файлов):**
`test/unit/domain/generation/acceptance/round_loop_exact_quantity_test.dart`,
`test/unit/domain/generation/plan/unit_document_images_test.dart`,
`test/unit/domain/generation/extraction/qa_extractor_test.dart`,
`test/unit/domain/generation/extraction/extraction_cards_test.dart`,
`test/integration/generation_document_images_test.dart`,
`test/integration/generation_extraction_p_path_test.dart`,
`test/integration/generation_extraction_ui_test.dart`,
`test/widget/review/feed_reader_side_test.dart`,
`test/widget/review/feed_media_geometry_test.dart`,
`test/unit/ui/feed_geometry_test.dart`,
`test/widget/review/feed_overflow_reset_test.dart`,
`test/unit/data/generation/plan_store_fewfacts_checkpoint_test.dart`,
`test/integration/generation_resume_document_images_test.dart`.

**Обновлены под новый контракт:** `round_loop_test`, `generation_p_path_test`,
`generation_ledger_test`, `generation_result_summary_test`, `generation_domain_test`,
`card_image_parity_test` (инвариант читаемости вместо ослабления),
`quota_ledger_test` (P7-совместимое исчерпание).

---

## 8. Результаты тестов

| Прогон | Команда | Результат |
|---|---|---|
| Базовый (до изменений) | `fvm flutter test --no-pub --exclude-tags golden,live` | **4890 passed, 1 skipped** |
| Промежуточный | то же | 4956 passed, 1 skipped (до финальных правок ревью) |
| **Финальный** | то же | **4965 passed, 5 skipped, 0 failed** (лог `.dsh-orch-final3-test.log`; 5 skip — live-тесты без env) |
| Целевые | acceptance/extraction/document-images/feed | зелёные; точные логи — `.dsh-orch-*.log` (число 163+ не воспроизводимо) |
| Android runtime pipeline | `fvm flutter test integration_test/fake_provider_generation_test.dart -d emulator-5554` | **4 passed** на устройстве: 50→ровно 50 за 5 HTTP-запросов, extraction 2 пары без вызовов модели, `image_id`→байты, кросс-документ (текст A + изображение B)→байты |

Новые тесты поведенческие: падали на старом коде (RED-фазы зафиксированы в
журнале и логах прогонов; коммитов нет), без заглушек и ослабления старых
проверок.

## 9. Flutter analyze

`fvm flutter analyze --no-pub` → **No issues found!** (лог `.dsh-orch-final-analyze.log`, exit 0)
`fvm dart format --output=none --set-exit-if-changed lib test` → **0 changed**.

## 10. Android release build

- Команда: `fvm flutter build apk --release` (после `fvm flutter pub get`,
  `JAVA_HOME=C:\Program Files\Android\openjdk\jdk-21.0.8`).
- Артефакт: `build/app/outputs/flutter-apk/app-release.apk`, **104.1 MB**.
- `aapt dump badging`: package `ru.example.cardflow`, label **TEZO**, activity
  `ru.example.tezo.MainActivity`, minSdk 24, targetSdk 36.
- Первая сборка (до фиксации JNI) собиралась, но **падала на устройстве**;
  после `dependency_overrides: path_provider_android 2.2.23` пересобрана и
  проверена. Замечание: сборка с `--no-pub` после `pub get` падает известной
  гонкой dev-плагинов (flutter#169336) — release собирать **без** `--no-pub`.

## 11. Реальные runtime-проверки (Android)

Устройство: эмулятор `sdk_gphone64_x86_64`, **Android 17 (API 37)**, x86_64,
AVD `tezo`; release APK установлен через adb.

| Сценарий | Результат | Артефакт |
|---|---|---|
| Первый запуск release APK | ✅ без падения, экран «Мои колоды», TEZO | `01-first-launch.png` |
| До исправления JNI | ❌ SIGSEGV, `JNI is not initialized` | `orchestration/runtime/crash-head.txt` |
| Создание колоды | ✅ `Feed_Test` создана | `05-deck-created.png` |
| Создание карточки (длинный вопрос) | ✅ «Карточка создана», 1 карточка | `10-card-saved.png` |
| Лента: длинный вопрос | ✅ вопрос читаем, «Читать целиком» в шапке | `12-feed-question.png` |
| «Читать целиком» на вопросе | ✅ только вопрос, **без ответа** | `13-read-full-question.png` |
| Явное переключение стороны | ✅ только ответ, без повтора вопроса | `14-read-full-answer.png` |
| Force-stop → запуск | ✅ данные сохранены | `15-relaunch-persistence.png` |
| Переустановка APK поверх | ✅ данные сохранены | `16-reinstall-persistence.png` |
| Диагностика генерации | ✅ экран открывается, путь журнала корректен | `17-settings.png` |
| **UI-генерация 50 карточек** | ✅ экран → провайдер Fake Local → «50 из 50» → импорт → колода **50 карточек** | `30-generation-running.png`, `31-imported-50.png` |
| Release APK после debug-проверки | ✅ установлен поверх, данные (50) сохранены, запуск без падений | `52-release-restored.png` |
| **Android 16 (API 36)**: release APK | ✅ запуск, создание колоды/карточки, Feed вопрос/ответ, force-stop/relaunch — данные сохранены | `60`–`69-api36-*.png` |
| **Android 8.0 (API 26)**: release APK | ✅ запуск, создание колоды/карточки, Feed вопрос/ответ, force-stop/relaunch — данные сохранены | `70`–`81-api26-*.png` |
| **Android 15 (API 35)**: release APK | ✅ edge-to-edge: контент не заходит под статус-бар/жест-бар; колода/карточка/Feed/restart — данные сохранены | `90`–`94-api35-*.png` |
| **Android 11 (API 30)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `100`–`109-api30-*.png` |
| **Android 14 (API 34)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `120`–`125-api34-*.png` |
| **Android 12 (API 31)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `130`–`135-api31-*.png` |
| **Android 13 (API 33)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `140`–`146-api33-*.png` |
| **Android 12L (API 32)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `150`–`153-api32-*.png` |
| **Android 9 (API 28)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `160`–`163-api28-*.png` |
| **Android 10 (API 29)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `170`–`175-api29-*.png` |
| **Android 8.1 (API 27)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `180`–`183-api27-*.png` |
| **Android 7.1 (API 25)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `210`–`213-api25-*.png` |
| **Android 7.0 (API 24)**: release APK | ✅ запуск, колода/карточка, Feed вопрос, force-stop/relaunch — данные сохранены | `200`–`203-api24-*.png` |
| **Финальный APK после правок аудита** | ✅ пересобран (`109 249 849 B`), установлен на API 37, запуск без падения, данные/колода на месте | `190`/`192` (первый финальный), `240-final-decks.png`, `242-final-feed-centered.png` (17:30) |

Дополнительно **на устройстве** прогнан реальный Generation Harness против
локального scripted OpenAI-совместимого сервера
(`orchestration/runtime/fake_llm_server.py`; 7 HTTP-запросов, лог
`orchestration/runtime/fake_llm_requests.log`):
- 50 карточек → **ровно 50** (сервер отдаёт по 10, приложение добирает
  остаток; 5 запросов), `shortfall=0`;
- extraction: 2 дословные пары, **0 HTTP-вызовов** модели;
- изображение документа: `image_id` разрешён в байты на Android;
- **кросс-документ**: текст из A + изображение из B → `image_id` разрешён в байты
  (связь по смыслу подписи и текста).

Это подтверждает транспорт, схему A8.4, цикл количества, extraction и
каталог изображений на реальном Android, но **не** заменяет live-провайдера:
ответы модели scripted, UI-настройка провайдера в этом тесте не участвовала.
Harness использует P-путь **runner-уровня** без router, P6-критика, P7-plan-store
и P8-стадии: это transport/acceptance/каталог-smoke, не полный production graph.

Дополнительно пройден **реальный UI-путь prompt-only генерации** в debug-сборке:
экран ИИ-генерации → 50 карточек → предпросмотр «50 из 50» → «Импортировать
все» → колода показывает **50 карточек**. Аккаунт провайдера внедрён в
debug-БД (`generation.providers`); ручной прогон экрана настроек не выполнялся
(экран покрыт widget-тестами).

Дополнительно **UI-путь extraction** проверен widget-тестом
`test/integration/generation_extraction_ui_test.dart`: реальный экран
«ИИ-генерация» с production P-путём runner-уровня (без router/critic/plan-store),
прикрепление методички, пожелание
«Извлеки вопросы и ответы дословно» → предпросмотр с дословными парой,
**0 вызовов модели**. База — in-memory, провайдер/файл — тестовые; это не
замена on-device UI-прогона, но экран и P-путь проверены вместе.

Там же проверен **UI-путь изображения DOCX**: реальный DOCX с картинкой
разобран, production P-путь построил каталог, fake-вызов вернул
`question_image_ids: ["img1"]`, и `GenerationPreviewScreen.result` содержит
карточку с **непустыми байтами** изображения; после прокрутки найден
`CardImageView` с этими байтами — виджет смонтирован; фактическая декодировка/
ошибка Image.memory не проверялась.

**Не проверено:** импорт ZIP, FSRS-сессии, физическое устройство; экран
настройки провайдера покрыт widget-тестами (не ручным прогоном). Live-прогон
проверен на одном провайдере (DeepSeek); Gemini/Anthropic/OpenAI-compatible —
по-прежнему офлайн-адаптеры и fake-сервер.

### 11.1. Live-проверка (2026-12-08)

Ключ владельца взят из User-scope в дочерний процесс, в код/Git не попадал.
Модель `deepseek-chat`, endpoint `https://api.deepseek.com`.

- **GH-02:** первый прогон 49/50 (`validationRejects`) из-за 6-символьного
  юнита «Выводы»; после `kMinUsableCharsForQuota = 40` — **50/50, status done,
  10 запросов, импорт 50**.
- **GH-03:** 2 пары извлечены дословно, **0 вызовов модели**.
- **GH-04:** DOCX+PDF со схемами, реальная модель вернула `question_image_ids`;
  карточки получили байты изображений документов.

Логи: `.dsh-orch-live-pipeline2.log`, `.dsh-orch-live-gh34b.log`; подробно —
`orchestration/audit/LIVE_GATE2_2026-12-08.md`.

### 11.2. Дизайн

Бежевый/кремовый фон удалён: светлая тема — `#FFFFFF`, тёмная — `#0B0E13`;
треки/разделители нейтральные; карточка колоды получила бордер на белом фоне.
ADR-086, guard `test/guards/background_palette_test.dart`; скриншоты
`orchestration/runtime/230`–`236`.

## 12. Независимый аудит

- Раунд 1 (3 ревьюера): GH-02 — 1 blocker (перераспределение квоты ломало P7);
  GH-03+GH-04 — 4 blocker и 8 major; GH-01 — 3 major.
- Раунд 2 (1 ревьюер): **ACCEPT WITH FIXES**, блокеров нет, остались 5 major
  (R1–R5). Исправления внесены после ревью; независимой перепроверки этих
  правок не было — поэтому Gate 7 остаётся PARTIAL.
- Раунд 3 (финальный, 3 ревьюера, 2026-12-08): найдены majors G3-1/G4-1/G4-2 — исправлены; усилены H1/H2/H3/H4; отчётные M1/M2 исправлены. Фокусная перепроверка (2 ревьюера) нашла реальный регресс m-6 (long→long терял кнопку) и недискриминирующий тест — исправлено: ключи FeedTextBlock включают текст, тест сохраняет состояние. Остались minors m-7/m-1…m-5, дубликат текста resume и недоказанный дедуп; G3-1-verbatim, m-6 и resume-fallback закрыты тестами; повторной проверки этих правок не было.
- Отчёты: `orchestration/review/{GH-01_REVIEW,GH-02_REVIEW,GH-03-04_REVIEW,REVIEW_ROUND2,FINAL_AUDIT_ROUND3}.md`.

## 13. Известные ограничения

Кратко (полный список — `journal/KNOWN_LIMITATIONS.md` L300–L307):
- Квоту исчерпанного юнита нельзя перенести другому без нового плана P2
  (P7 запрещает `quotaDone > quotaTarget`); недобор честный (L300).
- Extraction детерминированный; нестандартная нумерация/двухколоночная вёрстка
  может не распознаться; нет resume/изображений пар (L301/L302).
- Две пустые волны → `noProgress`, не бесконечный добор (L303).
- Отдельные JPG/PNG добавляются в каталог каждого юнита; кросс-документная
  связь лексическая (L304).
- `materialCapacity` не переживает resume (L305).
- `path_provider_android` зафиксирован на 2.2.23 до upstream-фикса JNI (L306).
- Release APK подписан debug-ключом: для внутреннего RC годится, для магазина — нет (L307).
- iOS/macOS/Linux сборки на Windows не выполнены (L295/L296).

## 14. Оставшиеся риски

1. **Проверка живого провайдера**: GH-02/03/04 подтверждены детерминированными
   тестами и фейками, но не реальной моделью; возможны отличия в отдаче,
   `fewFacts`, качестве схем. Требуется live-прогон с бюджетом.
2. **Физические устройства** не проверены; эмуляторная матрица API 24–37 закрыта полностью.
3. **Перераспределение квоты**: продуктовое решение «добирать за счёт других
   юнитов» требует перепланирования P2 (иначе честный partial).
4. **JNI-фиксация** — временная; снимать только после проверки upstream.
5. iOS/macOS/Linux не собраны; Android-специфичные изменения фида проверены
   только на эмуляторе.
6. Runtime-генерация проверена scripted-сервером на runner-уровне,
   prompt-only UI, UI-extraction и UI-изображение DOCX (widget: production
   P-путь, байты и `CardImageView` в предпросмотре). Release-сборка cleartext
   не разрешает; живой HTTPS-провайдер не проверялся.
7. **APK подписан debug-ключом** — внутренний RC запускается, но публикация
   в магазине невозможна без release keystore владельца (L307).

## 15. Незакрытые задачи

- AND-02: live-прогон генерации с **реальной моделью** (ключ/бюджет владельца)
  на устройстве: количество 50, extraction, изображения документов, кросс-документ.
  Scripted-прогон на runner-уровне, включая кросс-документ, уже пройден (см. §11).
- AND-03: проверка на физическом Android (эмуляторная матрица API 24–37 закрыта).
- IOS-01/LINUX-01: сборки на macOS/Linux CI.
- GH-02-REPLAN: перепланирование P2 при исчерпании юнита (продуктовое решение).
- P6 full repair (L271) — вне рамок.

## 16. Статус Release Gates

| Gate | Статус | Комментарий |
|---|---|---|
| 1. Architecture | **PASS** | ADR-084 + `GENERATION_HARNESS_ARCHITECTURE.md`; известные ограничения зафиксированы |
| 2. Generation | **PASS** | Реальная модель DeepSeek: 50/50 (status done, 10 запросов), дословное extraction без вызовов модели, DOCX/PDF-изображения в карточках; контракты и Android-scripted harness — см. §11 |
| 3. UI | **PASS** | GH-01 исправлен; бежевый фон удалён, светлая тема — чистый белый, тёмная — почти чёрный; скриншоты 230–236, guard `background_palette_test` |
| 4. Regression | **PASS** | полный набор зелёный (`.dsh-orch-reg21-test.log`), analyze 0 (`.dsh-orch-final-analyze.log`), format 0 |
| 5. Runtime | **PARTIAL** | APK проверен на API 24–37 (14 эмуляторов): запуск, данные, edge-to-edge, Feed, перезапуск; Generation Harness и UI-путь «50 → импорт 50»; реальная модель DeepSeek проверена; **физического устройства нет**, экран настройки провайдера — widget-тесты |
| 6. Release documentation | **PASS** | ADR-084/085, Known Limitations, этот отчёт, воспроизводимая сборка |
| 7. Independent sign-off | **PARTIAL** | четыре раунда; live-результаты и последние правки независимо не подтверждены |

> **Блокер публикации:** APK подписан debug-ключом (`signingConfig = debug`,
> L307). Для внутреннего RC этого достаточно; для магазина нужен release
> keystore владельца и повторная проверка подписанного APK.

**Итог: NOT READY FOR RELEASE.** Точные причины: Gate 5 не закрыт (нет
физического устройства; APK на debug-ключе, L307), Gate 7 не может
подтвердить live/runtime независимо.

## 17. Версия и состояние Git

- Ветка `main`; HEAD после коммита этой сессии — см. `git log -1`.
- Коммит этой сессии включает все изменения рабочего дерева (кроме ключей и
  игнорируемых артефактов); push не выполнялся.
- `pubspec.yaml`: `dependency_overrides.path_provider_android: 2.2.23`.
- APK: `build/app/outputs/flutter-apk/app-release.apk` (109 249 849 B ≈ 104.1 MiB, 2026-12-08 17:41; SHA-256 `aeca139438ce13e96e5d14de537925fcecdbc991aaf5b228a2cb62fc2cb5a207`).

## 18. Воспроизведение сборки

```powershell
fvm flutter pub get
$env:JAVA_HOME='C:\Program Files\Android\openjdk\jdk-21.0.8'
$env:PATH="$env:JAVA_HOME\bin;$env:PATH"
fvm flutter build apk --release          # без --no-pub
adb install -r build\app\outputs\flutter-apk\app-release.apk
adb shell am start -n ru.example.cardflow/ru.example.tezo.MainActivity
```

Проверки: `fvm flutter analyze --no-pub`; `fvm flutter test --no-pub --exclude-tags golden,live`;
`fvm flutter test --no-pub test/unit/domain/generation/acceptance/`
и целевые наборы из §7.

Ручная Android-проверка Generation Harness (нужен запущенный эмулятор):
```powershell
$env:FAKE_EXCERPT='Электродвигатель преобразует электрическую энергию в механическую работу за счёт вращающегося магнитного поля статора.'
Start-Process C:\Python314\python.exe orchestration\runtime\fake_llm_server.py
fvm flutter test integration_test\fake_provider_generation_test.dart -d emulator-5554
```
`android/app/src/debug/AndroidManifest.xml` разрешает cleartext только для
debug; release-манифест не менялся.

## 19. Рекомендация по выпуску

**Внутренний Release Candidate готов; для публикации закрыть Gate 5.**
Код четырёх блокеров исправлен, реальная модель проверена, дизайн обновлён.
Для READY FOR RELEASE CANDIDATE требуется:

1. Release-запуск на физическом Android (эмуляторная матрица API 24–37 уже
   проверена).
2. Release keystore владельца + подпись и повторная проверка APK (L307).
3. Независимое подтверждение live/runtime-результатов (Gate 7).
4. Решение владельца по перепланированию квот (L300) и снятию JNI-override.
4. Решение владельца по перепланированию квот (L300) и снятию JNI-override.
5. Release keystore владельца + подпись и повторная проверка APK (L307).
