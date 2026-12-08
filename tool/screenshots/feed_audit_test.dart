// REDESIGN-09, этап A: реальные скриншоты текущего режима «Лента».
//
// Только аудит: harness не меняет `lib/`, `test/` и не входит в CI.
//
//   fvm flutter test tool/screenshots/feed_audit_test.dart --no-pub \
//       --update-goldens
//
// PNG: `Redesign/screens/feed/current/` (DPR 2 на телефонах, 1 на десктопе).
@Tags(<String>['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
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

const String _shotDir = '../../Redesign/screens/feed/current';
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
  String? latex,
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
    latex: latex,
  );
}

/// Правдоподобная колода: первая карточка — целевая, остальные создают
/// прогресс «1 / N» и не показываются на снимке.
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

List<DeckSummary> _summaries(int total) => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: total,
    inProgressCards: total,
    dueCards: total,
  ),
];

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
  }) async {
    tester.view.physicalSize = logicalSize * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.reset);
    final Map<String, Uint8List> bytes = <String, Uint8List>{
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
            summaries: _summaries(cards.length),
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
      // Скелетон загрузки: карточки ещё не пришли, settle не наступит.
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
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (reveal) {
      await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
      await tester.pumpAndSettle();
      if (waitForImages) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1600)),
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump(const Duration(milliseconds: 200));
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
      await tester.fling(pageView(), const Offset(0, -500), 1400);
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

  final domain.Card withImage = _card(
    id: '0',
    front: 'Что обозначено цифрой 10 на схеме?',
    back:
        'Ядро клетки — структура, в которой хранится наследственная '
        'информация и созревают рибосомные субъединицы.',
    questionMedia: const <String>['media-portrait'],
  );

  final domain.Card answerWithImage = _card(
    id: '0',
    front: 'Как выглядит митохондрия на электронной микрофотографии?',
    back: 'На снимке видны кристы — складки внутренней мембраны.',
    answerMedia: const <String>['media-portrait'],
  );

  final domain.Card longText = _card(
    id: '0',
    front:
        'Почему при симметричной нагрузке трёхфазной цепи ток в нейтральном '
        'проводе равен нулю?',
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
    front: r'Чему равна энергия покоя частицы? Запишите формулу.',
    back: r'$E_0 = mc^2$, где $m$ — масса покоя, $c$ — скорость света.',
  );

  final domain.Card cloze = _card(
    id: '0',
    front: 'Столица Франции — {{Париж}}, а река — {{Сена}}.',
    back: 'Париж, Сена.',
    cardType: domain.CardType.cloze,
  );

  // --- 360 × 800 -------------------------------------------------------------

  testWidgets('360×800: первая карточка, вопрос', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone360, cards: _session(short));
    await shoot(tester, '360x800_question');
  });

  testWidgets('360×800: ответ', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone360,
      cards: _session(short),
      reveal: true,
    );
    await shoot(tester, '360x800_answer');
  });

  testWidgets('360×800: карточка с изображением', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone360,
      cards: _session(withImage),
      waitForImages: true,
    );
    await shoot(tester, '360x800_image');
  });

  // --- 390 × 844 -------------------------------------------------------------

  testWidgets('390×844: первая карточка, вопрос', (WidgetTester tester) async {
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

  testWidgets('390×844: карточка с большим изображением', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(withImage),
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_question');
  });

  testWidgets('390×844: ответ с изображением', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(answerWithImage),
      reveal: true,
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_answer');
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

  testWidgets('390×844: cloze-карточка', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone390, cards: _session(cloze));
    await shoot(tester, '390x844_cloze');
  });

  testWidgets('390×844: следующая карточка после свайпа', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, logicalSize: phone390, cards: _session(short));
    await swipe(tester);
    await shoot(tester, '390x844_next_card');
  });

  testWidgets('390×844: карточка после нескольких свайпов', (
    WidgetTester tester,
  ) async {
    await pumpFeed(tester, logicalSize: phone390, cards: _session(short));
    await swipe(tester, times: 3);
    await shoot(tester, '390x844_after_swipes');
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

  testWidgets('390×844: ошибка загрузки', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short),
      loadError: StateError('boom: карточки недоступны'),
    );
    await shoot(tester, '390x844_error');
  });

  testWidgets('390×844: пустая колода', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone390, cards: const <domain.Card>[]);
    await shoot(tester, '390x844_empty');
  });

  testWidgets('390×844: середина переворота', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(withImage),
      waitForImages: true,
    );
    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    await shoot(tester, '390x844_flip_mid');
  });

  testWidgets('390×844: ответ сразу после переворота (декодирование фото)', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(withImage),
      waitForImages: true,
    );
    await tester.tap(find.byKey(const ValueKey<String>('feed-card-reveal')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await shoot(tester, '390x844_flip_answer_before_image');
  });

  testWidgets('390×844: кегль 130 %, ответ', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short),
      textScale: 1.3,
      reveal: true,
    );
    await shoot(tester, '390x844_text130_answer');
  });

  testWidgets('390×844: кегль 150 %, вопрос', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short),
      textScale: 1.5,
    );
    await shoot(tester, '390x844_text150_question');
  });

  testWidgets('390×844: кегль 150 %, изображение', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(withImage),
      textScale: 1.5,
      waitForImages: true,
    );
    await shoot(tester, '390x844_text150_image');
  });

  // --- 430 × 932 -------------------------------------------------------------

  testWidgets('430×932: вопрос', (WidgetTester tester) async {
    await pumpFeed(tester, logicalSize: phone430, cards: _session(short));
    await shoot(tester, '430x932_question');
  });

  testWidgets('430×932: ответ', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: phone430,
      cards: _session(short),
      reveal: true,
    );
    await shoot(tester, '430x932_answer');
  });

  // --- Desktop ---------------------------------------------------------------

  testWidgets('1280×800: вопрос, десктоп', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: desktop,
      cards: _session(short),
      dpr: 1,
    );
    await shoot(tester, '1280x800_question');
  });

  testWidgets('1280×800: ответ, десктоп', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: desktop,
      cards: _session(short),
      dpr: 1,
      reveal: true,
    );
    await shoot(tester, '1280x800_answer');
  });

  testWidgets('1280×800: изображение, десктоп', (WidgetTester tester) async {
    await pumpFeed(
      tester,
      logicalSize: desktop,
      cards: _session(withImage),
      dpr: 1,
      waitForImages: true,
    );
    await shoot(tester, '1280x800_image');
  });

  // --- Поведение (не скриншоты, а проверка дефектов) -------------------------

  testWidgets('probe: геометрия вопроса с изображением', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(withImage),
      waitForImages: true,
    );
    final Finder card = find.byKey(const ValueKey<String>('feed-card-0'));
    final Finder image = find.byKey(
      const ValueKey<String>('card-image-media-portrait'),
    );
    debugPrint('PROBE Q card rect: ${tester.getRect(card)}');
    debugPrint('PROBE Q image count: ${image.evaluate().length}');
    if (image.evaluate().isNotEmpty) {
      debugPrint('PROBE Q image rect: ${tester.getRect(image)}');
    }
  });

  testWidgets('probe: геометрия карточки и изображения ответа', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(answerWithImage),
      reveal: true,
      waitForImages: true,
    );
    final Finder card = find.byKey(const ValueKey<String>('feed-card-0'));
    final Finder image = find.byKey(
      const ValueKey<String>('card-image-media-portrait'),
    );
    debugPrint('PROBE card rect: ${tester.getRect(card)}');
    debugPrint('PROBE image count: ${image.evaluate().length}');
    if (image.evaluate().isNotEmpty) {
      debugPrint('PROBE image rect: ${tester.getRect(image)}');
    }
    debugPrint(
      'PROBE text count: ${find.text('На снимке видны кристы — складки '
      'внутренней мембраны.').evaluate().length}',
    );
  });

  testWidgets('свайп/колесо/мелкое движение: карточка не исчезает', (
    WidgetTester tester,
  ) async {
    await pumpFeed(
      tester,
      logicalSize: phone390,
      cards: _session(short, count: 6),
    );

    // Случайное небольшое движение пальца не переключает карточку.
    await tester.drag(pageView(), const Offset(0, -28));
    await tester.pumpAndSettle();
    expect(
      find.text('Что такое митохондрия?'),
      findsOneWidget,
      reason: 'мелкий drag не должен переключать страницу',
    );

    // Обычный свайп: сразу следующая карточка, без «докрутки».
    await swipe(tester);
    expect(find.text('Контрольный вопрос 1'), findsOneWidget);

    // Колесо мыши: одно событие — одна карточка, карточка не исчезает.
    final TestPointer pointer = TestPointer(1, PointerDeviceKind.mouse);
    final Offset center = tester.getCenter(pageView());
    await tester.sendEventToBinding(pointer.hover(center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pumpAndSettle();
    expect(find.text('Контрольный вопрос 2'), findsOneWidget);

    // Быстрые повторные свайпы не оставляют пустую страницу.
    await tester.fling(pageView(), const Offset(0, -500), 1600);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.fling(pageView(), const Offset(0, -500), 1600);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(Scaffold).first,
        matching: find.textContaining('Контрольный вопрос'),
      ),
      findsWidgets,
      reason: 'после быстрых свайпов видимая карточка обязана остаться',
    );
  });
}
