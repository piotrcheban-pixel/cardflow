# SCREENSHOT_INDEX — REDESIGN-18 · финальный интеграционный аудит

Реальные Flutter-рендеры (не мокапы): `matchesGoldenFile` на смонтированном
`MaterialApp` приложения с фейковым data-слоем и реальными шрифтами
(Inter, Manrope, MaterialIcons, KaTeX). DPR 2 на телефонах (1 на ≥ 1000 px).

**Всего: 389 PNG.** Корень — `screenshots/`.

Имя файла: `<состояние>_<ширина>x<высота>_<масштаб>pct.png`
(например, `classic_answer_320x720_150pct.png` — 320 × 720 при 150 %).

---

## 1. Матрица экранов

| Каталог | PNG | Что покрыто | Viewports / масштабы |
|---|---|---|---|
| `A_home` | 51 | главная: 5 колод, 10 колод, 1 колода, пусто, длинное имя, поиск, поиск без результата, фильтры due/new/studied, лист «⋯», архив (список/пусто/меню восстановления) | 320/360/390/430/800/1280 × 100 %, 320/360/390/430 × 130/150 % |
| `A_deck` | 9 | экран колоды, форма карточки | 320/360/390/800/1280, 320/360 × 150 % |
| `A_dialogs` | 8 | диалог создания колоды, лист режимов колоды | 320/390/1280, 320 × 150 % |
| `B_classic` | 68 | Classic: вопрос/ответ, short, longwords, image, formula, cloze, диалог выхода, завершение, time-up, пусто | 320/360/390/430/800/1280 × 100 %, телефоны × 130/150 % |
| `C_feed` | 68 | Лента: вопрос/ответ/длинный ответ, image, image both sides, formula, longwords, short, конец ленты, пусто | те же 6 viewports × 100 %, телефоны × 130/150 % |
| `D_practice` | 36 | Practice: вопрос/ответ/завершение/пусто | 6 viewports × 100 %, телефоны × 130/150 % |
| `E_test` | 22 | Тест: вопрос, ответ, итоги, пусто, длинный текст | 320 × 150 %, 360 × 150 %, 390, 800, 1280 |
| `E_typing` | 12 | Ввод: вопрос, неверный ответ, длинный текст | 320 × 150 %, 360 × 150 %, 390, 800, 1280 |
| `E_match` | 12 | Пары: старт, выбранная плитка, длинный текст | 320 × 150 %, 360 × 150 %, 390, 800, 1280 |
| `E_truefalse` | 12 | Верно/Неверно: утверждение, ответ, длинный текст | 320 × 150 %, 360 × 150 %, 390, 800, 1280 |
| `F_generation` | 11 | экран генерации: старт, документ, без ключа | 320 × 150 %, 360 × 150 %, 390, 800, 1280 |
| `F_preview` | 18 | предпросмотр: источники, без источников, цитата, добавление изображения, ошибка сети | 320 × 150 %, 360 × 150 %, 390, 800, 1280 |
| `G_navigation` | 19 | оболочка: главная/настройки, Drawer, рейка раскрыта | 320 × 150 %, 390, 640, 800, 1024, 1280, 1600 |
| `G_shell` | 8 | настройки и статистика | 320 × 150 %, 390, 800, 1280 |
| `H_completion` | 4 | Feed time-up | 320 × 150 %, 390, 800, 1280 |

## 2. Сценарии (`scenarios/`, 23 PNG)

| Файл | Сценарий |
|---|---|
| `s1_deck_empty.png` | S1: колода без карточек после создания |
| `s1_classic_question.png`, `s1_classic_answer.png`, `s1_completion.png` | S1: Classic вопрос → ответ (с перекрывающим сообщением) → завершение |
| `s2_feed_question.png`, `s2_feed_answer.png`, `s2_feed_end.png` | S2: Лента вопрос → ответ → конец |
| `s3_practice_completion.png`, `s3_practice_rerun.png` | S3: завершение Practice и повторный запуск |
| `s4_test_question.png`, `s4_test_results.png` | S4: Тест, итог «Верно: 4 из 4» |
| `s5_typing_question.png`, `s5_typing_results.png` | S5: Ввод ответа, итоги |
| `s6_match_start.png`, `s6_match_completed.png` | S6: Пары, старт и завершение |
| `s7_truefalse_results.png` | S7: итоги Верно/Неверно |
| `s8_generation_preview.png`, `s8_generation_back.png` | S8: предпросмотр с источниками/изображением и возврат |
| `s9_phone_statistics.png`, `s9_rail_collapsed.png`, `s9_rail_expanded.png`, `s9_desktop_sidebar.png` | S9: навигация на телефоне/рейке/десктопе |
| `s10_classic_150_during.png` | S10: смена масштаба на 150 % во время сессии |

## 3. Инварианты (`invariants/`, 4 PNG)

`i2_double_rating.png` (двойное нажатие → одна запись),
`i4_after_cancel.png` (отмена выхода сохраняет ответ),
`i5_constructor_cta.png` (CTA «К конструктору» при запуске из конструктора),
`i8_feed_end.png` (конец ленты без разбивки оценок).

## 4. Подтверждённые проблемы (`regressions/`, 4 PNG)

| Файл | Находка |
|---|---|
| `r1_snackbar_over_dock.png` | **AUD-18-01 (P2):** сообщение `(0,774)–(390,844)` полностью перекрывает «Показать ответ» `(20,780)–(370,832)` |
| `r2_latex_overflow.png` | **AUD-18-02 (P1):** LaTeX на 320 × 720 × 150 % — `RenderLine overflowed by 9.9 px` |
| `r3_session_notice.png` | положительная проверка: in-flow сообщение сессии `(20,596)–(370,656)` **не** перекрывает панель оценок `(20,756)–(191,814)` |
| `r4_completion_320_150.png` | **AUD-18-03 (P2):** CTA завершения `(16,691)–(304,739)` при высоте 720 — нижние 19 px ниже сгиба |

## 5. Визуальные подтверждения P2/P3 из матрицы

- **AUD-18-04** — `A_home/home_many_320x720_150pct.png` (сравн. с
  `home_many_320x720_130pct.png`).
- **AUD-18-05** — `B_classic/classic_completion_320x720_150pct.png`.
- **AUD-18-06** — `B_classic/classic_answer_320x720_150pct.png`.
- **AUD-18-07** — `F_generation/generation_initial_320x720_150pct.png`.
- **AUD-18-08** — `F_preview/preview_addimage_390x844_100pct.png`.
- **AUD-18-09** — `scenarios/s4_test_results.png`,
  `E_test/test_results_390x844_100pct.png`.

## 6. Целостность выборки

- Числа в `evidence/matrix.tsv` (313) и `evidence/matrix2.tsv` (45) взаимно
  однозначны с PNG в каталогах A…H (358 = 51+9+8+68+68+36+22+12+12+12+11+18+19+8+4).
- `scenarios/` (23), `invariants/` (4), `regressions/` (4) —
  `evidence/scenarios.tsv`, `evidence/invariants.tsv`, `evidence/repro.tsv`.
- 389 = 358 + 23 + 4 + 4.
- Изображения предыдущих этапов (`Redesign/audit/final/screenshots/`,
  `fixes/wave{1,2,3}/`) не дублировались и не изменялись.
