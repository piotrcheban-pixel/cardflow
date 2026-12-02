import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/card_image_finder.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/generation_attachment.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';
import 'package:cardflow/domain/generation/images/image_strategy.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';

/// P8.1: три стратегии (`concrete | abstract | none`) вместо бинарного
/// `image_required`; `none` — нормальный результат, заглушек нет.
void main() {
  const ProviderAccount account = ProviderAccount(
    id: 'test',
    label: 'Test',
    protocol: ProviderProtocol.openai,
    baseUrl: 'https://example.test',
    modelId: 'test-model',
  );

  GeneratedCard card(
    int index, {
    ImageStrategy? strategy,
    String? query,
    List<GeneratedCardImage> images = const <GeneratedCardImage>[],
  }) => GeneratedCard(
    front: 'Вопрос $index',
    back: 'Ответ $index',
    cardType: CardType.basic,
    tags: <String>['тема'],
    unitId: 'unit-$index',
    imageStrategy: strategy,
    imageQuery: query,
    questionImages: images,
  );

  List<GeneratedCard> cards(int count) => <GeneratedCard>[
    for (var index = 0; index < count; index++) card(index),
  ];

  GeneratedCardImage image(
    String query, {
    GeneratedCardImageKind? kind,
    Uint8List? bytes,
    String? sourceUrl,
  }) => GeneratedCardImage(
    // Уникальные байты на запрос: дедупликация по хэшу не должна склеивать
    // разные картинки в существующих сценариях.
    bytes:
        bytes ??
        Uint8List.fromList(<int>[0x89, 0x50, 0x4E, 0x47, ...query.codeUnits]),
    mediaType: AttachmentMediaType.png,
    query: query,
    kind: kind ?? GeneratedCardImageKind.photo,
    provider: 'fake',
    sourceUrl: sourceUrl,
  );

  ImageStrategyDecision decision(ImageStrategy strategy, String? query) =>
      ImageStrategyDecision(
        strategy: strategy,
        reason: 'решение',
        query: query,
        fallbackQuery: query == null ? null : '$query fallback',
        kind: GeneratedCardImageKind.diagram,
      );

  test(
    'concrete/abstract/none: счётчики и причины без precision/recall',
    () async {
      final _FakeClassifier classifier = _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard item in batch)
            switch (int.parse(item.key)) {
              < 3 => decision(ImageStrategy.concrete, 'q${item.key}'),
              < 6 => decision(ImageStrategy.abstract, 'q${item.key}'),
              _ => const ImageStrategyDecision.none(reason: 'простой факт'),
            },
        ],
      );
      final _TrackingFinder finder = _TrackingFinder(
        found: <String, GeneratedCardImage?>{
          'q0': image('q0'),
          'q1': image('q1'),
          'q3': image('q3', kind: GeneratedCardImageKind.illustration),
          'q4': image('q4'),
        },
      );
      final ImageStageOutcome outcome = await ImageStage(
        classifier: classifier,
        finder: finder,
        verifier: _FakeVerifier(rejectedQueries: <String>{'q4'}),
        store: _FakeStore(),
      ).run(cards(9), runId: 'run-1', account: account);

      expect(outcome.report.concrete, 3);
      expect(outcome.report.abstract, 3);
      expect(outcome.report.none, 3);
      expect(outcome.report.withImage, 3, reason: 'q0, q1, q3');
      expect(outcome.report.withImageConcrete, 2);
      expect(outcome.report.withImageAbstract, 1);
      expect(outcome.report.withoutImage, 6, reason: '3 none + q2 + q4 + q5');
      expect(outcome.report.reasons[ImageStageReason.strategyNone], 3);
      expect(outcome.report.reasons[ImageStageReason.notFound], 2);
      expect(outcome.report.reasons[ImageStageReason.rejected], 1);
      expect(finder.queries, <String>[
        'q0',
        'q1',
        'q2',
        'q3',
        'q4',
        'q5',
      ], reason: 'none не ищется');
      expect(
        outcome.cards.every((GeneratedCard item) => item.imageStrategy != null),
        isTrue,
        reason: 'стратегия записывается в карточку для черновика v2',
      );
      expect(
        outcome.cards.where((GeneratedCard item) => item.hasImages).length,
        3,
      );
    },
  );

  test('abstract: принимается любой релевантный тип картинки', () async {
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard item in batch)
            decision(ImageStrategy.abstract, 'q${item.key}'),
        ],
      ),
      finder: _TrackingFinder(
        found: <String, GeneratedCardImage?>{
          'q0': image('q0', kind: GeneratedCardImageKind.illustration),
          'q1': image('q1', kind: GeneratedCardImageKind.diagram),
          'q2': image('q2', kind: GeneratedCardImageKind.photo),
        },
      ),
      verifier: _FakeVerifier(),
      store: _FakeStore(),
    ).run(cards(3), runId: 'run-2', account: account);

    expect(outcome.report.withImageAbstract, 3);
    expect(outcome.report.withoutImage, 0);
  });

  test('стратегия из карточки не переспрашивается у классификатора', () async {
    final _FakeClassifier classifier = _FakeClassifier(
      (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
        for (final ImageClassifyCard _ in batch)
          decision(ImageStrategy.none, null),
      ],
    );
    final List<GeneratedCard> input = <GeneratedCard>[
      card(0, strategy: ImageStrategy.concrete, query: 'q0'),
      card(1, strategy: ImageStrategy.none),
      card(2, strategy: ImageStrategy.abstract, query: 'q2'),
    ];
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{
        'q0': image('q0'),
        'q2': image('q2'),
      },
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: classifier,
      finder: finder,
      verifier: _FakeVerifier(),
      store: _FakeStore(),
    ).run(input, runId: 'run-3', account: account);

    expect(classifier.calls, 0);
    expect(finder.queries, <String>['q0', 'q2']);
    expect(outcome.report.withImage, 2);
    expect(outcome.report.withoutImage, 1);
    expect(outcome.report.reasons[ImageStageReason.strategyNone], 1);
  });

  test('сбой батча классификатора: остальные батчи обрабатываются', () async {
    final _FakeClassifier classifier = _FakeClassifier(
      (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
        for (final ImageClassifyCard item in batch)
          decision(ImageStrategy.concrete, 'q${item.key}'),
      ],
      failBatches: <int>{1},
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: classifier,
      finder: _TrackingFinder(
        found: <String, GeneratedCardImage?>{
          for (var index = 0; index < 20; index++) 'q$index': image('q$index'),
        },
      ),
      verifier: _FakeVerifier(),
      store: _FakeStore(),
      policy: const ImageStagePolicy(classifyBatchSize: 20),
    ).run(cards(25), runId: 'run-4', account: account);

    expect(classifier.calls, 2);
    expect(outcome.report.classifierFailures, 5);
    expect(outcome.report.withImage, 20);
    expect(outcome.report.withoutImage, 5);
    expect(outcome.report.reasons[ImageStageReason.classifierUnavailable], 5);
  });

  test('сбой поиска/записи одной карточки не блокирует остальные', () async {
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard item in batch)
            decision(ImageStrategy.concrete, 'q${item.key}'),
        ],
      ),
      finder: _TrackingFinder(
        found: <String, GeneratedCardImage?>{
          'q0': image('q0'),
          'q1': image('q1'),
          'q2': image('q2'),
        },
        throwQueries: <String>{'q0'},
      ),
      verifier: _FakeVerifier(rejectedQueries: <String>{'q1'}),
      store: _FakeStore(failQuery: 'q2'),
    ).run(cards(3), runId: 'run-5', account: account);

    expect(outcome.report.reasons[ImageStageReason.searchFailed], 1);
    expect(outcome.report.reasons[ImageStageReason.rejected], 1);
    expect(outcome.report.reasons[ImageStageReason.storeFailed], 1);
    expect(outcome.report.withImage, 0);
    expect(outcome.report.entries, hasLength(3));
  });

  test('бюджет поиска: после исчерпания новые карточки не ищутся', () async {
    DateTime clock = DateTime.utc(2026, 12, 2);
    final _TrackingFinder finder = _TrackingFinder(
      onFind: (String query) => clock = clock.add(const Duration(seconds: 60)),
      found: <String, GeneratedCardImage?>{
        'q0': image('q0'),
        'q1': image('q1'),
        'q2': image('q2'),
        'q3': image('q3'),
      },
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard item in batch)
            decision(ImageStrategy.concrete, 'q${item.key}'),
        ],
      ),
      finder: finder,
      verifier: _FakeVerifier(),
      store: _FakeStore(),
      policy: const ImageStagePolicy(
        searchConcurrency: 1,
        searchBudget: Duration(seconds: 90),
      ),
      now: () => clock,
    ).run(cards(4), runId: 'run-6', account: account);

    expect(finder.queries, <String>['q0', 'q1']);
    expect(outcome.report.reasons[ImageStageReason.budgetExhausted], 2);
    expect(outcome.report.withImage, 2);
  });

  test('конкурентность поиска не превышает политику', () async {
    final _TrackingFinder finder = _TrackingFinder(
      delay: const Duration(milliseconds: 5),
      found: <String, GeneratedCardImage?>{
        for (var index = 0; index < 9; index++) 'q$index': image('q$index'),
      },
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard item in batch)
            decision(ImageStrategy.concrete, 'q${item.key}'),
        ],
      ),
      finder: finder,
      verifier: _FakeVerifier(),
      store: _FakeStore(),
      policy: const ImageStagePolicy(searchConcurrency: 3),
    ).run(cards(9), runId: 'run-7', account: account);

    expect(outcome.report.withImage, 9);
    expect(finder.maxActive, lessThanOrEqualTo(3));
    expect(finder.queries, hasLength(9));
  });

  test(
    'карточка с готовой картинкой не классифицируется и не ищется',
    () async {
      final _FakeClassifier classifier = _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard item in batch)
            decision(ImageStrategy.concrete, 'q${item.key}'),
        ],
      );
      final _TrackingFinder finder = _TrackingFinder();
      final ImageStageOutcome outcome =
          await ImageStage(
            classifier: classifier,
            finder: finder,
            verifier: _FakeVerifier(),
            store: _FakeStore(),
          ).run(
            <GeneratedCard>[
              card(0, images: <GeneratedCardImage>[image('existing')]),
            ],
            runId: 'run-8',
            account: account,
          );

      expect(classifier.calls, 0);
      expect(finder.queries, isEmpty);
      expect(
        outcome.report.entries.single.status,
        ImageStageStatus.alreadyHasImage,
      );
      expect(outcome.report.withImage, 1);
      expect(outcome.report.withoutImage, 0);
      expect(outcome.cards.single.questionImages, hasLength(1));
    },
  );

  test('одинаковый URL не прикрепляется к разным карточкам', () async {
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{
        'q0': image('q0', sourceUrl: 'https://images.test/one.jpg'),
        'q1': image('q1', sourceUrl: 'https://images.test/one.jpg'),
      },
    );
    final ImageStageOutcome outcome =
        await ImageStage(
          classifier: _FakeClassifier((_) => const <ImageStrategyDecision>[]),
          finder: finder,
          verifier: _FakeVerifier(),
          store: _FakeStore(),
        ).run(
          <GeneratedCard>[
            card(0, strategy: ImageStrategy.concrete, query: 'q0'),
            card(1, strategy: ImageStrategy.concrete, query: 'q1'),
          ],
          runId: 'run-duplicate-url',
          account: account,
        );

    expect(outcome.report.withImage, 1);
    expect(outcome.report.reasons[ImageStageReason.duplicate], 1);
    expect(outcome.cards.where((GeneratedCard c) => c.hasImages), hasLength(1));
  });

  test('одинаковые байты под разными URL — тоже дубль', () async {
    final Uint8List bytes = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      42,
      43,
    ]);
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{
        'q0': image('q0', bytes: bytes, sourceUrl: 'https://images.test/a.jpg'),
        'q1': image('q1', bytes: bytes, sourceUrl: 'https://images.test/b.jpg'),
      },
    );
    final ImageStageOutcome outcome =
        await ImageStage(
          classifier: _FakeClassifier((_) => const <ImageStrategyDecision>[]),
          finder: finder,
          verifier: _FakeVerifier(),
          store: _FakeStore(),
        ).run(
          <GeneratedCard>[
            card(0, strategy: ImageStrategy.concrete, query: 'q0'),
            card(1, strategy: ImageStrategy.concrete, query: 'q1'),
          ],
          runId: 'run-duplicate-hash',
          account: account,
        );

    expect(outcome.report.withImage, 1);
    expect(outcome.report.reasons[ImageStageReason.duplicate], 1);
  });

  test('картинка, уже имеющаяся у карточки, резервирует байты', () async {
    final Uint8List shared = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      7,
      8,
    ]);
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{
        'q1': image(
          'q1',
          bytes: shared,
          sourceUrl: 'https://images.test/new.jpg',
        ),
      },
    );
    final ImageStageOutcome outcome =
        await ImageStage(
          classifier: _FakeClassifier((_) => const <ImageStrategyDecision>[]),
          finder: finder,
          verifier: _FakeVerifier(),
          store: _FakeStore(),
        ).run(
          <GeneratedCard>[
            card(
              0,
              strategy: ImageStrategy.concrete,
              query: 'existing',
              images: <GeneratedCardImage>[image('existing', bytes: shared)],
            ),
            card(1, strategy: ImageStrategy.concrete, query: 'q1'),
          ],
          runId: 'run-existing-hash',
          account: account,
        );

    expect(outcome.cards[0].hasImages, isTrue);
    expect(outcome.cards[1].hasImages, isFalse);
    expect(outcome.report.reasons[ImageStageReason.duplicate], 1);
  });
}

