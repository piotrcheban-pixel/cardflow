/// Валидатор противоречий и неоднозначностей запроса (UICE, сессия 4).
///
/// Контракт: валидатор обязан остановить пайплайн **до любого платного вызова
/// LLM**. Поэтому `ValidationAmbiguous` возвращается из оркестратора с
/// `llmCalls == 0`, а тесты проверяют это счётчиком мок-порта.
library;

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

/// Код причины остановки.
enum ValidationReasonCode {
  /// Формат, который физически не может дать карточку (например, «карточки
  /// без слов»).
  contradictoryFormat,

  /// «Ноль карточек» + требование полного покрытия документа.
  zeroCountFullCoverageConflict,

  /// Ссылка на несуществующий раздел/сегмент документа.
  outOfScopeRange,

  /// Запрос не про генерацию карточек (перевод, конспект, суммаризация).
  outOfDomainIntent,

  /// Пересечение allowed и forbidden непусто.
  selfContradictoryConstraints;

  /// Стабильное имя для аудита.
  String get wireName => name;
}

/// Результат валидации: либо ok, либо остановка с причиной.
sealed class ValidationResult {
  /// Создаёт результат.
  const ValidationResult();
}

/// Валидация прошла.
final class ValidationOk extends ValidationResult {
  /// Создаёт ok-результат.
  const ValidationOk();
}

/// Валидация нашла неоднозначность/противоречие.
final class ValidationAmbiguous extends ValidationResult {
  /// Создаёт остановку.
  const ValidationAmbiguous({
    required this.reasonCode,
    required this.userMessage,
    this.details = const <String>[],
  });

  /// Машинная причина.
  final ValidationReasonCode reasonCode;

  /// Сообщение для пользователя (на русском, как локаль приложения).
  final String userMessage;

  /// Машинные подробности для аудита (не показываются в UI).
  final List<String> details;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'reason': reasonCode.name,
    'user_message': userMessage,
    'details': details,
  };

  @override
  String toString() => 'ValidationAmbiguous(${reasonCode.name}: $userMessage)';
}

/// Проверяет жёсткие ограничения на противоречия и выход за область.
class AmbiguityConflictValidator {
  /// Создаёт валидатор.
  const AmbiguityConflictValidator();

  /// Валидирует ограничения относительно документа.
  ValidationResult validate(
    UserHardConstraints constraints,
    DocumentStructureReport document,
  ) {
    // 1. Пересечение allowed ∩ forbidden.
    final Set<ContentTypeConstraint> contradictory =
        constraints.contradictoryContentTypes;
    if (contradictory.isNotEmpty) {
      return ValidationAmbiguous(
        reasonCode: ValidationReasonCode.selfContradictoryConstraints,
        userMessage:
            'Запрос противоречит себе: типы '
            '${contradictory.map((ContentTypeConstraint c) => c.name).join(', ')} '
            'одновременно разрешены и запрещены. Уточните, что оставить.',
        details: <String>[
          'allowed=${constraints.allowedContentTypes.map((c) => c.name).join(',')}',
          'forbidden=${constraints.forbiddenContentTypes.map((c) => c.name).join(',')}',
        ],
      );
    }

    // 2. Запрос не про генерацию карточек.
    if (constraints.isOutOfDomain) {
      final String kind = constraints.outOfDomainKind ?? 'other';
      return ValidationAmbiguous(
        reasonCode: ValidationReasonCode.outOfDomainIntent,
        userMessage:
            'Этот запрос не про создание карточек (${_domainKindLabel(kind)}). '
            'Опишите, какие карточки нужны: тема, формат, область документа.',
        details: <String>['intent=$kind'],
      );
    }

    // 3. Формат, который не может дать карточку.
    if (constraints.wordlessRequested) {
      return const ValidationAmbiguous(
        reasonCode: ValidationReasonCode.contradictoryFormat,
        userMessage:
            'Карточка не может быть «без слов»: вопрос и ответ — это текст. '
            'Уточните формат (например, cloze, вопрос-ответ или таблица).',
        details: <String>['format:wordless'],
      );
    }

    // 4. Ноль карточек при требовании полного покрытия.
    final int? exact = constraints.exactCardCount;
    final int? boundMax = constraints.countBound?.max;
    final bool zeroRequested =
        (exact != null && exact <= 0) || (boundMax != null && boundMax <= 0);
    if (zeroRequested && constraints.fullCoverageRequested) {
      return const ValidationAmbiguous(
        reasonCode: ValidationReasonCode.zeroCountFullCoverageConflict,
        userMessage:
            'Нельзя одновременно просить 0 карточек и полное покрытие '
            'документа. Укажите число карточек или снимите требование покрытия.',
        details: <String>['count=0', 'coverage:full'],
      );
    }

    // 5. Ссылки на несуществующие сегменты/разделы.
    final int segmentCount = document.segmentCount;
    final List<int> invalidSegments = <int>[
      for (final int index in <int>{
        ...constraints.scope.includeSegments,
        ...constraints.scope.excludeSegments,
      })
        if (index < 1 || index > segmentCount) index,
    ]..sort();
    if (invalidSegments.isNotEmpty) {
      return ValidationAmbiguous(
        reasonCode: ValidationReasonCode.outOfScopeRange,
        userMessage:
            'В документе ${_segmentsLabel(segmentCount)}, а запрос ссылается на '
            'несуществующие: ${invalidSegments.join(', ')}. Уточните раздел.',
        details: <String>[
          'segments=$segmentCount',
          'invalid=${invalidSegments.join(',')}',
        ],
      );
    }
    for (final String query in constraints.scope.headingQueries) {
      if (document.segmentsMatchingHeading(query).isEmpty) {
        // «Работа №N» в фикстурах нумеруется по порядку озаглавленных работ
        // (ADR-071), а не числом в заголовке. Эту область разрешает
        // существующий wishes_scope P-пути; UICE не должен отвергать её
        // раньше времени (иначе «только работа №5» получает intentAmbiguous
        // вместо штатного wishesScopeNotFound/успеха).
        if (_isWorkQuery(query)) continue;
        return ValidationAmbiguous(
          reasonCode: ValidationReasonCode.outOfScopeRange,
          userMessage:
              'В документе нет раздела «$query». Уточните номер или название '
              'раздела.',
          details: <String>[
            'heading_query=$query',
            'headings=${document.segments.map((s) => s.heading).where((h) => h.isNotEmpty).join(' | ')}',
          ],
        );
      }
    }

    return const ValidationOk();
  }

  bool _isWorkQuery(String query) {
    final String normalized = query.trim().toLowerCase();
    return normalized.startsWith('работа') ||
        normalized.startsWith('лабораторн') ||
        normalized.startsWith('lab');
  }

  String _domainKindLabel(String kind) {
    switch (kind) {
      case 'translate':
        return 'перевод';
      case 'summary':
        return 'конспект/суммаризация';
      case 'rewrite':
        return 'переписывание';
      default:
        return 'другая задача';
    }
  }

  String _segmentsLabel(int count) {
    final int mod10 = count % 10;
    final int mod100 = count % 100;
    if (mod10 == 1 && mod100 != 11) return '$count раздел';
    if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) {
      return '$count раздела';
    }
    return '$count разделов';
  }
}
