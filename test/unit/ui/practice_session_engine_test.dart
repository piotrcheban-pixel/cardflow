import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/scheduling/rating.dart';
import 'package:tezo/ui/review/practice_session_engine.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/review_fakes.dart';

/// Движок тренировки (ADR-025, итерация 7.11): очередь без FSRS, раскрытие,
/// оценки в журнал practice, undo, ошибки БД.
void main() {
  final start = DateTime.utc(2026, 11, 15, 19);

  late DateTime clockNow;
  late FakePracticeRepository repository;
  late PracticeSessionEngine engine;
  late List<Card> cards;

  DateTime now() => clockNow;

  void advance(Duration duration) => clockNow = clockNow.add(duration);

  setUp(() {
    clockNow = start;
    repository = FakePracticeRepository();
    cards = <Card>[
      makeCard(
        id: 'card-1',
        deckId: 'deck-1',
        front: 'Первый',
        createdAt: DateTime.utc(2026, 11, 10),
      ),
      makeCard(
        id: 'card-2',
        deckId: 'deck-1',
        front: 'Второй',
        state: CardState.review,
        due: start.add(const Duration(days: 3)),
        createdAt: DateTime.utc(2026, 11, 11),
      ),
      makeCard(
        id: 'card-3',
        deckId: 'deck-1',
        front: 'Приостановлена',
        suspended: true,
        createdAt: DateTime.utc(2026, 11, 9),
      ),
    ];
    engine = PracticeSessionEngine(
      cards: cards,
      practiceRepository: repository,
      clock: now,
    );
  });

  test('start: очередь без FSRS-фильтра, приостановленные исключены', () {
    engine.start();

    final state = engine.state;
    expect(state.total, 2);
    expect(state.current!.id, 'card-1', reason: 'createdAt ASC');
    expect(state.revealed, isFalse);
    expect(state.isCompleted, isFalse);
  });

  test('reveal раскрывает ответ; повторный — no-op', () {
    engine.start();
    engine.reveal();
    expect(engine.state.revealed, isTrue);
    engine.reveal();
    expect(engine.state.revealed, isTrue);
  });

  test('rate пишет practice-оценку и переходит к следующей карточке', () async {
    engine.start();
    engine.reveal();
    advance(const Duration(seconds: 5));
    final bool rated = await engine.rate(Rating.good);

    expect(rated, isTrue);
    expect(repository.cardIds, <String>['card-1']);
    expect(repository.ratings, <Rating>[Rating.good]);
    expect(repository.elapsedTimes.single, const Duration(seconds: 5));
    expect(engine.state.index, 1);
    expect(engine.state.current!.id, 'card-2');
    expect(engine.state.revealed, isFalse);
    expect(engine.state.undoCount, 1);
  });

  test('rate на завершённой тренировке — false, без записи', () async {
    engine.start();
    engine.reveal();
    await engine.rate(Rating.easy);
    engine.reveal();
    await engine.rate(Rating.easy);
    expect(engine.state.isCompleted, isTrue);

    expect(await engine.rate(Rating.good), isFalse);
    expect(repository.ratings, <Rating>[Rating.easy, Rating.easy]);
  });

  test('undo возвращает на предыдущую карточку и удаляет запись', () async {
    engine.start();
    engine.reveal();
    final bool rated = await engine.rate(Rating.hard);
    expect(rated, isTrue);

    final bool undone = await engine.undo();

    expect(undone, isTrue);
    expect(repository.undoneLogIds, <String>['practice-log-1']);
    expect(engine.state.index, 0);
    expect(engine.state.revealed, isTrue);
    expect(engine.state.undoCount, 0);
  });

  test('undo без оценок — false', () async {
    engine.start();
    expect(await engine.undo(), isFalse);
  });

  test('ошибка записи: busy сбрасывается, состояние не двигается', () async {
    repository.recordError = StateError('БД');
    engine.start();
    engine.reveal();

    await expectLater(engine.rate(Rating.good), throwsStateError);
    expect(engine.state.index, 0);
    expect(engine.state.busy, isFalse);
  });

  test('busy во время записи: повторная оценка не проходит', () async {
    final Completer<void> gate = Completer<void>();
    repository.recordGate = gate;
    engine.start();
    engine.reveal();

    final Future<bool> pending = engine.rate(Rating.good);
    expect(engine.state.busy, isTrue);
    expect(await engine.rate(Rating.easy), isFalse);

    gate.complete();
    expect(await pending, isTrue);
    expect(repository.ratings, <Rating>[Rating.good]);
  });

  test('повторный start не пересобирает очередь', () {
    engine.start();
    engine.reveal();
    engine.start();
    expect(engine.state.revealed, isTrue);
    expect(engine.state.total, 2);
  });

  // SM-013: отмена последней тренировочной оценки уже возможна из `completed`;
  // тесты фиксируют контракт для Undo на экране завершения.
  group('SM-013: Undo последней оценки после завершения', () {
    Future<void> completeAll() async {
      engine.reveal();
      await engine.rate(Rating.good);
      engine.reveal();
      await engine.rate(Rating.easy);
    }

    test(
      'Undo переводит completed в active и возвращает последнюю карточку',
      () async {
        engine.start();
        await completeAll();
        expect(engine.state.isCompleted, isTrue);
        expect(engine.state.current, isNull);

        expect(await engine.undo(), isTrue);

        expect(engine.state.isCompleted, isFalse);
        expect(engine.state.index, 1);
        expect(engine.state.current!.id, 'card-2');
        expect(engine.state.revealed, isTrue);
        expect(engine.state.busy, isFalse);
        expect(engine.state.undoCount, 1);
        expect(repository.undoneLogIds, <String>['practice-log-2']);
      },
    );

    test('отменяется только последняя тренировочная запись', () async {
      engine.start();
      await completeAll();
      expect(repository.ratings, <Rating>[Rating.good, Rating.easy]);

      expect(await engine.undo(), isTrue);

      expect(repository.undoneLogIds, <String>['practice-log-2']);
      expect(
        repository.ratings,
        hasLength(2),
        reason: 'ранняя запись сохранена',
      );
    });

    test('повторная оценка после Undo снова завершает тренировку', () async {
      engine.start();
      await completeAll();
      await engine.undo();

      expect(await engine.rate(Rating.hard), isTrue);

      expect(engine.state.isCompleted, isTrue);
      expect(repository.ratings, <Rating>[
        Rating.good,
        Rating.easy,
        Rating.hard,
      ]);
      expect(repository.undoneLogIds, <String>['practice-log-2']);
    });

    test('ошибка БД при Undo из completed не меняет состояние', () async {
      engine.start();
      await completeAll();
      repository.undoError = StateError('нет связи');

      await expectLater(engine.undo(), throwsStateError);

      expect(engine.state.isCompleted, isTrue);
      expect(engine.state.undoCount, 2);
      expect(engine.state.busy, isFalse);
      expect(repository.undoneLogIds, isEmpty);
    });

    test(
      'повторный Undo во время транзакции не отменяет вторую запись',
      () async {
        engine.start();
        await completeAll();
        final Completer<void> gate = Completer<void>();
        repository.undoGate = gate;

        final Future<bool> first = engine.undo();
        expect(engine.state.busy, isTrue);
        expect(await engine.undo(), isFalse);

        gate.complete();
        expect(await first, isTrue);
        expect(repository.undoneLogIds, <String>['practice-log-2']);
        expect(engine.state.isCompleted, isFalse);
      },
    );

    test(
      'dispose во время Undo после завершения не дёргает слушателей',
      () async {
        engine.start();
        await completeAll();
        final Completer<void> gate = Completer<void>();
        repository.undoGate = gate;

        final Future<bool> pending = engine.undo();
        var notifications = 0;
        engine.addListener(() => notifications++);
        engine.dispose();
        gate.complete();

        await expectLater(pending, completion(isTrue));
        expect(notifications, 0);
        expect(repository.undoneLogIds, <String>['practice-log-2']);
      },
    );
  });

  // F-08 (RM-06): движок тренировки, как и Classic, не принимает оценку до
  // раскрытия ответа — экранная защита не единственная.
  group('F-08/RM-06: оценка до раскрытия ответа не принимается', () {
    test(
      'rate до reveal возвращает false и не пишет practice-запись',
      () async {
        engine.start();

        final bool blocked = await engine.rate(Rating.good);

        expect(blocked, isFalse, reason: 'ответ не раскрыт — оценки нет');
        expect(repository.ratings, isEmpty, reason: 'журнал не тронут');
        expect(repository.cardIds, isEmpty);
        expect(engine.state.index, 0);
        expect(engine.state.current!.id, 'card-1');
        expect(engine.state.revealed, isFalse);
        expect(engine.state.busy, isFalse);
        expect(engine.state.undoCount, 0);

        // Нормальный сценарий: после раскрытия оценка принимается.
        engine.reveal();
        expect(await engine.rate(Rating.good), isTrue);
        expect(repository.ratings, <Rating>[Rating.good]);
        expect(engine.state.index, 1);
      },
    );

    test('следующая карточка снова закрыта: нужен новый reveal', () async {
      engine.start();
      engine.reveal();
      expect(await engine.rate(Rating.good), isTrue);

      expect(await engine.rate(Rating.easy), isFalse);
      expect(repository.ratings, <Rating>[Rating.good]);
      expect(engine.state.current!.id, 'card-2');
      expect(engine.state.revealed, isFalse);

      engine.reveal();
      expect(await engine.rate(Rating.easy), isTrue);
      expect(engine.state.isCompleted, isTrue);
    });

    test('после Undo ответ раскрыт — повторная оценка разрешена', () async {
      engine.start();
      engine.reveal();
      expect(await engine.rate(Rating.hard), isTrue);
      expect(await engine.undo(), isTrue);
      expect(engine.state.revealed, isTrue, reason: 'ответ уже показывали');

      expect(
        await engine.rate(Rating.hard),
        isTrue,
        reason: 'повторный reveal не требуется',
      );
      expect(repository.ratings, <Rating>[Rating.hard, Rating.hard]);
      expect(engine.state.index, 1);
    });
  });
}