class _FakeClassifier implements ImageStrategyClassifier {
  _FakeClassifier(this.respond, {this.failBatches = const <int>{}});

  final List<ImageStrategyDecision> Function(List<ImageClassifyCard> cards)
  respond;
  final Set<int> failBatches;
  int calls = 0;

  @override
  Future<List<ImageStrategyDecision>> classify(
    List<ImageClassifyCard> cards, {
    required ProviderAccount account,
  }) async {
    final int batch = calls++;
    if (failBatches.contains(batch)) {
      throw StateError('классификатор упал на батче $batch');
    }
    return respond(cards);
  }
}

class _FakeVerifier implements ImageVerifier {
  _FakeVerifier({this.rejectedQueries = const <String>{}});

  final Set<String> rejectedQueries;

  @override
  ImageVerification verify(GeneratedCard card, GeneratedCardImage image) {
    if (rejectedQueries.contains(image.query)) {
      return const ImageVerification.rejected(
        ImageVerificationReason.relevance,
      );
    }
    return const ImageVerification.accepted();
  }
}

class _FakeStore implements ImageStageStore {
  _FakeStore({this.failQuery});

  final String? failQuery;

  @override
  Future<String> save({
    required String runId,
    required GeneratedCardImage image,
  }) async {
    if (image.query == failQuery) {
      throw StateError('файл не записался');
    }
    return 'image-staging/$runId/${image.query}.png';
  }
}

/// Фейковый поиск: ответы по запросу, задержка, ошибки и конкурентность.
class _TrackingFinder implements CardImageFinder {
  _TrackingFinder({
    Map<String, GeneratedCardImage?>? found,
    this.onFind,
    this.delay = Duration.zero,
    this.throwQueries = const <String>{},
  }) : found = found ?? <String, GeneratedCardImage?>{};

  final Map<String, GeneratedCardImage?> found;
  final void Function(String query)? onFind;
  final Duration delay;
  final Set<String> throwQueries;
  final List<String> queries = <String>[];
  int active = 0;
  int maxActive = 0;

  @override
  Future<GeneratedCardImage?> findImage(
    String query, {
    String? fallbackQuery,
    GeneratedCardImageKind kind = GeneratedCardImageKind.photo,
    Set<String>? excludedSourceUrls,
  }) async {
    active++;
    maxActive = active > maxActive ? active : maxActive;
    queries.add(query);
    try {
      onFind?.call(query);
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (throwQueries.contains(query)) {
        throw StateError('источник упал');
      }
      return found[query];
    } finally {
      active--;
    }
  }
}
