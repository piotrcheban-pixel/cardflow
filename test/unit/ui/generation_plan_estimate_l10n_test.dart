import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/l10n/app_localizations.dart';

/// P2: строка до запуска — оценка с `≈`, план без `≈`.
void main() {
  test('generationPlanEstimate: M с ≈, N без ≈', () {
    final AppLocalizations l10n = lookupAppLocalizations(const Locale('ru'));
    final String text = l10n.generationPlanEstimate(18, 50);
    expect(text, contains('≈ 18'));
    expect(text, contains('План на 50'));
    expect(text, contains('если фактов больше, получится 50'));
    expect(text, isNot(contains('≈ 50')));
  });
}
