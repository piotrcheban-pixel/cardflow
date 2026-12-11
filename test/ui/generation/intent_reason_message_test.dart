/// S5-P0-T · RED (compile-level): маппинг `ValidationReasonCode` → строка ARB.
///
/// Функция `validationReasonMessage(AppLocalizations, ValidationReasonCode)`
/// объявляется рядом с `generationErrorCodeMessage` в
/// `lib/ui/generation/generation_error_message.dart`; она нужна баннеру
/// «Что я понял» (Ц5), чтобы P4 был механическим.
///
/// **Честная фиксация:** на текущем дереве символ `validationReasonMessage`
/// отсутствует, а `ValidationReasonCode.negativeOrZeroCount` ещё не объявлен —
/// поэтому файл даёт **compile-level RED**, а не падение на ассертах. Для
/// аддитивного API это допустимое исключение из правила «RED на ассертах»
/// (бриф S5-P0-T §3): после фазы GREEN файл становится зелёным без правок.
library;

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/core/intent/ambiguity_conflict_validator.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/generation/generation_error_message.dart';

/// Все 6 кодов контракта брифа Сессии 4, в порядке enum.
const List<ValidationReasonCode> _allCodes = <ValidationReasonCode>[
  ValidationReasonCode.contradictoryFormat,
  ValidationReasonCode.zeroCountFullCoverageConflict,
  ValidationReasonCode.outOfScopeRange,
  ValidationReasonCode.outOfDomainIntent,
  ValidationReasonCode.selfContradictoryConstraints,
  ValidationReasonCode.negativeOrZeroCount,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ValidationReasonCode содержит ровно 6 кодов брифа', () {
    expect(ValidationReasonCode.values.length, 6);
    expect(
      ValidationReasonCode.values.map((ValidationReasonCode code) => code.name),
      containsAll(<String>[
        'contradictoryFormat',
        'zeroCountFullCoverageConflict',
        'outOfScopeRange',
        'outOfDomainIntent',
        'selfContradictoryConstraints',
        'negativeOrZeroCount',
      ]),
    );
  });

  test('каждый из 6 кодов даёт непустую строку ARB', () async {
    final AppLocalizations l10n = await AppLocalizations.delegate.load(
      const Locale('ru'),
    );
    for (final ValidationReasonCode code in _allCodes) {
      final String message = validationReasonMessage(l10n, code);
      expect(
        message.trim(),
        isNotEmpty,
        reason: 'нет строки ARB для ValidationReasonCode.${code.name}',
      );
      expect(
        message,
        isNot(contains(code.name)),
        reason:
            'в UI не должно быть машинного имени кода '
            '(${code.name}) — только текст ARB',
      );
    }
  });

  test('строки всех 6 кодов различны (не общая заглушка)', () async {
    final AppLocalizations l10n = await AppLocalizations.delegate.load(
      const Locale('ru'),
    );
    final Map<String, String> byCode = <String, String>{
      for (final ValidationReasonCode code in _allCodes)
        code.name: validationReasonMessage(l10n, code),
    };
    expect(
      byCode.values.toSet().length,
      _allCodes.length,
      reason: 'все 6 подсказок обязаны различаться, получено: $byCode',
    );
  });
}
