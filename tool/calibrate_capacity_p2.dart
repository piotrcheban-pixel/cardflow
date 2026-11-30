// ignore_for_file: avoid_print
import 'dart:io';

import 'package:cardflow/domain/generation/plan/quota_planner.dart';
import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/plan/unit_builder.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

void main() {
  final String text = File('test/fixtures/documents/lab_works_extract.txt')
      .readAsStringSync();
  final ParsedDocument document = ParsedDocument(
    format: DocumentFormat.txt,
    fileName: 'lab_works_extract.txt',
    text: text,
    sections: <ParsedSection>[ParsedSection(start: 0, end: text.length)],
  );
  final List<Unit> units = const UnitBuilder().build(<ParsedDocument>[
    document,
  ]);
  final Map<String, List<Unit>> byWork = <String, List<Unit>>{};
  for (final Unit unit in units) {
    final String work = unit.headingPath.isEmpty
        ? unit.fileName
        : unit.headingPath.first;
    (byWork[work] ??= <Unit>[]).add(unit);
  }
  var totalChars = 0;
  var totalCap = 0;
  var totalMarkers = 0;
  for (final MapEntry<String, List<Unit>> entry in byWork.entries) {
    final List<Unit> workUnits = entry.value;
    final int chars = workUnits.fold<int>(
      0,
      (int sum, Unit unit) => sum + unit.usableChars,
    );
    final int markers = workUnits.fold<int>(
      0,
      (int sum, Unit unit) => sum + UnitMetrics.markerCount(unit.text),
    );
    final int cap = workUnits.fold<int>(
      0,
      (int sum, Unit unit) => sum + capacityEstimateFor(unit),
    );
    final double per1000 = chars == 0 ? 0 : markers * 1000 / chars;
    final double d = UnitMetrics.density(
      workUnits.map((Unit u) => u.text).join(' '),
    );
    totalChars += chars;
    totalCap += cap;
    totalMarkers += markers;
    print(
      '${entry.key}\t$chars\t${per1000.toStringAsFixed(2)}\t'
      '${d.toStringAsFixed(2)}\t$cap',
    );
  }
  final double totalPer1000 = totalChars == 0
      ? 0
      : totalMarkers * 1000 / totalChars;
  print('TOTAL\t$totalChars\t${totalPer1000.toStringAsFixed(2)}\t—\t$totalCap');
}
