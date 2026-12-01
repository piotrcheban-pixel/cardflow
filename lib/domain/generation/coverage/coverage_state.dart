/// Состояние покрытия образовательных элементов карточками (P3).
///
/// `uncovered`-элемент ничего не отбраковывает и не создаёт обязательства:
/// состояние только направляет генерацию (`<coverage>`) и даёт отчёт. Одна
/// карточка может закрыть несколько элементов; элемент может требовать
/// нескольких карточек — совпавшие термы объединяются. Домен не зависит от
/// Flutter.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_extractor.dart';
import 'package:cardflow/domain/generation/coverage/coverage_matcher.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/text/normalization.dart';

/// Стабильный хеш front-а для обратной связи `<coverage>`.
///
/// SHA-256 от нормализованного текста (регистр, `ё`, пунктуация, пробелы),
/// первые 8 hex-символов. Нужен, чтобы следующий раунд видел, какая именно
/// карточка отклонена, не раздувая промпт полным текстом.
String cardFrontHash(String front) {
  final String normalized = normalizeForComparison(front);
  return sha256.convert(utf8.encode(normalized)).toString().substring(0, 8);
}

/// Отклонённая карточка: причина и стабильный хеш front-а.
final class CoverageRejection {
  /// Создаёт запись.
  const CoverageRejection({
    required this.unitId,
    required this.frontHash,
    required this.reason,
  });

  /// Юнит, к которому относилась карточка.
  final String unitId;

  /// Стабильный хеш front-а.
  final String frontHash;

  /// Машинная причина отказа.
  final CardReasonCode reason;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CoverageRejection &&
          other.unitId == unitId &&
          other.frontHash == frontHash &&
          other.reason == reason;

  @override
  int get hashCode => Object.hash(unitId, frontHash, reason);

  @override
  String toString() =>
      'CoverageRejection($unitId, $frontHash, ${reason.wireName})';
}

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
  CoverageState._(this.elements, this._matchedTerms, this._rejections)
    : _byUnitId = _indexByUnit(elements);

  /// Пустое состояние (нет материала/элементов).
  factory CoverageState.empty() => CoverageState._(
    const <CoverageElement>[],
    const <String, Set<String>>{},
    const <CoverageRejection>[],
  );

  /// Состояние из готовых элементов (тесты/повторное использование).
  factory CoverageState.fromElements(List<CoverageElement> elements) {
    return CoverageState._(
      List<CoverageElement>.unmodifiable(elements),
      <String, Set<String>>{
        for (final CoverageElement element in elements) element.id: <String>{},
      },
      const <CoverageRejection>[],
    );
  }

  /// Восстановление сохранённого состояния (P7.1, ADR-068).
  ///
  /// Нужно после перезапуска прогона: элементы, статусы и `cardIds` берутся из
  /// БД. [matchedTerms] — накопленные термы элемента (store пересчитывает их по
  /// принятым карточкам, чтобы новая карточка после resume считалась по той же
  /// базе); без карточек — пустые множества, как у [CoverageState.fromElements].
  /// [rejections] — обратная связь `<coverage>` («hash — reason»), пережившая
  /// перезапуск.
  ///
  /// Ключ [matchedTerms], которого нет среди элементов, — [ArgumentError]:
  /// сохранённое состояние противоречиво, «примерно такое» не подставляется.
  factory CoverageState.restored({
    required List<CoverageElement> elements,
    List<CoverageRejection> rejections = const <CoverageRejection>[],
    Map<String, Set<String>> matchedTerms = const <String, Set<String>>{},
  }) {
    final Set<String> ids = <String>{
      for (final CoverageElement element in elements) element.id,
    };
    for (final String id in matchedTerms.keys) {
      if (!ids.contains(id)) {
        throw ArgumentError.value(
          id,
          'matchedTerms',
          'Термы элемента, которого нет в состоянии покрытия',
        );
      }
    }
    return CoverageState._(
      List<CoverageElement>.unmodifiable(elements),
      <String, Set<String>>{
        for (final CoverageElement element in elements)
          element.id: <String>{...?matchedTerms[element.id]},
      },
      List<CoverageRejection>.unmodifiable(rejections),
    );
  }

  /// Legacy P3: элементы из разделов парсера (`CoverageUnit`).
  ///
  /// Новый код (P3.1/P4) строит покрытие из смысловых юнитов через
  /// [CoverageState.fromUnits]; фабрика оставлена для прежних тестов и
  /// P3-проводки.
  factory CoverageState.fromCoverageUnits(Iterable<CoverageUnit> units) {
    final List<CoverageElement> elements = <CoverageElement>[];
    for (final CoverageUnit unit in units) {
      elements.addAll(extractFromCoverageUnits(unit));
    }
    return CoverageState.fromElements(elements);
  }

  /// Строит покрытие по смысловым юнитам P1.
  ///
  /// `unitId` элементов — [Unit.id], якоря — дословные подстроки
  /// [Unit.text]; [elementsFor] даёт элементы юнита по его id.
  factory CoverageState.fromUnits(List<Unit> units) =>
      CoverageState.fromElements(extractFromUnits(units));

  /// Элементы в порядке извлечения.
  final List<CoverageElement> elements;

  /// Индекс элементов по `unitId` (строится один раз вместе с состоянием).
  final Map<String, List<CoverageElement>> _byUnitId;

  /// Накопленные совпавшие термы элемента (объединение по карточкам).
  final Map<String, Set<String>> _matchedTerms;

  /// Элементы юнита [unitId] в порядке текста.
  List<CoverageElement> elementsFor(String unitId) =>
      _byUnitId[unitId] ?? const <CoverageElement>[];

  /// Отклонённые карточки в порядке поступления (P4).
  final List<CoverageRejection> _rejections;

  /// Отклонённые карточки.
  List<CoverageRejection> get rejections =>
      List<CoverageRejection>.unmodifiable(_rejections);

  /// Отклонённые карточки юнита.
  List<CoverageRejection> rejectionsFor(String unitId) => <CoverageRejection>[
    for (final CoverageRejection rejection in _rejections)
      if (rejection.unitId == unitId) rejection,
  ];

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
      _rejections,
    );
  }

  /// Записывает отказ карточки, не меняя статусы элементов (P4).
  ///
  /// Отказ не означает исчерпание материала: элементы остаются доступными,
  /// меняется только обратная связь для следующего запроса.
  CoverageState rejectCard({
    required String unitId,
    required String front,
    required CardReasonCode reason,
  }) {
    if (unitId.isEmpty) return this;
    final List<CoverageRejection> next = <CoverageRejection>[
      ..._rejections,
      CoverageRejection(
        unitId: unitId,
        frontHash: cardFrontHash(front),
        reason: reason,
      ),
    ];
    return CoverageState._(elements, _matchedTerms, next);
  }

  static Map<String, List<CoverageElement>> _indexByUnit(
    List<CoverageElement> elements,
  ) {
    final Map<String, List<CoverageElement>> index =
        <String, List<CoverageElement>>{};
    for (final CoverageElement element in elements) {
      (index[element.unitId] ??= <CoverageElement>[]).add(element);
    }
    return Map<String, List<CoverageElement>>.unmodifiable(
      <String, List<CoverageElement>>{
        for (final MapEntry<String, List<CoverageElement>> entry
            in index.entries)
          entry.key: List<CoverageElement>.unmodifiable(entry.value),
      },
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
