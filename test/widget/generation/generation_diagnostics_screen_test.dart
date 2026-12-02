import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:cardflow/api/generation/generation_audit.dart';
import 'package:cardflow/ui/generation/generation_diagnostics_screen.dart';
import 'package:cardflow/ui/state/app_providers.dart';

import '../../helpers/pump_app.dart';

void main() {
  testWidgets('экран диагностики показывает журнал и очищается', (
    WidgetTester tester,
  ) async {
    final GenerationAuditLog log = GenerationAuditLog(
      clock: () => DateTime.utc(2026, 12, 2, 17, 20, 0),
    );
    log.add(
      stage: 'router',
      message: 'журнал: роутер вызван',
      details: '{"status":"all"}',
    );
    log.add(
      stage: 'router',
      message: 'журнал: ошибка провайдера',
      level: GenerationAuditLevel.error,
    );
    await tester.pumpWidget(
      appWithHome(
        overrides: <Override>[
          generationAuditLogProvider.overrideWithValue(log),
        ],
        home: const GenerationDiagnosticsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Диагностика генерации'), findsOneWidget);
    expect(find.textContaining('журнал: роутер вызван'), findsOneWidget);
    expect(find.textContaining('{"status":"all"}'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('generation-diagnostics-list')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('generation-diagnostics-clear')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('generation-diagnostics-empty')),
      findsOneWidget,
    );
    log.dispose();
  });
}
