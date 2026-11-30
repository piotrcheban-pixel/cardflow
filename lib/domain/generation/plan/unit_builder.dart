/// P1: сборка [Unit] из разобранных документов.
///
/// Юнит — смысловая единица, а не раздел парсера: внутри работы выделяются
/// «Цель работы», «Порядок выполнения», «Вопросы к работе» и т. п. Границы
/// работ берёт [DocumentStructureTracker] (включая работы, озаглавленные
/// цитатой), поэтому пожелание «только работа №5» может отобрать ровно её.
library;

import 'dart:math' as math;

import 'package:cardflow/domain/generation/plan/unit.dart';
import 'package:cardflow/domain/generation/token_estimator.dart';
import 'package:cardflow/domain/text/document_format.dart';
import 'package:cardflow/domain/text/document_structure.dart';
import 'package:cardflow/domain/text/parsed_document.dart';

/// Собирает юниты из документов.
class UnitBuilder {
  /// Создаёт сборщик.
  const UnitBuilder({this.estimator = const TokenEstimator()});

  /// Оценщик токенов (тот же, что у планировщика).
  final TokenEstimator estimator;

  /// Собирает юниты всех документов в порядке документов.
  List<Unit> build(List<ParsedDocument> documents) {
    final List<Unit> units = <Unit>[];
    for (final ParsedDocument document in documents) {
      units.addAll(buildDocument(document));
    }
    return List<Unit>.unmodifiable(units);
  }

  /// Собирает юниты одного документа.
  List<Unit> buildDocument(ParsedDocument document) {
    final DocumentStructureTracker tracker = DocumentStructureTracker(
      markdownHeadings: document.format == DocumentFormat.md,
    );
    final List<Unit> units = <Unit>[];
    var ordinal = 0;
    var cursor = 0;
    for (final ParsedSection section in document.sections) {
      final String slice = document.text.substring(section.start, section.end);
      final List<StructuredSection> structured = tracker.split(
        lines: slice.split('\n'),
        title: section.title,
        page: section.page,
      );
      for (final StructuredSection work in structured) {
        final String workText = work.lines.join('\n');
        if (workText.trim().isEmpty) continue;
        final int workStart = _indexOfFirstLine(
          document.text,
          work.lines,
          math.max(cursor, section.start),
        );
        cursor = math.max(cursor, workStart);
        final UnitKind defaultKind = _kindFromTitle(work.title);
        final List<_Segment> segments = _splitSegments(work.lines, defaultKind);
        var segmentCursor = workStart;
        for (final _Segment segment in segments) {
          final String text = segment.lines.join('\n').trim();
          if (text.isEmpty) continue;
          final int start = _indexOfFirstLine(
            document.text,
            segment.lines,
            math.max(segmentCursor, workStart),
          );
          final int end = math.min(document.text.length, start + text.length);
          segmentCursor = math.max(segmentCursor, end);
          final List<String> headingPath = <String>[
            ...work.headingPath,
            if (segment.heading != null &&
                (work.headingPath.isEmpty ||
                    work.headingPath.last != segment.heading))
              segment.heading!,
          ];
          if (headingPath.isEmpty && document.fileName.isNotEmpty) {
            headingPath.add(document.fileName);
          }
          final UnitKind kind = segment.kind;
          units.add(
            Unit(
              id: stableUnitId(
                fileId: document.fileName,
                headingPath: headingPath,
                ordinal: ordinal++,
              ),
              fileId: document.fileName,
              fileName: document.fileName,
              headingPath: headingPath,
              pageFrom: work.page,
              pageTo: work.page,
              charStart: start,
              charEnd: end,
              tokenEstimate: estimator.estimate(text),
              mass: UnitMetrics.massFor(kind, text),
              kind: kind,
              text: text,
            ),
          );
        }
      }
    }
    return List<Unit>.unmodifiable(units);
  }

