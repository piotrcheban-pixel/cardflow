/// Отчёт режима дословного извлечения Q&A (GH-03).
///
/// Отдельный объект, а не переиспользование полей генерации: extraction не
/// вызывает модель, не планирует квоты и не имеет «недобора» — он либо нашёл
/// пары, либо честно сообщил `extractionNotFound`.
library;

/// Итог извлечения по документам прогона.
class ExtractionReport {
  /// Создаёт отчёт.
  const ExtractionReport({
    required this.documents,
    required this.pairs,
    required this.unpairedQuestions,
    required this.unpairedAnswers,
  });

  /// Сколько документов участвовало.
  final int documents;

  /// Сколько пар извлечено.
  final int pairs;

  /// Вопросы без ответа (не выдумываются).
  final int unpairedQuestions;

  /// Ответы без вопроса.
  final int unpairedAnswers;

  /// JSON для диагностики (схема БД не меняется).
  Map<String, Object?> toJson() => <String, Object?>{
    'documents': documents,
    'pairs': pairs,
    'unpaired_questions': unpairedQuestions,
    'unpaired_answers': unpairedAnswers,
  };
}
