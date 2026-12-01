// JSON-кодек домена P7.1 (ADR-068): Unit v1.
//
// Формат хранения юнита персистентного плана: после перезапуска прогон
// восстанавливает план из сохранённых юнитов и не повторяет парсинг документа.
// Разбор строгий: неизвестная версия, отсутствующее обязательное поле, неверный
// тип или диапазон — [FormatException]; «примерно такой» юнит не подставляется.
//
// Формат (версия 1):
// ```json
// {"version":1,"id":"unit:…","file_id":"методичка.pdf","file_name":"…",
//  "heading_path":["Лабораторная работа № 5","Цель работы"],
//  "page_from":12,"page_to":13,"char_start":400,"char_end":1200,
//  "token_estimate":210,"mass":0.86,"kind":"questions","text":"…"}
// ```
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:cardflow/domain/generation/plan/unit.dart';

/// Версия формата JSON юнита.
const int unitJsonVersion = 1;

/// SHA-256 (hex) точного текста юнита — колонка `content_hash`.
///
/// Хеш именно точный, а не нормализованный, как у карточек: P7.2 сравнивает
/// сохранённый материал с заново разобранным файлом и обязан заметить любое
/// изменение, даже пробельное. Нормализация здесь скрыла бы правку источника.
String unitTextHash(String text) =>
    sha256.convert(utf8.encode(text)).toString();

/// Кодирует [unit] в JSON-объект формата v1.
Map<String, Object?> encodeUnitJson(Unit unit) => <String, Object?>{
  'version': unitJsonVersion,
  'id': unit.id,
  'file_id': unit.fileId,
  'file_name': unit.fileName,
  'heading_path': unit.headingPath,
  'page_from': unit.pageFrom,
  'page_to': unit.pageTo,
  'char_start': unit.charStart,
  'char_end': unit.charEnd,
  'token_estimate': unit.tokenEstimate,
  'mass': unit.mass,
  'kind': unit.kind.name,
  'text': unit.text,
};

/// Декодирует юнит из JSON-объекта формата v1 (строго).
Unit decodeUnitJson(Map<String, Object?> json) {
  final Object? version = json['version'];
  if (version != unitJsonVersion) {
    throw FormatException('Неизвестная версия юнита: $version');
  }
  final String id = _requireString(json, 'id', 'юнита');
  final String fileId = _requireString(json, 'file_id', 'юнита');
  final String fileName = _requireString(json, 'file_name', 'юнита');
  final List<String> headingPath = _strings(
    json['heading_path'],
    'heading_path',
  );
  final int? pageFrom = _optionalInt(json['page_from'], 'page_from');
  final int? pageTo = _optionalInt(json['page_to'], 'page_to');
  if (pageFrom != null && pageTo != null && pageTo < pageFrom) {
    throw FormatException('page_to ($pageTo) раньше page_from ($pageFrom)');
  }
  final int charStart = _requireInt(json, 'char_start', 'юнита');
  final int charEnd = _requireInt(json, 'char_end', 'юнита');
  if (charStart < 0) {
    throw FormatException('char_start отрицательный: $charStart');
  }
  if (charEnd < charStart) {
    throw FormatException('char_end ($charEnd) раньше char_start ($charStart)');
  }
  final int tokenEstimate = _requireInt(json, 'token_estimate', 'юнита');
  if (tokenEstimate < 0) {
    throw FormatException('token_estimate отрицательный: $tokenEstimate');
  }
  final Object? rawMass = json['mass'];
  if (rawMass is! num || !rawMass.isFinite || rawMass < 0) {
    throw FormatException('mass юнита — не число ≥ 0: $rawMass');
  }
  final Object? rawKind = json['kind'];
  final UnitKind? kind = rawKind is String ? _unitKind(rawKind) : null;
  if (kind == null) {
    throw FormatException('Неизвестный вид юнита: $rawKind');
  }
  final Object? rawText = json['text'];
  if (rawText is! String || rawText.trim().isEmpty) {
    throw const FormatException('У юнита нет текста');
  }
  return Unit(
    id: id,
    fileId: fileId,
    fileName: fileName,
    headingPath: headingPath,
    pageFrom: pageFrom,
    pageTo: pageTo,
    charStart: charStart,
    charEnd: charEnd,
    tokenEstimate: tokenEstimate,
    mass: rawMass.toDouble(),
    kind: kind,
    text: rawText,
  );
}

/// Кодирует юнит в JSON-строку (для колонки/файла).
String encodeUnitJsonString(Unit unit) => jsonEncode(encodeUnitJson(unit));

/// Декодирует юнит из JSON-строки; битый JSON — [FormatException].
Unit decodeUnitJsonString(String raw) =>
    decodeUnitJson(_jsonObject(raw, 'юнит'));

/// Кодирует путь заголовков в JSON-массив (колонка `generation_plan_units.heading_path`).
String encodeHeadingPathJson(List<String> headingPath) =>
    jsonEncode(headingPath);

/// Декодирует путь заголовков из JSON-массива.
///
/// Массив строк (пустой допустим); не-массив, нестроковый или пустой элемент —
/// [FormatException]: заголовок-пустышка не должен появляться в `<outline>`.
List<String> decodeHeadingPathJson(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const FormatException('heading_path — не JSON');
  }
  return _strings(decoded, 'heading_path');
}

Map<String, Object?> _jsonObject(String raw, String what) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw FormatException('$what — не JSON');
  }
  if (decoded is! Map<String, Object?>) {
    throw FormatException('$what должен быть JSON-объектом');
  }
  return decoded;
}

String _requireString(Map<String, Object?> json, String key, String what) {
  final Object? value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('У $what нет поля $key');
  }
  return value;
}

int _requireInt(Map<String, Object?> json, String key, String what) {
  final Object? value = json[key];
  if (value is! int) {
    throw FormatException('У $what поле $key — не целое: $value');
  }
  return value;
}

int? _optionalInt(Object? value, String key) {
  if (value == null) return null;
  if (value is! int) {
    throw FormatException('Поле $key — не целое: $value');
  }
  return value;
}

List<String> _strings(Object? raw, String field) {
  if (raw is! List<Object?>) {
    throw FormatException('Поле $field — не JSON-массив');
  }
  final List<String> result = <String>[];
  for (final Object? value in raw) {
    if (value is! String || value.isEmpty) {
      throw FormatException(
        'Поле $field содержит не строку или пустое значение',
      );
    }
    result.add(value);
  }
  return List<String>.unmodifiable(result);
}

/// Вид юнита по имени; `null` — неизвестный.
UnitKind? _unitKind(String wire) {
  for (final UnitKind kind in UnitKind.values) {
    if (kind.name == wire) return kind;
  }
  return null;
}
