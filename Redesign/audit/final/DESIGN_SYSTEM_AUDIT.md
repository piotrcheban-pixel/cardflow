# DESIGN_SYSTEM_AUDIT — токены, типографика, компоненты

Основа: `lib/ui/theme/app_tokens.dart` (738 строк), `app_typography.dart`,
`app_theme.dart`, локальные фасады `review/classic/classic_study_theme.dart`,
`review/feed/feed_theme.dart`, `review/completion/session_completion_theme.dart`,
`review_toolbar.dart`, `components/*`. Проверены реальные рендеры
(`screenshots/`) и guard-тест контраста.

## 1. Цвет

| Роль | Значение (light) | Где |
|---|---|---|
| primary | `#1E4FD8` | всё приложение, кроме главной |
| primary (Deck First) | `#315DEB` (`AppColors.deckPrimary`) | главная, карточки Deck First, Feed-акцент |
| surface/canvas | `#F8F7F2` тёплый | главная, Classic, Feed |
| surface (обычный) | нейтральный `#F7F8FA`-диапазон | настройки, статистика, Study-режимы |
| secondary | `#0F6B5C` (тёмно-зелёный) | прогресс, успех, «Легко» |
| mint surface | пастельный зелёный (`deckMint*`) | монограммы, ответ Feed, completion |
| error | красный Material | «Не знаю», ошибки |
| tertiary | янтарный | предупреждения плана |

- **Хардкод цветов:** `Color(0x…)` встречается **109 раз, все — в
  `app_tokens.dart`**. В экранах литералов нет: экраны берут токены. Это
  сильная сторона.
- **Два primary:** `#1E4FD8` (глобальный) и `#315DEB` (Deck First). На
  соседних экранах «Мои колоды» → «Колода» синий меняется на ~10 % светлоты.
  Это осознанное решение ADR-077 (локальная палитра), но визуально это один и
  тот же акцент в двух оттенках — `DS-01`.
- **Зелёный — второй акцент, а не случайность:** прогресс главной, сегменты
  Classic, полоса «Изучено», «Легко», completion-печать. Один и тот же
  `deckMintFill`/`secondary`, поэтому «зелёный прогресс при синем primary» —
  не баг, а язык продукта.
- **Тёмная тема:** производные токены; главная отрендерена (`home_390x844_dark.png`)
  и читается. Classic/Feed/Completion отдельного тёмного макета не имеют.

## 2. Типографика

| Роль | Семейство / размер | Токен |
|---|---|---|
| H1 главной | Manrope 700, 24/30 | `deckTitle` |
| Имя колоды | Manrope 700, 19/24 | `deckName` |
| KPI-цифры | Manrope 700, 18/22 | `deckMetricValue` |
| Caps-подписи | Inter 700, 12 px, uppercase | `deckLabel` (минимум 12 px, Q5) |
| Вопрос Classic | Manrope 700, 31/42 | `studyQuestion` |
| Ответ Classic | Inter 400, 22/33 | `studyAnswer` |
| Эхо вопроса | Manrope 600, 17/24 | `studyEcho` |
| Feed-вопрос | Manrope-крупный (poster) | `feed*` |
| Completion H1 | Manrope 700, крупный | `completion*` |
| Study-режимы (Тест и др.) | глобальный `TextTheme` (Inter) | — |

- Иерархия заголовков выдержана: H1 → секция → тело → caps. **Исключение:**
  Settings/Statistics на 150 % ломают caps-подписи посреди слова (`CF-09`).
- Перенос длинных названий: колоды — 2 строки + ellipsis (карточка);
  предпросмотр — заголовок и бейджи режутся (`CF-09`, `CF-10`).
- Формулы/числа: KaTeX через `Math.tex`; tabular figures для KPI.
- **Manrope и Inter** подключены как ассеты (OFL), кириллица есть; в golden
  подкладываются явно. Дислексия: `AppTheme.dyslexiaFontFamily = 'OpenDyslexic'`,
  переключаются оба семейства; проверено guard-тестом
  `test/guards/decks_contrast_test.dart` и `app_settings_applied_test.dart`.
  **Рендер дислексии в этой матрице не снят** (см. §6).

## 3. Радиусы, отступы, высоты

| Токен | Значение | Где |
|---|---|---|
| `AppRadii.sm/md/lg/input` | 8 / 12 / 16 / 12 | общие |
| карточка Deck First | 20 | `DeckShowcaseCard` |
| Classic-сцена | 24 | `classic_study_card` |
| Feed-постер | 20–24 | `feed_theme` |
| completion-лист | 28–32 | `session_completion_theme` |
| поля/кнопки | 48–56 px; чипы 34 (зона 44) | — |

Отступы кратны 4 (4/8/12/16/20/24). Экранные поля: 20 на телефоне (Deck First),
24 на десктопе. **Единая шкала соблюдается**, локальные отклонения — только
радиусы сцен (20/24/28 — задуманы как разные «плотности»).

## 4. Компоненты: где общие, где дубли

