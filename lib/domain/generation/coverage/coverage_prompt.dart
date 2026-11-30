/// Компактные блоки `<coverage>` и `<already_created>` для `<task>` (P3).
///
/// `<coverage>` перечисляет непокрытые и частично покрытые элементы с якорями,
/// а покрытые — счётчиками по видам («покрыто: definition ×2»). Блок не
/// раздувается: не более [kCoveragePromptMaxElements] элементов, якорь —
/// [kCoveragePromptAnchorLimit] символов. Общий бюджет `<coverage>` +
/// `<already_created>` — [kCoveragePromptTokenLimit] токен-эквивалентов;
/// при переполнении приоритет у непокрытых элементов. Домен не зависит от
/// Flutter.
library;

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/token_estimator.dart';

/// Общий лимит `<coverage>` + `<already_created>` в токен-эквивалентах.
const int kCoveragePromptTokenLimit = 1200;

/// Сколько непокрытых/частичных элементов максимум попадает в блок.
const int kCoveragePromptMaxElements = 30;

/// Предел длины якоря в блоке `<coverage>`.
const int kCoveragePromptAnchorLimit = 60;

/// Сколько front-ов принятых карточек максимум попадает в `<already_created>`.
const int kAlreadyCreatedMaxFronts = 80;

/// Предел длины front-а в `<already_created>`.
const int kAlreadyCreatedFrontLimit = 80;

/// Сколько отказов максимум попадает в блок `<coverage>`.
const int kCoveragePromptMaxRejections = 8;

/// Готовые блоки для пользовательского сообщения.
final class PromptContextBlocks {
  /// Создаёт блоки; пустая строка — блок не добавляется.
  const PromptContextBlocks({
    required this.coverage,
    required this.alreadyCreated,
  });

  /// Содержимое `<coverage>` без тегов.
  final String coverage;

  /// Содержимое `<already_created>` без тегов (строки `- front`).
  final String alreadyCreated;

  /// true — оба блока пусты.
  bool get isEmpty => coverage.isEmpty && alreadyCreated.isEmpty;
}

