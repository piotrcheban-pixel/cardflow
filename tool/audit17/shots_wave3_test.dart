// REDESIGN-17 WAVE 3: реальные Flutter-рендеры Practice и Study-режимов.
//
//   $env:WAVE3_OUT='screenshots'; fvm flutter test tool/audit17/shots_wave3_test.dart \
//       --no-pub --update-goldens --tags golden
//
// PNG: Redesign/audit/fixes/wave3/screenshots/<mode>/. Только аудит; не входит
// в CI, не меняет `lib/`, `test/` и `pubspec.yaml`.
@Tags(<String>['golden'])
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';
import 'package:tezo/domain/study/true_false_question.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';
import '../audit14/support.dart';

const String _root = '../../Redesign/audit/fixes/wave3';

/// Короткая карточка: вопрос в две строки, длинный ответ.
const String _longAnswer =
    'Трёхфазная цепь — это совокупность трёх однофазных электрических цепей, '
    'в которых действуют три синусоидальные ЭДС одинаковой частоты и амплитуды, '
    'сдвинутые по фазе друг относительно друга на 120 градусов. Такая система '
    'ЭДС создаёт вращающееся магнитное поле, которое приводит во вращение ротор '
    'асинхронного двигателя. Соединение обмоток «звездой» или «треугольником» '
    'позволяет подключать двигатель к сети с разным линейным напряжением.';

/// Длинные русские слова для проверки переносов (CF-07).
const String _longWordsQuestion =
    'Что такое высокотемпературная сверхпроводимость и низкотемпературная '
    'электротехническая установка?';

late Uint8List _portrait;

/// Размер и системный масштаб одного рендера.
class _Case {
  const _Case(this.label, this.size, this.scale);

  final String label;
  final Size size;
  final double scale;

  bool get desktop => size.width >= 800;
}

/// Основная матрица: все три телефона на 100 %, крайние масштабы на 360 и 390,
/// низкое и широкое окно. Покрыты все размеры и все три масштаба задания.
const List<_Case> _fullCases = <_Case>[
  _Case('360x800_100', Size(360, 800), 1),
  _Case('360x800_130', Size(360, 800), 1.3),
  _Case('360x800_150', Size(360, 800), 1.5),
  _Case('390x844_100', Size(390, 844), 1),
  _Case('390x844_130', Size(390, 844), 1.3),
  _Case('390x844_150', Size(390, 844), 1.5),
  _Case('430x932_100', Size(430, 932), 1),
  _Case('800x600_100', Size(800, 600), 1),
  _Case('1280x800_100', Size(1280, 800), 1),
];

/// Дополнительные состояния: базовая ширина, крайний масштаб и десктоп.
const List<_Case> _reducedCases = <_Case>[
  _Case('360x800_150', Size(360, 800), 1.5),
  _Case('390x844_100', Size(390, 844), 1),
  _Case('800x600_100', Size(800, 600), 1),
  _Case('1280x800_100', Size(1280, 800), 1),
];

String get _outDir {
  final String? value = Platform.environment['WAVE3_OUT'];
  return value == null || value.isEmpty ? 'screenshots' : value;
}

Future<void> _shoot(
  WidgetTester tester,
  String mode,
  String name,
  _Case item,
) async {
  Object? error = tester.takeException();
  while (error != null) {
    debugPrint('SHOOT EXCEPTION [$mode/$name/${item.label}]: $error');
    error = tester.takeException();
  }
  final Directory dir = Directory('$_root/$_outDir/$mode');
  dir.createSync(recursive: true);
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('$_root/$_outDir/$mode/$name/${item.label}.png'),
  );
}

