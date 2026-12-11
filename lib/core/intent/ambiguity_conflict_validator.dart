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

  /// Число карточек ≤ 0 при непустом документе (собирать нечего/бессмысленно).
  negativeOrZeroCount,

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
  ///
  /// [suggestedFixes] — 1–3 короткие подсказки «что исправить», которые UI
  /// показывает рядом с [userMessage] (баннер «Что я понял», Ц5). Список
  /// обязан быть непустым.
  const ValidationAmbiguous({
    required this.reasonCode,
    required this.userMessage,
    required this.suggestedFixes,
  });

  /// Машинная причина.
  final ValidationReasonCode reasonCode;

  /// Сообщение для пользователя (на русском, как локаль приложения).
  final String userMessage;

  /// Человекочитаемые подсказки: как исправить запрос (непустой список).
  final List<String> suggestedFixes;

  /// JSON для аудита.
  Map<String, Object?> toJson() => <String, Object?>{
    'reason': reasonCode.name,
    'user_message': userMessage,
    'suggested_fixes': suggestedFixes,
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
        suggestedFixes: <String>[
          'Уберите тип из одного из списков: он не может быть одновременно '
              'разрешён и запрещён.',
          'Оставьте в запрете только те типы, которых не должно быть '
              'в карточках.',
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
        suggestedFixes: <String>[
          'Опишите, какие карточки нужны: тема, формат и раздел документа.',
          'Перевод, конспект и переписывание — не генерация карточек.',
        ],
      );
    }

    // 3. Формат, который не может дать карточку.
    if (constraints.wordlessRequested) {
      return const ValidationAmbiguous(
        reasonCode: ValidationReasonCode.contradictoryFormat,
        userMessage:
            'Карточка не может быть «без слов»: вопрос и ответ — это текст. '
            'Уточните формат (например, cloze, вопрос-ответ или таблица).',
        suggestedFixes: <String>[
          'Выберите формат карточки: вопрос-ответ, cloze, таблица или '
              'дословные пары.',
          'Уберите требование «без слов»: вопрос и ответ карточки — это текст.',
        ],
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
        suggestedFixes: <String>[
          'Выберите: ровно N карточек (не меньше одной) ИЛИ полное покрытие '
              'документа.',
          'Снимите «полное покрытие», если карточек не нужно.',
        ],
      );
    }

    // 5. Отрицательное/нулевое число карточек при непустом документе.
    //
    // Приоритет у конфликта «0 + полное покрытие» выше: там причина точнее.
    if (exact != null && exact <= 0 && document.rawText.trim().isNotEmpty) {
      return ValidationAmbiguous(
        reasonCode: ValidationReasonCode.negativeOrZeroCount,
        userMessage:
            'Число карточек должно быть положительным: $exact карточек — это '
            'ни одной карточки, хотя документ непустой. Укажите число от 1.',
        suggestedFixes: <String>[
          'Укажите положительное число карточек (например, 10).',
          'Или задайте диапазон: например, от 5 до 20 карточек.',
        ],
      );
    }

    // 6. Ссылки на несуществующие сегменты/разделы.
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
        suggestedFixes: <String>[
          'Укажите раздел в диапазоне от 1 до $segmentCount.',
          'Проверьте номера: в документе ${_segmentsLabel(segmentCount)}.',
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
          suggestedFixes: <String>[
            'Уточните номер или название раздела.',
            'Назовите существующий раздел из документа.',
          ],
        );
      }
    }

    // 7. «Ровно N карточек» против «покрой все M концептов» (S9).
    //
    // Код тот же, что у «0 карточек + полное покрытие»: оба случая —
    // взаимоисключающие требования к объёму, а enum фиксирован контрактом
    // (шесть кодов). Правило стоит после существующих: их причины точнее, и
    // сработать оно может только на взаимно положительных числах.
    final int? statedConcepts = constraints.statedConceptCount;
    if (exact != null && statedConcepts != null && exact < statedConcepts) {
      return ValidationAmbiguous(
        reasonCode: ValidationReasonCode.zeroCountFullCoverageConflict,
        userMessage:
            'Нельзя одновременно просить ровно $exact карточек и покрыть все '
            '$statedConcepts концептов: карточек меньше, чем концептов, '
            'поэтому полного покрытия не будет. Снимите одно из требований.',
        suggestedFixes: <String>[
          'Снять ограничение «ровно $exact карточек» и покрыть все '
              '$statedConcepts концептов.',
          'Оставить ровно $exact карточек и разрешить неполное покрытие.',
        ],
      );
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
