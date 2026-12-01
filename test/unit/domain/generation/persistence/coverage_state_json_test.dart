// JSON-кодеки домена P7.1 (ADR-068): CoverageState / CoverageElement /
// CoverageRejection v1.
//
// Покрытие — это не только элементы со статусами и cardIds, но и отклонённые
// карточки (`<coverage>` после resume печатает «hash — reason»). Формат
// версионированный, разбор строгий.
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';
import 'package:cardflow/domain/generation/persistence/coverage_state_json.dart';

List<CoverageElement> sampleElements() => <CoverageElement>[
  const CoverageElement(
    id: 'cov:unit:a#0',
    unitId: 'unit:a',
    kind: TargetKind.definition,
    anchor: 'момент силы — это произведение силы на плечо',
    status: CoverageStatus.covered,
    cardIds: <String>['card-1'],
  ),
  const CoverageElement(
    id: 'cov:unit:a#1',
    unitId: 'unit:a',
    kind: TargetKind.formula,
    anchor: 'M = F · l',
  ),
  const CoverageElement(
    id: 'cov:unit:b#0',
    unitId: 'unit:b',
    kind: TargetKind.procedure,
    anchor: 'Соберите установку и включите питание',
    status: CoverageStatus.partial,
    cardIds: <String>['card-2', 'card-3'],
  ),
];

CoverageState sampleState() => CoverageState.fromElements(sampleElements())
    .rejectCard(
      unitId: 'unit:a',
      front: 'Плохая карточка про силу',
      reason: CardReasonCode.answerInFront,
    )
    .rejectCard(
      unitId: 'unit:b',
      front: 'Ещё одна плохая карточка',
      reason: CardReasonCode.notAtomic,
    );

void main() {
  test('CoverageState v1: элементы, статусы, cardIds и rejections', () {
    final CoverageState state = sampleState();
    final Map<String, Object?> json = encodeCoverageStateJson(state);
    expect(json['version'], 1);
    expect(json['elements'], hasLength(3));
    expect(json['rejections'], hasLength(2));

    final CoverageState decoded = decodeCoverageStateJson(json);
    expect(decoded.elements, state.elements);
    expect(decoded.rejections, state.rejections);
    expect(
      decoded.rejectionsFor('unit:a').single.frontHash,
      state.rejectionsFor('unit:a').single.frontHash,
    );
    expect(encodeCoverageStateJson(decoded), json);
  });

  test('CoverageElement v1: отдельный round-trip', () {
    final CoverageElement element = sampleElements().last;
    final CoverageElement decoded = decodeCoverageElementJson(
      encodeCoverageElementJson(element),
    );
    expect(decoded, element);
    expect(
      encodeCoverageElementJson(decoded),
      encodeCoverageElementJson(element),
    );
  });

  test('CoverageRejection v1: отдельный round-trip', () {
    const CoverageRejection rejection = CoverageRejection(
      unitId: 'unit:a',
      frontHash: '1a2b3c4d',
      reason: CardReasonCode.criticRejected,
    );
    final CoverageRejection decoded = decodeCoverageRejectionJson(
      encodeCoverageRejectionJson(rejection),
    );
    expect(decoded, rejection);
  });

  test('CoverageState v1: неизвестная версия → FormatException', () {
    final Map<String, Object?> json = encodeCoverageStateJson(sampleState());
    json['version'] = 3;
    expect(() => decodeCoverageStateJson(json), throwsFormatException);
    final Map<String, Object?> noVersion = encodeCoverageStateJson(
      sampleState(),
    )..remove('version');
    expect(() => decodeCoverageStateJson(noVersion), throwsFormatException);
  });

  test('CoverageState v1: нет элементов/не массив → FormatException', () {
    final Map<String, Object?> json = encodeCoverageStateJson(sampleState())
      ..remove('elements');
    expect(() => decodeCoverageStateJson(json), throwsFormatException);
    expect(
      () => decodeCoverageStateJson(<String, Object?>{
        'version': 1,
        'elements': 'нет',
        'rejections': <Object?>[],
      }),
      throwsFormatException,
    );
  });

  test('CoverageState v1: дубль id элемента → FormatException', () {
    final Map<String, Object?> json = encodeCoverageStateJson(sampleState());
    final List<Object?> elements = json['elements']! as List<Object?>;
    json['elements'] = <Object?>[elements.first, elements.first, elements.last];
    expect(() => decodeCoverageStateJson(json), throwsFormatException);
  });

  test('CoverageElement v1: пустой/длинный якорь, чужой вид, статус → FormatException', () {
    final Map<String, Object?> base = encodeCoverageElementJson(
      sampleElements()[1],
    );
    expect(
      () => decodeCoverageElementJson(<String, Object?>{...base, 'anchor': ''}),
      throwsFormatException,
    );
    expect(
      () => decodeCoverageElementJson(<String, Object?>{
        ...base,
        'anchor': 'я' * 121,
      }),
      throwsFormatException,
    );
    expect(
      () => decodeCoverageElementJson(<String, Object?>{
        ...base,
        'kind': 'unknown_kind',
      }),
      throwsFormatException,
    );
    expect(
      () => decodeCoverageElementJson(<String, Object?>{
        ...base,
        'status': 'half',
      }),
      throwsFormatException,
    );
    expect(
      () => decodeCoverageElementJson(<String, Object?>{...base, 'id': ''}),
      throwsFormatException,
    );
    expect(
      () => decodeCoverageElementJson(<String, Object?>{
        ...base,
        'card_ids': <Object?>['ок', 42],
      }),
      throwsFormatException,
    );
  });

  test('CoverageState v1: неизвестная причина отказа → FormatException', () {
    final Map<String, Object?> json = encodeCoverageStateJson(sampleState());
    final List<Object?> rejections = json['rejections']! as List<Object?>;
    json['rejections'] = <Object?>[
      <String, Object?>{
        ...rejections.first! as Map<String, Object?>,
        'reason': 'не_из_списка',
      },
    ];
    expect(() => decodeCoverageStateJson(json), throwsFormatException);
  });

  test('CoverageState v1: строка JSON и битый JSON', () {
    final CoverageState state = sampleState();
    final CoverageState decoded = decodeCoverageStateJsonString(
      encodeCoverageStateJsonString(state),
    );
    expect(decoded.elements, state.elements);
    expect(decoded.rejections, state.rejections);
    expect(() => decodeCoverageStateJsonString('{'), throwsFormatException);
    expect(() => decodeCoverageStateJsonString('[]'), throwsFormatException);
  });
}
