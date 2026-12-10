import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:tezo/domain/generation/acceptance/provenance_stage.dart';
import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';

/// S2-R2 §5.3: маршрутизация карточек пак-ответа по юнитам.
///
/// Главный инвариант — `crossUnitLeak == 0` **по построению**: карточка
/// назначается только юниту, в тексте которого есть её цитата (тем же
/// предикатом [excerptMatchesUnit], что и приёмка), либо «текущему» юниту,
/// если совпадений нет вовсе (такие карточки считаются `unrouted`).
void main() {
  const String textA =
      'Импульс — это произведение массы тела на его скорость. '
      'Закон сохранения импульса выполняется в замкнутой системе тел. '
      'Импульс измеряется в килограмм-метрах в секунду.';
  const String textB =
      'Сила — это мера взаимодействия тел. '
      'Второй закон Ньютона связывает силу, массу и ускорение.';
  const String textC =
      'Работа — это мера передачи энергии. '
      'Мощность показывает быстроту совершения работы.';

  Map<String, Unit> unitMap(List<String> ids, List<String> texts) {
    return <String, Unit>{
      for (var index = 0; index < ids.length; index++)
        ids[index]: Unit(
          id: ids[index],
          fileId: 'doc.txt',
          fileName: 'doc.txt',
          headingPath: <String>['Работа', ids[index]],
          pageFrom: null,
          pageTo: null,
          charStart: 0,
          charEnd: texts[index].length,
          tokenEstimate: 40,
          mass: 1,
          kind: UnitKind.theory,
          text: texts[index],
        ),
    };
  }

  List<UnitCardRequest> requests(List<String> ids, List<int> quotas) {
    return <UnitCardRequest>[
      for (var index = 0; index < ids.length; index++)
        UnitCardRequest(
          unitId: ids[index],
          requested: quotas[index],
          coverageBlock: '',
        ),
    ];
  }

  Map<String, Object?> card(String excerpt, {String front = 'Вопрос'}) {
    return <String, Object?>{
      'front': front,
      'back': 'Ответ',
      'card_type': 'basic',
      'source_excerpt': excerpt,
    };
  }

  test('длинная цитата (>=40) → свой юнит', () {
    final Map<String, Unit> units = unitMap(
      <String>['A', 'B'],
      <String>[textA, textB],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[2, 1]),
      units: units,
      cards: <Map<String, Object?>>[
        card('Сила — это мера взаимодействия тел.'),
      ],
    );

    expect(routed.cardsByUnit['B'], hasLength(1));
    expect(routed.cardsByUnit['A'], isEmpty);
    expect(routed.unrouted, 0);
    expect(routed.orderViolations, 0);
  });

  test('короткая цитата (<40) → термы → свой юнит', () {
    final Map<String, Unit> units = unitMap(
      <String>['A', 'B'],
      <String>[textA, textB],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[2, 1]),
      units: units,
      cards: <Map<String, Object?>>[card('массы тела скорость')],
    );

    expect(routed.cardsByUnit['A'], hasLength(1));
    expect(routed.unrouted, 0);
  });

  test('цитата совпадает с двумя юнитами → курсор вперёд, без нарушения', () {
    // Общая фраза есть в текстах A и B: курсор идёт вперёд к B.
    const String a =
        'Общая фраза про силу тока встречается в обоих текстах. '
        'Первое продолжение текста А.';
    const String b =
        'Общая фраза про силу тока встречается в обоих текстах. '
        'Второе продолжение текста Б.';
    final Map<String, Unit> units = unitMap(<String>['A', 'B'], <String>[a, b]);
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[1, 1]),
      units: units,
      cards: <Map<String, Object?>>[
        card('Общая фраза про силу тока встречается в обоих текстах.'),
      ],
    );

    expect(routed.unrouted, 0);
    expect(routed.orderViolations, 0);
    expect(routed.routedCards, 1);
    expect(
      routed.cardsByUnit['A']!.length + routed.cardsByUnit['B']!.length,
      1,
    );
  });

  test('цитаты нет ни в одном юните → unrouted, назначена текущему', () {
    final Map<String, Unit> units = unitMap(
      <String>['A', 'B'],
      <String>[textA, textB],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[1, 1]),
      units: units,
      cards: <Map<String, Object?>>[
        card('квантовая запутанность описывает корреляцию состояний частиц'),
      ],
    );

    expect(routed.unrouted, 1);
    expect(routed.cardsByUnit['A'], hasLength(1));
    expect(routed.orderViolations, 0);
  });

  test('пустая цитата → unrouted, назначена текущему', () {
    final Map<String, Unit> units = unitMap(
      <String>['A', 'B'],
      <String>[textA, textB],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[1, 1]),
      units: units,
      cards: <Map<String, Object?>>[card('')],
    );

    expect(routed.unrouted, 1);
    expect(routed.cardsByUnit['A'], hasLength(1));
  });

  test('перекос [A,A,A,B,B] при квотах A:1,B:2 → overQuotaDropped == 2', () {
    final Map<String, Unit> units = unitMap(
      <String>['A', 'B'],
      <String>[textA, textB],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[1, 2]),
      units: units,
      cards: <Map<String, Object?>>[
        card('Импульс — это произведение массы тела на его скорость.'),
        card('Закон сохранения импульса выполняется в замкнутой системе тел.'),
        card('Импульс измеряется в килограмм-метрах в секунду.', front: 'q3'),
        card('Сила — это мера взаимодействия тел.', front: 'q4'),
        card(
          'Второй закон Ньютона связывает силу, массу и ускорение.',
          front: 'q5',
        ),
      ],
    );

    expect(routed.cardsByUnit['A'], hasLength(3));
    expect(routed.cardsByUnit['B'], hasLength(2));
    expect(routed.overQuotaDropped, 2, reason: 'две лишние карточки у A');
  });

  test('«возврат назад» [B,A] → orderViolations == 1, оба в своих юнитах', () {
    final Map<String, Unit> units = unitMap(
      <String>['A', 'B'],
      <String>[textA, textB],
    );
    final PackRoutingResult routed = routePackReply(
      packUnits: requests(<String>['A', 'B'], <int>[2, 2]),
      units: units,
      cards: <Map<String, Object?>>[
        card('Сила — это мера взаимодействия тел.'),
        card('Импульс — это произведение массы тела на его скорость.'),
      ],
    );

    expect(routed.orderViolations, 1);
    expect(routed.cardsByUnit['B'], hasLength(1));
    expect(routed.cardsByUnit['A'], hasLength(1));
    expect(routed.unrouted, 0);
  });

  test('свойство: цитата не подтверждается → unrouted; иначе свой юнит', () {
    final List<String> texts = <String>[textA, textB, textC];
    final List<String> ids = <String>['A', 'B', 'C'];
    final Map<String, Unit> units = unitMap(ids, texts);
    final math.Random random = math.Random(7);
    final List<String> junk = <String>[
      'квантовая запутанность описывает корреляцию состояний частиц',
      'фотосинтез преобразует энергию света в химическую энергию',
      'энтропия изолированной системы не убывает со временем',
    ];
    // Цитаты — подстроки текстов юнитов (≥ 40 симв.) либо мусор.
    final List<Map<String, Object?>> cards = <Map<String, Object?>>[];
    for (var index = 0; index < 40; index++) {
      if (random.nextDouble() < 0.25) {
        cards.add(card(junk[random.nextInt(junk.length)], front: 'q$index'));
        continue;
      }
      final String text = texts[random.nextInt(texts.length)];
      final int start = random.nextInt(text.length - 45);
      cards.add(card(text.substring(start, start + 45), front: 'q$index'));
    }
    final List<UnitCardRequest> pack = requests(ids, <int>[20, 20, 20]);

    final PackRoutingResult routed = routePackReply(
      packUnits: pack,
      units: units,
      cards: cards,
    );

    expect(
      routed.routedCards,
      cards.length,
      reason: 'ни одна карточка не потеряна',
    );
    final List<Map<String, Object?>> all = <Map<String, Object?>>[
      for (final List<Map<String, Object?>> value in routed.cardsByUnit.values)
        ...value,
    ];
    var withoutMatch = 0;
    for (final Map<String, Object?> value in all) {
      final String excerpt = value['source_excerpt']! as String;
      final bool matchedAnywhere = units.values.any(
        (Unit unit) => excerptMatchesUnit(excerpt, unit.text),
      );
      if (!matchedAnywhere) {
        withoutMatch++;
        continue;
      }
      // Найденная цитата обязана подтверждаться именно назначенным юнитом:
      // иначе это утечка охвата.
      final String assigned = routed.cardsByUnit.entries
          .firstWhere(
            (MapEntry<String, List<Map<String, Object?>>> entry) =>
                entry.value.contains(value),
          )
          .key;
      expect(
        excerptMatchesUnit(excerpt, units[assigned]!.text),
        isTrue,
        reason: 'карточка назначена юниту, в тексте которого её цитаты нет',
      );
    }
    expect(
      withoutMatch,
      routed.unrouted,
      reason: 'unrouted == карточки без совпадения ни с одним юнитом',
    );
  });
}
