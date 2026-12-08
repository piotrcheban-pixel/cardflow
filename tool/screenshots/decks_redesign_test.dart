// Скриншот-харнесс REDESIGN-04: реальные рендеры главной страницы Flutter.
//
//   fvm flutter build windows --debug          # MaterialIcons в flutter_assets
//   fvm flutter test tool/screenshots/decks_redesign_test.dart --no-pub \
//       --update-goldens
//
// Каталог `tool/` не входит в CI; PNG пишутся в
// `Redesign/implementation/screenshots/` и сравниваются с утверждённым
// макетом Stitch (`Redesign/screens/decks/final_*.png`, `adaptive_*.png`).
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/decks/deck.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/provider_account.dart';
import 'package:tezo/l10n/app_localizations.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/generation_fakes.dart';
import '../../test/helpers/pump_app.dart';

const String _shotDir = '../../Redesign/implementation/screenshots';
const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

Future<void> _loadFonts() async {
  Future<void> load(String family, String path) async {
    final File file = File(path);
    if (!file.existsSync()) return;
    final Uint8List bytes = file.readAsBytesSync();
    final FontLoader loader = FontLoader(family)
      ..addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
    await loader.load();
  }

  await load('Inter', 'assets/fonts/Inter-Variable.ttf');
  await load('Manrope', 'assets/fonts/Manrope-Variable.ttf');
  await load('MaterialIcons', '$_assetDir/fonts/MaterialIcons-Regular.otf');
  if (!File('$_assetDir/fonts/MaterialIcons-Regular.otf').existsSync()) {
    await load(
      'MaterialIcons',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    );
  }
}

/// Сводка с датой «сегодня» (для подписи «Обновлена сегодня» как в макете).
DeckSummary _summary({
  required String id,
  required String name,
  required int total,
  required int newCards,
  required int due,
}) {
  final DateTime now = DateTime.now();
  return DeckSummary(
    deck: Deck(
      id: id,
      name: name,
      settings: const <String, Object?>{},
      createdAt: now,
      updatedAt: now,
    ),
    totalCards: total,
    newCards: newCards,
    inProgressCards: total - newCards,
    dueCards: due,
  );
}

/// Сводки утверждённого макета «5 колод» (значения карточек).
List<DeckSummary> _fiveDecks() => <DeckSummary>[
  _summary(
    id: 'deck-1',
    name: 'История России',
    total: 120,
    newCards: 40,
    due: 25,
  ),
  _summary(
    id: 'deck-2',
    name: 'Органическая химия',
    total: 20,
    newCards: 20,
    due: 0,
  ),
  _summary(
    id: 'deck-3',
    name: 'Квантовая механика',
    total: 48,
    newCards: 28,
    due: 12,
  ),
  _summary(
    id: 'deck-4',
    name: 'Электротехника',
    total: 32,
    newCards: 28,
    due: 4,
  ),
  _summary(
    id: 'deck-5',
    name: 'Английские идиомы',
    total: 64,
    newCards: 0,
    due: 0,
  ),
];

