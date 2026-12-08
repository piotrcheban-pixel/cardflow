/// Адаптивная сетка главной «Мои колоды» (REDESIGN-26).
///
/// Количество колонок считается по фактической ширине контентной области, а не
/// по ширине окна: после 240 px сайдбара и полей 20/24 остаётся 992 px на
/// 1280 — это две полноценные колонки, а не три узкие.
library;

/// Минимальная комфортная ширина карточки колоды.
const double kDeckCardMinWidth = 360;

/// Расстояние между карточками/колонками.
const double kDeckGridGap = 16;

/// Максимальная ширина единственной карточки на desktop.
const double kSingleDeckMaxWidth = 720;

/// Сколько колонок помещается в [width] при минимальной ширине карточки.
///
/// 992 → 2; 1312 → 3; 1632 → 4; 688 → 1; 320 → 1. Больше четырёх колонок не
/// используется даже на очень широком мониторе.
int deckLibraryColumns(double width) {
  if (!width.isFinite || width <= 0) return 1;
  final int columns =
      ((width + kDeckGridGap) / (kDeckCardMinWidth + kDeckGridGap)).floor();
  return columns.clamp(1, 4);
}

/// Ширина карточки с учётом количества колод и контентной ширины.
///
/// Одна колода не растягивается на весь монитор: максимум 720 px. На телефоне
/// карточка занимает всю доступную ширину.
double deckLibraryCardWidth(double contentWidth, int deckCount) {
  if (!contentWidth.isFinite || contentWidth <= 0) return 0;
  if (deckCount <= 1) return contentWidth.clamp(0, kSingleDeckMaxWidth);
  final int columns = deckLibraryColumns(contentWidth);
  return (contentWidth - kDeckGridGap * (columns - 1)) / columns;
}
