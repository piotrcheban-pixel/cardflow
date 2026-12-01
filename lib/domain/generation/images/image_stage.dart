/// Стадия изображений P8: после приёмки карточек, до импорта.
///
/// Цепочка: классификация `image_required` → объект и тип визуализации →
/// поиск → проверка → генерация при провале (если провайдер умеет) → иначе
/// карточка без картинки с причиной в отчёте. Стадия батчевая и best effort:
/// сбой одной карточки/классификатора не отменяет импорт.
///
/// Арифметика п.6 задания проверяется `image_stage_test`: 10 карточек
/// `image_required=true`, поиск даёт 6, 2 не проходят проверку → 4 проверенных,
/// генерация закрывает 5 из оставшихся 6 → 9/10 = 0.90; без генерации —
/// 4/10 = 0.40 (ожидаемый провал, а не успех).
library;

import 'dart:math' as math;

import 'package:cardflow/domain/generation/card_image_finder.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';
import 'package:cardflow/domain/generation/provider_account.dart';

/// Оркестратор стадии изображений.
class ImageStage {
  /// Создаёт стадию.
  ImageStage({
    required this.classifier,
    required this.finder,
    required this.verifier,
    required this.store,
    this.generator,
    this.policy = const ImageStagePolicy(),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  /// Классификатор `image_required` (production — LLM-вызов).
  final ImageRequirementClassifier classifier;

  /// Поиск иллюстрации (существующая цепочка провайдеров).
  final CardImageFinder finder;

  /// Проверка соответствия картинки карточке.
  final ImageVerifier verifier;

  /// Локальное хранилище картинок (путь, не URL).
  final ImageStageStore store;

  /// Генерация как fallback; `null` — провайдер не поддерживает.
  final ImageGenerator? generator;

  /// Политика батчей/конкурентности/бюджета.
  final ImageStagePolicy policy;

  /// Часы (инжектируются в тестах для бюджета).
  final DateTime Function() now;

  /// Выполняет стадию для [cards] прогона [runId].
  Future<ImageStageOutcome> run(
    List<GeneratedCard> cards, {
    required String runId,
    required ProviderAccount account,
  }) async {
    final List<GeneratedCard> updated = List<GeneratedCard>.of(cards);
    final Map<int, ImageStageEntry> entries = <int, ImageStageEntry>{};

    // 1. Карточки, у которых картинка уже есть, не трогаем: стадия не должна
    // дублировать/перезаписывать ручные изображения.
    final List<int> toClassify = <int>[];
    for (var index = 0; index < cards.length; index++) {
      if (cards[index].hasImages) {
        entries[index] = ImageStageEntry(
          index: index,
          status: ImageStageStatus.alreadyHasImage,
          hadImageBefore: true,
        );
      } else {
        toClassify.add(index);
      }
    }

    // 2. Классификация батчами. Сбой батча не валит остальные.
    final Map<int, ImageRequirement> decisions = <int, ImageRequirement>{};
    final int batchSize = math.max(1, policy.classifyBatchSize);
    for (var start = 0; start < toClassify.length; start += batchSize) {
      final int end = math.min(start + batchSize, toClassify.length);
      final List<int> indexes = toClassify.sublist(start, end);
      final List<ImageClassifyCard> batch = <ImageClassifyCard>[
        for (final int index in indexes)
          ImageClassifyCard(
            key: '$index',
            front: cards[index].front,
            back: cards[index].back,
            tags: cards[index].tags,
            cardType: cards[index].cardType.wireName,
          ),
      ];
      try {
        final List<ImageRequirement> result = await classifier.classify(
          batch,
          account: account,
        );
        if (result.length != batch.length) {
          throw StateError(
            'Классификатор вернул ${result.length} решений '
            'на ${batch.length} карточек',
          );
        }
        for (var offset = 0; offset < indexes.length; offset++) {
          decisions[indexes[offset]] = result[offset];
        }
      } on Object {
        for (final int index in indexes) {
          entries[index] = ImageStageEntry(
            index: index,
            status: ImageStageStatus.failed,
            classified: false,
            reason: ImageStageReason.classifierUnavailable,
            hadImageBefore: false,
          );
        }
      }
    }

    // 3. Решения «картинка не нужна» фиксируются сразу; «нужна» — в очередь
    // поиска с проверкой, что запрос вообще есть.
    final List<_ImageJob> jobs = <_ImageJob>[];
    for (final int index in decisions.keys) {
      final ImageRequirement decision = decisions[index]!;
      if (!decision.imageRequired) {
        entries[index] = ImageStageEntry(
          index: index,
          status: ImageStageStatus.notRequired,
          required: false,
          hadImageBefore: cards[index].hasImages,
        );
        continue;
      }
      final String? query = decision.query?.trim();
      if (query == null || query.isEmpty) {
        entries[index] = ImageStageEntry(
          index: index,
          status: ImageStageStatus.failed,
          required: true,
          reason: ImageStageReason.noQuery,
          hadImageBefore: false,
        );
        continue;
      }
      jobs.add(_ImageJob(index: index, requirement: decision, query: query));
    }
    jobs.sort((_ImageJob a, _ImageJob b) => a.index.compareTo(b.index));

    // 4. Поиск/генерация: параллельно, с суммарным бюджетом времени поиска.
    final bool generatorAvailable = generator?.isAvailableFor(account) ?? false;
    final int workers = math.max(
      1,
      math.min(math.max(1, policy.searchConcurrency), jobs.length),
    );
    var nextJob = 0;
    Duration spent = Duration.zero;
    final bool searchEnabled =
        policy.searchBudget > Duration.zero && jobs.isNotEmpty;

    Future<void> worker() async {
      while (true) {
        if (nextJob >= jobs.length) return;
        final _ImageJob job = jobs[nextJob++];
        final GeneratedCard card = updated[job.index];
        final DateTime startedAt = now();
        if (!searchEnabled || spent >= policy.searchBudget) {
          entries[job.index] = _failed(job, ImageStageReason.budgetExhausted);
          continue;
        }

        GeneratedCardImage? found;
        ImageStageReason reason = ImageStageReason.notFound;
        try {
          found = await finder.findImage(
            job.query,
            fallbackQuery: job.requirement.fallbackQuery,
            kind: job.requirement.kind,
          );
        } on Object {
          reason = ImageStageReason.searchFailed;
        } finally {
          spent += now().difference(startedAt);
        }

        if (found != null) {
          final ImageVerification verification = verifier.verify(card, found);
          if (verification.accepted) {
            final ImageStageEntry ready = await _storeAndAttach(
              runId: runId,
              job: job,
              source: ImageStageImageSource.search,
              image: found,
              updated: updated,
            );
            if (ready.status == ImageStageStatus.ready) {
              entries[job.index] = ready;
              continue;
            }
            // Файл не записался: генерация не поможет (та же файловая
            // система), карточка остаётся без картинки с точной причиной.
            entries[job.index] = _failed(job, ImageStageReason.storeFailed);
            continue;
          } else {
            reason = ImageStageReason.rejected;
          }
        }

        // Fallback-генерация: только если провайдер её поддерживает.
        if (!generatorAvailable) {
          entries[job.index] = _failed(
            job,
            reason == ImageStageReason.searchFailed
                ? reason
                : ImageStageReason.generationUnavailable,
          );
          continue;
        }

        GeneratedCardImage? generated;
        try {
          generated = await generator!.generate(
            ImageGenerationRequest(
              front: card.front,
              back: card.back,
              query: job.query,
              kind: job.requirement.kind,
              fallbackQuery: job.requirement.fallbackQuery,
            ),
            account: account,
          );
        } on Object {
          generated = null;
        }
        if (generated == null) {
          entries[job.index] = _failed(job, ImageStageReason.generationFailed);
          continue;
        }
        final ImageVerification generationCheck = verifier.verify(
          card,
          generated,
        );
        if (!generationCheck.accepted) {
          entries[job.index] = _failed(
            job,
            ImageStageReason.generationRejected,
          );
          continue;
        }
        final ImageStageEntry ready = await _storeAndAttach(
          runId: runId,
          job: job,
          source: ImageStageImageSource.generation,
          image: generated,
          updated: updated,
        );
        entries[job.index] = ready.status == ImageStageStatus.ready
            ? ready
            : _failed(job, ImageStageReason.storeFailed);
      }
    }

    await Future.wait(<Future<void>>[
      for (var workerIndex = 0; workerIndex < workers; workerIndex++) worker(),
    ]);

    // 5. Отчёт в порядке исходного списка; незаполненные записи — сбой
    // классификатора (защита от потери карточки из отчёта).
    final List<ImageStageEntry> ordered = <ImageStageEntry>[
      for (var index = 0; index < cards.length; index++)
        entries[index] ??
            ImageStageEntry(
              index: index,
              status: ImageStageStatus.failed,
              classified: false,
              reason: ImageStageReason.classifierUnavailable,
              hadImageBefore: cards[index].hasImages,
            ),
    ];
    return ImageStageOutcome(
      cards: updated,
      report: ImageStageReport(entries: ordered),
    );
  }

  /// Записывает картинку в локальное хранилище и прикрепляет к карточке.
  Future<ImageStageEntry> _storeAndAttach({
    required String runId,
    required _ImageJob job,
    required ImageStageImageSource source,
    required GeneratedCardImage image,
    required List<GeneratedCard> updated,
  }) async {
    final String path;
    try {
      path = await store.save(runId: runId, image: image);
    } on Object {
      return _failed(job, ImageStageReason.storeFailed);
    }
    final GeneratedCardImage stored = image.copyWith(localPath: path);
    updated[job.index] = updated[job.index].copyWith(
      questionImages: List<GeneratedCardImage>.unmodifiable(
        <GeneratedCardImage>[...updated[job.index].questionImages, stored],
      ),
    );
    return ImageStageEntry(
      index: job.index,
      status: ImageStageStatus.ready,
      required: true,
      source: source,
      query: job.query,
      imagePath: path,
      hadImageBefore: false,
    );
  }

  ImageStageEntry _failed(_ImageJob job, ImageStageReason reason) =>
      ImageStageEntry(
        index: job.index,
        status: ImageStageStatus.failed,
        required: true,
        reason: reason,
        query: job.query,
        hadImageBefore: false,
      );
}

/// Одна карточка в очереди поиска.
class _ImageJob {
  const _ImageJob({
    required this.index,
    required this.requirement,
    required this.query,
  });

  final int index;
  final ImageRequirement requirement;
  final String query;
}
