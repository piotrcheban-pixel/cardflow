// REDESIGN-10: реальные Flutter-рендеры реализованного C+ / Visual Feed.
//
// Только приёмка: harness не входит в CI.
//
//   fvm flutter test tool/screenshots/feed_redesign_test.dart --no-pub \
//       --update-goldens
//
// PNG: `Redesign/implementation/feed/screenshots/`.
@Tags(<String>['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _shotDir = '../../Redesign/implementation/feed/screenshots';
const String _assetDir = 'build/windows/x64/runner/Debug/data/flutter_assets';

late Uint8List _portrait;
late Uint8List _landscape;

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
  domain.CardType type = domain.CardType.basic,
  List<String> questionMedia = const <String>[],
  List<String> answerMedia = const <String>[],
}) {
  return makeCard(
    id: id,
    deckId: 'deck-1',
    front: front,
    back: back,
    cardType: type,
    state: domain.CardState.review,
    due: DateTime.utc(2025, 1, 1),
    questionMediaIds: questionMedia,
    answerMediaIds: answerMedia,
    createdAt: DateTime.utc(2025, 1, 1),
  );
}

List<domain.Card> _session(domain.Card card, {int count = 9}) {
  return <domain.Card>[
    card,
    for (int i = 1; i < count; i++)
      _card(
        id: '9$i',
        front: 'Контрольный вопрос $i',
        back: 'Контрольный ответ $i',
      ),
  ];
}

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
    _landscape = File('journal/iteration-7.14/images/biology/06.jpg')
        .readAsBytesSync();
  });

  Future<void> pumpFeed(
    WidgetTester tester, {
    required Size logicalSize,
    required List<domain.Card> cards,
    double dpr = 2,
    double textScale = 1,
    bool reveal = false,
    bool waitForImages = false,
    Completer<void>? loadGate,
    Object? loadError,
    Map<String, Uint8List>? media,
  }) async {
    tester.view.physicalSize = logicalSize * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(tester.view.reset);
    final Map<String, Uint8List> bytes =
        media ??
        <String, Uint8List>{
          'media-portrait': _portrait,
          'media-landscape': _landscape,
        };
    final FakeCardRepository cardRepository = FakeCardRepository(cards: cards);
    if (loadGate != null) cardRepository.cardsByDeckGate = loadGate;
    if (loadError != null) cardRepository.cardsByDeckError = loadError;
    await tester.pumpWidget(
      appWithRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Биология клетки',
                totalCards: cards.length,
                inProgressCards: cards.length,
                dueCards: cards.length,
              ),
            ],
          ),
          cardRepository: cardRepository,
          reviewRepository: FakeReviewRepository(),
          cardMediaRepository: FakeCardMediaRepository(
            bytesById: bytes,
            metadataById: const <String, MediaMetadata>{
              'media-portrait': MediaMetadata(
                provider: 'file',
                kind: GeneratedCardImageKind.diagram,
              ),
              'media-landscape': MediaMetadata(
                provider: 'file',
                kind: GeneratedCardImageKind.photo,
              ),
            },
          ),
        ),
        routes: decksRoutes(),
        initialLocation: '/decks/deck-1/feed',
      ),
    );
    if (loadError != null) {
      await tester.pumpAndSettle();
      return;
    }
    if (loadGate != null) {
      await tester.pump(const Duration(milliseconds: 120));
      return;
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
    if (waitForImages) {
      final BuildContext context = tester.element(find.byType(Scaffold).first);
      for (final Uint8List data in bytes.values) {
        await tester.runAsync(() => precacheImage(MemoryImage(data), context));
      }
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 900)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (reveal) {
      await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 360));
      await tester.pumpAndSettle();
      if (waitForImages) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 900)),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('$_shotDir/$name.png'),
    );
  }

  Finder pageView() => find.byKey(const ValueKey<String>('feed-page-view'));

  Future<void> swipe(WidgetTester tester, {int times = 1}) async {
    for (int i = 0; i < times; i++) {
      await tester.fling(pageView(), const Offset(0, -420), 1400);
      await tester.pumpAndSettle();
    }
  }

  const Size phone360 = Size(360, 800);
  const Size phone390 = Size(390, 844);
  const Size phone430 = Size(430, 932);
  const Size desktop = Size(1280, 800);

  final domain.Card short = _card(
    id: '0',
    front: 'Что такое митохондрия?',
    back: 'Органелла, в которой происходит клеточное дыхание и синтез АТФ.',
  );
  final domain.Card image = _card(
    id: '0',
    front: 'Что обозначено цифрой 10 на схеме?',
    back:
        'Ядро клетки — структура, в которой хранится наследственная '
        'информация и созревают рибосомные субъединицы.',
    questionMedia: const <String>['media-portrait'],
  );
  final domain.Card answerImage = _card(
    id: '0',
    front: 'Как выглядит митохондрия на электронной микрофотографии?',
    back: 'На снимке видны кристы — складки внутренней мембраны.',
    answerMedia: const <String>['media-portrait'],
  );
  final domain.Card landscape = _card(
    id: '0',
    front: 'Что показывает микрофотография ткани?',
    back: 'Поперечный срез: видны волокна и межклеточное вещество.',
    questionMedia: const <String>['media-landscape'],
  );
  final domain.Card multiple = _card(
    id: '0',
    front: 'Сопоставьте структуры на двух схемах.',
    back: 'Слева — животная клетка, справа — растительная.',
    questionMedia: const <String>['media-portrait', 'media-landscape'],
  );
  final domain.Card longText = _card(
    id: '0',
    front:
        'Почему при симметричной нагрузке трёхфазной цепи ток в '
        'нейтральном проводе равен нулю?',
    back:
        'При симметричной нагрузке фазные токи равны по действующему значению '
        'и сдвинуты друг относительно друга на 120 градусов. Векторная сумма '
        'трёх таких токов равна нулю, поэтому в нейтральном проводе ток '
        'отсутствует. Это позволяет выполнять нейтральный провод без изоляции '
        'в сетях с глухозаземлённой нейтралью и снижает потери. При '
        'несимметричной нагрузке равенство нарушается: появляется ток '
        'несимметрии, который протекает по нейтральному проводу. Поэтому '
        'предохранитель в нейтральном проводе не устанавливают — его '
        'перегорание привело бы к опасному смещению нейтрали и '
        'перенапряжению на менее загруженных фазах.',
  );
  final domain.Card formula = _card(
    id: '0',
    front: 'Чему равна энергия покоя частицы? Запишите формулу.',
    back: r'$E_0 = mc^2$, где $m$ — масса покоя, $c$ — скорость света.',
  );
  final domain.Card cloze = _card(
    id: '0',
    front: 'Столица Франции — {{Париж}}, а река — {{Сена}}.',
    back: 'Париж, Сена.',
    type: domain.CardType.cloze,
  );

  testWidgets('390×844: вопрос', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone390, cards: _session(short));
    await shoot(tester, '390x844_question');
  });

  testWidgets('390×844: ответ', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short),
      reveal: true,
    );
    await shoot(tester, '390x844_answer');
  });

  testWidgets('390×844: вопрос с изображением', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(image),
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_question');
  });

  testWidgets('390×844: ответ с изображением', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(answerImage),
      reveal: true,
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_answer');
  });

  testWidgets('390×844: горизонтальное изображение', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(landscape),
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_landscape');
  });

  testWidgets('390×844: несколько изображений', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(multiple),
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_multiple');
  });

  testWidgets('390×844: длинный текст', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(longText),
      reveal: true,
    );
    await shoot(tester, '390x844_long_text');
  });

  testWidgets('390×844: формула', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(formula),
      reveal: true,
    );
    await shoot(tester, '390x844_formula');
  });

  testWidgets('390×844: cloze', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone390, cards: _session(cloze));
    await shoot(tester, '390x844_cloze');
  });

  testWidgets('390×844: переход между карточками', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone390, cards: _session(short));
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(pageView()),
    );
    await tester.pump();
    await gesture.moveBy(const Offset(0, -120));
    await tester.pump(const Duration(milliseconds: 40));
    await gesture.moveBy(const Offset(0, -100));
    await tester.pump(const Duration(milliseconds: 40));
    await shoot(tester, '390x844_transition');
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('390×844: середина переворота', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(image),
      waitForImages: true,
    );
    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 160));
    await shoot(tester, '390x844_flip_mid');
  });

  testWidgets('390×844: конец ленты', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short, count: 3),
    );
    await swipe(tester, times: 3);
    await shoot(tester, '390x844_end');
  });

  testWidgets('390×844: загрузка', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short),
      loadGate: Completer<void>(),
    );
    await shoot(tester, '390x844_loading');
  });

  testWidgets('390×844: ошибка', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short),
      loadError: StateError('boom'),
    );
    await shoot(tester, '390x844_error');
  });

  testWidgets('390×844: пустая лента', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone390, cards: const <domain.Card>[]);
    await shoot(tester, '390x844_empty');
  });

  testWidgets('360×800: вопрос', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone360, cards: _session(short));
    await shoot(tester, '360x800_question');
  });

  testWidgets('360×800: кегль 150 %', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone360,
      cards: _session(short),
      textScale: 1.5,
    );
    await shoot(tester, '360x800_text150_question');
  });

  testWidgets('430×932: вопрос с изображением', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone430,
      cards: _session(image),
      waitForImages: true,
    );
    await shoot(tester, '430x932_image_question');
  });

  testWidgets('1280×800: изображение, десктоп', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: desktop,
      cards: _session(image),
      dpr: 1,
      waitForImages: true,
    );
    await shoot(tester, '1280x800_image');
  });

  testWidgets('1280×800: вопрос, десктоп', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: desktop,
      cards: _session(short),
      dpr: 1,
    );
    await shoot(tester, '1280x800_question');
  });
}
