/// Стратегия иллюстрации карточки (P8.1).
///
/// Заменяет бинарный `image_required`:
/// - [concrete] — конкретный объект (прибор, деталь, установка, схема):
///   ищем реальное фото/схему;
/// - [abstract] — абстракция (формула, закон, число, определение): ищем
///   **любое** релевантное изображение (диаграмму, метафору, иллюстрацию),
///   тип не ограничиваем — важна релевантность;
/// - [none] — карточке картинка не нужна (простые факты, где фото отвлекает).
///
/// Домен не зависит от Flutter.
library;

/// Стратегия иллюстрации.
enum ImageStrategy {
  /// Конкретный объект: реальное фото или схема.
  concrete('concrete'),

  /// Абстракция: любое релевантное изображение.
  abstract('abstract'),

  /// Без картинки.
  none('none');

  const ImageStrategy(this.wireName);

  /// Значение в JSON и отчёте.
  final String wireName;

  /// Разбирает wire-значение; `null` — неизвестно (поле отсутствует).
  static ImageStrategy? tryParse(Object? value) {
    if (value is! String) return null;
    for (final ImageStrategy strategy in values) {
      if (strategy.wireName == value) return strategy;
    }
    return null;
  }
}