/// Собирает `<coverage>` и `<already_created>` в одном бюджете.
///
/// [createdFronts] — front-ы принятых карточек в нужном приоритете (разделы
/// текущей партии первыми). Покрытые элементы и уже созданные карточки
/// отбрасываются первыми, если бюджет исчерпан.
PromptContextBlocks buildPromptContextBlocks({
  required CoverageState coverage,
  List<String> createdFronts = const <String>[],
  String? unitId,
}) {
  const TokenEstimator estimator = TokenEstimator();
  final List<CoverageElement> elements = <CoverageElement>[
    for (final CoverageElement element in coverage.elements)
      if (unitId == null || element.unitId == unitId) element,
  ];
  final List<CoverageRejection> rejections = _rejectionsInBlock(
    unitId == null ? coverage.rejections : coverage.rejectionsFor(unitId),
  );
  final List<String> uncoveredItems = <String>[];
  final List<String> partialItems = <String>[];
  final List<String> rejectionItems = <String>[
    for (final CoverageRejection rejection in rejections)
      '${rejection.frontHash} — ${rejection.reason.wireName}',
  ];
  final Map<TargetKind, int> coveredCounts = <TargetKind, int>{};
  for (final CoverageElement element in elements) {
    if (element.status == CoverageStatus.covered) {
      coveredCounts[element.kind] = (coveredCounts[element.kind] ?? 0) + 1;
    }
  }

  String renderCoverage() => _renderCoverageBlock(
    uncoveredItems,
    partialItems,
    rejectionItems,
    coveredCounts,
  );

  var elementsInBlock = 0;
  var budgetExhausted = false;
  for (final CoverageStatus status in <CoverageStatus>[
    CoverageStatus.uncovered,
    CoverageStatus.partial,
  ]) {
    if (budgetExhausted) break;
    final List<String> target = status == CoverageStatus.uncovered
        ? uncoveredItems
        : partialItems;
    for (final CoverageElement element in elements) {
      if (element.status != status) continue;
      if (elementsInBlock >= kCoveragePromptMaxElements) break;
      final String item =
          '${element.kind.wireName} (якорь: ${_shortenAnchor(element.anchor)})';
      target.add(item);
      if (estimator.estimate(renderCoverage()) > kCoveragePromptTokenLimit) {
        target.removeLast();
        budgetExhausted = true;
        break;
      }
      elementsInBlock++;
    }
  }

  // Отказы важнее сводки «покрыто»: причина и frontHash должны дойти до
  // следующего запроса, поэтому при нехватке бюджета первой уходит сводка.
  var coverageText = renderCoverage();
  while (rejectionItems.isNotEmpty &&
      estimator.estimate(coverageText) > kCoveragePromptTokenLimit) {
    rejectionItems.removeLast();
    coverageText = renderCoverage();
  }
  if (coveredCounts.isNotEmpty &&
      estimator.estimate(coverageText) > kCoveragePromptTokenLimit) {
    coveredCounts.clear();
    coverageText = renderCoverage();
  }

  final List<String> alreadyLines = <String>[];
  final Set<String> seenFronts = <String>{};
  for (final String front in createdFronts) {
    if (alreadyLines.length >= kAlreadyCreatedMaxFronts) break;
    final String shortened = _shortenFront(front);
    if (shortened.isEmpty) continue;
    final String line = '- $shortened';
    if (!seenFronts.add(line)) continue;
    alreadyLines.add(line);
    final String alreadyText = alreadyLines.join('\n');
    final int total =
        estimator.estimate(coverageText) + estimator.estimate(alreadyText);
    if (total > kCoveragePromptTokenLimit) {
      alreadyLines.removeLast();
      seenFronts.remove(line);
      break;
    }
  }

  return PromptContextBlocks(
    coverage: coverageText,
    alreadyCreated: alreadyLines.join('\n'),
  );
}

String _renderCoverageBlock(
  List<String> uncovered,
  List<String> partial,
  List<String> rejections,
  Map<TargetKind, int> coveredCounts,
) {
  final List<String> groups = <String>[];
  if (uncovered.isNotEmpty) {
    groups.add('не покрыто: ${uncovered.join(', ')}');
  }
  if (partial.isNotEmpty) {
    groups.add('частично: ${partial.join(', ')}');
  }
  if (rejections.isNotEmpty) {
    groups.add('отклонено: ${rejections.join(', ')}');
  }
  if (coveredCounts.isNotEmpty) {
    final List<String> counts = <String>[
      for (final TargetKind kind in TargetKind.values)
        if ((coveredCounts[kind] ?? 0) > 0)
          '${kind.wireName} ×${coveredCounts[kind]}',
    ];
    groups.add('покрыто: ${counts.join(', ')}');
  }
  return groups.join('; ');
}

List<CoverageRejection> _rejectionsInBlock(List<CoverageRejection> rejections) {
  final List<CoverageRejection> result = <CoverageRejection>[];
  final Set<String> seen = <String>{};
  for (final CoverageRejection rejection in rejections) {
    final String key = '${rejection.frontHash}|${rejection.reason.wireName}';
    if (!seen.add(key)) continue;
    result.add(rejection);
    if (result.length >= kCoveragePromptMaxRejections) break;
  }
  return result;
}

String _shortenAnchor(String anchor) {
  final String collapsed = anchor.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= kCoveragePromptAnchorLimit) return collapsed;
  var cut = collapsed.substring(0, kCoveragePromptAnchorLimit - 1);
  final int lastSpace = cut.lastIndexOf(' ');
  if (lastSpace >= 20) cut = cut.substring(0, lastSpace);
  return '${cut.trimRight()}…';
}

String _shortenFront(String front) {
  final String collapsed = front.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.length <= kAlreadyCreatedFrontLimit) return collapsed;
  return '${collapsed.substring(0, kAlreadyCreatedFrontLimit - 1).trimRight()}…';
}
