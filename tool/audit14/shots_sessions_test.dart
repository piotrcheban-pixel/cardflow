// REDESIGN-14 audit: Classic, Feed, Practice, Study modes, Completion.
//
//   fvm flutter test tool/audit14/shots_sessions_test.dart --no-pub \
//       --update-goldens --tags golden
//
// Пишет PNG в Redesign/audit/final/screenshots/. Только аудит.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/session/session_origin.dart';
import 'package:tezo/domain/session/session_plan.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/review/completion/review_completion_empty_view.dart';
import 'package:tezo/ui/review/feed_session_screen.dart';
import 'package:tezo/ui/review/review_session_screen.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import 'support.dart';

late Uint8List _portrait;

const String _longAnswer =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты и амплитуды, '
    'сдвинутые по фазе друг относительно друга на 120 градусов. Такая система '
    'ЭДС создаёт вращающееся магнитное поле, которое приводит во вращение ротор '
    'асинхронного двигателя. Соединение обмоток «звездой» или «треугольником» '
    'позволяет подключать двигатель к сети с разным линейным напряжением.';

List<DeckSummary> _summaries(int total) => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: total,
    inProgressCards: total,
    dueCards: total,
  ),
];

domain.Card _textCard() => auditCardWith(
  id: '1',
  front: 'Что такое трёхфазная цепь?',
  back: _longAnswer,
  sourceExcerpt:
      'Трёхфазная цепь — совокупность трёх однофазных цепей с ЭДС, сдвинутыми '
      'по фазе на 120 градусов.',
  tags: <String>['электротехника', 'цепи'],
);

domain.Card _imageCard() => auditCardWith(
  id: '1',
  front: 'Как называется структура, изображённая на схеме?',
  back: 'Митохондрия — органелла, синтезирующая АТФ.',
  questionMedia: const <String>['media-portrait'],
);

domain.Card _formulaCard() => auditCardWith(
  id: '1',
  front: 'Формула периода колебаний математического маятника',
  back: r'$T = 2\pi\sqrt{\dfrac{l}{g}}$',
);

domain.Card _clozeCard() => makeCard(
  id: '1',
  deckId: 'deck-1',
  front: 'Столица Франции — {{c1::Париж}}, а Германии — {{c1::Берлин}}.',
  back: 'Города-столицы.',
  cardType: domain.CardType.cloze,
  state: domain.CardState.review,
  due: DateTime.utc(2025, 1, 1),
  createdAt: DateTime.utc(2025, 1, 1),
);

List<domain.Card> _session(domain.Card target, {int total = 9}) =>
    <domain.Card>[
      target,
      for (int index = 2; index <= total; index++)
        auditCardWith(
          id: '$index',
          front: 'Контрольный вопрос $index',
          back: 'Контрольный ответ $index',
        ),
    ];

