/// Намерение «извлечь существующие вопросы и ответы дословно» (GH-03).
///
/// Обычная генерация создаёт **новые** карточки; просьба «выпиши вопросы из
/// начала методички и ответы из конца, ничего не меняя» — другой режим.
/// Детектор намеренно узкий: нужен явный глагол извлечения **и** упоминание
/// вопросов и ответов; просьба сделать карточки (`карточк…`) всегда остаётся
/// штатной генерацией, даже если в ней есть глагол «выпиши/выдели».
library;

/// Распознанное намерение извлечения.
class ExtractionIntent {
  /// Создаёт намерение.
  const ExtractionIntent({required this.wishes, this.verbatim = false});

  /// Исходные пожелания пользователя.
  final String wishes;

  /// Пользователь явно просил дословность.
  final bool verbatim;

  @override
  String toString() => 'ExtractionIntent(${wishes.length} симв.)';
}

const List<String> _extractVerbs = <String>[
  'извлеки',
  'извлечь',
  'извлекай',
  'выпиши',
  'выписать',
  'выписывай',
  'достань',
  'достать',
  'выдели',
  'выделить',
  'перенеси',
  'перенести',
  'перепиши',
  'переписать',
  'скопируй',
  'скопировать',
];

const List<String> _answerNegations = <String>[
  'ответы не нужны',
  'не нужны ответы',
  'ответы не нужен',
  'ответы не требуются',
  'без ответ',
  'не нужно ответ',
  'не надо ответ',
  'только вопросы',
  'вопросы не трогай',
  'без вопросов',
];

const List<String> _verbatimMarkers = <String>[
  'дословно',
  'как есть',
  'без изменений',
  'без изменения',
  'не меняй',
  'не меняя',
  'ничего не меня',
  'в оригинальной формулировке',
  'verbatim',
];

const List<String> _questionMarkers = <String>['вопрос'];

const List<String> _answerMarkers = <String>['ответ', 'решен'];

/// Номер работы, явно названный в пожеланиях («только работа 5»).
int? extractionWorkScope(String? wishes) {
  final String text = wishes?.trim() ?? '';
  if (text.isEmpty) return null;
  final RegExpMatch? match = RegExp(
    r'(?:работ[аеыуой]|вариант)\s*№?\s*(\d{1,2})',
    caseSensitive: false,
    unicode: true,
  ).firstMatch(text.toLowerCase());
  if (match == null) return null;
  final int? value = int.tryParse(match.group(1)!);
  if (value == null || value < 1 || value > 99) return null;
  return value;
}

/// Распознаёт намерение дословного извлечения Q&A; `null` — обычная генерация.
ExtractionIntent? detectExtractionIntent(String? wishes) {
  final String text = wishes?.trim() ?? '';
  if (text.isEmpty) return null;
  final String lower = text.toLowerCase();
  final bool verb = _extractVerbs.any(lower.contains);
  final bool verbatim = _verbatimMarkers.any(lower.contains);
  final bool questions = _questionMarkers.any(lower.contains);
  final bool answers = _answerMarkers.any(lower.contains);
  final bool answersExcluded = _answerNegations.any(lower.contains);
  // «Выпиши 20 карточек по вопросам и ответам» — заказ карточек, а не
  // дословное извлечение; исключение — явная просьба о дословности ниже.
  final bool cardsRequested = lower.contains('карточ');
  if (!verb || !questions || !answers || answersExcluded) return null;
  // Явная дословность сильнее слова «карточки»: «выпиши вопросы и ответы
  // дословно и оформи карточками» — извлечение, а не генерация.
  if (cardsRequested && !verbatim) return null;
  // «Выпиши вопросы и ответы» — уже извлечение; «дословно/без изменений»
  // усиливает намерение, но не является обязательным условием (GH-03).
  return ExtractionIntent(wishes: text, verbatim: verbatim);
}