Future<void> _run(
  WidgetTester tester,
  String mode,
  String name,
  List<_Case> cases,
  Future<void> Function(WidgetTester tester, _Case item) scenario,
) async {
  for (final _Case item in cases) {
    setView(tester, logicalSize: item.size, textScale: item.scale);
    await scenario(tester, item);
    await _shoot(tester, mode, name, item);
    // Гасим одноразовые таймеры состояния (встряхивание «Пар», 450 мс).
    await tester.pump(const Duration(milliseconds: 600));
  }
  // Гасим таймеры экрана (у «Пар» периодический тикер) до проверки инвариантов.
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

// --- Фикстуры -------------------------------------------------------------

List<DeckSummary> _summaries(int total) => <DeckSummary>[
  makeSummary(
    id: 'deck-1',
    name: 'Биология клетки',
    totalCards: total,
    inProgressCards: total,
    dueCards: total,
  ),
];

domain.Card _textCard({String id = '1'}) => auditCardWith(
  id: id,
  front: 'Что такое трёхфазная цепь?',
  back: _longAnswer,
  sourceExcerpt:
      'Трёхфазная цепь — совокупность трёх однофазных цепей с ЭДС, сдвинутыми '
      'по фазе на 120 градусов.',
  tags: <String>['электротехника', 'цепи'],
);

domain.Card _longWordCard() => auditCardWith(
  id: '1',
  front: _longWordsQuestion,
  back:
      'Высокотемпературная сверхпроводимость — состояние материала с нулевым '
      'сопротивлением выше температуры кипения жидкого азота.',
);

domain.Card _imageCard() => auditCardWith(
  id: '1',
  front: 'Как называется структура, изображённая на схеме?',
  back: 'Митохондрия — органелла, синтезирующая АТФ.',
  questionMedia: const <String>['media-portrait'],
);

domain.Card _formulaCard() => auditCardWith(
  id: '1',
  front: 'Формула периода колебаний математического маятника',
  back: r'$T = 2\pi\sqrt{\dfrac{l}{g}}$',
);

List<domain.Card> _practiceCards({int count = 4}) => <domain.Card>[
  _textCard(),
  for (int index = 2; index <= count; index++)
    auditCardWith(
      id: '$index',
      front: 'Контрольный вопрос $index',
      back: 'Контрольный ответ $index',
    ),
];

/// Карточки Study-режимов: уникальные front/back, достаточно для дистракторов.
List<domain.Card> _modeCards(int count) => <domain.Card>[
  for (int index = 1; index <= count; index++)
    auditCardWith(
      id: '$index',
      front: 'Понятие $index',
      back: 'Определение $index',
    ),
];

/// Карточки «Ввода»: ответ одинаковый, чтобы точный ввод не зависел от очереди.
List<domain.Card> _typingCards(int count) => <domain.Card>[
  for (int index = 1; index <= count; index++)
    auditCardWith(id: '$index', front: 'Понятие $index', back: 'Определение'),
];

List<Override> _practiceOverrides(
  List<domain.Card> cards, {
  bool withMedia = false,
}) => decksOverrides(
  deckRepository: FakeDeckRepository(summaries: _summaries(cards.length)),
  cardRepository: FakeCardRepository(cards: cards),
  practiceRepository: FakePracticeRepository(),
  cardMediaRepository: withMedia
      ? FakeCardMediaRepository(
          bytesById: <String, Uint8List>{'media-portrait': _portrait},
          metadataById: const <String, MediaMetadata>{
            'media-portrait': MediaMetadata(
              provider: 'file',
              kind: GeneratedCardImageKind.photo,
            ),
          },
        )
      : null,
);

List<Override> _practiceErrorOverrides() {
  final FakeCardRepository repository = FakeCardRepository()
    ..cardsByDeckError = StateError('boom: колода недоступна');
  return decksOverrides(
    deckRepository: FakeDeckRepository(summaries: _summaries(0)),
    cardRepository: repository,
  );
}

List<Override> _studyOverrides(
  List<domain.Card> cards, {
  Map<String, Uint8List>? mediaBytes,
}) {
  final FakeReviewRepository reviews = FakeReviewRepository();
  if (cards.isNotEmpty) reviews.previousCard = cards.first;
  return decksOverrides(
    deckRepository: FakeDeckRepository(summaries: _summaries(cards.length)),
    cardRepository: FakeCardRepository(cards: cards),
    reviewRepository: reviews,
    practiceRepository: FakePracticeRepository(),
    // «Лучшее время» на скриншотах Match — реальное состояние экрана.
    matchBestStore: FakeMatchBestStore(
      bestByDeck: <String, int>{'deck-1': 5000},
    ),
    cardMediaRepository: FakeCardMediaRepository(
      bytesById: mediaBytes ?? <String, Uint8List>{'media-portrait': _portrait},
      metadataById: const <String, MediaMetadata>{
        'media-portrait': MediaMetadata(
          provider: 'file',
          kind: GeneratedCardImageKind.photo,
        ),
      },
    ),
  );
}

Widget _route(String location, List<Override> overrides) =>
    appWithAppRouter(overrides: overrides, initialLocation: location);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
}

