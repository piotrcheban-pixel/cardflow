# IMPLEMENTATION_TEZO — полный ребрендинг CardFlow → TEZO

**Статус:** завершён; непроверенные платформы перечислены в §19 и
`journal/KNOWN_LIMITATIONS.md` (L295–L299).
**Дата:** 2026-12-07.
**Ветка / HEAD:** `main` / `c00a46bfd1d04c0acf02c38fde4c18b153545098`
(HEAD не менялся; коммитов и push нет).
**Границы:** самостоятельный этап между RM-20 и RM-21. RM-21 не начат.
`SPEC.md` не редактировался. Поведение приложения (FSRS, сессии, статистика,
генерация, импорт) не менялось.

---

## 1. Git baseline

Проверено до любых правок:

| Параметр | Значение |
|---|---|
| Ветка / HEAD | `main` / `c00a46b` |
| `git status --porcelain` | **537** записей: 126 `M`, 0 `D`, 411 `??`, 0 staged |
| `git diff --stat` | **126 files changed, 21381 insertions(+), 5851 deletions(-)** |
| `git diff --cached` | пусто, 0 staged |
| `SPEC.md` | уже ` M` (правки владельца D1–D4 из RM-19A); этап его не трогал |
| Рабочее дерево | baseline-снимки `git status`, `git diff --stat`, `git diff --numstat`, HEAD сохранены вне репозитория (`%TEMP%\tezo-baseline\`) |

Прочитаны: `AGENTS.md`, `SPEC.md`, `docs/agent-prompt.md`, `journal/STATE.md`,
`journal/KNOWN_LIMITATIONS.md`, `FINAL_REMEDIATION_PLAN.md`,
`IMPLEMENTATION_RM20_D16_D19_COMMENTS.md`, `IMPLEMENTATION_RM19_D1_D4.md`,
`RM19_SPEC_ALIGNMENT_AUDIT.md`, ADR-001/005/006/010/012/013/019/020/023/027/
028/036/038/045/047/049/051/057/059/069/076/077/078/079/080/081/082,
`pubspec.yaml/.lock`, `analysis_options.yaml`, `l10n.yaml`, `.metadata`,
Android manifest/Gradle/Kotlin, iOS `Info.plist`/pbxproj/asset catalog,
macOS xcconfig/pbxproj/xib/asset catalog, Linux CMake/runner,
Windows CMake/runner/rc/ico, `.github/workflows/ci.yml`, ARB, tooling.

Фактический набор платформ: **android, ios, linux, macos, windows** (web нет).
Flutter 3.47.9 / Dart 3.13.7 через FVM; Windows — Visual Studio Build Tools
2026 18.12; Android SDK 36; JDK — `C:\Program Files\Android\openjdk\jdk-21.0.8`.

---

## 2. Полный перечень найденных CardFlow references

Машинный поиск выполнен по вариантам `CardFlow`, `cardflow`, `CARDFLOW`,
`Cardflow`, `Card Flow`, `card-flow`, `card_flow` по рабочему дереву (включая
untracked; без gitignored-логов и `build/`), а не только `lib/`.

Исходный объём (до правок): **7968** совпадений `cardflow` в **1279** файлах
(включая журналы) + **644** совпадения прочих вариантов. Подавляющая часть
`cardflow` — импорты `package:cardflow/...` (5467 в 957 файлах проекта).

### 2.1. Активные области (до правок)

| Область | Найдено | Требуемое | Файл(ы) | Риск |
|---|---|---|---|---|
| Заголовок приложения | `appTitle: "CardFlow"`, welcome «Добро пожаловать в CardFlow», empty state, archive error, settings permission error | **TEZO** во всех 5 строках | `lib/l10n/app_ru.arb`, сгенерированные `app_localizations*.dart` | сломать l10n, если править сгенерированное вручную |
| About / сайдбар | `l10n.appTitle` (литералов нет) | TEZO автоматически | `lib/ui/shell/app_sidebar.dart`, `lib/ui/settings/settings_screen.dart` | низкий |
| Корневой класс | `CardFlowApp`, `_CardFlowAppState` | `TezoApp`, `_TezoAppState` | `lib/ui/app.dart`, `lib/main.dart`, 9 тестов | средний: правки тестов |
| Dart package | `name: cardflow`, 5467 импортов `package:cardflow/` | `name: tezo`, `package:tezo/` | `pubspec.yaml`, 957 `.dart` | высокий: весь проект и tooling |
| Комментарии/DartDoc | «Точка входа CardFlow», «Тема приложения CardFlow» и ~40 мест | TEZO | `lib/**` | низкий |
| Android | `android:label="CardFlow"`, `applicationId/namespace = ru.example.cardflow`, `package ru.example.cardflow` | label TEZO; namespace `ru.example.tezo`; applicationId — **сохранить** | manifest, `build.gradle.kts`, `MainActivity.kt`, 5 `ic_launcher.png` | высокий при смене applicationId (данные) |
| iOS | `CFBundleDisplayName = Cardflow`, `CFBundleName = cardflow`, bundle id, 15 иконок | TEZO/display; bundle id — сохранить | `Info.plist`, `project.pbxproj`, `AppIcon.appiconset` | средний (нет Xcode на хосте) |
| Windows | `project(cardflow)`, `BINARY_NAME cardflow`, title `L"cardflow"`, `FileDescription/InternalName/OriginalFilename/ProductName=cardflow`, ico | `tezo`, title TEZO, метаданные TEZO | `windows/CMakeLists.txt`, `runner/main.cpp`, `runner/Runner.rc`, `app_icon.ico` | средний: ProductName меняет путь данных |
| macOS | `PRODUCT_NAME = cardflow`, `cardflow.app` (9), scheme (5), `APP_NAME` в xib (6), bundle id | PRODUCT_NAME TEZO, app/xib/menu TEZO; bundle id — сохранить | `AppInfo.xcconfig`, pbxproj, xcscheme, MainMenu.xib, 7 иконок | средний (нет macOS-хоста) |
| Linux | `BINARY_NAME cardflow`, `APPLICATION_ID ru.example.cardflow`, title `cardflow` | binary/title TEZO; APPLICATION_ID — сохранить | `linux/CMakeLists.txt`, `my_application.cc` | низкий |
| CI | artifact `cardflow-android-release-apk` | `tezo-android-release-apk` | `.github/workflows/ci.yml` | низкий |
| Live-тесты | `CARDFLOW_LIVE_*` (23 константы/упоминания) | `TEZO_LIVE_*` | `test/live/support/*`, `test/live/p_pipeline_live_test.dart` | низкий (только dev-инфраструктура) |
| Архив | `deckArchiveAppName = CardFlow`, fallback `cardflow.zip` | TEZO + приём legacy; `tezo.zip` | `deck_archive.dart`, `zip_deck_archive_codec.dart`, `file_picker_gateway.dart`, `deck_archive_file_name.dart` | высокий: старые .zip должны импортироваться |
| Secure storage | `cardflow.api_key.<id>` | **сохранить** | `secure_api_key_store.dart` | высокий: иначе ключи API потеряны |
| БД/каталог | `cardflow/`, `cardflow.sqlite`, `.bak`, `.corrupted_*` | **сохранить** | `database_opener.dart`, `app_database.dart` | высокий: данные существующих установок |
| User-Agent | `CardFlow/1.0` | `TEZO/1.0` | 3 image-провайдера | низкий |
| Логи/временные | logger names `cardflow.*`, `.cardflow-tmp-`, `cardflow-import`, `cardflow-pdf`, `cardflow.log.*` | `tezo.*` | 8 файлов | низкий (эфемерно) |
| Документация | README, AGENTS (шапка), docs/agent-prompt, api-schema, archive-format, privacy, parsers, generation-pipeline, m3e-tokens, dependencies, ADR | TEZO в активных | ~20 документов | средний: не переписать историю |
| Тесты/tooling | 52 `CardFlow` + временные каталоги `cardflow_*`, фикстуры PDF «Hello CardFlow PDF», UA-ожидания | TEZO либо compat-объяснение | `test/**`, `integration_test/**`, `tool/**` | средний |

### 2.2. Исторические и служебные (не активный брендинг)

| Область | Объём | Почему сохраняется |
|---|---|---|
| `journal/**` (отчёты, логи прогонов, `STATE.md`) | 177 файлов с `cardflow` | исторические записи о состоянии до ребрендинга |
| `review_visual/**`, `review_final/**` | 87 + 22 файла | снимки/скрипты визуальных аудитов прошлых этапов |
| `Redesign/**`, `audit/**`, `review/**`, `design/**`, `work/**` | 16 + 12 + 5 + 1 + 9 | отчёты и evidence прошлых этапов |
| `.dsh-*.log`, `.dsh-diag/**` | служебные логи сессий | диагностические артефакты, не код |
| `PROGRESS.md`, `PROGRESS_slow_20261122.md`, `handoff-info.md`, `TASK.txt` | 22 совпадения | исторические журналы прогресса/передачи |
| `docs/prompts/iteration-7.18.md`, `docs/adaptive_generation_report.md`, `docs/analysis/**` | 10 совпадений | исторические промпты/диагностика |
| `SPEC.md` | 2 | по условию этапа SPEC не правился (см. L298) |
| Старые ADR | 18 совпадений | решения своего времени; живые идентификаторы в них сохранены |

### 2.3. Проверенные пользовательские точки без собственных упоминаний

| Точка | Что проверено | Итог |
|---|---|---|
| Onboarding / первый запуск | `decksWelcomeTitle`, `decksWelcomeMessage`, `decksEmptyStartStudyBody` | строки обновлены на TEZO |
| Пустые состояния | `decksEmpty*`, `decksNoResults`, пустые состояния сессий | собственных `CardFlow` не было; заголовок — `appTitle`/TEZO |
| About / сведения о приложении | `applicationName: l10n.appTitle`, версия, ссылка на политику | TEZO через ARB |
| Меню/сайдбар/заголовки | `appTitle`, пункты навигации | TEZO |
| Диалоги и ошибки | archive error, settings permission error, parser/generation errors | два ARB-сообщения обновлены; остальные не содержали названия |
| Accessibility/tooltips | семантические метки и подсказки | литералов `CardFlow` нет; бренд — только через `appTitle` |
| Уведомления | Android/iOS/desktop notifications | не настроены в проекте |
| Deep links / URL schemes | manifest, Info.plist, Gradle, Xcode | не настроены |
| Installer / shortcuts | Windows installer, .desktop, MSIX | не настроены; в проекте только сборка |
| Splash | Android `launch_background`, iOS `LaunchScreen` | название не выводится; правок не требовалось |

### 2.4. Документация: что обновлено и что сохранено

Обновлены активные документы: `README.md`, `AGENTS.md` (шапка + примечание),
`docs/agent-prompt.md` (название + примечание), `docs/continue-prompt.md`,
`docs/api-schema.md`, `docs/archive-format.md`, `docs/privacy.md`,
`docs/parsers.md`, `docs/generation-pipeline.md`, `docs/m3e-tokens.md`,
`docs/openai-compatible.md`, `docs/system-prompt.md`,
`docs/generation-planning.md`, `docs/adaptive-generation-architecture.md`,
`docs/dependencies.md`, `docs/generation/BACKLOG.md`; новый `ADR-083`;
аддендум в ADR-006; актуализированы имена в ADR-013/023/027/036/038/057/059.

Сохранены как исторические: журналы `journal/**`, `review_*`, `Redesign/**`,
`audit/**`, `PROGRESS*.md`, `handoff-info.md`, `TASK.txt`,
`docs/prompts/iteration-7.18.md`, `docs/adaptive_generation_report.md`,
`docs/analysis/**`, старые ADR (кроме аддендума ADR-006), `SPEC.md`.

---

## 3. Классификация references

1. **Пользовательские (обязательно TEZO):** ARB/локализация, заголовки
   Android/Windows/macOS/iOS/Linux, About, меню, README. Все изменены;
   `CardFlow` в ARB отсутствует (guard `branding_test`).
2. **Технические изменяемые:** Dart package и импорты, корневой класс,
   Android namespace/пакет Activity, имена exe/binary/app, VERSIONINFO,
   PRODUCT_NAME, User-Agent, env vars live-тестов, CI artifact, имена логов и
   временных каталогов, `meta.app` архива и fallback имени файла, активная
   документация. Все изменены согласованно.
3. **Идентификаторы совместимости (сохранены):** Android `applicationId`,
   iOS/macOS bundle identifier, Linux `APPLICATION_ID`, Windows `CompanyName`,
   путь `cardflow/` и файл `cardflow.sqlite` (+ `.bak`, `.corrupted_*`),
   ключи secure storage `cardflow.api_key.*`, GitHub-remote. Причины — §9.
4. **Исторические (сохранены):** журналы, implementation reports, старые ADR,
   `.dsh-*` логи, `SPEC.md` (до решения владельца).

Финальный машинный поиск по активным путям: **307 совпадений в 106 файлах**;
все классифицированы в §17 (исторические каталоги и `.dsh-*` исключены из
таблицы, но перечислены в §2.2).

---

## 4. Проверка исходной иконки

`C:\Users\piotr\OneDrive\Desktop\CardFlow\Иконка.png`:

| Проверка | Результат |
|---|---|
| Существует / читается | да; 4 030 921 байт; доступ на чтение |
| Реальный формат | PNG (не переименованный JPEG) |
| Размер | 2880 × 2880 px |
| Соотношение сторон | 1:1 |
| Цветовой режим | RGB, alpha-канала нет |
| Прозрачность | отсутствует; фон — сплошной синий (доминирующий `#3E55FC`), белая карточка с синей «T» |
| ICC-профиль | отсутствует (не задан), DPI не задан |
| Целостность | `PIL.Image.verify()` — OK, повторное открытие OK |
| Достаточность разрешения | 2880 px ≥ iOS 1024, Android adaptive 432, Windows 256 |
| Визуальная проверка | открыт оригинал: синий фон, белая скруглённая карточка, синяя «T», лёгкая тень; обрезки/текста нет |

Исходник не изменялся, не пересохранялся и не обрезался. Побайтовая копия
для проекта: `branding/tezo_icon_master.png` (проверено хешем).

---

## 5. SHA-256 оригинала до и после

| Момент | SHA-256 |
|---|---|
| До этапа | `77278406BA2E698E7B11969379E3DD70CF4810020C138A746CB747D65E49A906` |
| После этапа (оригинал) | `77278406BA2E698E7B11969379E3DD70CF4810020C138A746CB747D65E49A906` |
| Master-копия в `branding/` | `77278406BA2E698E7B11969379E3DD70CF4810020C138A746CB747D65E49A906` |

Хеши совпадают: оригинал и копия идентичны по байтам; мастер не менялся при
генерации производных.

---

## 6. Новая структура branding-ресурсов

```text
branding/
  tezo_icon_master.png      # побайтовая копия исходника (2880×2880, RGB)
  README.md                 # происхождение, SHA-256, правила
  icon_manifest.json        # 35 производных: путь, размер, режим, байты, SHA-256
  preview_platform_icons.png# визуальная сводка (не участвует в сборке)
tool/branding/
  generate_brand_icons.py   # единственный генератор; детерминирован, без сети
```

Генератор только масштабирует master (LANCZOS) и раскладывает в форматы
платформ; композиция, цвета и пропорции не меняются. Android adaptive
foreground — master, вписанный в видимые 72/108 dp; фон — доминирующий цвет
фона master. Скрипт проверяет поля adaptive foreground, пишет manifest и
печатает сводку.

---

## 7. Пользовательские изменения названия

| Место | Было | Стало | Проверка |
|---|---|---|---|
| ARB `appTitle` | CardFlow | **TEZO** | guard `branding_test`, `app_localization_test` |
| ARB welcome/empty/archive/settings | CardFlow | **TEZO** | guard: в ARB нет `CardFlow` |
| Android launcher label | CardFlow | **TEZO** | `aapt dump badging`: `application-label:'TEZO'` |
| Windows title bar | `cardflow` | **TEZO** | исходник `main.cpp` + реальный запуск (MainWindowTitle = `TEZO`) |
| Windows VERSIONINFO | cardflow | **TEZO**/tezo | `Get-Item tezo.exe` → ProductName/FileDescription/InternalName |
| macOS menu/window title | `APP_NAME`/cardflow | **TEZO** | `MainMenu.xib`, `PRODUCT_NAME`, guard |
| iOS home screen | `Cardflow` | **TEZO** | `CFBundleDisplayName`/`CFBundleName` |
| Linux title bar | `cardflow` | **TEZO** | `my_application.cc`, guard |
| About / сайдбар | `l10n.appTitle` | **TEZO** | тот же ARB-ключ, литералов нет |
| README, AGENTS, process docs | CardFlow | **TEZO** | §17, guard README |

Splash: Android `launch_background.xml` — белый фон без текста; iOS
`LaunchScreen.storyboard`/`LaunchImage` — шаблонные, название приложения в них
не выводится. Менять их ради названия не требовалось; новых надписей не
добавлялось.

---

## 8. Технические переименования

- **Dart package:** `name: cardflow` → `name: tezo`; 5467 импортов
  `package:cardflow/` → `package:tezo/` в 957 файлах (lib/test/tool/
  integration_test/review_visual/review_final/journal-tools). После
  `flutter pub get` и `flutter analyze` неразрешённых импортов нет.
- **Корневой виджет:** `CardFlowApp` → `TezoApp`, `_CardFlowAppState` →
  `_TezoAppState` (11 файлов, включая 9 тестов).
- **Android:** namespace `ru.example.tezo`; `MainActivity.kt` перенесён в
  `kotlin/ru/example/tezo/`, package обновлён; `applicationId` сохранён.
- **Windows:** CMake `project(tezo)`, `BINARY_NAME tezo`, `tezo.exe`,
  title `TEZO`, VERSIONINFO TEZO/tezo.
- **macOS:** `PRODUCT_NAME = TEZO`, `TEZO.app` в pbxproj/xcscheme,
  `TEST_HOST` обновлён, `APP_NAME` в `MainMenu.xib` заменён на `TEZO`.
- **Linux:** `BINARY_NAME tezo`, заголовки `TEZO`; `APPLICATION_ID` сохранён.
- **Сообщения/логи:** debugPrint `TEZO: база данных не открыта`;
  logger names `tezo.settings`/`tezo.parsers`/`tezo.generation[.quota]`;
  `tezo.log.requestStartTime`; временные `.tezo-tmp-`, `tezo-import`,
  `tezo-pdf`.
- **Сеть:** User-Agent `TEZO/1.0 (https://github.com/piotrcheban-pixel/cardflow)`
  и `TEZO/1.0` (Openverse); URL репозитория не менялся.
- **Тестовая инфраструктура:** `CARDFLOW_LIVE_*` → `TEZO_LIVE_*`
  (константы, комментарии, инструкции AGENTS/docs).
- **CI:** artifact `tezo-android-release-apk`.
- **Архив:** `meta.app = "TEZO"`, импорт принимает `"CardFlow"`;
  fallback имени файла `tezo.zip`; `format_version` остался 1.
- **Инструменты:** `tool/stitch_mcp.py` clientInfo `tezo-redesign`;
  дизайн-промпты `tool/*_stitch_*.py` переведены на TEZO; `.iml` переименован
  в `tezo.iml`.

Не переименовывались механически предметные имена (`CardScheduling`,
`card_drafts`, `CardContentView`, `cards`, `cardflow.sqlite` как compat и т.п.),
поскольку `card` — доменное слово, а не бренд приложения.

---

## 9. Platform identifiers и compatibility решения

| Идентификатор | Было | Стало | Решение | Последствия |
|---|---|---|---|---|
| Android `applicationId` | `ru.example.cardflow` | **не менялся** | compat: установка + `/data/data/<id>` | обновление поверх старой установки сохраняет данные |
| Android `namespace` | `ru.example.cardflow` | `ru.example.tezo` | изменён (build-time) | MainActivity перенесён; на данные не влияет |
| iOS bundle id | `ru.example.cardflow` | **не менялся** | compat: контейнер данных, App Store ID | обновление сохраняет данные |
| macOS bundle id | `ru.example.cardflow` | **не менялся** | compat: контейнер данных | обновление сохраняет данные |
| Linux `APPLICATION_ID` | `ru.example.cardflow` | **не менялся** | compat: каталог `path_provider_linux` | данные на месте |
| Windows `ProductName` | `cardflow` | `TEZO` | изменён | путь данных меняется → миграция §10 |
| Windows `CompanyName` | `ru.example` | **не менялся** | организация, не бренд | — |
| Windows exe | `cardflow.exe` | `tezo.exe` | изменён | ярлыков/инсталлятора в проекте нет |
| Dart package | `cardflow` | `tezo` | изменён | внутренние импорты |
| SQLite-файл | `cardflow.sqlite` | **не менялся** | compat | существующая БД открывается |
| Каталог данных | `cardflow/` | **не менялся** | compat | медиа/бэкапы на месте |
| Secure storage | `cardflow.api_key.*` | **не менялся** | compat | ключи API не теряются |
| Архив `meta.app` | `CardFlow` | `TEZO` | изменён + legacy-приём | старые архивы импортируются |
| GitHub URL | `.../cardflow` | **не менялся** | реальный remote | ссылки работают |
| Firebase/OAuth/ads/API URLs | нет в проекте | — | не менялись | — |

Внешних регистраций, требующих смены ID (Firebase, OAuth client, ad unit,
store listing), проект не содержит; блокирующего риска для данных нет.

---

## 10. Storage migration (Windows)

`ProductName` в VERSIONINFO определяет каталог
`path_provider_windows`: `%APPDATA%\<CompanyName>\<ProductName>`.
До: `%APPDATA%\ru.example\cardflow`; после: `%APPDATA%\ru.example\TEZO`.

Добавлен `lib/data/db/app_data_directory.dart`; `main.dart` вызывает
`resolveAppSupportDirectory` до открытия БД:

1. не-Windows / чистая установка — без файловых операций;
2. в новом каталоге уже есть `cardflow.sqlite` — миграция не повторяется;
3. старый каталог `...\cardflow\cardflow` копируется в staging
   (`cardflow.migrating-<ms>`), SHA-256 файла БД сверяется, staging атомарно
   переименовывается в целевой;
4. старый каталог **не удаляется** ни при каком исходе;
5. сбой копирования/проверки/переименования → fallback на старый каталог,
   приложение продолжает работать; миграция повторится при следующем запуске;
6. незавершённые staging-каталоги прошлых запусков удаляются только по
   префиксу `cardflow.migrating-`; чужие каталоги не трогаются.

Проверки: 9 unit-тестов (`app_data_directory_test.dart`) — успешная миграция,
идемпотентность, чистая установка, прерванная миграция, пустой целевой
каталог, сбой копирования, несовпадение SHA-256, не-Windows, непустой чужой
каталог. Дополнительно — копия **фактических данных** и реальный запуск
собранного `tezo.exe` (§16).

---

## 11. Иконки и размеры по платформам

| Платформа | Ресурс | Размеры | Формат | Проверка |
|---|---|---|---|---|
| Android legacy | `mipmap-*/ic_launcher.png` | 48, 72, 96, 144, 192 | RGB PNG | размеры/целостность; 5/5 совпали с APK попиксельно |
| Android adaptive | `mipmap-*/ic_launcher_foreground.png` | 108, 162, 216, 324, 432 | RGBA PNG (прозрачные поля) | master в 72/108 dp; 5/5 совпали с APK |
| Android adaptive XML | `mipmap-anydpi-v26/ic_launcher.xml`, `values/ic_launcher_background.xml` | — | XML | фон `#3E55FC`; APK: `application-icon-*: res/BW.xml` |
| iOS | `AppIcon.appiconset` | 20…1024 (15 файлов) | RGB PNG без alpha | размеры; 1024 непрозрачная |
| macOS | `AppIcon.appiconset` | 16…1024 (7 файлов) | RGB PNG | размеры |
| Windows | `windows/runner/resources/app_icon.ico` | 16, 24, 32, 48, 64, 128, 256 | multi-resolution ICO | извлечённая из `tezo.exe` иконка 32×32 совпала с кадром ICO (mean diff 0.0) |

`branding/icon_manifest.json` фиксирует SHA-256 всех 35 производных;
`branding/preview_platform_icons.png` — визуальное сравнение (legacy,
adaptive-круг, iOS, macOS, Windows). Старые активные launcher-ресурсы заменены;
пустых/повреждённых файлов нет.

---

## 12. Generated resources

- `fvm flutter pub get` — перегенерирован `.dart_tool/package_config.json`
  под `tezo`; новых зависимостей нет, `pubspec.lock` не менялся по именам.
- `fvm flutter gen-l10n` — `app_localizations.dart` и
  `app_localizations_ru.dart` перегенерированы из ARB; вручную не правились.
- Сборки перегенерировали платформенные ephemeral-конфиги
  (`windows/flutter/ephemeral`, `ios/Flutter/Generated.xcconfig` и т.п.).
- Удалён устаревший gitignored `GeneratedPluginRegistrant.java`, который
  ссылался на `integration_test` и ломал release-сборку; Flutter создал его
  заново по актуальному списку плагинов.
- `app_database.g.dart` и drift-схемы не перегенерировались: схема БД не
  менялась. `flutter_launcher_icons` не использовался — проект его не имеет;
  иконки сгенерированы штатным скриптом.
- Версии Flutter/Dart и toolchain не менялись.

---

## 13. Build results

| Платформа | Команда | Результат |
|---|---|---|
| Windows | `fvm flutter build windows --release --no-pub` | **успешно**, 127,1 с: `build\windows\x64\runner\Release\tezo.exe` (121 856 байт); `cardflow.exe` отсутствует |
| Android | `fvm flutter build apk --release --no-pub` (JAVA_HOME = Android OpenJDK 21) | **успешно**, 70,2 с: `build\app\outputs\flutter-apk\app-release.apk` (104,4 МБ) |
| iOS | — | **не проверено**: нет macOS/Xcode на Windows-хосте (L295) |
| macOS | — | **не проверено**: нет Xcode на Windows-хосте (L295) |
| Linux | — | **не проверено**: Flutter не кросс-компилирует Linux с Windows (L296) |

Проверка Windows: `ProductName=TEZO`, `FileDescription=TEZO`,
`InternalName=tezo`, `OriginalFilename=tezo.exe`, `CompanyName=ru.example`;
MainWindowTitle собранного приложения при реальном запуске = **TEZO**;
иконка из exe совпала с ICO.

Проверка Android (`aapt dump badging`): `package='ru.example.cardflow'`,
`application-label:'TEZO'`, `launchable-activity: ru.example.tezo.MainActivity`;
`application-icon-*` указывает на adaptive XML; все 10 launcher PNG в APK
попиксельно совпали с сгенерированными (5 legacy + 5 foreground).

Структурные (без сборки) проверки Apple/Linux: `Info.plist` (display/name
TEZO, bundle id прежний), `AppInfo.xcconfig` (PRODUCT_NAME TEZO, bundle id
прежний), pbxproj/xcscheme `TEZO.app`, `MainMenu.xib` (TEZO), AppIcon set
размеры; `linux/CMakeLists.txt` (`APPLICATION_ID` прежний), заголовок TEZO.

---

## 14. Full test suite

```sh
fvm flutter test --no-pub --exclude-tags golden,live
```

Первый полный прогон: **4888 passed, 1 skipped, 2 failed**. Оба падения —
ожидаемые следствия переименования (тесты фиксировали старые имена временных
каталогов): `pdfium_bootstrap_test` ожидал `cardflow-pdf`, `card_media_test`
создавал `.cardflow-tmp-`; тесты обновлены на `tezo-pdf`/`.tezo-tmp-`.

Финальный прогон: **4890 passed, 1 skipped, 0 failed**, `EXIT:0`.

---

## 15. Analyzer

```sh
fvm flutter analyze --no-pub
```

Результат: **No issues found!** (0 issues). `dart format` применён;
`dart format --output=none --set-exit-if-changed` — exit 0.

---

## 16. Compatibility tests

| Сценарий | Как проверено | Результат |
|---|---|---|
| Чистая установка TEZO | unit-тест миграции «старого каталога нет» + существующие тесты `openAppDatabase` на пустом каталоге | миграции нет; БД создаётся пустой |
| Существующий data directory CardFlow | 9 unit-тестов миграции; копия фактических данных владельца + `openAppDatabaseWithRecovery` | 23 колоды, 674 карточки, 479 review_logs, 279 media открылись; схема v4 |
| Реальный первый запуск `tezo.exe` | release-сборка скопирована в `C:\Temp\tezo-smoke`, запущена; заголовок окна `TEZO`; создан `%APPDATA%\ru.example\TEZO\cardflow\cardflow.sqlite` 1 560 576 байт; скопированы media/image-staging/backup | успешно; старый `%APPDATA%\ru.example\cardflow` не изменён |
| Повторный запуск | второй запуск того же exe | открывается, размер БД не изменился; повторной миграции нет |
| Прерванная миграция | тест с оставшимся staging-каталогом | staging удаляется, миграция повторяется |
| Сбой копирования/проверки | инъекция исключения и неверного SHA-256 | fallback на старый каталог; старые данные целы |
| Идемпотентность | тест с существующей новой БД | новые данные не перезаписываются |
| Старые .zip архивы | тест `app = "CardFlow"` | импорт читается; новый экспорт — `"TEZO"` |
| Ключи API | тест `SecureApiKeyStore.storageKey` | префикс `cardflow.api_key.*` сохранён |
| Данные после миграции | сравнение counts и media-файлов | совпадают; старый каталог сохранён как резерв |

Примечание: первый запуск exe **из папки проекта** дал `PathAccessException`
на `getApplicationSupportDirectory()` — это прежнее поведение ADR-059 для
каталога с ограниченными правами, не связанное с ребрендингом; запуск из
обычного каталога (`C:\Temp`) прошёл успешно. После первого запуска TEZO
старый каталог — резервная копия; изменения, сделанные старым приложением
после этого, в TEZO не синхронизируются.

---

## 17. Все оставшиеся CardFlow references с объяснением

Активный поиск после завершения: **307 совпадений в 106 файлах**. Ниже —
сводка по категориям, затем полный список файлов со строками. Ни одна
запись не отображается пользователю как название приложения: это либо
идентификатор совместимости, либо исторический документ/лог, либо тестовая
фикстура, либо намеренное упоминание в документе ребрендинга.

### 17.1. Сводка

| Категория | Совпадений | Файлов |
|---|---|---|
| Сгенерированный/IDE | 15 | 7 |
| Историческая запись + compat | 42 | 1 |
| applicationId | 2 | 1 |
| Документ ребрендинга | 34 | 2 |
| Исторический отчёт | 10 | 4 |
| Префикс ключей secure storage | 4 | 2 |
| Legacy app архива | 4 | 3 |
| ADR: исторический контракт | 18 | 14 |
| ADR: контракт архива | 3 | 1 |
| Историческое доказательство | 2 | 2 |
| Исторический журнал | 22 | 4 |
| Временный каталог теста | 1 | 1 |
| Bundle identifier | 11 | 3 |
| Внешний URL репозитория | 3 | 3 |
| Путь/файл данных | 20 | 3 |
| Ключи secure storage | 3 | 1 |
| Идентификатор совместимости | 3 | 2 |
| APPLICATION_ID | 2 | 1 |
| SPEC (не менялся) | 2 | 1 |
| Guard ребрендинга | 10 | 1 |
| Тестовая фикстура | 52 | 41 |
| Тест compat | 42 | 7 |
| Инструмент | 2 | 1 |

### 17.2. Полный список активных файлов

| Файл | Строки | Категория | Назначение / почему сохраняется |
|---|---|---|---|
| `.idea\modules.xml` | 6 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |
| `.idea\workspace.xml` | 141 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |
| `AGENTS.md` | 3,257,612,616,617,636,637,649,651,652,653,658,662,667,675,683,690,700,705,713,722,729,735,741,751,764,776,786,793,810,824,835,836,848,849,851,857,867,872,883,884,897 | Историческая запись + compat | Журнальные записи о сборках cardflow.exe; шапка обновлена; cardflow.sqlite — compat |
| `android\app\build.gradle.kts` | 18,23 | applicationId | Сохранён для данных Android; namespace изменён |
| `branding\README.md` | 5 | Документ ребрендинга | Намеренно называет прежнее имя и источник иконки |
| `docs\adaptive_generation_report.md` | 1,73 | Исторический отчёт | Диагностика/промпт своего времени |
| `docs\analysis\corpus-provenance.md` | 4 | Исторический отчёт | Диагностика/промпт своего времени |
| `docs\analysis\images-audit.md` | 31,50 | Исторический отчёт | Диагностика/промпт своего времени |
| `docs\api-schema.md` | 151,324,326 | Префикс ключей secure storage | identifier совместимости; в UI не отображается |
| `docs\archive-format.md` | 45 | Legacy app архива | Импорт старых архивов |
| `docs\decisions\ADR-005-database-opening-migrations.md` | 32,43 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-006-zip-archive-format.md` | 23,74,77 | ADR: контракт архива | Legacy-значение meta.app, импорт принимает оба |
| `docs\decisions\ADR-010-parsers.md` | 128 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-012-http-resilience-secrets.md` | 81 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-013-openai-compatible-provider.md` | 63 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-020-provider-catalog-and-accounts.md` | 34 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-028-card-images-daily-limit-and-image-sources.md` | 11 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-029-generation-response-schema-images.md` | 10 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-034-latex-cloze-rendering-and-choice-answers.md` | 11 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-047-export-directory-and-write-denied.md` | 46 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-049-file-import-and-truncated-response.md` | 58,80 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-051-generation-run-persistence-schema-v2.md` | 57,86 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-057-database-recovery-and-best-effort-backup.md` | 61 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-059-storage-degradation-journal-and-media.md` | 24,156 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-078-feed-redesign.md` | 156 | ADR: исторический контракт | Пути/ключи/CI-URL прошлых решений; живые значения сохранены |
| `docs\decisions\ADR-083-tezo-rebranding.md` | 1,6,12,13,16,18,19,20,21,22,23,24,32,33,34,35,36,37,38,39,40,41,42,52,53,54,56,57,58,59,72,78,97 | Документ ребрендинга | Намеренно называет прежнее имя и источник иконки |
| `docs\dependencies.md` | 243 | Историческое доказательство | Ссылка на прежний CI-прогон |
| `docs\openai-compatible.md` | 133 | Префикс ключей secure storage | identifier совместимости; в UI не отображается |
| `docs\parsers.md` | 156 | Историческое доказательство | Ссылка на прежний CI-прогон |
| `docs\prompts\iteration-7.18.md` | 1,4,12,313,413 | Исторический отчёт | Диагностика/промпт своего времени |
| `handoff-info.md` | 1,15 | Исторический журнал | Запись о состоянии проекта до ребрендинга |
| `integration_test\session_smoke_windows_test.dart` | 55 | Временный каталог теста | Префикс временного каталога |
| `ios\Flutter\flutter_export_environment.sh` | 4,5 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |
| `ios\Flutter\Generated.xcconfig` | 3,4 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |
| `ios\Runner.xcodeproj\project.pbxproj` | 386,402,419,434,567,589 | Bundle identifier | Сохранён для данных и обновления установки |
| `lib\api\images\wikimedia_image_provider.dart` | 22 | Внешний URL репозитория | GitHub-remote не переименовывался |
| `lib\api\images\wikipedia_image_provider.dart` | 22 | Внешний URL репозитория | GitHub-remote не переименовывался |
| `lib\data\db\app_data_directory.dart` | 1,5,10,11,26,27,30,44 | Путь/файл данных | cardflow/, cardflow.sqlite — доступ к существующим данным |
| `lib\data\db\app_database.dart` | 13 | Путь/файл данных | cardflow/, cardflow.sqlite — доступ к существующим данным |
| `lib\data\db\database_opener.dart` | 3,5,9,18,37,40,42,46,80,83,197 | Путь/файл данных | cardflow/, cardflow.sqlite — доступ к существующим данным |
| `lib\data\security\secure_api_key_store.dart` | 5,59,60 | Ключи secure storage | cardflow.api_key.* — иначе ключи API станут недоступны |
| `lib\data\transfer\zip_deck_archive_codec.dart` | 599 | Legacy app архива | deckArchiveLegacyAppName — импорт старых .zip |
| `lib\domain\generation\provider_account.dart` | 74 | Идентификатор совместимости | Путь/ключ/имя данных; в UI не отображается |
| `lib\domain\transfer\deck_archive.dart` | 13,18 | Legacy app архива | deckArchiveLegacyAppName — импорт старых .zip |
| `lib\main.dart` | 26,38 | Идентификатор совместимости | Путь/ключ/имя данных; в UI не отображается |
| `lib\ui\settings\about_links.dart` | 12 | Внешний URL репозитория | GitHub-remote не переименовывался |
| `linux\CMakeLists.txt` | 10,13 | APPLICATION_ID | Сохранён для пути данных path_provider_linux |
| `macos\Flutter\ephemeral\flutter_export_environment.sh` | 4,5 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |
| `macos\Flutter\ephemeral\Flutter-Generated.xcconfig` | 3,4 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |
| `macos\Runner.xcodeproj\project.pbxproj` | 398,412,426 | Bundle identifier | Сохранён для данных и обновления установки |
| `macos\Runner\Configs\AppInfo.xcconfig` | 11,14 | Bundle identifier | Сохранён для данных и обновления установки |
| `PROGRESS_slow_20261122.md` | 1,4,14,132,215,323,355,616,620,633,637 | Исторический журнал | Запись о состоянии проекта до ребрендинга |
| `PROGRESS.md` | 1,37,40,609,612,662,698 | Исторический журнал | Запись о состоянии проекта до ребрендинга |
| `SPEC.md` | 1,63 | SPEC (не менялся) | SPEC.md — источник правды владельца; по условию этапа не правился |
| `TASK.txt` | 4,63 | Исторический журнал | Запись о состоянии проекта до ребрендинга |
| `test\guards\branding_test.dart` | 26,34,38,46,58,65,89,97,99,101 | Guard ребрендинга | Проверяет TEZO и legacy-совместимость |
| `test\integration\app_providers_test.dart` | 42 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\cf40_image_target_persistence_test.dart` | 72,382,386,390,414 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\concurrent_sessions_flow_test.dart` | 44 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\cross_mode_contract_flow_test.dart` | 52 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\daily_limits_flow_test.dart` | 43 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\deck_zip_roundtrip_test.dart` | 47 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\feed_session_flow_test.dart` | 29 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\generation_flow_test.dart` | 72 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\generation_scope_flow_test.dart` | 89 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\match_session_flow_test.dart` | 51 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\review_session_flow_test.dart` | 34 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\session_constructor_flow_test.dart` | 39 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\session_time_budget_undo_flow_test.dart` | 37 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\session_undo_after_completion_flow_test.dart` | 43 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\settings_persistence_file_db_test.dart` | 24 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\statistics_flow_test.dart` | 44 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\study_results_phase_undo_flow_test.dart` | 43 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\study_retry_undo_flow_test.dart` | 42 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\study_suspended_eligibility_test.dart` | 40 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\integration\study_undo_statistics_flow_test.dart` | 41 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\live\p_pipeline_live_test.dart` | 96 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\api\parsers\pdfium_bootstrap_test.dart` | 15 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\card_media_sides_data_test.dart` | 50,308,334,336 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\cards\card_image_refresher_test.dart` | 28 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\cards\card_media_test.dart` | 23 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\cards\card_occlusion_repository_test.dart` | 51 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\cards\media_gc_quarantine_test.dart` | 38 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\db\app_data_directory_test.dart` | 8,74 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\data\db\database_recovery_test.dart` | 8,23,27,74,146,197,230 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\data\db\database_writable_probe_test.dart` | 22 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\data\db\migrations\schema_migration_v4_test.dart` | 389,392,398,401 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\data\db\schema_test.dart` | 502,503,519,520,533,538,541,597,603,606,631,642,648,651,686,694,695 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\data\decks\deck_repository_test.dart` | 203 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\generation\drift_generation_card_store_media_degradation_test.dart` | 36 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\generation\drift_generation_card_store_test.dart` | 296 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\generation\drift_generation_job_repository_test.dart` | 106 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\generation\file_picker_document_gateway_test.dart` | 29,137,138 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\generation\image_stage_storage_test.dart` | 48 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\media_integrity_test.dart` | 79,149 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\security\api_key_store_test.dart` | 38,41,43,46,63,74,79,110,122 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\data\settings\drift_app_settings_store_test.dart` | 122 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\transfer\deck_transfer_service_test.dart` | 420 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\transfer\file_picker_gateway_test.dart` | 130 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\transfer\media_store_test.dart` | 21 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\data\transfer\zip_deck_archive_codec_test.dart` | 770,779 | Тест compat | Проверка legacy-путей/ключей/архива |
| `test\unit\domain\settings\app_settings_write_error_test.dart` | 50,88 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\unit\ui\generation_error_message_test.dart` | 253 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `test\widget\app_test.dart` | 242 | Тестовая фикстура | Временный каталог теста или проверка legacy-идентификатора |
| `tool\media_integrity_report.dart` | 4,24 | Инструмент | Ручной отчёт; путь к БД |
| `windows\flutter\ephemeral\generated_config.cmake` | 3,14,16,17,23 | Сгенерированный/IDE | Gitignored; перегенерируется Flutter/IDE |

---

## 18. Git состояние до и после

| Параметр | До | После |
|---|---|---|
| Ветка / HEAD | `main` / `c00a46b` | `main` / `c00a46b` (не менялся) |
| `git status --porcelain` | 537 (126 `M`, 411 `??`) | **1280** записей: 854 `M`, 1 `D`, 425 `??`, 0 staged |
| Staged | 0 | 0 |
| `git diff --stat` | 126 files, +21381/−5851 | 855 files changed, 25890 insertions(+), 10303 deletions(-) |

Свои изменения: 957 `.dart` (package/imports/класс/тесты), 35 иконок,
Android (manifest/Gradle/MainActivity/adaptive XML), iOS/macOS pbxproj/
plist/xcconfig/xib/scheme, Windows CMake/main.cpp/Runner.rc/ico, Linux
CMake/my_application.cc, CI, ARB + сгенерированная l10n, новые тесты и
guard, ADR-083, README/AGENTS/docs, STATE/KNOWN_LIMITATIONS, отчёт.
Ранее существовавшие изменения (126 `M` на baseline) не откатывались: не
использовались `git reset`, `git clean`, `git stash`, массовый checkout,
`git add .`, commit и push. Единственный `D` — перенос `MainActivity.kt`
(старый путь удалён, новый файл лежит в `ru/example/tezo/`).

---

## 19. Ограничения и непроверенные платформы

- **iOS/macOS** — не собраны (нет macOS/Xcode); конфигурации и иконки
  проверены структурно, CI-джобы остаются. L295.
- **Linux** — не собран (нет Linux-тулчейна на Windows-хосте). L296.
- **Windows-миграция** — проверена unit-тестами, копией фактических данных и
  реальным запуском; запуск «поверх» реальной установки владельца вручную
  владельцем ещё не выполнялся. L297.
- **`SPEC.md`** — по условию этапа не менялся; в нём осталось CardFlow. L298.
- **Исторические документы/логи** — сохраняют старое имя как факт. L299.
- Splash-экраны не содержат названия приложения; менять их ради брендинга не
  требовалось.

**Следующее действие:** RM-21 — финальный сквозной аудит TEZO. Не начат.
