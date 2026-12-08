// CF-22: вертикальное позиционирование короткого содержимого Classic.
//
// Harness аудита: не входит в CI, `lib/` не трогает. Снимает реальные
// Flutter-рендеры и печатает измеренную геометрию (верхний/нижний зазор
// содержимого внутри области прокрутки), чтобы сравнить «до» и «после».
//
// Фаза задаётся переменной окружения (по умолчанию `after`):
//
//   $env:CF22_PHASE='before'
//   fvm flutter test tool/screenshots/cf22_stage_test.dart --no-pub \
//       --update-goldens
//
// PNG: `Redesign/audit/fixes/wave3/evidence/cf22/<phase>/`.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/ui/cards/content/card_content_view.dart';
import 'package:tezo/ui/review/classic/classic_study_card.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

/// Фаза прогона: `before` (baseline до CF-22) или `after`.
final String _phase = Platform.environment['CF22_PHASE'] ?? 'after';

final String _shotDir =
    '../../Redesign/audit/fixes/wave3/evidence/cf22/$_phase';

const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

late Uint8List _portrait;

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

/// Шрифты KaTeX: без них формулы в golden — квадраты Ahem.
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

domain.Card _card({
  required String id,
  required String front,
  required String back,
  domain.CardType cardType = domain.CardType.basic,
  List<String> questionMedia = const <String>[],
  List<String> answerMedia = const <String>[],
}) {
  return makeCard(
    id: id,
    deckId: 'deck-1',
    front: front,
    back: back,
    cardType: cardType,
    state: domain.CardState.review,
    due: DateTime.utc(2025, 1, 1).add(Duration(minutes: int.parse(id))),
    questionMediaIds: questionMedia,
    answerMediaIds: answerMedia,
    createdAt: DateTime.utc(2025, 1, 1),
  );
}

List<DeckSummary> _summaries() => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: 9,
    inProgressCards: 9,
    dueCards: 9,
  ),
];

const String _shortFront = 'Что такое митохондрия?';
const String _shortBack =
    'Органелла, в которой происходит клеточное дыхание и синтез АТФ.';

final String _longFront = <String>[
  'Почему при симметричной нагрузке трёхфазной цепи ток в нейтральном проводе '
      'равен нулю? Объясните, как связаны фазные напряжения и токи, что '
      'происходит при несимметричной нагрузке и почему предохранитель в '
      'нейтральном проводе не устанавливают.',
  'Опишите векторную диаграмму и укажите, какие величины остаются '
      'неизменными при изменении режима.',
].join('\n\n');

final String _longBack = <String>[
  'При симметричной нагрузке фазные токи равны по действующему значению и '
      'сдвинуты друг относительно друга на 120 градусов. Векторная сумма трёх '
      'таких токов равна нулю, поэтому в нейтральном проводе ток отсутствует.',
  'Это позволяет выполнять нейтральный провод без изоляции в сетях с '
      'глухозаземлённой нейтралью и снижает потери. При несимметричной нагрузке '
      'равенство нарушается: появляется ток несимметрии, который протекает по '
      'нейтральному проводу.',
  'Поэтому предохранитель в нейтральном проводе не устанавливают — его '
      'перегорание привело бы к опасному смещению нейтрали и перенапряжению на '
      'менее загруженных фазах.',
].join('\n\n');

/// Сценарий съёмки/замера.
class _Scenario {
  const _Scenario({
    required this.name,
    required this.size,
    this.textScale = 1,
    this.dpr = 2,
    required this.card,
    this.reveal = false,
    this.practice = false,
    this.waitForImages = false,
  });

  final String name;
  final Size size;
  final double textScale;
  final double dpr;
  final domain.Card card;
  final bool reveal;
  final bool practice;
  final bool waitForImages;

  String get tag =>
      '${size.width.toInt()}x${size.height.toInt()}'
      '@${(textScale * 100).round()}';
}

/// Измеренная геометрия сцены.
String _measure(WidgetTester tester) {
  final Finder card = find.byKey(const ValueKey<String>('review-card'));
  if (card.evaluate().isEmpty) return 'card=absent';
  final Rect cardRect = tester.getRect(card);
  final Finder body = find.descendant(
    of: card,
    matching: find.byType(ClassicScrollBody),
  );
  if (body.evaluate().isEmpty) return 'body=absent card=${_f(cardRect.height)}';
  final Rect bodyRect = tester.getRect(body);
  final Finder contents = find.descendant(
    of: body,
    matching: find.byType(CardContentView),
  );
  String gaps = 'top=absent content=absent bottom=absent';
  if (contents.evaluate().isNotEmpty) {
    final Rect first = tester.getRect(contents.first);
    final Rect last = tester.getRect(contents.last);
    gaps =
        'top=${_f(first.top - bodyRect.top)} '
        'content=${_f(last.bottom - first.top)} '
        'bottom=${_f(bodyRect.bottom - last.bottom)}';
  }
  final ClassicScrollBody widget = tester.widget<ClassicScrollBody>(body);
  double maxScroll = -1;
  if (widget.controller.hasClients) {
    maxScroll = widget.controller.position.maxScrollExtent;
  }
  final Finder dock = find.byKey(const ValueKey<String>('review-dock'));
  final String dockGap = dock.evaluate().isEmpty
      ? 'dock=absent'
      : 'dockGap=${_f(tester.getRect(dock).top - cardRect.bottom)}';
  return 'card=${_f(cardRect.height)} body=${_f(bodyRect.height)} $gaps '
      'maxScroll=${_f(maxScroll)} $dockGap';
}