/// Пара индексов плиток «Пар» для первого совпадения (seed 0, как на экране).
class _TileInfo {
  const _TileInfo(this.index, this.cardId, this.front);

  final int index;
  final String cardId;
  final bool front;
}

/// Построенные (видимые) плитки сетки: GridView ленив, вне экрана их нет.
List<_TileInfo> _builtTiles(WidgetTester tester) {
  final RegExp tileKey = RegExp(r'^match-tile-\d+$');
  final Finder finder = find.byWidgetPredicate((Widget widget) {
    final Key? key = widget.key;
    return key is ValueKey<String> && tileKey.hasMatch(key.value);
  });
  final List<_TileInfo> tiles = <_TileInfo>[];
  for (final Element element in finder.evaluate()) {
    final ValueKey<String> key = element.widget.key! as ValueKey<String>;
    final int index = int.parse(key.value.substring('match-tile-'.length));
    final String text = _plainText(
      tester,
      find.byKey(key),
    ).replaceAll('\n', ' ').trim();
    final RegExpMatch? match = RegExp(r'^(Понятие|Определение) (\d+)$')
        .firstMatch(text);
    if (match == null) continue;
    tiles.add(_TileInfo(index, match.group(2)!, match.group(1) == 'Понятие'));
  }
  tiles.sort((_TileInfo a, _TileInfo b) => a.index.compareTo(b.index));
  return tiles;
}

/// Ищет пару среди видимых плиток; при необходимости прокручивает сетку.
Future<({int first, int second})> _findPair(
  WidgetTester tester, {
  required bool sameCard,
}) async {
  for (int attempt = 0; attempt < 5; attempt++) {
    final List<_TileInfo> tiles = _builtTiles(tester);
    for (int i = 0; i < tiles.length; i++) {
      for (int j = i + 1; j < tiles.length; j++) {
        final _TileInfo a = tiles[i];
        final _TileInfo b = tiles[j];
        final bool match = a.cardId == b.cardId && a.front != b.front;
        if (match == sameCard) {
          return (first: a.index, second: b.index);
        }
      }
    }
    await tester.drag(find.byType(GridView), const Offset(0, -260));
    await tester.pump();
  }
  throw StateError('Пара плиток не найдена');
}

Future<void> _tapTile(WidgetTester tester, int index) async {
  final Finder finder = find.byKey(ValueKey<String>('match-tile-$index'));
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pump();
}

/// Находит и открывает [count] совпадающих пар (для статистики/завершения).
Future<void> _matchPairs(WidgetTester tester, int count) async {
  for (int i = 0; i < count; i++) {
    final ({int first, int second}) pair = await _findPair(
      tester,
      sameCard: true,
    );
    await _tapTile(tester, pair.first);
    await _tapTile(tester, pair.second);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 30));
  }
}

/// Идентификатор карточки из ключа вида `<prefix><id>`.
String _cardIdFromKey(WidgetTester tester, String prefix) {
  final Finder finder = find.byWidgetPredicate((Widget widget) {
    final Key? key = widget.key;
    return key is ValueKey<String> && key.value.startsWith(prefix);
  });
  final Iterable<Element> elements = finder.evaluate();
  if (elements.isEmpty) {
    throw StateError('Ключ с префиксом $prefix не найден');
  }
  final ValueKey<String> key = elements.first.widget.key! as ValueKey<String>;
  return key.value.substring(prefix.length);
}

/// Текст под элементом (Text/Text.rich).
String _plainText(WidgetTester tester, Finder root) =>
    plainTextUnder(tester, root);

Future<void> _revealPractice(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('practice-reveal')));
  await tester.pumpAndSettle();
}

