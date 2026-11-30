/// P1: нарезка юнита на части без пересечения его границ.
///
/// Чанк — транспортная единица, но граница юнита для него абсолютна: часть
/// текста одного юнита не может содержать текст соседнего. Поэтому резать
/// можно только внутри `unit.text`; список юнитов обрабатывается по одному.
library;

import 'dart:math' as math;

import 'package:cardflow/domain/generation/plan/unit.dart';

/// Часть юнита после нарезки.
class UnitPart {
  /// Создаёт часть.
  const UnitPart({
    required this.unitId,
    required this.index,
    required this.text,
    required this.start,
    required this.end,
  });

  /// id юнита-источника.
  final String unitId;

  /// Порядковый номер части внутри юнита.
  final int index;

  /// Текст части (подстрока текста юнита).
  final String text;

  /// Смещение начала части в тексте юнита.
  final int start;

  /// Смещение конца части в тексте юнита (исключительно).
  final int end;

  @override
  String toString() => 'UnitPart($unitId#$index, $start..$end)';
}

/// Режет [unit] на части не длиннее [maxChars].
///
/// Режется по абзацам/строкам/предложениям, насколько возможно; жёсткий разрез
/// применяется только к строке длиннее лимита. Каждая часть — подстрока
/// [Unit.text], поэтому текст соседнего юнита в неё попасть не может.
List<UnitPart> chunkUnit(Unit unit, {required int maxChars}) {
  if (maxChars < 1) {
    throw ArgumentError.value(
      maxChars,
      'maxChars',
      'Лимит части должен быть ≥ 1',
    );
  }
  final String text = unit.text;
  if (text.length <= maxChars) {
    return <UnitPart>[
      UnitPart(
        unitId: unit.id,
        index: 0,
        text: text,
        start: 0,
        end: text.length,
      ),
    ];
  }
  final List<UnitPart> parts = <UnitPart>[];
  var start = 0;
  while (start < text.length) {
    var end = math.min(start + maxChars, text.length);
    if (end < text.length) {
      final int? boundary = _lastBoundary(text, start, end);
      if (boundary != null && boundary > start) end = boundary;
    }
    // Не начинать часть с пробелов/пустых строк.
    while (start < end && text[start].trim().isEmpty) {
      start++;
    }
    if (end <= start) {
      end = math.min(start + maxChars, text.length);
    }
    parts.add(
      UnitPart(
        unitId: unit.id,
        index: parts.length,
        text: text.substring(start, end),
        start: start,
        end: end,
      ),
    );
    start = end;
  }
  // Хвост из пробелов не создаёт отдельной части.
  return parts
      .where((UnitPart part) => part.text.trim().isNotEmpty)
      .toList(growable: false);
}

/// Режет несколько юнитов по отдельности; части разных юнитов не смешиваются.
List<UnitPart> chunkUnits(List<Unit> units, {required int maxChars}) {
  final List<UnitPart> parts = <UnitPart>[];
  for (final Unit unit in units) {
    parts.addAll(chunkUnit(unit, maxChars: maxChars));
  }
  return List<UnitPart>.unmodifiable(parts);
}

/// Последняя удобная граница в `[start, end)`; `null` — нет.
int? _lastBoundary(String text, int start, int end) {
  final int min = start + math.max(1, (end - start) ~/ 2);
  int? best;
  for (final String marker in <String>['\n\n', '\n', '. ', '! ', '? ', ' ']) {
    final int index = text.lastIndexOf(marker, end);
    if (index < min) continue;
    final int boundary = index + marker.length;
    if (best == null || boundary > best) best = boundary;
  }
  return best;
}
