# Runtime-проверка Generation Harness (ручная, без платных вызовов)

Здесь лежат доказательства реального запуска TEZO на Android-эмуляторе и
локальный **scripted** OpenAI-совместимый сервер. Это не модель: сервер
возвращает детерминированные карточки, чтобы проверить транспорт, схему A8.4,
цикл количества, extraction и разрешение `image_id` на устройстве.

## Запуск

```powershell
# 1. Эмулятор (AVD создаётся вручную; system image android-37 google_apis_playstore)
$sdk='C:\Users\piotr\AppData\Local\Android\Sdk'
& "$sdk\emulator\emulator.exe" -avd tezo -no-window -no-audio -no-boot-anim -gpu swiftshader_indirect

# 2. Scripted-сервер на хосте (эмулятор видит его как 10.0.2.2:8787)
$env:FAKE_EXCERPT='Электродвигатель преобразует электрическую энергию в механическую работу за счёт вращающегося магнитного поля статора.'
python orchestration/runtime/fake_llm_server.py

# 3. Тест на устройстве (debug: cleartext разрешён только в debug-манифесте)
fvm flutter test integration_test/fake_provider_generation_test.dart -d emulator-5554
```

Тест проверяет на Android:

1. prompt-only заказ **50** → ровно 50 карточек (сервер отдаёт по 10, приложение
   добирает; 5 HTTP-запросов, `shortfall=0`);
2. extraction → дословные пары, **ноль** HTTP-вызовов;
3. изображение документа → `image_id` разрешается в байты карточки;
4. кросс-документ: текст из A + изображение из B → байты карточки.

## UI-путь (prompt-only), проверено вручную

Debug-сборка, аккаунт `Fake Local` внедрён в `generation.providers` debug-БД
(экран настроек провайдера не участвовал):

1. экран «ИИ-генерация» → 50 карточек → тема → «Сгенерировать»;
2. предпросмотр «50 из 50» (`30-generation-running.png`);
3. «Импортировать все» → колода показывает 50 карточек (`31-imported-50.png`);
4. release APK установлен поверх, данные сохранены (`52-release-restored.png`);
5. отдельные AVD **API 36 (Android 16)**, **API 26 (Android 8.0)**, **API 35 (Android 15, edge-to-edge)** **API 30 (Android 11)**, **API 31 (Android 12)**, **API 33 (Android 13)**, **API 32 (Android 12L)** и **API 34 (Android 14)**: release APK — запуск, колода/карточка, Feed, force-stop/restart (`60`–`69-api36-*.png`, `70`–`81-api26-*.png`, `90`–`94-api35-*.png`, `100`–`109-api30-*.png`, `120`–`125-api34-*.png`, `130`–`135-api31-*.png`, `140`–`146-api33-*.png`, `150`–`153-api32-*.png`, `160`–`163-api28-*.png`, `170`–`175-api29-*.png`, `180`–`183-api27-*.png`, `200`–`203-api24-*.png`, `210`–`213-api25-*.png`).

UI extraction и изображений документов вручную не прогонялись (ввод кириллицы
через ADB на Android 17 недоступен без сторонней IME); их покрывают
интеграционные тесты на runner-уровне.

## Важно

- `android/app/src/debug/AndroidManifest.xml` разрешает `usesCleartextTraffic`
  **только для debug**. Release-манифест cleartext не разрешает; release APK
  проверялся отдельно (скриншоты `01`–`18`).
- Сервер и эти тесты не входят в обычный `fvm flutter test`; запускать вручную.
- Живой провайдер (реальная модель) этим не заменяется: ответы scripted.
  Gate 2/5 в release-отчёте остаются PARTIAL до live-прогона владельца.