  /// Делит текст работы на смысловые сегменты по известным подзаголовкам.
  static List<_Segment> _splitSegments(
    List<String> lines,
    UnitKind defaultKind,
  ) {
    final List<_Segment> segments = <_Segment>[];
    final List<String> current = <String>[];
    String? heading;
    UnitKind? kind;
    void flush() {
      if (current.isEmpty) return;
      segments.add(
        _Segment(
          lines: List<String>.of(current),
          heading: heading,
          kind: kind ?? defaultKind,
        ),
      );
      current.clear();
    }

    for (final String line in lines) {
      final _SemanticHeading? detected = _semanticHeading(line);
      if (detected != null) {
        flush();
        heading = detected.text;
        kind = detected.kind;
        current.add(line);
        continue;
      }
      current.add(line);
    }
    flush();
    return segments;
  }

  /// Смысловой подзаголовок работы.
  static _SemanticHeading? _semanticHeading(String line) {
    final String text = line.trim();
    if (text.isEmpty || text.length > 100) return null;
    final String lower = text
        .toLowerCase()
        .replaceAll('ё', 'е')
        .replaceAll(RegExp(r'[\s:]+$'), '');
    UnitKind? kind;
    if (lower.startsWith('контрольные вопросы') ||
        lower.startsWith('вопросы для самопроверки') ||
        lower.startsWith('вопросы к работе') ||
        lower.startsWith('тестовые вопросы') ||
        lower == 'вопросы') {
      kind = UnitKind.questions;
    } else if (lower.startsWith('порядок выполнения') ||
        lower.startsWith('порядок проведения') ||
        lower.startsWith('техника безопасности') ||
        lower.startsWith('меры безопасности')) {
      kind = UnitKind.procedure;
    } else if (lower.startsWith('задачи') ||
        lower.startsWith('задание') ||
        lower.startsWith('упражнение')) {
      kind = UnitKind.task;
    } else if (lower.startsWith('формулы') ||
        lower.startsWith('расчетные формулы')) {
      kind = UnitKind.formula;
    } else if (lower.startsWith('таблица')) {
      kind = UnitKind.table;
    } else if (lower.startsWith('титульный лист') ||
        lower.startsWith('оглавление') ||
        lower == 'содержание') {
      kind = UnitKind.service;
    } else if (lower.startsWith('выводы') ||
        lower.startsWith('цель работы') ||
        lower.startsWith('цель:') ||
        lower.startsWith('содержание работы') ||
        lower.startsWith('описание лабораторного оборудования') ||
        lower.startsWith('принципиальная схема') ||
        lower.startsWith('расчетная часть')) {
      kind = UnitKind.theory;
    }
    return kind == null ? null : _SemanticHeading(text, kind);
  }

  /// Вид по заголовку раздела/работы.
  static UnitKind _kindFromTitle(String? title) {
    final String lower = (title ?? '').toLowerCase().replaceAll('ё', 'е');
    if (lower.contains('контрольные вопросы') ||
        lower.contains('вопросы к работе') ||
        lower.contains('вопросы для самопроверки')) {
      return UnitKind.questions;
    }
    if (lower.contains('порядок выполнения') ||
        lower.contains('техника безопасности')) {
      return UnitKind.procedure;
    }
    if (lower.contains('титульный лист') || lower.contains('оглавление')) {
      return UnitKind.service;
    }
    return UnitKind.theory;
  }

  /// Смещение первой непустой строки, начиная с [from].
  static int _indexOfFirstLine(
    String documentText,
    List<String> lines,
    int from,
  ) {
    for (final String line in lines) {
      final String trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final int found = documentText.indexOf(trimmed, math.max(0, from));
      if (found >= 0) return found;
    }
    return math.max(0, from);
  }
}

/// Смысловой сегмент работы.
class _Segment {
  const _Segment({
    required this.lines,
    required this.heading,
    required this.kind,
  });

  final List<String> lines;
  final String? heading;
  final UnitKind kind;
}

/// Распознанный смысловой подзаголовок.
class _SemanticHeading {
  const _SemanticHeading(this.text, this.kind);

  final String text;
  final UnitKind kind;
}
