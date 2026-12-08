// Аудит REDESIGN-09: геометрия текущей «Классики» для сравнения с лентой.
//
//   fvm flutter test tool/screenshots/classic_geometry_probe_test.dart --no-pub
@Tags(<String>['golden'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Card;

import 'package:tezo/domain/cards/card.dart' as domain;
import 'package:tezo/domain/cards/media_metadata.dart';
import 'package:tezo/domain/decks/deck_summary.dart';
import 'package:tezo/domain/generation/card_image_kind.dart';

import '../../test/helpers/decks_fakes.dart';
import '../../test/helpers/pump_app.dart';
import '../../test/helpers/review_fakes.dart';

void main() {
  testWidgets('геометрия карточки и изображения классики', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final Uint8List portrait = File(
      'journal/iteration-7.14/images/biology/02.png',
    ).readAsBytesSync();
    final domain.Card card = makeCard(
      id: '1',
      deckId: 'deck-1',
      front: 'Что обозначено цифрой 10 на схеме?',
      back: 'Ядро клетки.',
      state: domain.CardState.review,
      due: DateTime.utc(2025, 1, 1),
      questionMediaIds: const <String>['media-portrait'],
      createdAt: DateTime.utc(2025, 1, 1),
    );
    await tester.pumpWidget(
      appWithAppRouter(
        overrides: decksOverrides(
          deckRepository: FakeDeckRepository(
            summaries: <DeckSummary>[
              makeSummary(
                id: 'deck-1',
                name: 'Биология клетки',
                totalCards: 9,
                inProgressCards: 9,
                dueCards: 9,
              ),
            ],
          ),
          cardRepository: FakeCardRepository(
            cards: <domain.Card>[
              card,
              for (int i = 1; i <= 8; i++)
                makeCard(
                  id: '9$i',
                  deckId: 'deck-1',
                  front: 'Контрольный вопрос $i',
                  back: 'Контрольный ответ $i',
                ),
            ],
          ),
          reviewRepository: FakeReviewRepository()..previousCard = card,
          cardMediaRepository: FakeCardMediaRepository(
            bytesById: <String, Uint8List>{'media-portrait': portrait},
            metadataById: const <String, MediaMetadata>{
              'media-portrait': MediaMetadata(
                provider: 'file',
                kind: GeneratedCardImageKind.diagram,
              ),
            },
          ),
        ),
        initialLocation: '/decks/deck-1/study',
      ),
    );
    await tester.pumpAndSettle();
    final BuildContext context = tester.element(find.byType(Scaffold).first);
    for (final Uint8List data in <Uint8List>[portrait]) {
      await tester.runAsync(() => precacheImage(MemoryImage(data), context));
    }
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1200)),
    );
    await tester.pump(const Duration(milliseconds: 600));

    final Finder cardFinder = find.byKey(const ValueKey<String>('review-card'));
    final Finder image = find.byKey(
      const ValueKey<String>('card-image-media-portrait'),
    );
    debugPrint('PROBE CLASSIC card rect: ${tester.getRect(cardFinder)}');
    debugPrint('PROBE CLASSIC image count: ${image.evaluate().length}');
    if (image.evaluate().isNotEmpty) {
      debugPrint('PROBE CLASSIC image rect: ${tester.getRect(image)}');
    }
  });
}
