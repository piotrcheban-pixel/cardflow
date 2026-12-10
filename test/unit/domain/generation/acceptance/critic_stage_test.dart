import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/acceptance/critic_stage.dart';
import 'package:tezo/domain/generation/acceptance/pipeline.dart';
import 'package:tezo/domain/generation/card_reason_code.dart';
import 'package:tezo/domain/generation/generation_error.dart';

import '../../../../helpers/distinct_questions.dart';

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

  // ---------------------------------------------------------------------------
  // S3-A3: окно текста, компактный ответ, пропуск детерминированных.
  // ---------------------------------------------------------------------------

  /// Цитата длиннее 40 символов и дословно есть в [_skipUnitText].
  const String skipExcerpt =
      'Импульс — это произведение массы на скорость и направление движения.';
  const String skipUnitText =
      'Импульс — это произведение массы на скорость и направление движения. '
      'Сила — мера взаимодействия тел, она меняет скорость тела.';

  AcceptanceCard skipCard(int index) => AcceptanceCard(<String, Object?>{
    'front': distinctQuestion(index),
    'back': distinctAnswer(index),
    'card_type': 'basic',
    'source_excerpt': skipExcerpt,
  }, sourceUnitId: 'u1');

  List<AcceptanceCard> skipCards(int count, {int from = 0}) => <AcceptanceCard>[
    for (var index = from; index < from + count; index++) skipCard(index),
  ];

  CardBatchContext skipContext() =>
      _context(unitText: skipUnitText, coverageBlock: '');

  group('компактный ответ критика (rejected-only)', () {
    test('нет вердикта для карточки — она принята', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) => CriticBatchResult(
          items: <CriticVerdictItem>[
            CriticVerdictItem(
              id: request.cards.first.id,
              verdict: CriticVerdict.drop,
              reason: CriticReason.unclear,
            ),
          ],
        ),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: false),
      );

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        _cards(18),
        _context(),
      );

      expect(verdicts, hasLength(18));
      expect(verdicts.first.isRejected, isTrue);
      expect(verdicts.skip(1).every((CardVerdict v) => v.isAccepted), isTrue);
      expect(critic.requests, hasLength(2), reason: 'первый проход + recheck');
    });

    test('пустой rejected — все приняты, без recheck', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: false),
      );

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        _cards(18),
        _context(),
      );

      expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
      expect(critic.requests, hasLength(1));
    });

    test('второй проход не вернул карточку — она восстановлена', () async {
      final _FakeCritic critic = _FakeCritic((request, call) {
        if (call == 0) {
          return CriticBatchResult(
            items: <CriticVerdictItem>[
              CriticVerdictItem(
                id: request.cards.first.id,
                verdict: CriticVerdict.drop,
                reason: CriticReason.unclear,
              ),
            ],
          );
        }
        // rejected-only: пустой ответ второго прохода = всё восстановлено.
        return const CriticBatchResult(items: <CriticVerdictItem>[]);
      });
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: false),
      );

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        _cards(18),
        _context(),
      );

      expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
      expect(stage.restoredCards, 1);
      expect(stage.confirmedDrops, 0);
      expect(critic.requests, hasLength(2));
    });

    test('невалидный ответ критика: fail-open, карточки не теряются', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) => throw const GenerationException(
          GenerationErrorCode.invalidResponse,
          details: 'не JSON',
        ),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: false),
      );

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        _cards(18),
        _context(),
      );

      expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
      expect(stage.criticUnreliable, isTrue);
    });
  });

  group('окно текста вокруг цитат', () {
    test('в запрос уходит окно, а не весь unitText', () async {
      final String filler = List<String>.filled(120, 'слово').join(' ');
      final String far = 'ДАЛЕКИЙ-МАРКЕР-БЕЗ-ЦИТАТЫ';
      final String unitText = '$filler $far $filler $skipExcerpt';
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: false),
      );

      await stage.evaluateBatch(<AcceptanceCard>[
        skipCard(0),
      ], _context(unitText: unitText));

      final String unitBlock = critic.requests.single.unitText;
      expect(unitBlock, contains('<fragment cards="c0">'));
      expect(unitBlock, contains('Импульс'));
      expect(unitBlock, isNot(contains(far)), reason: 'только окно ±300');
    });

    test('второй проход несёт окна только перепроверяемых карточек', () async {
      final _FakeCritic critic = _FakeCritic((request, call) {
        if (call == 0) {
          // Отклоняем первые 5: повторный проход — только они.
          final Iterable<CriticCardInput> dropped = request.cards.take(5);
          return CriticBatchResult(
            items: <CriticVerdictItem>[
              for (final CriticCardInput card in dropped)
                CriticVerdictItem(
                  id: card.id,
                  verdict: CriticVerdict.drop,
                  reason: CriticReason.unclear,
                ),
            ],
          );
        }
        return CriticBatchResult(
          items: <CriticVerdictItem>[
            for (final CriticCardInput card in request.cards)
              CriticVerdictItem(
                id: card.id,
                verdict: CriticVerdict.drop,
                reason: CriticReason.unclear,
              ),
          ],
        );
      });
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: false),
      );

      await stage.evaluateBatch(_cards(18), _context());

      expect(critic.requests, hasLength(2));
      expect(critic.requests[1].cards, hasLength(5));
      final String secondUnit = critic.requests[1].unitText;
      expect(secondUnit, contains('cards="c0 c1 c2 c3 c4"'));
      expect(secondUnit, isNot(contains('c5')));
    });
  });

  group('пропуск детерминированно подтверждённых карточек', () {
    test('цитата точная, рисков нет — критик не вызывается', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) => throw StateError('критик не должен вызываться'),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: true),
      );

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        skipCards(18),
        skipContext(),
      );

      expect(critic.requests, isEmpty);
      expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
      expect(stage.skippedByDeterministic, 18);
      expect(stage.requests, 0);
    });

    test('answer-in-front ≥ 0.35: карточка уходит критику', () async {
      final AcceptanceCard risky = AcceptanceCard(<String, Object?>{
        'front': 'Скольжение ротора — отношение чего к чему?',
        'back': 'скольжение ротора отношение частот',
        'card_type': 'basic',
        'source_excerpt': skipExcerpt,
      }, sourceUnitId: 'u1');
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: true),
      );

      final List<CardVerdict> verdicts = await stage.evaluateBatch(
        <AcceptanceCard>[risky, ...skipCards(16)],
        skipContext(),
      );

      expect(critic.requests, hasLength(1));
      expect(critic.requests.single.cards, hasLength(1));
      expect(stage.skippedByDeterministic, 16);
      expect(verdicts.every((CardVerdict v) => v.isAccepted), isTrue);
    });

    test('короткая цитата (< 40) не пропускается', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: true),
      );
      final AcceptanceCard short = AcceptanceCard(<String, Object?>{
        'front': distinctQuestion(1),
        'back': distinctAnswer(1),
        'card_type': 'basic',
        'source_excerpt': 'Импульс',
      }, sourceUnitId: 'u1');

      await stage.evaluateBatch(<AcceptanceCard>[
        short,
        ...skipCards(16, from: 2),
      ], skipContext());

      expect(critic.requests, hasLength(1));
      expect(critic.requests.single.cards, hasLength(1));
      expect(stage.skippedByDeterministic, 16);
    });

    test(
      'почти-дубль в порции (distance ≤ threshold+2) уходит критику',
      () async {
        final AcceptanceCard twinA = AcceptanceCard(<String, Object?>{
          'front': distinctQuestion(0),
          'back': distinctAnswer(0),
          'card_type': 'basic',
          'source_excerpt': skipExcerpt,
        }, sourceUnitId: 'u1');
        final AcceptanceCard twinB = AcceptanceCard(<String, Object?>{
          'front': distinctQuestion(0),
          'back': distinctAnswer(1),
          'card_type': 'basic',
          'source_excerpt': skipExcerpt,
        }, sourceUnitId: 'u1');
        final _FakeCritic critic = _FakeCritic(
          (request, call) =>
              const CriticBatchResult(items: <CriticVerdictItem>[]),
        );
        final CriticStage stage = CriticStage(
          critic: critic,
          settings: const CriticSettings(skipDeterministicallyConfirmed: true),
        );

        await stage.evaluateBatch(<AcceptanceCard>[
          twinA,
          twinB,
          ...skipCards(16, from: 2),
        ], skipContext());

        expect(critic.requests, hasLength(1));
        expect(critic.requests.single.cards, hasLength(2));
        expect(stage.skippedByDeterministic, 16);
      },
    );

    test('настройка по умолчанию (прод-путь) выключена: все карточки уходят критику', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      // S3-REVERT (A6): рискованный пропуск снят с прод-дефолта — параметр
      // `skipDeterministicallyConfirmed` в конструкторе теперь `false`.
      const CriticSettings settings = CriticSettings();
      expect(settings.skipDeterministicallyConfirmed, isFalse);
      final CriticStage stage = CriticStage(critic: critic);

      await stage.evaluateBatch(skipCards(18), skipContext());

      expect(critic.requests, hasLength(1));
      expect(critic.requests.single.cards, hasLength(18));
      expect(stage.skippedByDeterministic, 0);
    });

    test('раунд починки (force) не пропускает карточки', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: true),
      );

      await stage.evaluateBatch(
        skipCards(3),
        _context(unitText: skipUnitText, force: true),
      );

      expect(critic.requests, hasLength(1));
      expect(critic.requests.single.repair, isTrue);
      expect(stage.skippedByDeterministic, 0);
    });

    test('reset сбрасывает счётчик пропущенных', () async {
      final _FakeCritic critic = _FakeCritic(
        (request, call) =>
            const CriticBatchResult(items: <CriticVerdictItem>[]),
      );
      final CriticStage stage = CriticStage(
        critic: critic,
        settings: const CriticSettings(skipDeterministicallyConfirmed: true),
      );
      await stage.evaluateBatch(skipCards(3), skipContext());
      expect(stage.skippedByDeterministic, 3);

      stage.reset();

      expect(stage.skippedByDeterministic, 0);
    });
  });
}
