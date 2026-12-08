# ADR-083 — Ребрендинг CardFlow → TEZO: имя, идентификаторы, иконка и совместимость данных

**Статус:** принято (2026-12-07).
**Основание:** решение владельца о смене названия приложения на **TEZO** и
использовании единственного исходника иконки
`C:\Users\piotr\OneDrive\Desktop\CardFlow\Иконка.png`.
**Этап:** самостоятельный этап между RM-20 и RM-21; поведение приложения
(FSRS, сессии, статистика, генерация, импорт) не меняется.

## 1. Контекст

Название `CardFlow` использовалось в пользовательских строках (ARB, заголовки
платформ), в Dart package (`package:cardflow/...`), в именах исполняемых файлов
и в технических идентификаторах, часть которых связана с хранением данных:

- Android `applicationId = ru.example.cardflow` определяет каталог данных
  `/data/data/<applicationId>`; смена = другая установка без доступа к данным;
- iOS/macOS `PRODUCT_BUNDLE_IDENTIFIER = ru.example.cardflow` определяет
  контейнер данных; Linux `APPLICATION_ID = ru.example.cardflow` —
  каталог `path_provider`; Windows `ProductName = cardflow` в VERSIONINFO —
  `%APPDATA%\ru.example\cardflow`;
- SQLite-файл `cardflow.sqlite` и подкаталог `cardflow/` внутри application
  support; префикс ключей API в secure storage `cardflow.api_key.<id>`;
- публичный формат экспорта `.zip`: `meta.app = "CardFlow"` (ADR-006).

## 2. Решение

### 2.1. Меняем

| Что | Было | Стало |
|---|---|---|
| Пользовательское имя (ARB `appTitle`, About, заголовки) | CardFlow | **TEZO** |
| Dart package и импорты | `package:cardflow/...` | `package:tezo/...` |
| Корневой виджет | `CardFlowApp` | `TezoApp` |
| Android `namespace` | `ru.example.cardflow` | `ru.example.tezo` |
| Windows exe / VERSIONINFO | `cardflow.exe`, `ProductName=cardflow` | `tezo.exe`, `ProductName=TEZO` |
| macOS `PRODUCT_NAME` | `cardflow` | `TEZO` |
| Linux window title / binary | `cardflow` | `TEZO` / `tezo` |
| Live-test env vars | `CARDFLOW_LIVE_*` | `TEZO_LIVE_*` |
| Экспорт: `meta.app`, fallback имени | `CardFlow`, `cardflow.zip` | `TEZO`, `tezo.zip` |
| User-Agent поиска изображений | `CardFlow/1.0` | `TEZO/1.0` |
| Временные каталоги/логи | `cardflow-*`, `cardflow.*` | `tezo-*`, `tezo.*` |
| Иконки всех платформ | старые/шаблонные | из master `Иконка.png` |

### 2.2. Сохраняем как идентификаторы совместимости

Переименование этих значений либо теряет доступ к данным пользователя, либо
не даёт видимой выгоды (путь/ключ не отображается в интерфейсе):

| Идентификатор | Значение | Причина |
|---|---|---|
| Android `applicationId` | `ru.example.cardflow` | установка и каталог данных Android |
| iOS/macOS bundle identifier | `ru.example.cardflow` | контейнер данных; App Store ID |
| Linux `APPLICATION_ID` | `ru.example.cardflow` | каталог данных `path_provider_linux` |
| Windows `CompanyName` | `ru.example` | организация, не бренд |
| SQLite-файл | `cardflow.sqlite`, `.bak`, `.corrupted_*` | путь существующих данных и ADR-005/057 |
| Подкаталог данных | `cardflow/` | путь существующих данных и медиа |
| Ключи secure storage | `cardflow.api_key.<id>` | иначе пользователь потеряет сохранённые ключи API |
| GitHub remote | `github.com/piotrcheban-pixel/cardflow` | реальный адрес репозитория |

Исторические документы (журналы, отчёты, ADR старше этого) сохраняют прежнее
имя как факт своего времени; это не активный брендинг.

### 2.3. Windows: миграция каталога данных

`ProductName` изменён, поэтому `path_provider` у существующей установки вернёт
новый каталог `%APPDATA%\ru.example\TEZO`. До открытия БД
`resolveAppSupportDirectory` (`lib/data/db/app_data_directory.dart`):

1. ничего не делает на не-Windows и на чистой установке TEZO;
2. если в новом каталоге уже есть БД — миграция не повторяется (идемпотентность);
3. копирует `<старый>/cardflow` в staging-каталог, сверяет SHA-256 файла БД,
   затем атомарно переименовывает staging в целевой каталог;
4. старый каталог **не удаляется** ни при каком исходе;
5. при сбое (нет места, копия не совпала, каталог занят) приложение продолжает
   работать на старом каталоге; миграция повторится при следующем запуске;
6. незавершённые staging-каталоги прошлых запусков удаляются только по
   префиксу `cardflow.migrating-`; чужие каталоги не трогаются.

На Android/iOS/macOS/Linux путь данных не меняется: сохранены
`applicationId`, bundle identifier и `APPLICATION_ID`.

### 2.4. Иконка

Единственный master — `branding/tezo_icon_master.png` (побайтовая копия
`Иконка.png`, SHA-256
`77278406BA2E698E7B11969379E3DD70CF4810020C138A746CB747D65E49A906`).
Производные создаёт `tool/branding/generate_brand_icons.py`; список и хеши —
`branding/icon_manifest.json`. Композиция не меняется: Android adaptive
foreground — master, вписанный в видимые 72/108 dp; фон adaptive icon —
доминирующий фон master (`#3E55FC`).

## 3. Последствия

- Пользовательские данные существующих установок сохраняются; на Windows
  появляется копия в новом каталоге, старый остаётся страховкой.
- Старые `.zip`-архивы (`meta.app = "CardFlow"`) импортируются; новые
  экспортируются с `"TEZO"`.
- Ключи API существующих установок продолжают читаться (префикс не изменён).
- Сборки Windows/Android/Linux используют новый бренд; macOS/iOS проверяются
  структурно и CI (на Windows-хосте их собрать нельзя).
- SPEC.md и поведение приложения не менялись; RM-21 не начинался.
