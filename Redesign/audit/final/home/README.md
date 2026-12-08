# REDESIGN-25 — home design exploration (artifact index)

**Design only. Flutter-код не изменялся. Реализация не начата.**

Главный документ: [`HOME_REDESIGN_CONCEPTS.md`](HOME_REDESIGN_CONCEPTS.md).

## Что здесь

| Путь | Что |
|---|---|
| `HOME_REDESIGN_CONCEPTS.md` | анализ, 3 концепции, сравнение, состояния 0/1/5, адаптивность, риски, Stitch-ссылки |
| `contact_sheet_mobile.png` | 3 концепции × 0/1/5 колод, 360×800 |
| `contact_sheet_desktop.png` | 3 концепции × 0/1/5 колод, 1280×800 |
| `contact_sheet_five_decks.png` | сравнение A/B/C на 5 колодах: 360 и 1280 |
| `contact_sheet_current_vs_new.png` | текущий Flutter-экран vs C на 360/1280 |
| `contact_sheet_adaptation.png` | C на 320/360/390/430/800/1600 и 130/150 % |
| `contact_sheet_stitch_raw.png` | 6 raw-экранов, сгенерированных Stitch (до точной калибровки) |
| `renders/` | 18 точных кадров (9 mobile ×2, 9 desktop) + адаптивные рендеры |
| `stitch_raw/` | 18 raw-скриншотов Stitch |
| `stitch_html/` | 18 static HTML, загруженных в Stitch screens |
| `stitch_screens.json` | project ID, design system ID, screen ID, screenshot file ID |
| `source/home.html` | параметрический макет: `#A,5,1` = концепция A, 5 колод, 100 % |
| `source/shot.js` | точный Playwright-рендер (viewport 360×800 / 1280×800) |
| `source/snapshot.js` | static HTML для Stitch screen |
| `source/make_sheets.py` | сборка контактных листов |
| `source/download_stitch_raw.py` | скачивание raw-скриншотов |
| `source/upload_stitch.py` | загрузка канонических PNG+HTML в screen ID |

## Stitch

- Проект: `projects/1125964167983052639` — <https://stitch.withgoogle.com/projects/1125964167983052639>
- Design system: `assets/15306790612504950679`
- Старый проект `projects/5894572234049879537` и DS `assets/9044246302736534310` проверены,
  но **не перезаписывались**.
- Все 18 screen ID — в `HOME_REDESIGN_CONCEPTS.md` §13.3 и `stitch_screens.json`.
- Raw-кадры Stitch и точные кадры разделены; в те же screen ID загружены точные
  360×800/1280×800 (выборочная SHA-256 проверка совпала).

## Воспроизведение точных кадров

Требуется локальный Chrome + Playwright (пакет в npm-кэше) и Node:

```powershell
$env:NODE_PATH = 'C:\Users\<user>\AppData\Local\npm-cache\_npx\<hash>\node_modules'
node source/shot.js "file:///.../source/home.html#C,5,1" "renders/C_mobile_5.png" 360 800 2
node source/shot.js "file:///.../source/home.html#C,5,1" "renders/C_desktop_5.png" 1280 800 1
python source/make_sheets.py
```

`home.html` использует локальные `assets/fonts/Manrope-Variable.ttf` и
`Inter-Variable.ttf`; абсолютный путь к `CardFlow/assets/fonts` прописан в CSS.
