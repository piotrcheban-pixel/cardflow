import 'package:tezo/domain/cards/card.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_dialogs.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/decks/deck_screen.dart';
import 'package:tezo/ui/components/app_filter_chip.dart';
import 'package:tezo/ui/decks/decks_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import '../../helpers/decks_fakes.dart';
import '../../helpers/pump_app.dart';

/// Красная фаза: экран «Колоды» (SPEC A6.2).
///
/// Все тексты — из ARB; поиск/фильтр/архив/создание/переименование/удаление
/// проверяются через фейковый репозиторий (без БД).
void main() {
  Future<void> pumpDecks(
    WidgetTester tester, {
    required FakeDeckRepository repository,
    FakeCardRepository? cards,
    FakeDeckTransferService? transfer,
    FakeFileGateway? gateway,
  }) async {
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: repository,
          cardRepository: cards,
          transferService: transfer,
          fileGateway: gateway,
        ),
        routes: decksRoutes(),
      ),
    );
  }

  // Аудит 2.0 (P2-01): «Новая колода» есть в шапке всегда, а пустое состояние
  // дублирует её как подсказку. Поэтому helper выбирает ровно одну кнопку —
  // шапку, если она уже в дереве.
  Finder createButton() {
    final Finder header = find.byKey(const ValueKey<String>('decks-new-deck'));
    return header.evaluate().isNotEmpty
        ? header
        : find.byKey(const ValueKey<String>('decks-empty-create'));
  }

  /// Прокручивает страницу к колоде [name] (карточки ниже первого экрана).
  Future<void> scrollToDeck(WidgetTester tester, String name) async {
    await tester.scrollUntilVisible(
      find.text(name),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  group('Колоды: состояния загрузки данных', () {
    testWidgets('loading: скелетон загрузки и заголовок из ARB', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      )..stallSummaries = true;

      await pumpDecks(tester, repository: repository);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final AppLocalizations l10n = l10nOf(tester);
      // F22: вместо голого спиннера — скелетон геометрии списка.
      expect(find.byType(AppSkeleton), findsWidgets);
      expect(find.text(l10n.decksTitle), findsOneWidget);
      expect(find.text(l10n.decksErrorTitle), findsNothing);
      expect(find.text(l10n.decksEmptyTitle), findsNothing);
    });

    testWidgets('empty: пустое состояние с кнопкой создания', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository();

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      // REDESIGN-04: пустое состояние — заголовок из ARB без бренда; основная
      // кнопка «Создать колоду» (Q3), плюс генерация и импорт.
      expect(find.text(l10n.decksEmptyTitle), findsOneWidget);
      expect(find.text(l10n.decksEmptyMessage), findsOneWidget);
      expect(find.text(l10n.decksWelcomeAiNote), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, l10n.decksCreateDeckAction),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('decks-empty-create')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('decks-empty-generate')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('decks-empty-import')),
        findsOneWidget,
      );
      // Q3: на пустой базе кнопка шапки скрыта — дубля действия нет.
      expect(
        find.byKey(const ValueKey<String>('decks-new-deck')),
        findsNothing,
      );
    });

    testWidgets(
      'error: сообщение из ARB, без сырого текста; retry грузит данные',
      (WidgetTester tester) async {
        final FakeDeckRepository repository = FakeDeckRepository(
          summaries: <DeckSummary>[
            makeSummary(id: 'deck-1', name: 'Испанский'),
          ],
        )..failSummaries = true;

        await pumpDecks(tester, repository: repository);
        await tester.pumpAndSettle();

        final AppLocalizations l10n = l10nOf(tester);
        expect(find.text(l10n.decksErrorTitle), findsOneWidget);
        expect(
          find.textContaining('boom'),
          findsNothing,
          reason: 'Сырой текст исключения не должен показываться пользователю',
        );
        expect(
          find.widgetWithText(FilledButton, l10n.retry),
          findsOneWidget,
          reason: 'Должна быть кнопка «Повторить»',
        );

        repository.failSummaries = false;
        final Finder retryButton = find.widgetWithText(
          FilledButton,
          l10n.retry,
        );
        await tester.ensureVisible(retryButton);
        await tester.pumpAndSettle();
        await tester.tap(retryButton);
        await tester.pumpAndSettle();

        await scrollToDeck(tester, 'Испанский');
        expect(find.text('Испанский'), findsOneWidget);
        expect(repository.watchSummariesCalls, greaterThanOrEqualTo(2));
      },
    );

    testWidgets('success: карточки колод с счётчиками', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: 12,
            newCards: 3,
            inProgressCards: 2,
            dueCards: 4,
          ),
          makeSummary(id: 'deck-2', name: 'История'),
        ],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();

      final AppLocalizations l10n = l10nOf(tester);
      expect(
        find.byKey(const ValueKey<String>('deck-tile-deck-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('deck-tile-deck-2')),
        findsOneWidget,
      );
      expect(find.text('Испанский'), findsOneWidget);
      expect(find.text('История'), findsOneWidget);
      // REDESIGN-04: карточка показывает три счётчика и прогресс вместо чипа
      // статуса и строки «N карточек».
      Finder inTile(String id, String text) => find.descendant(
        of: find.byKey(ValueKey<String>('deck-tile-$id')),
        matching: find.text(text),
      );
      expect(inTile('deck-1', '4'), findsOneWidget, reason: 'к повторению');
      expect(
        inTile('deck-1', '9'),
        findsOneWidget,
        reason: '12 − 3 в процессе',
      );
      expect(inTile('deck-1', '3'), findsOneWidget, reason: 'новых');
      expect(
        inTile('deck-1', l10n.deckCounterDue.toUpperCase()),
        findsOneWidget,
      );
      expect(
        inTile('deck-1', l10n.deckCounterInProgress.toUpperCase()),
        findsOneWidget,
      );
      expect(
        inTile('deck-1', l10n.deckCounterNew.toUpperCase()),
        findsOneWidget,
      );
      expect(inTile('deck-1', l10n.deckStudiedOfTotal(9, 12)), findsOneWidget);
      expect(inTile('deck-1', l10n.decksProgressPercent(75)), findsOneWidget);
      expect(inTile('deck-1', l10n.deckStudyAction), findsOneWidget);
      // Находка D18: у пустой колоды одно нейтральное сообщение; действие —
      // «Просмотр» (Q2: семантика не меняется).
      expect(inTile('deck-2', l10n.deckCardsEmpty), findsOneWidget);
      expect(inTile('deck-2', l10n.deckReviewAction), findsOneWidget);
      expect(find.text(l10n.deckCardCount(12)), findsNothing);
    });
  });

  group('Колоды: KPI и адаптивность', () {
    testWidgets('KPI считаются по реальным сводкам', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: 12,
            newCards: 3,
            dueCards: 4,
          ),
          makeSummary(
            id: 'deck-2',
            name: 'История',
            totalCards: 8,
            newCards: 1,
            dueCards: 0,
          ),
        ],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();

      Finder tileValue(String key, String value) => find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.text(value),
      );
      expect(tileValue('decks-kpi-total', '20'), findsOneWidget);
      expect(tileValue('decks-kpi-due', '4'), findsOneWidget);
      // Изучено = (12-3) + (8-1) = 16.
      expect(tileValue('decks-kpi-studied', '16'), findsOneWidget);
      // Доп. требование REDESIGN-04: четвёртый KPI сохраняется.
      expect(tileValue('decks-kpi-decks', '2'), findsOneWidget);
    });

    testWidgets('KPI «Колод» склоняется по числу, подзаголовка нет', (
      WidgetTester tester,
    ) async {
      // REDESIGN-04.1: количество колод показывает только KPI; подпись —
      // штатная ICU-плюрализация ARB (`decksMetricDecksLabel`).
      for (final int count in <int>[1, 2, 5]) {
        final FakeDeckRepository repository = FakeDeckRepository(
          summaries: <DeckSummary>[
            for (int index = 0; index < count; index++)
              makeSummary(id: 'deck-$index', name: 'Колода $index'),
          ],
        );
        await pumpDecks(tester, repository: repository);
        await tester.pumpAndSettle();
        final AppLocalizations l10n = l10nOf(tester);

        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('decks-kpi-decks')),
            matching: find.text(
              l10n.decksMetricDecksLabel(count).toUpperCase(),
            ),
          ),
          findsOneWidget,
          reason: 'подпись KPI для $count колод',
        );
        expect(
          find.text(l10n.decksSubtitleDecks(count)),
          findsNothing,
          reason: 'подзаголовок с количеством колод убран',
        );
      }
    });

    testWidgets('узкий экран 360×800: без переполнений, карточка читается', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(
            id: 'deck-1',
            name: 'Испанский',
            totalCards: 12,
            dueCards: 4,
            newCards: 3,
          ),
        ],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      await scrollToDeck(tester, 'Испанский');
      expect(find.text('Испанский'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Колоды: поиск и фильтр', () {
    testWidgets('поиск фильтрует колоды без учёта регистра и ё/е', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(id: 'deck-1', name: 'Ёжики'),
          makeSummary(id: 'deck-2', name: 'История'),
        ],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      // REDESIGN-04: поле поиска видно всегда (без иконки-переключателя).
      expect(find.byType(TextField), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'ежики');
      await tester.pumpAndSettle();

      expect(find.text('Ёжики'), findsOneWidget);
      expect(find.text('История'), findsNothing);

      await tester.tap(find.byTooltip(l10n.decksSearchClearTooltip));
      await tester.pumpAndSettle();
      expect(find.text('История'), findsOneWidget);
      expect(find.text('Ёжики'), findsOneWidget);
    });

    testWidgets('чипы фильтра: Все / Новые / В процессе / Просроченные', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[
          makeSummary(id: 'deck-1', name: 'Испанский', newCards: 5),
          makeSummary(id: 'deck-2', name: 'История', inProgressCards: 2),
          makeSummary(id: 'deck-3', name: 'География', dueCards: 3),
          makeSummary(id: 'deck-4', name: 'Повторение'),
        ],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      // ADR-045: подпись и счётчик — разные элементы одного чипа.
      const List<(String, String, int)> expected = <(String, String, int)>[
        ('all', 'decksFilterAll', 4),
        ('withNewCards', 'decksFilterNew', 1),
        ('inProgress', 'decksFilterInProgress', 1),
        ('due', 'decksFilterDue', 1),
      ];
      for (final (String filter, String labelKey, int count) in expected) {
        final Finder chipFinder = find.byKey(
          ValueKey<String>('decks-filter-$filter'),
        );
        expect(chipFinder, findsOneWidget, reason: 'Нет чипа $filter');
        final AppFilterChip chip = tester.widget<AppFilterChip>(chipFinder);
        expect(chip.count, count, reason: labelKey);
        expect(find.text(chip.label), findsOneWidget);
      }

      await tester.tap(find.byKey(const ValueKey<String>('decks-filter-due')));
      await tester.pumpAndSettle();
      expect(find.text('География'), findsOneWidget);
      expect(find.text('Испанский'), findsNothing);
      expect(find.text('История'), findsNothing);
      expect(find.text('Повторение'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('decks-filter-withNewCards')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Испанский'), findsOneWidget);
      expect(find.text('География'), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('decks-filter-inProgress')),
      );
      await tester.pumpAndSettle();
      expect(find.text('История'), findsOneWidget);
      expect(find.text('Испанский'), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('decks-filter-all')));
      await tester.pumpAndSettle();
      expect(find.text('Испанский'), findsOneWidget);
      expect(find.text('История'), findsOneWidget);
      expect(find.text('География'), findsOneWidget);
      expect(find.text('Повторение'), findsOneWidget);
    });

    testWidgets('иконка фильтра скрывает и показывает чипы (кнопка живая)', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      final Finder allChip = find.byKey(
        const ValueKey<String>('decks-filter-all'),
      );
      expect(allChip, findsOneWidget);
      await tester.tap(find.byTooltip(l10n.decksFilterTooltip));
      await tester.pumpAndSettle();
      expect(allChip, findsNothing);
      await tester.tap(find.byTooltip(l10n.decksFilterTooltip));
      await tester.pumpAndSettle();
      expect(allChip, findsOneWidget);
    });
  });

  group('Колоды: архив свайпом и undo', () {
    testWidgets('свайп влево архивирует колоду, undo возвращает', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await scrollToDeck(tester, 'Испанский');

      await tester.drag(
        find.byKey(const ValueKey<String>('deck-card-deck-1')),
        const Offset(-600, 0),
      );
      await tester.pumpAndSettle();

      expect(repository.archivedIds, <String>['deck-1']);
      expect(find.text(l10n.deckArchivedMessage), findsOneWidget);
      expect(find.text(l10n.undo), findsOneWidget);
      expect(find.text('Испанский'), findsNothing);

      await tester.tap(find.text(l10n.undo));
      await tester.pumpAndSettle();

      expect(repository.unarchivedIds, <String>['deck-1']);
      expect(find.text('Испанский'), findsOneWidget);
    });
  });

  group('Колоды: создание', () {
    testWidgets('вручную: валидация пустого имени и успешное создание', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository();

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await tester.tap(createButton());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('deck-name-submit')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('deck-name-submit')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.deckNameEmptyError), findsOneWidget);
      expect(
        repository.createdNames,
        isEmpty,
        reason: 'Пустое имя не должно создавать колоду',
      );

      await tester.enterText(
        find.descendant(
          of: find.byType(AppDialog),
          matching: find.byType(TextField),
        ),
        '  Испанский  ',
      );
      await tester.tap(find.byKey(const ValueKey<String>('deck-name-submit')));
      await tester.pumpAndSettle();

      expect(repository.createdNames, <String>['Испанский']);
      expect(find.text('Испанский'), findsOneWidget);
    });

    testWidgets('кнопка шапки «Новая колода» открывает тот же диалог', (
      WidgetTester tester,
    ) async {
      // На первом запуске (пустая база) кнопки шапки нет — V11; проверяем
      // шапку на непустой базе.
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('decks-new-deck')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('deck-name-submit')),
        findsOneWidget,
      );
    });
  });

  group('Колоды: контекстное меню', () {
    Future<void> openContextMenu(WidgetTester tester) async {
      await scrollToDeck(tester, 'Испанский');
      // Аудит v4 (ACTIONS #20): долгое нажатие убрано — меню открывается
      // единственной кнопкой ⋮ карточки.
      await tester.tap(find.byKey(const ValueKey<String>('deck-menu-deck-1')));
      await tester.pumpAndSettle();
    }

    testWidgets('меню ⋮: Переименовать / Экспорт / Архивировать / Удалить', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await openContextMenu(tester);
      expect(find.text(l10n.deckRename), findsOneWidget);
      expect(find.text(l10n.deckExport), findsOneWidget);
      expect(
        find.text(l10n.deckActionArchive),
        findsOneWidget,
        reason:
            'Архив должен быть доступен не только свайпом (доступность, M11)',
      );
      expect(find.text(l10n.delete), findsOneWidget);
    });

    testWidgets('архивирование из контекстного меню: undo возвращает колоду', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await openContextMenu(tester);
      await tester.tap(find.text(l10n.deckActionArchive));
      await tester.pumpAndSettle();

      expect(repository.archivedIds, <String>['deck-1']);
      expect(find.text('Испанский'), findsNothing);
      expect(find.text(l10n.deckArchivedMessage), findsOneWidget);
      expect(find.text(l10n.undo), findsOneWidget);

      await tester.tap(find.text(l10n.undo));
      await tester.pumpAndSettle();

      expect(repository.unarchivedIds, <String>['deck-1']);
      expect(find.text('Испанский'), findsOneWidget);
    });

    testWidgets('переименование меняет имя колоды', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await openContextMenu(tester);
      await tester.tap(find.text(l10n.deckRename));
      await tester.pumpAndSettle();
      expect(find.text(l10n.deckRenameDialogTitle), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(AppDialog),
          matching: find.byType(TextField),
        ),
        'Испанский 2',
      );
      await tester.tap(find.byKey(const ValueKey<String>('deck-name-submit')));
      await tester.pumpAndSettle();

      expect(repository.renamedIds, <String>['deck-1']);
      expect(repository.renamedNames, <String>['Испанский 2']);
      expect(find.text('Испанский 2'), findsOneWidget);
    });

    testWidgets('удаление с подтверждением удаляет колоду', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await openContextMenu(tester);
      await tester.tap(find.text(l10n.delete));
      await tester.pumpAndSettle();
      expect(find.text(l10n.deckDeleteDialogTitle), findsOneWidget);
      expect(
        find.text(l10n.deckDeleteDialogMessage('Испанский')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('delete-deck-confirm')),
      );
      await tester.pumpAndSettle();

      expect(repository.deletedIds, <String>['deck-1']);
      expect(find.text('Испанский'), findsNothing);
      // Q3: после удаления база пуста — пустое состояние с «Создать колоду».
      expect(find.text(l10n.decksEmptyTitle), findsOneWidget);
    });

    testWidgets('отмена удаления не трогает колоду', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );

      await pumpDecks(tester, repository: repository);
      await tester.pumpAndSettle();
      final AppLocalizations l10n = l10nOf(tester);

      await openContextMenu(tester);
      await tester.tap(find.text(l10n.delete));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('delete-deck-cancel')),
      );
      await tester.pumpAndSettle();

      expect(repository.deletedIds, isEmpty);
      expect(find.text('Испанский'), findsOneWidget);
    });
  });

  group('Колоды: навигация', () {
    testWidgets('тап по карточке открывает экран колоды', (
      WidgetTester tester,
    ) async {
      final FakeDeckRepository repository = FakeDeckRepository(
        summaries: <DeckSummary>[makeSummary(id: 'deck-1', name: 'Испанский')],
      );
      final FakeCardRepository cards = FakeCardRepository(
        cards: <Card>[
          makeCard(id: 'card-1', deckId: 'deck-1', front: '¿Cómo estás?'),
        ],
      );

      await pumpDecks(tester, repository: repository, cards: cards);
      await tester.pumpAndSettle();

      await scrollToDeck(tester, 'Испанский');
      await tester.tap(find.text('Испанский'));
      await tester.pumpAndSettle();

      expect(find.byType(DeckScreen), findsOneWidget);
      expect(find.byType(DecksScreen), findsNothing);
      expect(find.text('¿Cómo estás?'), findsOneWidget);
    });
  });
}
