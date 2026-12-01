import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/acceptance/critic_stage.dart';
import 'package:cardflow/domain/generation/acceptance/pipeline.dart';
import 'package:cardflow/domain/generation/card_reason_code.dart';

typedef _Responder = CriticBatchResult Function(
  CriticBatchRequest request,
  int call,
);

/// Детерминированный фейк: ответ — чистая функция запроса и номера вызова.
///
/// Реальная модель в unit-тестах не используется (P6).
final class _FakeCritic implements CardCritic {
  _FakeCritic(this.responder);

  final _Responder responder;
  final List<CriticBatchRequest> requests = <CriticBatchRequest>[];

  @override
  Future<CriticBatchResult> evaluate(CriticBatchRequest request) async {
    requests.add(request);
    return responder(request, requests.length - 1);
  }
}

AcceptanceCard _card(int index) => AcceptanceCard(<String, Object?>{
  'front': 'Вопрос $index: что такое импульс?',
  'back': 'Ответ $index: произведение массы на скорость.',
  'card_type': 'basic',
  'source_excerpt': 'Импульс — это произведение массы на скорость.',
}, sourceUnitId: 'u1');

CardBatchContext _context({
  bool enabled = true,
  bool force = false,
  String unitText =
      'Импульс — это произведение массы на скорость. '
      'Сила — мера взаимодействия тел.',
  String coverageBlock = 'не покрыто: definition (якорь: Импульс)',
}) {
  return CardBatchContext(
    unitId: 'u1',
    unitText: unitText,
    coverageBlock: coverageBlock,
    enabled: enabled,
    force: force,
  );
}

int _idNumber(String id) => int.parse(id.substring(1));

CriticBatchResult _reply(
  CriticBatchRequest request,
  CriticVerdict Function(CriticCardInput card, int index) verdictFor, {
  CriticReason reason = CriticReason.irrelevant,
  String Function(CriticCardInput card, int index)? hintFor,
}) {
  return CriticBatchResult(
    items: <CriticVerdictItem>[
      for (var index = 0; index < request.cards.length; index++)
        CriticVerdictItem(
          id: request.cards[index].id,
          verdict: verdictFor(request.cards[index], index),
          reason: reason,
          fixHint: hintFor?.call(request.cards[index], index) ?? '',
        ),
    ],
    promptTokens: request.cards.length * 10,
    completionTokens: request.cards.length * 3,
  );
}

List<AcceptanceCard> _cards(int count) => <AcceptanceCard>[
  for (var index = 0; index < count; index++) _card(index),
];