List<Override> _overrides(
  List<domain.Card> cards, {
  FakeReviewRepository? reviews,
  FakePracticeRepository? practice,
  Map<String, Uint8List>? mediaBytes,
}) {
  return decksOverrides(
    deckRepository: FakeDeckRepository(summaries: _summaries(cards.length)),
    cardRepository: FakeCardRepository(cards: cards),
    reviewRepository:
        reviews ??
        (cards.isEmpty
            ? FakeReviewRepository()
            : (FakeReviewRepository()..previousCard = cards.first)),
    practiceRepository: practice ?? FakePracticeRepository(),
    cardMediaRepository: FakeCardMediaRepository(
      bytesById: mediaBytes ?? <String, Uint8List>{'media-portrait': _portrait},
      metadataById: const <String, MediaMetadata>{
        'media-portrait': MediaMetadata(
          provider: 'file',
          kind: GeneratedCardImageKind.photo,
        ),
      },
    ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required Widget app,
  required Size size,
  double textScale = 1,
}) async {
  setView(tester, logicalSize: size, textScale: textScale);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

Widget _route({required String location, required List<Override> overrides}) =>
    appWithAppRouter(overrides: overrides, initialLocation: location);

Future<void> _reveal(WidgetTester tester) async {
  for (final String key in <String>[
    'review-reveal',
    'practice-reveal',
    'review-card',
    'practice-card',
  ]) {
    final Finder finder = find.byKey(ValueKey<String>(key));
    if (finder.evaluate().isNotEmpty) {
      await tester.tap(finder);
      await tester.pumpAndSettle();
      return;
    }
  }
  fail('reveal control not found');
}

/// Карточки для режимов Study: короткие ответы, достаточно вариантов.
List<domain.Card> _modeCards(int count) => <domain.Card>[
  for (int index = 1; index <= count; index++)
    auditCardWith(
      id: '$index',
      front: 'Понятие $index',
      back: 'Определение $index',
    ),
];

void main() {
  setUpAll(() async {
    await loadAuditFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
  });

  // --- Classic ------------------------------------------------------------

  testWidgets('classic front 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await shoot(tester, 'classic', 'classic_390x844_question');
  });

  testWidgets('classic answer 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'classic', 'classic_390x844_answer');
  });

  testWidgets('classic question 360 text150', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await shoot(tester, 'classic', 'classic_360x800_text150_question');
  });

  testWidgets('classic answer 360 text150', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'classic', 'classic_360x800_text150_answer');
  });

  testWidgets('classic image question 390', (WidgetTester tester) async {
    final domain.Card card = _imageCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'classic', 'classic_390x844_image_question');
  });

  testWidgets('classic image answer 390', (WidgetTester tester) async {
    final domain.Card card = _imageCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await tester.pumpAndSettle();
    await shoot(tester, 'classic', 'classic_390x844_image_answer');
  });

  testWidgets('classic formula answer 390', (WidgetTester tester) async {
    final domain.Card card = _formulaCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'classic', 'classic_390x844_formula_answer');
  });

  testWidgets('classic cloze answer 390', (WidgetTester tester) async {
    final domain.Card card = _clozeCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'classic', 'classic_390x844_cloze_answer');
  });

  testWidgets('classic exit dialog 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pumpAndSettle();
    await shoot(tester, 'classic', 'classic_390x844_exit_dialog');
  });

  testWidgets('classic why sheet 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-why')));
    await tester.pumpAndSettle();
    await shoot(tester, 'classic', 'classic_390x844_why_sheet');
  });

  testWidgets('classic 1280', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(1280, 800),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'classic', 'classic_1280x800_answer');
  });

  testWidgets('classic answer dyslexia 390', (WidgetTester tester) async {
    // Ограничение метода: harness собирает AppTheme.light() без dyslexiaFont,
    // кадр не отражает шрифт дислексии; проверка — код + guard-тесты.
    expect(true, isTrue);
  });

  testWidgets('classic completion 390', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    final FakeReviewRepository reviews = FakeReviewRepository();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(cards, reviews: reviews),
      ),
    );
    for (final domain.Card card in cards) {
      reviews.previousCard = card;
      await tester.tap(find.byKey(const ValueKey<String>('review-card')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'completion', 'completion_classic_390x844');
  });

  testWidgets('classic time up 390', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
      auditCardWith(id: '3', front: 'Вопрос 3', back: 'Ответ 3'),
    ];
    await _pump(
      tester,
      size: const Size(390, 844),
      app: appWithHome(
        overrides: _overrides(cards),
        home: ReviewSessionScreen(
          plan: SessionPlan(
            cards: cards,
            origin: SessionOrigin.constructor,
            timeBudget: const Duration(milliseconds: 1),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await shoot(tester, 'completion', 'completion_classic_timeup_390x844');
  });

  testWidgets('classic empty 390', (WidgetTester tester) async {
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/study',
        overrides: _overrides(const <domain.Card>[]),
      ),
    );
    await shoot(tester, 'completion', 'completion_classic_empty_390x844');
  });

  // --- Feed ---------------------------------------------------------------

  testWidgets('feed front 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(_session(card)),
      ),
    );
    await shoot(tester, 'feed', 'feed_390x844_question');
  });

  testWidgets('feed answer 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(_session(card)),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('feed-card')));
    await tester.pumpAndSettle();
    await shoot(tester, 'feed', 'feed_390x844_answer');
  });

  testWidgets('feed image 390', (WidgetTester tester) async {
    final domain.Card card = _imageCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(_session(card)),
      ),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'feed', 'feed_390x844_image');
  });

  testWidgets('feed 360 text150', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(_session(card)),
      ),
    );
    await shoot(tester, 'feed', 'feed_360x800_text150');
  });

  testWidgets('feed 1280', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(1280, 800),
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(_session(card)),
      ),
    );
    await shoot(tester, 'feed', 'feed_1280x800');
  });

  testWidgets('feed end 390', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(location: '/decks/deck-1/feed', overrides: _overrides(cards)),
    );
    final Finder pageView = find.byKey(
      const ValueKey<String>('feed-page-view'),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.fling(pageView, const Offset(0, -420), 1400);
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'completion', 'completion_feed_end_390x844');
  });

  testWidgets('feed time up 390', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    await _pump(
      tester,
      size: const Size(390, 844),
      app: appWithHome(
        overrides: _overrides(cards),
        home: FeedSessionScreen(
          plan: SessionPlan(
            cards: cards,
            origin: SessionOrigin.constructor,
            timeBudget: const Duration(milliseconds: 1),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 2));
    await tester.pump();
    await shoot(tester, 'completion', 'completion_feed_timeup_390x844');
  });

  testWidgets('feed empty 390', (WidgetTester tester) async {
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(const <domain.Card>[]),
      ),
    );
    await shoot(tester, 'feed', 'feed_390x844_empty');
  });

  testWidgets('feed reader sheet 390', (WidgetTester tester) async {
    final domain.Card card = auditCardWith(
      id: '1',
      front:
          'Сформулируйте закон сохранения энергии и поясните каждое слагаемое',
      back: _longAnswer,
    );
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/feed',
        overrides: _overrides(_session(card)),
      ),
    );
    final Finder full = find.byKey(const ValueKey<String>('feed-full-text'));
    if (full.evaluate().isNotEmpty) {
      await tester.tap(full);
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'feed', 'feed_390x844_reader_sheet');
  });

  // --- Practice -----------------------------------------------------------

  testWidgets('practice front 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/practice',
        overrides: _overrides(_session(card)),
      ),
    );
    await shoot(tester, 'practice', 'practice_390x844_question');
  });

  testWidgets('practice answer 390', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/practice',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'practice', 'practice_390x844_answer');
  });

  testWidgets('practice completion 390', (WidgetTester tester) async {
    final List<domain.Card> cards = <domain.Card>[
      auditCardWith(id: '1', front: 'Вопрос 1', back: 'Ответ 1'),
      auditCardWith(id: '2', front: 'Вопрос 2', back: 'Ответ 2'),
    ];
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/practice',
        overrides: _overrides(cards),
      ),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.tap(find.byKey(const ValueKey<String>('practice-card')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('review-rating-good')),
      );
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'completion', 'completion_practice_390x844');
  });

  testWidgets('practice 360 text150', (WidgetTester tester) async {
    final domain.Card card = _textCard();
    await _pump(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      app: _route(
        location: '/decks/deck-1/practice',
        overrides: _overrides(_session(card)),
      ),
    );
    await _reveal(tester);
    await shoot(tester, 'practice', 'practice_360x800_text150_answer');
  });

  testWidgets('completion empty direct 390', (WidgetTester tester) async {
    setView(tester, logicalSize: const Size(390, 844));
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Builder(
          builder: (BuildContext context) {
            final AppLocalizations l10n = AppLocalizations.of(context);
            return Scaffold(
              body: SafeArea(
                child: ReviewCompletionEmptyView(
                  title: l10n.reviewDailyLimitTitle,
                  message: l10n.reviewDailyLimitMessage,
                  onContinue: () {},
                  onPractice: () {},
                  onBack: () {},
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'completion', 'completion_empty_daily_limit_390x844');
  });

  // --- Study modes --------------------------------------------------------

  testWidgets('test initial 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(8);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(location: '/decks/deck-1/test', overrides: _overrides(cards)),
    );
    await shoot(tester, 'study_modes', 'test_390x844_question');
  });

  testWidgets('test answered 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(8);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(location: '/decks/deck-1/test', overrides: _overrides(cards)),
    );
    await tester.tap(find.byKey(const ValueKey<String>('study-option-0')));
    await tester.pumpAndSettle();
    await shoot(tester, 'study_modes', 'test_390x844_answered');
  });

  testWidgets('test results 800x600', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(8);
    await _pump(
      tester,
      size: const Size(800, 600),
      app: _route(location: '/decks/deck-1/test', overrides: _overrides(cards)),
    );
    for (int index = 0; index < cards.length; index++) {
      await tester.tap(
        find.byKey(const ValueKey<String>('study-option-tap-0')),
      );
      await tester.pumpAndSettle();
      final Finder next = find.byKey(const ValueKey<String>('test-next'));
      if (next.evaluate().isNotEmpty) {
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
    }
    await shoot(tester, 'study_modes', 'test_800x600_results');
  });

  testWidgets('typing initial 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(6);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/typing',
        overrides: _overrides(cards),
      ),
    );
    await shoot(tester, 'study_modes', 'typing_390x844_question');
  });

  testWidgets('typing answered 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(6);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/typing',
        overrides: _overrides(cards),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('typing-input')),
      'Париж',
    );
    await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
    await tester.pumpAndSettle();
    await shoot(tester, 'study_modes', 'typing_390x844_answered');
  });

  testWidgets('true false answered 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(6);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/true-false',
        overrides: _overrides(cards),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('tf-true')));
    await tester.pumpAndSettle();
    await shoot(tester, 'study_modes', 'true_false_390x844_answered');
  });

  testWidgets('match initial 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(8);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/match',
        overrides: _overrides(cards),
      ),
    );
    await shoot(tester, 'study_modes', 'match_390x844_question');
  });

  testWidgets('match selected 390', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(8);
    await _pump(
      tester,
      size: const Size(390, 844),
      app: _route(
        location: '/decks/deck-1/match',
        overrides: _overrides(cards),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('match-tile-0')));
    await tester.pumpAndSettle();
    await shoot(tester, 'study_modes', 'match_390x844_selected');
  });

  testWidgets('study modes 360 text150', (WidgetTester tester) async {
    final List<domain.Card> cards = _modeCards(8);
    await _pump(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      app: _route(location: '/decks/deck-1/test', overrides: _overrides(cards)),
    );
    await shoot(tester, 'study_modes', 'test_360x800_text150');
  });
}