Future<void> _ratePractice(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey<String>('review-rating-good')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await loadAuditFonts();
    _portrait = File('journal/iteration-7.14/images/biology/02.png')
        .readAsBytesSync();
  });

  // --- Practice -----------------------------------------------------------

  testWidgets('practice question', (WidgetTester tester) async {
    await _run(tester, 'practice', 'question', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/practice', _practiceOverrides(_practiceCards())),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('practice answer', (WidgetTester tester) async {
    await _run(tester, 'practice', 'answer', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/practice', _practiceOverrides(_practiceCards())),
      );
      await tester.pumpAndSettle();
      await _revealPractice(tester);
    });
  });

  testWidgets('practice progress', (WidgetTester tester) async {
    await _run(tester, 'practice', 'progress', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/practice', _practiceOverrides(_practiceCards())),
      );
      await tester.pumpAndSettle();
      await _revealPractice(tester);
      await _ratePractice(tester);
    });
  });

  testWidgets('practice completion', (WidgetTester tester) async {
    await _run(tester, 'practice', 'completion', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/practice',
          _practiceOverrides(_practiceCards(count: 2)),
        ),
      );
      await tester.pumpAndSettle();
      for (int index = 0; index < 2; index++) {
        await _revealPractice(tester);
        await _ratePractice(tester);
      }
    });
  });

  testWidgets('practice long words 150 %', (WidgetTester tester) async {
    await _run(tester, 'practice', 'long_words', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/practice',
          _practiceOverrides(<domain.Card>[_longWordCard()]),
        ),
      );
      await tester.pumpAndSettle();
      await _revealPractice(tester);
    });
  });

  testWidgets('practice image', (WidgetTester tester) async {
    await _run(tester, 'practice', 'image', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/practice',
          _practiceOverrides(<domain.Card>[_imageCard()], withMedia: true),
        ),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('practice formula answer', (WidgetTester tester) async {
    await _run(tester, 'practice', 'formula_answer', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/practice',
          _practiceOverrides(<domain.Card>[_formulaCard()]),
        ),
      );
      await tester.pumpAndSettle();
      await _revealPractice(tester);
    });
  });

  testWidgets('practice formula', (WidgetTester tester) async {
    await _run(tester, 'practice', 'formula', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/practice',
          _practiceOverrides(<domain.Card>[_formulaCard()]),
        ),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('practice empty', (WidgetTester tester) async {
    await _run(tester, 'practice', 'empty', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/practice',
          _practiceOverrides(const <domain.Card>[]),
        ),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('practice load error', (WidgetTester tester) async {
    await _run(tester, 'practice', 'error', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/practice', _practiceErrorOverrides()),
      );
      await tester.pumpAndSettle();
    });
  });

  // --- Test ---------------------------------------------------------------

  testWidgets('test question', (WidgetTester tester) async {
    await _run(tester, 'test', 'question', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/test', _studyOverrides(_modeCards(8))),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('test feedback wrong', (WidgetTester tester) async {
    await _run(tester, 'test', 'feedback_wrong', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/test', _studyOverrides(_modeCards(8))),
      );
      await tester.pumpAndSettle();
      final String id = _cardIdFromKey(tester, 'mc-question-');
      final String correct = 'Определение $id';
      int correctIndex = 0;
      for (int index = 0; index < 4; index++) {
        final String text = _plainText(
          tester,
          find.byKey(ValueKey<String>('study-option-$index')),
        );
        if (text.contains(correct)) correctIndex = index;
      }
      final int wrong = correctIndex == 0 ? 1 : 0;
      await tester.tap(find.byKey(ValueKey<String>('study-option-tap-$wrong')));
      await tester.pumpAndSettle();
      // 800 × 600: панель результата ниже сгиба — показываем её так, как её
      // увидит пользователь после прокрутки (не перекрывая док).
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('test-feedback')),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('test feedback correct', (WidgetTester tester) async {
    await _run(tester, 'test', 'feedback_correct', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/test', _studyOverrides(_modeCards(8))),
      );
      await tester.pumpAndSettle();
      final String id = _cardIdFromKey(tester, 'mc-question-');
      final String correct = 'Определение $id';
      int correctIndex = 0;
      for (int index = 0; index < 4; index++) {
        final String text = _plainText(
          tester,
          find.byKey(ValueKey<String>('study-option-$index')),
        );
        if (text.contains(correct)) correctIndex = index;
      }
      await tester.tap(
        find.byKey(ValueKey<String>('study-option-tap-$correctIndex')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('test-feedback')),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('test next question', (WidgetTester tester) async {
    await _run(tester, 'test', 'next_question', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/test', _studyOverrides(_modeCards(8))),
      );
      await tester.pumpAndSettle();
      final String id = _cardIdFromKey(tester, 'mc-question-');
      final String correct = 'Определение $id';
      int correctIndex = 0;
      for (int index = 0; index < 4; index++) {
        final String text = _plainText(
          tester,
          find.byKey(ValueKey<String>('study-option-$index')),
        );
        if (text.contains(correct)) correctIndex = index;
      }
      final int wrong = correctIndex == 0 ? 1 : 0;
      await tester.tap(find.byKey(ValueKey<String>('study-option-tap-$wrong')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('test-next')));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('test results', (WidgetTester tester) async {
    await _run(tester, 'test', 'results', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/test', _studyOverrides(_modeCards(5))),
      );
      await tester.pumpAndSettle();
      for (int index = 0; index < 5; index++) {
        final String id = _cardIdFromKey(tester, 'mc-question-');
        final Finder correct = find.text('Определение $id');
        await tester.tap(correct);
        await tester.pumpAndSettle();
        final Finder next = find.byKey(const ValueKey<String>('test-next'));
        if (next.evaluate().isNotEmpty) {
          await tester.tap(next);
          await tester.pumpAndSettle();
        }
      }
    });
  });

  testWidgets('test empty', (WidgetTester tester) async {
    await _run(tester, 'test', 'empty', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/test', _studyOverrides(const <domain.Card>[])),
      );
      await tester.pumpAndSettle();
    });
  });

  // --- Typing -------------------------------------------------------------

  testWidgets('typing field', (WidgetTester tester) async {
    await _run(tester, 'typing', 'field', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing typed', (WidgetTester tester) async {
    await _run(tester, 'typing', 'typed', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Определени',
      );
      await tester.pump();
    });
  });

  testWidgets('typing check exact', (WidgetTester tester) async {
    await _run(tester, 'typing', 'check', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Определение',
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('typing-feedback-panel')),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing wrong', (WidgetTester tester) async {
    await _run(tester, 'typing', 'wrong', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Неверно',
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('typing-feedback-panel')),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing comparison almost', (WidgetTester tester) async {
    await _run(tester, 'typing', 'comparison', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Определние',
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('typing-feedback-panel')),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing gave up', (WidgetTester tester) async {
    await _run(tester, 'typing', 'gave_up', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('typing-show-answer')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('typing-feedback-panel')),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing next question', (WidgetTester tester) async {
    await _run(tester, 'typing', 'next_question', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(_typingCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('typing-input')),
        'Неверно',
      );
      await tester.tap(find.byKey(const ValueKey<String>('typing-check')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('typing-next')));
      await tester.pumpAndSettle();
    });
  });

  testWidgets('typing empty', (WidgetTester tester) async {
    await _run(tester, 'typing', 'empty', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/typing', _studyOverrides(const <domain.Card>[])),
      );
      await tester.pumpAndSettle();
    });
  });

  // --- Match --------------------------------------------------------------

  testWidgets('match initial', (WidgetTester tester) async {
    await _run(tester, 'match', 'initial', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('match selected first', (WidgetTester tester) async {
    await _run(tester, 'match', 'selected_first', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      final List<_TileInfo> tiles = _builtTiles(tester);
      if (tiles.isEmpty) throw StateError('Нет построенных плиток');
      await _tapTile(tester, tiles.first.index);
      await tester.pump(const Duration(milliseconds: 150));
    });
  });

  testWidgets('match matched', (WidgetTester tester) async {
    await _run(tester, 'match', 'matched', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      final ({int first, int second}) pair = await _findPair(
        tester,
        sameCard: true,
      );
      await _tapTile(tester, pair.first);
      await _tapTile(tester, pair.second);
      await _settle(tester);
    });
  });

  testWidgets('match mismatch', (WidgetTester tester) async {
    await _run(tester, 'match', 'mismatch', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      final ({int first, int second}) pair = await _findPair(
        tester,
        sameCard: false,
      );
      await _tapTile(tester, pair.first);
      await _tapTile(tester, pair.second);
      await tester.pump(const Duration(milliseconds: 120));
    });
  });

  testWidgets('match matched many', (WidgetTester tester) async {
    await _run(tester, 'match', 'matched_many', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await _matchPairs(tester, 3);
      await _settle(tester);
    });
  });

  testWidgets('match completed', (WidgetTester tester) async {
    await _run(tester, 'match', 'completed', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await _matchPairs(tester, 6);
      await _settle(tester);
    });
  });

  testWidgets('match scrolled', (WidgetTester tester) async {
    await _run(tester, 'match', 'scrolled', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await tester.drag(find.byType(GridView), const Offset(0, -500));
      await tester.pump();
    });
  });

  testWidgets('match empty', (WidgetTester tester) async {
    await _run(tester, 'match', 'empty', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/match', _studyOverrides(_modeCards(3))),
      );
      await tester.pumpAndSettle();
    });
  });

  // --- True / False -------------------------------------------------------

  /// Текущий вопрос «Верно/Неверно» по открытой карточке.
  ///
  /// Вопрос строится тем же seed-ом, что и production-экран, поэтому
  /// правильный/неправильный ответ на скриншоте не случайны.
  TrueFalseQuestion tfCurrentQuestion(WidgetTester tester) {
    final String cardId = _cardIdFromKey(tester, 'tf-question-');
    return buildTrueFalseQuestions(
      cards: _modeCards(6),
      seed: 'deck-1'.hashCode,
    ).firstWhere((TrueFalseQuestion question) => question.card.id == cardId);
  }

  Future<void> tfAnswer(WidgetTester tester, {required bool correct}) async {
    final TrueFalseQuestion question = tfCurrentQuestion(tester);
    final bool answer = correct ? question.isTrue : !question.isTrue;
    final Finder button = find.byKey(
      ValueKey<String>(answer ? 'tf-true' : 'tf-false'),
    );
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
  }

  Future<void> tfNext(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('tf-next')));
    await tester.pumpAndSettle();
  }

  Future<void> tfShowFeedback(WidgetTester tester) async {
    await tester.ensureVisible(
      find.byKey(const ValueKey<String>('tf-feedback-panel')),
    );
    await tester.pump();
  }

  testWidgets('true false question', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'question', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
    });
  });

  testWidgets('true false selected correct', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'selected_correct', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await tfAnswer(tester, correct: true);
    });
  });

  testWidgets('true false selected wrong', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'selected_wrong', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await tfAnswer(tester, correct: false);
    });
  });

  testWidgets('true false feedback correct', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'feedback_correct', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await tfAnswer(tester, correct: true);
      await tfShowFeedback(tester);
    });
  });

  testWidgets('true false feedback wrong', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'feedback_wrong', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await tfAnswer(tester, correct: false);
      await tfShowFeedback(tester);
    });
  });

  testWidgets('true false next question', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'next_question', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      await tfAnswer(tester, correct: true);
      await tfNext(tester);
    });
  });

  testWidgets('true false completion', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'completion', _fullCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route('/decks/deck-1/true-false', _studyOverrides(_modeCards(6))),
      );
      await tester.pumpAndSettle();
      for (var index = 0; index < 6; index++) {
        await tfAnswer(tester, correct: true);
        await tfNext(tester);
      }
    });
  });

  testWidgets('true false empty', (WidgetTester tester) async {
    await _run(tester, 'true_false', 'empty', _reducedCases, (
      WidgetTester tester,
      _Case item,
    ) async {
      await tester.pumpWidget(
        _route(
          '/decks/deck-1/true-false',
          _studyOverrides(const <domain.Card>[]),
        ),
      );
      await tester.pumpAndSettle();
    });
  });
}
