// REDESIGN-15 WAVE 1: реальные Flutter-рендеры до/после для CF-01…CF-03.
//
//   $env:WAVE1_OUT='before'; fvm flutter test tool/audit15/shots_wave1_test.dart \
//       --no-pub --update-goldens --tags golden
//   $env:WAVE1_OUT='after';  fvm flutter test tool/audit15/shots_wave1_test.dart \
//       --no-pub --update-goldens --tags golden
//
// PNG: Redesign/audit/fixes/wave1/<CF>/<before|after>/*.png. Только аудит.
@Tags(<String>['golden'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/generation_job.dart';
import 'package:tezo/domain/generation/generation_run.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/study/match_game.dart';
import 'package:tezo/domain/study/true_false_question.dart';
import 'package:tezo/domain/text/parsed_document.dart';
import 'package:tezo/ui/generation/generation_preview_screen.dart';
import 'package:tezo/ui/review/classic/classic_study_app_bar.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/study/study_session_chrome.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/fixes/wave1';

String get _phase {
  final String? value = Platform.environment['WAVE1_OUT'];
  return value == null || value.isEmpty ? 'after' : value;
}

Future<void> _shoot(WidgetTester tester, String cf, String name) async {
  // Аудит-харнесс: в состоянии «до» Rendering-исключения — это и есть
  // документируемый дефект; гасим их, чтобы кадр (с полосами) сохранился.
  while (tester.takeException() != null) {}
  final Directory dir = Directory('$_root/$cf/$_phase');
  dir.createSync(recursive: true);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$cf/$_phase/$name.png'),
  );
}

void main() {
  setUpAll(() async {
    await loadAuditFonts();
  });

  // --- Общие фикстуры ------------------------------------------------------

  List<domain.Card> studyCards(int count) => <domain.Card>[
    for (int index = 1; index <= count; index++)
      auditCardWith(
        id: '$index',
        front: 'Понятие $index',
        back: 'Определение $index',
      ),
  ];

  domain.Card classicCard({String id = '1'}) => auditCardWith(
    id: id,
    front: 'Что такое трёхфазная цепь?',
    back:
        'Трёхфазная цепь — это совокупность трёх однофазных электрических '
        'цепей, в которых действуют три синусоидальные ЭДС одинаковой частоты '
        'и амплитуды, сдвинутые по фазе на 120 градусов.',
    sourceExcerpt:
        'Трёхфазная цепь — совокупность трёх однофазных цепей с ЭДС, '
        'сдвинутыми по фазе на 120 градусов.',
  );

  List<Override> studyOverrides(List<domain.Card> cards, {String? deckName}) =>
      decksOverrides(
        deckRepository: FakeDeckRepository(
          summaries: <DeckSummary>[
            makeSummary(
              id: 'deck-1',
              name: deckName ?? 'Биология клетки',
              totalCards: cards.length,
              inProgressCards: cards.length,
              dueCards: cards.length,
            ),
          ],
        ),
        cardRepository: FakeCardRepository(cards: cards),
        reviewRepository: FakeReviewRepository()..previousCard = cards.first,
      );

  Widget route(String location, List<Override> overrides) =>
      appWithAppRouter(overrides: overrides, initialLocation: location);

  Future<void> pumpRoute(
    WidgetTester tester, {
    required String location,
    required Size size,
    double textScale = 1,
    String? deckName,
    List<domain.Card>? cards,
  }) async {
    final List<domain.Card> deck = cards ?? studyCards(9);
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      route(location, studyOverrides(deck, deckName: deckName)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> revealClassic(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('review-card')));
    await tester.pumpAndSettle();
  }

  // --- CF-01: итоги Study-режимов -----------------------------------------

  Future<void> finishTestMode(
    WidgetTester tester,
    List<domain.Card> cards, {
    required int correctCount,
  }) async {
    for (int index = 0; index < cards.length; index++) {
      final bool correct = index < correctCount;
      int? option;
      for (int candidate = 0; candidate < 6; candidate++) {
        final Finder tile = find.byKey(
          ValueKey<String>('study-option-tap-$candidate'),
        );
        if (tile.evaluate().isEmpty) continue;
        final bool matches = find
            .descendant(of: tile, matching: find.text(cards[index].back))
            .evaluate()
            .isNotEmpty;
        if (matches == correct) {
          option = candidate;
          break;
        }
      }
      if (option == null) fail('вариант не найден для карточки $index');
      await tester.tap(
        find.byKey(ValueKey<String>('study-option-tap-$option')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey<String>('test-next')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> finishTypingMode(
    WidgetTester tester,
    List<domain.Card> cards, {
    required int correctCount,
  }) async {
    for (int index = 0; index < cards.length; index++) {
      final bool correct = index < correctCount;
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        correct ? cards[index].back : 'неверный вариант',
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey<String>('typing-next')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> finishTrueFalseMode(
    WidgetTester tester,
    List<domain.Card> cards, {
    required int correctCount,
  }) async {
    final Map<String, TrueFalseQuestion> questions =
        <String, TrueFalseQuestion>{
          for (final TrueFalseQuestion question in buildTrueFalseQuestions(
            cards: cards,
            seed: 'deck-1'.hashCode,
          ))
            question.card.id: question,
        };
    for (int index = 0; index < cards.length; index++) {
      final TrueFalseQuestion question = questions[cards[index].id]!;
      final bool answerCorrect = index < correctCount;
      final bool tapTrue = answerCorrect == question.isTrue;
      await tester.tap(
        find.byKey(ValueKey<String>(tapTrue ? 'tf-true' : 'tf-false')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey<String>('tf-next')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> finishMatchMode(
    WidgetTester tester,
    List<domain.Card> cards,
  ) async {
    final MatchGame game = MatchGame.build(cards: cards, seed: 0);
    for (final domain.Card card in cards) {
      final List<int> tiles = <int>[
        for (final MatchTile tile in game.tiles)
          if (tile.cardId == card.id) tile.index,
      ];
      for (final int tile in tiles) {
        final Finder finder = find.byKey(ValueKey<String>('match-tile-$tile'));
        await tester.scrollUntilVisible(
          finder,
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(finder);
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  testWidgets('CF-01: Тест 2 из 8', (WidgetTester tester) async {
    final List<domain.Card> cards = studyCards(8);
    await pumpRoute(
      tester,
      location: '/decks/deck-1/test',
      size: const Size(390, 844),
      cards: cards,
    );
    await finishTestMode(tester, cards, correctCount: 2);
    await _shoot(tester, 'CF-01', 'test_results_2of8_390x844');
  });

  testWidgets('CF-01: Ввод 1 из 5', (WidgetTester tester) async {
    final List<domain.Card> cards = studyCards(5);
    await pumpRoute(
      tester,
      location: '/decks/deck-1/typing',
      size: const Size(390, 844),
      cards: cards,
    );
    await finishTypingMode(tester, cards, correctCount: 1);
    await _shoot(tester, 'CF-01', 'typing_results_1of5_390x844');
  });

  testWidgets('CF-01: Верно/Неверно 1 из 5', (WidgetTester tester) async {
    final List<domain.Card> cards = studyCards(5);
    await pumpRoute(
      tester,
      location: '/decks/deck-1/true-false',
      size: const Size(390, 844),
      cards: cards,
    );
    await finishTrueFalseMode(tester, cards, correctCount: 1);
    await _shoot(tester, 'CF-01', 'truefalse_results_1of5_390x844');
  });

  testWidgets('CF-01: Пары — собственный итог', (WidgetTester tester) async {
    final List<domain.Card> cards = studyCards(6);
    await pumpRoute(
      tester,
      location: '/decks/deck-1/match',
      size: const Size(800, 600),
      cards: cards,
    );
    await finishMatchMode(tester, cards);
    await _shoot(tester, 'CF-01', 'match_completed_800x600');
  });

  testWidgets('CF-01: обязательные случаи 2/8, 0/8, 8/8, 1/1', (
    WidgetTester tester,
  ) async {
    final List<(int, int)> cases = <(int, int)>[(2, 8), (0, 8), (8, 8), (1, 1)];
    for (final (int correct, int total) in cases) {
      final List<domain.Card> mistakes = <domain.Card>[
        for (int index = 0; index < total - correct; index++)
          makeCard(
            id: 'm$index',
            deckId: 'deck-1',
            front: 'Понятие ${index + 1}',
            back: 'Определение ${index + 1}',
          ),
      ];
      setView(tester, logicalSize: const Size(390, 844));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        appWithHome(
          overrides: const <Override>[],
          home: Builder(
            builder: (BuildContext context) {
              return Scaffold(
                body: StudyResultsView(
                  accuracy: total == 0 ? 0 : (correct * 100 / total).round(),
                  correct: correct,
                  total: total,
                  mistakes: mistakes,
                  onRepeatMistakes: mistakes.isEmpty ? null : () {},
                  onDone: () {},
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _shoot(tester, 'CF-01', 'cases_${correct}of$total');
    }
  });

  // --- CF-02: шапка «Классики» --------------------------------------------

  testWidgets('CF-02: шапка 360/100, 130, 150 и 390/150', (
    WidgetTester tester,
  ) async {
    for (final (String label, Size size, double scale)
        in <(String, Size, double)>[
          ('360x800_text100', const Size(360, 800), 1),
          ('360x800_text130', const Size(360, 800), 1.3),
          ('360x800_text150', const Size(360, 800), 1.5),
          ('390x844_text150', const Size(390, 844), 1.5),
        ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpRoute(
        tester,
        location: '/decks/deck-1/study',
        size: size,
        textScale: scale,
        cards: <domain.Card>[classicCard(), ...studyCards(8)],
      );
      await _shoot(tester, 'CF-02', 'classic_$label');
    }
  });

  testWidgets('CF-02: длинное имя и длинный счётчик', (
    WidgetTester tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1/study',
      size: const Size(360, 800),
      textScale: 1.5,
      deckName: 'Квантовая механика и статистическая физика',
      cards: <domain.Card>[classicCard(), ...studyCards(8)],
    );
    await _shoot(tester, 'CF-02', 'classic_360x800_text150_longname');

    // Длинный номер сессии (3 цифры) — шапка без данных сессии.
    await tester.pumpWidget(const SizedBox.shrink());
    setView(tester, logicalSize: const Size(360, 800), textScale: 1.5);
    await tester.pumpWidget(
      appWithHome(
        overrides: const <Override>[],
        home: Scaffold(
          appBar: ClassicStudyAppBar(
            title: 'Биология клетки',
            current: 99,
            total: 123,
            onClose: () {},
            undoEnabled: true,
            onUndo: () {},
            whyExcerpt: 'Цитата источника',
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-02', 'classic_360x800_text150_longcounter');
  });

  testWidgets('CF-02: состояние ответа с undo на 150 %', (
    WidgetTester tester,
  ) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1/study',
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <domain.Card>[
        classicCard(),
        classicCard(id: '2'),
        ...studyCards(8),
      ],
    );
    await revealClassic(tester);
    await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
    await tester.pumpAndSettle();
    await _shoot(tester, 'CF-02', 'classic_360x800_text150_with_undo');
  });

  testWidgets('CF-02: десктоп 1280/100', (WidgetTester tester) async {
    await pumpRoute(
      tester,
      location: '/decks/deck-1/study',
      size: const Size(1280, 800),
      cards: <domain.Card>[classicCard(), ...studyCards(8)],
    );
    await revealClassic(tester);
    await _shoot(tester, 'CF-02', 'classic_1280x800_text100_answer');
  });

  // --- CF-03: предпросмотр генерации --------------------------------------

  const List<GeneratedCard> previewCards = <GeneratedCard>[
    GeneratedCard(
      front: 'Что такое фотосинтез?',
      back: 'Процесс синтеза органических веществ из неорганических на свету.',
      cardType: domain.CardType.basic,
      tags: <String>['биология'],
    ),
    GeneratedCard(
      front: 'Где происходит световая фаза фотосинтеза?',
      back: 'В тилакоидах хлоропластов.',
      cardType: domain.CardType.basic,
      tags: <String>['биология'],
    ),
    GeneratedCard(
      front: 'Кто открыл фотосинтез?',
      back: 'Ян Ингенхауз в 1779 году.',
      cardType: domain.CardType.basic,
      tags: <String>['история'],
    ),
  ];

  GenerationRunResult previewResult(List<GeneratedCard> cards) {
    return GenerationRunResult(
      jobId: 'job-1',
      status: GenerationJobStatus.done,
      cards: cards,
      failures: const <GenerationChunkFailure>[],
      tokensUsed: 2140,
      estimatedTokens: 1800,
      duplicatesRemoved: 0,
      chunkCount: 1,
      cancelled: false,
    );
  }

  GenerationRunRequest previewRequest() {
    return GenerationRunRequest(
      documents: const <ParsedDocument>[],
      account: testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
      deckName: 'Новая колода',
    );
  }

  Future<void> pumpPreview(
    WidgetTester tester, {
    required Size size,
    double textScale = 1,
    List<GeneratedCard> cards = previewCards,
  }) async {
    setView(tester, logicalSize: size, textScale: textScale);
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          ...decksOverrides(
            deckRepository: FakeDeckRepository(summaries: auditSummaries()),
            cardRepository: FakeCardRepository(),
            providerAccountsStore: FakeProviderAccountsStore(
              ProviderAccounts.empty.withAccount(
                testProviderAccount(presetId: 'openai', modelId: 'gpt-4o'),
              ),
            ),
            apiKeyStore: FakeApiKeyStore(<String, String>{
              'openai': 'sk-audit',
            }),
          ),
          generationRunnerProvider.overrideWithValue(FakeGenerationRunner()),
          generationCardStoreProvider.overrideWithValue(
            FakeGenerationCardStore(),
          ),
        ],
        home: GenerationPreviewScreen(
          request: previewRequest(),
          result: previewResult(cards),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollPreview(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      240,
      scrollable: find
          .descendant(
            of: find.byKey(const ValueKey<String>('generation-preview-list')),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('CF-03: 360/100, 360/130, 360/150, 390/100, 390/150', (
    WidgetTester tester,
  ) async {
    for (final (String label, Size size, double scale)
        in <(String, Size, double)>[
          ('360x800_text100', const Size(360, 800), 1),
          ('360x800_text130', const Size(360, 800), 1.3),
          ('360x800_text150', const Size(360, 800), 1.5),
          ('390x844_text100', const Size(390, 844), 1),
          ('390x844_text150', const Size(390, 844), 1.5),
        ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpPreview(tester, size: size, textScale: scale);
      await scrollPreview(
        tester,
        find.byKey(const ValueKey<String>('generation-preview-card-0')),
      );
      await _shoot(tester, 'CF-03', 'preview_$label');
    }
  });

  testWidgets('CF-03: длинное название карточки', (WidgetTester tester) async {
    final GeneratedCard longCard = GeneratedCard(
      front: List<String>.filled(
        12,
        'Очень длинное название карточки для проверки переноса',
      ).join(' '),
      back: 'Ответ с длинным названием карточки.',
      cardType: domain.CardType.basic,
      tags: const <String>['биология'],
    );
    await pumpPreview(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <GeneratedCard>[longCard],
    );
    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-card-0')),
    );
    await _shoot(tester, 'CF-03', 'preview_360x800_text150_longtitle');
  });

  testWidgets('CF-03: все типы карточек', (WidgetTester tester) async {
    await pumpPreview(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <GeneratedCard>[
        GeneratedCard(
          front: 'Обычная карточка',
          back: 'Ответ',
          cardType: domain.CardType.basic,
          tags: const <String>['биология'],
        ),
        GeneratedCard(
          front: 'Обратная карточка',
          back: 'Ответ',
          cardType: domain.CardType.basicReversed,
          tags: const <String>['биология'],
        ),
        GeneratedCard(
          front: 'Пропуск {{c1::слова}}',
          back: 'Ответ',
          cardType: domain.CardType.cloze,
          tags: const <String>['биология'],
        ),
        GeneratedCard(
          front: 'Изображение с маской',
          back: 'Ответ',
          cardType: domain.CardType.basic,
          isOcclusion: true,
          tags: const <String>['биология'],
        ),
      ],
    );
    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-card-0')),
    );
    await _shoot(tester, 'CF-03', 'preview_360x800_text150_types');
    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-card-3')),
    );
    await _shoot(tester, 'CF-03', 'preview_360x800_text150_types_occlusion');
  });

  testWidgets('CF-03: карточка с изображением', (WidgetTester tester) async {
    final Uint8List portrait = File(
      'journal/iteration-7.14/images/biology/02.png',
    ).readAsBytesSync();
    GeneratedCard card() => makeGeneratedCard(
      front: 'Что обозначено цифрой 10 на схеме?',
      back: 'Ядро клетки.',
      cardType: domain.CardType.basic,
      questionImages: <GeneratedCardImage>[
        makeCardImage(mediaType: AttachmentMediaType.png, bytes: portrait),
      ],
      tags: const <String>['биология'],
    );
    await pumpPreview(
      tester,
      size: const Size(360, 800),
      textScale: 1.5,
      cards: <GeneratedCard>[card()],
    );
    await scrollPreview(
      tester,
      find.byKey(const ValueKey<String>('generation-preview-card-0')),
    );
    await _shoot(tester, 'CF-03', 'preview_360x800_text150_image');
  });
}
