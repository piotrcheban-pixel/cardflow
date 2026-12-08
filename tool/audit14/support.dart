// Audit-only harness support (REDESIGN-14).
//
// Не входит в CI и не меняет `lib/`/`test/`. Рендерит реальные экраны
// приложения с фейковым data-слоем и пишет PNG в артефакты аудита.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/decks/deck_summary.dart';

import '../../test/helpers/decks_fakes.dart';

/// Корень скриншотов аудита (относительно `tool/audit14/`).
const String shotRoot = '../../Redesign/audit/final/screenshots';

const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

/// Загружает Inter, Manrope, MaterialIcons и шрифты KaTeX.
Future<void> loadAuditFonts() async {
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
  final File icons = File('$_assetDir/fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    await load('MaterialIcons', icons.path);
  } else {
    await load(
      'MaterialIcons',
      'C:/Users/piotr/fvm/versions/3.47.9/bin/cache/artifacts/material_fonts/'
          'materialicons-regular.otf',
    );
  }
  await _loadKatexFonts();
}

Future<void> _loadKatexFonts() async {
  final String? localAppData = Platform.environment['LOCALAPPDATA'];
  final String? pubCache = Platform.environment['PUB_CACHE'];
  final Directory hosted = Directory(
    '${pubCache ?? '$localAppData\\Pub\\Cache'}\\hosted\\pub.dev',
  );
  if (!hosted.existsSync()) return;
  final Directory? package = hosted
      .listSync()
      .whereType<Directory>()
      .where(
        (Directory entry) => entry.path
            .split(Platform.pathSeparator)
            .last
            .startsWith('flutter_math_fork-'),
      )
      .firstOrNull;
  if (package == null) return;
  final Directory fonts = Directory('${package.path}\\lib\\katex_fonts\\fonts');
  if (!fonts.existsSync()) return;

  final Map<String, File> preferred = <String, File>{};
  for (final FileSystemEntity entry in fonts.listSync()) {
    if (entry is! File || !entry.path.endsWith('.ttf')) continue;
    final String name = entry.path.split(Platform.pathSeparator).last;
    final String family = name.substring(0, name.indexOf('-'));
    final bool isItalic = name.contains('Italic');
    final bool isRegular = name.contains('Regular');
    final int rank = isRegular ? 0 : (isItalic ? 1 : 2);
    final File? current = preferred[family];
    if (current == null) {
      preferred[family] = entry;
      continue;
    }
    final String currentName = current.path.split(Platform.pathSeparator).last;
    final int currentRank = currentName.contains('Regular')
        ? 0
        : (currentName.contains('Italic') ? 1 : 2);
    if (rank < currentRank) preferred[family] = entry;
  }

  for (final MapEntry<String, File> entry in preferred.entries) {
    final FontLoader loader = FontLoader(
      'packages/flutter_math_fork/${entry.key}',
    );
    loader.addFont(
      Future<ByteData>.value(
        ByteData.sublistView(await entry.value.readAsBytes()),
      ),
    );
    await loader.load();
  }
}

/// Пять правдоподобных колод для главной и экрана колоды.
List<DeckSummary> auditSummaries() => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: 48,
    newCards: 12,
    inProgressCards: 36,
    dueCards: 9,
  ),
  makeSummary(
    id: 'deck-2',
    name: 'История России',
    totalCards: 120,
    newCards: 40,
    inProgressCards: 80,
    dueCards: 25,
  ),
  makeSummary(
    id: 'deck-3',
    name: 'Органическая химия',
    totalCards: 20,
    newCards: 20,
    inProgressCards: 0,
    dueCards: 0,
  ),
  makeSummary(
    id: 'deck-4',
    name: 'Квантовая механика и статистическая физика',
    totalCards: 48,
    newCards: 0,
    inProgressCards: 48,
    dueCards: 3,
  ),
  makeSummary(
    id: 'deck-5',
    name: 'Английские идиомы',
    totalCards: 64,
    newCards: 0,
    inProgressCards: 64,
    dueCards: 0,
  ),
];

/// Архивная колода (экран `/archive`).
List<DeckSummary> auditArchivedSummaries() => <DeckSummary>[
  makeSummary(
    id: 'deck-arch-1',
    name: 'Курс физиологии (архив)',
    totalCards: 72,
    newCards: 0,
    inProgressCards: 72,
    dueCards: 4,
    archivedAt: DateTime.utc(2026, 11, 30),
  ),
  makeSummary(
    id: 'deck-arch-2',
    name: 'Теория вероятностей',
    totalCards: 33,
    newCards: 0,
    inProgressCards: 33,
    dueCards: 0,
    archivedAt: DateTime.utc(2026, 11, 20),
  ),
];

/// Карточки-фикстуры для сессий и режимов.
List<domain.Card> auditCards({
  int count = 9,
  String frontPrefix = 'Вопрос',
  String backPrefix = 'Ответ',
}) {
  return <domain.Card>[
    for (int index = 1; index <= count; index++)
      makeCard(
        id: '$index',
        deckId: 'deck-1',
        front: '$frontPrefix $index',
        back: '$backPrefix $index',
        state: domain.CardState.review,
        due: DateTime.utc(2025, 1, 1).add(Duration(minutes: index)),
        createdAt: DateTime.utc(2025, 1, 1),
      ),
  ];
}

/// Одна карточка с кастомными текстами (для длинных ответов, формул, картинок).
domain.Card auditCardWith({
  String id = '1',
  required String front,
  required String back,
  List<String> questionMedia = const <String>[],
  List<String> answerMedia = const <String>[],
  String? hint,
  String? sourceExcerpt,
  List<String> tags = const <String>[],
}) {
  return makeCard(
    id: id,
    deckId: 'deck-1',
    front: front,
    back: back,
    hint: hint,
    state: domain.CardState.review,
    due: DateTime.utc(2025, 1, 1).add(Duration(minutes: int.parse(id))),
    createdAt: DateTime.utc(2025, 1, 1),
    questionMediaIds: questionMedia,
    answerMediaIds: answerMedia,
    sourceExcerpt: sourceExcerpt,
    tags: tags,
  );
}

/// Устанавливает логический размер, DPR и системный масштаб текста.
void setView(
  WidgetTester tester, {
  required Size logicalSize,
  double textScale = 1,
  double? dpr,
}) {
  final double pixelRatio = dpr ?? (logicalSize.width >= 1000 ? 1 : 2);
  tester.view.physicalSize = logicalSize * pixelRatio;
  tester.view.devicePixelRatio = pixelRatio;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.view.reset);
}

/// Снимает всё дерево приложения в `<категория>/<имя>.png`.
Future<void> shoot(WidgetTester tester, String category, String name) async {
  final Directory dir = Directory('$shotRoot/$category');
  dir.createSync(recursive: true);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$shotRoot/$category/$name.png'),
  );
}

/// Короткая пауза для анимаций, без `pumpAndSettle` у таймеров.
Future<void> settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}
