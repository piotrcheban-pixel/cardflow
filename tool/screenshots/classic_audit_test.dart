// REDESIGN-07, этап A: реальные скриншоты текущей «Классики».
//
// Только аудит: harness не меняет `lib/` и не входит в CI.
//
//   fvm flutter test tool/screenshots/classic_audit_test.dart --no-pub \
//       --update-goldens
//
// PNG: `Redesign/screens/classic/current/` (DPR 2 на телефонах, 1 на десктопе).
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

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

const String _shotDir = '../../Redesign/screens/classic/after';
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
  List<String> questionMedia = const <String>[],
  List<String> answerMedia = const <String>[],
  String? sourceExcerpt,
}) {
  return makeCard(
    id: id,
    deckId: 'deck-1',
    front: front,
    back: back,
    state: domain.CardState.review,
    due: DateTime.utc(2025, 1, 1).add(Duration(minutes: int.parse(id))),
    questionMediaIds: questionMedia,
    answerMediaIds: answerMedia,
    sourceExcerpt: sourceExcerpt,
    createdAt: DateTime.utc(2025, 1, 1),
  );
}

/// Первая карточка — целевая, остальные создают правдоподобный прогресс
/// «1 / 9» и не показываются на снимке.
List<domain.Card> _session(domain.Card card) {
  return <domain.Card>[
    card,
    for (int i = 1; i <= 8; i++)
      _card(
        id: '9$i',
        front: 'Контрольный вопрос $i',
        back: 'Контрольный ответ $i',
      ),
  ];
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

void main() {
  setUpAll(() async {
    Directory(_shotDir).createSync(recursive: true);
    await _loadFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
    _landscape = File('journal/iteration-7.14/images/biology/06.jpg')
        .readAsBytesSync();
  });

  Future<void> pumpSession(
    WidgetTester tester, {
    required Size logicalSize,
    required domain.Card card,
    double dpr = 2,
    double textScale = 1,
    bool reveal = false,
    bool waitForImages = false,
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
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(summaries: _summaries()),
          cardRepository: FakeCardRepository(cards: _session(card)),
          reviewRepository: FakeReviewRepository()..previousCard = card,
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
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
    if (waitForImages) {
      final BuildContext context = tester.element(find.byType(Scaffold).first);
      for (final Uint8List data in bytes.values) {
        await tester.runAsync(() => precacheImage(MemoryImage(data), context));
      }
      await tester.pumpAndSettle();
      // Декодирование нескольких Image.memory идёт через image stream; одного
      // pumpAndSettle недостаточно, поэтому даём кадру декодирования время.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 600)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (reveal) {
      await tester.tap(find.byKey(const ValueKey<String>('review-card')));
      await tester.pumpAndSettle();
      if (waitForImages) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 600)),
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

  const Size phone360 = Size(360, 800);
  const Size phone390 = Size(390, 844);
  const Size phone430 = Size(430, 932);

  final domain.Card short = _card(
    id: '1',
    front: 'Что такое митохондрия?',
    back: 'Органелла, в которой происходит клеточное дыхание и синтез АТФ.',
  );

  testWidgets('360×800: вопрос', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone360, card: short);
    await shoot(tester, '360x800_question');
  });

  testWidgets('360×800: ответ и оценки', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone360, card: short, reveal: true);
    await shoot(tester, '360x800_answer');
  });

  testWidgets('390×844: вопрос', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone390, card: short);
    await shoot(tester, '390x844_question');
  });

  testWidgets('390×844: ответ и оценки', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone390, card: short, reveal: true);
    await shoot(tester, '390x844_answer');
  });

  testWidgets('430×932: вопрос', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone430, card: short);
    await shoot(tester, '430x932_question');
  });

  testWidgets('430×932: ответ и оценки', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone430, card: short, reveal: true);
    await shoot(tester, '430x932_answer');
  });

  testWidgets('390×844: вертикальное изображение', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: 'Что обозначено цифрой 10 на схеме?',
      back: 'Ядро клетки.',
      questionMedia: const <String>['media-portrait'],
    );
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: card,
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_portrait');
  });

  testWidgets('390×844: изображение и ответ', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: 'Что обозначено цифрой 10 на схеме?',
      back:
          'Ядро клетки — структура, в которой хранится наследственная '
          'информация и происходит созревание рибосомных субъединиц.',
      questionMedia: const <String>['media-portrait'],
    );
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: card,
      reveal: true,
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_answer');
  });

  testWidgets('390×844: два изображения', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: 'Что объединяет эти изображения?',
      back: 'Клеточное строение живых организмов.',
      questionMedia: const <String>['media-portrait', 'media-landscape'],
    );
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: card,
      waitForImages: true,
    );
    await shoot(tester, '390x844_multiple_images');
  });

  testWidgets('390×844: только изображение', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: '',
      back: 'Митохондрия',
      questionMedia: const <String>['media-portrait'],
    );
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: card,
      waitForImages: true,
    );
    await shoot(tester, '390x844_image_only');
  });

  testWidgets('390×844: длинный ответ', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front:
          'Почему при симметричной нагрузке трёхфазной цепи ток в нейтральном '
          'проводе равен нулю?',
      back:
          'При симметричной нагрузке фазные токи равны по действующему '
          'значению и сдвинуты друг относительно друга на 120 градусов. '
          'Векторная сумма трёх таких токов равна нулю, поэтому в нейтральном '
          'проводе ток отсутствует. Это позволяет выполнять нейтральный провод '
          'без изоляции в сетях с глухозаземлённой нейтралью и снижает потери. '
          'При несимметричной нагрузке равенство нарушается: появляется ток '
          'несимметрии, который протекает по нейтральному проводу. Поэтому '
          'предохранитель в нейтральном проводе не устанавливают — его '
          'перегорание привело бы к опасному смещению нейтрали и перенапряжению '
          'на менее загруженных фазах.',
    );
    await pumpSession(tester, logicalSize: phone390, card: card, reveal: true);
    await shoot(tester, '390x844_long_answer');
  });

  testWidgets('390×844: формула', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: r'Чему равна энергия покоя частицы? Запишите формулу.',
      back: r'$E_0 = mc^2$, где $m$ — масса покоя, $c$ — скорость света.',
    );
    await pumpSession(tester, logicalSize: phone390, card: card, reveal: true);
    await shoot(tester, '390x844_formula');
  });

  testWidgets('390×844: кегль 130 %', (WidgetTester tester) async {
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: short,
      textScale: 1.3,
      reveal: true,
    );
    await shoot(tester, '390x844_text130_answer');
  });

  testWidgets('390×844: кегль 150 %', (WidgetTester tester) async {
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: short,
      textScale: 1.5,
      reveal: true,
    );
    await shoot(tester, '390x844_text150_answer');
  });

  testWidgets('360×800: длинный вопрос, кегль 150 %', (
    WidgetTester tester,
  ) async {
    final domain.Card card = _card(
      id: '1',
      front:
          'Какие преимущества и ограничения имеет метод интервального '
          'повторения с адаптивным планированием на основе модели памяти?',
      back:
          'Метод учитывает вероятность забывания и подбирает момент показа, '
          'сокращая число повторений при том же удержании.',
    );
    await pumpSession(
      tester,
      logicalSize: phone360,
      card: card,
      textScale: 1.5,
    );
    await shoot(tester, '360x800_text150_long_question');
  });

  testWidgets('1280×800: вопрос, десктоп', (WidgetTester tester) async {
    await pumpSession(
      tester,
      logicalSize: const Size(1280, 800),
      card: short,
      dpr: 1,
    );
    await shoot(tester, '1280x800_question');
  });

  testWidgets('1280×800: ответ, десктоп', (WidgetTester tester) async {
    await pumpSession(
      tester,
      logicalSize: const Size(1280, 800),
      card: short,
      dpr: 1,
      reveal: true,
    );
    await shoot(tester, '1280x800_answer');
  });

  testWidgets('1280×800: изображение, десктоп', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: 'Что обозначено цифрой 10 на схеме?',
      back: 'Ядро клетки.',
      questionMedia: const <String>['media-portrait'],
    );
    await pumpSession(
      tester,
      logicalSize: const Size(1280, 800),
      card: card,
      dpr: 1,
      waitForImages: true,
    );
    await shoot(tester, '1280x800_image');
  });

  testWidgets('390×844: малый экран с изображением, кегль 150 %', (
    WidgetTester tester,
  ) async {
    final domain.Card card = _card(
      id: '1',
      front: 'Что обозначено цифрой 10 на схеме?',
      back: 'Ядро клетки.',
      questionMedia: const <String>['media-portrait'],
    );
    await pumpSession(
      tester,
      logicalSize: phone390,
      card: card,
      textScale: 1.5,
      waitForImages: true,
    );
    await shoot(tester, '390x844_text150_image');
  });

  testWidgets('390×844: диалог выхода', (WidgetTester tester) async {
    await pumpSession(tester, logicalSize: phone390, card: short);
    await tester.tap(find.byKey(const ValueKey<String>('review-close')));
    await tester.pumpAndSettle();
    await shoot(tester, '390x844_exit_dialog');
  });

  testWidgets('390×844: sheet «Почему?»', (WidgetTester tester) async {
    final domain.Card card = _card(
      id: '1',
      front: 'Что такое митохондрия?',
      back: 'Органелла, синтезирующая АТФ.',
      sourceExcerpt:
          'Митохондрии — двумембранные органеллы, участвующие в клеточном '
          'дыхании. Источник: учебник, с. 42.',
    );
    await pumpSession(tester, logicalSize: phone390, card: card);
    await tester.tap(find.byKey(const ValueKey<String>('review-why')));
    await tester.pumpAndSettle();
    await shoot(tester, '390x844_why_sheet');
  });

  // Заготовка для проверки реального фото вместо схемы — сохраняет
  // сопоставимость с будущими концепциями.
}