List<DeckSummary> _oneDeck() => <DeckSummary>[
  _summary(
    id: 'deck-1',
    name: 'Электротехника',
    total: 32,
    newCards: 28,
    due: 4,
  ),
];

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
  });

  Future<void> pumpDecks(
    WidgetTester tester, {
    required Size logicalSize,
    required List<DeckSummary> summaries,
    FakeDeckRepository? repository,
    double textScale = 1,
    Brightness brightness = Brightness.light,
    FakeProviderAccountsStore? providerAccountsStore,
  }) async {
    const double dpr = 2;
    tester.view.physicalSize = logicalSize * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository:
              repository ?? FakeDeckRepository(summaries: summaries),
          providerAccountsStore: providerAccountsStore,
        ),
        initialLocation: '/',
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/$name.png'),
    );
  }

  testWidgets('эталон: 1 колода 390×844', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
    );
    await shoot(tester, 'flutter_decks_final_1deck_390x844_2x');
  });

  testWidgets('эталон: 5 колод (полный контент 390×1666)', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 1666),
      summaries: _fiveDecks(),
    );
    await shoot(tester, 'flutter_decks_final_5decks_390x844_2x');
  });

  testWidgets('эталон: пустое состояние 390×844', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: const <DeckSummary>[],
    );
    await shoot(tester, 'flutter_decks_final_empty_390x844_2x');
  });

  testWidgets('адаптив: 360×800', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(360, 800),
      summaries: _oneDeck(),
    );
    await shoot(tester, 'flutter_decks_adaptive_360x800_2x');
  });

  testWidgets('адаптив: 430×932', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(430, 932),
      summaries: _oneDeck(),
    );
    await shoot(tester, 'flutter_decks_adaptive_430x932_2x');
  });

  testWidgets('шрифт 130 %: 390×844', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
      textScale: 1.3,
    );
    await shoot(tester, 'flutter_decks_text130_390x844_2x');
  });

  testWidgets('шрифт 150 %: 390×844', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
      textScale: 1.5,
    );
    await shoot(tester, 'flutter_decks_text150_390x844_2x');
  });

  testWidgets('длинное название колоды', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: <DeckSummary>[
        _summary(
          id: 'deck-1',
          name:
              'Очень длинное название колоды про электромагнитные переходные '
              'процессы в трёхфазных цепях переменного тока',
          total: 32,
          newCards: 28,
          due: 4,
        ),
      ],
    );
    await shoot(tester, 'flutter_decks_long_name_390x844_2x');
  });

  testWidgets('большие значения статистики', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: <DeckSummary>[
        _summary(
          id: 'deck-1',
          name: 'Электротехника',
          total: 12345,
          newCards: 6000,
          due: 999,
        ),
      ],
    );
    await shoot(tester, 'flutter_decks_big_numbers_390x844_2x');
  });

  testWidgets('поиск: введён запрос', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _fiveDecks(),
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('decks-search-field')),
      'Элек',
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'flutter_decks_search_390x844_2x');
  });

  testWidgets('фильтр: пустой результат', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: <DeckSummary>[
        _summary(
          id: 'deck-1',
          name: 'Все повторено',
          total: 10,
          newCards: 0,
          due: 0,
        ),
      ],
    );
    final AppLocalizations l10n = l10nOf(tester);
    // «Срок наступил»: у колоды нет просроченных — пустой результат фильтра.
    await tester.tap(find.byKey(const ValueKey<String>('decks-filter-due')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.decksFilterEmptyHint), findsOneWidget);
    await shoot(tester, 'flutter_decks_filter_empty_390x844_2x');
  });

  testWidgets('лист действий «⋯»', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
    );
    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
    await shoot(tester, 'flutter_decks_actions_sheet_390x844_2x');
  });

  testWidgets('режим списка', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _fiveDecks(),
    );
    await tester.tap(find.byKey(const ValueKey<String>('decks-controls-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('decks-view-list')));
    await tester.pumpAndSettle();
    await shoot(tester, 'flutter_decks_list_390x844_2x');
  });

  testWidgets('свайп-архивация: снекбар с «Отменить»', (
    WidgetTester tester,
  ) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
    );
    await tester.drag(
      find.byKey(const ValueKey<String>('deck-card-deck-1')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    await shoot(tester, 'flutter_decks_swipe_snackbar_390x844_2x');
  });

  testWidgets('баннер «провайдер не настроен»', (WidgetTester tester) async {
    final ProviderAccount broken = testCustomProviderAccount(
      id: 'custom',
      label: 'Пользовательская модель API',
      baseUrl: '',
      modelId: '',
    );
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
      providerAccountsStore: FakeProviderAccountsStore(
        ProviderAccounts.empty.withAccount(broken).withActive(broken.id),
      ),
    );
    await shoot(tester, 'flutter_decks_provider_banner_390x844_2x');
  });

  testWidgets('загрузка: скелетон', (WidgetTester tester) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: _oneDeck(),
    )..stallSummaries = true;
    const double dpr = 2;
    tester.view.physicalSize = const Size(390, 844) * dpr;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(deckRepository: repository),
        initialLocation: '/',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await shoot(tester, 'flutter_decks_loading_390x844_2x');
    await tester.pumpAndSettle();
  });

  testWidgets('ошибка загрузки', (WidgetTester tester) async {
    final FakeDeckRepository repository = FakeDeckRepository(
      summaries: _oneDeck(),
    )..failSummaries = true;
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
      repository: repository,
    );
    await shoot(tester, 'flutter_decks_error_390x844_2x');
  });

  testWidgets('тёмная тема 390×844', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(390, 844),
      summaries: _oneDeck(),
      brightness: Brightness.dark,
    );
    await shoot(tester, 'flutter_decks_dark_390x844_2x');
  });

  testWidgets('десктоп-смоук 1280×800', (WidgetTester tester) async {
    await pumpDecks(
      tester,
      logicalSize: const Size(1280, 800),
      summaries: _fiveDecks(),
    );
    await shoot(tester, 'flutter_decks_desktop_1280x800');
  });
}
