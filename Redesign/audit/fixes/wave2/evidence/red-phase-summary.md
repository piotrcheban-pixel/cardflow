# Wave 2 — красная фаза (фрагменты вывода)

Тесты писались до правки и падали на исходном поведении; часть прогонов
сохранена в этой папке файлами `red-*.txt`. Для дефектов, где красная фаза
прогонялась в сессии без `Tee`, ниже — точные фрагменты вывода (assertion-level).

## CF-04 — 404

```
Expected: exactly one matching candidate
  Actual: _TypeWidgetFinder:<Found 0 widgets with type "RouteNotFoundScreen": []>
...
Found 0 widgets with text "Страница не найдена": []
4 теста из 5 падали; зелёный — только «действующие маршруты».
```

## CF-05 — навигация настроек

Финальные тесты (компактное меню), красная фаза — `compact = false`:

```
Expected: exactly one matching candidate
  Actual: _KeyWidgetFinder:<Found 0 widgets with key [<'settings-nav-menu'>]: []>
4 теста из 5 падали (390×844, выбор раздела, слежение за прокруткой, 360/150).
Лог: red-cf05.txt.
```

## CF-06 — прогресс колоды

```
A RenderFlex overflowed by 98 pixels on the right.
Expected: a value less than or equal to <71.0>
  Actual: <560.0>     // заголовок превратился в колонку по одному символу
```

## CF-08 — заголовок секции генерации

```
Expected: false
  Actual: <true>      // RenderParagraph.didExceedMaxLines для
                      // «1. Загрузка исходных материалов»
390/100, 360/150, 390/130, 430/150 — 4 теста падали.
```

## CF-10 — заголовок, изображение, баннер

```
Expected: exactly one matching candidate
  Actual: _TextWidgetFinder:<Found 0 widgets with text "Предпросмотр": []>
A RenderFlex overflowed by 237 pixels on the right.   // баннер авто-изображений
A RenderFlex overflowed by 131 pixels on the right.   // строка изображения
Expected: a value greater than <60>
  Actual: <0.0>       // ширина «Изображение 1» — текст сжат в 0
```

## CF-11 — KPI статистики

```
Expected: a value greater than <300>
  Actual: <171.0>     // 390×844, 150 % — две узкие колонки
  Actual: <156.0>     // 360×800, 150 %
  Actual: <191.0>     // 430×932, 130 %
```

## CF-12 — подписи месяцев heatmap

```
Expected: <120>  Actual: <100.0>
Expected: <370>  Actual: <390.0>
Expected: null   Actual: <60.0>
// старый художник рисовал подпись по column*step и не учитывал
// видимую зону прокрутки.
```

## CF-13 — дата архивации

```
Expected: false
  Actual: <true>     // didExceedMaxLines для «Архивирована 30.11.2025»
390/100, 390/130, 390/150, 360/150 — 4 теста падали.
```

## CF-14 — «Читать целиком»

```
Expected: no matching candidates
  Actual: _KeyWidgetFinder:<Found 1 widget with key [<'feed-read-full-question'>]: [...]
// текст длиной >160 символов, но полностью помещающийся на карточке.
Падали 3 теста: «длинный, но помещается», 130/150 %, resize.
```

## CF-15 — описание Classic

```
Expected: contains 'четыре оценки'
  Actual: 'По расписанию FSRS: вопрос, ответ и прогноз интервала'
Лог: red-cf15.txt.
```

## CF-18 — CTA итогов

```
Expected: a value less than or equal to <600.0>
  Actual: <631.0>     // «Повторить ошибки» ниже кромки 800×600
```

## CF-21 — панель генерации

Тест написан после проверки кода и **сразу зелёный**: `Scaffold` с
`bottomNavigationBar` размещает тело выше панели, перекрытия нет. Дефект
аудита не воспроизвёлся; код не менялся (см. `not-reproduced-cf21.md`).

## CF-09 — тип карточки

Красная фаза зафиксирована в Wave 1 (CF-03): `didExceedMaxLines == true`
у бейджа. В Wave 2 добавлен отдельный регрессионный тест 390×844 — зелёный
на уже исправленном компоненте.
