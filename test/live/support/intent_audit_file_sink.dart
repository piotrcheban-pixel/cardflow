/// Файловый sink аудита UICE для живого стенда (S5-P4.0).
///
/// Один объект — одна строка JSON: `jsonEncode(record.toJson()) + '\n'`
/// дописывается в конец файла (UTF-8, каталог создаётся при необходимости).
/// Так `orchestration/orch3/intent_audit.jsonl` копится между прогонами и
/// читается внешним чекером без парсинга логов теста.
///
/// Production этот sink не использует: там дефолт — `NullIntentAuditSink`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:tezo/core/intent/intent_audit.dart';

/// Дописывает записи аудита в JSONL-файл [path].
final class FileIntentAuditSink implements IntentAuditSink {
  /// Создаёт sink; [path] — файл журнала (append, UTF-8).
  FileIntentAuditSink({this.path = 'orchestration/orch3/intent_audit.jsonl'});

  /// Путь к журналу (от корня репозитория — cwd прогона тестов).
  final String path;

  /// Записи этого прогона (для `summary.json`); файл копится между прогонами.
  final List<IntentAuditRecord> records = <IntentAuditRecord>[];

  /// Сколько записей принял этот sink за прогон.
  int get count => records.length;

  @override
  void record(IntentAuditRecord r) {
    final File file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(
      '${jsonEncode(r.toJson())}\n',
      mode: FileMode.append,
      encoding: utf8,
      flush: true,
    );
    records.add(r);
  }
}
