/// S5-P0-T · RED: контракт UICE должен совпасть с брифом Сессии 4.
///
/// Фиксирует расхождения, которые закрывает фаза GREEN (S5-P0-I):
/// 1. `ValidationAmbiguous` несёт `suggestedFixes` (`List<String>`) вместо
///    `details` — подсказки нужны баннеру «Что я понял» (Ц5);
/// 2. в `enum ValidationReasonCode` появляется шестой код
///    `negativeOrZeroCount` (`exactCardCount <= 0` при непустом документе).
///
/// Порог pairing 0.8 проверяется отдельно —
/// `test/document/s5_pairing_threshold_test.dart`.
///
/// Поля `suggestedFixes` ещё нет, поэтому оно читается через `dynamic`, а его
/// отсутствие превращается в ассерт с внятным `reason` (а не в немой
/// `NoSuchMethodError`): красная фаза обязана показывать ожидаемое поведение
/// (ретроспектива итерации 0, AGENTS.md).
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/document/document_structure_analyzer.dart';
import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/core/intent/user_hard_constraints.dart';

const String _threeChapters = '''
# Глава 1
Первый раздел: общие сведения о предмете и его истории.

# Глава 2
Второй раздел: основные формулы и расчёты, например F = m * a.

# Глава 3
Третий раздел: определения и классификации, фотосинтез — это процесс.
''';

/// Маркер «поля нет»: отличает отсутствие `suggestedFixes` от `null`.
final class _MissingField {
  const _MissingField();
}

const Object _missingField = _MissingField();

const DocumentStructureAnalyzer _analyzer = DocumentStructureAnalyzer();
const AmbiguityConflictValidator _validator = AmbiguityConflictValidator();

UserHardConstraints _wordless() =>
    const UserHardConstraints(rawDirectives: <String>['format:wordless']);

UserHardConstraints _outOfDomain() =>
    const UserHardConstraints(rawDirectives: <String>['intent:translate']);

UserHardConstraints _outOfScope() =>
    const UserHardConstraints(scope: DocumentScope(includeSegments: <int>{99}));

ValidationResult _validate(UserHardConstraints constraints) =>
    _validator.validate(constraints, _analyzer.analyze(_threeChapters));

ValidationAmbiguous? _asAmbiguous(ValidationResult result) =>
    result is ValidationAmbiguous ? result : null;

/// `suggestedFixes` через `dynamic`: поля пока нет, но файл компилируется.
Object? _suggestedFixes(ValidationResult result) {
  try {
    final dynamic ambiguous = result;
    return ambiguous.suggestedFixes;
  } on NoSuchMethodError {
    return _missingField;
  }
}

/// Легаси-поле `details` (`null` — поля нет, см. бриф: «не добавляй обратно»).
Object? _legacyDetails(ValidationResult result) {
  try {
    final dynamic ambiguous = result;
    return ambiguous.details;
  } on NoSuchMethodError {
    return null;
  }
}

/// Подсказки как список; пусто — поля нет либо это не `List<String>`.
List<String> _fixesOf(ValidationResult result) {
  final Object? fixes = _suggestedFixes(result);
  return fixes is List<String> ? fixes : const <String>[];
}