void main() {
  test('18 карточек, 11 отклонены (61 %) → перепроверены все 11, '
      'суб-батчи 6+5, не более 2 дополнительных запросов', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (call == 0) {
        return _reply(
          request,
          (card, index) =>
              _idNumber(card.id) < 11 ? CriticVerdict.drop : CriticVerdict.ok,
          reason: CriticReason.unclear,
        );
      }
      // 0..6 — ok (7 штук), 7..10 — drop (4 штуки): второй проход 4/11 = 36 %.
      return _reply(
        request,
        (card, index) =>
            _idNumber(card.id) < 7 ? CriticVerdict.ok : CriticVerdict.drop,
        reason: CriticReason.unclear,
      );
    });
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(18),
      _context(),
    );

    expect(critic.requests.map((CriticBatchRequest r) => r.cards.length), <int>[
      18,
      6,
      5,
    ], reason: 'первый проход + две перепроверки по 6 и 5');
    expect(critic.requests, hasLength(3));
    expect(stage.requests, 3, reason: 'не более 2 дополнительных запросов');

    final Set<String> firstDrops = critic.requests.first.cards
        .take(11)
        .map((CriticCardInput card) => card.id)
        .toSet();
    final Set<String> rechecked = <String>{
      ...critic.requests[1].cards.map((CriticCardInput card) => card.id),
      ...critic.requests[2].cards.map((CriticCardInput card) => card.id),
    };
    expect(
      rechecked,
      firstDrops,
      reason: 'перепроверена каждая отклонённая, ни одна не потеряна',
    );
    expect(rechecked, hasLength(11));

    expect(verdicts, hasLength(18), reason: 'вердикт есть на каждую карточку');
    expect(
      verdicts.where((CardVerdict v) => v.isAccepted),
      hasLength(14),
      reason: '7 ok первого прохода + 7 восстановленных',
    );
    expect(
      verdicts.where((CardVerdict v) => v.isRejected),
      hasLength(4),
      reason: 'drop подтверждён вторым проходом',
    );
    expect(stage.restoredCards, 7);
    expect(stage.confirmedDrops, 4);
    expect(stage.promptTokens, 290);
    expect(stage.completionTokens, 87);
  });

  test('второй проход дал ok → карточка восстановлена', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (call == 0) {
        return _reply(
          request,
          (card, index) =>
              _idNumber(card.id) < 11 ? CriticVerdict.drop : CriticVerdict.ok,
        );
      }
      return _reply(request, (card, index) => CriticVerdict.ok);
    });
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(18),
      _context(),
    );

    expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
    expect(stage.restoredCards, 11);
    expect(stage.confirmedDrops, 0);
  });

  test('drop подтверждён вторым проходом: карточка отклонена', () async {
    final _FakeCritic critic = _FakeCritic((request, call) {
      if (call == 0) {
        return _reply(
          request,
          (card, index) =>
              _idNumber(card.id) < 4 ? CriticVerdict.drop : CriticVerdict.ok,
        );
      }
      return _reply(request, (card, index) => CriticVerdict.drop);
    });
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(18),
      _context(),
    );

    expect(verdicts.where((CardVerdict v) => v.isRejected), hasLength(4));
    expect(
      verdicts
          .where((CardVerdict v) => v.isRejected)
          .every((CardVerdict v) => v.reason == CardReasonCode.criticRejected),
      isTrue,
    );
    expect(stage.confirmedDrops, 4);
  });

  test(
    'второй проход снова > 40 % не-ok → breaker без третьего прохода',
    () async {
      final _FakeCritic critic = _FakeCritic((request, call) {
        if (call == 0) {
          return _reply(
            request,
            (card, index) =>
                _idNumber(card.id) < 11 ? CriticVerdict.drop : CriticVerdict.ok,
          );
        }
        return _reply(request, (card, index) => CriticVerdict.drop);
      });
      final CriticStage stage = CriticStage(critic: critic);

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        _cards(18),
        _context(),
      );

      expect(
        critic.requests,
        hasLength(3),
        reason: '1 + 2 перепроверки, не больше',
      );
      expect(stage.criticUnreliable, isTrue);
      expect(
        verdicts.every((CardVerdict v) => v.isAccepted),
        isTrue,
        reason:
            'решения критика не применяются, работают детерминированные стадии',
      );
      expect(stage.confirmedDrops, 0);

      final List<CardVerdict> again = await stage.evaluateBatch(
        <AcceptanceCard>[_card(99)],
        _context(),
      );
      expect(again.single.isAccepted, isTrue);
      expect(
        critic.requests,
        hasLength(3),
        reason: 'после breaker критика не вызывается до конца прогона',
      );
      expect(stage.skippedAfterBreaker, 1);
    },
  );

  test('18 карточек, все ok → ровно один запрос', () async {
    final _FakeCritic critic = _FakeCritic(
      (request, call) => _reply(request, (card, index) => CriticVerdict.ok),
    );
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(18),
      _context(),
    );

    expect(critic.requests, hasLength(1));
    expect(stage.requests, 1);
    expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
  });

  test('запрос несёт карточки, текст юнита и элементы <coverage>', () async {
    final _FakeCritic critic = _FakeCritic(
      (request, call) => _reply(request, (card, index) => CriticVerdict.ok),
    );
    final CriticStage stage = CriticStage(critic: critic);

    await stage.evaluateBatch(
      _cards(18),
      _context(unitText: 'Текст юнита про импульс и силу.'),
    );

    final CriticBatchRequest request = critic.requests.single;
    expect(request.cards, hasLength(18));
    expect(request.cards.first.front, contains('Вопрос 0'));
    expect(request.unitText, contains('импульс'));
    expect(request.coverageBlock, contains('не покрыто'));
    expect(request.stricter, isFalse);
    expect(request.repair, isFalse);
    expect(request.cards.first.id, isNotEmpty);
  });

  test('fix не отклоняет карточку; fix_hint длиннее 80 обрезается', () async {
    final String longHint = 'П' * 120;
    final _FakeCritic critic = _FakeCritic(
      (request, call) => _reply(
        request,
        (card, index) =>
            _idNumber(card.id) == 0 ? CriticVerdict.fix : CriticVerdict.ok,
        hintFor: (card, index) => _idNumber(card.id) == 0 ? longHint : '',
      ),
    );
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(18),
      _context(),
    );

    expect(verdicts.first.isNeedsFix, isTrue);
    expect(verdicts.first.hint, hasLength(80));
    expect(verdicts.skip(1).every((CardVerdict v) => v.isAccepted), isTrue);
    expect(critic.requests, hasLength(1), reason: 'fix без перепроверки');
    expect(stage.fixes, 1);
  });

  test(
    'drop notEducational подтверждается detectCardTrivia без второго прохода',
    () async {
      final AcceptanceCard trivia = const AcceptanceCard(<String, Object?>{
        'front': 'Сколько страниц в журнале?',
        'back': '5',
        'card_type': 'basic',
      });
      final _FakeCritic critic = _FakeCritic(
        (request, call) => _reply(
          request,
          (card, index) =>
              _idNumber(card.id) == 0 ? CriticVerdict.drop : CriticVerdict.ok,
          reason: CriticReason.notEducational,
        ),
      );
      final CriticStage stage = CriticStage(critic: critic);

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        <AcceptanceCard>[trivia, ..._cards(18).skip(1)],
        _context(),
      );

      expect(
        critic.requests,
        hasLength(1),
        reason: 'детерминированное подтверждение',
      );
      expect(verdicts.first.isRejected, isTrue);
      expect(verdicts.first.reason, CardReasonCode.organizationalTrivia);
      expect(stage.confirmedDrops, 1);
    },
  );

  test('выключенный прогон: критика не вызывается', () async {
    final _FakeCritic critic = _FakeCritic(
      (request, call) => throw StateError('критик не должен вызываться'),
    );
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(10),
      _context(enabled: false),
    );

    expect(critic.requests, isEmpty);
    expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
  });

  test('force: малый батч проверяется по настройке', () async {
    final _FakeCritic critic = _FakeCritic(
      (request, call) => _reply(request, (card, index) => CriticVerdict.ok),
    );
    final CriticStage stage = CriticStage(critic: critic);

    await stage.evaluateBatch(_cards(3), _context(enabled: false, force: true));

    expect(critic.requests, hasLength(1));
    expect(critic.requests.single.repair, isTrue);
  });

  test('force: повторный fix в раунде починки — drop, без breaker', () async {
    final _FakeCritic critic = _FakeCritic(
      (request, call) => _reply(
        request,
        (card, index) => CriticVerdict.fix,
        hintFor: (card, index) => 'Ещё раз',
      ),
    );
    final CriticStage stage = CriticStage(critic: critic);

    final List<CardVerdict> verdicts = await stage.evaluateBatch(
      _cards(3),
      _context(enabled: true, force: true),
    );

    expect(critic.requests, hasLength(1), reason: 'без второго прохода');
    expect(stage.criticUnreliable, isFalse);
    expect(verdicts.every((CardVerdict v) => v.isRejected), isTrue);
    expect(stage.repairDrops, 3);
    expect(stage.confirmedDrops, 0);
  });

  test(
    'фейковый критик детерминирован: одинаковый вход → одинаковый выход',
    () async {
      Future<(List<int>, List<bool>)> run() async {
        final _FakeCritic critic = _FakeCritic((request, call) {
          if (call == 0) {
            return _reply(
              request,
              (card, index) => _idNumber(card.id) < 5
                  ? CriticVerdict.drop
                  : CriticVerdict.ok,
              reason: CriticReason.unclear,
            );
          }
          return _reply(
            request,
            (card, index) => _idNumber(card.id).isEven
                ? CriticVerdict.ok
                : CriticVerdict.drop,
            reason: CriticReason.unclear,
          );
        });
        final CriticStage stage = CriticStage(critic: critic);
        final List<CardVerdict> verdicts = await stage.evaluateBatch(
          _cards(18),
          _context(),
        );
        return (
          critic.requests
              .map((CriticBatchRequest r) => r.cards.length)
              .toList(),
          verdicts.map((CardVerdict v) => v.isAccepted).toList(),
        );
      }

      final (List<int>, List<bool>) first = await run();
      final (List<int>, List<bool>) second = await run();

      expect(first.$1, second.$1);
      expect(first.$2, second.$2);
      expect(first.$1, <int>[18, 5]);
    },
  );
}
