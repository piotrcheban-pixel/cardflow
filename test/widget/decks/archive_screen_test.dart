import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:cardflow/domain/decks/deck_summary.dart';
import 'package:cardflow/l10n/app_localizations.dart';
import 'package:cardflow/ui/decks/archive_screen.dart';
import 'package:cardflow/ui/decks/deck_card_tile.dart';
import 'package:cardflow/ui/decks/decks_screen.dart';
import 'package:cardflow/ui/router/app_router.dart';

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// Итерация «Фикс BottomSheet и Экран Архива», шаг 2: экран «Архив».
///
/// Контракт:
/// * маршрут `/archive` открывает [ArchiveScreen] и видит только колоды с
///   `archived_at != null` (активные колоды в архив не попадают);
/// * архивная колода показывается той же карточкой (`AppDeckCardTile`), что и
///   на главном экране, с пометкой «В архиве» и числом карточек;
/// * меню действий: «Восстановить» (обнуляет `archived_at`) и «Удалить
///   навсегда» (только после подтверждения);
/// * пустой архив объясняет, что сюда попадают архивированные колоды, и
///   возвращает к списку колод;
/// * свежеархивированные колоды выше старых.
void main() {
  Future<void> pumpArchive(
    WidgetTester tester, {
    required FakeDeckRepository repository,
  }) async {
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(deckRepository: repository),
        initialLocation: AppRoutes.archivePath,
      ),
    );
    await tester.pumpAndSettle();
  }

  List<DeckSummary> mixedDecks() => <DeckSummary>[
    makeSummary(
      id: 'deck-archived',
      name: 'История',
      totalCards: 7,
      newCards: 2,
      archivedAt: DateTime(2026, 11, 20, 10),
    ),
    makeSummary(
      id: 'deck-active',
      name: 'Испанский',
      totalCards: 12,
      dueCards: 4,
    ),
  ];

  testWidgets('маршрут /archive: только архивные колоды, той же карточкой', (
    WidgetTester tester,
  ) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: mixedDecks(),
    );

    await pumpArchive(tester, repository: repository);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.byType(ArchiveScreen), findsOneWidget);
    expect(find.text(l10n.archiveTitle), findsOneWidget);
    expect(find.text(l10n.archiveSubtitleDecks(1)), findsOneWidget);

    // Архивная колода видна и отрисована общей карточкой колоды.
    final Finder archivedTile = find.byKey(
      const ValueKey<String>('deck-tile-deck-archived'),
    );
    expect(archivedTile, findsOneWidget);
    expect(find.byType(AppDeckCardTile), findsOneWidget);
    expect(
      find.descendant(of: archivedTile, matching: find.text('История')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: archivedTile,
        matching: find.text(l10n.deckArchivedChip),
      ),
      findsOneWidget,
      reason: 'архивная карточка обязана сообщать, что колода в архиве',
    );
    expect(find.text(l10n.deckCardCount(7)), findsOneWidget);
    expect(
      find.text(l10n.deckDueCount(4)),
      findsNothing,
      reason: '«к повторению» для архивной колоды не показывается',
    );

    // Активная колода в архив не попадает.
    expect(find.text('Испанский'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('deck-tile-deck-active')),
      findsNothing,
    );
  });

  testWidgets('пустой архив: объяснение и возврат к колодам', (
    WidgetTester tester,
  ) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(id: 'deck-active', name: 'Испанский', totalCards: 3),
      ],
    );

    await pumpArchive(tester, repository: repository);
    final AppLocalizations l10n = l10nOf(tester);

    expect(find.text(l10n.archiveEmptyTitle), findsOneWidget);
    expect(find.text(l10n.archiveEmptyMessage), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('archive-empty-decks')));
    await tester.pumpAndSettle();

    expect(find.byType(DecksScreen), findsOneWidget);
    expect(find.byType(ArchiveScreen), findsNothing);
  });

  testWidgets('меню «Восстановить»: колода исчезает из архива', (
    WidgetTester tester,
  ) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: mixedDecks(),
    );

    await pumpArchive(tester, repository: repository);
    final AppLocalizations l10n = l10nOf(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('deck-menu-deck-archived')),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.archiveRestoreAction), findsOneWidget);
    expect(find.text(l10n.archiveDeleteForeverAction), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('archive-deck-restore')),
    );
    await tester.pumpAndSettle();

    expect(repository.unarchivedIds, <String>['deck-archived']);
    expect(find.text('История'), findsNothing);
    expect(find.text(l10n.archiveEmptyTitle), findsOneWidget);
    expect(find.text(l10n.archiveRestoredMessage), findsOneWidget);
  });

  testWidgets('кнопка «Восстановить» на карточке возвращает колоду', (
    WidgetTester tester,
  ) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: mixedDecks(),
    );

    await pumpArchive(tester, repository: repository);

    await tester.tap(
      find.byKey(const ValueKey<String>('deck-restore-deck-archived')),
    );
    await tester.pumpAndSettle();

    expect(repository.unarchivedIds, <String>['deck-archived']);
    expect(find.text('История'), findsNothing);
    expect(find.text(l10nOf(tester).archiveEmptyTitle), findsOneWidget);
  });

  testWidgets('«Удалить навсегда»: отмена не удаляет, подтверждение удаляет', (
    WidgetTester tester,
  ) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: mixedDecks(),
    );

    await pumpArchive(tester, repository: repository);
    final AppLocalizations l10n = l10nOf(tester);

    Future<void> openDelete() async {
      await tester.tap(
        find.byKey(const ValueKey<String>('deck-menu-deck-archived')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('archive-deck-delete-forever')),
      );
      await tester.pumpAndSettle();
    }

    await openDelete();
    expect(find.text(l10n.deckDeleteDialogTitle), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('delete-deck-cancel')),
    );
    await tester.pumpAndSettle();
    expect(repository.deletedIds, isEmpty);
    expect(find.text('История'), findsOneWidget);

    await openDelete();
    await tester.tap(
      find.byKey(const ValueKey<String>('delete-deck-confirm')),
    );
    await tester.pumpAndSettle();

    expect(repository.deletedIds, <String>['deck-archived']);
    expect(find.text('История'), findsNothing);
    expect(find.text(l10n.archiveEmptyTitle), findsOneWidget);
    expect(find.text(l10n.archiveDeletedMessage), findsOneWidget);
  });

  testWidgets('свежеархивированная колода выше старой', (
    WidgetTester tester,
  ) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: <DeckSummary>[
        makeSummary(
          id: 'deck-old',
          name: 'Старая',
          archivedAt: DateTime(2026, 11, 1, 9),
        ),
        makeSummary(
          id: 'deck-new',
          name: 'Свежая',
          archivedAt: DateTime(2026, 11, 27, 18),
        ),
      ],
    );

    await pumpArchive(tester, repository: repository);

    final double fresh = tester
        .getTopLeft(find.byKey(const ValueKey<String>('deck-tile-deck-new')))
        .dy;
    final double old = tester
        .getTopLeft(find.byKey(const ValueKey<String>('deck-tile-deck-old')))
        .dy;
    expect(
      fresh,
      lessThan(old),
      reason: 'порядок архива — по времени архивации (сначала свежие)',
    );
  });
}
