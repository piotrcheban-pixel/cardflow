import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/generation/card_image_finder.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/generation/generated_card.dart';
import 'package:tezo/domain/generation/generated_card_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/images/image_stage.dart';
import 'package:tezo/domain/generation/images/image_stage_models.dart';
import 'package:tezo/domain/generation/images/image_stage_ports.dart';
import 'package:tezo/domain/generation/images/image_strategy.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/domain/generation/provider_protocol.dart';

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

  // Итерация «Длинные вопросы, изображения и LaTeX»: бюджет считался суммой
  // длительностей поисков, поэтому при конкурентности 3 (production) он
  // тратился втрое быстрее стенных часов, и на большом заказе карточки
  // оставались без картинки с причиной `budgetExhausted`. Бюджет — дедлайн
  // стадии: поиски, начатые до него, дорабатывают.
  //
  // Детерминированно: инжектированные часы двигаются на 50 мс **один раз за
  // волну** из трёх параллельных поисков (три поиска = 50 мс стенных часов,
  // а не 150 мс «суммы»). Вторая волна начинается на 50 мс — до дедлайна 90 мс.
  test('бюджет — дедлайн стадии, а не сумма длительностей поисков', () async {
    DateTime clock = DateTime.utc(2026, 12, 2);
    var completed = 0;
    final _TrackingFinder finder = _TrackingFinder(
      onFind: (String query) {
        completed++;
        if (completed % 3 == 0) {
          clock = clock.add(const Duration(milliseconds: 50));
        }
      },
      found: <String, GeneratedCardImage?>{
        for (var index = 0; index < 6; index++) 'q$index': image('q$index'),
      },
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageStrategyDecision>[
          for (final ImageClassifyCard classify in batch)
            decision(ImageStrategy.concrete, 'q${classify.key}'),
        ],
      ),
      finder: finder,
      verifier: _FakeVerifier(),
      store: _FakeStore(),
      policy: const ImageStagePolicy(
        searchConcurrency: 3,
        searchBudget: Duration(milliseconds: 90),
      ),
      now: () => clock,
    ).run(cards(6), runId: 'run-7', account: account);

    expect(finder.queries, hasLength(6));
    expect(outcome.report.withImage, 6);
    expect(
      outcome.report.reasons[ImageStageReason.budgetExhausted] ?? 0,
      0,
      reason: 'ни одна карточка не должна терять картинку из-за двойного счёта',
    );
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

  // P2: «глобальный сет» должен узнавать зеркало того же файла. Регистр схемы
  // и хоста, порт по умолчанию, трекинг-параметры и хвостовой `/` не делают
  // картинку другой — иначе одна и та же иллюстрация попадает в две карточки.
  test(
    'зеркало с другим регистром и трекинг-параметром — тот же URL',
    () async {
      final _TrackingFinder finder = _TrackingFinder(
        found: <String, GeneratedCardImage?>{
          'q0': image('q0', sourceUrl: 'https://images.test/one.jpg'),
          'q1': image(
            'q1',
            sourceUrl:
                'HTTPS://IMAGES.TEST:443/one.jpg?utm_source=share&fbclid=abc',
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
              card(0, strategy: ImageStrategy.concrete, query: 'q0'),
              card(1, strategy: ImageStrategy.concrete, query: 'q1'),
            ],
            runId: 'run-normalized-url',
            account: account,
          );

      expect(outcome.report.withImage, 1);
      expect(outcome.report.reasons[ImageStageReason.duplicate], 1);
    },
  );

  // P2: отклонённый кандидат не должен занимать свой адрес навсегда —
  // иначе одна неудачная попытка блокирует картинку для остальных карточек.
  test(
    'адрес отклонённого дубля остаётся доступным для новой картинки',
    () async {
      final Uint8List shared = Uint8List.fromList(<int>[
        0x89,
        0x50,
        0x4E,
        0x47,
        11,
        12,
      ]);
      final _TrackingFinder finder = _TrackingFinder(
        found: <String, GeneratedCardImage?>{
          'q0': image(
            'q0',
            bytes: shared,
            sourceUrl: 'https://images.test/y.png',
          ),
          // Тот же файл, другой адрес: отклоняется по SHA-256.
          'q1': image(
            'q1',
            bytes: shared,
            sourceUrl: 'https://images.test/z.png',
          ),
          // Новая картинка по адресу отклонённого кандидата: он не занят.
          'q2': image('q2', sourceUrl: 'https://images.test/z.png'),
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
              card(2, strategy: ImageStrategy.concrete, query: 'q2'),
            ],
            runId: 'run-no-poison',
            account: account,
          );

      expect(outcome.cards[0].hasImages, isTrue);
      expect(outcome.cards[1].hasImages, isFalse);
      expect(
        outcome.cards[2].hasImages,
        isTrue,
        reason: 'адрес z.png не занят отклонённым кандидатом',
      );
      expect(outcome.report.reasons[ImageStageReason.duplicate], 1);
    },
  );

  // P2: параллельные воркеры не делят одну картинку. Резерв атомарен, поэтому
  // даже когда все три запроса получают один и тот же файл, его берёт ровно
  // одна карточка.
  test('параллельные воркеры не прикрепляют одну картинку дважды', () async {
    final GeneratedCardImage same = image(
      'same',
      sourceUrl: 'https://images.test/same.png',
    );
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{'q0': same, 'q1': same, 'q2': same},
      delay: const Duration(milliseconds: 5),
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
            card(2, strategy: ImageStrategy.concrete, query: 'q2'),
          ],
          runId: 'run-parallel',
          account: account,
        );

    expect(outcome.report.withImage, 1);
    expect(outcome.report.reasons[ImageStageReason.duplicate], 2);
    expect(
      finder.maxActive,
      greaterThan(1),
      reason: 'воркеры действительно параллельны',
    );
  });

  // P2: резерв снимается, когда файл не удалось сохранить, иначе картинка
  // «сгорает» и следующая карточка остаётся без иллюстрации.
  test('сбой сохранения освобождает резерв изображения', () async {
    final Uint8List shared = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      21,
      22,
    ]);
    final GeneratedCardImage first = image(
      'q0',
      bytes: shared,
      sourceUrl: 'https://images.test/release.png',
    );
    final GeneratedCardImage second = image(
      'q1',
      bytes: shared,
      sourceUrl: 'https://images.test/release.png',
    );
    final ImageStageOutcome outcome =
        await ImageStage(
          classifier: _FakeClassifier((_) => const <ImageStrategyDecision>[]),
          finder: _TrackingFinder(
            found: <String, GeneratedCardImage?>{'q0': first, 'q1': second},
          ),
          verifier: _FakeVerifier(),
          store: _FakeStore(failQuery: 'q0'),
          policy: const ImageStagePolicy(searchConcurrency: 1),
        ).run(
          <GeneratedCard>[
            card(0, strategy: ImageStrategy.concrete, query: 'q0'),
            card(1, strategy: ImageStrategy.concrete, query: 'q1'),
          ],
          runId: 'run-release',
          account: account,
        );

    expect(outcome.cards[0].hasImages, isFalse);
    expect(outcome.report.reasons[ImageStageReason.storeFailed], 1);
    expect(
      outcome.cards[1].hasImages,
      isTrue,
      reason: 'резерв снят после сбоя сохранения',
    );
  });
  // P2 (ADR-089, QA): отклонённый по хэшу кандидат не должен занимать адрес
  // навсегда — повторный запрос обязан получить **следующий** кандидат, а не
  // тот же самый из кэша поисковика.
  test('повтор после дубля по хэшу берёт следующего кандидата', () async {
    final Uint8List used = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      31,
      32,
    ]);
    final Uint8List fresh = Uint8List.fromList(<int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      41,
      42,
    ]);
    final GeneratedCardImage first = image(
      'q1',
      bytes: used,
      sourceUrl: 'https://images.test/dup-a.png',
    );
    final GeneratedCardImage second = image(
      'q1',
      bytes: fresh,
      sourceUrl: 'https://images.test/ok-b.png',
    );
    final _SequenceFinder finder = _SequenceFinder(
      candidates: <String, List<GeneratedCardImage>>{
        'q1': <GeneratedCardImage>[first, second],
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
            // Карточка 0 уже держит эти байты — кандидат `dup-a` занят по SHA.
            card(
              0,
              strategy: ImageStrategy.concrete,
              query: 'existing',
              images: <GeneratedCardImage>[image('existing', bytes: used)],
            ),
            card(1, strategy: ImageStrategy.concrete, query: 'q1'),
          ],
          runId: 'run-retry-next',
          account: account,
        );

    expect(outcome.cards[1].hasImages, isTrue, reason: 'взят второй кандидат');
    expect(
      outcome.cards[1].questionImages.single.sourceUrl,
      'https://images.test/ok-b.png',
    );
    expect(outcome.report.reasons[ImageStageReason.duplicate], isNull);
    expect(finder.calls, 2, reason: 'дубль → повторный запрос');
    expect(
      finder.exclusions.last,
      contains('https://images.test/dup-a.png'),
      reason: 'адрес отклонённого кандидата попал в исключения',
    );
  });
}

/// Поисковик, который уважает `excludedSourceUrls` и отдаёт кандидатов по
/// порядку: именно так ведёт себя production-цепочка после кэша.
final class _SequenceFinder implements CardImageFinder {
  _SequenceFinder({required this.candidates});

  final Map<String, List<GeneratedCardImage>> candidates;
  final List<Set<String>> exclusions = <Set<String>>[];
  int calls = 0;

  @override
  Future<GeneratedCardImage?> findImage(
    String query, {
    String? fallbackQuery,
    GeneratedCardImageKind kind = GeneratedCardImageKind.photo,
    Set<String>? excludedSourceUrls,
  }) async {
    calls++;
    final Set<String> excluded = <String>{...?excludedSourceUrls};
    exclusions.add(excluded);
    for (final GeneratedCardImage candidate
        in candidates[query] ?? const <GeneratedCardImage>[]) {
      final String? url = candidate.sourceUrl;
      if (url != null && excluded.contains(url)) continue;
      return candidate;
    }
    return null;
  }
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
