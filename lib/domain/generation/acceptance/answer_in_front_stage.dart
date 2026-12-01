/// Стадия приёмки P5: ответ уже виден в вопросе.
///
/// Тонкая обёртка над чистым детектором `answer_in_front.dart`; правило и
/// порог живут в домене, стадия только проецирует результат в [CardVerdict].
library;

import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/answer_in_front.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';

/// Отклоняет карточку, если ключевые термы `back` видны во `front`.
final class AnswerInFrontStage implements CardAcceptanceStage {
  /// Создаёт стадию.
  const AnswerInFrontStage();

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    if (detectAnswerInFront(
      front: card.front,
      back: card.back,
      cardType: card.cardType,
    )) {
      return const CardVerdict.rejected(CardReasonCode.answerInFront);
    }
    return const CardVerdict.accepted();
  }
}
