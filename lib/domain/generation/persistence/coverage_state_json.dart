// JSON-кодек домена P7.1 (ADR-068): CoverageState / CoverageElement /
// CoverageRejection v1.
//
// Покрытие — это не только элементы со статусами и `cardIds`, но и отклонённые
// карточки: после resume `<coverage>` юнита печатает «hash — reason», чтобы
// модель не переспрашивала уже отклонённое. Формат версионированный, разбор
// строгий: неизвестная версия/вид/статус/причина, дубли id элементов, пустой
// или длинный якорь — [FormatException].
library;

import 'dart:convert';

import 'package:cardflow/domain/generation/card_reason_code.dart';
import 'package:cardflow/domain/generation/coverage/coverage_element.dart';
import 'package:cardflow/domain/generation/coverage/coverage_state.dart';

/// Версия формата JSON состояния покрытия.
const int coverageStateJsonVersion = 1;

/// Кодирует элемент покрытия в JSON-объект.
Map<String, Object?> encodeCoverageElementJson(CoverageElement element) =>
    <String, Object?>{
      'id': element.id,
      'unit_id': element.unitId,
      'kind': element.kind.wireName,
      'anchor': element.anchor,
      'status': element.status.name,
      'card_ids': element.cardIds,
    };

/// Декодирует элемент покрытия из JSON-объекта (строго).
CoverageElement decodeCoverageElementJson(Map<String, Object?> json) {
  final String id = _requireString(json['id'], 'id элемента');
  final String unitId = _requireString(json['unit_id'], 'unit_id элемента');
  final Object? rawKind = json['kind'];
  final TargetKind? kind = rawKind is String
      ? TargetKind.fromWire(rawKind)
      : null;
  if (kind == null) {
    throw FormatException('Неизвестный вид элемента покрытия: $rawKind');
  }
  final String anchor = _requireString(json['anchor'], 'anchor элемента');
  if (anchor.length > kCoverageAnchorLimit) {
    throw FormatException(
      'Якорь элемента $id длиннее $kCoverageAnchorLimit символов',
    );
  }
  final Object? rawStatus = json['status'];
  final CoverageStatus? status = rawStatus is String
      ? _coverageStatus(rawStatus)
      : null;
  if (status == null) {
    throw FormatException('Неизвестный статус элемента покрытия: $rawStatus');
  }
  final Object? rawCardIds = json['card_ids'];
  if (rawCardIds is! List<Object?>) {
    throw FormatException('У элемента $id нет списка card_ids');
  }
  final List<String> cardIds = <String>[];
  for (final Object? value in rawCardIds) {
    if (value is! String || value.isEmpty) {
      throw FormatException('У элемента $id пустой/нестроковый card_id');
    }
    cardIds.add(value);
  }
  return CoverageElement(
    id: id,
    unitId: unitId,
    kind: kind,
    anchor: anchor,
    status: status,
    cardIds: cardIds,
  );
}

/// Кодирует отклонённую карточку в JSON-объект.
Map<String, Object?> encodeCoverageRejectionJson(CoverageRejection rejection) =>
    <String, Object?>{
      'unit_id': rejection.unitId,
      'front_hash': rejection.frontHash,
      'reason': rejection.reason.wireName,
    };

/// Декодирует отклонённую карточку из JSON-объекта (строго).
CoverageRejection decodeCoverageRejectionJson(Map<String, Object?> json) {
  final String unitId = _requireString(json['unit_id'], 'unit_id отказа');
  final String frontHash = _requireString(
    json['front_hash'],
    'front_hash отказа',
  );
  final Object? rawReason = json['reason'];
  final CardReasonCode? reason = rawReason is String
      ? _reasonByWire(rawReason)
      : null;
  if (reason == null) {
    throw FormatException('Неизвестная причина отказа: $rawReason');
  }
  return CoverageRejection(
    unitId: unitId,
    frontHash: frontHash,
    reason: reason,
  );
}

/// Кодирует состояние покрытия в JSON-объект формата v1.
Map<String, Object?> encodeCoverageStateJson(CoverageState state) =>
    <String, Object?>{
      'version': coverageStateJsonVersion,
      'elements': <Object?>[
        for (final CoverageElement element in state.elements)
          encodeCoverageElementJson(element),
      ],
      'rejections': <Object?>[
        for (final CoverageRejection rejection in state.rejections)
          encodeCoverageRejectionJson(rejection),
      ],
    };

/// Декодирует состояние покрытия из JSON-объекта формата v1 (строго).
CoverageState decodeCoverageStateJson(Map<String, Object?> json) {
  final Object? version = json['version'];
  if (version != coverageStateJsonVersion) {
    throw FormatException('Неизвестная версия состояния покрытия: $version');
  }
  final Object? rawElements = json['elements'];
  if (rawElements is! List<Object?>) {
    throw const FormatException('У состояния покрытия нет списка elements');
  }
  final List<CoverageElement> elements = <CoverageElement>[];
  final Set<String> ids = <String>{};
  for (var index = 0; index < rawElements.length; index++) {
    final Object? raw = rawElements[index];
    if (raw is! Map<String, Object?>) {
      throw FormatException('Элемент покрытия #$index — не JSON-объект');
    }
    final CoverageElement element = decodeCoverageElementJson(raw);
    if (!ids.add(element.id)) {
      throw FormatException('Дубль id элемента покрытия: ${element.id}');
    }
    elements.add(element);
  }
  final Object? rawRejections = json['rejections'];
  if (rawRejections is! List<Object?>) {
    throw const FormatException('У состояния покрытия нет списка rejections');
  }
  final List<CoverageRejection> rejections = <CoverageRejection>[];
  for (var index = 0; index < rawRejections.length; index++) {
    final Object? raw = rawRejections[index];
    if (raw is! Map<String, Object?>) {
      throw FormatException('Отказ покрытия #$index — не JSON-объект');
    }
    rejections.add(decodeCoverageRejectionJson(raw));
  }
  return CoverageState.restored(elements: elements, rejections: rejections);
}

/// Кодирует состояние в JSON-строку.
String encodeCoverageStateJsonString(CoverageState state) =>
    jsonEncode(encodeCoverageStateJson(state));

/// Декодирует состояние из JSON-строки; битый JSON — [FormatException].
CoverageState decodeCoverageStateJsonString(String raw) {
  final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException {
    throw const FormatException('Состояние покрытия — не JSON');
  }
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('Состояние покрытия должно быть JSON-объектом');
  }
  return decodeCoverageStateJson(decoded);
}

String _requireString(Object? value, String what) {
  if (value is! String || value.isEmpty) {
    throw FormatException('У $what нет значения');
  }
  return value;
}

CoverageStatus? _coverageStatus(String name) {
  for (final CoverageStatus status in CoverageStatus.values) {
    if (status.name == name) return status;
  }
  return null;
}

CardReasonCode? _reasonByWire(String wire) {
  for (final CardReasonCode reason in CardReasonCode.values) {
    if (reason.wireName == wire) return reason;
  }
  return null;
}
