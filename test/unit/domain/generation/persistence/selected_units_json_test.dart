// JSON-кодеки домена P7.1 (ADR-068): SelectedUnits v1.
//
// Версионированный объект `{version, units:[…]}`; дубли id юнитов — отказ
// (план не может содержать один и тот же юнит дважды).
import 'package:flutter_test/flutter_test.dart';

import 'package:cardflow/domain/generation/persistence/selected_units_json.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

Unit unit({
  required String id,
  required String fileId,
  required String text,
  List<String> headingPath = const <String>['Работа'],
}) => Unit(
  id: id,
  fileId: fileId,
  fileName: fileId,
  headingPath: headingPath,
  pageFrom: null,
  pageTo: null,
  charStart: 0,
  charEnd: text.length,
  tokenEstimate: 10,
  mass: 0.5,
  kind: UnitKind.theory,
  text: text,
);

void main() {
  SelectedUnits sample() => SelectedUnits(
    units: <Unit>[
      unit(
        id: 'unit:000000000000001',
        fileId: 'методичка.pdf',
        text: 'Теория: момент силы — это произведение силы на плечо.',
      ),
      unit(
        id: 'unit:000000000000002',
        fileId: 'методичка.pdf',
        text: 'Вопросы к работе: что такое момент силы?',
        headingPath: const <String>['Лабораторная работа № 5', 'Вопросы'],
      ),
    ],
  );

  test('SelectedUnits v1: encode → decode сохраняет юниты и порядок', () {
    final SelectedUnits units = sample();
    final Map<String, Object?> json = encodeSelectedUnitsJson(units);
    expect(json['version'], 1);
    final SelectedUnits decoded = decodeSelectedUnitsJson(json);
    expect(decoded.units, hasLength(2));
    expect(decoded.units.map((Unit u) => u.id), <String>[
      'unit:000000000000001',
      'unit:000000000000002',
    ]);
    expect(jsonEncodeSelected(decoded), jsonEncodeSelected(units));
  });

  test(
    'SelectedUnits v1: пустой набор допустим (PlanInfeasible — не сюда)',
    () {
      final SelectedUnits empty = SelectedUnits(units: const <Unit>[]);
      final SelectedUnits decoded = decodeSelectedUnitsJson(
        encodeSelectedUnitsJson(empty),
      );
      expect(decoded.isEmpty, isTrue);
    },
  );

  test('SelectedUnits v1: неизвестная версия → FormatException', () {
    final Map<String, Object?> json = encodeSelectedUnitsJson(sample());
    json['version'] = 7;
    expect(() => decodeSelectedUnitsJson(json), throwsFormatException);
  });

  test('SelectedUnits v1: нет units / не массив → FormatException', () {
    final Map<String, Object?> json = encodeSelectedUnitsJson(sample())
      ..remove('units');
    expect(() => decodeSelectedUnitsJson(json), throwsFormatException);
    expect(
      () => decodeSelectedUnitsJson(<String, Object?>{
        'version': 1,
        'units': 'unit:0',
      }),
      throwsFormatException,
    );
  });

  test('SelectedUnits v1: дубль id юнита → FormatException', () {
    final Map<String, Object?> json = encodeSelectedUnitsJson(sample());
    final List<Object?> rawUnits = json['units']! as List<Object?>;
    json['units'] = <Object?>[rawUnits.first, rawUnits.first];
    expect(() => decodeSelectedUnitsJson(json), throwsFormatException);
  });

  test('SelectedUnits v1: строка JSON и битый JSON', () {
    final SelectedUnits units = sample();
    final String raw = encodeSelectedUnitsJsonString(units);
    expect(decodeSelectedUnitsJsonString(raw).units, hasLength(2));
    expect(
      () => decodeSelectedUnitsJsonString('не json'),
      throwsFormatException,
    );
    expect(() => decodeSelectedUnitsJsonString('42'), throwsFormatException);
  });
}

/// Сравнение по нормализованному JSON (у Unit/SelectedUnits нет value-equality).
Map<String, Object?> jsonEncodeSelected(SelectedUnits units) =>
    encodeSelectedUnitsJson(units);