void main() {
  group('ValidationReasonCode · шестой код брифа', () {
    test('enum содержит все 6 кодов, включая negativeOrZeroCount', () {
      expect(
        ValidationReasonCode.values.map(
          (ValidationReasonCode code) => code.name,
        ),
        containsAll(<String>[
          'contradictoryFormat',
          'zeroCountFullCoverageConflict',
          'outOfScopeRange',
          'outOfDomainIntent',
          'selfContradictoryConstraints',
          'negativeOrZeroCount',
        ]),
        reason:
            'бриф Сессии 4 требует 6 кодов; sixth = negativeOrZeroCount '
            '(exactCardCount <= 0 при непустом документе)',
      );
      expect(
        ValidationReasonCode.values.length,
        6,
        reason: 'в enum 5 кодов, а контракт брифа — 6',
      );
    });
  });

  group('ValidationAmbiguous · suggestedFixes', () {
    test('поле присутствует и это непустой List<String>', () {
      final ValidationResult validation = _validate(_wordless());
      expect(
        validation,
        isA<ValidationAmbiguous>(),
        reason: 'сценарий «карточки без слов» обязан остановить пайплайн',
      );

      final Object? fixes = _suggestedFixes(validation);
      expect(
        fixes,
        isA<List<String>>(),
        reason:
            'ValidationAmbiguous.suggestedFixes отсутствует (сейчас details) — '
            'контракт брифа Сессии 4 требует List<String> подсказок',
      );
      expect(
        _fixesOf(validation),
        isNotEmpty,
        reason: 'suggestedFixes у contradictoryFormat должны быть непусты',
      );
    });

    test('подсказки непусты для 3 reasonCode и различаются по смыслу', () {
      final Map<ValidationReasonCode, ValidationResult> cases =
          <ValidationReasonCode, ValidationResult>{
            ValidationReasonCode.contradictoryFormat: _validate(_wordless()),
            ValidationReasonCode.outOfDomainIntent: _validate(_outOfDomain()),
            ValidationReasonCode.outOfScopeRange: _validate(_outOfScope()),
          };

      final List<String> signatures = <String>[];
      for (final MapEntry<ValidationReasonCode, ValidationResult> entry
          in cases.entries) {
        final ValidationReasonCode expected = entry.key;
        final ValidationResult validation = entry.value;
        final ValidationAmbiguous? ambiguous = _asAmbiguous(validation);
        expect(
          ambiguous?.reasonCode,
          expected,
          reason: 'ожидалась остановка ${expected.name}',
        );

        final Object? fixes = _suggestedFixes(validation);
        expect(
          fixes,
          isA<List<String>>(),
          reason:
              'suggestedFixes отсутствует у ${expected.name} '
              '(ValidationAmbiguous всё ещё несёт details)',
        );

        final List<String> list = _fixesOf(validation);
        expect(
          list,
          isNotEmpty,
          reason: 'пустые suggestedFixes у ${expected.name}',
        );
        for (final String fix in list) {
          expect(
            fix.trim(),
            isNotEmpty,
            reason: 'пустая подсказка в suggestedFixes у ${expected.name}',
          );
        }
        signatures.add(list.join('|'));
      }

      expect(
        signatures.toSet().length,
        cases.length,
        reason:
            'подсказки трёх разных причин обязаны различаться по смыслу '
            '(сравнение join("|")): $signatures',
      );
    });

    test('легаси-поле details удалено из контракта', () {
      final ValidationResult validation = _validate(_wordless());
      expect(validation, isA<ValidationAmbiguous>());
      expect(
        _legacyDetails(validation),
        isNull,
        reason:
            'ValidationAmbiguous.details должно исчезнуть: бриф требует '
            'suggestedFixes вместо details',
      );
    });
  });

  group('negativeOrZeroCount · exactCardCount <= 0 при непустом документе', () {
    test('exactCardCount = 0 → negativeOrZeroCount', () {
      final ValidationResult validation = _validate(
        const UserHardConstraints(exactCardCount: 0),
      );
      final ValidationAmbiguous? ambiguous = _asAmbiguous(validation);

      expect(
        ambiguous,
        isNotNull,
        reason:
            'exactCardCount = 0 при непустом документе должен давать '
            'ValidationAmbiguous(negativeOrZeroCount), а не ${validation.runtimeType}',
      );
      expect(
        ambiguous?.reasonCode.name,
        'negativeOrZeroCount',
        reason:
            'ожидалось reasonCode.name == negativeOrZeroCount, '
            'получено ${ambiguous?.reasonCode.name}',
      );
      expect(
        ambiguous?.userMessage.trim() ?? '',
        isNotEmpty,
        reason: 'у negativeOrZeroCount должен быть userMessage для баннера',
      );
      expect(
        _fixesOf(validation),
        isNotEmpty,
        reason: 'у negativeOrZeroCount должны быть непустые suggestedFixes',
      );
    });

    test('exactCardCount = -3 → negativeOrZeroCount', () {
      final ValidationResult validation = _validate(
        const UserHardConstraints(exactCardCount: -3),
      );
      final ValidationAmbiguous? ambiguous = _asAmbiguous(validation);

      expect(
        ambiguous,
        isNotNull,
        reason:
            'exactCardCount = -3 при непустом документе должен давать '
            'ValidationAmbiguous(negativeOrZeroCount), а не ${validation.runtimeType}',
      );
      expect(
        ambiguous?.reasonCode.name,
        'negativeOrZeroCount',
        reason:
            'ожидалось reasonCode.name == negativeOrZeroCount, '
            'получено ${ambiguous?.reasonCode.name}',
      );
      expect(
        ambiguous?.userMessage.trim() ?? '',
        isNotEmpty,
        reason: 'у negativeOrZeroCount должен быть userMessage для баннера',
      );
      expect(
        _fixesOf(validation),
        isNotEmpty,
        reason: 'у negativeOrZeroCount должны быть непустые suggestedFixes',
      );
    });

    test('0 карточек + полное покрытие → zeroCountFullCoverageConflict', () {
      final ValidationResult validation = _validate(
        const UserHardConstraints(
          exactCardCount: 0,
          rawDirectives: <String>['coverage:full'],
        ),
      );
      expect(validation, isA<ValidationAmbiguous>());
      expect(
        (validation as ValidationAmbiguous).reasonCode,
        ValidationReasonCode.zeroCountFullCoverageConflict,
        reason:
            'приоритет существующего кода: «0 карточек + полное покрытие» '
            'остаётся zeroCountFullCoverageConflict, а не negativeOrZeroCount',
      );
    });
  });
}
