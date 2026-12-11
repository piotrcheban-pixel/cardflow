/// Файловый sink аудита гейта по типу содержимого для живого стенда (S6).
///
/// Один объект — одна строка JSON: `jsonEncode(record.toJson()) + '\n'`
/// дописывается в конец файла (UTF-8, каталог создаётся при необходимости).
/// Так `orchestration/orch3/content_type_gate_audit.jsonl` копится между
/// прогонами и читается внешним чекером без парсинга логов теста.
///
/// Production этот sink не использует: там дефолт —
/// `NullContentTypeGateAuditSink`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:tezo/core/intent/content_type_gate_audit.dart';

/// Дописывает записи аудита гейта в JSONL-файл [path].
final class FileContentTypeGateAuditSink implements ContentTypeGateAuditSink {
  /// Создаёт sink; [path] — файл журнала (append, UTF-8).
  FileContentTypeGateAuditSink({
    this.path = 'orchestration/orch3/content_type_gate_audit.jsonl',
  });

  /// Путь к журналу (от корня репозитория — cwd прогона тестов).
  final String path;

  /// Записи этого прогона (для сводки стенда); файл копится между прогонами.
  final List<ContentTypeGateAuditRecord> records =
      <ContentTypeGateAuditRecord>[];

  /// Сколько записей принял этот sink за прогон.
  int get count => records.length;

  @override
  void record(ContentTypeGateAuditRecord record) {
    final File file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${jsonEncode(record.toJson())}\n',
      mode: FileMode.append,
      encoding: utf8,
      flush: true,
    );
    records.add(record);
  }
}
