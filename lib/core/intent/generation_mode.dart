/// Режим генерации карточек (UICE, сессия 4).
///
/// Режим — это способ построения карточки, а не её тема. Он выбирается по
/// явным маркерам запроса, а при нескольких режимах на разных сегментах одного
/// документа — [SegmentedGenerationPlan].
library;

/// Как строить карточки.
enum GenerationMode {
  /// Обычные вопрос-ответ (дефолт TEZO).
  standardQA,

  /// Только cloze: пропуск в цитате материала, ответ — пропущенный фрагмент.
  clozeOnly,

  /// Дословное извлечение готовых пар «вопрос → ответ» из документа.
  directExtractionMatching,

  /// Сравнение по строкам/столбцам таблицы (без пересказа ячеек).
  tableComparison,

  /// Карточки по коду: синтаксис, сигнатура, поведение функции; код не
  /// перефразируется.
  codeFocused,

  /// Ситуационные задачи: «что будет, если…», применение в кейсе.
  situationalCase,

  /// Подготовка к экзамену: определения, классификации, связи.
  examPrep,

  /// Подготовка к собеседованию: прикладные вопросы и практические следствия.
  interviewPrep,

  /// «Объясни как пятилетнему»: максимально простое объяснение.
  eli5;

  /// Стабильное имя для аудита и JSON.
  String get wireName => name;

  /// Режим, в котором карточки строит детерминированный код без LLM.
  bool get isDeterministicExtraction =>
      this == GenerationMode.directExtractionMatching ||
      this == GenerationMode.tableComparison;

  /// Разбор wire-имени; неизвестное — [standardQA], а не исключение.
  static GenerationMode fromWire(Object? value) {
    if (value is! String) return GenerationMode.standardQA;
    for (final GenerationMode mode in GenerationMode.values) {
      if (mode.name == value) return mode;
    }
    return GenerationMode.standardQA;
  }
}

/// Режим одного сегмента документа.
final class SegmentGenerationAssignment {
  /// Создаёт назначение режима сегменту (нумерация сегментов — с 1).
  const SegmentGenerationAssignment({
    required this.segmentIndex,
    required this.mode,
  });

  /// Номер сегмента, как он пронумерован в [DocumentStructureReport].
  final int segmentIndex;

  /// Режим карточек для этого сегмента.
  final GenerationMode mode;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'segment': segmentIndex,
    'mode': mode.name,
  };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SegmentGenerationAssignment &&
          other.segmentIndex == segmentIndex &&
          other.mode == mode;

  @override
  int get hashCode => Object.hash(segmentIndex, mode);

  @override
  String toString() =>
      'SegmentGenerationAssignment($segmentIndex, ${mode.name})';
}

/// План с разными режимами на разных сегментах одного документа.
///
/// Пример запроса: «сначала Cloze по формулам, потом обычные Q&A по
/// остальному». Пустой план обозначает один общий режим документа
/// ([GenerationMode.standardQA] или режим из [IntentParseResult.mode]).
final class SegmentedGenerationPlan {
  /// Создаёт план; порядок назначений сохраняется.
  SegmentedGenerationPlan(List<SegmentGenerationAssignment> assignments)
    : assignments = List<SegmentGenerationAssignment>.unmodifiable(assignments);

  /// План на один сегмент.
  factory SegmentedGenerationPlan.single(
    int segmentIndex,
    GenerationMode mode,
  ) {
    return SegmentedGenerationPlan(<SegmentGenerationAssignment>[
      SegmentGenerationAssignment(segmentIndex: segmentIndex, mode: mode),
    ]);
  }

  /// Назначения по сегментам.
  final List<SegmentGenerationAssignment> assignments;

  /// Пуст ли план (один режим на весь документ).
  bool get isEmpty => assignments.isEmpty;

  /// Режим конкретного сегмента; [fallback] — если сегмент не назначен.
  GenerationMode modeFor(
    int segmentIndex, {
    GenerationMode fallback = GenerationMode.standardQA,
  }) {
    for (final SegmentGenerationAssignment assignment in assignments) {
      if (assignment.segmentIndex == segmentIndex) return assignment.mode;
    }
    return fallback;
  }

  /// Сегменты, для которых режим детерминированный (без LLM).
  Set<int> get deterministicSegments => <int>{
    for (final SegmentGenerationAssignment assignment in assignments)
      if (assignment.mode.isDeterministicExtraction) assignment.segmentIndex,
  };

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'assignments': <Object?>[
      for (final SegmentGenerationAssignment assignment in assignments)
        assignment.toJson(),
    ],
  };

  @override
  String toString() =>
      'SegmentedGenerationPlan(${assignments.map((a) => '${a.segmentIndex}:${a.mode.name}').join(', ')})';
}
