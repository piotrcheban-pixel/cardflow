// JSON-кодек домена P7.1 (ADR-068): SelectedUnits v1.
//
// Версионированный объект `{version, units:[…]}`; выбранные юниты — единственный
// источник текста и `<outline>` плана (P1), поэтому после resume список
// восстанавливается целиком, а не «по заголовкам». Дубли id юнитов — отказ:
// один юнит не может занимать в плане два места.
library;

import 'dart:convert';

import 'package:cardflow/domain/generation/persistence/unit_json.dart';
import 'package:cardflow/domain/generation/plan/selected_units.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';

/// Версия формата JSON выбранных юнитов.
const int selectedUnitsJsonVersion = 1;

/// Кодирует [units] в JSON-объект формата v1.
Map<String, Object?> encodeSelectedUnitsJson(
  SelectedUnits units,
) => <String, Object?>{
  'version': selectedUnitsJsonVersion,
  'units': <Object?>[for (final Unit unit in units.units) encodeUnitJson(unit)],
};

/// Декодирует выбранные юниты из JSON-объекта формата v1 (строго).
SelectedUnits decodeSelectedUnitsJson(Map<String, Object?> json) {
  final Object? version = json['version'];
  if (version != selectedUnitsJsonVersion) {
    throw FormatException('Неизвестная версия выбранных юнитов: $version');
  }
  final Object? rawUnits = json['units'];
  if (rawUnits is! List<Object?>) {
    throw const FormatException('У выбранных юнитов нет списка units');
  }
  final List<Unit> units = <Unit>[];
  final Set<String> ids = <String>{};
  for (var index = 0; index < rawUnits.length; index++) {
    final Object? raw = rawUnits[index];
    if (raw is! Map<String, Object?>) {
      throw FormatException('Юнит #$index — не JSON-объект');
    }
    final Unit unit = decodeUnitJson(raw);
    if (!ids.add(unit.id)) {
      throw FormatException('Дубль id юнита в плане: ${unit.id}');
    }
    units.add(unit);
  }
  return SelectedUnits(units: units);
}

/// Кодирует набор в JSON-строку.
String encodeSelectedUnitsJsonString(SelectedUnits units) =>
    jsonEncode(encodeSelectedUnitsJson(units));

/// Декодирует набор из JSON-строки; битый JSON — [FormatException].
SelectedUnits decodeSelectedUnitsJsonString(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const FormatException('Выбранные юниты — не JSON');
  }
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('Выбранные юниты должны быть JSON-объектом');
  }
  return decodeSelectedUnitsJson(decoded);
}
