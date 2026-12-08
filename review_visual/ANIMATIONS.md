# CardFlow — инвентаризация анимаций (v7)

Снимок `a087ee4`. Источники: `lib/ui/motion.dart`, `lib/ui/theme/app_tokens.dart` (`AppDurations`),
поиск `Animated*`/`Duration`/`AppMotion.*` по `lib/ui/**`, код экранов.

## 1. Токены движения

| Токен | Значение | Назначение |
|---|---|---|
| `AppDurations.quick` | 120 мс | отклик на нажатие, hover, смена цвета |
| `AppDurations.base` | 180 мс | смена состояния, фокус, раскрытие подсказки |
| `AppDurations.medium` | 220 мс | смена карточки, появление панели |
| `AppDurations.slow` | 280 мс | переход между состояниями экрана, появление диалога |
| `AppDurations.flip` | 300 мс | переворот карточки (норма 280–350) |
| `AppDurations.enter` | 240 мс | появление списка/панели |
| Кривые | `easeOutCubic` (enter), `easeInOutCubic` (standard), `easeOut` (feedback), `easeInOutCubicEmphasized` (expressive) | — |
| Пружины | expressive 380 / 0,8; standard 700 / 0,9; effects 1600 / 1,0 | `SpringDescription.withDampingRatio` |
| Reduced motion | `AppMotion.reduce/duration/curve` (MediaQuery.disableAnimations) | — |

## 2. Инвентаризация по местам

| Место | Что анимируется | Длительность | Кривая | Reduced motion | Файл |
|---|---|---|---|---|---|
| Переворот карточки (классика/тренировка) | 3D `rotateY` + смена лица на 50 % | 300 мс | `easeInOutCubic` | да (`AppMotion.duration`) | `review_card_view.dart:15,84-96,154-160` |
| Смена карточки в классике | fade + сдвиг 0,015 | 220 мс | `easeOutCubic` | да | `review_session_screen.dart:441-459` |
| Переходы страниц | fade + сдвиг 0,014 | 280 мс | `easeInOutCubic` | да | `app_theme.dart:490-518` |
| Диалог выхода/подтверждения | появление диалога | 280 мс (тема) | M3 default | частично | `app_dialogs.dart` |
| Появление панели оценок | **нет** (только `enabled` → Material-твин цвета кнопки 200 мс) | 200 мс | linear default | — | `review_toolbar.dart:194-220` |
| Появление интервалов над кнопками | **нет** (вставка `Text`) | 0 | — | — | `review_toolbar.dart:184-192` |
| Подсказка «Оценки откроются…» | **нет** (вставка/удаление) | 0 | — | — | `review_toolbar.dart:80-91` |
| Картинка карточки (fade-in) | `AnimatedSwitcher` | 300 мс | default | **нет** | `card_image_view.dart:141-146` |
| Полноэкранная картинка | fade + scale 0,98 | 180 мс | `easeOutCubic` | да | `card_image_view.dart:238-263` |
| Появление панели/секции настроек | `AnimatedSize`/`AnimatedSwitcher` | 280 мс | default | частично | `settings_screen.dart:158,185` |
| Чипы/выбранный фильтр | `AnimatedContainer` | 120 мс | default | — | `decks_screen.dart:856-857` |
| Выбранный пункт сайдбара | `AnimatedContainer` | `quick` (120) | default | — | `app_sidebar.dart:345-346` |
| Подбор пар: совпадение/ошибка | `AnimatedOpacity` + shake | 220/180 мс | пружина/`easeOut` | shake — да, opacity — нет | `match_screen.dart:310-386` |
| Тест: выбранный вариант | пружина 0,92→1 | spring 700/0,9 | — | — | `multiple_choice_screen.dart:519` |
| Тест: авто-переход | таймер | 1200 мс | — | — | `multiple_choice_screen.dart:171` |
| Лента: смена страницы | `PageController.animateToPage` | 300 мс | `easeOutCubic` | — | `feed_session_screen.dart:252-257` |
| Лента: свайп-уход карточки | пружина | expressive 380/0,8 | — | — | `feed_card_view.dart:115,162` |
| Лента: прогресс-сегменты | `TweenAnimationBuilder` | 1400 мс | linear | да (отключается) | `feed_progress_bar.dart:44,65` |
| Лента: автопереход | таймер 3/5/8 с | — | — | — | `feed_session_screen.dart:60,269-281` |
| Форма карточки: появление ошибки | `AnimatedSize` | 250 мс (**вне шкалы**) | default | — | `card_form_screen.dart:546` |
| Клавиатурная подсказка | fade | 160 мс (**вне шкалы**) | default | — | `session_keyboard.dart:81` |
| Закрытие по Esc | fade | 160 мс | default | — | `escape_to_back.dart` |

## 3. Соответствие требованиям гейта G9

| Требование | Статус | Доказательство |
|---|---|---|
| Переворот карточки 280–350 мс, плавный, без дёрганья | **выполнено** | `kReviewCardFlipDuration = 300`, `easeInOutCubic`, смена лица ровно на 50 % (`review_card_view.dart:15,90-96,172-176`) |
| Появление оценок после раскрытия — fade/slide, не рывок | **не выполнено** | панель существует всегда; включается флагом `enabled`; собственной анимации появления нет; подписи интервалов и подсказка вставляются мгновенно (`review_toolbar.dart:58-91,184-192`); косвенно — Material-твин цвета 200 мс |
| Единые длительности/кривые | **частично** | 6 токенов + 4 кривые + 3 пружины, но 250 мс и 160 мс заданы литералами; 1200/1400/450/300/100 мс таймеры вне шкалы |
| hover/pressed/focus | **выполнено** | Material states + focus-рамка 2 px (`app_theme.dart:54-58`), hoverColor/focusColor |
| Переходы экранов/диалогов | **выполнено** | page transitions 280 мс, dialog 280 мс, fullscreen 180 мс |
| Нет мигания и избыточных эффектов | **выполнено** | повторяющихся декоративных анимаций нет, кроме пульсации прогресса «Ленты» (1400 мс) |
| reduced motion | **частично** | flip/страницы/fullscreen/feed-progress учитывают; fade картинки 300 мс и opacity «Пар» — нет |

## 4. Что требуется

1. **Панель оценок**: появление — fade + сдвиг 8–12 px, 180–280 мс, из общей шкалы; интервалы
   появляются вместе с панелью; подсказка не «прыгает».
2. **Все длительности** — только через `AppDurations`/`AppMotion` (убрать 250 и 160 мс литералы).
3. **Reduced motion** — подключить во всех анимациях, включая fade картинки и `AnimatedOpacity`
   в «Подборе пар»; таймеры авто-перехода при reduced motion не сокращать (это не анимация),
   но визуальный переход делать мгновенным.
4. **Обратная связь оценки** (нажатие) — подтверждение выбора в пределах 120–180 мс, чтобы
   после нажатия не было «пустого» кадра до смены карточки.
