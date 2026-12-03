/// Стадия изображений P8.1: после приёмки карточек, до импорта.
///
/// Цепочка: стратегия `concrete | abstract | none` → объект и тип визуализации
/// → поиск → проверка. `none` — нормальный результат: карточка без картинки.
/// `concrete` ищет реальное фото/схему, `abstract` — любое релевантное
/// изображение (диаграмма/метафора/иллюстрация); тип не ограничивается.
/// Синтетических заглушек нет: не нашли — карточка без картинки.
///
/// Стратегия может уже быть у карточки (`GeneratedCard.imageStrategy`), иначе
/// её определяет классификатор батчами. Сбой одной карточки/батча не отменяет
/// остальные и не блокирует импорт.
library;

import 'dart:math' as math;

import 'package:crypto/crypto.dart';

import 'package:cardflow/domain/generation/card_image_finder.dart';
import 'package:cardflow/domain/generation/generated_card.dart';
import 'package:cardflow/domain/generation/generated_card_image.dart';
import 'package:cardflow/domain/generation/images/image_stage_models.dart';
import 'package:cardflow/domain/generation/images/image_stage_ports.dart';
import 'package:cardflow/domain/generation/images/image_strategy.dart';
import 'package:cardflow/domain/generation/provider_account.dart';

/// Оркестратор стадии изображений.
class ImageStage {
  /// Создаёт стадию.
  ImageStage({
    required this.classifier,
    required this.finder,
    required this.verifier,
    required this.store,
    this.policy = const ImageStagePolicy(),
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  /// Классификатор стратегии (production — LLM-вызов `image-stage-v1`).
  final ImageStrategyClassifier classifier;

  /// Поиск иллюстрации (существующая цепочка провайдеров).
  final CardImageFinder finder;

  /// Проверка соответствия картинки карточке.
  final ImageVerifier verifier;

  /// Локальное хранилище картинок (путь, не URL).
  final ImageStageStore store;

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

    // Одна и та же картинка не должна прикрепляться к разным карточкам.
    // Резервируем URL и хэш байтов уже имеющихся изображений, затем добавляем
    // найденные. Хэш нужен потому, что провайдеры отдают один файл по разным
    // URL (зеркала/ресайзы), а URL — потому что байты могут отличаться
    // заголовками при одном источнике.
    final Set<String> usedSourceUrls = <String>{};
    final Set<String> usedImageHashes = <String>{};
    for (final GeneratedCard card in cards) {
      for (final GeneratedCardImage image in <GeneratedCardImage>[
        ...card.questionImages,
        ...card.answerImages,
      ]) {
        final String? url = image.sourceUrl?.trim();
        if (url != null && url.isNotEmpty) usedSourceUrls.add(url);
        if (image.bytes.isNotEmpty) usedImageHashes.add(_digest(image.bytes));
      }
    }

    // 1. Карточки с готовой картинкой не трогаем; стратегии, уже заданные
    // карточкой, не переспрашиваем у классификатора.
    final List<int> toClassify = <int>[];
    final Map<int, ImageStrategyDecision> decisions =
        <int, ImageStrategyDecision>{};
    for (var index = 0; index < cards.length; index++) {
      final GeneratedCard card = cards[index];
      if (card.hasImages) {
        entries[index] = ImageStageEntry(
          index: index,
          status: ImageStageStatus.alreadyHasImage,
          hadImageBefore: true,
          strategy: card.imageStrategy,
        );
        continue;
      }
      final ImageStrategy? preset = card.imageStrategy;
      if (preset != null) {
        decisions[index] = ImageStrategyDecision(
          strategy: preset,
          query: card.imageQuery,
          fallbackQuery: card.imageFallbackQuery,
          kind: card.imageKind,
        );
      } else {
        toClassify.add(index);
      }
    }

    // 2. Классификация батчами: батчи идут параллельно (ограниченно), сбой
    // одного не валит остальные.
    final int batchSize = math.max(1, policy.classifyBatchSize);
    final List<List<int>> batches = <List<int>>[
      for (var start = 0; start < toClassify.length; start += batchSize)
        toClassify.sublist(
          start,
          math.min(start + batchSize, toClassify.length),
        ),
    ];
    var nextBatch = 0;

    Future<void> classifyWorker() async {
      while (true) {
        final int batchIndex = nextBatch++;
        if (batchIndex >= batches.length) return;
        final List<int> indexes = batches[batchIndex];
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
          final List<ImageStrategyDecision> result = await classifier.classify(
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
    }

    final int classifyWorkers = math.max(
      1,
      math.min(math.max(1, policy.classifyConcurrency), batches.length),
    );
    await Future.wait(<Future<void>>[
      for (var workerIndex = 0; workerIndex < classifyWorkers; workerIndex++)
        classifyWorker(),
    ]);

    // 3. `none` фиксируется сразу; `concrete`/`abstract` — в очередь поиска,
    // только если классификатор дал запрос.
    final List<_ImageJob> jobs = <_ImageJob>[];
    for (final int index in decisions.keys) {
      final ImageStrategyDecision decision = decisions[index]!;
      // Стратегия — часть карточки (уходит в черновик v2), даже если картинки
      // не будет.
      updated[index] = updated[index].copyWith(
        imageStrategy: decision.strategy,
      );
      if (decision.strategy == ImageStrategy.none) {
        entries[index] = ImageStageEntry(
          index: index,
          status: ImageStageStatus.noImageNeeded,
          strategy: ImageStrategy.none,
          reason: ImageStageReason.strategyNone,
          hadImageBefore: false,
        );
        continue;
      }
      final String? query = decision.query?.trim();
      if (query == null || query.isEmpty) {
        entries[index] = ImageStageEntry(
          index: index,
          status: ImageStageStatus.failed,
          strategy: decision.strategy,
          reason: ImageStageReason.noQuery,
          hadImageBefore: false,
        );
        continue;
      }
      jobs.add(_ImageJob(index: index, decision: decision, query: query));
    }
    jobs.sort((_ImageJob a, _ImageJob b) => a.index.compareTo(b.index));

    // 4. Поиск: параллельно, с суммарным бюджетом времени.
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
        if (!searchEnabled || spent >= policy.searchBudget) {
          entries[job.index] = _failed(job, ImageStageReason.budgetExhausted);
          continue;
        }
        final DateTime startedAt = now();
        GeneratedCardImage? found;
        ImageStageReason reason = ImageStageReason.notFound;
        var duplicate = false;
        try {
          // Два прохода: если провайдер вернул уже занятый URL/байты, просим
          // следующий результат с расширенным списком исключений. Нет
          // следующего — карточка остаётся без картинки (лучше, чем дубль).
          for (var attempt = 0; attempt < _maxUniqueAttempts; attempt++) {
            found = await finder.findImage(
              job.query,
              fallbackQuery: job.decision.fallbackQuery,
              kind: job.decision.kind,
              excludedSourceUrls: <String>{...usedSourceUrls},
            );
            if (found == null) break;
            final String? url = found.sourceUrl?.trim();
            final String? hash = found.bytes.isEmpty
                ? null
                : _digest(found.bytes);
            final bool urlUsed =
                url != null && url.isNotEmpty && usedSourceUrls.contains(url);
            final bool hashUsed =
                hash != null && usedImageHashes.contains(hash);
            if (!urlUsed && !hashUsed) {
              duplicate = false;
              break;
            }
            duplicate = true;
            if (url != null && url.isNotEmpty) usedSourceUrls.add(url);
          }
        } on Object {
          reason = ImageStageReason.searchFailed;
          found = null;
        } finally {
          spent += now().difference(startedAt);
        }
        if (found == null) {
          entries[job.index] = _failed(
            job,
            reason == ImageStageReason.searchFailed
                ? reason
                : duplicate
                ? ImageStageReason.duplicate
                : reason,
          );
          continue;
        }
        if (!verifier.verify(card, found).accepted) {
          entries[job.index] = _failed(job, ImageStageReason.rejected);
          continue;
        }
        if (!_claim(found, usedSourceUrls, usedImageHashes)) {
          entries[job.index] = _failed(job, ImageStageReason.duplicate);
          continue;
        }
        final String path;
        try {
          path = await store.save(runId: runId, image: found);
        } on Object {
          _release(found, usedSourceUrls, usedImageHashes);
          entries[job.index] = _failed(job, ImageStageReason.storeFailed);
          continue;
        }
        final GeneratedCardImage stored = found.copyWith(localPath: path);
        updated[job.index] = updated[job.index].copyWith(
          imageStrategy: job.decision.strategy,
          questionImages: List<GeneratedCardImage>.unmodifiable(
            <GeneratedCardImage>[...updated[job.index].questionImages, stored],
          ),
        );
        entries[job.index] = ImageStageEntry(
          index: job.index,
          status: ImageStageStatus.ready,
          strategy: job.decision.strategy,
          query: job.query,
          imagePath: path,
          hadImageBefore: false,
        );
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

  /// Максимум поисковых попыток на карточку: дубль → ещё один кандидат.
  static const int _maxUniqueAttempts = 2;

  /// Хэш байтов: один файл под разными URL — тоже дубль.
  static String _digest(List<int> bytes) => sha256.convert(bytes).toString();

  /// Резервирует URL/хэш; `false` — изображение уже занято в прогоне.
  static bool _claim(
    GeneratedCardImage image,
    Set<String> usedUrls,
    Set<String> usedHashes,
  ) {
    final String? url = image.sourceUrl?.trim();
    final String? hash = image.bytes.isEmpty ? null : _digest(image.bytes);
    if (url != null && url.isNotEmpty && usedUrls.contains(url)) return false;
    if (hash != null && usedHashes.contains(hash)) return false;
    if (url != null && url.isNotEmpty) usedUrls.add(url);
    if (hash != null) usedHashes.add(hash);
    return true;
  }

  /// Снимает резерв, если файл не удалось сохранить.
  static void _release(
    GeneratedCardImage image,
    Set<String> usedUrls,
    Set<String> usedHashes,
  ) {
    final String? url = image.sourceUrl?.trim();
    if (url != null && url.isNotEmpty) usedUrls.remove(url);
    if (image.bytes.isNotEmpty) usedHashes.remove(_digest(image.bytes));
  }

  ImageStageEntry _failed(_ImageJob job, ImageStageReason reason) =>
      ImageStageEntry(
        index: job.index,
        status: ImageStageStatus.failed,
        strategy: job.decision.strategy,
        reason: reason,
        query: job.query,
        hadImageBefore: false,
      );
}

/// Одна карточка в очереди поиска.
class _ImageJob {
  const _ImageJob({
    required this.index,
    required this.decision,
    required this.query,
  });

  final int index;
  final ImageStrategyDecision decision;
  final String query;
}
