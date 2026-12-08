import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/ui/decks/deck_library_layout.dart';

void main() {
  test('колонки: 992 → 2, 1312 → 3, 1632 → 4, 688/320 → 1', () {
    expect(deckLibraryColumns(320), 1);
    expect(deckLibraryColumns(688), 1);
    expect(deckLibraryColumns(736), 2);
    expect(deckLibraryColumns(992), 2);
    expect(deckLibraryColumns(1312), 3);
    expect(deckLibraryColumns(1632), 4);
    expect(deckLibraryColumns(1680), 4);
    expect(deckLibraryColumns(2272), 4, reason: 'не больше четырёх');
    expect(deckLibraryColumns(0), 1);
    expect(deckLibraryColumns(double.infinity), 1);
  });

  test('ширина карточки: сетка 16 px, одна колода ≤ 720', () {
    expect(deckLibraryCardWidth(320, 1), 320);
    expect(deckLibraryCardWidth(992, 1), 720);
    expect(deckLibraryCardWidth(1312, 1), 720);
    expect(deckLibraryCardWidth(992, 5), closeTo(488, 0.01));
    expect(deckLibraryCardWidth(1312, 5), closeTo(426.666, 0.01));
    expect(deckLibraryCardWidth(1632, 5), closeTo(396, 0.01));
    expect(deckLibraryCardWidth(688, 5), 688);
  });
}
