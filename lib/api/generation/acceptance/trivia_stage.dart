/// Стадия приёмки: служебные вопросы отклоняются **детерминированно** (P1).
///
/// Почему отдельная стадия. До неё `detectCardTrivia` вызывался только внутри
/// [CriticStage] как подтверждение `drop` от модели: если модель отвечала
/// `ok`, служебный вопрос («Под каким номером в журнале работа?») попадал в
/// колоду. Кроме того, критик выключен для малых заказов (`< 15` карточек) —
/// там защиты не было вовсе.
///
/// Теперь правило стоит в конвейере приёмки (`buildStandardAcceptancePipeline`)
/// и не зависит ни от модели, ни от размера заказа. Отклонённая карточка не
/// занимает слот: недостачу закрывает добор.
library;

import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/card_trivia.dart';

/// Детерминированное правило «карточка о документе, а не о предмете».
final class TriviaCardStage implements CardAcceptanceStage {
  /// Создаёт стадию.
  const TriviaCardStage();

  @override
  Future<CardVerdict> evaluate(AcceptanceCard card) async {
    final CardTriviaVerdict verdict = detectCardTrivia(
      front: card.front,
      back: card.back,
    );
    if (!verdict.isTrivia) return const CardVerdict.accepted();
    return const CardVerdict.rejected(CardReasonCode.organizationalTrivia);
  }
}
