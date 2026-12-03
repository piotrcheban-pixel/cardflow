import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;

import 'package:cardflow/ui/settings/generation_settings_screen.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// Cleanup: в настройках больше нет выбора «Авто / Новый путь / Прежний путь».
/// Приложение всегда использует P-путь, и пользователю нечего переключать.
void main() {
  testWidgets('блок «Путь генерации» и чипы режимов удалены', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      appWithHome(
        overrides: decksOverrides(deckRepository: FakeDeckRepository()),
        home: const GenerationSettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    // Литералы, а не getter ARB: ключи настройки удаляются вместе с блоком,
    // тест обязан ловить их возвращение, а не зависеть от gen-l10n.
    expect(find.text('Путь генерации'), findsNothing);
    for (final String mode in <String>['auto', 'v3', 'legacy']) {
      expect(
        find.byKey(ValueKey<String>('settings-generation-path-$mode')),
        findsNothing,
        reason: 'чип режима «$mode» — след старой архитектуры',
      );
    }
  });
}
