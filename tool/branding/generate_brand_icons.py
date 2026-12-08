#!/usr/bin/env python3
"""Генерация платформенных иконок TEZO из единственного master-файла.

Источник — `branding/tezo_icon_master.png` (побайтовая копия исходника
владельца `Иконка.png`, SHA-256 фиксируется в `branding/icon_manifest.json`).
Скрипт не создаёт новую композицию: он только масштабирует master и
раскладывает его в форматы платформ.

Правила:
- master не изменяется;
- Android: legacy `ic_launcher.png` (48…192) — master целиком; adaptive
  foreground (108…432) — master, вписанный в центральные 72/108 dp
  (видимая область adaptive icon), фон — доминирующий цвет фона master;
- iOS: AppIcon.appiconset, 1024 без alpha (требование App Store);
- macOS: AppIcon.appiconset 16…1024;
- Windows: multi-resolution `.ico` (16…256).

Запуск (из корня репозитория):
    python tool/branding/generate_brand_icons.py

Требуется Pillow (в окружении DSH есть). Скрипт детерминирован: без
временных меток и случайности.
"""

from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
MASTER = ROOT / "branding" / "tezo_icon_master.png"
MANIFEST = ROOT / "branding" / "icon_manifest.json"

# Видимая область adaptive icon Android — центральные 72 dp из 108 dp.
ADAPTIVE_VISIBLE_FRACTION = 72 / 108
ADAPTIVE_SIZES = {
    "mdpi": 108,
    "hdpi": 162,
    "xhdpi": 216,
    "xxhdpi": 324,
    "xxxhdpi": 432,
}
LEGACY_SIZES = {
    "mdpi": 48,
    "hdpi": 72,
    "xhdpi": 96,
    "xxhdpi": 144,
    "xxxhdpi": 192,
}
IOS_ICONS = {
    "Icon-App-20x20@1x.png": 20,
    "Icon-App-20x20@2x.png": 40,
    "Icon-App-20x20@3x.png": 60,
    "Icon-App-29x29@1x.png": 29,
    "Icon-App-29x29@2x.png": 58,
    "Icon-App-29x29@3x.png": 87,
    "Icon-App-40x40@1x.png": 40,
    "Icon-App-40x40@2x.png": 80,
    "Icon-App-40x40@3x.png": 120,
    "Icon-App-60x60@2x.png": 120,
    "Icon-App-60x60@3x.png": 180,
    "Icon-App-76x76@1x.png": 76,
    "Icon-App-76x76@2x.png": 152,
    "Icon-App-83.5x83.5@2x.png": 167,
    "Icon-App-1024x1024@1x.png": 1024,
}
MACOS_ICONS = {
    "app_icon_16.png": 16,
    "app_icon_32.png": 32,
    "app_icon_64.png": 64,
    "app_icon_128.png": 128,
    "app_icon_256.png": 256,
    "app_icon_512.png": 512,
    "app_icon_1024.png": 1024,
}
WINDOWS_ICO_SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def resized(master: Image.Image, size: int) -> Image.Image:
    """Master целиком в квадрате size×size, без обрезки и без alpha."""
    return master.resize((size, size), Image.Resampling.LANCZOS)


def adaptive_foreground(master: Image.Image, canvas: int) -> Image.Image:
    """Master в центральных 72/108 dp на прозрачном холсте 108 dp."""
    content = max(1, round(canvas * ADAPTIVE_VISIBLE_FRACTION))
    scaled = master.resize((content, content), Image.Resampling.LANCZOS)
    layer = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    offset = (canvas - content) // 2
    layer.paste(scaled.convert("RGBA"), (offset, offset))
    return layer


def dominant_background(master: Image.Image) -> tuple[int, int, int]:
    """Доминирующий цвет фона master (по уменьшенной копии)."""
    sample = master.resize((256, 256), Image.Resampling.NEAREST)
    colors = sample.getcolors(maxcolors=256 * 256)
    assert colors, "не удалось определить фон master"
    return max(colors, key=lambda item: item[0])[1]


def save_png(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="PNG", optimize=True)


