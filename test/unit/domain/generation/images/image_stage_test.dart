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
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';

/// P8, шаг 1: цепочка стадии изображений и арифметика п.6 задания.
///
/// 10 карточек `image_required=true`; поиск даёт 6; 2 не проходят проверку →
/// проверенных 4; генерация закрывает 5 из оставшихся 6 → 9/10 = 0.90.
/// Без генерации → 4/10 = 0.40, и это ожидаемый результат, а не успех.
void main() {
  const ProviderAccount account = ProviderAccount(
    id: 'test',
    label: 'Test',
    protocol: ProviderProtocol.openai,
    baseUrl: 'https://example.test',
    modelId: 'test-model',
  );

  GeneratedCard card(int index) => GeneratedCard(
    front: 'Вопрос $index',
    back: 'Ответ $index',
    cardType: CardType.basic,
    tags: <String>['тема'],
    unitId: 'unit-$index',
  );

  List<GeneratedCard> cards(int count) => <GeneratedCard>[
    for (var index = 0; index < count; index++) card(index),
  ];

  GeneratedCardImage image(String query) => GeneratedCardImage(
    bytes: Uint8List.fromList(<int>[0x89, 0x50, 0x4E, 0x47, 1, 2, 3]),
    mediaType: AttachmentMediaType.png,
    query: query,
    kind: GeneratedCardImageKind.diagram,
    provider: 'fake',
  );

  ImageRequirement required(String query) => ImageRequirement(
    imageRequired: true,
    reason: 'технический объект',
    query: query,
    fallbackQuery: '$query fallback',
    kind: GeneratedCardImageKind.diagram,
  );

  test('п.6: поиск 6, проверено 4, генерация 5 из 6 → 9/10 = 0.90', () async {
    final _FakeClassifier classifier = _FakeClassifier(
      (List<ImageClassifyCard> batch) => <ImageRequirement>[
        for (final ImageClassifyCard item in batch) required('q${item.key}'),
      ],
    );
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{
        for (var index = 0; index < 6; index++) 'q$index': image('q$index'),
      },
    );
    final _FakeVerifier verifier = _FakeVerifier(
      rejectedQueries: <String>{'q4', 'q5'},
    );
    final _FakeStore store = _FakeStore();
    final _FakeGenerator generator = _FakeGenerator(
      onGenerate: (ImageGenerationRequest request) =>
          request.query == 'q9' ? null : image(request.query),
    );

    final ImageStageOutcome outcome = await ImageStage(
      classifier: classifier,
      finder: finder,
      verifier: verifier,
      store: store,
      generator: generator,
    ).run(cards(10), runId: 'run-1', account: account);

    expect(outcome.report.required, 10);
    expect(outcome.report.verified, 4, reason: '6 найденных − 2 отклонённых');
    expect(outcome.report.generated, 5, reason: 'генерация закрыла 5 из 6');
    expect(outcome.report.withImage, 9);
    expect(outcome.report.withoutImage, 1);
    expect(outcome.report.coverage, closeTo(0.90, 1e-9));
    expect(outcome.report.reasons[ImageStageReason.generationFailed], 1);
    expect(outcome.cards.where((GeneratedCard c) => c.hasImages).length, 9);
  });

  test('п.6: генерация недоступна → 4/10 = 0.40, ожидаемый провал', () async {
    final _TrackingFinder finder = _TrackingFinder(
      found: <String, GeneratedCardImage?>{
        for (var index = 0; index < 6; index++) 'q$index': image('q$index'),
      },
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageRequirement>[
          for (final ImageClassifyCard item in batch) required('q${item.key}'),
        ],
      ),
      finder: finder,
      verifier: _FakeVerifier(rejectedQueries: <String>{'q4', 'q5'}),
      store: _FakeStore(),
    ).run(cards(10), runId: 'run-2', account: account);

    expect(outcome.report.coverage, closeTo(0.40, 1e-9));
    expect(outcome.report.withImage, 4);
    expect(outcome.report.withoutImage, 6);
    expect(
      outcome.report.reasons[ImageStageReason.generationUnavailable],
      6,
      reason: 'генератор не подключён — причина в отчёте, не «успех»',
    );
  });

  test('10 карточек image_required=false остаются без картинки', () async {
    final _TrackingFinder finder = _TrackingFinder();
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageRequirement>[
          for (final ImageClassifyCard _ in batch)
            const ImageRequirement.notRequired(reason: 'абстрактное понятие'),
        ],
      ),
      finder: finder,
      verifier: _FakeVerifier(),
      store: _FakeStore(),
    ).run(cards(10), runId: 'run-3', account: account);

    expect(outcome.report.classified, 10);
    expect(outcome.report.notRequired, 10);
    expect(outcome.report.required, 0);
    expect(outcome.report.withImage, 0);
    expect(outcome.report.notRequiredWithImage, 0);
    expect(outcome.report.reverseCoverage, 0);
    expect(finder.queries, isEmpty, reason: 'для ненужных карточек поиска нет');
    expect(outcome.cards.where((GeneratedCard c) => c.hasImages), isEmpty);
  });

  test('сбой генератора/проверки не отменяет остальные карточки', () async {
    final ImageStageOutcome outcome = await ImageStage(
      classifier: _FakeClassifier(
        (List<ImageClassifyCard> batch) => <ImageRequirement>[
          for (final ImageClassifyCard item in batch) required('q${item.key}'),
        ],
      ),
      finder: _TrackingFinder(
        found: <String, GeneratedCardImage?>{'q0': image('q0')},
      ),
      verifier: _FakeVerifier(
        rejectedQueries: <String>{'q1'},
        rejectedGeneratedQueries: <String>{'q1'},
      ),
      store: _FakeStore(failQuery: 'q0'),
      generator: _FakeGenerator(
        onGenerate: (ImageGenerationRequest request) =>
            request.query == 'q1' ? image('q1') : null,
      ),
    ).run(cards(3), runId: 'run-4', account: account);

    expect(outcome.report.entries.length, 3);
    expect(
      outcome.report.reasons[ImageStageReason.storeFailed],
      1,
      reason: 'q0 найдена, но файл не записался',
    );
    expect(
      outcome.report.reasons[ImageStageReason.generationRejected],
      1,
      reason: 'q1: найденное отклонено, сгенерированное тоже',
    );
    expect(
      outcome.report.reasons[ImageStageReason.generationFailed],
      1,
      reason: 'q2: генератор не дал картинку',
    );
  });

  test('сбой батча классификатора: остальные батчи обрабатываются', () async {
    final _FakeClassifier classifier = _FakeClassifier(
      (List<ImageClassifyCard> batch) => <ImageRequirement>[
        for (final ImageClassifyCard item in batch) required('q${item.key}'),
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
    ).run(cards(25), runId: 'run-5', account: account);

    expect(classifier.calls, 2);
    expect(outcome.report.classified, 20);
    expect(outcome.report.classifierFailures, 5);
    expect(outcome.report.required, 20);
    expect(outcome.report.withImage, 20);
    expect(outcome.report.coverage, 1);
  });

  test('бюджет поиска: после исчерпания новые карточки не ищутся', () async {
    DateTime clock = DateTime.utc(2026, 12, 1);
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
        (List<ImageClassifyCard> batch) => <ImageRequirement>[
          for (final ImageClassifyCard item in batch) required('q${item.key}'),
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

  test('уже имеющаяся картинка не классифицируется и сохраняется', () async {
    final GeneratedCard withImage = card(0)
        .copyWith(questionImages: <GeneratedCardImage>[image('existing')]);
    final _FakeClassifier classifier = _FakeClassifier(
      (List<ImageClassifyCard> batch) => <ImageRequirement>[
        for (final ImageClassifyCard item in batch) required('q${item.key}'),
      ],
    );
    final ImageStageOutcome outcome = await ImageStage(
      classifier: classifier,
      finder: _TrackingFinder(),
      verifier: _FakeVerifier(),
      store: _FakeStore(),
    ).run(<GeneratedCard>[withImage], runId: 'run-7', account: account);

    expect(classifier.calls, 0);
    expect(
      outcome.report.entries.single.status,
      ImageStageStatus.alreadyHasImage,
    );
    expect(outcome.cards.single.questionImages, hasLength(1));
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
        (List<ImageClassifyCard> batch) => <ImageRequirement>[
          for (final ImageClassifyCard item in batch) required('q${item.key}'),
        ],
      ),
      finder: finder,
      verifier: _FakeVerifier(),
      store: _FakeStore(),
      policy: const ImageStagePolicy(searchConcurrency: 3),
    ).run(cards(9), runId: 'run-8', account: account);

    expect(outcome.report.withImage, 9);
    expect(finder.maxActive, lessThanOrEqualTo(3));
    expect(finder.queries, hasLength(9));
  });
}

class _FakeClassifier implements ImageRequirementClassifier {
  _FakeClassifier(this.respond, {this.failBatches = const <int>{}});

  final List<ImageRequirement> Function(List<ImageClassifyCard> cards) respond;
  final Set<int> failBatches;
  int calls = 0;

  @override
  Future<List<ImageRequirement>> classify(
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
  _FakeVerifier({
    this.rejectedQueries = const <String>{},
    this.rejectedGeneratedQueries = const <String>{},
  });

  final Set<String> rejectedQueries;
  final Set<String> rejectedGeneratedQueries;

  @override
  ImageVerification verify(GeneratedCard card, GeneratedCardImage image) {
    final Set<String> rejected = image.provider == 'generator'
        ? rejectedGeneratedQueries
        : rejectedQueries;
    if (rejected.contains(image.query)) {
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
      throw const FileSystemExceptionStub();
    }
    return 'image-staging/$runId/${image.query}.png';
  }
}

class FileSystemExceptionStub implements Exception {
  const FileSystemExceptionStub();
}

class _FakeGenerator implements ImageGenerator {
  _FakeGenerator({this.onGenerate});

  final GeneratedCardImage? Function(ImageGenerationRequest request)?
  onGenerate;
  final List<ImageGenerationRequest> requests = <ImageGenerationRequest>[];

  @override
  bool isAvailableFor(ProviderAccount account) => true;

  @override
  Future<GeneratedCardImage?> generate(
    ImageGenerationRequest request, {
    required ProviderAccount account,
  }) async {
    requests.add(request);
    return onGenerate?.call(request)?.copyWith(provider: 'generator');
  }
}

/// Фейковый поиск: ответы по запросу, задержка, учёт конкурентности.
class _TrackingFinder implements CardImageFinder {
  _TrackingFinder({
    Map<String, GeneratedCardImage?>? found,
    this.onFind,
    this.delay = Duration.zero,
  }) : found = found ?? <String, GeneratedCardImage?>{};

  final Map<String, GeneratedCardImage?> found;
  final void Function(String query)? onFind;
  final Duration delay;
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
      return found[query];
    } finally {
      active--;
    }
  }
}
