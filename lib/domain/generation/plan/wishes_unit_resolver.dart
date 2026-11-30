/// P1: ограничение юнитов пожеланиями — три исхода без угадывания.
///
/// `resolved` — ограничение указывает на один непротиворечивый набор юнитов;
/// `notFound` — в материале нет такого раздела; `ambiguous` — под пожелание
/// подходят разные файлы или непересекающиеся диапазоны страниц. В последнем
/// случае возвращаются варианты для выбора, а не первый попавшийся.
library;

import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/wishes_scope.dart';

/// Исход ограничения.
enum WishesUnitStatus {
  /// Ограничение найдено и однозначно.
  resolved,

  /// Ограничение не найдено в материале.
  notFound,

  /// Под ограничение подходят разные варианты.
  ambiguous,
}

/// Вариант выбора при неоднозначном ограничении.
class WishesUnitOption {
  /// Создаёт вариант.
  WishesUnitOption({
    required this.fileId,
    required this.fileName,
    required List<Unit> units,
    required this.pageFrom,
    required this.pageTo,
  }) : units = List<Unit>.unmodifiable(units);

  /// Идентификатор файла.
  final String fileId;

  /// Имя файла для выбора.
  final String fileName;

  /// Юниты варианта.
  final List<Unit> units;

  /// Первая страница диапазона (`null` — формат без страниц).
  final int? pageFrom;

  /// Последняя страница диапазона (`null` — формат без страниц).
  final int? pageTo;

  /// Подпись варианта для UI/диагностики.
  String get label {
    if (pageFrom == null || pageTo == null) return fileName;
    if (pageFrom == pageTo) return '$fileName, стр. $pageFrom';
    return '$fileName, стр. $pageFrom–$pageTo';
  }

  @override
  String toString() => 'WishesUnitOption($label, ${units.length} юнитов)';
}

/// Результат ограничения юнитов.
class WishesUnitResolution {
  const WishesUnitResolution._({
    required this.status,
    required this.scope,
    required this.units,
    required this.options,
  });

  /// Ограничение найдено и однозначно.
  factory WishesUnitResolution.resolved({
    required WishesScope scope,
    required List<Unit> units,
  }) => WishesUnitResolution._(
    status: WishesUnitStatus.resolved,
    scope: scope,
    units: List<Unit>.unmodifiable(units),
    options: const <WishesUnitOption>[],
  );

  /// Ограничение не найдено.
  factory WishesUnitResolution.notFound({required WishesScope scope}) =>
      WishesUnitResolution._(
        status: WishesUnitStatus.notFound,
        scope: scope,
        units: const <Unit>[],
        options: const <WishesUnitOption>[],
      );

  /// Нужен выбор варианта.
  factory WishesUnitResolution.ambiguous({
    required WishesScope scope,
    required List<WishesUnitOption> options,
  }) => WishesUnitResolution._(
    status: WishesUnitStatus.ambiguous,
    scope: scope,
    units: const <Unit>[],
    options: List<WishesUnitOption>.unmodifiable(options),
  );

  /// Исход.
  final WishesUnitStatus status;

  /// Применённое ограничение.
  final WishesScope scope;

  /// Выбранные юниты (только при `resolved`).
  final List<Unit> units;

  /// Варианты выбора (только при `ambiguous`).
  final List<WishesUnitOption> options;

  /// true — можно строить план.
  bool get isResolved => status == WishesUnitStatus.resolved;

  /// true — ограничение не найдено.
  bool get isNotFound => status == WishesUnitStatus.notFound;

  /// true — нужен выбор.
  bool get isAmbiguous => status == WishesUnitStatus.ambiguous;

  @override
  String toString() =>
      'WishesUnitResolution(${status.name}, юнитов: ${units.length}, '
      'вариантов: ${options.length})';
}

/// Применяет разобранное ограничение к юнитам.
///
/// Если ограничение неактивно (`WishesScope.none`), возвращаются все юниты:
/// это не «не найдено», а отсутствие ограничения.
WishesUnitResolution resolveUnitsToWishes({
  required List<Unit> units,
  required WishesScope scope,
}) {
  if (!scope.isActive) {
    return WishesUnitResolution.resolved(scope: scope, units: units);
  }
  final List<Unit> matched = <Unit>[
    for (final Unit unit in units)
      if (_matches(unit, scope)) unit,
  ];
  if (matched.isEmpty) {
    return WishesUnitResolution.notFound(scope: scope);
  }
  final List<WishesUnitOption> options = _groupOptions(matched);
  if (options.length > 1) {
    return WishesUnitResolution.ambiguous(scope: scope, options: options);
  }
  return WishesUnitResolution.resolved(scope: scope, units: matched);
}

bool _matches(Unit unit, WishesScope scope) {
  if (!scope.matchesPage(unit.pageFrom)) return false;
  return scope.matchesSection(
    title: unit.title,
    text: unit.text,
    headingPath: unit.headingPath,
  );
}

/// Группирует совпавшие юниты по файлу и непрерывному диапазону страниц.
List<WishesUnitOption> _groupOptions(List<Unit> matched) {
  final Map<String, List<Unit>> byFile = <String, List<Unit>>{};
  for (final Unit unit in matched) {
    (byFile[unit.fileId] ??= <Unit>[]).add(unit);
  }
  final List<WishesUnitOption> options = <WishesUnitOption>[];
  for (final MapEntry<String, List<Unit>> entry in byFile.entries) {
    final List<Unit> units = entry.value;
    units.sort((Unit a, Unit b) {
      final int? pa = a.pageFrom;
      final int? pb = b.pageFrom;
      if (pa == null && pb == null) return a.charStart.compareTo(b.charStart);
      if (pa == null) return 1;
      if (pb == null) return -1;
      final int byPage = pa.compareTo(pb);
      return byPage != 0 ? byPage : a.charStart.compareTo(b.charStart);
    });
    // Непрерывные диапазоны страниц — один вариант; разные файлы и разрывы
    // в страницах — разные варианты (не угадываем, какой имел в виду автор).
    var group = <Unit>[];
    int? groupFrom;
    int? groupTo;
    void flush() {
      if (group.isEmpty) return;
      options.add(
        WishesUnitOption(
          fileId: entry.key,
          fileName: group.first.fileName,
          units: group,
          pageFrom: groupFrom,
          pageTo: groupTo,
        ),
      );
      group = <Unit>[];
      groupFrom = null;
      groupTo = null;
    }

    for (final Unit unit in units) {
      final int? from = unit.pageFrom;
      final int? to = unit.pageTo ?? from;
      if (group.isEmpty) {
        group.add(unit);
        groupFrom = from;
        groupTo = to;
        continue;
      }
      if (from == null || groupTo == null || from <= groupTo! + 1) {
        group.add(unit);
        if (from != null) groupFrom ??= from;
        if (to != null) groupTo = to;
        continue;
      }
      flush();
      group.add(unit);
      groupFrom = from;
      groupTo = to;
    }
    flush();
  }
  return options;
}
