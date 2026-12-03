import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/cards/card.dart';
import 'package:cardflow/domain/generation/card_image_finder.dart';
import 'package:cardflow/domain/generation/card_image_kind.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/images/image_stage.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';
import 'package:cardflow/domain/generation/images/image_strategy.dart';
import 'package:cardflow/domain/generation/provider_account.dart';
import 'package:cardflow/domain/generation/provider_protocol.dart';

/// Задача «Ускорение генерации», п. 3: классификация стратегий в P8 —
/// батчи, как и поиск, идут параллельно. Последовательные запросы к модели
/// растягивали стадию на «батч × задержка rot» при 50 карточках.
void main() {
  const ProviderAccount account = ProviderAccount(
    id: 'test',
    label: 'Test',
    protocol: ProviderProtocol.openai,
    baseUrl: 'https://example.test',
    modelId: 'test-model',
  );

  test('батчи классификатора выполняются параллельно', () async {
    final _TrackingClassifier classifier = _TrackingClassifier(
      delay: const Duration(milliseconds: 20),
    );
    final ImageStage stage = ImageStage(
      classifier: classifier,
      finder: _NoImagesFinder(),
      verifier: const _AcceptAllVerifier(),
      store: _PathStore(),
      policy: const ImageStagePolicy(
        classifyBatchSize: 1,
        searchConcurrency: 1,
      ),
    );

    final ImageStageOutcome outcome = await stage.run(
      <GeneratedCard>[
        for (var index = 0; index < 4; index++)
          GeneratedCard(
            front: 'Вопрос $index',
            back: 'Ответ $index',
            cardType: CardType.basic,
          ),
      ],
      runId: 'run-classify',
      account: account,
    );

    expect(classifier.calls, 4, reason: 'каждая карточка классифицирована');
    expect(
      classifier.maxActive,
      greaterThan(1),
      reason:
          'батчи классификатора должны идти параллельно; '
          'фактическая максимальная конкурентность: ${classifier.maxActive}',
    );
    expect(outcome.report.entries, hasLength(4));
    expect(outcome.report.withImage, 0);
  });
}

class _TrackingClassifier implements ImageStrategyClassifier {
  _TrackingClassifier({required this.delay});

  final Duration delay;
  int calls = 0;
  int active = 0;
  int maxActive = 0;

  @override
  Future<List<ImageStrategyDecision>> classify(
    List<ImageClassifyCard> cards, {
    required ProviderAccount account,
  }) async {
    calls++;
    active++;
    if (active > maxActive) maxActive = active;
    try {
      await Future<void>.delayed(delay);
      return <ImageStrategyDecision>[
        for (final ImageClassifyCard card in cards)
          ImageStrategyDecision(
            strategy: ImageStrategy.concrete,
            reason: 'тест',
            query: 'запрос ${card.key}',
            fallbackQuery: null,
            kind: GeneratedCardImageKind.photo,
          ),
      ];
    } finally {
      active--;
    }
  }
}

class _NoImagesFinder implements CardImageFinder {
  @override
  Future<GeneratedCardImage?> findImage(
    String query, {
    String? fallbackQuery,
    GeneratedCardImageKind kind = GeneratedCardImageKind.photo,
    Set<String>? excludedSourceUrls,
  }) async => null;
}

class _AcceptAllVerifier implements ImageVerifier {
  const _AcceptAllVerifier();

  @override
  ImageVerification verify(GeneratedCard card, GeneratedCardImage image) =>
      const ImageVerification.accepted();
}

class _PathStore implements ImageStageStore {
  @override
  Future<String> save({
    required String runId,
    required GeneratedCardImage image,
  }) async => 'image-staging/$runId/${image.query}.png';
}