def main() -> int:
    if not MASTER.exists():
        print(f"Нет master-файла: {MASTER}", file=sys.stderr)
        return 1
    master = Image.open(MASTER)
    if master.format != "PNG" or master.size[0] != master.size[1]:
        print("Master должен быть квадратным PNG", file=sys.stderr)
        return 1
    if master.mode != "RGB":
        print(f"Ожидался RGB master, получен {master.mode}", file=sys.stderr)
        return 1

    outputs: list[Path] = []

    # --- Android legacy ---
    android_res = ROOT / "android" / "app" / "src" / "main" / "res"
    for density, size in LEGACY_SIZES.items():
        path = android_res / f"mipmap-{density}" / "ic_launcher.png"
        save_png(resized(master, size), path)
        outputs.append(path)

    # --- Android adaptive foreground ---
    for density, canvas in ADAPTIVE_SIZES.items():
        path = android_res / f"mipmap-{density}" / "ic_launcher_foreground.png"
        save_png(adaptive_foreground(master, canvas), path)
        outputs.append(path)

    background = dominant_background(master)
    color_hex = "#{:02X}{:02X}{:02X}".format(*background)
    values_dir = android_res / "values"
    values_dir.mkdir(parents=True, exist_ok=True)
    color_xml = values_dir / "ic_launcher_background.xml"
    color_xml.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        f'    <color name="ic_launcher_background">{color_hex}</color>\n'
        "</resources>\n",
        encoding="utf-8",
    )
    outputs.append(color_xml)

    anydpi = android_res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    adaptive_xml = anydpi / "ic_launcher.xml"
    adaptive_xml.write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<adaptive-icon xmlns:android=\"http://schemas.android.com/apk/res/android\">\n"
        '    <background android:drawable="@color/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )
    outputs.append(adaptive_xml)

    # --- iOS ---
    ios_icons = ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for name, size in IOS_ICONS.items():
        # App Store: иконка 1024 без alpha-канала.
        save_png(resized(master, size), ios_icons / name)
        outputs.append(ios_icons / name)

    # --- macOS ---
    macos_icons = ROOT / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    for name, size in MACOS_ICONS.items():
        save_png(resized(master, size), macos_icons / name)
        outputs.append(macos_icons / name)

    # --- Windows ---
    ico_path = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
    ico_path.parent.mkdir(parents=True, exist_ok=True)
    master.resize((256, 256), Image.Resampling.LANCZOS).save(
        ico_path, format="ICO", sizes=WINDOWS_ICO_SIZES
    )
    outputs.append(ico_path)

    # --- Манифест и проверки ---
    entries = []
    for path in outputs:
        entry = {
            "path": path.relative_to(ROOT).as_posix(),
            "bytes": path.stat().st_size,
            "sha256": sha256(path),
        }
        if path.suffix in {".png", ".ico"}:
            image = Image.open(path)
        if path.suffix == ".png":
            entry["width"] = image.size[0]
            entry["height"] = image.size[1]
            entry["mode"] = image.mode
            if path.name == "ic_launcher_foreground.png":
                # Поля холста adaptive icon прозрачны, центр — содержимое master.
                alpha = image.convert("RGBA").getchannel("A")
                width = image.size[0]
                assert alpha.getpixel((0, 0)) == 0
                assert alpha.getpixel((width - 1, width - 1)) == 0
                assert alpha.getpixel((width // 2, width // 2)) == 255
        elif path.suffix == ".ico":
            entry["sizes"] = [f"{w}x{h}" for w, h in sorted(image.info.get("sizes", []))]
        entries.append(entry)

    manifest = {
        "source": "branding/tezo_icon_master.png",
        "source_sha256": sha256(MASTER),
        "source_size": list(master.size),
        "source_mode": master.mode,
        "adaptive_background": color_hex,
        "generated_by": "tool/branding/generate_brand_icons.py",
        "outputs": sorted(entries, key=lambda item: item["path"]),
    }
    MANIFEST.write_text(
        json.dumps(manifest, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )

    print(f"master: {MASTER.relative_to(ROOT)} ({master.size[0]}x{master.size[1]})")
    print(f"adaptive background: {color_hex}")
    print(f"outputs: {len(outputs)}; manifest: {MANIFEST.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
