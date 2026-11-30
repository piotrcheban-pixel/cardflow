/// P1: выбранные юниты — единственный источник текста и `<outline>`.
///
/// Сборщик промпта получает [SelectedUnits] и не имеет доступа к исходному
/// документу: всё, что увидит модель, уже отобрано ограничением пожеланий.
library;

import 'package:cardflow/domain/generation/plan/unit.dart';

/// Выбранные юниты плана.
class SelectedUnits {
  /// Создаёт набор; список копируется.
  SelectedUnits({required List<Unit> units})
    : units = List<Unit>.unmodifiable(units);

  /// Пустой набор (все юниты отфильтрованы).
  static final SelectedUnits empty = SelectedUnits(units: const <Unit>[]);

  /// Юниты в порядке плана.
  final List<Unit> units;

  /// true — юнитов нет.
  bool get isEmpty => units.isEmpty;

  /// true — юниты есть.
  bool get isNotEmpty => units.isNotEmpty;

  /// Суммарная оценка токенов.
  int get tokenEstimate =>
      units.fold<int>(0, (int sum, Unit unit) => sum + unit.tokenEstimate);

  /// Юниты одного файла (в порядке плана).
  List<Unit> unitsOfFile(String fileId) => <Unit>[
    for (final Unit unit in units)
      if (unit.fileId == fileId) unit,
  ];

  /// Текст `<materials>`: каждая работа/раздел — только своими юнитами.
  ///
  /// Формат совпадает с прежним материалом: `Файл: <имя>`, затем
  /// `## [id] заголовок` и текст юнита. Никакого текста вне выбранных юнитов
  /// здесь появиться не может — документ сюда не передаётся.
  String renderMaterials() {
    final StringBuffer buffer = StringBuffer();
    String? currentFile;
    for (final Unit unit in units) {
      if (unit.fileId != currentFile) {
        if (buffer.isNotEmpty) buffer.write('\n\n');
        buffer
          ..write('Файл: ')
          ..write(unit.fileName)
          ..write('\n');
        currentFile = unit.fileId;
      } else {
        buffer.write('\n');
      }
      buffer
        ..write('## [')
        ..write(unit.id)
        ..write('] ')
        ..write(unit.title)
        ..write('\n')
        ..write(unit.text.trim())
        ..write('\n');
    }
    return buffer.toString().trim();
  }

  /// Компактное оглавление `<outline>` только выбранных юнитов.
  String renderOutline() {
    final List<String> lines = <String>[];
    final Set<String> seen = <String>{};
    for (final Unit unit in units) {
      final String path = unit.headingPath.isEmpty
          ? unit.title
          : unit.headingPath.join(' · ');
      if (path.trim().isEmpty || !seen.add(path)) continue;
      lines.add('- $path');
    }
    return lines.join('\n');
  }

  @override
  String toString() =>
      'SelectedUnits(${units.length} юнитов, $tokenEstimate токенов)';
}
