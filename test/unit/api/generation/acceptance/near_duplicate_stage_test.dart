import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/api/generation/acceptance/near_duplicate_stage.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';

/// P1 (ADR-089): почти-дубли отклоняются детерминированно в пределах прогона.
///
/// Граница детектора честная: SimHash 64-bit с порогом 3 бита ловит **тот же
/// вопрос, переставленный или слегка отредактированный** (другой порядок слов,
/// пунктуация, лишнее слово) — ровно то, что модель делает чаще всего, повторяя
/// факт. Свободный пересказ другими словами — задача семантического критика:
/// правило 11 промпта `critic-v2` (`reason="duplicate"`) и тест
/// `critic_prompt_test`. Порог 3/64 не подгоняется под данные: модуль
/// `near_duplicate` проверен сценарием 10 почти-дублей / 0 ложных.
void main() {
  AcceptanceCard card(String front, {String back = 'Ответ'}) =>
      AcceptanceCard(<String, Object?>{'front': front, 'back': back});

  const CardBatchContext context = CardBatchContext(
    unitId: 'u1',
    unitText: 'материал',
    coverageBlock: '',
  );

  test('тот же вопрос с другим порядком слов не проходит второй раз', () async {
    final NearDuplicateCardStage stage = NearDuplicateCardStage();
    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      <AcceptanceCard>[
        card(
          'В электрической цепи закон Ома связывает сопротивление напряжение '
          'и силу тока',
        ),
        card(
          'Закон Ома связывает силу тока напряжение и сопротивление в '
          'электрической цепи',
        ),
        card('Что такое фотосинтез у растений?'),
      ],
      context,
    );
    expect(verdicts[0].isAccepted, isTrue);
    expect(verdicts[1].isRejected, isTrue);
    expect(verdicts[1].reason, CardReasonCode.nearDuplicate);
    expect(verdicts[2].isAccepted, isTrue);
    expect(stage.rejected, 1);
  });

  test('дубли ловятся между порциями: индекс живёт весь прогон', () async {
    final NearDuplicateCardStage stage = NearDuplicateCardStage();
    await stage.evaluateBatch(<AcceptanceCard>[
      card(
        'Трансформатор изменяет переменное напряжение без изменения частоты',
      ),
    ], context);
    final List<CardVerdict> second = await stage.evaluateBatch(<AcceptanceCard>[
      card(
        'Трансформатор же изменяет переменное напряжение без изменения частоты',
      ),
    ], context);
    expect(second.single.isRejected, isTrue);
    expect(second.single.reason, CardReasonCode.nearDuplicate);
  });

  test('карточки целевой колоды тоже в индексе', () async {
    final NearDuplicateCardStage stage = NearDuplicateCardStage(
      existingFronts: const <String>[
        'Конденсатор накапливает заряд между двумя проводящими обкладками',
      ],
    );
    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      <AcceptanceCard>[
        card(
          'Конденсаторы накапливают заряд между двумя проводящими обкладками',
        ),
      ],
      context,
    );
    expect(verdicts.single.reason, CardReasonCode.nearDuplicate);
  });

  test('разные вопросы одной темы дублями не считаются', () async {
    final NearDuplicateCardStage stage = NearDuplicateCardStage();
    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      <AcceptanceCard>[
        card('Каким прибором измеряют силу тока в цепи?'),
        card('В каких единицах выражают электрическое сопротивление?'),
        card('Почему вольтметр включают параллельно участку цепи?'),
        card('Как изменяется общее сопротивление при параллельном соединении?'),
        card(
          'Как изменяется общее сопротивление при последовательном соединении?',
        ),
      ],
      context,
    );
    expect(
      verdicts.every((CardVerdict v) => v.isAccepted),
      isTrue,
      reason: 'ни один законный вопрос не отброшен',
    );
    expect(stage.rejected, 0);
  });

  test('remember добавляет вопрос в индекс (продолжение прогона)', () async {
    final NearDuplicateCardStage stage = NearDuplicateCardStage()
      ..remember(
        'Первый закон Кирхгофа утверждает равенство суммы токов в узле нулю',
      );
    final List<CardVerdict>
    verdicts = await stage.evaluateBatch(<AcceptanceCard>[
      card(
        'Первый закон Кирхгофа утверждает равенство суммы токов и в узле нулю',
      ),
    ], context);
    expect(verdicts.single.isRejected, isTrue);
  });
}
