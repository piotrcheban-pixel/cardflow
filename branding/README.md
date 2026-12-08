# Брендинг TEZO — исходник иконки

Единственный master-файл приложения — `tezo_icon_master.png` в этом каталоге.

- Происхождение: `C:\Users\piotr\OneDrive\Desktop\CardFlow\Иконка.png` (файл
  владельца, в корне репозитория).
- SHA-256 master и исходника до и после ребрендинга:
  `77278406BA2E698E7B11969379E3DD70CF4810020C138A746CB747D65E49A906`.
- Копия побайтовая (`Get-FileHash` совпадает); исходный файл не изменялся.
- Формат: PNG, 2880×2880, RGB (alpha-канала нет), квадрат 1:1.

Мастер **не редактируется**. Платформенные производные создаются скриптом:

```sh
python tool/branding/generate_brand_icons.py
```

Скрипт только масштабирует master (LANCZOS) и раскладывает его в:

- Android: legacy `mipmap-*/ic_launcher.png` (48…192 px) и adaptive
  `mipmap-*/ic_launcher_foreground.png` (108…432 px, master в центральных
  72/108 dp — видимой области adaptive icon), `mipmap-anydpi-v26/ic_launcher.xml`,
  `values/ic_launcher_background.xml` (доминирующий цвет фона master — `#3E55FC`);
- iOS: `AppIcon.appiconset` (20…1024 px, без alpha);
- macOS: `AppIcon.appiconset` (16…1024 px);
- Windows: `windows/runner/resources/app_icon.ico` (16…256 px).

`icon_manifest.json` фиксирует SHA-256 и размеры всех производных — его
перегенерирует тот же скрипт. `preview_platform_icons.png` — визуальная
сводка (не используется сборкой).

Композиция не меняется: ни текст, ни цвета, ни пропорции, ни обрезка.