| Элемент | Реализаций | Оценка |
|---|---|---|
| Карточка колоды | 2: `DeckShowcaseCard` (главная) и `AppDeckCardTile` (архив/список) | Осознанно (Q: архив не менялся). Визуально это два разных продукта: витрина с «Учить», прогрессом; архив — плотная строка. `DS-02` |
| Карточка сессии | 3: `ClassicStudyCard`, `FeedCardView`, `SessionCard` (Practice/Study) | Главный источник расхождения. Classic и Feed — новые, Practice — старая (`CF-16`, `CF-17`) |
| Панель оценок | 2: `ClassicControlDock` (2×2, вне карточки) и `ReviewToolbar` внутри `SessionCard` (Practice) | Разная геометрия одного действия |
| Прогресс | 4: сегменты Classic, полоса `AppProgressBar`, рейка Feed, полоса completion | Семантика разная (позиция/оценено/посещения) — допустимо, но визуально 3 языка |
| Пустое состояние | `ReviewEmptyView`, `ReviewCompletionEmptyView`, `FeedEmptyView`, `AppEmptyState` | 4 реализации, две используют «печать успеха» |
| Диалоги | `showAppDialog`, `showAppSheet`, `showAppDetentSheet` | Единая обёртка, одна ручка — хорошо |
| Чипы фильтра | `AppFilterChip` | Один компонент — хорошо |
| Кнопки | `AppButtons.large`, `FilledButton`, `OutlinedButton` | Единый стиль |
| Поля | `InputDecoration` из темы; форма карточки и генерации | Одинаковы |
| Переключатели | M3 `Switch`; `SegmentedButton` для темы/движения | Одинаковы |
| Иконки | MaterialIcons, размеры `AppSizes.icon*` | Единый набор |

**Вывод:** общая система есть, но четыре обновлённых блока ввели свои
фасады (`classic_study_theme`, `feed_theme`, `session_completion_theme`,
`AppColors.deck*`). Это не хаос, а слои поверх токенов; риск — дрейф и
несовпадение в мелочах (синий, радиусы, отступы доков).

## 5. Движение, тени, состояния

- `AppDurations` + `AppMotion.reduce`; переворот Classic/Feed — 320 мс;
  `reduced motion` — мгновенно. Постоянных анимаций нет (ADR-045).
- Тени: главная — мягкая `BoxShadow`; Classic — тень только в покое, вне
  вращающегося `Transform`; Feed — постоянная на обёртке.
- Состояния ошибок: `AppErrorState` (главная), `FeedErrorView` (лента),
  snackbar (генерация), inline (форма карточки) — **4 разных языка ошибки**
  (`DS-03`).
- Пустые состояния: единый текст-стиль, но иконки разные (книга, печать,
  конверт) и CTA — от одного до трёх. Это допустимо, но «печать с галочкой»
  на «нет карточек» семантически неверна (`CF-23`).

## 6. Проверка Manrope / Inter / M3E / дислексии

| Требование | Факт | Проверка |
|---|---|---|
| Manrope — только заголовки/цифры Deck First и Classic/Feed | да, `AppTypography.deck*`/`study*`; тело — Inter | токены + рендеры |
| Inter — тело, кнопки, чипы | да | рендеры |
| M3E — только через `lib/ui/m3e/` | да; `material_3_expressive` больше нигде не импортируется | guard `architecture_test` |
| Дислексия переключает **оба** семейства | да, `AppTheme.light(dyslexiaFont: true)`; guard проверяет `fontFamily` | `decks_contrast_test` |
| Дислексия на новых экранах | `deckDisplayFamily`/`deckTextFamily` читают `bodyMedium.fontFamily`; Study/Feed-токены используют `AppTheme` family | код |
| M3E-тема не перекрывает шрифт | `M3EThemeData.fromMaterial(Theme.of(context))` в `app.dart` и harness | код |
| Тёмная тема | производные токены; главная проверена | рендер |
| **Не проверено** | рендер дислексии и high-contrast в этой матрице: harness `pump_app` собирает `AppTheme.light()` без параметров, поэтому переключатель не влияет на кадр. Это ограничение метода, а не вывод «не работает». | — |

## 7. Находки дизайн-системы

| ID | Приоритет | Находка | Доказательство |
|---|---|---|---|
| `DS-01` | P3 | Два оттенка primary (`#1E4FD8` / `#315DEB`) на соседних экранах | `app_tokens.dart:454+`, `ADR-077`; `home_390x844_5decks.png` vs `deck_390x844.png` |
| `DS-02` | P3 | Две карточки колоды (витрина/строка) — разный визуальный язык | `deck_showcase_card.dart`, `deck_card_tile.dart`; `archive_390x844.png` |
| `DS-03` | P2 | Четыре языка ошибки: page-state, feed-card, snackbar, inline | `CF-31`, скриншоты `home_*_error`, `generation_*_error` |
| `DS-04` | P3 | Четыре реализации прогресса с разной семантикой | `classic_progress_indicator.dart`, `feed_progress_rail.dart`, `app_surfaces.dart`, `completion_rating_strip.dart` |
| `DS-05` | P2 | Practice и Study-режимы не переведены на новые каркасы: старый `SessionCard`, вопрос/ответ в одном скролле, оценки внутри карточки | `practice_390x844_answer.png`, `test_390x844_answered.png` |
| `DS-06` | P3 | Радиусы сцен 20/24/28 без правила «где какой» | `deck_showcase_card.dart`, `classic_study_theme.dart`, `session_completion_theme.dart` |
| `DS-07` | P3 | «Печать успеха» используется для нейтральных пустот | `completion_classic_empty_390x844.png`, `feed_390x844_empty.png` |
| `DS-08` | P3 | На 150 % caps-подписи ломаются посреди слова (не типографика токена, а ширина карточки KPI) | `statistics_390x844_text150.png` |
| `DS-09` | P3 | Полная ширина sticky-панели при узкой контентной колонке на десктопе | `generation_preview_1280x800.png` |
| `DS-10` | P2 | Навигационные чипы настроек не влезают и обрезаются без аффорданса прокрутки | `settings_390x844_top.png`, `settings_390x844_text150.png` |

**Что НЕ является проблемой (проверено и отброшено):** зелёный прогресс при
синем primary; отсутствие интервалов на кнопках оценок (ADR-045); отсутствие
постоянных анимаций; тёплый фон на одних экранах и нейтральный на других
(разные контексты); Manrope только в заголовках.
