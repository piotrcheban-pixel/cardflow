/// Паттерн извлечения готовых пар «вопрос → ответ» из документа (UICE).
///
/// Используется, когда пользователь просит дословные карточки по
/// методичке/списку вопросов: пары строит детерминированный Dart-код
/// ([PairingPipeline]), а не LLM. Перефразирование ответа запрещено, поэтому
/// результат пайплайна не «додумывается» моделью.
library;

/// Как в документе расположены вопросы и ответы.
enum ExtractionSourceLayout {
  /// Вопросы в начале (или отдельным блоком), ответы в конце под маркером
  /// «Ответы:», «Answers:», «Key:».
  questionsFirstAnswersLast,

  /// Вопрос и ответ рядом: строки `Вопрос: …` / `Ответ: …`, `Q:` / `A:`.
  inline,

  /// Две колонки: слева вопрос, справа ответ (табуляция или `|`).
  sideBySideColumns,

  /// Глоссарий: `термин — определение`.
  glossaryList,

  /// Таблица сравнений: строки — объекты, столбцы — признаки.
  comparisonTable;

  /// Стабильное имя для аудита.
  String get wireName => name;

  /// Разбор wire-имени; неизвестное — `null` (паттерн не определён).
  static ExtractionSourceLayout? fromWire(Object? value) {
    if (value is! String) return null;
    for (final ExtractionSourceLayout layout in ExtractionSourceLayout.values) {
      if (layout.name == value) return layout;
    }
    return null;
  }
}

/// Стратегия сопоставления вопроса с ответом.
enum PairingStrategy {
  /// По номеру: вопрос `3.` ↔ ответ `3.`.
  byNumber,

  /// По порядку следования (вопрос i ↔ ответ i).
  sequential,

  /// По колонкам одной строки.
  columns,

  /// По термину глоссария.
  glossaryTerms,

  /// По строке таблицы сравнений.
  tableRows;

  /// Стабильное имя для аудита.
  String get wireName => name;
}

/// Правило извлечения пар, выведенное роутером/анализатором документа.
final class ExtractionPattern {
  /// Создаёт паттерн.
  const ExtractionPattern({
    required this.layout,
    required this.verbatimOnly,
    required this.pairingStrategy,
  });

  /// Готовый паттерн «вопросы сначала, ответы в конце, дословно».
  static const ExtractionPattern questionsFirstAnswersLast = ExtractionPattern(
    layout: ExtractionSourceLayout.questionsFirstAnswersLast,
    verbatimOnly: true,
    pairingStrategy: PairingStrategy.byNumber,
  );

  /// Как расположены вопросы и ответы.
  final ExtractionSourceLayout layout;

  /// `true` — ответ обязан быть дословной подстрокой материала; пересказ,
  /// «улучшение» и объединение фактов запрещены.
  final bool verbatimOnly;

  /// Как строится пара.
  final PairingStrategy pairingStrategy;

  /// Копия с заменой полей.
  ExtractionPattern copyWith({
    ExtractionSourceLayout? layout,
    bool? verbatimOnly,
    PairingStrategy? pairingStrategy,
  }) {
    return ExtractionPattern(
      layout: layout ?? this.layout,
      verbatimOnly: verbatimOnly ?? this.verbatimOnly,
      pairingStrategy: pairingStrategy ?? this.pairingStrategy,
    );
  }

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'layout': layout.name,
    'verbatim_only': verbatimOnly,
    'pairing_strategy': pairingStrategy.name,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExtractionPattern &&
          other.layout == layout &&
          other.verbatimOnly == verbatimOnly &&
          other.pairingStrategy == pairingStrategy;

  @override
  int get hashCode => Object.hash(layout, verbatimOnly, pairingStrategy);

  @override
  String toString() =>
      'ExtractionPattern(${layout.name}, verbatim: $verbatimOnly, '
      '${pairingStrategy.name})';
}