String _f(double value) =>
    value.isFinite ? value.toStringAsFixed(1) : (value > 0 ? 'inf' : '-inf');

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
  });

  Future<void> pump(WidgetTester tester, _Scenario scenario) async {
    final Size size = scenario.size;
    tester.view.physicalSize = size * scenario.dpr;
    tester.view.devicePixelRatio = scenario.dpr;
    tester.platformDispatcher.textScaleFactorTestValue = scenario.textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final Map<String, Uint8List> bytes = <String, Uint8List>{
      'media-portrait': _portrait,
    };
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: _summaries()),
          cardRepository: FakeCardRepository(
            cards: <domain.Card>[
              scenario.card,
              for (int i = 1; i <= 8; i++)
                _card(
                  id: '9$i',
                  front: 'Контрольный вопрос $i',
                  back: 'Контрольный ответ $i',
                ),
            ],
          ),
          reviewRepository: FakeReviewRepository()
            ..previousCard = scenario.card,
          cardMediaRepository: FakeCardMediaRepository(
            bytesById: bytes,
            metadataById: const <String, MediaMetadata>{
              'media-portrait': MediaMetadata(
                provider: 'file',
                kind: GeneratedCardImageKind.diagram,
              ),
            },
          ),
        ),
        initialLocation: scenario.practice
            ? '/decks/deck-1/practice'
            : '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
    if (scenario.waitForImages) {
      final BuildContext context = tester.element(find.byType(Scaffold).first);
      await tester.runAsync(
        () => precacheImage(MemoryImage(_portrait), context),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (scenario.reveal) {
      final Finder tapTarget = scenario.practice
          ? find.byKey(const ValueKey<String>('practice-card'))
          : find.byKey(const ValueKey<String>('review-card'));
      await tester.tap(tapTarget);
      await tester.pumpAndSettle();
    }
    if (scenario.waitForImages && scenario.reveal) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  final domain.Card short = _card(
    id: '1',
    front: _shortFront,
    back: _shortBack,
  );
  final domain.Card long = _card(id: '2', front: _longFront, back: _longBack);
  final domain.Card image = _card(
    id: '3',
    front: 'Что обозначено цифрой 10 на схеме?',
    back: 'Ядро клетки.',
    questionMedia: const <String>['media-portrait'],
  );
  final domain.Card latex = _card(
    id: '4',
    front: r'Чему равна энергия покоя частицы? $E_0 = mc^2$',
    back: r'$E_0 = mc^2$, где $m$ — масса покоя, $c$ — скорость света.',
  );
  final domain.Card cloze = _card(
    id: '5',
    front: 'Столица России — {{Москва}}.',
    back: 'Город федерального значения.',
    cardType: domain.CardType.cloze,
  );

  const Size phone360 = Size(360, 800);
  const Size phone390 = Size(390, 844);
  const Size phone430 = Size(430, 932);
  const Size desktop800 = Size(800, 600);
  const Size desktop1280 = Size(1280, 800);

  final List<_Scenario> scenarios = <_Scenario>[
    _Scenario(name: 'short_question', size: phone390, card: short),
    _Scenario(name: 'short_answer', size: phone390, card: short, reveal: true),
    _Scenario(name: 'long_question', size: phone390, card: long),
    _Scenario(name: 'long_answer', size: phone390, card: long, reveal: true),
    _Scenario(
      name: 'image_question',
      size: phone390,
      card: image,
      waitForImages: true,
    ),
    _Scenario(
      name: 'image_answer',
      size: phone390,
      card: image,
      reveal: true,
      waitForImages: true,
    ),
    _Scenario(name: 'latex_question', size: phone390, card: latex),
    _Scenario(name: 'latex_answer', size: phone390, card: latex, reveal: true),
    _Scenario(name: 'cloze_question', size: phone390, card: cloze),
    _Scenario(name: 'cloze_answer', size: phone390, card: cloze, reveal: true),
    _Scenario(name: 'short_question_p360_100', size: phone360, card: short),
    _Scenario(
      name: 'short_question_p360_130',
      size: phone360,
      textScale: 1.3,
      card: short,
    ),
    _Scenario(
      name: 'short_question_p360_150',
      size: phone360,
      textScale: 1.5,
      card: short,
    ),
    _Scenario(
      name: 'short_answer_p360_150',
      size: phone360,
      textScale: 1.5,
      card: short,
      reveal: true,
    ),
    _Scenario(name: 'short_question_p430', size: phone430, card: short),
    _Scenario(
      name: 'short_question_800x600',
      size: desktop800,
      dpr: 1,
      card: short,
    ),
    _Scenario(
      name: 'short_question_1280x800',
      size: desktop1280,
      dpr: 1,
      card: short,
    ),
    _Scenario(
      name: 'practice_short_question_p390',
      size: phone390,
      card: short,
      practice: true,
    ),
    _Scenario(
      name: 'practice_short_question_p360_150',
      size: phone360,
      textScale: 1.5,
      card: short,
      practice: true,
    ),
    _Scenario(
      name: 'practice_short_answer_p360_150',
      size: phone360,
      textScale: 1.5,
      card: short,
      reveal: true,
      practice: true,
    ),
  ];

  for (final _Scenario scenario in scenarios) {
    testWidgets('CF22 ${scenario.name} ${scenario.tag}', (
      WidgetTester tester,
    ) async {
      await pump(tester, scenario);
      final Object? exception = tester.takeException();
      debugPrint(
        'GEO|$_phase|${scenario.name}|${scenario.tag}|'
        '${_measure(tester)}|exception=${exception ?? 'none'}',
      );
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('$_shotDir/${scenario.name}__${scenario.tag}.png'),
      );
    });
  }
}
