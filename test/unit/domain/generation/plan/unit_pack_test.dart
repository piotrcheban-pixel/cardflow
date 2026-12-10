import 'package:flutter_test/flutter_test.dart';

import 'dart:typed_data';

import 'package:tezo/domain/generation/acceptance/round_loop.dart';
import 'package:tezo/domain/generation/document_image.dart';
import 'package:tezo/domain/generation/generation_attachment.dart';
import 'package:tezo/domain/generation/plan/unit.dart';
import 'package:tezo/domain/generation/plan/unit_pack.dart';

/// S2-R2 §5.1: планировщик паков.
///
/// Правила проверяются по одному, чтобы провал называл именно сломанное
/// правило: один документ, бюджет карточек/материала, изображения, порядок,
/// детерминизм, отсутствие потерь и дублей.
void main() {
  Unit unit(
    String id, {
    String fileId = 'doc-a.txt',
    UnitKind kind = UnitKind.theory,
    int tokenEstimate = 100,
  }) {
    return Unit(
      id: id,
      fileId: fileId,
      fileName: fileId,
      headingPath: <String>['Работа', id],
      pageFrom: null,
      pageTo: null,
      charStart: 0,
      charEnd: 100,
      tokenEstimate: tokenEstimate,
      mass: 1,
      kind: kind,
      text:
          'Текст юнита $id — достаточно длинный, чтобы юнит был содержательным.',
    );
  }

  UnitCardRequest request(
    String id, {
    int requested = 1,
    bool expanded = false,
  }) {
    return UnitCardRequest(
      unitId: id,
      requested: requested,
      coverageBlock: '',
      expanded: expanded,
    );
  }

  test('два fileId → два пака; внутри пака порядок плана', () {
    final Map<String, Unit> units = <String, Unit>{
      for (final Unit value in <Unit>[
        unit('a1', fileId: 'a.txt'),
        unit('a2', fileId: 'a.txt'),
        unit('b1', fileId: 'b.txt'),
      ])
        value.id: value,
    };
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('a1'),
      request('a2'),
      request('b1'),
    ], units);

    expect(packs, hasLength(2));
    expect(packs[0].unitIds, <String>['a1', 'a2']);
    expect(packs[1].unitIds, <String>['b1']);
  });

  test('бюджет карточек: 10 юнитов по 1 → паки [8, 2]', () {
    final Map<String, Unit> units = <String, Unit>{
      for (var index = 0; index < 10; index++) 'u$index': unit('u$index'),
    };
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      for (var index = 0; index < 10; index++) request('u$index'),
    ], units);

    expect(packs.map((UnitPack pack) => pack.requestedCards).toList(), <int>[
      8,
      2,
    ], reason: 'kPackMaxCards = 8: пак не переполняется');
  });

  test('бюджет карточек: 3 юнита по 3 (Σ9) → [6, 3]', () {
    final Map<String, Unit> units = <String, Unit>{
      for (final String id in <String>['u1', 'u2', 'u3']) id: unit(id),
    };
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('u1', requested: 3),
      request('u2', requested: 3),
      request('u3', requested: 3),
    ], units);

    expect(packs, hasLength(2));
    expect(packs[0].unitIds, <String>['u1', 'u2']);
    expect(packs[0].requestedCards, 6);
    expect(packs[1].unitIds, <String>['u3']);
    expect(packs[1].requestedCards, 3);
  });

  test('бюджет материала: юниты по 4 000 токенов не упаковываются', () {
    final Map<String, Unit> units = <String, Unit>{
      'u1': unit('u1', tokenEstimate: 4000),
      'u2': unit('u2', tokenEstimate: 4000),
    };
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('u1'),
      request('u2'),
    ], units);

    expect(packs, hasLength(2));
    expect(packs[0].unitIds, <String>['u1']);
    expect(packs[1].unitIds, <String>['u2']);
  });

  test('юнит с изображением документа — одиночный пак', () {
    final Map<String, Unit> units = <String, Unit>{
      'u1': unit('u1'),
      'u2': unit('u2'),
      'u3': unit('u3'),
    };
    final List<UnitPack> packs = planUnitPacks(
      <UnitCardRequest>[request('u1'), request('u2'), request('u3')],
      units,
      documentImagesByUnit: <String, List<DocumentImage>>{
        'u2': <DocumentImage>[
          DocumentImage(
            fileName: 'a.txt',
            bytes: Uint8List.fromList(<int>[1, 2, 3]),
            mediaType: AttachmentMediaType.jpeg,
            caption: 'Схема',
          ),
        ],
      },
    );

    expect(packs, hasLength(3));
    expect(packs[1].unitIds, <String>['u2']);
  });

  test('юнит с вложением своего файла — одиночный пак', () {
    final Map<String, Unit> units = <String, Unit>{
      'u1': unit('u1'),
      'u2': unit('u2'),
    };
    final List<UnitPack> packs = planUnitPacks(
      <UnitCardRequest>[request('u1'), request('u2')],
      units,
      attachments: <GenerationAttachment>[
        GenerationAttachment(
          fileName: 'doc-a.txt',
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
          mediaType: AttachmentMediaType.jpeg,
        ),
      ],
    );

    expect(packs, hasLength(2));
    expect(packs[0].unitIds, <String>['u1']);
    expect(packs[1].unitIds, <String>['u2']);
  });

  test('один юнит → пак из одного (поведение без <units>)', () {
    final Map<String, Unit> units = <String, Unit>{'u1': unit('u1')};
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('u1'),
    ], units);

    expect(packs, hasLength(1));
    expect(packs.single.isSingle, isTrue);
  });

  test('Σ requested по пакам == Σ по запросам (нет потерь и дублей)', () {
    final Map<String, Unit> units = <String, Unit>{
      for (var index = 0; index < 7; index++)
        'u$index': unit('u$index', fileId: index.isEven ? 'a.txt' : 'b.txt'),
    };
    final List<UnitCardRequest> requests = <UnitCardRequest>[
      for (var index = 0; index < 7; index++)
        request('u$index', requested: index % 3 + 1),
    ];
    final List<UnitPack> packs = planUnitPacks(requests, units);

    final int requestedInPacks = packs.fold<int>(
      0,
      (int sum, UnitPack pack) => sum + pack.requestedCards,
    );
    final int requestedInRequests = requests.fold<int>(
      0,
      (int sum, UnitCardRequest unit) => sum + unit.requested,
    );
    expect(requestedInPacks, requestedInRequests);
    expect(
      <String>[for (final UnitPack pack in packs) ...pack.unitIds],
      <String>[for (final UnitCardRequest value in requests) value.unitId],
      reason: 'каждый юнит ровно в одном паке, порядок плана сохранён',
    );
  });

  test('детерминизм: два вызова — одинаковый результат', () {
    final Map<String, Unit> units = <String, Unit>{
      for (var index = 0; index < 12; index++) 'u$index': unit('u$index'),
    };
    final List<UnitCardRequest> requests = <UnitCardRequest>[
      for (var index = 0; index < 12; index++) request('u$index'),
    ];
    final List<UnitPack> first = planUnitPacks(requests, units);
    final List<UnitPack> second = planUnitPacks(requests, units);

    expect(
      first.map((UnitPack pack) => pack.unitIds.join(',')).toList(),
      second.map((UnitPack pack) => pack.unitIds.join(',')).toList(),
    );
  });

  test('expanded:true не смешивается с expanded:false', () {
    final Map<String, Unit> units = <String, Unit>{
      for (final String id in <String>['u1', 'u2', 'u3']) id: unit(id),
    };
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('u1', expanded: true),
      request('u2', expanded: true),
      request('u3', expanded: false),
    ], units);

    expect(packs, hasLength(2));
    expect(packs[0].unitIds, <String>['u1', 'u2']);
    expect(
      packs[0].units.every((UnitCardRequest unit) => unit.expanded),
      isTrue,
    );
    expect(packs[1].unitIds, <String>['u3']);
    expect(packs[1].units.single.expanded, isFalse);
  });

  test('разный вид юнита пак не разделяет (квоты адресуются по id)', () {
    final Map<String, Unit> units = <String, Unit>{
      'u1': unit('u1', kind: UnitKind.theory),
      'u2': unit('u2', kind: UnitKind.questions),
    };
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('u1'),
      request('u2'),
    ], units);

    expect(packs, hasLength(1));
    expect(packs.single.unitIds, <String>['u1', 'u2']);
  });

  test('лимиты стенда уважаются: maxUnits=2 → паки по два юнита', () {
    final Map<String, Unit> units = <String, Unit>{
      for (final String id in <String>['u1', 'u2', 'u3', 'u4', 'u5'])
        id: unit(id),
    };
    final List<UnitPack> packs = planUnitPacks(
      <UnitCardRequest>[
        for (final String id in <String>['u1', 'u2', 'u3', 'u4', 'u5'])
          request(id),
      ],
      units,
      limits: const UnitPackLimits(maxUnits: 2),
    );

    expect(packs.map((UnitPack pack) => pack.unitIds.length).toList(), <int>[
      2,
      2,
      1,
    ]);
  });

  test('неизвестный юнит (нет в плане) — одиночный пак', () {
    final List<UnitPack> packs = planUnitPacks(<UnitCardRequest>[
      request('u1'),
      request('missing'),
    ], const <String, Unit>{});

    expect(packs, hasLength(2));
    expect(packs[1].unitIds, <String>['missing']);
  });
}
