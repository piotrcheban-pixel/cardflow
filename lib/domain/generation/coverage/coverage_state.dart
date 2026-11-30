/// Состояние покрытия образовательных элементов карточками (P3).
///
/// `uncovered`-элемент ничего не отбраковывает и не создаёт обязательства:
/// состояние только направляет генерацию (`<coverage>`) и даёт отчёт. Одна
/// карточка может закрыть несколько элементов; элемент может требовать
/// нескольких карточек — совпавшие термы объединяются. Домен не зависит от
/// Flutter.
library;

import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_extractor.dart';
import 'package:cardflow/domain/generation/coverage/coverage_matcher.dart';

/// Отчёт о покрытии: сколько элементов в каком статусе и по видам.
final class CoverageReport {
  /// Создаёт отчёт.
  const CoverageReport({
    required this.total,
    required this.uncovered,
    required this.partial,
    required this.covered,
    required this.totalByKind,
    required this.coveredByKind,
  });

  /// Всего элементов.
  final int total;

  /// Непокрытых элементов.
  final int uncovered;

  /// Частично покрытых.
  final int partial;

  /// Полностью покрытых.
  final int covered;

  /// Сколько элементов каждого вида всего.
  final Map<TargetKind, int> totalByKind;

  /// Сколько элементов каждого вида покрыто.
  final Map<TargetKind, int> coveredByKind;
}

/// Неизменяемое состояние покрытия раздела/нескольких разделов.
final class CoverageState {
  CoverageState._(this.elements, this._matchedTerms);

  /// Пустое состояние (нет материала/элементов).
  factory CoverageState.empty() =>
      CoverageState._(const <CoverageElement>[], const <String, Set<String>>{});

  /// Состояние из готовых элементов (тесты/повторное использование).
  factory CoverageState.fromElements(List<CoverageElement> elements) {
    return CoverageState._(
      List<CoverageElement>.unmodifiable(elements),
      <String, Set<String>>{
        for (final CoverageElement element in elements) element.id: <String>{},
      },
    );
  }

  /// Извлекает элементы из разделов и создаёт состояние.
  factory CoverageState.fromUnits(Iterable<CoverageUnit> units) {
    final List<CoverageElement> elements = <CoverageElement>[];
    for (final CoverageUnit unit in units) {
      elements.addAll(extractCoverageElements(unit));
    }
    return CoverageState.fromElements(elements);
  }

  /// Элементы в порядке извлечения.
  final List<CoverageElement> elements;

  /// Накопленные совпавшие термы элемента (объединение по карточкам).
  final Map<String, Set<String>> _matchedTerms;

  /// true — элементов нет.
  bool get isEmpty => elements.isEmpty;

  /// Непокрытые элементы.
  List<CoverageElement> get uncovered => <CoverageElement>[
    for (final CoverageElement element in elements)
      if (element.status == CoverageStatus.uncovered) element,
  ];

  /// Частично покрытые элементы.
  List<CoverageElement> get partial => <CoverageElement>[
    for (final CoverageElement element in elements)
      if (element.status == CoverageStatus.partial) element,
  ];

  /// Полностью покрытые элементы.
  List<CoverageElement> get covered => <CoverageElement>[
    for (final CoverageElement element in elements)
      if (element.status == CoverageStatus.covered) element,
  ];

  /// Отчёт о покрытии.
  CoverageReport get report {
    final Map<TargetKind, int> totalByKind = <TargetKind, int>{};
    final Map<TargetKind, int> coveredByKind = <TargetKind, int>{};
    var uncoveredCount = 0;
    var partialCount = 0;
    var coveredCount = 0;
    for (final CoverageElement element in elements) {
      totalByKind[element.kind] = (totalByKind[element.kind] ?? 0) + 1;
      switch (element.status) {
        case CoverageStatus.uncovered:
          uncoveredCount++;
        case CoverageStatus.partial:
          partialCount++;
        case CoverageStatus.covered:
          coveredCount++;
          coveredByKind[element.kind] = (coveredByKind[element.kind] ?? 0) + 1;
      }
    }
    return CoverageReport(
      total: elements.length,
      uncovered: uncoveredCount,
      partial: partialCount,
      covered: coveredCount,
      totalByKind: Map<TargetKind, int>.unmodifiable(totalByKind),
      coveredByKind: Map<TargetKind, int>.unmodifiable(coveredByKind),
    );
  }

  /// Учитывает принятую карточку и возвращает новое состояние.
  ///
  /// Ничего не отбрасывает: карточка, не совпавшая ни с одним элементом,
  /// просто не меняет состояние. Статус не понижается.
  CoverageState acceptCard({
    required String cardId,
    required String front,
    required String back,
  }) {
    if (elements.isEmpty || cardId.isEmpty) return this;
    final String cardText = '$front\n$back';
    final Map<String, Set<String>> matched = <String, Set<String>>{};
    for (final CoverageElement element in elements) {
      final Set<String> terms = matchedCoverageTerms(
        anchor: element.anchor,
        cardText: cardText,
      );
      if (terms.isNotEmpty) matched[element.id] = terms;
    }
    if (matched.isEmpty) return this;

    final Map<String, Set<String>> nextTerms = <String, Set<String>>{
      for (final MapEntry<String, Set<String>> entry in _matchedTerms.entries)
        entry.key: <String>{...entry.value},
    };
    final List<CoverageElement> nextElements = <CoverageElement>[];
    for (final CoverageElement element in elements) {
      final Set<String> newTerms = matched[element.id] ?? const <String>{};
      if (newTerms.isEmpty) {
        nextElements.add(element);
        continue;
      }
      final Set<String> union = <String>{
        ...(nextTerms[element.id] ?? const <String>{}),
        ...newTerms,
      };
      final int anchorTermCount = _anchorTermCount(element.anchor);
      final double ratio = anchorTermCount == 0
          ? 0
          : union.length / anchorTermCount;
      CoverageStatus status = coverageStatusForRatio(ratio);
      if (_rank(status) < _rank(element.status)) {
        status = element.status;
      }
      if (status == CoverageStatus.uncovered) {
        nextElements.add(element);
        continue;
      }
      nextTerms[element.id] = union;
      final List<String> cardIds = element.cardIds.contains(cardId)
          ? element.cardIds
          : <String>[...element.cardIds, cardId];
      nextElements.add(element.copyWith(status: status, cardIds: cardIds));
    }
    return CoverageState._(
      List<CoverageElement>.unmodifiable(nextElements),
      nextTerms,
    );
  }

  static int _anchorTermCount(String anchor) {
    // Число уникальных термов якоря: та же нормализация, что в сопоставлении.
    final int count = matchedCoverageTerms(
      anchor: anchor,
      cardText: anchor,
    ).length;
    return count;
  }

  static int _rank(CoverageStatus status) => switch (status) {
    CoverageStatus.uncovered => 0,
    CoverageStatus.partial => 1,
    CoverageStatus.covered => 2,
  };
}
