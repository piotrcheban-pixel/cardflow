# ADR-085 — Release APK падал при старте: path_provider_android JNI и фиксация 2.2.23

**Статус:** принято (2026-12-08).
**Основание:** RM-21 (release APK аварийно завершался), воспроизведён на эмуляторе
Android 17 (`sdk_gphone64_x86_64`, API 37) при первом запуске собранного
`app-release.apk`.
**Этап:** Release readiness, после ADR-084.

## 1. Симптом

```
F libc: Fatal signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x0
F DEBUG: Abort message: 'JNI is not initialized. Are you trying to invoke a
  Java API from Dart code too early, before 'main()' (such as during Dart
  plugin class registration)?'
#00 libdartjni.so (FindClassUnchecked+86)
#24 libflutter.so
```

Процесс `ru.example.cardflow` (TEZO) падал через ~2 с после старта, до первого
кадра; `pidof` пуст, launcher остаётся верхней Activity. Debug-сборки не
проверялись на этом образе; падение воспроизводилось именно на release APK.

## 2. Причина

`pubspec.lock` содержал `path_provider_android 2.3.1`. Начиная с 2.3.0 плагин
заменяет Pigeon/platform channels на **JNI** (`package:jni`, `jni_flutter`) и
регистрируется как `dartPluginClass: PathProviderAndroid`. В release-сборке
статическая инициализация плагина вызывает `FindClass` через `libdartjni.so`
раньше, чем Flutter инициализирует JNI — отсюда `SEGV` и сообщение
«JNI is not initialized». Пакеты `jni`, `jni_flutter`, `jni_util` попадали в
граф зависимостей только через `path_provider_android 2.3.1`.

## 3. Решение

В `pubspec.yaml` добавлен явный `dependency_overrides`:

```yaml
dependency_overrides:
  path_provider_android: 2.2.23
```

2.2.23 — последняя версия линии 2.2.x на Pigeon/platform channels (до
JNI-переписывания), с теми же публичными API `path_provider`. После
`flutter pub get` пакеты `jni*` исчезли из графа (`Changed 3 dependencies`),
release APK пересобран и проверен запуском на том же эмуляторе.

## 4. Последствия

- Функциональность `path_provider` не меняется: приложение получает те же
  каталоги; JNI-зависимости в APK больше нет.
- Override — осознанная фиксация, а не «заморозка навсегда». Снимать после
  того, как upstream выпустит версию > 2.3.1 с корректной инициализацией JNI и
  она будет проверена release-запуском на устройстве/эмуляторе.
- `docs/dependencies.md` фиксирует версию и причину; `journal/KNOWN_LIMITATIONS.md`
  L306 — условие снятия.
- Debug-сборка не является доказательством: проверка выполняется только на
  release APK (RM-21), как и записано в release-процессе.
