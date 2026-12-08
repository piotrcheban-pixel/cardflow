import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/decks/archive_screen.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/format/app_dates.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// CF-13 (REDESIGN-16, Wave 2): дата архивации в карточке архива.
///
/// На 390 px дата резалась до «Архивирована 3…», потому что делила строку с
/// широкой кнопкой «Восстановить». Контракт: полная дата видна на 100/130/150 %
/// без сокращения; кнопка остаётся на месте.
void main() {
  final DateTime archivedAt = DateTime(2025, 11, 30, 10);
  final String expectedDate = formatRelativeDate(
    archivedAt,
    now: DateTime(2026, 12, 4),
  );

  Future<void> pumpArchive(
    WidgetTester tester, {
    required Size size,
    required double textScale,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-archived',
                name: 'Курс физиологии',
                totalCards: 72,
                archivedAt: archivedAt,
              ),
            ],
          ),
        ),
        initialLocation: AppRoutes.archivePath,
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (String label, Size size, double scale)
      in <(String, Size, double)>[
        ('390×844, 100 %', const Size(390, 844), 1.0),
        ('390×844, 130 %', const Size(390, 844), 1.3),
        ('390×844, 150 %', const Size(390, 844), 1.5),
        ('360×800, 150 %', const Size(360, 800), 1.5),
      ]) {
    testWidgets('$label: полная дата архивации', (WidgetTester tester) async {
      await pumpArchive(tester, size: size, textScale: scale);
      final AppLocalizations l10n = l10nOf(tester);
      final String full = l10n.deckArchivedOn(expectedDate);

      expect(find.byType(ArchiveScreen), findsOneWidget);
      final Finder date = find.text(full);
      expect(date, findsOneWidget);

      final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
        date,
      );
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: 'дата архивации не должна обрезаться',
      );
      expect(find.text(l10n.archiveRestoreAction), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
