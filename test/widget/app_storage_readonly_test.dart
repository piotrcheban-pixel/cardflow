// Старт при read-only папке данных (ADR-059).
//
// Приложение не падает и не молчит: библиотека читается, а пользователь сразу
// видит, что изменения не сохранятся. Причина — Low-integrity процесс из
// каталога проекта (L244) или права ОС на каталог данных.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/l10n/app_localizations.dart';
import 'package:cardflow/ui/app.dart';
import 'package:cardflow/ui/decks/decks_screen.dart';

import '../helpers/decks_fakes.dart';
import '../helpers/pump_app.dart';

void main() {
  testWidgets('read-only БД: приложение работает и предупреждает о записи', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: decksOverrides(deckRepository: FakeDeckRepository()),
        child: const CardFlowApp(storageReadOnly: true),
      ),
    );
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    // Ошибка не блокирует старт: экран колод на месте.
    expect(find.byType(DecksScreen), findsOneWidget);
    expect(find.text(l10n.decksTitle), findsOneWidget);
    // Причина видна сразу, а не только при сохранении карточек.
    expect(find.text(l10n.storageReadOnlyNotice), findsOneWidget);
  });

  testWidgets('записываемая БД: предупреждения нет', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: decksOverrides(deckRepository: FakeDeckRepository()),
        child: const CardFlowApp(),
      ),
    );
    await tester.pumpAndSettle();

    final AppLocalizations l10n = l10nOf(tester);
    expect(find.byType(DecksScreen), findsOneWidget);
    expect(find.text(l10n.storageReadOnlyNotice), findsNothing);
  });
}
